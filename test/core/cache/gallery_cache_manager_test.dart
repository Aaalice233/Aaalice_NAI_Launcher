import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/cache/gallery_cache_manager.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/models/gallery/gallery_statistics.dart';
import 'package:nai_launcher/data/services/statistics_cache_service.dart';

import '../../helpers/gallery_statistics_probe.dart';

GalleryStatistics _statistics(int totalImages) => GalleryStatistics(
  totalImages: totalImages,
  totalSizeBytes: 0,
  averageFileSizeBytes: 0,
  calculatedAt: DateTime(2026),
);

void main() {
  final manager = GalleryCacheManager();
  final statistics = useGalleryStatisticsProbe();

  test('有效期内重复读取复用缓存', () async {
    final first = await manager.getStatistics();
    final second = await manager.getStatistics();

    expect(statistics.computations, 1);
    expect(identical(first, second), isTrue);
    expect(statistics.invalidations, 0);
  });

  test('invalidateStatistics 通知一次，下次读取重新计算', () async {
    await manager.getStatistics();

    manager.invalidateStatistics();
    final refreshed = await manager.getStatistics();

    expect(statistics.invalidations, 1);
    expect(statistics.computations, 2);
    expect(refreshed.l3DatabaseImageCount, 2);
  });

  test('计算期间发生失效时，旧结果不写回缓存', () async {
    final gate = Completer<void>();
    manager.debugSetStatisticsComputerForTesting(() async {
      final count = ++statistics.computations;
      if (count == 1) await gate.future;
      return cacheStatisticsWithImages(count);
    });

    final stale = manager.getStatistics();
    manager.invalidateStatistics();
    gate.complete();
    expect((await stale).l3DatabaseImageCount, 1);

    final next = await manager.getStatistics();

    expect(statistics.computations, 2);
    expect(next.l3DatabaseImageCount, 2);
  });

  test('重置统计通知监听者并重新计算', () async {
    await manager.getStatistics();

    await manager.resetStatistics();
    await manager.getStatistics();

    expect(statistics.invalidations, 1);
    expect(statistics.computations, 2);
  });

  group('已入库元数据被就地改写', () {
    late Directory hiveDirectory;

    setUp(() async {
      StatisticsCacheService.resetPendingInvalidationForTesting();
      hiveDirectory = await Directory.systemTemp.createTemp(
        'gallery_cache_manager_',
      );
      Hive.init(hiveDirectory.path);
    });

    tearDown(() async {
      StatisticsCacheService.resetPendingInvalidationForTesting();
      await Hive.close();
      // Windows 上 Hive 句柄可能晚一点才释放
      for (var attempt = 0; attempt < 5; attempt++) {
        try {
          await hiveDirectory.delete(recursive: true);
          return;
        } on FileSystemException {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    });

    test('通知统计监听者，并清除已打开的持久化统计缓存', () async {
      final box = await Hive.openBox(StorageKeys.statisticsCacheBox);
      await box.put(StorageKeys.statisticsCacheData, '{}');
      await box.put(StorageKeys.statisticsCacheMetadata, '{}');
      await manager.getStatistics();

      await manager.invalidateRewrittenMetadata();
      await manager.getStatistics();

      expect(statistics.invalidations, 1);
      expect(statistics.computations, 2);
      expect(box.containsKey(StorageKeys.statisticsCacheData), isFalse);
      expect(box.containsKey(StorageKeys.statisticsCacheMetadata), isFalse);
    });

    test('盒子还没打开时记下待清除，打开后读不到上次留下的旧缓存', () async {
      // 上次运行留在磁盘上的统计缓存
      await Hive.openBox(StorageKeys.statisticsCacheBox);
      await StatisticsCacheService().saveCache(_statistics(10), 10);
      await Hive.box(StorageKeys.statisticsCacheBox).close();

      await manager.invalidateRewrittenMetadata();

      expect(statistics.invalidations, 1);
      expect(Hive.isBoxOpen(StorageKeys.statisticsCacheBox), isFalse);

      final box = await Hive.openBox(StorageKeys.statisticsCacheBox);
      final service = StatisticsCacheService();
      expect(service.isCacheValid(10), isFalse);
      expect(service.getCache(), isNull);
      expect(box.containsKey(StorageKeys.statisticsCacheData), isFalse);
      expect(box.containsKey(StorageKeys.statisticsCacheMetadata), isFalse);
    });

    test('待清除时先保存的新统计不会被补清掉', () async {
      await Hive.openBox(StorageKeys.statisticsCacheBox);
      await StatisticsCacheService().saveCache(_statistics(10), 10);
      await Hive.box(StorageKeys.statisticsCacheBox).close();
      await manager.invalidateRewrittenMetadata();
      await Hive.openBox(StorageKeys.statisticsCacheBox);
      final service = StatisticsCacheService();

      await service.saveCache(_statistics(20), 20);

      expect(service.getCache()!.totalImages, 20);
      expect(service.isCacheValid(20), isTrue);
    });
  });
}
