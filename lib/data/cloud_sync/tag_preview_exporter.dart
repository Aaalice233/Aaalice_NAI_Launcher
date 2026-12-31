import 'dart:io';

import '../../core/cloud_sync/bounded_transfer_scheduler.dart';
import '../../core/cloud_sync/data_source.dart';
import '../../core/cloud_sync/item_batches.dart';
import '../../core/cloud_sync/operation.dart';
import '../../core/cloud_sync/step_progress.dart';
import '../../core/utils/isolate_pool.dart';
import '../services/tag_library_io_service.dart';
import 'compressed_preview_cache.dart';
import 'tag_library_thumbnail_compressor.dart';

/// 准备词库预览图的备份内容。压缩一张要零点几秒，原图没变就沿用上次的结果。
class TagPreviewExporter {
  const TagPreviewExporter(this._io, this._compressor, this._cache);

  final TagLibraryIOService _io;
  final TagLibraryThumbnailCompressor _compressor;
  final CompressedPreviewCache _cache;

  /// 每张图解码后占几十 MiB，手机上一张一张来。
  static int get _concurrency =>
      Platform.isAndroid ? 1 : ComputeGate().maxConcurrentTasks;

  /// 返回各原图的备份内容；已经不存在的原图不在其中。
  Future<Map<String, CloudSyncPayload>> export(Set<String> paths) async {
    final previews = <String, CloudSyncPayload>{};
    final unknown = <String>[];
    Future<void> lookUp(String path) async {
      final stamp = await _io.thumbnailStamp(path);
      if (stamp == null) return;
      final known = await _cache.find(path, stamp);
      known == null ? unknown.add(path) : previews[path] = known;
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
          if (await _compress(path) case final preview?) {
            previews[path] = preview;
          }
          StepProgress.add(1);
        },
      );
    } finally {
      await _cache.save();
    }
    return previews;
  }

  /// 压缩几百张要好一阵，轮到时条目可能已经换了图、旧图也删了，这时返回 null。
  Future<CloudSyncPayload?> _compress(String path) async {
    final stamp = await _io.thumbnailStamp(path);
    final original = stamp == null ? null : await _io.readThumbnail(path);
    if (original == null) return null;
    // 读取期间被换掉的图，不能记在原来那张名下。
    final isSettled = await _io.thumbnailStamp(path) == stamp;
    final CompressedTagThumbnail(:bytes) = await _compressor.compress(original);
    return _cache.add(path, isSettled ? stamp : null, bytes);
  }
}
