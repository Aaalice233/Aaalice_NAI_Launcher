import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/exceptions/gallery_exceptions.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';

class _MockGallery extends Mock implements LocalGalleryService {}

void main() {
  test('initializing placeholder exposes safe getters and throws GalleryNotInitializedException', () async {
    final gate = Completer<List<File>>();
    final mock = _MockGallery();
    when(mock.initialize).thenAnswer((_) => gate.future);
    when(mock.dispose).thenAnswer((_) async {});

    final container = ProviderContainer(
      overrides: [
        galleryServiceProvider.overrideWith(
          () => GalleryService(createService: () => mock),
        ),
      ],
    );
    addTearDown(container.dispose);

    final placeholder = container.read(galleryServiceProvider);
    expect(placeholder, isNot(isA<ErrorGalleryService>()));
    expect(placeholder.isInitialized, isFalse);
    expect(placeholder.filteredCount, 0);
    expect(placeholder.totalCount, 0);
    expect(placeholder.currentFilter, const FilterCriteria());
    await placeholder.dispose();

    expect(
      () => placeholder.imageCountInFolder('a'),
      throwsA(isA<GalleryNotInitializedException>()),
    );
    expect(
      () => placeholder.getPage(0),
      throwsA(isA<GalleryNotInitializedException>()),
    );
    expect(
      () => placeholder.getFilteredImagePaths(),
      throwsA(isA<GalleryNotInitializedException>()),
    );
    gate.complete(const []);
  });

  test('ErrorGalleryService preserves safe getters and throws GalleryDatabaseException with message', () async {
    const errorService = ErrorGalleryService(error: 'db init failed');
    expect(errorService.isInitialized, isFalse);
    expect(errorService.filteredCount, 0);
    expect(errorService.totalCount, 0);
    expect(errorService.currentFilter, const FilterCriteria());
    await errorService.dispose();

    final matcher = throwsA(
      isA<GalleryDatabaseException>().having(
        (e) => e.message,
        'message',
        'db init failed',
      ),
    );
    expect(() => errorService.imageCountInFolder('a'), matcher);
    expect(() => errorService.initialize(), matcher);
    expect(() => errorService.getPage(0), matcher);
    expect(() => errorService.queryPage(page: 0), matcher);
    expect(() => errorService.getImageIdByPath('x.png'), matcher);
    expect(() => errorService.applyFilter(const FilterCriteria()), matcher);
    expect(() => errorService.toggleFavorite('x.png'), matcher);
    expect(() => errorService.isFavorite('x.png'), matcher);
    expect(() => errorService.getFavoriteCount(), matcher);
    expect(() => errorService.getMetadata('x.png'), matcher);
    expect(() => errorService.refresh(), matcher);
    expect(() => errorService.addNewImageImmediately('x.png'), matcher);
    expect(() => errorService.removeDeletedImagesImmediately(const []), matcher);
    expect(() => errorService.setSearchQuery('q'), matcher);
    expect(() => errorService.setDateRange(null, null), matcher);
    expect(() => errorService.setShowFavoritesOnly(true), matcher);
    expect(() => errorService.setPageSize(20), matcher);
    expect(() => errorService.clearFilters(), matcher);
    expect(() => errorService.getRecordsByPaths(const []), matcher);
    expect(() => errorService.getFilteredImagePaths(), matcher);
  });
}
