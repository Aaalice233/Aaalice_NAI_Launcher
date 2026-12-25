import 'dart:typed_data';

import '../../../core/derivatives/derivative_copy_renderer.dart';
import 'derivative_source.dart';

/// 对一张来源图要做的水印与打码；单张保存与批量任务共用。
class DerivativeCopyTask {
  const DerivativeCopyTask({
    required this.source,
    required this.preservesMetadata,
    this.mosaic,
    this.watermark,
  });

  final DerivativeSource source;
  final DerivativeMosaicLayer? mosaic;
  final DerivativeWatermarkLayer? watermark;
  final bool preservesMetadata;

  DerivativeRenderRequest requestFor(Uint8List bytes) =>
      DerivativeRenderRequest(
        sourceBytes: bytes,
        sourceFileName: source.fileName,
        sourceKinds: source.kinds,
        preserveMetadata: preservesMetadata,
        mosaic: mosaic,
        watermark: watermark,
      );
}
