import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/data/services/gallery/gallery_stream_scanner.dart';
import 'package:nai_launcher/data/services/gallery/scan_config.dart';
import 'package:nai_launcher/data/services/gallery/scan_state_manager.dart';
import 'package:nai_launcher/data/services/metadata/isolate_metadata_service.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/gallery_database_sandbox.dart';

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_scanner_wave0b_');
  late Directory galleryDir;
  late GalleryDataSource dataSource;
  late IsolateMetadataService metadataService;
  late GalleryStreamScanner scanner;

  setUp(() async {
    galleryDir = await Directory(
      p.join(sandbox.root.path, 'gallery'),
    ).create(recursive: true);
    dataSource = sandbox.dataSource;
    metadataService = IsolateMetadataService.forTesting();
    scanner = GalleryStreamScanner.forTesting(
      dataSource: dataSource,
      metadataService: metadataService,
    );
  });

  tearDown(() async {
    await scanner.dispose();
    metadataService.dispose();
    if (ScanStateManager.instance.isScanning) {
      ScanStateManager.instance.cancelScan();
    }
    await ScanStateManager.instance.clearCheckpoint();
  });

  group('Copy vs Rename identity', () {
    test(
      'copying an indexed image with identical size and mtime gets a fresh ID '
      'and preserves original favorites and album membership',
      () async {
        final original = await _writeNovelAiPng(
          galleryDir,
          'original.png',
          prompt: '1girl, original_identity_prompt',
          modifiedAt: DateTime(2026, 5, 1, 12, 0, 0),
        );

        await scanner.startScanning(galleryDir);

        final originalId = await dataSource.getImageIdByPath(original.path);
        expect(originalId, isNotNull);
        expect(await dataSource.toggleFavorite(originalId!), isTrue);
        final albumId = await dataSource.albums.createAlbum(name: 'Keepers');
        expect(await dataSource.albums.addImagesToAlbum(albumId, [originalId]), 1);

        // Copy with identical bytes and exact same mtime while original stays on disk.
        final copy = File(p.join(galleryDir.path, 'copy.png'));
        await copy.writeAsBytes(await original.readAsBytes());
        final originalStat = await original.stat();
        await copy.setLastModified(originalStat.modified);

        await scanner.startScanning(galleryDir, checkConsistency: true);

        final originalIdAfter = await dataSource.getImageIdByPath(original.path);
        final copyIdAfter = await dataSource.getImageIdByPath(copy.path);

        expect(originalIdAfter, equals(originalId));
        expect(copyIdAfter, isNotNull);
        expect(copyIdAfter, isNot(equals(originalId)));

        expect(await dataSource.isFavorite(originalId), isTrue);
        expect(await dataSource.isFavorite(copyIdAfter!), isFalse);

        final albumMembers = await dataSource.albums
            .getAlbumImageIdsWithDescendants(albumId);
        expect(albumMembers, equals({originalId}));
      },
    );

    test(
      'genuine rename with checkConsistency=true preserves ID, favorites, '
      'albums, and clears is_deleted=0',
      () async {
        final original = await _writeNovelAiPng(
          galleryDir,
          'before_rename.png',
          prompt: '1girl, renamed_beacon_prompt',
          modifiedAt: DateTime(2026, 5, 2, 12, 0, 0),
        );

        await scanner.startScanning(galleryDir);

        final originalId = await dataSource.getImageIdByPath(original.path);
        expect(originalId, isNotNull);
        expect(await dataSource.toggleFavorite(originalId!), isTrue);
        final albumId = await dataSource.albums.createAlbum(name: 'Renamed');
        expect(await dataSource.albums.addImagesToAlbum(albumId, [originalId]), 1);

        final originalStat = await original.stat();
        final renamed = await original.rename(
          p.join(galleryDir.path, 'after_rename.png'),
        );
        await renamed.setLastModified(originalStat.modified);

        await scanner.startScanning(galleryDir, checkConsistency: true);

        expect(await dataSource.getImageIdByPath(original.path), isNull);
        expect(await dataSource.getImageIdByPath(renamed.path), equals(originalId));

        final record = await dataSource.getImageById(originalId);
        expect(record, isNotNull);
        expect(record!.filePath, equals(renamed.path));
        expect(record.isDeleted, isFalse);
        expect(record.isFavorite, isTrue);
        expect(await dataSource.isFavorite(originalId), isTrue);
        expect(
          await dataSource.albums.getAlbumImageIdsWithDescendants(albumId),
          equals({originalId}),
        );
        expect(
          await dataSource.searchFullText('renamed_beacon_prompt'),
          contains(originalId),
        );
      },
    );

    test(
      'ambiguous duplicate source signatures do not steal an existing identity',
      () async {
        final ts = DateTime(2026, 5, 3, 12, 0, 0);
        final a1 = await _writeNovelAiPng(
          galleryDir,
          'dup_a1.png',
          prompt: '1girl, dup_source',
          modifiedAt: ts,
        );
        final a2 = File(p.join(galleryDir.path, 'dup_a2.png'));
        await a2.writeAsBytes(await a1.readAsBytes());
        await a2.setLastModified((await a1.stat()).modified);

        await scanner.startScanning(galleryDir);
        final a1Id = await dataSource.getImageIdByPath(a1.path);
        final a2Id = await dataSource.getImageIdByPath(a2.path);
        expect(a1Id, isNotNull);
        expect(a2Id, isNotNull);
        expect(a1Id, isNot(equals(a2Id)));
        expect(await dataSource.toggleFavorite(a1Id!), isTrue);

        // Delete a1, keep a2, add a new file b with the same signature.
        final bytes = await a1.readAsBytes();
        final mtime = (await a1.stat()).modified;
        await a1.delete();
        final b = File(p.join(galleryDir.path, 'dup_b.png'));
        await b.writeAsBytes(bytes);
        await b.setLastModified(mtime);

        await scanner.startScanning(galleryDir, checkConsistency: true);

        expect(await dataSource.getImageIdByPath(a2.path), equals(a2Id));
        final bId = await dataSource.getImageIdByPath(b.path);
        expect(bId, isNotNull);
        expect(bId, isNot(equals(a1Id)));
        expect(bId, isNot(equals(a2Id)));
        expect(await dataSource.isFavorite(bId!), isFalse);
      },
    );

    test(
      'ambiguous multiple new files matching a deleted source do not steal its ID',
      () async {
        final ts = DateTime(2026, 5, 4, 12, 0, 0);
        final source = await _writeNovelAiPng(
          galleryDir,
          'source.png',
          prompt: '1girl, ambiguous_dest',
          modifiedAt: ts,
        );

        await scanner.startScanning(galleryDir);
        final sourceId = await dataSource.getImageIdByPath(source.path);
        expect(sourceId, isNotNull);
        expect(await dataSource.toggleFavorite(sourceId!), isTrue);

        final bytes = await source.readAsBytes();
        final mtime = (await source.stat()).modified;
        await source.delete();

        final copy1 = File(p.join(galleryDir.path, 'dest_1.png'));
        final copy2 = File(p.join(galleryDir.path, 'dest_2.png'));
        await copy1.writeAsBytes(bytes);
        await copy1.setLastModified(mtime);
        await copy2.writeAsBytes(bytes);
        await copy2.setLastModified(mtime);

        await scanner.startScanning(galleryDir, checkConsistency: true);

        final id1 = await dataSource.getImageIdByPath(copy1.path);
        final id2 = await dataSource.getImageIdByPath(copy2.path);
        expect(id1, isNotNull);
        expect(id2, isNotNull);
        expect(id1, isNot(equals(sourceId)));
        expect(id2, isNot(equals(sourceId)));
        expect(id1, isNot(equals(id2)));
        expect(await dataSource.isFavorite(id1!), isFalse);
        expect(await dataSource.isFavorite(id2!), isFalse);
      },
    );
  });

  group('Cancelled scan state preservation', () {
    test(
      'cancelling via scanner.cancel() never calls completeScan() and preserves checkpoint',
      () async {
        await ScanStateManager.instance.initialize();
        final checkpoint = ScanCheckpoint(
          rootPath: galleryDir.path,
          scanType: ScanType.incremental,
          processedPaths: {p.join(galleryDir.path, 'a.png')},
          lastProcessedPath: p.join(galleryDir.path, 'a.png'),
          createdAt: DateTime(2026, 5, 5),
        );
        await ScanStateManager.instance.saveCheckpoint(checkpoint);

        for (final name in ['c1.png', 'c2.png', 'c3.png']) {
          await _writeNovelAiPng(
            galleryDir,
            name,
            prompt: '1girl, $name',
            modifiedAt: DateTime(2026, 5, 5, 12, 0, name.codeUnitAt(1)),
          );
        }

        final statuses = <ScanStatus>[];
        final sub = ScanStateManager.instance.statusStream.listen(statuses.add);
        addTearDown(sub.cancel);

        var processed = 0;
        await scanner.startScanning(
          galleryDir,
          onFileProcessed: (_, __) {
            processed++;
            if (processed == 1) {
              scanner.cancel();
            }
          },
        );

        await pumpEventQueue();
        expect(processed, equals(1));
        expect(ScanStateManager.instance.status, equals(ScanStatus.cancelled));
        expect(statuses, isNot(contains(ScanStatus.completed)));
        expect(statuses, contains(ScanStatus.cancelled));

        final loadedCheckpoint = await ScanStateManager.instance.loadCheckpoint();
        expect(loadedCheckpoint, isNotNull);
        expect(loadedCheckpoint!.rootPath, equals(galleryDir.path));
      },
    );

    test(
      'ScanStateManager.completeScan() after cancelScan() preserves cancelled state and checkpoint',
      () async {
        await ScanStateManager.instance.initialize();
        final checkpoint = ScanCheckpoint(
          rootPath: galleryDir.path,
          scanType: ScanType.incremental,
          processedPaths: const {'one.png'},
          createdAt: DateTime(2026, 5, 6),
        );
        await ScanStateManager.instance.saveCheckpoint(checkpoint);

        final started = await ScanStateManager.instance.startScanAsync(
          type: ScanType.incremental,
          rootPath: galleryDir.path,
          total: 5,
        );
        expect(started, isTrue);

        ScanStateManager.instance.cancelScan();
        ScanStateManager.instance.completeScan();

        expect(ScanStateManager.instance.status, equals(ScanStatus.cancelled));
        expect(await ScanStateManager.instance.loadCheckpoint(), isNotNull);
      },
    );
  });
}

Future<File> _writeNovelAiPng(
  Directory dir,
  String name, {
  required String prompt,
  required DateTime modifiedAt,
}) async {
  final image = img.Image(width: 8, height: 8);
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
      'width': 8,
      'height': 8,
    }),
  );
  final file = File(p.join(dir.path, name));
  await file.writeAsBytes(bytes);
  await file.setLastModified(modifiedAt);
  return file;
}
