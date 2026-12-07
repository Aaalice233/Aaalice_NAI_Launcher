import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/gallery/gallery_image_files.dart';
import 'package:nai_launcher/data/services/gallery/gallery_stream_scanner.dart';
import 'package:nai_launcher/data/services/gallery/scan_state_manager.dart';
import 'package:nai_launcher/data/services/metadata/image_metadata_container_codec.dart';
import 'package:nai_launcher/data/services/metadata/isolate_metadata_service.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/gallery_database_sandbox.dart';

Uint8List _pngBytes(String prompt) {
  final base = Uint8List.fromList(
    img.encodePng(img.Image(width: 8, height: 8, numChannels: 3)),
  );
  return ImageMetadataContainerCodec.embedTextChunkOnly(
    base,
    'Comment',
    jsonEncode({
      'prompt': prompt,
      'uc': 'lowres',
      'steps': 28,
      'seed': prompt.hashCode.abs(),
      'scale': 5.5,
    }),
  );
}

class _TrackingIsolateMetadataService implements IsolateMetadataService {
  int inFlight = 0;
  int maxObservedInFlight = 0;
  final List<String> startedPaths = [];
  final Completer<void> bothStarted = Completer<void>();
  final Completer<void> releaseFirst = Completer<void>();

  @override
  Future<void> initialize() async {}

