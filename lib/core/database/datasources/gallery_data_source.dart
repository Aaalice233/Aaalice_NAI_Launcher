import 'dart:async';

import '../../../data/models/gallery/gallery_dashboard_snapshot.dart';
import '../../../data/models/gallery/local_image_record.dart'
    show MetadataStatus;
import '../../../data/models/gallery/nai_image_metadata.dart';
import '../../utils/app_logger.dart';
import '../base_data_source.dart';
import '../data_source.dart' show DataSourceHealth, DataSourceType;
import 'gallery_album_repository.dart';
import 'gallery_database_gateway.dart';
import 'gallery_favorite_tag_repository.dart';
import 'gallery_fts_index.dart';
import 'gallery_image_repository.dart';
import 'gallery_metadata_repository.dart';
import 'gallery_model_source_backfill.dart';
import 'gallery_query.dart';
import 'gallery_records.dart';
import 'gallery_schema.dart';
import 'gallery_store_context.dart';

export 'gallery_album_repository.dart';
export 'gallery_database_gateway.dart';
export 'gallery_favorite_tag_repository.dart';
export 'gallery_image_repository.dart';
export 'gallery_metadata_repository.dart';
export 'gallery_query.dart';
export 'gallery_records.dart';
export 'gallery_store_context.dart';

/// Backward-compatible gallery facade.
///
/// Storage behavior lives in mockable repositories composed through a shared
/// gateway and store context. Existing callers can keep using this singleton.
class GalleryDataSource extends EnhancedBaseDataSource {
  static final GalleryDataSource _instance = GalleryDataSource._internal();

  factory GalleryDataSource() => _instance;

  GalleryDataSource._internal() {
    _gateway = EnhancedGalleryDatabaseGateway(this);
    _ftsIndex = GalleryFtsIndex(gateway: _gateway, context: _context);
    _modelBackfill = GalleryModelSourceBackfill(
      gateway: _gateway,
      context: _context,
      ftsIndex: _ftsIndex,
      onRowsCorrected: () async => onIndexedModelsCorrected?.call(),
    );
    _schema = GallerySchema(
      gateway: _gateway,
      context: _context,
      ftsIndex: _ftsIndex,
    );
    _images = SqliteGalleryImageRepository(
      gateway: _gateway,
      context: _context,
    );
    _metadata = SqliteGalleryMetadataRepository(
      gateway: _gateway,
      context: _context,
      images: _images,
      ftsIndex: _ftsIndex,
    );
    _favoriteTags = SqliteGalleryFavoriteTagRepository(
      gateway: _gateway,
      context: _context,
    );
    _albums = SqliteGalleryAlbumRepository(
      gateway: _gateway,
      context: _context,
    );
    _query = SqliteGalleryQuery(
      gateway: _gateway,
      context: _context,
      ftsIndex: _ftsIndex,
    );
  }

  final GalleryStoreContext _context = GalleryStoreContext();
  late final GalleryDatabaseGateway _gateway;
  late final GalleryFtsIndex _ftsIndex;
  late final GalleryModelSourceBackfill _modelBackfill;
  late final GallerySchema _schema;
  late final GalleryImageRepository _images;
  late final GalleryMetadataRepository _metadata;
  late final GalleryFavoriteTagRepository _favoriteTags;
  late final GalleryAlbumRepository _albums;
  late final GalleryQuery _query;

  @override
  String get name => 'gallery';

  @override
  DataSourceType get type => DataSourceType.gallery;

  @override
  Set<String> get dependencies => const {};

  int get dataRevision => _context.dataRevision;

  /// 后台回填按 Source 改写了已入库记录的模型后调用一次。
  ///
  /// 数据层的查询缓存已自行失效；统计等上层缓存由初始化前设置的这个回调负责。
  Future<void> Function()? onIndexedModelsCorrected;

  void clearCache() => _context.clearCache();
  void clearQueryCache() => _context.clearQueryCache();
  Map<String, dynamic> getCacheStatistics() => _context.cacheStatistics;
  List<SlowQueryLog> getSlowQueryLogs() => _context.slowQueryLogs;

  Future<int> upsertImage({
    required String filePath,
    required String fileName,
    required int fileSize,
    int? width,
    int? height,
    double? aspectRatio,
    required DateTime createdAt,
    required DateTime modifiedAt,
    String? resolutionKey,
    MetadataStatus? metadataStatus,
    bool? isFavorite,
    DateTime? lastScannedAt,
  }) => _images.upsertImage(
    filePath: filePath,
    fileName: fileName,
    fileSize: fileSize,
    width: width,
    height: height,
    aspectRatio: aspectRatio,
    createdAt: createdAt,
    modifiedAt: modifiedAt,
    resolutionKey: resolutionKey,
    metadataStatus: metadataStatus,
    isFavorite: isFavorite,
    lastScannedAt: lastScannedAt,
  );

