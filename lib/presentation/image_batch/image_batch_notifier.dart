import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/derivatives/derivative_render.dart';
import '../../core/services/android_foreground_task_service.dart';
import '../../core/services/system_gallery_publisher.dart';
import '../../core/utils/app_logger.dart';
import '../screens/derivatives/derivative_copy_saver.dart';
import '../screens/derivatives/derivative_source.dart';
import 'image_batch_job.dart';
import 'image_batch_operation.dart';
import 'image_batch_output_writer.dart';

final imageBatchProvider = NotifierProvider<ImageBatchNotifier, ImageBatchJob?>(
  ImageBatchNotifier.new,
);

/// 逐张处理选中的图片；同一时刻只有一个任务，关掉进度面板也会继续。
class ImageBatchNotifier extends Notifier<ImageBatchJob?> {
  static const _logTag = 'ImageBatch';

  CancelToken? _cancelToken;
  void Function(ImageBatchJob job)? _onPaused;
  int _epoch = 0;

  /// 进度面板正打开时，停下来不再另外提示。
  bool isPanelOpen = false;

  // 处理好却没存下来的结果：重试时只补存，不重新处理，也不重复扣点；
  // 来源字节一并留着，原图这时被移走也不影响补存
  final _unsaved =
      <int, ({DerivativeRenderedCopy copy, Uint8List sourceBytes})>{};

  @override
  ImageBatchJob? build() {
    ref.onDispose(() => _cancelToken?.cancel());
    return null;
  }

  /// 已有任务还没停下，或有结果没存下来时返回 false。
  ///
  /// [onPaused] 在任务停下来（跑完、中断或等用户点下一张）时调用。
  bool start(
    ImageBatchOperation Function(Ref ref) createOperation, {
    void Function(ImageBatchJob job)? onPaused,
  }) {
    final current = state;
    if (current != null && (current.isActive || current.hasUnsavedResults)) {
      return false;
    }
    final operation = createOperation(ref);
    _epoch++;
    _unsaved.clear();
    _onPaused = onPaused;
    state = ImageBatchJob(
      operation: operation,
      items: [for (final source in operation.sources) ImageBatchItem(source)],
    );
    unawaited(_run(ImageBatchItemStatus.pending));
    return true;
  }

  /// 处理还没轮到的图；失败的留给 [retryFailed]。
  void continueRemaining() => _resume(ImageBatchItemStatus.pending);

  /// 只重新处理失败的；还没轮到的图留给 [continueRemaining]。
  void retryFailed() => _resume(ImageBatchItemStatus.failed);

  void _resume(ImageBatchItemStatus status) {
    if (state?.isProcessing ?? true) return;
    if (state!.indexesFor(status).isNotEmpty) unawaited(_run(status));
  }

  void stop() {
    switch (state?.phase) {
      case ImageBatchPhase.running:
        state = state!.copyWith(phase: ImageBatchPhase.stopping);
        _cancelToken?.cancel();
      case ImageBatchPhase.awaitingUser:
        state = state!.copyWith(phase: ImageBatchPhase.ended);
      case ImageBatchPhase.stopping || ImageBatchPhase.ended || null:
        return;
    }
  }

  /// 清掉已经停下的任务。
  void dismiss() {
    if (state?.isActive ?? true) return;
    _epoch++;
    _unsaved.clear();
    _onPaused = null;
    state = null;
  }

  /// 处理哪几张在点击时就定下：中途打开“允许自动连续”，也不会自己接着往下发。
  /// 重试时还没轮到的保持失败状态，中途停下也不会丢掉只差保存的结果。
  Future<void> _run(ImageBatchItemStatus status) {
    final cancelToken = _cancelToken = CancelToken();
    final operation = state!.operation;
    final indexes = state!.indexesFor(status);
    final oneByOne = !operation.continuesAutomatically;
    state = state!.copyWith(
      phase: ImageBatchPhase.running,
      haltedBy: () => null,
    );
    return ref
        .read(androidForegroundTaskServiceProvider)
        .run(
          AndroidForegroundTask.imageProcessing,
          () => _process(operation, indexes, cancelToken, oneByOne: oneByOne),
        );
  }

