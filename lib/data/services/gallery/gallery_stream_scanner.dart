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
import 'gallery_index_reconciler.dart';
import 'scan_config.dart';
import 'scan_state_manager.dart';

export 'gallery_index_reconciler.dart' show ExistingFileCacheEntry;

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
  final GalleryImageFiles _images;

  // 状态
  bool _isRunning = false;
  bool _shouldCancel = false;
  bool _indexWrittenThisRound = false;

  static const _statBatchSize = 64;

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
      _images = const GalleryImageFiles();

  GalleryStreamScanner.forTesting({
    required GalleryDataSource dataSource,
    required IsolateMetadataService metadataService,
    GalleryImageFiles images = const GalleryImageFiles(),
  }) : _dataSource = dataSource,
       _isolateMetadataService = metadataService,
       _images = images;

  /// 开始流式扫描
  ///
  /// [onFileProcessed] - 每个文件处理完成时的回调
  /// [checkConsistency] - 是否在扫描前接上移动过的图，并标记已不在磁盘上的图
  /// [retryMissingMetadata] - 是否重新尝试尚未解析元数据的历史文件
  /// [retryFailedMetadata] - 是否重新尝试历史上提取失败的文件
  /// [fileSnapshot] - 调用方已枚举时复用同一份文件快照
  /// [unreadDirectories] - 枚举 [fileSnapshot] 时没能读全的目录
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
    List<Directory> unreadDirectories = const [],
  }) {
    // Copy caller-owned lists before the first await so later mutations cannot
    // change either the total or the files processed by this scan.
    final suppliedSnapshot = fileSnapshot == null
        ? null
        : freezeFileSnapshot(rootDir, fileSnapshot);
    final unread = [...unreadDirectories];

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

        // 2. Enumerate once, freeze the result, and only reorder entries that
        // are already in that snapshot. File-system changes after this point
        // are deliberately deferred to the next scan.
        final snapshot =
            suppliedSnapshot ??
            await createFileSnapshot(
              rootDir,
              onIncompleteDirectory: unread.add,
            );

        // 3. 让索引里的路径跟上磁盘上的移动与删除
        if (checkConsistency) {
          await GalleryIndexReconciler(
            dataSource: _dataSource,
            root: rootDir,
            snapshot: snapshot,
            unreadDirectories: unread,
            index: _existingMap,
            isCancelled: () => _shouldCancel,
            onIndexWritten: () => _indexWrittenThisRound = true,
          ).reconcile();
        }

        final retryPriorityPaths = buildRetryPriorityPaths(
          _existingMap,
          retryMissingMetadata: retryMissingMetadata,
          retryFailedMetadata: retryFailedMetadata,
        );

        final filesToScan = _prioritizeSnapshot(snapshot, retryPriorityPaths);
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

        var fileStats = const <FileStat?>[];
        for (final (index, file) in filesToScan.indexed) {
          final batchIndex = index % _statBatchSize;
          if (batchIndex == 0 && !_shouldCancel) {
            fileStats = await GalleryImageFiles.stat(
              filesToScan.sublist(
                index,
                min(index + _statBatchSize, totalFiles),
              ),
            );
          }
          // 读取这一批属性期间也可能取消
          if (_shouldCancel) break;

          final result =
              _skipUnchanged(
                file.path,
                fileStats[batchIndex],
                retryMissingMetadata: retryMissingMetadata,
                retryFailedMetadata: retryFailedMetadata,
              ) ??
              await _processSingleFile(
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

          // 更新 ScanStateManager（使用固定的总数）
          _stateManager.updateProgress(
            processed: processedCount,
            total: totalFiles,
            currentFile: p.basename(file.path),
            phase: _stageToPhase(result.stage),
          );

          // Yield after every processed file so database callbacks, input, and
          // frames are never starved. Runs of unchanged files yield per batch.
          if (!isSkipped || batchIndex == _statBatchSize - 1) {
            await Future<void>.delayed(Duration.zero);
          }
        }

        // 扫描完成
        _stateManager.completeScan();
        AppLogger.i(
          '[StreamScan] Scan completed: ${stats.totalDiscovered} discovered, '
              '${stats.processed} processed, ${stats.withMetadata} with metadata, '
              '${stats.skipped} skipped (${(stats.skipped / stats.totalDiscovered * 100).toStringAsFixed(1)}%)',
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

  /// 取消扫描
  void cancel() {
    _shouldCancel = true;
    AppLogger.i('[StreamScan] Scan cancelled by user', 'GalleryStreamScanner');
  }

  /// 预加载现有记录
  Future<int> _preloadExistingRecords() async {
    final existingRecords = await _dataSource.getAllImages();
    _existingMap.clear();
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

  bool _needsUpdate(
    String path,
    FileStat stat, {
    required bool retryMissingMetadata,
    required bool retryFailedMetadata,
  }) {
    final existing = _existingMap[path];
    if (existing == null) return true;

    final (size, modifiedAt, _, metadataStatus, lastScannedAt) = existing;
    if (stat.size != size ||
        stat.modified.millisecondsSinceEpoch != modifiedAt ||
        lastScannedAt == null) {
      return true;
    }
    return switch (metadataStatus) {
      MetadataStatus.success => false,
      MetadataStatus.none => retryMissingMetadata,
      MetadataStatus.failed => retryFailedMetadata,
      MetadataStatus.transientFailure => true,
    };
  }

  /// 批量读到的属性只用来跳过没变的文件，要写库的文件由
  /// [_processSingleFile] 重新读取，避免用到排队期间已过时的属性。
  FileProcessingResult? _skipUnchanged(
    String path,
    FileStat? stat, {
    required bool retryMissingMetadata,
    required bool retryFailedMetadata,
  }) =>
      stat == null ||
          _needsUpdate(
            path,
            stat,
            retryMissingMetadata: retryMissingMetadata,
            retryFailedMetadata: retryFailedMetadata,
          )
      ? null
      : _skip(path);

  FileProcessingResult _skip(String path) {
    _stateManager.incrementSkippedCount();
    return FileProcessingResult(path: path, stage: FileProcessingStage.skipped);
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
      // 枚举之后被删的文件留给下次一致性检查，写库会留下 -1 字节的失败记录
      if (stat.type == FileSystemEntityType.notFound) return _skip(path);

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

      if (!_needsUpdate(
        path,
        stat,
        retryMissingMetadata: retryMissingMetadata,
        retryFailedMetadata: retryFailedMetadata,
      )) {
        return _skip(path);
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
  Future<List<File>> createFileSnapshot(
    Directory rootDir, {
    void Function(Directory directory)? onIncompleteDirectory,
  }) async {
    if (_shouldCancel) return const [];
    final files = await _images.list(
      rootDir.absolute,
      onIncompleteDirectory: onIncompleteDirectory,
    );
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
      case FileProcessingStage.skipped:
        return ScanPhase.scanning;
      case FileProcessingStage.extracting:
        return ScanPhase.parsing;
      case FileProcessingStage.caching:
        return ScanPhase.indexing;
      case FileProcessingStage.completed:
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
