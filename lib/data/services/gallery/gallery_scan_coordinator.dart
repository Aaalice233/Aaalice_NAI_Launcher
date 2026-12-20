import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../../core/database/base_data_source.dart'
    show DataSourceOperationException;
import '../../../core/database/datasources/gallery_data_source.dart';
import '../../../core/utils/app_logger.dart';
import '../../repositories/gallery_folder_repository.dart';
import 'gallery_album_sidecar_service.dart';
import 'gallery_image_files.dart';
import 'gallery_stream_scanner.dart';
import 'scan_state_manager.dart';

enum GalleryStartupIndexAction { none, reconcile, fullScan }

GalleryStartupIndexAction chooseStartupIndexAction({
  required int databaseImageCount,
  required int fileSystemImageCount,
  int? unparsedImageCount = 0,
  bool? pathsMatch,
}) {
  if (databaseImageCount != fileSystemImageCount || unparsedImageCount != 0) {
    return GalleryStartupIndexAction.fullScan;
  }
  if (pathsMatch == false) {
    return GalleryStartupIndexAction.reconcile;
  }
  return GalleryStartupIndexAction.none;
}

bool shouldRunRefreshIndexScan({
  required bool scanRequested,
  required bool isBackgroundScanning,
}) => scanRequested && !isBackgroundScanning;

/// Serializes initialization and refresh while delegating indexing to the
/// existing stream scanner and its global scan state.
class GalleryScanCoordinator {
  GalleryScanCoordinator({
    required GalleryDataSource dataSource,
    required Future<List<File>> Function([String? rootPath]) loadFiles,
  }) : _dataSource = dataSource,
       _loadFiles = loadFiles;

  final GalleryDataSource _dataSource;
  final Future<List<File>> Function([String? rootPath]) _loadFiles;
  Future<List<File>>? _initializing;
  bool _isRefreshing = false;
  _QueuedRefresh? _queuedRefresh;
  bool _isBackgroundScanning = false;

  Future<List<File>> initialize() {
    final active = _initializing;
    if (active != null) return active;
    final operation = _initialize();
    _initializing = operation;
    unawaited(
      operation.then<void>(
        (_) {
          if (identical(_initializing, operation)) _initializing = null;
        },
        onError: (Object _, StackTrace __) {
          if (identical(_initializing, operation)) _initializing = null;
        },
      ),
    );
    return operation;
  }

  Future<List<File>> _initialize() async {
    final rootPath = await GalleryFolderRepository.instance.getRootPath();
    final files = await _loadFiles(rootPath);
    AppLogger.i(
      'Found ${files.length} image files in file system',
      'LocalGalleryService',
    );
    if (rootPath != null && rootPath.isNotEmpty) {
      unawaited(
        _initializeIndexInBackground(rootPath, List<File>.unmodifiable(files)),
      );
    }
    return files;
  }

  Future<void> refresh({
    required bool scan,
    required int previousCount,
    required Future<void> Function(List<File> files) onFilesLoaded,
  }) {
    final request = _RefreshRequest(
      scan: scan,
      previousCount: previousCount,
      onFilesLoaded: onFilesLoaded,
    );
    if (!_isRefreshing) return _runRefresh(request);
    // 在途刷新可能早于调用方的文件改动就枚举完了目录，必须在它之后再刷一轮。
    final queued = _queuedRefresh;
    if (queued != null) return queued.absorb(request);
    return (_queuedRefresh = _QueuedRefresh(request)).done;
  }

  Future<void> _runRefresh(_RefreshRequest request) async {
    _isRefreshing = true;
    try {
      await _refresh(request);
    } finally {
      _isRefreshing = false;
      final queued = _queuedRefresh;
      if (queued != null) {
        _queuedRefresh = null;
        queued.complete(_runRefresh(queued.request));
      }
    }
  }

  Future<void> _refresh(_RefreshRequest request) async {
    final _RefreshRequest(:scan, :previousCount) = request;
    final files = await _loadFiles();
    await request.onFilesLoaded(files);
    if (shouldRunRefreshIndexScan(
      scanRequested: scan,
      isBackgroundScanning: _isBackgroundScanning,
    )) {
      final countChanged = files.length != previousCount;
      if (countChanged && (files.length - previousCount).abs() > 100) {
        AppLogger.i(
          'File count changed significantly '
              '($previousCount -> ${files.length}), performing full scan',
          'LocalGalleryService',
        );
        await _performScan(files, full: true);
      } else {
        await _performScan(files, full: false);
      }
    } else {
      AppLogger.d(
        'Refresh updated file list without starting index scan: '
            'scanRequested=$scan, backgroundScanning=$_isBackgroundScanning',
        'LocalGalleryService',
      );
    }

    // 云恢复可能发生在启动扫描之后；每次刷新都重试已可解析的成员。
    await _rebindAlbumPendingPaths();
  }