  Future<void> _process(
    ImageBatchOperation operation,
    List<int> indexes,
    CancelToken cancelToken, {
    required bool oneByOne,
  }) async {
    // 首次使用要先等用户答复通知权限，其间可能已停止或退出
    if (!ref.mounted) return;
    Object? haltedBy;
    for (final index in indexes) {
      if (cancelToken.isCancelled) break;
      final onlyNeedsSaving = _unsaved.containsKey(index);
      haltedBy = await _processItem(operation, index, cancelToken);
      if (!ref.mounted) return;
      oneByOne |= !operation.continuesAutomatically;
      if (haltedBy != null) break;
      if (oneByOne && !onlyNeedsSaving) break;
    }
    final awaitsUser =
        oneByOne &&
        haltedBy == null &&
        !cancelToken.isCancelled &&
        state!.pendingCount > 0;
    final job = state = state!.copyWith(
      phase: awaitsUser ? ImageBatchPhase.awaitingUser : ImageBatchPhase.ended,
      haltedBy: () => haltedBy,
    );
    _onPaused?.call(job);
  }

  /// 返回让整个任务停下的错误。
  Future<Object?> _processItem(
    ImageBatchOperation operation,
    int index,
    CancelToken cancelToken,
  ) async {
    final source = operation.sources[index];
    state = state!.withItem(index, ImageBatchItem.running(source));
    ImageBatchItem next;
    Object? haltedBy;
    try {
      next = ImageBatchItem.saved(
        source,
        await _renderAndSave(operation, index, cancelToken),
      );
    } on ImageBatchInterruptedException {
      next = ImageBatchItem(source);
    } on Object catch (error, stackTrace) {
      AppLogger.e('Batch item failed', error, stackTrace, _logTag);
      next = ImageBatchItem.failed(source, error);
      if (error is ImageBatchSaveException || operation.halts(error)) {
        haltedBy = error;
      }
    }
    if (ref.mounted) state = state!.withItem(index, next);
    return haltedBy;
  }

  Future<ImageBatchOutput> _renderAndSave(
    ImageBatchOperation operation,
    int index,
    CancelToken cancelToken,
  ) async {
    final writer = ref.read(imageBatchOutputWriterProvider);
    final rendered = _unsaved[index] ??= await _render(
      operation,
      index,
      cancelToken,
    );
    final (:output, :followUp) = await writer.save(
      copy: rendered.copy,
      source: operation.sources[index],
      sourceBytes: rendered.sourceBytes,
      addsToHistory: operation.addsToHistory,
    );
    _unsaved.remove(index);
    unawaited(_watch(followUp, _epoch));
    return output;
  }

  Future<({DerivativeRenderedCopy copy, Uint8List sourceBytes})> _render(
    ImageBatchOperation operation,
    int index,
    CancelToken cancelToken,
  ) async {
    final sourceBytes = await _read(operation.sources[index]);
    final copy = await operation.render(index, sourceBytes, cancelToken);
    return (copy: copy, sourceBytes: sourceBytes);
  }

  Future<Uint8List> _read(DerivativeSource source) async {
    try {
      return await source.readBytes();
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(ImageBatchSourceException(error), stackTrace);
    }
  }

  Future<void> _watch(DerivativeCopyFollowUp followUp, int epoch) async {
    final (indexed, systemGallery) = await (
      followUp.galleryIndexed,
      followUp.systemGallery,
    ).wait;
    final systemGalleryFailed = systemGallery is SystemGalleryPublishFailed;
    if (indexed && !systemGalleryFailed) return;
    if (!ref.mounted || epoch != _epoch) return;
    state = state?.copyWith(
      galleryIndexFailed: !indexed ? true : null,
      systemGalleryFailed: systemGalleryFailed ? true : null,
    );
  }
}
