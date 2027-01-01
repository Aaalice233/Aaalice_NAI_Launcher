import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/cache/gallery_cache_manager.dart';
import '../../../core/database/datasources/gallery_data_source.dart';
import '../../../core/exceptions/gallery_exceptions.dart';
import '../../../core/utils/app_logger.dart';
import '../../models/gallery/local_image_record.dart';
import '../../models/gallery/nai_image_metadata.dart';
import '../../repositories/gallery_folder_repository.dart';
import '../image_metadata_service.dart';
import 'gallery_image_files.dart';

/// 图库里的一个图片文件，连同读到它时磁盘上的大小和修改时间。
typedef GalleryFileEntry = ({File file, int size, DateTime modifiedAt});

/// 一次枚举的结果；[unreadDirectories] 没能读全，其中的图可能没列出来。
typedef GalleryListing = ({
  List<GalleryFileEntry> entries,
  List<Directory> unreadDirectories,
});

/// File-system and persistence boundary for the local gallery.
class LocalGalleryRepository {
  LocalGalleryRepository({
    required GalleryDataSource dataSource,
    GalleryImageFiles images = const GalleryImageFiles(),
  }) : _dataSource = dataSource,
       _images = images;

  final GalleryDataSource _dataSource;
  final GalleryImageFiles _images;

  /// 按修改时间从新到旧列出图库里的全部图片。
  Future<GalleryListing> findGalleryFiles([String? rootPath]) async {
    rootPath ??= await GalleryFolderRepository.instance.getRootPath();
    if (rootPath == null || rootPath.isEmpty) {
      throw GalleryPermissionDeniedException(
        path: rootPath,
        message: 'Gallery root path not set',
      );
    }

    final rootDir = Directory(rootPath);
    if (!await rootDir.exists()) {
      throw GalleryPermissionDeniedException(
        path: rootPath,
        message: 'Gallery folder does not exist: $rootPath',
      );
    }

    try {
      final unreadDirectories = <Directory>[];
      final entries = await _readEntries(
        await _images.list(
          rootDir,
          onIncompleteDirectory: unreadDirectories.add,
        ),
      );
      entries.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
      return (entries: entries, unreadDirectories: unreadDirectories);
    } on FileSystemException catch (error) {
      AppLogger.e(
        'Failed to get image files',
        error,
        null,
        'LocalGalleryService',
      );
      throw GalleryFileSystemException(
        path: rootPath,
        operation: FileSystemOperation.list,
        message: 'Failed to list image files',
        cause: error,
      );
    }
  }

  /// 读不到属性或已经不在磁盘上的文件不返回。
  static Future<List<GalleryFileEntry>> _readEntries(List<File> files) async {
    final stats = await GalleryImageFiles.stat(files);
    return [
      for (final (index, stat) in stats.indexed)
        if (stat != null && stat.type == FileSystemEntityType.file)
          (file: files[index], size: stat.size, modifiedAt: stat.modified),
    ];
  }

  /// 列表摘要的元数据只有尺寸，完整元数据由 [loadRecords] 按需读取。
  ///
  /// [listed] 是枚举时按路径记下的文件属性，不在其中的文件现读磁盘。
  Future<List<LocalImageRecord>> loadSummaries(
    List<File> files, {
    Map<String, GalleryFileEntry> listed = const {},
  }) async {
    if (files.isEmpty) return const [];

    final indexed = {
      for (final summary in await _dataSource.getImageSummaries())
        summary.filePath: summary,
    };
    final unlisted = {
      for (final entry in await _readEntries([
        for (final file in files)
          if (!listed.containsKey(file.path)) file,
      ]))
        entry.file.path: entry,
    };
    // 图库里的尺寸种类很少，同尺寸共用一个实例
    final dimensions = <(int, int), NaiImageMetadata>{};
    final records = <LocalImageRecord>[];
    for (final file in files) {
      final entry = listed[file.path] ?? unlisted[file.path];
      if (entry == null) continue;
      final summary = indexed[file.path];
      final width = summary?.width;
      final height = summary?.height;
      records.add(
        LocalImageRecord(
          path: file.path,
          size: entry.size,
          modifiedAt: entry.modifiedAt,
          isFavorite: summary?.isFavorite ?? false,
          metadata: width == null || height == null
              ? null
              : dimensions[(width, height)] ??= NaiImageMetadata(
                  width: width,
                  height: height,
                ),
        ),
      );
    }
    return records;
  }