  Future<int?> getImageIdByPath(String filePath) =>
      _images.getImageIdByPath(filePath);
  Future<void> updateFilePath(
    int imageId,
    String newPath, {
    String? newFileName,
  }) => _images.updateFilePath(imageId, newPath, newFileName: newFileName);
  Future<Map<String, int?>> getImageIdsByPaths(
    List<String> filePaths, {
    bool failOnError = false,
  }) => _images.getImageIdsByPaths(filePaths, failOnError: failOnError);
  Future<GalleryImageRecord?> getImageById(int id) => _images.getImageById(id);
  Future<List<GalleryImageRecord>> getImagesByIds(List<int> ids) =>
      _images.getImagesByIds(ids);
  Future<List<GalleryImageSummary>> getImageSummaries() =>
      _images.getImageSummaries();
  Future<List<GalleryImageRecord>> queryImages({
    int limit = 50,
    int offset = 0,
    String orderBy = 'modified_at',
    bool descending = true,
  }) => _images.queryImages(
    limit: limit,
    offset: offset,
    orderBy: orderBy,
    descending: descending,
  );
  Future<List<GalleryImageRecord>> queryFavoriteImages({
    int limit = 50,
    int offset = 0,
    String orderBy = 'modified_at',
    bool descending = true,
  }) => _images.queryFavoriteImages(
    limit: limit,
    offset: offset,
    orderBy: orderBy,
    descending: descending,
  );
  Future<List<String>> getFilePathsByIds(Iterable<int> ids) =>
      _images.getFilePathsByIds(ids);
  Future<void> markAsDeleted(String filePath) =>
      _images.markAsDeleted(filePath);
  Future<List<int>> batchUpsertImages(
    List<GalleryImageRecord> records, {
    int batchSize = 50,
  }) => _images.batchUpsertImages(records, batchSize: batchSize);
  Future<void> batchMarkAsDeleted(List<String> filePaths) =>
      _images.batchMarkAsDeleted(filePaths);
  Future<int> countImages({bool includeDeleted = false}) =>
      _images.countImages(includeDeleted: includeDeleted);
  Future<Map<String, int>> countImagesByMetadataStatus() =>
      _images.countImagesByMetadataStatus();
  Future<({int total, int unparsed})> countImagesForPaths(
    bool Function(String path) accepts,
  ) => _images.countImagesForPaths(accepts);

  Future<void> upsertMetadata(int imageId, NaiImageMetadata metadata) =>
      _metadata.upsertMetadata(imageId, metadata);
  Future<void> batchUpsertMetadata(
    List<MapEntry<int, NaiImageMetadata>> metadataList, {
    int batchSize = 50,
  }) => _metadata.batchUpsertMetadata(metadataList, batchSize: batchSize);
  Future<GalleryMetadataRecord?> getMetadataByImageId(int imageId) =>
      _metadata.getMetadataByImageId(imageId);
  Future<Map<int, GalleryMetadataRecord?>> getMetadataByImageIds(
    List<int> imageIds, {
    bool failOnError = false,
  }) => _metadata.getMetadataByImageIds(imageIds, failOnError: failOnError);

  /// Writes the image row together with its parse result. The row is only
  /// marked [MetadataStatus.success] after the metadata is stored, so an
  /// interrupted write stays [MetadataStatus.transientFailure] and the next
  /// ordinary scan parses the file again.
  Future<int> upsertImageWithMetadata({
    required String filePath,
    required String fileName,
    required int fileSize,
    required DateTime createdAt,
    required DateTime modifiedAt,
    required NaiImageMetadata? metadata,
    required MetadataStatus statusWithoutMetadata,
    DateTime? lastScannedAt,
  }) async {
    if (statusWithoutMetadata == MetadataStatus.success) {
      throw ArgumentError.value(
        statusWithoutMetadata,
        'statusWithoutMetadata',
        'success requires stored metadata',
      );
    }

    final storedMetadata = metadata?.hasData == true ? metadata : null;
    final width = metadata?.width;
    final height = metadata?.height;
    final imageId = await _images.upsertImage(
      filePath: filePath,
      fileName: fileName,
      fileSize: fileSize,
      width: width,
      height: height,
      aspectRatio: width != null && height != null && height > 0
          ? width / height
          : null,
      createdAt: createdAt,
      modifiedAt: modifiedAt,
      resolutionKey: width != null && height != null
          ? '${width}x$height'
          : null,
      metadataStatus: storedMetadata == null
          ? statusWithoutMetadata
          : MetadataStatus.transientFailure,
      lastScannedAt: lastScannedAt,
    );
    if (storedMetadata == null) return imageId;

    // Separate statements instead of a transaction: every pooled connection
    // shares one sqflite isolate, so a cross-message write lock stalls them.
    await _metadata.upsertMetadata(imageId, storedMetadata);
    await _images.updateMetadataStatus(imageId, MetadataStatus.success);
    return imageId;
  }

