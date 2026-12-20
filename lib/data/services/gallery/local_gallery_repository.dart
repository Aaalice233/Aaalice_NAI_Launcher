import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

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

/// Lightweight [File] wrapper carrying the `modifiedAt` and `size` already
/// projected from [FileStat] during directory listing so grouped views do not
/// re-stat every file or keep a second gallery-wide index in memory.
class GalleryListedFile implements File {
  GalleryListedFile(
    this._delegate, {
    required this.modifiedAt,
    required this.size,
    this.reuseStatInLoadRecords = false,
  });

  final File _delegate;
  final DateTime modifiedAt;
  final int size;

  /// True when [modifiedAt] and [size] were just fetched by the caller (e.g.
  /// `getRecordsByPaths`) so `loadRecords` can skip a duplicate `stat()` call.
  final bool reuseStatInLoadRecords;

  @override
  String get path => _delegate.path;
  @override
  Uri get uri => _delegate.uri;
  @override
  bool get isAbsolute => _delegate.isAbsolute;
  @override
  File get absolute => _delegate.absolute;
  @override
  Directory get parent => _delegate.parent;
  @override
  Future<bool> exists() => _delegate.exists();
  @override
  bool existsSync() => _delegate.existsSync();
  @override
  Future<FileStat> stat() => _delegate.stat();
  @override
  FileStat statSync() => _delegate.statSync();
  @override
  Future<String> resolveSymbolicLinks() => _delegate.resolveSymbolicLinks();
  @override
  String resolveSymbolicLinksSync() => _delegate.resolveSymbolicLinksSync();
  @override
  Future<FileSystemEntity> delete({bool recursive = false}) =>
      _delegate.delete(recursive: recursive);
  @override
  void deleteSync({bool recursive = false}) =>
      _delegate.deleteSync(recursive: recursive);
  @override
  Stream<FileSystemEvent> watch({
    int events = FileSystemEvent.all,
    bool recursive = false,
  }) => _delegate.watch(events: events, recursive: recursive);
  @override
  Future<File> create({bool recursive = false, bool exclusive = false}) =>
      _delegate.create(recursive: recursive, exclusive: exclusive);
  @override
  void createSync({bool recursive = false, bool exclusive = false}) =>
      _delegate.createSync(recursive: recursive, exclusive: exclusive);
  @override
  Future<File> rename(String newPath) => _delegate.rename(newPath);
  @override
  File renameSync(String newPath) => _delegate.renameSync(newPath);
  @override
  Future<File> copy(String newPath) => _delegate.copy(newPath);
  @override
  File copySync(String newPath) => _delegate.copySync(newPath);
  @override
  Future<int> length() => _delegate.length();
  @override
  int lengthSync() => _delegate.lengthSync();
  @override
  Future<DateTime> lastAccessed() => _delegate.lastAccessed();
  @override
  DateTime lastAccessedSync() => _delegate.lastAccessedSync();
  @override
  Future<dynamic> setLastAccessed(DateTime time) =>
      _delegate.setLastAccessed(time);
  @override
  void setLastAccessedSync(DateTime time) => _delegate.setLastAccessedSync(time);
  @override
  Future<DateTime> lastModified() => _delegate.lastModified();
  @override
  DateTime lastModifiedSync() => _delegate.lastModifiedSync();
  @override
  Future<dynamic> setLastModified(DateTime time) =>
      _delegate.setLastModified(time);
  @override
  void setLastModifiedSync(DateTime time) => _delegate.setLastModifiedSync(time);
  @override
  Future<RandomAccessFile> open({FileMode mode = FileMode.read}) =>
      _delegate.open(mode: mode);
  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) =>
      _delegate.openSync(mode: mode);
  @override
  Stream<List<int>> openRead([int? start, int? end]) =>
      _delegate.openRead(start, end);
  @override
  IOSink openWrite({
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
  }) => _delegate.openWrite(mode: mode, encoding: encoding);
  @override
  Future<Uint8List> readAsBytes() => _delegate.readAsBytes();
  @override
  Uint8List readAsBytesSync() => _delegate.readAsBytesSync();
  @override
  Future<String> readAsString({Encoding encoding = utf8}) =>
      _delegate.readAsString(encoding: encoding);
  @override
  String readAsStringSync({Encoding encoding = utf8}) =>
      _delegate.readAsStringSync(encoding: encoding);
  @override
  Future<List<String>> readAsLines({Encoding encoding = utf8}) =>
      _delegate.readAsLines(encoding: encoding);
  @override
  List<String> readAsLinesSync({Encoding encoding = utf8}) =>
      _delegate.readAsLinesSync(encoding: encoding);
  @override
  Future<File> writeAsBytes(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) => _delegate.writeAsBytes(bytes, mode: mode, flush: flush);
  @override
  void writeAsBytesSync(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) => _delegate.writeAsBytesSync(bytes, mode: mode, flush: flush);
  @override
  Future<File> writeAsString(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => _delegate.writeAsString(
    contents,
    mode: mode,
    encoding: encoding,
    flush: flush,
  );
  @override
  void writeAsStringSync(
    String contents, {
    FileMode mode = FileMode.write,
    Encoding encoding = utf8,
    bool flush = false,
  }) => _delegate.writeAsStringSync(
    contents,
    mode: mode,
    encoding: encoding,
    flush: flush,
  );
  @override
  String toString() => _delegate.toString();
}