  /// 读不到索引时默认按没有收藏、标签和元数据处理，[failOnError] 为 true 时抛出。
  Future<List<LocalImageRecord>> loadRecords(
    List<File> requestedFiles, {
    bool includeMissing = true,
    bool failOnError = false,
  }) async {
    if (requestedFiles.isEmpty) return [];

    final fileStats = <File, FileStat>{};
    final stats = await GalleryImageFiles.stat(requestedFiles);
    for (final (index, stat) in stats.indexed) {
      final file = requestedFiles[index];
      if (stat == null) {
        AppLogger.w('Failed to stat file: ${file.path}', 'LocalGalleryService');
      } else if (includeMissing || stat.type == FileSystemEntityType.file) {
        fileStats[file] = stat;
      }
    }
    final files = includeMissing
        ? requestedFiles
        : requestedFiles.where(fileStats.containsKey).toList();
    if (files.isEmpty) return [];

    final paths = files.map((file) => file.path).toList();
    final pathToId = await _dataSource.getImageIdsByPaths(
      paths,
      failOnError: failOnError,
    );
    final imageIds = pathToId.values.whereType<int>().toList();
    final results = await Future.wait([
      if (imageIds.isNotEmpty)
        _dataSource.getFavoritesByImageIds(imageIds, failOnError: failOnError)
      else
        Future.value(<int, bool>{}),
      if (imageIds.isNotEmpty)
        _dataSource.getTagsByImageIds(imageIds, failOnError: failOnError)
      else
        Future.value(<int, List<String>>{}),
      if (imageIds.isNotEmpty)
        _dataSource.getMetadataByImageIds(imageIds, failOnError: failOnError)
      else
        Future.value(<int, GalleryMetadataRecord?>{}),
    ]);

    final favorites = results[0] as Map<int, bool>;
    final tags = results[1] as Map<int, List<String>>;
    final metadata = results[2] as Map<int, GalleryMetadataRecord?>;
    final records = <LocalImageRecord>[];
    for (final file in files) {
      try {
        final stat = fileStats[file];
        if (stat == null) continue;
        final imageId = pathToId[file.path];
        final metadataRecord = imageId == null ? null : metadata[imageId];
        final imageMetadata = metadataRecord == null
            ? null
            : _buildMetadata(metadataRecord);
        records.add(
          LocalImageRecord(
            path: file.path,
            size: stat.size,
            modifiedAt: stat.modified,
            isFavorite: imageId == null ? false : favorites[imageId] ?? false,
            tags: imageId == null ? const [] : tags[imageId] ?? const [],
            metadata: imageMetadata,
            metadataStatus: imageMetadata == null
                ? MetadataStatus.none
                : imageMetadata.hasData
                ? MetadataStatus.success
                : MetadataStatus.none,
          ),
        );
      } catch (_) {
        AppLogger.w(
          'Failed to load record for ${file.path}',
          'LocalGalleryService',
        );
        if (includeMissing) {
          records.add(
            LocalImageRecord(
              path: file.path,
              size: 0,
              modifiedAt: DateTime.now(),
            ),
          );
        }
      }
    }
    return records;
  }

  Future<int?> getImageIdByPath(String filePath) =>
      _dataSource.getImageIdByPath(filePath);

  Future<void> markAsDeleted(List<String> filePaths) =>
      _dataSource.batchMarkAsDeleted(filePaths);

  Future<bool> toggleFavorite(String filePath) async {
    final file = File(filePath);
    var imageId = await _dataSource.getImageIdByPath(filePath);
    if (imageId == null) {
      if (!await file.exists()) return false;
      final stat = await file.stat();
      imageId = await _dataSource.upsertImage(
        filePath: filePath,
        fileName: p.basename(filePath),
        fileSize: stat.size,
        createdAt: stat.changed,
        modifiedAt: stat.modified,
      );
      GalleryCacheManager().invalidateStatistics();
    }
    return _dataSource.toggleFavorite(imageId);
  }

  Future<bool> isFavorite(String filePath) async {
    final imageId = await _dataSource.getImageIdByPath(filePath);
    return imageId == null ? false : _dataSource.isFavorite(imageId);
  }

  Future<List<GalleryImageRecord>> queryFavoriteImages({required int limit}) =>
      _dataSource.queryFavoriteImages(limit: limit);

  Future<int> getFavoriteCount() => _dataSource.getFavoriteCount();

  Future<NaiImageMetadata?> getMetadata(String filePath) =>
      ImageMetadataService().getMetadataImmediate(filePath);

  Future<bool> addImage(File file, {NaiImageMetadata? metadata}) async {
    final stat = await file.stat();
    final resolvedMetadata = metadata?.hasData == true
        ? metadata
        : await getMetadata(file.path);
    final hasMetadata = resolvedMetadata?.hasData == true;
    // Leave unparsed rows unscanned so ordinary scans parse them again.
    final imageId = await _dataSource.upsertImageWithMetadata(
      filePath: file.path,
      fileName: p.basename(file.path),
      fileSize: stat.size,
      createdAt: stat.modified,
      modifiedAt: stat.modified,
      metadata: resolvedMetadata,
      statusWithoutMetadata: MetadataStatus.none,
      lastScannedAt: hasMetadata ? DateTime.now() : null,
    );
    AppLogger.i(
      '[AddNewImage] Added new image immediately: ${p.basename(file.path)} '
          '(ID: $imageId)',
      'LocalGalleryService',
    );
    return true;
  }

  NaiImageMetadata _buildMetadata(GalleryMetadataRecord record) {
    return NaiImageMetadata(
      prompt: record.prompt,
      negativePrompt: record.negativePrompt,
      seed: record.seed,
      sampler: record.sampler,
      steps: record.steps,
      scale: record.scale,
      width: record.width,
      height: record.height,
      model: record.model,
      smea: record.smea,
      smeaDyn: record.smeaDyn,
      noiseSchedule: record.noiseSchedule,
      cfgRescale: record.cfgRescale,
      ucPreset: record.ucPreset,
      qualityToggle: record.qualityToggle,
      isImg2Img: record.isImg2Img,
      strength: record.strength,
      noise: record.noise,
      software: record.software,
      source: record.source,
      version: record.version,
      rawJson: record.rawJson,
    ).upgradeFromRawJsonIfNeeded();
  }
}
