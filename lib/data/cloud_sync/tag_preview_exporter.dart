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
    final changed = <({String path, String stamp})>[];
    Future<void> lookUp(String path) async {
      final stamp = await _io.thumbnailStamp(path);
      if (stamp == null) return;
      final known = await _cache.find(path, stamp);
      known == null
          ? changed.add((path: path, stamp: stamp))
          : previews[path] = known;
    }

    await mapInBatches(paths, lookUp, token: OperationToken.current);
    await _cache.retain(paths);
    var completed = 0;
    try {
      await BoundedTransferScheduler(maxConcurrentItems: _concurrency).run(
        items: [
          for (final original in changed)
            BoundedTransferItem(value: original, bytes: 0),
        ],
        token: OperationToken.current ?? OperationToken(),
        transfer: (original) async {
          final (:path, :stamp) = original;
          final CompressedTagThumbnail(:bytes) = await _compressor.compress(
            _io.openThumbnail(path),
          );
          previews[path] = await _cache.add(path, stamp, bytes);
          StepProgress.report(++completed, changed.length);
        },
      );
    } finally {
      await _cache.save();
    }
    return previews;
  }
}
