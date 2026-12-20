import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'binary_mask.dart';

/// PNG/image codec for the row-major [BinaryMask] protocol.
abstract final class BinaryMaskCodec {
  static const int alphaThreshold = 8;
  static const int colorThreshold = 32;
  static const int maxDimension = 16384;
  static const int maxPixelCount = 64 * 1024 * 1024;

  static BinaryMask? decode(Uint8List bytes) {
    if (bytes.isEmpty) return null;

    final img.Image? image;
    try {
      final decoder = img.findDecoderForData(bytes);
      if (decoder == null) return null;

      final info = decoder.startDecode(bytes);
      if (info == null) return null;

      if (info is img.IcoInfo) {
        if (!_hasValidIcoFrame0(bytes, info)) return null;
      } else if (!_hasValidDimensions(info.width, info.height)) {
        return null;
      }

      image = decoder.decodeFrame(0);
    } on Exception {
      return null;
    } on ArgumentError {
      return null;
    } on StateError {
      return null;
    } on TypeError {
      return null;
    } on UnsupportedError {
      return null;
    }

    if (image == null || !_hasValidImageBuffer(image)) {
      return null;
    }
    return fromImage(image);
  }

  static BinaryMask fromImage(img.Image image) {
    if (!_hasValidImageBuffer(image)) {
      throw ArgumentError('Invalid binary mask image dimensions or buffer.');
    }
    final width = image.width;
    final height = image.height;
    final pixels = Uint8List(width * height);
    var index = 0;
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        pixels[index++] = isMaskedPixel(image.getPixel(x, y)) ? 1 : 0;
      }
    }
    return BinaryMask(pixels: pixels, width: width, height: height);
  }

  static Uint8List encode(BinaryMask mask) =>
      Uint8List.fromList(img.encodePng(toOpaqueImage(mask)));

  static img.Image toOpaqueImage(BinaryMask mask) {
    final image = img.Image(
      width: mask.width,
      height: mask.height,
      numChannels: 4,
    );
    var index = 0;
    for (var y = 0; y < mask.height; y++) {
      for (var x = 0; x < mask.width; x++) {
        final value = mask.pixels[index++] == 1 ? 255 : 0;
        image.setPixelRgba(x, y, value, value, value, 255);
      }
    }
    return image;
  }

  static bool isMaskedPixel(img.Pixel pixel) {
    if (pixel.a.toInt() <= alphaThreshold) return false;
    final brightest = [
      pixel.r.toInt(),
      pixel.g.toInt(),
      pixel.b.toInt(),
    ].reduce((a, b) => a > b ? a : b);
    return brightest >= colorThreshold;
  }

  static bool _hasValidDimensions(int width, int height) {
    if (width <= 0 || height <= 0) return false;
    if (width > maxDimension || height > maxDimension) return false;
    return width * height <= maxPixelCount;
  }

  static bool _hasValidImageBuffer(img.Image image) {
    final data = image.data;
    if (data == null) return false;
    final width = image.width;
    final height = image.height;
    if (!_hasValidDimensions(width, height)) return false;
    if (data.width != width || data.height != height) return false;
    if (data.numChannels <= 0 || data.rowStride <= 0) return false;
    return data.lengthInBytes ~/ height >= data.rowStride;
  }

  static bool _hasValidIcoFrame0(Uint8List bytes, img.IcoInfo info) {
    if (info.images.isEmpty) return false;
    final entry = info.images.first;
    final start = entry.bytesOffset;
    final size = entry.bytesSize;
    if (start < 0 || size <= 0 || start > bytes.length - size) return false;
    final embedded = Uint8List.sublistView(bytes, start, start + size);
    final png = img.PngDecoder();
    if (png.isValidFile(embedded)) {
      final pngInfo = png.startDecode(embedded);
      return pngInfo != null &&
          _hasValidDimensions(pngInfo.width, pngInfo.height);
    }
    if (embedded.length < 16) return false;
    final header = ByteData.sublistView(embedded);
    final dibWidth = header.getInt32(4, Endian.little);
    final dibHeight = header.getInt32(8, Endian.little).abs() ~/ 2;
    return _hasValidDimensions(dibWidth, dibHeight);
  }
}
