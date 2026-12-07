import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:synchronized/synchronized.dart';

import '../../../core/cache/gallery_cache_manager.dart';
import '../../../core/database/datasources/gallery_data_source.dart';
import '../../../core/utils/app_logger.dart';
import '../../models/gallery/local_image_record.dart';
import '../../models/gallery/nai_image_metadata.dart';
import '../metadata/isolate_metadata_service.dart';
import 'gallery_image_files.dart';
import 'local_gallery_repository.dart' show GalleryListedFile;
import 'scan_config.dart';
import 'scan_state_manager.dart';

typedef ExistingFileCacheEntry = (int, int, int, MetadataStatus, DateTime?);

/// 文件处理阶段
enum FileProcessingStage {
  discovered, // 发现文件
  indexing, // 索引中（检查是否需要处理）
  extracting, // 提取元数据中
  caching, // 缓存元数据
  completed, // 完成
  skipped, // 跳过（无需处理）
  error, // 错误
}

/// 单文件处理结果
class FileProcessingResult {
  final String path;
  final FileProcessingStage stage;
  final NaiImageMetadata? metadata;
  final bool isNewFile;
  final bool metadataUpdated;
  final String? error;

  FileProcessingResult({
    required this.path,
    required this.stage,
    this.metadata,
    this.isNewFile = false,
    this.metadataUpdated = false,
    this.error,
  });
}

/// 流式扫描统计
class StreamScanStats {
  final int totalDiscovered; // 发现的文件总数
  final int processed; // 已处理数量
  final int skipped; // 跳过数量
  final int withMetadata; // 有元数据的数量
  final int failed; // 失败的数量
  final String currentFile; // 当前处理的文件
  final FileProcessingStage currentStage; // 当前阶段
  final double progress; // 总体进度 (0.0 - 1.0)

  StreamScanStats({
    this.totalDiscovered = 0,
    this.processed = 0,
    this.skipped = 0,
    this.withMetadata = 0,
    this.failed = 0,
    this.currentFile = '',
    this.currentStage = FileProcessingStage.discovered,
    this.progress = 0.0,
  });

  StreamScanStats copyWith({
    int? totalDiscovered,
    int? processed,
    int? skipped,
    int? withMetadata,
    int? failed,
    String? currentFile,
    FileProcessingStage? currentStage,
    double? progress,
  }) {
    return StreamScanStats(
      totalDiscovered: totalDiscovered ?? this.totalDiscovered,
      processed: processed ?? this.processed,
      skipped: skipped ?? this.skipped,
      withMetadata: withMetadata ?? this.withMetadata,
      failed: failed ?? this.failed,
      currentFile: currentFile ?? this.currentFile,
      currentStage: currentStage ?? this.currentStage,
      progress: progress ?? this.progress,
    );
  }

  /// 计算剩余文件数
  int get remaining => totalDiscovered - processed - skipped;

  /// 计算覆盖率
  double get coverage =>
      totalDiscovered > 0 ? withMetadata / totalDiscovered : 0.0;
}

/// 画廊流式扫描器
///
/// 真正的流式处理：发现文件 → 立即处理 → 实时更新
/// 每处理一张图就更新UI，而不是先收集所有文件
///
/// 【单例模式】使用 [instance] 获取全局唯一实例，防止并发扫描
class GalleryStreamScanner {
  // 单例实例
  static GalleryStreamScanner? _instance;

  /// 获取全局唯一实例
  ///
  /// [dataSource] 数据源，仅在首次创建实例时需要
  static GalleryStreamScanner instance({GalleryDataSource? dataSource}) {
    if (_instance == null) {
      if (dataSource == null) {
        throw StateError('首次创建 GalleryStreamScanner 需要提供 dataSource');
      }
      _instance = GalleryStreamScanner._internal(dataSource: dataSource);
    }
    return _instance!;
  }

  /// 重置单例（用于测试）
  static void resetInstance() {
    _instance?._cleanup();
    _instance = null;
  }

  /// 清理资源
  void _cleanup() {
    if (!_statsController.isClosed) {
      _statsController.close();
    }
    if (!_resultController.isClosed) {
      _resultController.close();
    }
  }

  final GalleryDataSource _dataSource;
  final ScanStateManager _stateManager = ScanStateManager.instance;
  final IsolateMetadataService _isolateMetadataService;
  final GalleryImageFiles _imageFiles;

  static const int _maxConcurrentMetadataParses = 2;
  static const int _maxInFlightParseBytes = 32 * 1024 * 1024;
  static const int _scanChunkSize = 64;
  static const int _statBatchSize = 32;
  static const int _progressThrottleMs = 50;
  static const int _progressThrottleFiles = 32;

  // 状态
  bool _isRunning = false;
  bool _shouldCancel = false;
  bool _indexWrittenThisRound = false;

  // 互斥锁，防止并发扫描
  final _scanLock = Lock();

  // 统计
  final _statsController = StreamController<StreamScanStats>.broadcast();
  final _resultController = StreamController<FileProcessingResult>.broadcast();

