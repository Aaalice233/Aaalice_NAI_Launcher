import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'derivative_render.dart';

/// 派生副本的源图解码：预览按长边缩小，导出按原尺寸并守住安全上限。
class DerivativeSourceDecoder {
  const DerivativeSourceDecoder._();

  static const int _maxSourcePixels = 64000000;
  static const int _maxSourceDimension = 32768;
  static const int _previewEdgeLimit = 2048;

  static Future<ui.Image> decodePreview(
    Uint8List bytes, {
    bool requireStatic = false,
  }) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final longestEdge = math.max(descriptor.width, descriptor.height);
      final scale = longestEdge > _previewEdgeLimit
          ? _previewEdgeLimit / longestEdge
          : 1.0;
      codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (descriptor.width * scale).round()),
        targetHeight: math.max(1, (descriptor.height * scale).round()),
      );
      if (requireStatic) _rejectAnimated(codec);
      return (await codec.getNextFrame()).image;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  static Future<ui.Image> decodeFull(Uint8List bytes) async {
    await _checkDimensions(bytes);
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      _rejectAnimated(codec);
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<void> _checkDimensions(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;
      if (width <= 0 || height <= 0) {
        throw const DerivativeRenderException(
          'The source image size is invalid.',
        );
      }
      if (width > _maxSourceDimension ||
          height > _maxSourceDimension ||
          width * height > _maxSourcePixels) {
        throw const DerivativeRenderException(
          'The source image dimensions exceed the safe full-resolution rendering limit.',
        );
      }
    } finally {
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  static void _rejectAnimated(ui.Codec codec) {
    if (codec.frameCount == 1) return;
    throw const DerivativeRenderException(
      'Choose a static source image. Animated images are not supported.',
    );
  }
}