  @override
  Future<IsolateParseResult> parseMetadata(
    String filePath, {
    IsolateParseConfig config = const IsolateParseConfig(),
  }) async {
    startedPaths.add(filePath);
    inFlight++;
    if (inFlight > maxObservedInFlight) {
      maxObservedInFlight = inFlight;
    }
    if (inFlight >= 2 && !bothStarted.isCompleted) {
      bothStarted.complete();
    }
    try {
      if (startedPaths.length == 1) {
        await bothStarted.future.timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        );
      }
      return IsolateParseResult.success(
        NaiImageMetadata(
          prompt: 'parsed_${p.basenameWithoutExtension(filePath)}',
          seed: 1,
          steps: 28,
        ),
        parseTime: const Duration(milliseconds: 1),
      );
    } finally {
      inFlight--;
    }
  }

  @override
  void cancelAll() {}

  @override
  Map<String, dynamic> getStatistics() => const {};

  @override
  void resetStatistics() {}

  @override
  void dispose() {}
}

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_scanner_wave2a_');
  late Directory galleryDir;
  late GalleryDataSource dataSource;

  setUp(() async {
    galleryDir = await Directory(
      p.join(sandbox.root.path, 'gallery'),
    ).create(recursive: true);
    dataSource = sandbox.dataSource;
  });

  tearDown(() async {
    if (ScanStateManager.instance.isScanning) {
      ScanStateManager.instance.cancelScan();
    }
    await ScanStateManager.instance.clearCheckpoint();
  });

  test(
    'never tombstones records inside an inaccessible subdirectory while tombstoning real orphans',
    () async {
      final accessibleDir = await Directory(
        p.join(galleryDir.path, 'accessible'),
      ).create();
      final lockedDir = await Directory(
        p.join(galleryDir.path, 'locked'),
      ).create();

      final keptFile = File(p.join(accessibleDir.path, 'kept.png'))
        ..writeAsBytesSync(_pngBytes('kept_prompt'), flush: true);
      final deletedFile = File(p.join(accessibleDir.path, 'deleted.png'))
        ..writeAsBytesSync(_pngBytes('deleted_prompt'), flush: true);
      final lockedFile = File(p.join(lockedDir.path, 'locked_img.png'))
        ..writeAsBytesSync(_pngBytes('locked_prompt'), flush: true);

      final metadataService = IsolateMetadataService.forTesting();
      addTearDown(metadataService.dispose);

      // Initial healthy scan indexes all three files.
      final initialScanner = GalleryStreamScanner.forTesting(
        dataSource: dataSource,
        metadataService: metadataService,
      );
      addTearDown(initialScanner.dispose);
      await initialScanner.startScanning(galleryDir);

      final keptId = await dataSource.getImageIdByPath(keptFile.path);
      final deletedId = await dataSource.getImageIdByPath(deletedFile.path);
      final lockedId = await dataSource.getImageIdByPath(lockedFile.path);
      expect(keptId, isNotNull);
      expect(deletedId, isNotNull);
      expect(lockedId, isNotNull);

      // Delete `deleted.png` AND simulate `locked/` being completely
      // inaccessible (even unreachable on disk) during root enumeration.
      await deletedFile.delete();
      await lockedFile.delete();

      final faultyImageFiles = GalleryImageFiles(
        listDirectory: (dir) {
          if (p.equals(p.absolute(dir.path), p.absolute(lockedDir.path))) {
            return Stream<FileSystemEntity>.error(
              FileSystemException('Access is denied', dir.path),
            );
          }
          return dir.list(followLinks: false);
        },
      );
      final rescanScanner = GalleryStreamScanner.forTesting(
        dataSource: dataSource,
        metadataService: metadataService,
        imageFiles: faultyImageFiles,
      );
      addTearDown(rescanScanner.dispose);

      await rescanScanner.startScanning(galleryDir, checkConsistency: true);

      // Truly deleted file in accessible dir IS tombstoned (hidden from active lookups).
      expect(await dataSource.getImageById(deletedId!), isNull);
      // Accessible surviving file stays active.
      expect(await dataSource.getImageById(keptId!), isNotNull);
      // File inside inaccessible subdir is NEVER tombstoned!
      expect(await dataSource.getImageById(lockedId!), isNotNull);
    },
  );

  test(
    'partial caller-supplied fileSnapshot never tombstones omitted existing files',
    () async {
      final f1 = File(p.join(galleryDir.path, 'one.png'))
        ..writeAsBytesSync(_pngBytes('one'), flush: true);
      final f2 = File(p.join(galleryDir.path, 'two.png'))
        ..writeAsBytesSync(_pngBytes('two'), flush: true);

      final metadataService = IsolateMetadataService.forTesting();
      addTearDown(metadataService.dispose);
      final scanner = GalleryStreamScanner.forTesting(
        dataSource: dataSource,
        metadataService: metadataService,
      );
      addTearDown(scanner.dispose);

      await scanner.startScanning(galleryDir);
      final id2 = await dataSource.getImageIdByPath(f2.path);
      expect(id2, isNotNull);

      // Pass only [f1] as a partial snapshot with checkConsistency: true.
      await scanner.startScanning(
        galleryDir,
        fileSnapshot: [f1],
        checkConsistency: true,
      );

      // f2 still exists on disk and must NOT be tombstoned.
      expect((await dataSource.getImageById(id2!))?.isDeleted, isFalse);
    },
  );

  test(
    'saturates 2 concurrent metadata workers while preserving deterministic callback order',
    () async {
      final files = <File>[];
      for (var i = 0; i < 4; i++) {
        final f = File(p.join(galleryDir.path, 'par_$i.png'))
          ..writeAsBytesSync(_pngBytes('par_$i'), flush: true);
        files.add(f);
      }

      final tracker = _TrackingIsolateMetadataService();
      final scanner = GalleryStreamScanner.forTesting(
        dataSource: dataSource,
        metadataService: tracker,
      );
      addTearDown(scanner.dispose);

      final callbackOrder = <String>[];
      await scanner.startScanning(
        galleryDir,
        fileSnapshot: files,
        onFileProcessed: (result, _) => callbackOrder.add(result.path),
      );

      expect(
        tracker.maxObservedInFlight,
        equals(2),
        reason: 'Scanner must saturate 2 concurrent metadata workers',
      );
      expect(
        callbackOrder,
        equals(files.map((f) => p.normalize(p.absolute(f.path))).toList()),
      );
    },
  );
}