  // 缓存
  final _existingMap = <String, ExistingFileCacheEntry>{};

  Stream<StreamScanStats> get statsStream => _statsController.stream;
  Stream<FileProcessingResult> get resultStream => _resultController.stream;

  /// 私有构造函数
  GalleryStreamScanner._internal({required GalleryDataSource dataSource})
    : _dataSource = dataSource,
      _isolateMetadataService = IsolateMetadataService.instance,
      _imageFiles = const GalleryImageFiles();

  GalleryStreamScanner.forTesting({
    required GalleryDataSource dataSource,
    required IsolateMetadataService metadataService,
    GalleryImageFiles imageFiles = const GalleryImageFiles(),
  }) : _dataSource = dataSource,
       _isolateMetadataService = metadataService,
       _imageFiles = imageFiles;

  /// 开始流式扫描
  ///
  /// [onFileProcessed] - 每个文件处理完成时的回调
  /// [checkConsistency] - 是否在扫描前检查数据一致性（删除不存在的文件记录）
  /// [retryMissingMetadata] - 是否重新尝试尚未解析元数据的历史文件
  /// [retryFailedMetadata] - 是否重新尝试历史上提取失败的文件
  /// [fileSnapshot] - 调用方已枚举时复用同一份文件快照
  ///
  /// 使用互斥锁保证同一时间只有一个扫描任务在运行
  Future<void> startScanning(
    Directory rootDir, {
    void Function(FileProcessingResult result, StreamScanStats stats)?
    onFileProcessed,
    bool checkConsistency = true,
    bool retryMissingMetadata = false,
    bool retryFailedMetadata = false,
    List<File>? fileSnapshot,
  }) {
    // Copy caller-owned lists before the first await so later mutations cannot
    // change either the total or the files processed by this scan.
    final suppliedSnapshot = fileSnapshot == null
        ? null
        : freezeFileSnapshot(rootDir, fileSnapshot);

    // 使用互斥锁防止并发扫描
    return _scanLock.synchronized(() async {
      if (_isRunning) {
        AppLogger.w(
          '[StreamScan] Scanner already running',
          'GalleryStreamScanner',
        );
        return;
      }

      _isRunning = true;
      _shouldCancel = false;
      _indexWrittenThisRound = false;

      AppLogger.i(
        '[StreamScan] Starting stream scan: ${rootDir.path}',
        'GalleryStreamScanner',
      );

      try {
        // 1. 预加载数据库记录（只加载一次），获取已有元数据数量
        final existingMetadataCount = await _preloadExistingRecords();

        // 2. Enumerate once, freeze the result, and record any inaccessible
        // subdirectories so orphan checks never tombstone files inside folders
        // that could not be listed.
        final incompleteDirs = <String>[];
        final List<File> snapshot;
        final bool rootEnumerationComplete;
        if (suppliedSnapshot != null) {
          snapshot = suppliedSnapshot;
          rootEnumerationComplete = false;
        } else {
          snapshot = await _createFileSnapshotWithCompleteness(
            rootDir,
            incompleteDirs: incompleteDirs,
          );
          rootEnumerationComplete = !_shouldCancel && incompleteDirs.isEmpty;
        }

        if (_shouldCancel) {
          if (_stateManager.status != ScanStatus.cancelled) {
            _stateManager.cancelScan();
          }
          return;
        }

        // 3. 检查数据一致性：仅在完整无错、未取消的根目录枚举下通过快照差集判定孤儿，
        // 绝不将无法访问的子目录或部分快照漏掉的文件误标为已删除。
        if (checkConsistency) {
          await _fixDataConsistency(
            rootDir: rootDir,
            snapshot: snapshot,
            rootEnumerationComplete: rootEnumerationComplete,
            incompleteDirs: incompleteDirs,
          );
        }

        if (_shouldCancel) {
          if (_stateManager.status != ScanStatus.cancelled) {
            _stateManager.cancelScan();
          }
          return;
        }

        final retryPriorityPaths = buildRetryPriorityPaths(
          _existingMap,
          retryMissingMetadata: retryMissingMetadata,
          retryFailedMetadata: retryFailedMetadata,
        );

        final filesToScan = _prioritizeSnapshot(snapshot, retryPriorityPaths);
        await _detectAmbiguousMoveDestinations(
          filesToScan,
          checkConsistency: checkConsistency,
        );
        if (_shouldCancel) {
          if (_stateManager.status != ScanStatus.cancelled) {
            _stateManager.cancelScan();
          }
          return;
        }
        final totalFiles = filesToScan.length;
        AppLogger.i(
          '[StreamScan] Total files in snapshot: $totalFiles',
          'GalleryStreamScanner',
        );

        // 4. 启动扫描状态管理器（使用固定的总文件数）
        // 使用异步版本确保与 ScanStateManager 的状态同步
        final scanStarted = await _stateManager.startScanAsync(
          type: ScanType.incremental,
          rootPath: rootDir.path,
          total: totalFiles, // 【修复】使用固定的总数
          existingInDatabase: _existingMap.length,
          metadataCacheCount: existingMetadataCount,
        );

        if (!scanStarted) {
          AppLogger.w(
            '[StreamScan] Scan start was rejected by ScanStateManager',
            'GalleryStreamScanner',
          );
          return;
        }

        // 5. 流式处理：按固定小批次并行 stat + 限字节预算饱和 2-worker 解析，
        // 同时严格串行化移动/重命名、数据库提交和进度回调，确保 Wave 0B 语义不变。
        var stats = StreamScanStats(totalDiscovered: totalFiles);
        var processedCount = 0;
        var skippedCount = 0;
        var lastProgressEmitCount = 0;
        final progressWatch = Stopwatch()..start();

        for (
          var chunkStart = 0;
          chunkStart < filesToScan.length;
          chunkStart += _scanChunkSize
        ) {
          if (_isActiveScanCancelled) break;

          final chunkEnd = min(chunkStart + _scanChunkSize, filesToScan.length);
          final chunk = filesToScan.sublist(chunkStart, chunkEnd);
          final chunkStats = await _statChunk(chunk);

          final inFlightParses = <int, _PendingMetadataParse>{};
          var inFlightBytes = 0;
          var prefetchCursor = 0;

          void schedulePrefetch(int fromIndex) {
            if (_isActiveScanCancelled) return;
            if (prefetchCursor < fromIndex) prefetchCursor = fromIndex;

            while (inFlightParses.length < _maxConcurrentMetadataParses &&
                prefetchCursor < chunk.length) {
              final nextIndex = prefetchCursor;
              final nextFile = chunk[nextIndex];
              final nextStat = chunkStats[nextIndex];
              if (nextStat == null) {
                prefetchCursor++;
                continue;
              }
              if (_isPotentialMoveCandidate(nextFile.path, nextStat)) {
                // Stop prefetching at a potential move/rename boundary so
                // identity state stays strictly serialized.
                break;
              }
              final existing = _existingMap[nextFile.path];
              final needsParse = _needsUpdate(
                existing: existing,
                stat: nextStat,
                isMoved: false,
                retryMissingMetadata: retryMissingMetadata,
                retryFailedMetadata: retryFailedMetadata,
              );
              if (!needsParse) {
                prefetchCursor++;
                continue;
              }

              final fileSize = max(0, nextStat.size);
              if (inFlightParses.isNotEmpty &&
                  inFlightBytes + fileSize > _maxInFlightParseBytes) {
                break;
              }

              prefetchCursor++;
              inFlightBytes += fileSize;
              inFlightParses[nextIndex] = _PendingMetadataParse(
                fileSize: fileSize,
                future: _isolateMetadataService.parseMetadata(
                  nextFile.path,
                  config: const IsolateParseConfig(
                    timeout: Duration(seconds: 10),
                  ),
                ),
              );
            }
          }

          try {
            for (var i = 0; i < chunk.length; i++) {
              if (_isActiveScanCancelled) break;

              final file = chunk[i];
              final stat = chunkStats[i];
              final fileName = p.basename(file.path);

              final FileProcessingResult result;
              if (stat == null) {
                result = _recordFileError(
                  file.path,
                  fileName,
                  'Failed to stat file',
                );
              } else {
                final existing = _existingMap[file.path];
                final movedFromPath = await _resolveMovedFromPath(
                  file.path,
                  stat,
                  existing: existing,
                  rootEnumerationComplete: rootEnumerationComplete,
                );
                if (_isActiveScanCancelled) break;

                final isMoved = movedFromPath != null;
                final needsUpdate = _needsUpdate(
                  existing: existing,
                  stat: stat,
                  isMoved: isMoved,
                  retryMissingMetadata: retryMissingMetadata,
                  retryFailedMetadata: retryFailedMetadata,
                );

                if (!needsUpdate) {
                  _stateManager.incrementSkippedCount();
                  result = FileProcessingResult(
                    path: file.path,
                    stage: FileProcessingStage.skipped,
                  );
                } else if (isMoved) {
                  result = await _commitMovedFile(
                    file.path,
                    fileName,
                    stat,
                    movedFromPath: movedFromPath,
                    existing: existing,
                  );
                } else {
                  var pending = inFlightParses.remove(i);
                  if (pending == null) {
                    final fileSize = max(0, stat.size);
                    inFlightBytes += fileSize;
                    pending = _PendingMetadataParse(
                      fileSize: fileSize,
                      future: _isolateMetadataService.parseMetadata(
                        file.path,
                        config: const IsolateParseConfig(
                          timeout: Duration(seconds: 10),
                        ),
                      ),
                    );
                  }
                  // Saturate the 2nd worker while awaiting/committing this file.
                  schedulePrefetch(i + 1);

                  IsolateParseResult parseResult;
                  try {
                    parseResult = await pending.future;
                  } finally {
                    inFlightBytes = max(0, inFlightBytes - pending.fileSize);
                  }

                  if (_isActiveScanCancelled) break;

                  result = await _commitParsedFile(
                    file.path,
                    fileName,
                    stat,
                    existing: existing,
                    parseResult: parseResult,
                  );
                }
              }

              if (_isActiveScanCancelled) break;

              processedCount++;
              final isProcessed =
                  result.stage == FileProcessingStage.completed ||
                  result.stage == FileProcessingStage.error;
              final isSkipped = result.stage == FileProcessingStage.skipped;
              final isError = result.stage == FileProcessingStage.error;

              if (isSkipped) skippedCount++;

              stats = stats.copyWith(
                processed: isProcessed ? stats.processed + 1 : stats.processed,
                skipped: isSkipped ? stats.skipped + 1 : stats.skipped,
                withMetadata:
                    result.metadata != null && result.metadata!.hasData
                    ? stats.withMetadata + 1
                    : stats.withMetadata,
                failed: isError ? stats.failed + 1 : stats.failed,
                currentFile: fileName,
                currentStage: result.stage,
                progress: totalFiles > 0 ? processedCount / totalFiles : 0.0,
              );

              if (processedCount % 100 == 0) {
                AppLogger.d(
                  '[StreamScan] Progress: $processedCount/$totalFiles, '
                      'skipped: $skippedCount (${(skippedCount / processedCount * 100).toStringAsFixed(1)}%)',
                  'GalleryStreamScanner',
                );
              }

              _resultController.add(result);
              onFileProcessed?.call(result, stats);

              if (_isActiveScanCancelled) break;

              final shouldEmitProgress =
                  processedCount == 1 ||
                  processedCount == totalFiles ||
                  isError ||
                  (processedCount - lastProgressEmitCount) >=
                      _progressThrottleFiles ||
                  progressWatch.elapsedMilliseconds >= _progressThrottleMs;
              if (shouldEmitProgress) {
                lastProgressEmitCount = processedCount;
                progressWatch.reset();
                _statsController.add(stats);
                _stateManager.updateProgress(
                  processed: processedCount,
                  total: totalFiles,
                  currentFile: fileName,
                  phase: _stageToPhase(result.stage),
                );
              }
            }
          } finally {
            // Drain any prefetched futures silently if the scan was cancelled
            // mid-chunk so no unhandled async errors escape.
            for (final pending in inFlightParses.values) {
              unawaited(pending.future.then((_) {}, onError: (_, _) {}));
            }
            inFlightParses.clear();
          }

          if (_isActiveScanCancelled) break;

          // Yield once per chunk so database callbacks, input, and frames
          // stay responsive without paying per-file timer overhead.
          await Future<void>.delayed(Duration.zero);
        }

        if (_isActiveScanCancelled) {
          if (_stateManager.status != ScanStatus.cancelled) {
            _stateManager.cancelScan();
          }
          AppLogger.i(
            '[StreamScan] Scan cancelled: $processedCount/$totalFiles processed',
            'GalleryStreamScanner',
          );
          return;
        }

        // 扫描完成
        _stateManager.completeScan();
        final skippedPct = stats.totalDiscovered > 0
            ? (stats.skipped / stats.totalDiscovered * 100).toStringAsFixed(1)
            : '0.0';
        AppLogger.i(
          '[StreamScan] Scan completed: ${stats.totalDiscovered} discovered, '
              '${stats.processed} processed, ${stats.withMetadata} with metadata, '
              '${stats.skipped} skipped ($skippedPct%)',
          'GalleryStreamScanner',
        );
      } catch (e, stack) {
        AppLogger.e(
          '[StreamScan] Scan failed',
          e,
          stack,
          'GalleryStreamScanner',
        );
        _stateManager.errorScan(e.toString());
      } finally {
        _isRunning = false;
        _orphanedRecords.clear();
        _ambiguousMoveSignatures.clear();
        // 取消或中途失败前已写入的记录同样改变统计
        if (_indexWrittenThisRound) {
          GalleryCacheManager().invalidateStatistics();
        }
        // 注意：不要在这里关闭 StreamController，因为它们是广播流
        // 在单例模式下需要保持开放以支持多次扫描
      }
    });
  }