  static const int _pathCheckBatchSize = 900;

  @visibleForTesting
  Future<GalleryStartupIndexAction> startupIndexAction(
    String rootPath,
    int fileCount, {
    List<File>? files,
  }) async {
    final existingCount = await _dataSource.countImages();
    AppLogger.i(
      'Database has $existingCount images, file system has $fileCount images',
      'LocalGalleryService',
    );
    try {
      final metadataCounts = await _dataSource.countImagesByMetadataStatus();
      final action = chooseStartupIndexAction(
        databaseImageCount: existingCount,
        fileSystemImageCount: fileCount,
        unparsedImageCount: metadataCounts['none'],
      );
      if (action == GalleryStartupIndexAction.none) {
        if (files == null || files.isEmpty) return action;
        final hasUnindexed = await _hasUnindexedFiles(files);
        return chooseStartupIndexAction(
          databaseImageCount: existingCount,
          fileSystemImageCount: fileCount,
          unparsedImageCount: metadataCounts['none'],
          pathsMatch: !hasUnindexed,
        );
      }

      final counts = await _dataSource.countImagesForPaths(
        (path) => GalleryImageFiles.accepts(rootPath, path),
      );
      final scopedAction = chooseStartupIndexAction(
        databaseImageCount: counts.total,
        fileSystemImageCount: fileCount,
        unparsedImageCount: counts.unparsed,
      );
      if (scopedAction == GalleryStartupIndexAction.none &&
          files != null &&
          files.isNotEmpty) {
        final hasUnindexed = await _hasUnindexedFiles(files);
        return chooseStartupIndexAction(
          databaseImageCount: counts.total,
          fileSystemImageCount: fileCount,
          unparsedImageCount: counts.unparsed,
          pathsMatch: !hasUnindexed,
        );
      }
      return scopedAction;
    } on DataSourceOperationException catch (error) {
      AppLogger.w(
        'Metadata status count unavailable; running startup scan: $error',
        'LocalGalleryService',
      );
      return GalleryStartupIndexAction.fullScan;
    }
  }

  Future<bool> _hasUnindexedFiles(List<File> files) async {
    for (var start = 0; start < files.length; start += _pathCheckBatchSize) {
      final end = (start + _pathCheckBatchSize).clamp(0, files.length);
      final batchPaths = [
        for (var i = start; i < end; i++) files[i].path,
      ];
      final idMap = await _dataSource.getImageIdsByPaths(batchPaths);
      for (final path in batchPaths) {
        if (idMap[path] == null) return true;
      }
    }
    return false;
  }

  Future<List<File>> _findUnindexedFiles(List<File> files) async {
    final unindexed = <File>[];
    for (var start = 0; start < files.length; start += _pathCheckBatchSize) {
      final end = (start + _pathCheckBatchSize).clamp(0, files.length);
      final batchFiles = files.sublist(start, end);
      final batchPaths = [for (final file in batchFiles) file.path];
      final idMap = await _dataSource.getImageIdsByPaths(batchPaths);
      for (final file in batchFiles) {
        if (idMap[file.path] == null) {
          unindexed.add(file);
        }
      }
    }
    return unindexed;
  }

  @visibleForTesting
  Future<void> runStartupIndexCheck(String rootPath, List<File> files) =>
      _initializeIndexInBackground(rootPath, files);

