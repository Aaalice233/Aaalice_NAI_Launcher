import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logger/logger.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/database/database_manager.dart';
import 'package:nai_launcher/core/database/database_providers.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/services/bulk_image_state_service.dart';
import 'package:nai_launcher/data/services/bulk_operation_service.dart'
    show BulkOperationService;
import 'package:nai_launcher/presentation/providers/bulk_operation_provider.dart';

import '../../helpers/recording_bulk_gallery_store.dart';

void main() {
  setUp(() => AppLogger.debugSetMinimumLevelForTesting(Level.off));
  tearDown(() => AppLogger.debugSetMinimumLevelForTesting(null));

  const batchSize = BulkImageStateService.readBatchSize;

  ProviderContainer containerWith(RecordingBulkGalleryStore store) {
    final container = ProviderContainer(
      overrides: [
        bulkOperationServiceProvider.overrideWithValue(
          BulkOperationService(store: store),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('跨帧后通过实际服务工厂批量编辑标签和收藏', () async {
    const paths = ['/a.png'];
    final dataSource = _MockGalleryDataSource();
    final databaseManager = _MockDatabaseManager();
    when(
      () => databaseManager.getDataSource<GalleryDataSource>('gallery'),
    ).thenReturn(dataSource);
    when(
      () => dataSource.getImageIdsByPaths(paths),
    ).thenAnswer((_) async => {paths.single: 1});
    when(() => dataSource.getTagsByImageIds([1], failOnError: true)).thenAnswer(
      (_) async => {
        1: ['original'],
      },
    );
    when(
      () => dataSource.setImageTags(1, ['original', 'added']),
    ).thenAnswer((_) async {});
    when(
      () => dataSource.getFavoritesByImageIds([1], failOnError: true),
    ).thenAnswer((_) async => {1: false});
    when(() => dataSource.toggleFavorite(1)).thenAnswer((_) async => true);
    final container = ProviderContainer(
      overrides: [
        databaseManagerProvider.overrideWith((ref) async => databaseManager),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(bulkOperationNotifierProvider.notifier);

    await container.pump();

    final edited = await notifier.bulkEditMetadata(
      paths,
      tagsToAdd: const ['added'],
    );
    final favorited = await notifier.bulkToggleFavorite(
      paths,
      isFavorite: true,
    );

    expect(edited.successfulItems, paths);
    expect(favorited.successfulItems, paths);
    verify(() => dataSource.setImageTags(1, ['original', 'added'])).called(1);
    verify(() => dataSource.toggleFavorite(1)).called(1);
  });

  test('批量编辑标签的读取次数随批次增长而不是随图片数增长', () async {
    const count = batchSize * 2 + 1;
    final paths = _paths(count);
    final store = RecordingBulkGalleryStore()..indexImages(paths);
    final container = containerWith(store);

    final result = await container
        .read(bulkOperationNotifierProvider.notifier)
        .bulkEditMetadata(paths, tagsToAdd: const ['added']);

    final state = container.read(bulkOperationNotifierProvider);
    expect(result.success, count);
    expect(store.idLookupBatchSizes, hasLength(3));
    expect(store.tagReadBatchSizes, hasLength(3));
    expect(state.canUndo, isTrue);
    expect(state.lastResult?.success, count);
  });

  test('撤销与重做按显式目标回放，不再读取原标签', () async {
    final paths = _paths(batchSize + 1);
    final store = RecordingBulkGalleryStore()..indexImages(paths);
    for (final path in paths) {
      store.setTags(path, ['original']);
    }
    final container = containerWith(store);
    final notifier = container.read(bulkOperationNotifierProvider.notifier);

    await notifier.bulkEditMetadata(paths, tagsToAdd: const ['added']);
    expect(store.tagsOf(paths.first), ['original', 'added']);

    final readsAfterEdit = store.tagReadBatchSizes.length;
    await notifier.undo();

    expect(store.tagsOf(paths.first), ['original']);
    expect(store.tagReadBatchSizes, hasLength(readsAfterEdit));
    expect(store.idLookupBatchSizes, hasLength(4));
    expect(container.read(bulkOperationNotifierProvider).canRedo, isTrue);
    expect(container.read(bulkOperationNotifierProvider).hasError, isFalse);

    await notifier.redo();

    expect(store.tagsOf(paths.first), ['original', 'added']);
    expect(store.tagReadBatchSizes, hasLength(readsAfterEdit));
    expect(container.read(bulkOperationNotifierProvider).canUndo, isTrue);
    expect(container.read(bulkOperationNotifierProvider).hasError, isFalse);
  });

  test('撤销快照只包含写入成功的图片', () async {
    final store = RecordingBulkGalleryStore()
      ..indexImages(['/a.png', '/b.png'])
      ..setTags('/a.png', ['original'])
      ..setTags('/b.png', ['original']);
    store.failingTagWriteIds.add(store.idOf('/b.png'));
    final container = containerWith(store);
    final notifier = container.read(bulkOperationNotifierProvider.notifier);

    final result = await notifier.bulkEditMetadata(
      ['/a.png', '/b.png'],
      tagsToAdd: const ['added'],
    );

    expect(result.success, 1);
    expect(result.failed, 1);

    store.failingTagWriteIds.clear();
    store.tagWrites.clear();
    await notifier.undo();

    expect(store.tagWrites.map((write) => write.imageId), [
      store.idOf('/a.png'),
    ]);
    expect(store.tagsOf('/a.png'), ['original']);
  });

  test('撤销或重做没有全部写入时保留这一步，再试一次就能完成', () async {
    const paths = ['/a.png', '/b.png'];
    final store = RecordingBulkGalleryStore()..indexImages(paths);
    final container = containerWith(store);
    final notifier = container.read(bulkOperationNotifierProvider.notifier);
    await notifier.bulkEditMetadata(paths, tagsToAdd: const ['added']);

    for (final (replay, code, target) in [
      (notifier.undo, BulkOperationErrorCode.undoFailed, <String>[]),
      (notifier.redo, BulkOperationErrorCode.redoFailed, ['added']),
    ]) {
      final before = container.read(bulkOperationNotifierProvider);
      store.failingTagWriteIds.add(store.idOf('/b.png'));

      final incomplete = await replay();

      expect(incomplete.error?.code, code);
      expect(incomplete.error?.failedCount, 1);
      final kept = container.read(bulkOperationNotifierProvider);
      expect(kept.canUndo, before.canUndo);
      expect(kept.canRedo, before.canRedo);
      expect(kept.error, incomplete.error);

      store.failingTagWriteIds.clear();
      final retried = await replay();

      expect(retried, (error: null, missing: 0));
      final done = container.read(bulkOperationNotifierProvider);
      expect(done.canUndo, before.canRedo);
      expect(done.canRedo, before.canUndo);
      expect(done.hasError, isFalse);
      expect(paths.map(store.tagsOf), everyElement(target));
    }
  });

  test('图片已移动或删除时照样算撤销完成，不挡住更早的一步', () async {
    final directory = Directory.systemTemp.createTempSync('bulk_undo_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final gone = '${directory.path}${Platform.pathSeparator}gone.png';
    final store = RecordingBulkGalleryStore()..indexImages(['/a.png', gone]);
    final container = containerWith(store);
    final notifier = container.read(bulkOperationNotifierProvider.notifier);
    await notifier.bulkEditMetadata(
      ['/a.png', gone],
      tagsToAdd: const ['first'],
    );
    await notifier.bulkEditMetadata([gone], tagsToAdd: const ['second']);
    store.forgetImage(gone);

    expect(await notifier.undo(), (error: null, missing: 1));
    expect(store.tagsOf('/a.png'), ['first']);

    expect(await notifier.undo(), (error: null, missing: 1));
    expect(store.tagsOf('/a.png'), isEmpty);
    expect(container.read(bulkOperationNotifierProvider).canUndo, isFalse);
  });

  test('批量收藏的撤销与重做复用同一条写入路径', () async {
    final paths = _paths(3);
    final store = RecordingBulkGalleryStore()..indexImages(paths);
    store.markFavorite(paths.first);
    final container = containerWith(store);
    final notifier = container.read(bulkOperationNotifierProvider.notifier);

    final result = await notifier.bulkToggleFavorite(paths, isFavorite: true);

    expect(result.success, 3);
    expect(store.favoriteToggles, hasLength(2));
    expect(paths.every(store.isFavorite), isTrue);

    await notifier.undo();

    expect(store.isFavorite(paths.first), isTrue);
    expect(store.isFavorite(paths[1]), isFalse);
    expect(store.isFavorite(paths[2]), isFalse);

    await notifier.redo();

    expect(paths.every(store.isFavorite), isTrue);
  });
}

List<String> _paths(int count) => [
  for (var i = 0; i < count; i++) '/img_$i.png',
];

class _MockDatabaseManager extends Mock implements DatabaseManager {}

class _MockGalleryDataSource extends Mock implements GalleryDataSource {}