  /// 关闭扫描器并释放资源
  ///
  /// ⚠️ 警告：只有在确定不再使用扫描器时才调用此方法
  /// 单例模式下通常不需要手动关闭
  Future<void> dispose() async {
    await _scanLock.synchronized(() async {
      _shouldCancel = true;
      _isRunning = false;
      if (!_statsController.isClosed) {
        await _statsController.close();
      }
      if (!_resultController.isClosed) {
        await _resultController.close();
      }
    });
  }

  bool get _isActiveScanCancelled =>
      _shouldCancel || _stateManager.shouldCancel;

  /// 取消扫描
  void cancel() {
    _shouldCancel = true;
    if (_stateManager.isScanning) {
      _stateManager.cancelScan();
    }
    AppLogger.i('[StreamScan] Scan cancelled by user', 'GalleryStreamScanner');
  }

  /// 文件签名到唯一路径的映射（用于检测移动/重命名）；
  /// 签名格式: "size:mtime"，值为 null 表示该签名在已有记录中不唯一（存在歧义）。
  final Map<String, String?> _uniqueSignatureToPath = {};

  /// 路径到文件ID的映射（用于移动检测）
  final Map<String, int> _pathToId = {};

  /// 本轮一致性检查中确认缺失于磁盘的旧记录（用于真重命名后恢复缓存）
  final Map<String, ExistingFileCacheEntry> _orphanedRecords = {};