  Future<void> _initializeIndexInBackground(
    String rootPath,
    List<File> files,
  ) async {
    if (_isBackgroundScanning) {
      AppLogger.d(
        'Background scan already in progress, skipping',
        'LocalGalleryService',
      );
      return;
    }
    _isBackgroundScanning = true;
    AppLogger.i(
      'Starting background index initialization',
      'LocalGalleryService',
    );
    try {
      final action = await startupIndexAction(
        rootPath,
        files.length,
        files: files,
      );
      switch (action) {
        case GalleryStartupIndexAction.none:
          AppLogger.i(
            'Skipping startup metadata scan: database and file system match',
            'LocalGalleryService',
          );
        case GalleryStartupIndexAction.reconcile:
          final unindexedFiles = await _findUnindexedFiles(files);
          if (unindexedFiles.isNotEmpty) {
            AppLogger.i(
              'Reconciling ${unindexedFiles.length} unindexed files '
              '(equal counts with path mismatch)',
              'LocalGalleryService',
            );
            await _performScan(
              unindexedFiles,
              full: false,
              rootPath: rootPath,
            );
          }
        case GalleryStartupIndexAction.fullScan:
          AppLogger.i(
            'Performing startup file index scan (${files.length} files)',
            'LocalGalleryService',
          );
          await _performScan(files, full: true, rootPath: rootPath);
      }
      AppLogger.i(
        'Background index initialization completed',
        'LocalGalleryService',
      );
      await _rebindAlbumPendingPaths();
    } catch (error, stackTrace) {
      AppLogger.e(
        'Background index initialization failed',
        error,
        stackTrace,
        'LocalGalleryService',
      );
      AppLogger.e('Error details: $error', null, null, 'LocalGalleryService');
      AppLogger.e(
        'Stack trace: $stackTrace',
        null,
        null,
        'LocalGalleryService',
      );
    } finally {
      _isBackgroundScanning = false;
    }
  }

  /// 索引就绪后补绑相簿 pending 成员（sidecar / 云同步导入时图库
  /// 尚未完成扫描的相对路径引用）。失败不影响扫描主流程。
  Future<void> _rebindAlbumPendingPaths() async {
    try {
      final rootPath = await GalleryFolderRepository.instance.getRootPath();
      if (rootPath == null || rootPath.isEmpty) return;

      final remaining = await _dataSource.albums.rebindPendingPaths(
        resolve: (relativePaths) async {
          final absolutePaths = [
            for (final relativePath in relativePaths)
              GalleryAlbumSidecarService.toAbsolutePath(rootPath, relativePath),
          ];
          final idMap = await _dataSource.getImageIdsByPaths(absolutePaths);
          return {
            for (var i = 0; i < relativePaths.length; i++)
              relativePaths[i]: idMap[absolutePaths[i]],
          };
        },
      );
      if (remaining > 0) {
        AppLogger.i(
          'Album pending rebind finished with  unresolved paths',
          'LocalGalleryService',
        );
      }
    } catch (error, stackTrace) {
      AppLogger.e(
        'Album pending rebind failed',
        error,
        stackTrace,
        'LocalGalleryService',
      );
    }
  }

  Future<void> _performScan(
    List<File> files, {
    required bool full,
    String? rootPath,
  }) async {
    rootPath ??= await GalleryFolderRepository.instance.getRootPath();
    if (rootPath == null) {
      AppLogger.w(
        '[UGS] ${full ? '_performFullScan' : '_performIncrementalScan'}: '
            'rootPath is null',
        'LocalGalleryService',
      );
      return;
    }
    final scanManager = ScanStateManager.instance;
    if (scanManager.isScanning) {
      AppLogger.w(
        '[UGS] ${full ? '全量' : '增量'}扫描请求被忽略：已有扫描在进行中',
        'LocalGalleryService',
      );
      return;
    }

    AppLogger.i('[UGS] 开始执行${full ? '全量' : ''}流式扫描', 'LocalGalleryService');
    await GalleryStreamScanner.instance(dataSource: _dataSource).startScanning(
      Directory(rootPath),
      retryMissingMetadata: true,
      fileSnapshot: files,
    );
    AppLogger.i('[UGS] ${full ? '全量' : ''}流式扫描完成', 'LocalGalleryService');
  }
}

class _RefreshRequest {
  const _RefreshRequest({
    required this.scan,
    required this.previousCount,
    required this.onFilesLoaded,
  });

  final bool scan;
  final int previousCount;
  final Future<void> Function(List<File> files) onFilesLoaded;
}

/// 在途刷新期间到达的请求合并成一轮；只要有一方要求索引扫描，这一轮就扫描。
class _QueuedRefresh {
  _QueuedRefresh(this.request);

  _RefreshRequest request;
  final _completer = Completer<void>();

  Future<void> get done => _completer.future;

  Future<void> absorb(_RefreshRequest next) {
    request = _RefreshRequest(
      scan: request.scan || next.scan,
      previousCount: next.previousCount,
      onFilesLoaded: next.onFilesLoaded,
    );
    return done;
  }

  void complete(Future<void> run) => _completer.complete(run);
}
