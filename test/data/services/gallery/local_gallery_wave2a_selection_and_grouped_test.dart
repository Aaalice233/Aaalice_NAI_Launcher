import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/gallery/gallery_index_admission.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_query.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_repository.dart';
import 'package:nai_launcher/data/services/gallery/unified_gallery_service.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/utils/image_date_grouping.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/gallery_database_sandbox.dart';

class _FixedGalleryService extends GalleryService {
  _FixedGalleryService(this._fixed);

  final LocalGalleryService _fixed;

  @override
  LocalGalleryService build() => _fixed;

  @override
  Future<void> ensureInitialized() async {}
}

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_wave2a_sel_grouped_');

  group('O(N+S) bulk selection path resolution', () {
    test(
      'resolveTrackedPaths preserves caller order, path aliases, duplicates, and untracked fallback',
      () async {
        final ds = sandbox.dataSource;
        final repo = LocalGalleryRepository(dataSource: ds);
        final fs = GalleryFilterService(
          ds,
          getRootPath: () async => sandbox.root.path,
        );
        final query = LocalGalleryQuery(repository: repo, filterService: fs);

        final f1 = File(p.join(sandbox.root.path, 'SubA', 'First.png'))
          ..createSync(recursive: true)
          ..writeAsBytesSync(const [1, 2, 3, 4]);
        final f2 = File(p.join(sandbox.root.path, 'SubB', 'Second.png'))
          ..createSync(recursive: true)
          ..writeAsBytesSync(const [1, 2, 3, 4, 5]);
        query.replaceAll([f1, f2]);

        final alias2 = f2.path.replaceAll('\\', '/').toLowerCase();
        final alias1 = f1.path.replaceAll('\\', '/');
        final untracked = p.join(sandbox.root.path, 'Untracked.png');

        final resolved = query.resolveTrackedPaths([
          alias2,
          untracked,
          alias1,
          alias2,
        ]);

        expect(
          resolved,
          equals([
            f2.path,
            normalizeGalleryFilePath(untracked),
            f1.path,
            f2.path,
          ]),
        );

        final records = await query.getRecordsByPaths([
          alias2,
          untracked,
          alias1,
        ]);
        expect(records.map((r) => r.path).toList(), equals([f2.path, f1.path]));
        expect(records[0].size, 5);
        expect(records[1].size, 4);
      },
    );
  });

  group('Lazy grouped view with carried FileStat and on-demand hydration', () {
    test(
      'findGalleryFiles carries FileStat and grouped view hydrates initial window lazily',
      () async {
        final ds = sandbox.dataSource;
        final galleryDir = await Directory(
          p.join(sandbox.root.path, 'gallery'),
        ).create(recursive: true);

        // Create 85 files spanning Today, Yesterday, and Earlier.
        final now = DateTime.now();
        final todayBase = DateTime(now.year, now.month, now.day, 10, 0);
        final yesterdayBase = todayBase.subtract(const Duration(days: 1));
        final earlierBase = todayBase.subtract(const Duration(days: 15));

        final createdFiles = <File>[];
        for (var i = 0; i < 85; i++) {
          final file = File(
            p.join(galleryDir.path, 'img_${i.toString().padLeft(3, '0')}.png'),
          );
          await file.writeAsBytes(List<int>.filled(100 + i, i % 250));
          final ts = i < 10
              ? todayBase.subtract(Duration(minutes: i))
              : i < 25
              ? yesterdayBase.subtract(Duration(minutes: i))
              : earlierBase.subtract(Duration(minutes: i));
          await file.setLastModified(ts);
          createdFiles.add(file);

          // Index every file EXCEPT #70 (unindexed file edge case!).
          if (i != 70) {
            final stat = file.statSync();
            final id = await ds.upsertImage(
              filePath: file.path,
              fileName: p.basename(file.path),
              fileSize: stat.size,
              modifiedAt: stat.modified,
              createdAt: stat.modified,
              metadataStatus: MetadataStatus.success,
            );
            await ds.upsertMetadata(
              id,
              NaiImageMetadata(prompt: 'prompt_$i', seed: 1000 + i, steps: 28),
            );
            if (i == 5 || i == 75) {
              await ds.toggleFavorite(id);
            }
          }
        }

        final repo = LocalGalleryRepository(dataSource: ds);
        final listed = await repo.findGalleryFiles(galleryDir.path);
        expect(listed, hasLength(85));
        expect(listed.every((f) => f is GalleryListedFile), isTrue);

        final filterService = GalleryFilterService(
          ds,
          getRootPath: () async => galleryDir.path,
        );
        final query = LocalGalleryQuery(
          repository: repo,
          filterService: filterService,
        )..replaceAll(listed);

        // Build a LocalGalleryServiceImpl-compatible wrapper exposing
        // GroupedGallerySummarySource backed by our test directory.
        final service = _TestGroupedGalleryService(
          query: query,
          repository: repo,
        );

        final container = ProviderContainer(
          overrides: [
            galleryServiceProvider.overrideWith(
              () => _FixedGalleryService(service),
            ),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(localGalleryNotifierProvider.notifier);
        await notifier.initialize();
        await notifier.setGroupedView(true);

        final groupedState = container.read(localGalleryNotifierProvider);
        expect(groupedState.isGroupedView, isTrue);
        expect(groupedState.isGroupedLoading, isFalse);
        expect(groupedState.groupedImages, hasLength(85));

        // Group counts and descending order match exact timestamps.
        final groups = groupImagesByDate(groupedState.groupedImages, now);
        final countByGroup = {
          for (final g in groups) g.category: g.images.length,
        };
        expect(countByGroup[ImageDateGroup.today], 10);
        expect(countByGroup[ImageDateGroup.yesterday], 15);
        expect(countByGroup[ImageDateGroup.earlier], 60);

        // Initial window (0..59) was hydrated eagerly with rich metadata & favorites.
        expect(groupedState.groupedImages[5].isFavorite, isTrue);
        expect(groupedState.groupedImages[5].metadata?.prompt, 'prompt_5');

        // Tail records (60..84) remain lightweight summaries until visible!
        expect(groupedState.groupedImages[75].metadata, isNull);
        expect(groupedState.groupedImages[75].isFavorite, isFalse);

        // Select-all still sees all 85 filtered paths.
        expect(await notifier.getFilteredImagePaths(), hasLength(85));

        // Lazily hydrate visible tail records (including indexed #75 & unindexed #70).
        await notifier.hydrateGroupedPaths([
          groupedState.groupedImages[70].path,
          groupedState.groupedImages[75].path,
        ]);

        final afterHydrate = container.read(localGalleryNotifierProvider);
        expect(afterHydrate.groupedImages[75].isFavorite, isTrue);
        expect(afterHydrate.groupedImages[75].metadata?.prompt, 'prompt_75');
        // Unindexed #70 stays intact with its file size & modifiedAt.
        expect(afterHydrate.groupedImages[70].metadata, isNull);
        expect(afterHydrate.groupedImages[70].size, 170);

        // Toggling favorite in grouped view updates groupedImages immediately.
        await notifier.toggleFavorite(afterHydrate.groupedImages[75].path);
        expect(
          container.read(localGalleryNotifierProvider).groupedImages[75].isFavorite,
          isFalse,
        );
      },
    );
  });
}

class _TestGroupedGalleryService
    implements LocalGalleryService, GroupedGallerySummarySource {
  _TestGroupedGalleryService({
    required this.query,
    required this.repository,
  });

  final LocalGalleryQuery query;
  final LocalGalleryRepository repository;

  @override
  bool get isInitialized => true;
  @override
  int get filteredCount => query.filteredCount;
  @override
  int get totalCount => query.totalCount;
  @override
  FilterCriteria get currentFilter => query.currentFilter;
  @override
  int imageCountInFolder(String path) => query.folderCounts.countIn(path);
  @override
  Future<List<File>> initialize() async => query.allFiles;
  @override
  Future<List<LocalImageRecord>> getPage(int page, {int? pageSize}) =>
      query.getPage(page, pageSize: pageSize);
  @override
  Future<LocalGalleryQueryPage> queryPage({
    required int page,
    int pageSize = 50,
    FilterCriteria criteria = const FilterCriteria(),
    bool includeFilePathMatches = false,
  }) => query.queryPage(
    page: page,
    pageSize: pageSize,
    criteria: criteria,
    includeFilePathMatches: includeFilePathMatches,
  );
  @override
  Future<List<LocalImageRecord>> getGroupedImageSummaries() =>
      query.getGroupedImageSummaries();
  @override
  Future<List<LocalImageRecord>> getRecordsByPaths(List<String> paths) =>
      query.getRecordsByPaths(paths);
  @override
  Future<List<String>> getFilteredImagePaths() async =>
      query.getFilteredImagePaths();
  @override
  Future<int?> getImageIdByPath(String filePath) =>
      repository.getImageIdByPath(query.resolveTrackedPath(filePath));
  @override
  Future<void> applyFilter(FilterCriteria criteria) =>
      query.applyFilter(criteria);
  @override
  Future<bool> toggleFavorite(String filePath) =>
      repository.toggleFavorite(query.resolveTrackedPath(filePath));
  @override
  Future<bool> isFavorite(String filePath) =>
      repository.isFavorite(query.resolveTrackedPath(filePath));
  @override
  Future<int> getFavoriteCount() => repository.getFavoriteCount();
  @override
  Future<NaiImageMetadata?> getMetadata(String filePath) =>
      repository.getMetadata(filePath);
  @override
  Future<void> refresh({bool scan = true}) async {}
  @override
  Future<GalleryIndexAdmission> addNewImageImmediately(
    String filePath, {
    NaiImageMetadata? metadata,
  }) async => GalleryIndexAdmission.added;
  @override
  Future<int> removeDeletedImagesImmediately(List<String> filePaths) async =>
      query.removePaths(filePaths).length;
  @override
  Future<void> setSearchQuery(String queryText) =>
      applyFilter(currentFilter.copyWith(searchQuery: queryText));
  @override
  Future<void> setDateRange(DateTime? start, DateTime? end) =>
      applyFilter(currentFilter.copyWith(dateStart: start, dateEnd: end));
  @override
  Future<void> setShowFavoritesOnly(bool value) =>
      applyFilter(currentFilter.copyWith(showFavoritesOnly: value));
  @override
  Future<void> setPageSize(int size) async => query.setPageSize(size);
  @override
  Future<void> clearFilters() => applyFilter(const FilterCriteria());
  @override
  Future<void> dispose() async {}
}