  /// 本轮扫描中多个未追踪新文件共享同一签名时记录为歧义，避免误认重命名
  final Set<String> _ambiguousMoveSignatures = {};

  String _normalizePathKey(String path) {
    final normalized = p.normalize(p.absolute(path));
    return Platform.isWindows ? normalized.toLowerCase() : normalized;
  }

  /// 预加载现有记录
  Future<int> _preloadExistingRecords() async {
    final existingRecords = await _dataSource.getAllImages();
    _existingMap.clear();
    _uniqueSignatureToPath.clear();
    _pathToId.clear();
    _orphanedRecords.clear();
    _ambiguousMoveSignatures.clear();
    var metadataCount = 0;

    for (final img in existingRecords) {
      if (!img.isDeleted && img.id != null) {
        _existingMap[img.filePath] = (
          img.fileSize,
          img.modifiedAt.millisecondsSinceEpoch,
          img.id!,
          img.metadataStatus,
          img.lastScannedAt,
        );
        _pathToId[img.filePath] = img.id!;

        // 建立唯一签名映射（用于检测移动/重命名）；重复签名标记为歧义 (null)
        final signature =
            '${img.fileSize}:${img.modifiedAt.millisecondsSinceEpoch}';
        if (_uniqueSignatureToPath.containsKey(signature)) {
          _uniqueSignatureToPath[signature] = null;
        } else {
          _uniqueSignatureToPath[signature] = img.filePath;
        }

        // 统计已有元数据的记录
        if (img.metadataStatus == MetadataStatus.success) {
          metadataCount++;
        }
      }
    }
    AppLogger.i(
      '[StreamScan] Preloaded ${_existingMap.length} existing records, '
          '$metadataCount with metadata',
      'GalleryStreamScanner',
    );
    return metadataCount;
  }

