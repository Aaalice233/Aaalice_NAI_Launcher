import 'dart:async';
import 'dart:collection';

import '../../../core/utils/app_logger.dart';
import '../../../data/models/gallery/local_image_record.dart';

typedef GroupedRecordLoader =
    Future<List<LocalImageRecord>> Function(List<String> paths);

/// 分组列表只持有摘要，已挂载的卡片在这里合批读取完整记录。
class GroupedRecordDetails {
  GroupedRecordDetails({required GroupedRecordLoader load, this.capacity = 240})
    : _load = load;

  final GroupedRecordLoader _load;
  final int capacity;

  // 按实例缓存：列表重载会换新实例，旧元数据随之失效
  final _loaded = LinkedHashMap<LocalImageRecord, LocalImageRecord>.identity();
  final _pending =
      LinkedHashMap<LocalImageRecord, Completer<LocalImageRecord?>>.identity();
  bool _loading = false;

  /// 完整记录读得更晚，只有收藏以摘要为准：切换收藏后已读到的记录不会跟着变。
  static LocalImageRecord merge(
    LocalImageRecord summary,
    LocalImageRecord? details,
  ) => details?.copyWith(isFavorite: summary.isFavorite) ?? summary;

  // 数据库查询失败时底层返回空结果，靠索引里的状态分辨是没读到还是本来就没有
  static bool _isIncomplete(
    LocalImageRecord summary,
    LocalImageRecord details,
  ) =>
      summary.metadataStatus == MetadataStatus.success &&
      details.metadata == null;

  /// 读取失败或文件已不在时返回 null，下次挂载会重试。
  Future<LocalImageRecord?> resolve(LocalImageRecord summary) {
    final loaded = _loaded.remove(summary);
    if (loaded != null) {
      _loaded[summary] = loaded;
      return Future.value(loaded);
    }
    final pending = _pending[summary] ??= Completer();
    if (!_loading) {
      _loading = true;
      scheduleMicrotask(_drain);
    }
    return pending.future;
  }

  /// 卡片滚出视口后不再占用后续批次。
  void cancel(LocalImageRecord summary) =>
      _pending.remove(summary)?.complete(null);

  Future<void> _drain() async {
    try {
      while (_pending.isNotEmpty) {
        final batch = _pending.entries.toList(growable: false);
        _pending.clear();
        await _loadBatch(batch);
      }
    } finally {
      _loading = false;
    }
  }

  Future<void> _loadBatch(
    List<MapEntry<LocalImageRecord, Completer<LocalImageRecord?>>> batch,
  ) async {
    var byPath = const <String, LocalImageRecord>{};
    try {
      final records = await _load([
        for (final MapEntry(key: summary) in batch) summary.path,
      ]);
      byPath = {for (final record in records) record.path: record};
    } catch (error) {
      AppLogger.w(
        'Failed to load grouped gallery details: ${error.runtimeType}',
        'GalleryContent',
      );
    }
    for (final MapEntry(key: summary, value: completer) in batch) {
      final details = byPath[summary.path];
      if (details != null && !_isIncomplete(summary, details)) {
        _remember(summary, details);
      }
      completer.complete(details);
    }
  }

  void _remember(LocalImageRecord summary, LocalImageRecord details) {
    _loaded[summary] = details;
    if (_loaded.length > capacity) _loaded.remove(_loaded.keys.first);
  }
}
