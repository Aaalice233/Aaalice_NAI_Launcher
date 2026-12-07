import 'dart:async';
import 'dart:io';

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
      _isolateMetadataService = IsolateMetadataService.instance;

  GalleryStreamScanner.forTesting({
    required GalleryDataSource dataSource,
    required IsolateMetadataService metadataService,
  }) : _dataSource = dataSource,
       _isolateMetadataService = metadataService;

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

        // 2. 【新增】检查数据一致性：删除数据库中不存在于文件系统的记录
        if (checkConsistency) {
          await _fixDataConsistency();
        }

        final retryPriorityPaths = buildRetryPriorityPaths(
          _existingMap,
          retryMissingMetadata: retryMissingMetadata,
          retryFailedMetadata: retryFailedMetadata,
        );

        // 3. Enumerate once, freeze the result, and only reorder entries that
        // are already in that snapshot. File-system changes after this point
        // are deliberately deferred to the next scan.
        final snapshot = suppliedSnapshot ?? await createFileSnapshot(rootDir);
        if (_shouldCancel) {
          if (_stateManager.status != ScanStatus.cancelled) {
            _stateManager.cancelScan();
          }
          return;
        }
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

        // 5. 流式处理：发现文件 → 立即处理
        // 【修复】使用预统计的总数，让进度显示更直观（如 0/8751 → 8751/8751）
        var stats = StreamScanStats(totalDiscovered: totalFiles);
        var processedCount = 0;
        var skippedCount = 0; // 【调试】统计跳过的文件数

        for (final file in filesToScan) {
          if (_isActiveScanCancelled) break;

          // 立即处理这个文件
          final result = await _processSingleFile(
            file,
            stats,
            retryMissingMetadata: retryMissingMetadata,
            retryFailedMetadata: retryFailedMetadata,
          );

          // 更新统计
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
            withMetadata: result.metadata != null && result.metadata!.hasData
                ? stats.withMetadata + 1
                : stats.withMetadata,
            failed: isError ? stats.failed + 1 : stats.failed,
            currentFile: p.basename(file.path),
            // 【修复】不覆盖 currentStage，保留 _processSingleFile 内部设置的阶段
            progress: totalFiles > 0 ? processedCount / totalFiles : 0.0,
          );

          // 【调试】每100个文件打印一次跳过统计
          if (processedCount % 100 == 0) {
            AppLogger.d(
              '[StreamScan] Progress: $processedCount/$totalFiles, '
                  'skipped: $skippedCount (${(skippedCount / processedCount * 100).toStringAsFixed(1)}%)',
              'GalleryStreamScanner',
            );
          }

          // 发送结果
          _resultController.add(result);
          _statsController.add(stats);

          // 回调
          onFileProcessed?.call(result, stats);

          if (_isActiveScanCancelled) break;

          // 更新 ScanStateManager（使用固定的总数）
          _stateManager.updateProgress(
            processed: processedCount,
            total: totalFiles,
            currentFile: p.basename(file.path),
            phase: _stageToPhase(result.stage),
          );

          // Yield after every file so database callbacks, input, and frames are
          // never starved by a large sequence of fast scan operations.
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
  /// 检查数据库中所有未删除的记录，如果文件不存在则标记为已删除
  /// 返回被标记为删除的记录数量
  Future<int> _fixDataConsistency() async {
    AppLogger.i(
      '[StreamScan] Checking data consistency...',
      'GalleryStreamScanner',
    );

    final orphanedPaths = <String>[];

    for (final entry in _existingMap.entries) {
      if (_shouldCancel) break;

      final path = entry.key;
      final file = File(path);

      if (!await file.exists()) {
        orphanedPaths.add(path);
      }
    }

    if (orphanedPaths.isNotEmpty) {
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

    final seenCandidateSignatures = <String>{};
    for (final file in filesToScan) {
      if (_shouldCancel) return;
      if (_existingMap.containsKey(file.path)) continue;
      try {
        final stat = await file.stat();
        final signature = '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
        if (candidateSignatures.contains(signature) &&
            !seenCandidateSignatures.add(signature)) {
          _ambiguousMoveSignatures.add(signature);
        }
      } catch (_) {
        // 单个文件 stat 失败由后续主流程统一处理
      }
    }
  }

  /// 处理单个文件
  Future<FileProcessingResult> _processSingleFile(
    File file,
    StreamScanStats stats, {
    bool retryMissingMetadata = false,
    bool retryFailedMetadata = false,
  }) async {
    final path = file.path;
    final fileName = p.basename(path);

    // 【修复】在 try 外获取 existing，确保 catch 块也能访问
    final existing = _existingMap[path];

    try {
      // 阶段1: 索引检查
      _updateStage(stats, FileProcessingStage.indexing, fileName);

      final stat = await file.stat();

      // 【调试日志】打印缓存命中情况
      if (existing != null) {
        final (_, _, _, metadataStatus, lastScannedAt) = existing;
        AppLogger.d(
          '[StreamScan] Cache hit: $fileName, '
              'status=${metadataStatus.name}, lastScannedAt=$lastScannedAt',
          'GalleryStreamScanner',
        );
      } else {
        AppLogger.d(
          '[StreamScan] Cache miss: $fileName',
          'GalleryStreamScanner',
        );
      }

      // 仅当目标路径尚未入库、存在唯一匹配签名、没有歧义副本且源路径确实已从磁盘消失时才视为移动/重命名
      final signature = '${stat.size}:${stat.modified.millisecondsSinceEpoch}';
      final candidateMovedFromPath = existing == null
          ? _uniqueSignatureToPath[signature]
          : null;
      String? movedFromPath;
      if (candidateMovedFromPath != null &&
          _normalizePathKey(candidateMovedFromPath) !=
              _normalizePathKey(path) &&
          !_ambiguousMoveSignatures.contains(signature) &&
          !await File(candidateMovedFromPath).exists()) {
        movedFromPath = candidateMovedFromPath;
      }
      final bool isMoved = movedFromPath != null;

      final bool needsUpdate;
      if (existing == null && !isMoved) {
        needsUpdate = true; // 真正的新文件
      } else if (isMoved) {
        needsUpdate = true; // 移动/重命名，需要更新路径
      } else if (existing != null) {
        final (existingSize, existingMtime, _, metadataStatus, lastScannedAt) =
            existing;
        if (stat.size != existingSize ||
            stat.modified.millisecondsSinceEpoch != existingMtime) {
          needsUpdate = true; // 文件已变化
        } else if (lastScannedAt == null) {
          needsUpdate = true; // 从未扫描（迁移后的旧数据）
        } else if (metadataStatus == MetadataStatus.none) {
          needsUpdate = retryMissingMetadata;
          AppLogger.d(
            retryMissingMetadata
                ? '[StreamScan] Retry missing metadata: $fileName, '
                      'last scanned at $lastScannedAt'
                : '[StreamScan] Skip re-scan (no metadata): $fileName, '
                      'last scanned at $lastScannedAt',
            'GalleryStreamScanner',
          );
        } else if (metadataStatus == MetadataStatus.failed) {
          needsUpdate = retryFailedMetadata;
          AppLogger.d(
            retryFailedMetadata
                ? '[StreamScan] Retry failed metadata: $fileName, '
                      'last scanned at $lastScannedAt'
                : '[StreamScan] Skip re-scan (failed metadata): $fileName, '
                      'last scanned at $lastScannedAt',
            'GalleryStreamScanner',
          );
        } else if (metadataStatus == MetadataStatus.transientFailure) {
          needsUpdate = true;
          AppLogger.d(
            '[StreamScan] Retry transient metadata failure: $fileName',
            'GalleryStreamScanner',
          );
        } else {
          needsUpdate = false; // 无需处理
        }
      } else {
        needsUpdate = false;
      }

      if (!needsUpdate) {
        // 【新增】增加跳过计数
        _stateManager.incrementSkippedCount();
        return FileProcessingResult(
          path: path,
          stage: FileProcessingStage.skipped,
        );
      }

      // 【新增】处理移动/重命名：直接更新路径，不重新提取元数据
      if (isMoved) {
        final oldImageId = _pathToId[movedFromPath];
        // 【修复】检查目标路径是否已存在于数据库中，避免 UNIQUE 约束冲突
        final targetPathExists = _existingMap.containsKey(path);
        if (oldImageId != null && !targetPathExists) {
          AppLogger.d(
            '[StreamScan] Detected move/rename: $movedFromPath -> $path',
            'GalleryStreamScanner',
          );

          // 更新文件路径
          await _dataSource.updateFilePath(
            oldImageId,
            path,
            newFileName: fileName,
          );
          _indexWrittenThisRound = true;

          // 更新本地缓存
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

          // 清除该签名的映射（避免重复匹配）
          _uniqueSignatureToPath.remove(signature);

          return FileProcessingResult(
            path: path,
            stage: FileProcessingStage.completed,
            isNewFile: false,
            metadataUpdated: false,
          );
        }
      }

      // 阶段2: 提取元数据（仅对真正的新文件或变更文件）
      _updateStage(stats, FileProcessingStage.extracting, fileName);
      final parseResult = await _isolateMetadataService.parseMetadata(
        file.path,
        config: const IsolateParseConfig(timeout: Duration(seconds: 10)),
      );
      final metadata = parseResult.metadata;

      if (parseResult.wasTimeout) {
        AppLogger.w(
          '[StreamScan] Metadata timeout, continuing scan: $fileName',
          'GalleryStreamScanner',
        );
      }

      // 阶段3: 写入数据库
      _updateStage(stats, FileProcessingStage.caching, fileName);

      final isNewFile = existing == null;
      final hasMetadata = metadata != null && metadata.hasData;
      final statusWithoutMetadata = parseResult.retryable
          ? MetadataStatus.transientFailure
          : MetadataStatus.failed;
      final metadataStatus = hasMetadata
          ? MetadataStatus.success
          : statusWithoutMetadata;

      // 图片行可能先于元数据落库，写入中途失败也要让统计失效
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
        // 更新 ScanStateManager 的元数据计数
        _stateManager.incrementMetadataCacheCount();
      } else {
        // Keep progress classification aligned with the persisted failed
        // metadata status. Otherwise each metadata-free image accumulates in
        // the UI's transient "processing" segment after it has completed.
        _stateManager.incrementFailedCount();
      }

      // 【修复】无论是否有元数据，都更新本地缓存，确保 lastScannedAt 被设置
      // 这样下次扫描时可以正确跳过已处理的文件
      _existingMap[path] = (
        stat.size,
        stat.modified.millisecondsSinceEpoch,
        imageId,
        metadataStatus,
        DateTime.now(), // 关键：确保 lastScannedAt 被设置
      );

      // 更新路径映射；同签名被新文件复用后标记为歧义，避免后续文件误认移动
      _pathToId[path] = imageId;
      if (_uniqueSignatureToPath.containsKey(signature)) {
        _uniqueSignatureToPath[signature] = null;
      } else {
        _uniqueSignatureToPath[signature] = path;
      }

      // 阶段4: 完成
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
      AppLogger.w(
        '[StreamScan] Error processing $fileName: $e',
        'GalleryStreamScanner',
      );

      // 【修复】增加失败计数
      _stateManager.incrementFailedCount();

      // 【修复】即使处理失败，也更新缓存标记为已扫描
      // 避免每次扫描都重复处理有问题的文件
      if (existing != null) {
        final (existingSize, existingMtime, existingId, _, _) = existing;
        _existingMap[path] = (
          existingSize,
          existingMtime,
          existingId,
          MetadataStatus.failed,
          DateTime.now(), // 标记为已扫描，即使失败
        );
      }

      return FileProcessingResult(
        path: path,
        stage: FileProcessingStage.error,
        error: e.toString(),
      );
    }
  }

  /// 更新当前阶段
  ///
  /// 【重要】同时更新 _statsController 和 ScanStateManager，
  /// 确保 UI 能实时看到阶段变化
  void _updateStage(
    StreamScanStats stats,
    FileProcessingStage stage,
    String fileName,
  ) {
    // 更新本地 stats controller（供内部使用）
    _statsController.add(
      stats.copyWith(currentStage: stage, currentFile: fileName),
    );

    // 【修复】同步更新 ScanStateManager，让 UI 能看到阶段变化
    _stateManager.updateProgress(
      currentFile: fileName,
      phase: _stageToPhase(stage),
    );
  }

  @visibleForTesting
  Future<List<File>> createFileSnapshot(Directory rootDir) async {
    final files = await const GalleryImageFiles().list(rootDir.absolute);
    if (_shouldCancel) return const [];
    return freezeFileSnapshot(rootDir, files);
  }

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
      snapshot.add(File(absolutePath));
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