  /// 修复数据一致性
  ///
  /// 仅当完整根目录枚举无错误且未取消时，直接用已有快照差集判定根目录内孤儿，
  /// 避免 N 次逐文件 `exists()`；无法访问的子目录中的记录绝不被误删。
  Future<int> _fixDataConsistency({
    required Directory rootDir,
    required List<File> snapshot,
    required bool rootEnumerationComplete,
    required List<String> incompleteDirs,
  }) async {
    AppLogger.i(
      '[StreamScan] Checking data consistency...',
      'GalleryStreamScanner',
    );

    final snapshotKeys = <String>{
      for (final file in snapshot) _normalizePathKey(file.path),
    };
    final normalizedRoot = p.normalize(p.absolute(rootDir.path));
    final normalizedIncompleteDirs = [
      for (final dir in incompleteDirs) p.normalize(p.absolute(dir)),
    ];

    bool isInsideIncompleteDir(String filePath) {
      if (normalizedIncompleteDirs.isEmpty) return false;
      final absPath = p.normalize(p.absolute(filePath));
      for (final dir in normalizedIncompleteDirs) {
        if (p.equals(dir, absPath) || p.isWithin(dir, absPath)) return true;
      }
      return false;
    }

    final orphanedPaths = <String>[];
    final needsExistsCheck = <String>[];

    for (final path in _existingMap.keys) {
      if (_shouldCancel) return 0;

      final pathKey = _normalizePathKey(path);
      if (snapshotKeys.contains(pathKey)) {
        // Present in the live snapshot -> definitely alive (0 syscalls).
        continue;
      }

      if (isInsideIncompleteDir(path)) {
        // Never tombstone records inside a directory that failed enumeration.
        continue;
      }

      final absPath = p.normalize(p.absolute(path));
      if (rootEnumerationComplete &&
          GalleryImageFiles.accepts(normalizedRoot, absPath)) {
        // Clean, non-cancelled full root enumeration proved absence (0 syscalls).
        orphanedPaths.add(path);
        continue;
      }

      needsExistsCheck.add(path);
    }

    // Verify paths outside the clean snapshot scope (partial snapshot,
    // external roots, or fallback when another sibling dir was inaccessible).
    for (
      var start = 0;
      start < needsExistsCheck.length;
      start += _statBatchSize
    ) {
      if (_shouldCancel) return 0;
      final end = min(start + _statBatchSize, needsExistsCheck.length);
      final slice = needsExistsCheck.sublist(start, end);
      final missing = await Future.wait(
        slice.map((path) async => await File(path).exists() ? null : path),
      );
      if (_shouldCancel) return 0;
      orphanedPaths.addAll(missing.whereType<String>());
    }

    if (orphanedPaths.isNotEmpty && !_shouldCancel) {
      await _dataSource.batchMarkAsDeleted(orphanedPaths);
      _indexWrittenThisRound = true;
      // 从本地缓存中移除并保留副本，供本轮真重命名恢复缓存状态
      for (final path in orphanedPaths) {
        final removed = _existingMap.remove(path);
        if (removed != null) {
          _orphanedRecords[path] = removed;
        }
      }
      AppLogger.i(
        '[StreamScan] Marked ${orphanedPaths.length} orphaned records as deleted',
        'GalleryStreamScanner',
      );
    }

    return orphanedPaths.length;
  }