  Future<bool> toggleFavorite(int imageId) =>
      _favoriteTags.toggleFavorite(imageId);
  Future<bool> isFavorite(int imageId) => _favoriteTags.isFavorite(imageId);
  Future<void> loadFavoritesCache() => _favoriteTags.loadFavoritesCache();
  Future<int> getFavoriteCount() => _favoriteTags.getFavoriteCount();
  Future<List<int>> getFavoriteImageIds() =>
      _favoriteTags.getFavoriteImageIds();
  Future<Map<int, bool>> getFavoritesByImageIds(
    List<int> imageIds, {
    bool failOnError = false,
  }) =>
      _favoriteTags.getFavoritesByImageIds(imageIds, failOnError: failOnError);
  Future<void> addTag(int imageId, String tagName) =>
      _favoriteTags.addTag(imageId, tagName);
  Future<void> removeTag(int imageId, String tagName) =>
      _favoriteTags.removeTag(imageId, tagName);
  Future<List<String>> getImageTags(int imageId) =>
      _favoriteTags.getImageTags(imageId);
  Future<Map<int, List<String>>> getTagsByImageIds(
    List<int> imageIds, {
    bool failOnError = false,
  }) => _favoriteTags.getTagsByImageIds(imageIds, failOnError: failOnError);
  Future<void> setImageTags(int imageId, List<String> tags) =>
      _favoriteTags.setImageTags(imageId, tags);

  GalleryAlbumRepository get albums => _albums;

  Future<List<int>> searchFullText(String query, {int limit = 100}) =>
      _query.searchFullText(query, limit: limit);
  Future<List<int>> searchByFileName(String query, {int limit = 100}) =>
      _query.searchByFileName(query, limit: limit);
  Future<List<int>> searchByMetadataText(String query, {int limit = 100}) =>
      _query.searchByMetadataText(query, limit: limit);
  Future<List<int>> searchByDelimitedTextSegments(
    List<String> segments, {
    int limit = 100,
    List<String>? candidatePaths,
    bool Function()? isCancelled,
  }) => _query.searchByDelimitedTextSegments(
    segments,
    limit: limit,
    candidatePaths: candidatePaths,
    isCancelled: isCancelled,
  );
  Future<List<int>> advancedSearch({
    String? textQuery,
    DateTime? dateStart,
    DateTime? dateEnd,
    bool favoritesOnly = false,
    int? minWidth,
    int? minHeight,
    int? maxWidth,
    int? maxHeight,
    int? minFileSize,
    int? maxFileSize,
    List<String>? metadataStatuses,
    String? model,
    String? sampler,
    int? minSteps,
    int? maxSteps,
    double? minCfgScale,
    double? maxCfgScale,
    String? resolution,
    int limit = 100,
    bool Function()? isCancelled,
  }) => _query.advancedSearch(
    textQuery: textQuery,
    dateStart: dateStart,
    dateEnd: dateEnd,
    favoritesOnly: favoritesOnly,
    minWidth: minWidth,
    minHeight: minHeight,
    maxWidth: maxWidth,
    maxHeight: maxHeight,
    minFileSize: minFileSize,
    maxFileSize: maxFileSize,
    metadataStatuses: metadataStatuses,
    model: model,
    sampler: sampler,
    minSteps: minSteps,
    maxSteps: maxSteps,
    minCfgScale: minCfgScale,
    maxCfgScale: maxCfgScale,
    resolution: resolution,
    limit: limit,
    isCancelled: isCancelled,
  );

  Future<List<GalleryImageRecord>> getAllImages() => _query.getAllImages();
  Future<List<Map<String, dynamic>>> getModelDistribution() =>
      _query.getModelDistribution();
  Future<List<Map<String, dynamic>>> getSamplerDistribution() =>
      _query.getSamplerDistribution();
  Future<GalleryDashboardSnapshot> getDashboardStatistics() =>
      _query.getDashboardStatistics();

  /// 全文索引的后台回填结束后完成；没有待回填时立即完成。
  Future<void> whenFtsIndexSettled() => _ftsIndex.whenRebuildSettled();

  /// 入库记录按 Source 重算模型的后台回填结束后完成；没有待回填时立即完成。
  Future<void> whenModelBackfillSettled() => _modelBackfill.whenSettled();

  @override
  Future<void> doInitialize() async {
    await _schema.initialize();
    await _modelBackfill.prepare();
    unawaited(_ftsIndex.resumePendingRebuild());
    unawaited(_modelBackfill.resumePending());
  }

  @override
  Future<DataSourceHealth> doCheckHealth() => _schema.checkHealth();

  @override
  Future<void> doClear() => _schema.clear();

  @override
  Future<void> doRestore() => _schema.restore();

  @override
  Future<void> doDispose() async {
    await _ftsIndex.stopRebuild();
    await _modelBackfill.stop();
    clearCache();
    AppLogger.i('Gallery data source disposed', 'GalleryDS');
  }
}
