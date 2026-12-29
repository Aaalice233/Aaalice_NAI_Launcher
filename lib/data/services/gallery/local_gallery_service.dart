import 'dart:io';

import '../../models/gallery/gallery_index_admission.dart';
import '../../models/gallery/local_image_record.dart';
import '../../models/gallery/nai_image_metadata.dart';
import 'gallery_filter_service.dart';

class LocalGalleryQueryPage {
  const LocalGalleryQueryPage({
    required this.records,
    required this.page,
    required this.pageSize,
    required this.totalCount,
  });

  final List<LocalImageRecord> records;
  final int page;
  final int pageSize;
  final int totalCount;

  bool get hasMore => (page + 1) * pageSize < totalCount;
}

abstract class LocalGalleryService {
  bool get isInitialized;
  Future<List<File>> initialize();
  Future<List<LocalImageRecord>> getPage(int page, {int? pageSize});

  /// Queries an independent page over the complete gallery without changing
  /// the shared gallery filter or pagination state.
  Future<LocalGalleryQueryPage> queryPage({
    required int page,
    int pageSize = 50,
    FilterCriteria criteria = const FilterCriteria(),
    bool includeFilePathMatches = false,
  });

  Future<int?> getImageIdByPath(String filePath);
  Future<void> applyFilter(FilterCriteria criteria);
  Future<bool> toggleFavorite(String filePath);
  Future<bool> isFavorite(String filePath);
  Future<int> getFavoriteCount();
  Future<NaiImageMetadata?> getMetadata(String filePath);
  Future<void> refresh({bool scan = true});
  Future<GalleryIndexAdmission> addNewImageImmediately(
    String filePath, {
    NaiImageMetadata? metadata,
  });

  /// Removes files that are already gone from disk without re-enumerating the
  /// gallery root, and returns how many tracked files were dropped.
  Future<int> removeDeletedImagesImmediately(List<String> filePaths);
  int get filteredCount;
  int imageCountInFolder(String path);
  int get totalCount;
  FilterCriteria get currentFilter;
  Future<void> setSearchQuery(String query);
  Future<void> setDateRange(DateTime? start, DateTime? end);
  Future<void> setShowFavoritesOnly(bool value);
  Future<void> setPageSize(int size);
  Future<void> clearFilters();
  Future<void> dispose();

  /// 读不到索引时默认按没有收藏、标签和元数据处理，[failOnError] 为 true 时抛出。
  Future<List<LocalImageRecord>> getRecordsByPaths(
    List<String> paths, {
    bool failOnError = false,
  });

  /// 当前筛选结果的全部图片，元数据只有尺寸；完整记录用 [getRecordsByPaths] 取。
  Future<List<LocalImageRecord>> getFilteredSummaries();
  Future<List<String>> getFilteredImagePaths();
}
