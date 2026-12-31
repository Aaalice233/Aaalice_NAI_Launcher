import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// 在分析用的小图上叠加水印之下的其他图层；返回新图，由调用方释放
typedef WatermarkAnalysisComposer = Future<ui.Image> Function(ui.Image image);

/// 缩到分析尺寸的原图；编辑器留着它，下层图层每次变化只重绘小图，不重新解码
class WatermarkAnalysisImage {
  const WatermarkAnalysisImage._(this._image, this._sourceSize);

  static const int _longEdge = 256;

  final ui.Image _image;
  final ui.Size _sourceSize;

  static Future<WatermarkAnalysisImage> decode(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final sourceWidth = descriptor.width;
      final sourceHeight = descriptor.height;
      if (sourceWidth <= 0 || sourceHeight <= 0) {
        throw const FormatException('The image size is invalid.');
      }
      final scale = math.min(
        1.0,
        _longEdge / math.max(sourceWidth, sourceHeight),
      );
      codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (sourceWidth * scale).round()),
        targetHeight: math.max(1, (sourceHeight * scale).round()),
      );
      final image = (await codec.getNextFrame()).image;
      // 解码器按 EXIF 摆正后宽高可能对调，原图尺寸跟随实际像素方向
      final swapped =
          sourceWidth != sourceHeight &&
          (image.width > image.height) != (sourceWidth > sourceHeight);
      return WatermarkAnalysisImage._(
        image,
        swapped
            ? ui.Size(sourceHeight.toDouble(), sourceWidth.toDouble())
            : ui.Size(sourceWidth.toDouble(), sourceHeight.toDouble()),
      );
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  Future<WatermarkAnalysisRaster> rasterize({
    WatermarkAnalysisComposer? compose,
  }) async {
    // 读取像素前调用方可能已释放本对象，用自己的句柄撑到读完
    final image = _image.clone();
    ui.Image? composed;
    try {
      composed = await compose?.call(image);
      final target = composed ?? image;
      final data = await target.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null) {
        throw const FormatException('The image pixels could not be read.');
      }
      return WatermarkAnalysisRaster(
        width: target.width,
        height: target.height,
        rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        sourceSize: _sourceSize,
      );
    } finally {
      composed?.dispose();
      image.dispose();
    }
  }

  void dispose() => _image.dispose();
}

/// 自动调整用的低分辨率像素；同一份字节总解码出同一结果，预览与原尺寸输出据此判定一致
class WatermarkAnalysisRaster {
  const WatermarkAnalysisRaster({
    required this.width,
    required this.height,
    required this.rgba,
    required this.sourceSize,
  });

  final int width;
  final int height;

  /// 行优先的非预乘 RGBA
  final Uint8List rgba;

  /// 已按 EXIF 方向摆正的原图尺寸
  final ui.Size sourceSize;

  static Future<WatermarkAnalysisRaster> decode(
    Uint8List bytes, {
    WatermarkAnalysisComposer? compose,
  }) async {
    final image = await WatermarkAnalysisImage.decode(bytes);
    try {
      return await image.rasterize(compose: compose);
    } finally {
      image.dispose();
    }
  }
}