/// File-system and persistence boundary for the local gallery.
class LocalGalleryRepository {
  LocalGalleryRepository({required GalleryDataSource dataSource})
    : _dataSource = dataSource;

  final GalleryDataSource _dataSource;

  Future<List<File>> findGalleryFiles([String? rootPath]) async {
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
      final files = await const GalleryImageFiles().list(rootDir);

      const statBatchSize = 32;
      final validFiles = <GalleryListedFile>[];
      for (var start = 0; start < files.length; start += statBatchSize) {
        final end = min(start + statBatchSize, files.length);
        final batch = await Future.wait(
          files.sublist(start, end).map((file) async {
            try {
              final stat = await file.stat();
              if (stat.type == FileSystemEntityType.notFound) return null;
              return GalleryListedFile(
                file,
                modifiedAt: stat.modified,
                size: stat.size,
              );
            } catch (_) {
              return null;
            }
          }),
        );
        validFiles.addAll(batch.whereType<GalleryListedFile>());
        await Future<void>.delayed(Duration.zero);
      }
      validFiles.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
      return validFiles;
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

  /// Projects lightweight grouping summaries directly from [GalleryListedFile]
  /// metadata already fetched during listing, falling back to bounded batched
  /// `stat()` only for plain [File] instances without carried metadata.
  Future<List<LocalImageRecord>> loadGroupedSummaries(List<File> files) async {
    if (files.isEmpty) return const [];

    final missingStatIndices = <int>[];
    final records = List<LocalImageRecord?>.filled(files.length, null);

    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      if (file is GalleryListedFile) {
        records[i] = LocalImageRecord(
          path: file.path,
          size: file.size,
          modifiedAt: file.modifiedAt,
        );
      } else {
        missingStatIndices.add(i);
      }
    }

    if (missingStatIndices.isNotEmpty) {
      const statBatchSize = 32;
      for (
        var start = 0;
        start < missingStatIndices.length;
        start += statBatchSize
      ) {
        final end = min(start + statBatchSize, missingStatIndices.length);
        final slice = missingStatIndices.sublist(start, end);
        await Future.wait(
          slice.map((index) async {
            final file = files[index];
            try {
              final stat = await file.stat();
              if (stat.type == FileSystemEntityType.notFound) return;
              records[index] = LocalImageRecord(
                path: file.path,
                size: stat.size,
                modifiedAt: stat.modified,
              );
            } catch (_) {
              AppLogger.w(
                'Failed to stat file for grouped summary: ${file.path}',
                'LocalGalleryService',
              );
            }
          }),
        );
      }
    }

    return [
      for (final record in records)
        if (record != null) record,
    ];
  }

  Future<List<LocalImageRecord>> loadRecords(
    List<File> files, {
    bool includeErrorPlaceholders = true,
  }) async {
    if (files.isEmpty) return [];

    final fileStats = <File, ({int size, DateTime modified})>{};
    final toStat = <File>[];
    for (final file in files) {
      if (file is GalleryListedFile && file.reuseStatInLoadRecords) {
        fileStats[file] = (size: file.size, modified: file.modifiedAt);
      } else {
        toStat.add(file);
      }
    }

    if (toStat.isNotEmpty) {
      const statBatchSize = 32;
      for (var start = 0; start < toStat.length; start += statBatchSize) {
        final end = min(start + statBatchSize, toStat.length);
        final slice = toStat.sublist(start, end);
        final stats = await Future.wait(
          slice.map((file) async {
            try {
              final stat = await file.stat();
              return (
                file: file,
                info: (size: stat.size, modified: stat.modified),
              );
            } catch (_) {
              AppLogger.w(
                'Failed to stat file: ${file.path}',
                'LocalGalleryService',
              );
              return null;
            }
          }),
        );
        for (final entry in stats) {
          if (entry != null) fileStats[entry.file] = entry.info;
        }
      }
    }

    final paths = files.map((file) => file.path).toList();
    final pathToId = await _dataSource.getImageIdsByPaths(paths);
    final imageIds = pathToId.values.whereType<int>().toList();
    final results = await Future.wait([
      if (imageIds.isNotEmpty)
        _dataSource.getFavoritesByImageIds(imageIds)
      else
        Future.value(<int, bool>{}),
      if (imageIds.isNotEmpty)
        _dataSource.getTagsByImageIds(imageIds)
      else
        Future.value(<int, List<String>>{}),
      if (imageIds.isNotEmpty)
        _dataSource.getMetadataByImageIds(imageIds)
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
        if (includeErrorPlaceholders) {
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
