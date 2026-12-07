import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_tables.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/services/gallery/gallery_image_files.dart';
import 'package:nai_launcher/data/services/gallery/gallery_stream_scanner.dart';
import 'package:nai_launcher/data/services/gallery/scan_state_manager.dart';
import 'package:nai_launcher/data/services/metadata/isolate_metadata_service.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../helpers/pbt/pbt.dart';

sealed class _ScannerOp {
  const _ScannerOp();
}

final class _OpCreate extends _ScannerOp {
  const _OpCreate(this.slot, this.payloadIndex, this.mtimeBucket);
  final int slot;
  final int payloadIndex;
  final int mtimeBucket;

  @override
  String toString() => 'create(slot=$slot, p=$payloadIndex, t=$mtimeBucket)';
}

final class _OpExactCopy extends _ScannerOp {
  const _OpExactCopy(this.srcSlot, this.dstSlot);
  final int srcSlot;
  final int dstSlot;

  @override
  String toString() => 'exactCopy($srcSlot -> $dstSlot)';
}

final class _OpTrueRename extends _ScannerOp {
  const _OpTrueRename(this.srcSlot, this.dstSlot);
  final int srcSlot;
  final int dstSlot;

  @override
  String toString() => 'trueRename($srcSlot -> $dstSlot)';
}

final class _OpDelete extends _ScannerOp {
  const _OpDelete(this.slot);
  final int slot;

  @override
  String toString() => 'delete(slot=$slot)';
}

final class _OpModifyInPlace extends _ScannerOp {
  const _OpModifyInPlace(this.slot, this.payloadIndex, this.mtimeBucket);
  final int slot;
  final int payloadIndex;
  final int mtimeBucket;

  @override
  String toString() => 'modify(slot=$slot, p=$payloadIndex, t=$mtimeBucket)';
}

final class _OpToggleFavorite extends _ScannerOp {
  const _OpToggleFavorite(this.slot);
  final int slot;

  @override
  String toString() => 'toggleFav(slot=$slot)';
}

final class _OpRescan extends _ScannerOp {
  const _OpRescan({required this.checkConsistency});
  final bool checkConsistency;

  @override
  String toString() => 'rescan(checkConsistency=$checkConsistency)';
}

final class _OpPartialRescan extends _ScannerOp {
  const _OpPartialRescan(this.omittedSlot);
  final int omittedSlot;

  @override
  String toString() => 'partialRescan(omit=$omittedSlot)';
}

/// Pre-encoded tiny 8x8 NovelAI PNG payloads with strictly distinct byte sizes
/// so tests can intentionally manufacture unique or colliding `(size, mtime)` pairs.
List<Uint8List> _buildDistinctPngPayloads(int count) {
  final baseImg = img.Image(width: 8, height: 8);
  final rawPng = Uint8List.fromList(img.encodePng(baseImg));
  final payloads = <Uint8List>[];
  for (var i = 0; i < count; i++) {
    final padding = 'x' * (i * 19 + 3);
    final bytes = UnifiedMetadataParser.embedTextChunkOnly(
      rawPng,
      'Comment',
      jsonEncode({
        'prompt': '1girl, payload_$i, $padding',
        'uc': '',
        'steps': 28,
        'scale': 5.0,
        'seed': 1000 + i,
        'width': 8,
        'height': 8,
      }),
    );
    payloads.add(bytes);
  }
  return payloads;
}

typedef _VirtualTreeScenario = ({
  List<String> visibleDirs,
  List<String> hiddenDirs,
  Set<String> inaccessibleDirs,
  List<({String dir, String fileName})> files,
});

