import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';

class _Gallery extends Mock implements LocalGalleryService {}

void main() {
  late _Gallery service;
  late ProviderContainer container;
  late LocalGalleryNotifier gallery;
  final records = [
    for (final name in ['one', 'two'])
      LocalImageRecord(path: '$name.png', size: 1, modifiedAt: DateTime(2026)),
  ];
  LocalGalleryState state() => container.read(localGalleryNotifierProvider);

  setUpAll(() => AppLogger.initialize(isTestEnvironment: true));

  setUp(() async {
    service = _Gallery();
    when(service.dispose).thenAnswer((_) async {});
    when(service.initialize).thenAnswer((_) async => []);
    when(() => service.isInitialized).thenReturn(true);
    when(() => service.totalCount).thenReturn(records.length);
    when(() => service.filteredCount).thenReturn(records.length);
    when(() => service.currentFilter).thenReturn(const FilterCriteria());
    when(
      () => service.applyFilter(const FilterCriteria()),
    ).thenAnswer((_) async {});
    when(
      () => service.getPage(0, pageSize: any(named: 'pageSize')),
    ).thenAnswer((_) async => records);
    when(service.getFilteredSummaries).thenAnswer((_) async => records);
    container = ProviderContainer(
      overrides: [
        galleryServiceProvider.overrideWith(
          () => GalleryService(createService: () => service),
        ),
      ],
    );
    addTearDown(container.dispose);
    gallery = container.read(localGalleryNotifierProvider.notifier);
    await gallery.initialize();
    clearInteractions(service);
  });

  test('打开分组视图只取一次摘要，不逐页读取完整记录', () async {
    await gallery.setGroupedView(true);

    expect(state().groupedImages, records);
    verify(service.getFilteredSummaries).called(1);
    verifyNever(() => service.getPage(any(), pageSize: any(named: 'pageSize')));
  });

  test('分组视图里切换收藏后，分组列表与分页列表一起更新', () async {
    when(() => service.toggleFavorite('two.png')).thenAnswer((_) async => true);
    await gallery.setGroupedView(true);

    await gallery.toggleFavorite('two.png');

    expect(state().groupedImages.map((image) => image.isFavorite), [
      false,
      true,
    ]);
    expect(state().currentImages.map((image) => image.isFavorite), [
      false,
      true,
    ]);
    expect(state().groupedImages.first, same(records.first));
  });

  test('退出分组视图后释放分组列表', () async {
    await gallery.setGroupedView(true);

    await gallery.setGroupedView(false);

    expect(state().groupedImages, isEmpty);
    expect(state().currentImages, records);
  });

  test('摘要读取失败时报错而不是显示空图库，重试后恢复', () async {
    when(service.getFilteredSummaries).thenThrow(StateError('database busy'));
    await gallery.setGroupedView(true);

    expect(state().error?.code, LocalGalleryErrorCode.databaseFailed);
    expect(state().isGroupedLoading, isFalse);

    final gate = Completer<List<LocalImageRecord>>();
    when(service.getFilteredSummaries).thenAnswer((_) => gate.future);
    final retry = gallery.loadGroupedImages();
    expect(state().error, isNull);
    expect(state().isGroupedLoading, isTrue);

    gate.complete(records);
    await retry;
    expect(state().isGroupedLoading, isFalse);
    expect(state().groupedImages, records);
  });
}