  /// 检查是否有多个新文件共享同一个候选移动源的签名，避免歧义窃取旧身份。
  Future<void> _detectAmbiguousMoveDestinations(
    List<File> filesToScan, {
    required bool checkConsistency,
  }) async {
    _ambiguousMoveSignatures.clear();
    if (_uniqueSignatureToPath.isEmpty || filesToScan.isEmpty) return;

    final candidateSignatures = <String>{};
    if (checkConsistency) {
      if (_orphanedRecords.isEmpty) return;
      for (final entry in _uniqueSignatureToPath.entries) {
        final sourcePath = entry.value;
        if (sourcePath != null && _orphanedRecords.containsKey(sourcePath)) {
          candidateSignatures.add(entry.key);
        }
      }
    } else {
      final snapshotKeys = <String>{
        for (final file in filesToScan) _normalizePathKey(file.path),
      };
      for (final entry in _uniqueSignatureToPath.entries) {
        final sourcePath = entry.value;
        if (sourcePath != null &&
            !snapshotKeys.contains(_normalizePathKey(sourcePath))) {
          candidateSignatures.add(entry.key);
        }
      }
    }
    if (candidateSignatures.isEmpty) return;

    final untracked = [
      for (final file in filesToScan)
        if (!_existingMap.containsKey(file.path)) file,
    ];
    final seenCandidateSignatures = <String>{};
    for (var start = 0; start < untracked.length; start += _statBatchSize) {
      if (_shouldCancel) return;
      final end = min(start + _statBatchSize, untracked.length);
      final slice = untracked.sublist(start, end);
      final stats = await _statChunk(slice);
      for (final stat in stats) {
        if (stat == null) continue;
        final signature = '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
        if (candidateSignatures.contains(signature) &&
            !seenCandidateSignatures.add(signature)) {
          _ambiguousMoveSignatures.add(signature);
        }
      }
    }
  }

  Future<List<_ScannedFileStat?>> _statChunk(List<File> files) async {
    if (files.isEmpty) return const [];
    final results = List<_ScannedFileStat?>.filled(files.length, null);
    for (var start = 0; start < files.length; start += _statBatchSize) {
      final end = min(start + _statBatchSize, files.length);
      final indices = List<int>.generate(end - start, (i) => start + i);
      await Future.wait(
        indices.map((index) async {
          final file = files[index];
          if (file is GalleryListedFile) {
            results[index] = _ScannedFileStat(
              size: file.size,
              modified: file.modifiedAt,
            );
            return;
          }
          try {
            final stat = await file.stat();
            if (stat.type != FileSystemEntityType.notFound) {
              results[index] = _ScannedFileStat(
                size: stat.size,
                modified: stat.modified,
              );
            }
          } catch (_) {
            // 单个文件 stat 失败由后续主流程统一处理
          }
        }),
      );
    }
    return results;
  }

  bool _isPotentialMoveCandidate(String path, _ScannedFileStat stat) {
    if (_existingMap.containsKey(path)) return false;
    final signature = '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
    final candidateMovedFromPath = _uniqueSignatureToPath[signature];
    return candidateMovedFromPath != null &&
        _normalizePathKey(candidateMovedFromPath) != _normalizePathKey(path) &&
        !_ambiguousMoveSignatures.contains(signature);
  }

  Future<String?> _resolveMovedFromPath(
    String path,
    _ScannedFileStat stat, {
    required ExistingFileCacheEntry? existing,
    required bool rootEnumerationComplete,
  }) async {
    if (existing != null) return null;
    final signature = '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
    final candidateMovedFromPath = _uniqueSignatureToPath[signature];
    if (candidateMovedFromPath == null ||
        _normalizePathKey(candidateMovedFromPath) == _normalizePathKey(path) ||
        _ambiguousMoveSignatures.contains(signature)) {
      return null;
    }

    // If consistency check on a clean complete root enumeration already proved
    // the source path absent, avoid a redundant File.exists() syscall.
    if (rootEnumerationComplete &&
        _orphanedRecords.containsKey(candidateMovedFromPath)) {
      return candidateMovedFromPath;
    }

    if (!await File(candidateMovedFromPath).exists()) {
      return candidateMovedFromPath;
    }
    return null;
  }

