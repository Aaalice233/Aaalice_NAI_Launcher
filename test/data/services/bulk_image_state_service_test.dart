import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/services/bulk_image_state_service.dart';
import 'package:nai_launcher/data/services/bulk_operation_types.dart';

import '../../helpers/gallery_statistics_probe.dart';
import '../../helpers/recording_bulk_gallery_store.dart';

void main() {
  setUp(() => AppLogger.debugSetMinimumLevelForTesting(Level.off));
  tearDown(() => AppLogger.debugSetMinimumLevelForTesting(null));

  const batchSize = BulkImageStateService.readBatchSize;

  group('editTags', () {
    test('已索引图片的读取次数随批次增长而不是随图片数增长', () async {
      const count = batchSize * 2 + 1;
      final store = RecordingBulkGalleryStore()..indexImages(_paths(count));
      final service = BulkImageStateService(store);

      final outcome = await service.editTags(
        _paths(count),
        tagsToAdd: const ['added'],
        tagsToRemove: const [],
      );

      expect(outcome.result.success, count);
      expect(store.idLookupBatchSizes, hasLength(3));
      expect(store.tagReadBatchSizes, hasLength(3));
      expect(
        store.idLookupBatchSizes.every((size) => size <= batchSize),
        isTrue,
      );
      expect(
        store.tagReadBatchSizes.every((size) => size <= batchSize),
        isTrue,
      );
      expect(store.tagWrites, hasLength(count));
    });

    test('原标签一次读回后既作为写入输入也作为撤销快照', () async {
      final store = RecordingBulkGalleryStore()
        ..indexImages(['/a.png', '/b.png'])
        ..setTags('/a.png', ['keep', 'drop'])
        ..setTags('/b.png', ['drop']);
      final service = BulkImageStateService(store);

      final outcome = await service.editTags(
        ['/a.png', '/b.png'],
        tagsToAdd: const ['added'],
        tagsToRemove: const ['drop'],
      );

      expect(store.tagsOf('/a.png'), ['keep', 'added']);
      expect(store.tagsOf('/b.png'), ['added']);
      expect(_assignmentTags(outcome.previous), {
        '/a.png': ['keep', 'drop'],
        '/b.png': ['drop'],
      });
      expect(_assignmentTags(outcome.applied), {
        '/a.png': ['keep', 'added'],
        '/b.png': ['added'],
      });
    });

    test('读取失败只让该批次内的图片失败', () async {
      const count = batchSize + 2;
      final paths = _paths(count);
      final store = RecordingBulkGalleryStore()..indexImages(paths);
      store.failingTagReadIds.add(store.idOf(paths.last));
      final service = BulkImageStateService(store);

      final outcome = await service.editTags(
        paths,
        tagsToAdd: const ['added'],
        tagsToRemove: const [],
      );

      expect(outcome.result.success, batchSize);
      expect(outcome.result.failed, 2);
      expect(outcome.result.errors.first, contains('Failed to edit metadata'));
      expect(outcome.result.successfulItems, paths.take(batchSize).toList());
      expect(store.tagWrites, hasLength(batchSize));
    });

    test('写入失败的图片不进入撤销快照', () async {
      final store = RecordingBulkGalleryStore()
        ..indexImages(['/a.png', '/b.png', '/c.png'])
        ..setTags('/b.png', ['original']);
      store.failingTagWriteIds.add(store.idOf('/b.png'));
      final service = BulkImageStateService(store);

      final outcome = await service.editTags(
        ['/a.png', '/b.png', '/c.png'],
        tagsToAdd: const ['added'],
        tagsToRemove: const [],
      );

      expect(outcome.result.success, 2);
      expect(outcome.result.failed, 1);
      expect(outcome.result.successfulItems, ['/a.png', '/c.png']);
      expect(_assignmentTags(outcome.previous).keys, ['/a.png', '/c.png']);
      expect(_assignmentTags(outcome.applied).keys, ['/a.png', '/c.png']);
      expect(store.tagsOf('/b.png'), ['original']);
    });

    test('进度按顺序上报并以完成态收尾', () async {
      final store = RecordingBulkGalleryStore()
        ..indexImages(['/a.png', '/b.png']);
      final service = BulkImageStateService(store);
      final events = <({int current, int total, String item, bool complete})>[];

      await service.editTags(
        ['/a.png', '/b.png'],
        tagsToAdd: const ['added'],
        tagsToRemove: const [],
        onProgress:
            ({
              required current,
              required total,
              required currentItem,
              required isComplete,
            }) {
              events.add((
                current: current,
                total: total,
                item: currentItem,
                complete: isComplete,
              ));
            },
      );

      expect(events, [
        (current: 0, total: 2, item: '/a.png', complete: false),
        (current: 1, total: 2, item: '/b.png', complete: false),
        (current: 2, total: 2, item: '', complete: true),
      ]);
    });
  });

  group('未索引图片', () {
    final statistics = useGalleryStatisticsProbe();
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('bulk_image_state_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('先按文件属性建立记录，再参与批量读取与写入', () async {
      final file = File('${tempDir.path}${Platform.pathSeparator}new.png')
        ..writeAsBytesSync([1, 2, 3]);
      final store = RecordingBulkGalleryStore()..indexImages(['/a.png']);
      final service = BulkImageStateService(store);

      final outcome = await service.editTags(
        ['/a.png', file.path],
        tagsToAdd: const ['added'],
        tagsToRemove: const [],
      );

      expect(outcome.result.success, 2);
      expect(store.upserts, hasLength(1));
      expect(store.upserts.single.filePath, file.path);
      expect(store.upserts.single.fileName, 'new.png');
      expect(store.upserts.single.fileSize, 3);
      expect(store.tagReadIds, contains(store.idOf(file.path)));
      expect(store.tagsOf(file.path), ['added']);
    });

    test('文件缺失时按项失败，不影响其他图片', () async {
      final missing = '${tempDir.path}${Platform.pathSeparator}missing.png';
      final store = RecordingBulkGalleryStore()..indexImages(['/a.png']);
      final service = BulkImageStateService(store);

      final outcome = await service.editTags(
        ['/a.png', missing],
        tagsToAdd: const ['added'],
        tagsToRemove: const [],
      );

      expect(outcome.result.success, 1);
      expect(outcome.result.failed, 1);
      expect(outcome.result.errors.single, contains('File not found'));
      expect(store.upserts, isEmpty);
    });

    test('回放时写不进去的图与已不在原处的图分开计数', () async {
      final missing = '${tempDir.path}${Platform.pathSeparator}missing.png';
      final store = RecordingBulkGalleryStore()
        ..indexImages(['/a.png', '/b.png']);
      store.failingTagWriteIds.add(store.idOf('/b.png'));
      final service = BulkImageStateService(store);

      final tags = await service.applyTagAssignments([
        for (final path in ['/a.png', '/b.png', missing])
          BulkTagAssignment(path: path, tags: const ['restored']),
      ]);
      final favorites = await service.applyFavoriteAssignments([
        for (final path in ['/a.png', missing])
          BulkFavoriteAssignment(path: path, isFavorite: true),
      ]);

      expect(tags, (failed: 1, missing: 1));
      expect(store.tagsOf('/a.png'), ['restored']);
      expect(favorites, (failed: 0, missing: 1));
      expect(store.isFavorite('/a.png'), isTrue);
    });

    test('一批新建记录只让缓存统计失效一次，未建记录时不失效', () async {
      final first = File('${tempDir.path}${Platform.pathSeparator}first.png')
        ..writeAsBytesSync([1]);
      final second = File('${tempDir.path}${Platform.pathSeparator}second.png')
        ..writeAsBytesSync([2]);
      final store = RecordingBulkGalleryStore()..indexImages(['/a.png']);
      final service = BulkImageStateService(store);

      await service.editTags(
        ['/a.png'],
        tagsToAdd: const ['added'],
        tagsToRemove: const [],
      );
      expect(statistics.invalidations, 0);

      await service.editTags(
        [first.path, second.path],
        tagsToAdd: const ['added'],
        tagsToRemove: const [],
      );

      expect(store.upserts, hasLength(2));
      expect(statistics.invalidations, 1);
    });

    test('重新建立记录的图片仍读回真实收藏状态', () async {
      final file = File('${tempDir.path}${Platform.pathSeparator}known.png')
        ..writeAsBytesSync([1]);
      final store = RecordingBulkGalleryStore();
      store.favoritesForNextUpsert.add(file.path);
      final service = BulkImageStateService(store);

      final outcome = await service.setFavorites([file.path], isFavorite: true);

      expect(outcome.result.success, 1);
      expect(store.favoriteToggles, isEmpty);
      expect(outcome.previous.single.isFavorite, isTrue);
    });
  });

  group('setFavorites', () {
    test('只在状态需要改变时切换，并批量读取原状态', () async {
      const count = batchSize + 1;
      final paths = _paths(count);
      final store = RecordingBulkGalleryStore()..indexImages(paths);
      store.markFavorite(paths.first);
      final service = BulkImageStateService(store);

      final outcome = await service.setFavorites(paths, isFavorite: true);

      expect(outcome.result.success, count);
      expect(store.idLookupBatchSizes, hasLength(2));
      expect(store.favoriteReadBatchSizes, hasLength(2));
      expect(store.favoriteToggles, hasLength(count - 1));
      expect(store.isFavorite(paths.first), isTrue);
      expect(outcome.previous.first.isFavorite, isTrue);
      expect(outcome.previous.last.isFavorite, isFalse);
    });
  });

  group('按显式目标回放', () {
    test('applyTagAssignments 不再读取当前标签', () async {
      final store = RecordingBulkGalleryStore()
        ..indexImages(['/a.png'])
        ..setTags('/a.png', ['current']);
      final service = BulkImageStateService(store);

      final result = await service.applyTagAssignments(const [
        BulkTagAssignment(path: '/a.png', tags: ['restored']),
      ]);

      expect(result, (failed: 0, missing: 0));
      expect(store.tagReadBatchSizes, isEmpty);
      expect(store.idLookupBatchSizes, hasLength(1));
      expect(store.tagsOf('/a.png'), ['restored']);
    });

    test('applyFavoriteAssignments 按目标恢复收藏状态', () async {
      final store = RecordingBulkGalleryStore()
        ..indexImages(['/a.png', '/b.png'])
        ..markFavorite('/a.png');
      final service = BulkImageStateService(store);

      final result = await service.applyFavoriteAssignments(const [
        BulkFavoriteAssignment(path: '/a.png', isFavorite: false),
        BulkFavoriteAssignment(path: '/b.png', isFavorite: true),
      ]);

      expect(result, (failed: 0, missing: 0));
      expect(store.isFavorite('/a.png'), isFalse);
      expect(store.isFavorite('/b.png'), isTrue);
      expect(store.favoriteToggles, hasLength(2));
    });
  });
}

List<String> _paths(int count) => [
  for (var i = 0; i < count; i++) '/img_$i.png',
];

Map<String, List<String>> _assignmentTags(List<BulkTagAssignment> assignments) {
  return {for (final item in assignments) item.path: item.tags};
}
