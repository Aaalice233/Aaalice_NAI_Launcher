import 'package:nai_launcher/data/services/bulk_gallery_store.dart';

/// 内存里的批量读写面，记录每次读写，并可让指定图片读写失败。
class RecordingBulkGalleryStore implements BulkGalleryStore {
  final Map<String, int> _idsByPath = {};
  final Map<int, List<String>> _tagsById = {};
  final Set<int> _favoriteIds = {};
  var _nextId = 1;

  final List<int> idLookupBatchSizes = [];
  final List<int> tagReadBatchSizes = [];
  final List<int> favoriteReadBatchSizes = [];
  final List<int> tagReadIds = [];
  final List<({String filePath, String fileName, int fileSize})> upserts = [];
  final List<({int imageId, List<String> tags})> tagWrites = [];
  final List<int> favoriteToggles = [];

  final Set<int> failingTagReadIds = {};
  final Set<int> failingTagWriteIds = {};

  /// 模拟“记录被重新建立但收藏行仍在”的历史数据
  final Set<String> favoritesForNextUpsert = {};

  void indexImages(List<String> paths) {
    for (final path in paths) {
      final id = _nextId++;
      _idsByPath[path] = id;
    }
  }

  /// 图片移动或删除后，原路径在索引里查不到。
  void forgetImage(String path) => _idsByPath.remove(path);

  void setTags(String path, List<String> tags) {
    _tagsById[idOf(path)] = List<String>.from(tags);
  }

  void markFavorite(String path) => _favoriteIds.add(idOf(path));

  int idOf(String path) => _idsByPath[path]!;

  List<String> tagsOf(String path) => _tagsById[idOf(path)] ?? const [];

  bool isFavorite(String path) => _favoriteIds.contains(idOf(path));

  @override
  Future<Map<String, int?>> getImageIdsByPaths(List<String> filePaths) async {
    idLookupBatchSizes.add(filePaths.length);
    return {for (final path in filePaths) path: _idsByPath[path]};
  }

  @override
  Future<Map<int, List<String>>> getTagsByImageIds(List<int> imageIds) async {
    tagReadBatchSizes.add(imageIds.length);
    tagReadIds.addAll(imageIds);
    if (imageIds.any(failingTagReadIds.contains)) {
      throw StateError('tag read failed');
    }
    return {
      for (final id in imageIds)
        id: List<String>.from(_tagsById[id] ?? const []),
    };
  }

  @override
  Future<Map<int, bool>> getFavoritesByImageIds(List<int> imageIds) async {
    favoriteReadBatchSizes.add(imageIds.length);
    return {for (final id in imageIds) id: _favoriteIds.contains(id)};
  }

  @override
  Future<int> upsertImage({
    required String filePath,
    required String fileName,
    required int fileSize,
    required DateTime createdAt,
    required DateTime modifiedAt,
  }) async {
    upserts.add((filePath: filePath, fileName: fileName, fileSize: fileSize));

    final id = _idsByPath[filePath] ?? _nextId++;
    _idsByPath[filePath] = id;
    if (favoritesForNextUpsert.remove(filePath)) {
      _favoriteIds.add(id);
    }
    return id;
  }

  @override
  Future<void> setImageTags(int imageId, List<String> tags) async {
    if (failingTagWriteIds.contains(imageId)) {
      throw StateError('tag write failed');
    }
    tagWrites.add((imageId: imageId, tags: List<String>.from(tags)));
    _tagsById[imageId] = List<String>.from(tags);
  }

  @override
  Future<bool> toggleFavorite(int imageId) async {
    favoriteToggles.add(imageId);
    if (_favoriteIds.remove(imageId)) return false;
    _favoriteIds.add(imageId);
    return true;
  }
}
