import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/services/gallery/gallery_scan_coordinator.dart';
import 'package:nai_launcher/data/services/gallery/gallery_stream_scanner.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_repository.dart';
import 'package:nai_launcher/data/services/metadata/isolate_metadata_service.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/gallery_database_sandbox.dart';

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_freshness_');

  setUp(() {
    GalleryStreamScanner.resetInstance();
  });

  tearDown(() {
    GalleryStreamScanner.resetInstance();
    IsolateMetadataService.instance.dispose();
  });

  test(
    'equal-count 1-for-1 replacement is reconciled instead of skipped indefinitely',
    () async {
      final root = Directory(p.join(sandbox.root.path, 'gallery'));
      await root.create(recursive: true);

      final settings = await Hive.openBox<dynamic>(StorageKeys.settingsBox);
      await settings.put(StorageKeys.imageSavePath, root.path);

      final dataSource = sandbox.dataSource;
      final repository = LocalGalleryRepository(dataSource: dataSource);
      final coordinator = GalleryScanCoordinator(
        dataSource: dataSource,
        loadFiles: repository.findGalleryFiles,
      );

      final keepFile = await _writeTaggedPng(
        root,
        'keep.png',
        prompt: '1girl, keep_prompt',
      );
      final replacedFile = await _writeTaggedPng(
        root,
        'replaced.png',
        prompt: '1girl, old_replaced_prompt',
      );

      for (final file in [keepFile, replacedFile]) {
        final stat = await file.stat();
        await dataSource.upsertImage(
          filePath: file.path,
          fileName: p.basename(file.path),
          fileSize: stat.size,
          createdAt: stat.modified,
          modifiedAt: stat.modified,
          metadataStatus: MetadataStatus.success,
          lastScannedAt: stat.modified,
        );
      }

      // 1-for-1 replacement: delete replaced.png and create newcomer.png.
      // Total count stays 2 == 2!
      await replacedFile.delete();
      final newcomer = await _writeTaggedPng(
        root,
        'newcomer.png',
        prompt: '1girl, newcomer_replacement_prompt',
        width: 12,
      );

      await coordinator.initialize();
      // Wait briefly for unawaited background initialization to settle.
      for (var i = 0; i < 40; i++) {
        if (await dataSource.getImageIdByPath(newcomer.path) != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      expect(await dataSource.getImageIdByPath(keepFile.path), isNotNull);
      expect(await dataSource.getImageIdByPath(replacedFile.path), isNull);
      expect(await dataSource.getImageIdByPath(newcomer.path), isNotNull);
    },
  );

  test(
    'unchanged equal-count gallery returns none without running a startup full scan, '
    'while equal-count 1-for-1 replacement selects reconcile',
    () async {
      final root = Directory(p.join(sandbox.root.path, 'gallery_policy'));
      await root.create(recursive: true);

      final dataSource = sandbox.dataSource;
      final repository = LocalGalleryRepository(dataSource: dataSource);
      final coordinator = GalleryScanCoordinator(
        dataSource: dataSource,
        loadFiles: repository.findGalleryFiles,
      );

      final a = await _writeTaggedPng(root, 'a.png', prompt: '1girl, a');
      final b = await _writeTaggedPng(root, 'b.png', prompt: '1girl, b');
      for (final file in [a, b]) {
        final stat = await file.stat();
        await dataSource.upsertImage(
          filePath: file.path,
          fileName: p.basename(file.path),
          fileSize: stat.size,
          createdAt: stat.modified,
          modifiedAt: stat.modified,
          metadataStatus: MetadataStatus.success,
          lastScannedAt: stat.modified,
        );
      }

      final unchangedFiles = await repository.findGalleryFiles(root.path);
      expect(
        await coordinator.startupIndexAction(
          root.path,
          unchangedFiles.length,
          files: unchangedFiles,
        ),
        GalleryStartupIndexAction.none,
      );

      await b.delete();
      await _writeTaggedPng(root, 'c.png', prompt: '1girl, c', width: 12);
      final replacedFiles = await repository.findGalleryFiles(root.path);
      expect(replacedFiles.length, equals(unchangedFiles.length));
      expect(
        await coordinator.startupIndexAction(
          root.path,
          replacedFiles.length,
          files: replacedFiles,
        ),
        GalleryStartupIndexAction.reconcile,
      );

      expect(
        chooseStartupIndexAction(
          databaseImageCount: 100,
          fileSystemImageCount: 100,
          pathsMatch: true,
        ),
        GalleryStartupIndexAction.none,
      );
      expect(
        chooseStartupIndexAction(
          databaseImageCount: 100,
          fileSystemImageCount: 100,
          pathsMatch: false,
        ),
        GalleryStartupIndexAction.reconcile,
      );
    },
  );
}

Future<File> _writeTaggedPng(
  Directory dir,
  String name, {
  required String prompt,
  int width = 8,
}) async {
  final image = img.Image(width: width, height: 8);
  var bytes = Uint8List.fromList(img.encodePng(image));
  bytes = UnifiedMetadataParser.embedTextChunkOnly(
    bytes,
    'Comment',
    jsonEncode({
      'prompt': prompt,
      'uc': '',
      'steps': 28,
      'scale': 5.0,
      'seed': name.hashCode.abs(),
      'width': width,
      'height': 8,
    }),
  );
  final file = File(p.join(dir.path, name));
  await file.writeAsBytes(bytes);
  return file;
}