  bool _needsUpdate({
    required ExistingFileCacheEntry? existing,
    required _ScannedFileStat stat,
    required bool isMoved,
    required bool retryMissingMetadata,
    required bool retryFailedMetadata,
  }) {
    if (existing == null && !isMoved) return true;
    if (isMoved) return true;
    if (existing == null) return false;

    final (existingSize, existingMtime, _, metadataStatus, lastScannedAt) =
        existing;
    if (stat.size != existingSize ||
        stat.modified.millisecondsSinceEpoch != existingMtime) {
      return true;
    }
    if (lastScannedAt == null) return true;
    return switch (metadataStatus) {
      MetadataStatus.none => retryMissingMetadata,
      MetadataStatus.failed => retryFailedMetadata,
      MetadataStatus.transientFailure => true,
      MetadataStatus.success => false,
    };
  }

  Future<FileProcessingResult> _commitMovedFile(
    String path,
    String fileName,
    _ScannedFileStat stat, {
    required String movedFromPath,
    required ExistingFileCacheEntry? existing,
  }) async {
    try {
      final signature = '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
      final oldImageId = _pathToId[movedFromPath];
      final targetPathExists = _existingMap.containsKey(path);
      if (oldImageId != null && !targetPathExists) {
        AppLogger.d(
          '[StreamScan] Detected move/rename: $movedFromPath -> $path',
          'GalleryStreamScanner',
        );

        await _dataSource.updateFilePath(
          oldImageId,
          path,
          newFileName: fileName,
        );
        _indexWrittenThisRound = true;

        final oldRecord =
            _existingMap.remove(movedFromPath) ??
            _orphanedRecords.remove(movedFromPath);
        if (oldRecord != null) {
          _existingMap[path] = (
            stat.size,
            stat.modified.millisecondsSinceEpoch,
            oldImageId,
            oldRecord.$4,
            DateTime.now(),
          );
        }
        _pathToId.remove(movedFromPath);
        _pathToId[path] = oldImageId;
        _uniqueSignatureToPath.remove(signature);

        return FileProcessingResult(
          path: path,
          stage: FileProcessingStage.completed,
          isNewFile: false,
          metadataUpdated: false,
        );
      }

      // Target unexpectedly collided; fall back to normal parse + upsert.
      final parseResult = await _isolateMetadataService.parseMetadata(
        path,
        config: const IsolateParseConfig(timeout: Duration(seconds: 10)),
      );
      return await _commitParsedFile(
        path,
        fileName,
        stat,
        existing: existing,
        parseResult: parseResult,
      );
    } catch (e) {
      return _recordFileError(path, fileName, e.toString(), existing: existing);
    }
  }

  Future<FileProcessingResult> _commitParsedFile(
    String path,
    String fileName,
    _ScannedFileStat stat, {
    required ExistingFileCacheEntry? existing,
    required IsolateParseResult parseResult,
  }) async {
    try {
      final metadata = parseResult.metadata;
      if (parseResult.wasTimeout) {
        AppLogger.w(
          '[StreamScan] Metadata timeout, continuing scan: $fileName',
          'GalleryStreamScanner',
        );
      }

      final isNewFile = existing == null;
      final hasMetadata = metadata != null && metadata.hasData;
      final statusWithoutMetadata = parseResult.retryable
          ? MetadataStatus.transientFailure
          : MetadataStatus.failed;
      final metadataStatus = hasMetadata
          ? MetadataStatus.success
          : statusWithoutMetadata;

      _indexWrittenThisRound = true;
      final imageId = await _dataSource.upsertImageWithMetadata(
        filePath: path,
        fileName: fileName,
        fileSize: stat.size,
        createdAt: stat.modified,
        modifiedAt: stat.modified,
        metadata: metadata,
        statusWithoutMetadata: statusWithoutMetadata,
        lastScannedAt: DateTime.now(),
      );

      if (hasMetadata) {
        _stateManager.incrementMetadataCacheCount();
      } else {
        _stateManager.incrementFailedCount();
      }

      final signature = '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
      _existingMap[path] = (
        stat.size,
        stat.modified.millisecondsSinceEpoch,
        imageId,
        metadataStatus,
        DateTime.now(),
      );
      _pathToId[path] = imageId;
      if (_uniqueSignatureToPath.containsKey(signature)) {
        _uniqueSignatureToPath[signature] = null;
      } else {
        _uniqueSignatureToPath[signature] = path;
      }

      return FileProcessingResult(
        path: path,
        stage: parseResult.retryable
            ? FileProcessingStage.error
            : FileProcessingStage.completed,
        metadata: metadata,
        isNewFile: isNewFile,
        metadataUpdated: hasMetadata,
        error: parseResult.retryable ? parseResult.error : null,
      );
    } catch (e) {
      return _recordFileError(path, fileName, e.toString(), existing: existing);
    }
  }

