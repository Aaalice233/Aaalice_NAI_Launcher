import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/widgets.dart';

import '../../core/derivatives/derivative_copy_renderer.dart';
import '../../core/derivatives/derivative_render.dart';
import '../../core/utils/localization_extension.dart';
import '../screens/derivatives/derivative_copy_task.dart';
import 'image_batch_operation.dart';

/// 按编辑器里定好的每张处理，逐张渲染水印与打码副本。
class DerivativeBatchOperation extends ImageBatchOperation {
  DerivativeBatchOperation(
    this.tasks, {
    DerivativeRenderOperation renderCopy = DerivativeCopyRenderer.render,
  }) : _renderCopy = renderCopy,
       super(sources: [for (final task in tasks) task.source]);

  final List<DerivativeCopyTask> tasks;
  final DerivativeRenderOperation _renderCopy;

  @override
  ImageBatchKind get kind => ImageBatchKind.watermarkMosaic;

  @override
  Future<DerivativeRenderedCopy> render(
    int index,
    Uint8List sourceBytes,
    CancelToken cancelToken,
  ) async {
    final cancellation = DerivativeRenderCancellationToken();
    unawaited(cancelToken.whenCancel.then((_) => cancellation.cancel()));
    try {
      return await cancellation.race(
        _renderCopy(
          tasks[index].requestFor(sourceBytes),
          cancellationToken: cancellation,
        ),
      );
    } on DerivativeRenderCancelledException {
      throw const ImageBatchInterruptedException();
    }
  }

  @override
  String describeError(BuildContext context, Object error) =>
      context.l10n.derivative_failed;
}
