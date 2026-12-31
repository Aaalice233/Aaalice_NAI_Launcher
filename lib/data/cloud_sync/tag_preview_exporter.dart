import 'dart:io';

import '../../core/cloud_sync/bounded_transfer_scheduler.dart';
import '../../core/cloud_sync/data_source.dart';
import '../../core/cloud_sync/item_batches.dart';
import '../../core/cloud_sync/operation.dart';
import '../../core/cloud_sync/step_progress.dart';
import '../../core/cloud_sync/telemetry_log.dart';
import '../../core/utils/isolate_pool.dart';
import '../services/tag_library_io_service.dart';
import 'compressed_preview_cache.dart';
import 'tag_library_thumbnail_compressor.dart';

/// 各原图的备份内容，以及无法解码的原图当时的大小和时间。
typedef ExportedTagPreviews = ({
  Map<String, CloudSyncPayload> previews,
  Map<String, String> damaged,
});

/// 准备词库预览图的备份内容。压缩一张要零点几秒，原图没变就沿用上次的结果。
class TagPreviewExporter {
  TagPreviewExporter(this._io, this._compressor, this._cache);

  final TagLibraryIOService _io;
  final TagLibraryThumbnailCompressor _compressor;
  final CompressedPreviewCache _cache;

  /// 上次整理的结果，也包括内存不足而没有记入 [_cache] 的。
  Map<String, String> _lastDamaged = const {};

  /// 每张图解码后占几十 MiB，手机上一张一张来。
  static int get _concurrency =>
      Platform.isAndroid ? 1 : ComputeGate().maxConcurrentTasks;

  /// 已经不存在的原图不在结果中；读取失败仍会抛出，文件可能只是暂时被占用。
  Future<ExportedTagPreviews> export(Set<String> paths) async {
    final previews = <String, CloudSyncPayload>{};
    final damaged = <String, String>{};
    final unknown = <String>[];
    Future<void> lookUp(String path) async {
      final stamp = await _io.thumbnailStamp(path);
      if (stamp == null) return;
      if (await _cache.isDamaged(path, stamp)) {
        damaged[path] = stamp;
      } else if (await _cache.find(path, stamp) case final known?) {
        previews[path] = known;
      } else {
        unknown.add(path);
      }
    }

    await mapInBatches(paths, lookUp, token: OperationToken.current);
    await _cache.retain(paths);
    try {
      await BoundedTransferScheduler(maxConcurrentItems: _concurrency).run(
        items: [
          for (final path in unknown)
            BoundedTransferItem(value: path, bytes: 0),
        ],
        token: OperationToken.current ?? OperationToken(),
        transfer: (path) async {
          await _prepare(path, previews: previews, damaged: damaged);
          StepProgress.add(1);
        },
      );
    } finally {
      await _cache.save();
    }
    if (damaged.isNotEmpty) {
      logCloudSyncMetrics(
        'Cloud sync cannot decode some tag previews: count=${damaged.length}',
      );
    }
    _lastDamaged = damaged;
    return (previews: previews, damaged: damaged);
  }

  /// 上次整理时这张图是否无法解码。不重新解码，之后换过的图算没有损坏。
  Future<bool> isKnownDamaged(String? path) async {
    final stamp = await _io.thumbnailStamp(path);
    return stamp != null &&
        (_lastDamaged[path] == stamp || await _cache.isDamaged(path!, stamp));
  }

  /// 压缩几百张要好一阵，轮到时条目可能已经换了图、旧图也删了，这时两边都不记。
  Future<void> _prepare(
    String path, {
    required Map<String, CloudSyncPayload> previews,
    required Map<String, String> damaged,
  }) async {
    final stamp = await _io.thumbnailStamp(path);
    if (stamp == null) return;
    final original = await _io.readThumbnail(path);
    if (original == null) return;
    // 读取期间被换掉的图，不能记在原来那张名下。
    final isSettled = await _io.thumbnailStamp(path) == stamp;
    try {
      final CompressedTagThumbnail(:bytes) = await _compressor.compress(
        original,
      );
      previews[path] = await _cache.add(path, isSettled ? stamp : null, bytes);
    } on UndecodableThumbnailException catch (error) {
      damaged[path] = stamp;
      if (isSettled && !error.ranOutOfMemory) {
        await _cache.addDamaged(path, stamp);
      }
    }
  }
}