  FileProcessingResult _recordFileError(
    String path,
    String fileName,
    String error, {
    ExistingFileCacheEntry? existing,
  }) {
    AppLogger.w(
      '[StreamScan] Error processing $fileName: $error',
      'GalleryStreamScanner',
    );
    _stateManager.incrementFailedCount();
    final record = existing ?? _existingMap[path];
    if (record != null) {
      final (existingSize, existingMtime, existingId, _, _) = record;
      _existingMap[path] = (
        existingSize,
        existingMtime,
        existingId,
        MetadataStatus.failed,
        DateTime.now(),
      );
    }
    return FileProcessingResult(
      path: path,
      stage: FileProcessingStage.error,
      error: error,
    );
  }

  Future<List<File>> _createFileSnapshotWithCompleteness(
    Directory rootDir, {
    required List<String> incompleteDirs,
  }) async {
    final files = await _imageFiles.list(
      rootDir.absolute,
      onIncompleteDirectory: (dir) => incompleteDirs.add(dir.path),
    );
    if (_shouldCancel) return const [];
    return freezeFileSnapshot(rootDir, files);
  }

  @visibleForTesting
  Future<List<File>> createFileSnapshot(Directory rootDir) =>
      _createFileSnapshotWithCompleteness(rootDir, incompleteDirs: <String>[]);

  @visibleForTesting
  List<File> freezeFileSnapshot(Directory rootDir, Iterable<File> files) {
    final rootPath = p.normalize(p.absolute(rootDir.path));
    final seen = <String>{};
    final snapshot = <File>[];

    for (final file in files) {
      final absolutePath = p.normalize(p.absolute(file.path));
      final pathKey = Platform.isWindows
          ? absolutePath.toLowerCase()
          : absolutePath;
      if (!GalleryImageFiles.accepts(rootPath, absolutePath) ||
          !seen.add(pathKey)) {
        continue;
      }
      if (file is GalleryListedFile) {
        snapshot.add(
          GalleryListedFile(
            File(absolutePath),
            modifiedAt: file.modifiedAt,
            size: file.size,
          ),
        );
      } else {
        snapshot.add(File(absolutePath));
      }
    }

    return List<File>.unmodifiable(snapshot);
  }

  List<File> _prioritizeSnapshot(
    List<File> snapshot,
    List<String> priorityPaths,
  ) {
    if (snapshot.isEmpty || priorityPaths.isEmpty) return snapshot;

    String pathKey(String path) {
      final normalized = p.normalize(p.absolute(path));
      return Platform.isWindows ? normalized.toLowerCase() : normalized;
    }

    final byPath = <String, File>{
      for (final file in snapshot) pathKey(file.path): file,
    };
    final emitted = <String>{};
    final ordered = <File>[];

    for (final priorityPath in priorityPaths) {
      final key = pathKey(priorityPath);
      final file = byPath[key];
      if (file != null && emitted.add(key)) ordered.add(file);
    }
    for (final file in snapshot) {
      final key = pathKey(file.path);
      if (emitted.add(key)) ordered.add(file);
    }

    return List<File>.unmodifiable(ordered);
  }

  /// 转换阶段到 ScanPhase
  ScanPhase _stageToPhase(FileProcessingStage stage) {
    switch (stage) {
      case FileProcessingStage.discovered:
      case FileProcessingStage.indexing:
        return ScanPhase.scanning;
      case FileProcessingStage.extracting:
        return ScanPhase.parsing;
      case FileProcessingStage.caching:
        return ScanPhase.indexing;
      case FileProcessingStage.completed:
      case FileProcessingStage.skipped:
        return ScanPhase.completed;
      case FileProcessingStage.error:
        return ScanPhase.idle;
    }
  }
}

List<String> buildRetryPriorityPaths(
  Map<String, ExistingFileCacheEntry> existingMap, {
  required bool retryMissingMetadata,
  required bool retryFailedMetadata,
}) {
  final candidates =
      existingMap.entries.where((entry) {
        final status = entry.value.$4;
        return status == MetadataStatus.transientFailure ||
            (retryMissingMetadata && status == MetadataStatus.none) ||
            (retryFailedMetadata && status == MetadataStatus.failed);
      }).toList()..sort((a, b) {
        final aScannedAt = a.value.$5;
        final bScannedAt = b.value.$5;

        if (aScannedAt == null && bScannedAt == null) {
          return a.key.compareTo(b.key);
        }
        if (aScannedAt == null) return -1;
        if (bScannedAt == null) return 1;

        final compare = aScannedAt.compareTo(bScannedAt);
        if (compare != 0) {
          return compare;
        }

        return a.key.compareTo(b.key);
      });

  return candidates.map((entry) => entry.key).toList(growable: false);
}

final class _ScannedFileStat {
  const _ScannedFileStat({required this.size, required this.modified});

  final int size;
  final DateTime modified;
}

final class _PendingMetadataParse {
  const _PendingMetadataParse({required this.fileSize, required this.future});

  final int fileSize;
  final Future<IsolateParseResult> future;
}
