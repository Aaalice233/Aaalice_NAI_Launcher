import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/widgets.dart';

import '../../core/derivatives/derivative_kind.dart';
import '../../core/derivatives/derivative_render.dart';
import '../../core/utils/localization_extension.dart';
import '../../core/utils/nai_resolution_adapter.dart';
import '../../data/services/dlss/dlss_environment_service.dart';
import '../../data/services/dlss/dlss_options.dart';
import '../../data/services/dlss/dlss_worker.dart';
import '../providers/dlss_provider.dart';
import '../screens/dlss/dlss_error_view.dart';
import 'image_batch_operation.dart';

/// 逐张做 RTX（DLSSNR）增强，参数在开始时就固定下来。
class DlssBatchOperation extends ImageBatchOperation {
  DlssBatchOperation({
    required this.controller,
    required this.options,
    required super.sources,
    super.addsToHistory,
  });

  static const _fileNameSuffix = '_enhanced';

  final DlssController controller;
  final DlssOptions options;

  @override
  ImageBatchKind get kind => ImageBatchKind.enhance;

  @override
  Future<DerivativeRenderedCopy> render(
    int index,
    Uint8List sourceBytes,
    CancelToken cancelToken,
  ) async {
    final Uint8List bytes;
    try {
      bytes = await controller.enhance(
        sourceBytes,
        options,
        cancelled: cancelToken.whenCancel,
      );
    } on DlssCancelled {
      throw const ImageBatchInterruptedException();
    }
    final (width, height) = NaiResolutionAdapter.readImageSize(bytes)!;
    final source = sources[index];
    return DerivativeRenderedCopy(
      bytes: bytes,
      fileName: DerivativeFileName.forOutput(
        source.fileName,
        source.kinds,
        processing: _fileNameSuffix,
      ),
      processing: _fileNameSuffix,
      kinds: source.kinds,
      width: width,
      height: height,
      metadataPreserved: true,
    );
  }

  @override
  bool halts(Object error) =>
      error is DlssEnvironmentException || !controller.preferenceEnabled;

  @override
  String describeError(BuildContext context, Object error) =>
      controller.preferenceEnabled
      ? dlssErrorLabel(context, error)
      : context.l10n.dlss_disabled;
}