void main() {
  late Directory sandboxRoot;
  late Directory galleryRoot;
  late GalleryDataSource dataSource;
  late IsolateMetadataService metadataService;
  late GalleryStreamScanner scanner;
  late List<Uint8List> payloads;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await AppLogger.initialize(isTestEnvironment: true);

    payloads = _buildDistinctPngPayloads(6);
    sandboxRoot = await Directory.systemTemp.createTemp(
      'gallery_scanner_pbt_',
    );
    final hivePath = p.join(sandboxRoot.path, 'hive');
    await Directory(hivePath).create(recursive: true);
    Hive.init(hivePath);

    await ConnectionPoolHolder.initialize(
      dbPath: p.join(sandboxRoot.path, 'gallery.db'),
      maxConnections: 2,
    );
    dataSource = GalleryDataSource();
    await dataSource.initialize();

    metadataService = IsolateMetadataService.forTesting();
    scanner = GalleryStreamScanner.forTesting(
      dataSource: dataSource,
      metadataService: metadataService,
    );
    galleryRoot = Directory(p.join(sandboxRoot.path, 'gallery'));
    await galleryRoot.create(recursive: true);
  });

  tearDownAll(() async {
    await scanner.dispose();
    metadataService.dispose();
    if (ScanStateManager.instance.isScanning) {
      ScanStateManager.instance.cancelScan();
    }
    await ScanStateManager.instance.clearCheckpoint();
    await Hive.close();
    await dataSource.dispose();
    await ConnectionPoolHolder.dispose();
    for (var attempt = 1; attempt <= 5; attempt++) {
      try {
        if (await sandboxRoot.exists()) {
          await sandboxRoot.delete(recursive: true);
        }
        break;
      } on PathAccessException {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  Future<void> resetTrialState() async {
    if (ScanStateManager.instance.isScanning) {
      ScanStateManager.instance.cancelScan();
    }
    await ScanStateManager.instance.clearCheckpoint();

    final pool = ConnectionPoolHolder.instance;
    final db = await pool.acquire();
    try {
      final batch = db.batch();
      batch.execute('DELETE FROM ${GalleryTables.ftsIndex}');
      batch.execute('DELETE FROM ${GalleryTables.imageTags}');
      batch.execute('DELETE FROM ${GalleryTables.tags}');
      batch.execute('DELETE FROM ${GalleryTables.favorites}');
      batch.execute('DELETE FROM ${GalleryTables.metadata}');
      batch.execute('DELETE FROM ${GalleryTables.images}');
      await batch.commit(noResult: true);
    } finally {
      await pool.release(db);
    }
    dataSource.clearCache();

    if (await galleryRoot.exists()) {
      await for (final entity in galleryRoot.list()) {
        await entity.delete(recursive: true);
      }
    } else {
      await galleryRoot.create(recursive: true);
    }
  }

  /// Verifies the Wave 0B dual-projection favorite authority invariant across
  /// EVERY row in `gallery_images` and `gallery_favorites`.
  Future<void> assertFavoriteProjectionAuthority() async {
    final pool = ConnectionPoolHolder.instance;
    final db = await pool.acquire();
    late final List<Map<String, Object?>> imageRows;
    late final List<Map<String, Object?>> favRows;
    try {
      imageRows = await db.query(
        GalleryTables.images,
        columns: ['id', 'is_favorite', 'is_deleted'],
      );
      favRows = await db.query(GalleryTables.favorites, columns: ['image_id']);
    } finally {
      await pool.release(db);
    }

    final favTableIds = {
      for (final r in favRows) (r['image_id']! as num).toInt(),
    };
    var expectedActiveFavCount = 0;

    for (final row in imageRows) {
      final id = (row['id']! as num).toInt();
      final colFav = (row['is_favorite'] as num?)?.toInt() == 1;
      final isDeleted = (row['is_deleted'] as num?)?.toInt() == 1;
      final inFavTable = favTableIds.contains(id);

      expect(
        colFav,
        equals(inFavTable),
        reason: 'gallery_images.is_favorite diverged from gallery_favorites for id=$id',
      );
      expect(
        await dataSource.isFavorite(id),
        equals(inFavTable),
        reason: 'dataSource.isFavorite diverged for id=$id',
      );
      if (!isDeleted) {
        final record = await dataSource.getImageById(id);
        expect(record, isNotNull);
        expect(record!.isFavorite, equals(inFavTable));
        if (inFavTable) expectedActiveFavCount++;
      }
    }

    expect(await dataSource.getFavoriteCount(), equals(expectedActiveFavCount));
  }

  String slotPath(int slot) => p.join(galleryRoot.path, 'slot_$slot.png');
  DateTime bucketTime(int bucket) =>
      DateTime(2026, 6, 1, 12, 0, bucket * 2);

  Future<void> executeSequence(List<_ScannerOp> ops) async {
    await resetTrialState();

    // Tracks current files physically on disk: path -> (size, mtimeMs)
    final diskSigByPath = <String, String>{};
    // Tracks expected active DB state after the last full/partial scan:
    // path -> (id, favorite, sig)
    final trackedByPath = <String, ({int id, bool fav, String sig})>{};
    // Tracks unambiguous renames executed since the last scan:
    // dstPath -> (srcPath, expectedId, expectedFav, sig)
    final pendingUnambiguousRenames =
        <String, ({String srcPath, int id, bool fav, String sig})>{};
    // Tracks exact copies executed since the last scan whose source is still alive:
    // dstPath -> (srcPath, srcId)
    final pendingCopies = <String, ({String srcPath, int srcId})>{};

    for (final op in ops) {
      switch (op) {
        case _OpCreate(:final slot, :final payloadIndex, :final mtimeBucket):
          final path = slotPath(slot);
          if (diskSigByPath.containsKey(path)) break;
          final file = File(path);
          final bytes = payloads[payloadIndex % payloads.length];
          await file.writeAsBytes(bytes);
          await file.setLastModified(bucketTime(mtimeBucket));
          final stat = await file.stat();
          diskSigByPath[path] =
              '${stat.size}:${stat.modified.millisecondsSinceEpoch}';

        case _OpExactCopy(:final srcSlot, :final dstSlot):
          if (srcSlot == dstSlot) break;
          final srcPath = slotPath(srcSlot);
          final dstPath = slotPath(dstSlot);
          if (!diskSigByPath.containsKey(srcPath) ||
              diskSigByPath.containsKey(dstPath)) {
            break;
          }
          final srcFile = File(srcPath);
          final dstFile = File(dstPath);
          final srcStat = await srcFile.stat();
          await dstFile.writeAsBytes(await srcFile.readAsBytes());
          await dstFile.setLastModified(srcStat.modified);
          final dstStat = await dstFile.stat();
          diskSigByPath[dstPath] =
              '${dstStat.size}:${dstStat.modified.millisecondsSinceEpoch}';
          final trackedSrc = trackedByPath[srcPath];
          if (trackedSrc != null) {
            pendingCopies[dstPath] = (srcPath: srcPath, srcId: trackedSrc.id);
          }

        case _OpTrueRename(:final srcSlot, :final dstSlot):
          if (srcSlot == dstSlot) break;
          final srcPath = slotPath(srcSlot);
          final dstPath = slotPath(dstSlot);
          if (!diskSigByPath.containsKey(srcPath) ||
              diskSigByPath.containsKey(dstPath)) {
            break;
          }
          final srcFile = File(srcPath);
          final srcStat = await srcFile.stat();
          final renamed = await srcFile.rename(dstPath);
          await renamed.setLastModified(srcStat.modified);
          final renamedStat = await renamed.stat();
          final sig =
              '${renamedStat.size}:${renamedStat.modified.millisecondsSinceEpoch}';
          diskSigByPath.remove(srcPath);
          diskSigByPath[dstPath] = sig;

          final trackedSrc = trackedByPath[srcPath];
          if (trackedSrc != null && trackedSrc.sig == sig) {
            pendingUnambiguousRenames[dstPath] = (
              srcPath: srcPath,
              id: trackedSrc.id,
              fav: trackedSrc.fav,
              sig: sig,
            );
          }

        case _OpDelete(:final slot):
          final path = slotPath(slot);
          if (!diskSigByPath.containsKey(path)) break;
          await File(path).delete();
          diskSigByPath.remove(path);
          pendingUnambiguousRenames.remove(path);
          pendingCopies.remove(path);

        case _OpModifyInPlace(:final slot, :final payloadIndex, :final mtimeBucket):
          final path = slotPath(slot);
          if (!diskSigByPath.containsKey(path)) break;
          final file = File(path);
          await file.writeAsBytes(payloads[payloadIndex % payloads.length]);
          await file.setLastModified(bucketTime(mtimeBucket));
          final stat = await file.stat();
          diskSigByPath[path] =
              '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
          pendingUnambiguousRenames.remove(path);

        case _OpToggleFavorite(:final slot):
          final path = slotPath(slot);
          final tracked = trackedByPath[path];
          if (tracked == null || !diskSigByPath.containsKey(path)) break;
          final nextFav = await dataSource.toggleFavorite(tracked.id);
          expect(nextFav, equals(!tracked.fav));
          trackedByPath[path] = (
            id: tracked.id,
            fav: nextFav,
            sig: tracked.sig,
          );
          await assertFavoriteProjectionAuthority();

        case _OpPartialRescan(:final omittedSlot):
          final omittedPath = slotPath(omittedSlot);
          final partialFiles = [
            for (final path in diskSigByPath.keys)
              if (path != omittedPath) File(path),
          ];
          await scanner.startScanning(
            galleryRoot,
            checkConsistency: true,
            fileSnapshot: partialFiles,
          );

          // Any existing file omitted from partial snapshot MUST stay active
          // with its original ID and favorite projection intact!
          if (diskSigByPath.containsKey(omittedPath) &&
              trackedByPath.containsKey(omittedPath)) {
            final before = trackedByPath[omittedPath]!;
            expect(
              await dataSource.getImageIdByPath(omittedPath),
              equals(before.id),
              reason: 'partial snapshot must not tombstone existing file $omittedPath',
            );
            expect(await dataSource.isFavorite(before.id), equals(before.fav));
          }
          await assertFavoriteProjectionAuthority();
          // Refresh tracked view for files that WERE scanned in the partial pass.
          for (final path in diskSigByPath.keys) {
            final id = await dataSource.getImageIdByPath(path);
            if (id != null) {
              trackedByPath[path] = (
                id: id,
                fav: await dataSource.isFavorite(id),
                sig: diskSigByPath[path]!,
              );
            }
          }
          for (final path in trackedByPath.keys.toList()) {
            if (!diskSigByPath.containsKey(path)) {
              trackedByPath.remove(path);
            }
          }
          pendingUnambiguousRenames.clear();
          pendingCopies.clear();

        case _OpRescan(:final checkConsistency):
          // Snapshot signature multiplicity BEFORE scanning to know which
          // renames are strictly unambiguous!
          final trackedSigCounts = <String, int>{};
          for (final rec in trackedByPath.values) {
            trackedSigCounts.update(rec.sig, (c) => c + 1, ifAbsent: () => 1);
          }
          final newDiskSigCounts = <String, int>{};
          for (final entry in diskSigByPath.entries) {
            if (!trackedByPath.containsKey(entry.key)) {
              newDiskSigCounts.update(
                entry.value,
                (c) => c + 1,
                ifAbsent: () => 1,
              );
            }
          }

          final preScanTracked = Map<String, ({int id, bool fav, String sig})>.of(
            trackedByPath,
          );

          await scanner.startScanning(
            galleryRoot,
            checkConsistency: checkConsistency,
          );

          // 1. Every live file on disk now has an active, strictly unique ID.
          final liveIds = <int>{};
          for (final path in diskSigByPath.keys) {
            final id = await dataSource.getImageIdByPath(path);
            expect(id, isNotNull, reason: 'live file $path missing from DB');
            expect(
              liveIds.add(id!),
              isTrue,
              reason: 'duplicate active ID $id shared across distinct files',
            );
            final record = await dataSource.getImageById(id);
            expect(record, isNotNull);
            expect(record!.isDeleted, isFalse);
          }

          // 2. When checkConsistency=true, deleted disk files are absent from active lookup.
          if (checkConsistency) {
            for (final oldPath in preScanTracked.keys) {
              if (!diskSigByPath.containsKey(oldPath)) {
                expect(await dataSource.getImageIdByPath(oldPath), isNull);
              }
            }
          }

          // 3. Surviving paths NEVER lose their ID or favorite status across rescans
          //    (even after in-place file modification!).
          for (final entry in preScanTracked.entries) {
            final path = entry.key;
            if (!diskSigByPath.containsKey(path)) continue;
            final afterId = await dataSource.getImageIdByPath(path);
            expect(
              afterId,
              equals(entry.value.id),
              reason: 'surviving file $path changed ID',
            );
            expect(
              await dataSource.isFavorite(entry.value.id),
              equals(entry.value.fav),
              reason: 'rescan wiped favorite status for surviving file $path',
            );
          }

          // 4. Exact copy while source survives NEVER steals source ID or favorite.
          for (final entry in pendingCopies.entries) {
            final dstPath = entry.key;
            final info = entry.value;
            if (!diskSigByPath.containsKey(dstPath) ||
                !diskSigByPath.containsKey(info.srcPath)) {
              continue;
            }
            if (preScanTracked.containsKey(dstPath)) continue;
            final dstId = await dataSource.getImageIdByPath(dstPath);
            expect(dstId, isNotNull);
            expect(
              dstId,
              isNot(equals(info.srcId)),
              reason: 'copy $dstPath stole ID ${info.srcId} from ${info.srcPath}',
            );
            expect(await dataSource.isFavorite(dstId!), isFalse);
          }

          // 5. Strictly unambiguous true rename preserves ID, clears is_deleted,
          //    and preserves favorite status!
          for (final entry in pendingUnambiguousRenames.entries) {
            final dstPath = entry.key;
            final info = entry.value;
            final isStrictlyUnambiguous =
                diskSigByPath.containsKey(dstPath) &&
                !diskSigByPath.containsKey(info.srcPath) &&
                !preScanTracked.containsKey(dstPath) &&
                trackedSigCounts[info.sig] == 1 &&
                newDiskSigCounts[info.sig] == 1;
            if (!isStrictlyUnambiguous) continue;
            final afterId = await dataSource.getImageIdByPath(dstPath);
            expect(
              afterId,
              equals(info.id),
              reason: 'unambiguous rename ${info.srcPath} -> $dstPath lost ID',
            );
            final record = await dataSource.getImageById(info.id);
            expect(record, isNotNull);
            expect(record!.isDeleted, isFalse);
            expect(record.isFavorite, equals(info.fav));
            expect(await dataSource.isFavorite(info.id), equals(info.fav));
          }

          // 6. Dual-projection favorite authority holds everywhere.
          await assertFavoriteProjectionAuthority();

          // Update model tracked state from committed DB truth.
          trackedByPath.clear();
          for (final entry in diskSigByPath.entries) {
            final id = (await dataSource.getImageIdByPath(entry.key))!;
            trackedByPath[entry.key] = (
              id: id,
              fav: await dataSource.isFavorite(id),
              sig: entry.value,
            );
          }
          pendingUnambiguousRenames.clear();
          pendingCopies.clear();
      }
    }
  }

  group('GalleryStreamScanner identity and favorite projection state machine', () {
    test(
      'randomized filesystem mutations preserve Wave 0B identity, copy/rename, '
      'partial-snapshot, and favorite projection invariants',
      () async {
        await checkPropertyAsync<List<_ScannerOp>>(
          description: 'GalleryStreamScanner Wave 0B identity state machine',
          pinnedExamples: const [
            // Pinned #1: exact copy with identical size/mtime must not steal ID or favorite.
            [
              _OpCreate(0, 0, 1),
              _OpRescan(checkConsistency: true),
              _OpToggleFavorite(0),
              _OpExactCopy(0, 1),
              _OpRescan(checkConsistency: true),
            ],
            // Pinned #2: genuine rename under checkConsistency=true clears is_deleted=0.
            [
              _OpCreate(0, 1, 2),
              _OpRescan(checkConsistency: true),
              _OpToggleFavorite(0),
              _OpTrueRename(0, 2),
              _OpRescan(checkConsistency: true),
            ],
            // Pinned #3: in-place modification + rescan preserves ID and favorite.
            [
              _OpCreate(0, 0, 1),
              _OpRescan(checkConsistency: true),
              _OpToggleFavorite(0),
              _OpModifyInPlace(0, 2, 5),
              _OpRescan(checkConsistency: true),
            ],
            // Pinned #4: partial snapshot omitting an existing file preserves its ID and favorite.
            [
              _OpCreate(0, 0, 1),
              _OpCreate(1, 1, 2),
              _OpRescan(checkConsistency: true),
              _OpToggleFavorite(0),
              _OpPartialRescan(0),
              _OpRescan(checkConsistency: true),
            ],
          ],
          generate: (rng, size) {
            const slots = 5;
            final ops = <_ScannerOp>[
              // Always start with 2 indexed files so subsequent ops hit rich states.
              _OpCreate(0, rng.nextInt(3), rng.nextInt(4)),
              _OpCreate(1, rng.nextInt(3), rng.nextInt(4)),
              const _OpRescan(checkConsistency: true),
            ];
            final extraOps = 4 + rng.nextInt(7);
            for (var i = 0; i < extraOps; i++) {
              final pick = rng.nextInt(8);
              switch (pick) {
                case 0:
                  ops.add(
                    _OpCreate(
                      rng.nextInt(slots),
                      rng.nextInt(payloads.length),
                      rng.nextInt(6),
                    ),
                  );
                case 1:
                  ops.add(
                    _OpExactCopy(rng.nextInt(slots), rng.nextInt(slots)),
                  );
                case 2:
                  ops.add(
                    _OpTrueRename(rng.nextInt(slots), rng.nextInt(slots)),
                  );
                case 3:
                  ops.add(_OpDelete(rng.nextInt(slots)));
                case 4:
                  ops.add(
                    _OpModifyInPlace(
                      rng.nextInt(slots),
                      rng.nextInt(payloads.length),
                      rng.nextInt(6),
                    ),
                  );
                case 5:
                  ops.add(_OpToggleFavorite(rng.nextInt(slots)));
                case 6:
                  ops.add(_OpRescan(checkConsistency: rng.nextBool()));
                default:
                  ops.add(_OpPartialRescan(rng.nextInt(slots)));
              }
            }
            ops.add(const _OpRescan(checkConsistency: true));
            return ops;
          },
          shrink: shrinkList,
          runs: 14,
          property: executeSequence,
        );
      },
    );

    test(
      'GalleryImageFiles.list tolerates inaccessible non-root subdirectories '
      'and reports every skipped directory accurately',
      () async {
        const imageExts = ['.png', '.jpg', '.jpeg', '.webp'];
        const nonImageExts = ['.txt', '.json', '.tmp'];

        await checkPropertyAsync<_VirtualTreeScenario>(
          description: 'GalleryImageFiles partial/inaccessible enumeration oracle',
          pinnedExamples: const [
            (
              visibleDirs: ['a', 'a/nested', 'b'],
              hiddenDirs: ['.secret'],
              inaccessibleDirs: {'a/nested'},
              files: [
                (dir: '', fileName: 'root.png'),
                (dir: 'a', fileName: 'ok.webp'),
                (dir: 'a/nested', fileName: 'blocked.png'),
                (dir: 'b', fileName: 'other.jpg'),
                (dir: '.secret', fileName: 'hidden.png'),
              ],
            ),
          ],
          generate: (rng, size) {
            final topCount = 1 + rng.nextInt(4);
            final visibleDirs = <String>[];
            for (var i = 0; i < topCount; i++) {
              final d = 'dir_$i';
              visibleDirs.add(d);
              if (rng.nextBool()) visibleDirs.add('$d/sub_$i');
            }
            final hiddenDirs = [
              if (rng.nextBool()) '.hidden',
              if (rng.nextBool()) '${visibleDirs.first}/.cache',
            ];
            final inaccessible = <String>{
              for (final d in visibleDirs)
                if (rng.nextInt(3) == 0) d,
            };
            final allDirs = ['', ...visibleDirs, ...hiddenDirs];
            final files = <({String dir, String fileName})>[];
            final fileCount = 3 + rng.nextInt(8);
            for (var i = 0; i < fileCount; i++) {
              final dir = allDirs[rng.nextInt(allDirs.length)];
              final ext = rng.nextInt(4) == 0
                  ? nonImageExts[rng.nextInt(nonImageExts.length)]
                  : imageExts[rng.nextInt(imageExts.length)];
              files.add((dir: dir, fileName: 'f_$i$ext'));
            }
            return (
              visibleDirs: visibleDirs,
              hiddenDirs: hiddenDirs,
              inaccessibleDirs: inaccessible,
              files: files,
            );
          },
          runs: 60,
          property: (scenario) async {
            final rootPath = p.normalize(p.join(galleryRoot.path, 'vtree'));

            // Build parent -> direct children map for the virtual filesystem.
            final childrenByDir = <String, List<FileSystemEntity>>{rootPath: []};
            String absDir(String rel) =>
                rel.isEmpty ? rootPath : p.normalize(p.join(rootPath, rel));

            for (final rel in [...scenario.visibleDirs, ...scenario.hiddenDirs]) {
              final full = absDir(rel);
              final parent = p.dirname(full);
              childrenByDir.putIfAbsent(full, () => []);
              childrenByDir.putIfAbsent(parent, () => []).add(Directory(full));
            }
            for (final f in scenario.files) {
              final parent = absDir(f.dir);
              childrenByDir
                  .putIfAbsent(parent, () => [])
                  .add(File(p.join(parent, f.fileName)));
            }

            final inaccessibleAbs = {
              for (final rel in scenario.inaccessibleDirs) absDir(rel),
            };

            final incompleteReported = <String>{};
            final lister = GalleryImageFiles(
              listDirectory: (dir) {
                final normalized = p.normalize(dir.path);
                if (inaccessibleAbs.contains(normalized)) {
                  return Stream<FileSystemEntity>.error(
                    FileSystemException('Access denied', normalized),
                  );
                }
                return Stream<FileSystemEntity>.fromIterable(
                  childrenByDir[normalized] ?? const [],
                );
              },
            );

            final listed = await lister.list(
              Directory(rootPath),
              onIncompleteDirectory: (dir) =>
                  incompleteReported.add(p.normalize(dir.path)),
            );

            // Compute independent oracle of reachable accessible visible files
            // and reachable failing visible dirs.
            bool isReachableWithoutBlockedAncestor(String relDir) {
              if (relDir.isEmpty) return true;
              final parts = relDir.split('/');
              var prefix = '';
              for (var i = 0; i < parts.length; i++) {
                if (parts[i].startsWith('.')) return false;
                prefix = prefix.isEmpty ? parts[i] : '$prefix/${parts[i]}';
                if (i < parts.length - 1 &&
                    scenario.inaccessibleDirs.contains(prefix)) {
                  return false;
                }
              }
              return true;
            }

            final expectedIncomplete = {
              for (final rel in scenario.inaccessibleDirs)
                if (isReachableWithoutBlockedAncestor(rel)) absDir(rel),
            };
            final expectedFiles = <String>{};
            for (final f in scenario.files) {
              if (!isReachableWithoutBlockedAncestor(f.dir)) continue;
              if (scenario.inaccessibleDirs.contains(f.dir)) continue;
              final full = p.normalize(p.join(absDir(f.dir), f.fileName));
              if (GalleryImageFiles.accepts(rootPath, full)) {
                expectedFiles.add(full);
              }
            }

            expect(incompleteReported, equals(expectedIncomplete));
            expect(
              listed.map((f) => p.normalize(f.path)).toSet(),
              equals(expectedFiles),
            );
          },
        );
      },
    );
  });
}
