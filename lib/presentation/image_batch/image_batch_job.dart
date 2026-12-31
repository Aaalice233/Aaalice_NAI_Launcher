import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';

import '../screens/derivatives/derivative_source.dart';
import 'image_batch_operation.dart';

/// 一张图处理后写进图库的文件。
@immutable
class ImageBatchOutput {
  const ImageBatchOutput({
    required this.path,
    required this.width,
    required this.height,
    this.leftOutOfHistory = false,
  });

  final String path;
  final int width;
  final int height;

  /// 本该加入生成历史，但没能加入。
  final bool leftOutOfHistory;
}

enum ImageBatchItemStatus { pending, running, saved, failed }

@immutable
class ImageBatchItem {
  const ImageBatchItem(this.source)
    : status = ImageBatchItemStatus.pending,
      output = null,
      error = null;

  const ImageBatchItem.running(this.source)
    : status = ImageBatchItemStatus.running,
      output = null,
      error = null;

  const ImageBatchItem.saved(this.source, ImageBatchOutput this.output)
    : status = ImageBatchItemStatus.saved,
      error = null;

  const ImageBatchItem.failed(this.source, Object this.error)
    : status = ImageBatchItemStatus.failed,
      output = null;

  final DerivativeSource source;
  final ImageBatchItemStatus status;
  final ImageBatchOutput? output;
  final Object? error;

  /// 已经处理好，重试时不再处理，也不再收费。
  bool get onlyNeedsSaving => error is ImageBatchSaveException;
}

enum ImageBatchPhase {
  running,

  /// 已要求停止，等当前这张收尾。
  stopping,

  /// 每张都要用户点一次，正等着下一次。
  awaitingUser,

  /// 没有在处理：全部跑完，或中途停下。
  ended,
}

@immutable
class ImageBatchJob {
  const ImageBatchJob({
    required this.operation,
    required this.items,
    this.phase = ImageBatchPhase.running,
    this.lastIndex = -1,
    this.haltedBy,
    this.galleryIndexFailed = false,
    this.systemGalleryFailed = false,
  });

  final ImageBatchOperation operation;
  final List<ImageBatchItem> items;
  final ImageBatchPhase phase;

  /// 最近处理的一张；还没开始时为 -1。
  final int lastIndex;

  /// 让整个任务提前停下的错误。
  final Object? haltedBy;

  /// 有结果已保存，但没能收录进图库或同步到系统相册。
  final bool galleryIndexFailed;
  final bool systemGalleryFailed;

  int _count(ImageBatchItemStatus status) =>
      items.where((item) => item.status == status).length;

  int get savedCount => _count(ImageBatchItemStatus.saved);
  int get failedCount => _count(ImageBatchItemStatus.failed);
  int get pendingCount => _count(ImageBatchItemStatus.pending);

  /// 还没有结果的图，含正在处理的这张。
  int get unfinishedCount => items.length - savedCount - failedCount;

  int get leftOutOfHistoryCount =>
      items.where((item) => item.output?.leftOutOfHistory ?? false).length;

  bool get isComplete => savedCount == items.length;

  /// 点一次去处理 [status] 的图会轮到哪几张；要逐张点击时，需要处理的只有一张，
  /// 只差保存的仍一次补完。
  List<int> indexesFor(ImageBatchItemStatus status) {
    final indexes = [
      for (final (index, item) in items.indexed)
        if (item.status == status) index,
    ];
    if (status == ImageBatchItemStatus.failed) indexes.sortBy<num>(_retryTurn);
    if (operation.continuesAutomatically) return indexes;
    final unsaved = [
      for (final index in indexes)
        if (items[index].onlyNeedsSaving) index,
    ];
    return unsaved.isEmpty ? indexes.take(1).toList() : unsaved;
  }

  /// 只差保存的先补；其余从上次处理的下一张轮起，注定失败的一张不会一直挡着后面的。
  int _retryTurn(int index) =>
      (items[index].onlyNeedsSaving ? 0 : items.length) +
      (index - lastIndex - 1) % items.length;

  /// 点这一次会新花掉的 Anlas。
  int anlasCostOf(ImageBatchItemStatus status) => indexesFor(status)
      .where((index) => !items[index].onlyNeedsSaving)
      .fold(0, (total, index) => total + operation.anlasCostOf(index));

  bool get isProcessing =>
      phase == ImageBatchPhase.running || phase == ImageBatchPhase.stopping;

  /// 还在处理，或正等用户点下一张。
  bool get isActive => phase != ImageBatchPhase.ended;

  /// 有处理好却没存下来的图；换成别的任务会把它们一起丢掉。
  bool get hasUnsavedResults => items.any((item) => item.onlyNeedsSaving);

  ImageBatchJob copyWith({
    List<ImageBatchItem>? items,
    ImageBatchPhase? phase,
    int? lastIndex,
    Object? Function()? haltedBy,
    bool? galleryIndexFailed,
    bool? systemGalleryFailed,
  }) => ImageBatchJob(
    operation: operation,
    items: items ?? this.items,
    phase: phase ?? this.phase,
    lastIndex: lastIndex ?? this.lastIndex,
    haltedBy: haltedBy == null ? this.haltedBy : haltedBy(),
    galleryIndexFailed: galleryIndexFailed ?? this.galleryIndexFailed,
    systemGalleryFailed: systemGalleryFailed ?? this.systemGalleryFailed,
  );

  ImageBatchJob withItem(int index, ImageBatchItem item) =>
      copyWith(items: [...items]..[index] = item, lastIndex: index);
}
