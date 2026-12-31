import 'dart:typed_data';

import 'package:image/image.dart' as img;

import '../color_channel_normalizer.dart';
import '../exif_orientation.dart';

enum InpaintPasteBackInput { source, mask, generated }

/// 重绘结果贴不回底图；[reason] 只含输入名称与像素尺寸，可以直接写进日志。
class InpaintPasteBackException implements Exception {
  InpaintPasteBackException.unreadable(InpaintPasteBackInput input)
    : reason = '${input.name} image is unreadable';

  InpaintPasteBackException.maskSizeMismatch(
    img.Image mask, {
    required int width,
    required int height,
  }) : reason =
           'mask is ${mask.width}x${mask.height}, expected ${width}x$height';

  final String reason;

  @override
  String toString() => 'InpaintPasteBackException: $reason';
}

/// 解码成贴回代码能按 0..255 逐像素读写的图，读不出来时抛 [InpaintPasteBackException]。
img.Image decodeInpaintPasteBackInput(
  Uint8List bytes,
  InpaintPasteBackInput input,
) {
  final img.Image? decoded;
  try {
    decoded = ExifOrientation.decodeUpright(bytes);
  } on Object catch (_, stackTrace) {
    Error.throwWithStackTrace(
      InpaintPasteBackException.unreadable(input),
      stackTrace,
    );
  }
  if (decoded == null) throw InpaintPasteBackException.unreadable(input);
  return ColorChannelNormalizer.toByteChannels(decoded);
}
