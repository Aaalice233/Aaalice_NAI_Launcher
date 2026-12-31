import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:image/image.dart' as img;

import '../../core/utils/decoded_image_size.dart';
import '../../core/utils/exif_container.dart';
import '../../core/utils/exif_orientation.dart';
import '../../core/utils/isolate_pool.dart';
import '../../core/utils/pica_lanczos_resizer.dart';

class CompressedTagThumbnail {
  const CompressedTagThumbnail(this.bytes);

  static const extension = '.jpg';
  static const mediaType = 'image/jpeg';

  final Uint8List bytes;
}

/// 源图无法解码。
class UndecodableThumbnailException extends FormatException {
  const UndecodableThumbnailException({this.ranOutOfMemory = false})
    : super('Tag thumbnail is not a supported image');

  /// 内存不足时图本身可能是好的，下次还要再试。
  final bool ranOutOfMemory;
}

typedef _RgbPixels = ({int width, int height, Uint8List bytes});

class TagLibraryThumbnailCompressor {
  const TagLibraryThumbnailCompressor();

  /// 无法解码的结论只对这个版本有效，升级图片库后要重新尝试。
  static const decoder = 'image 4.13.1';

  static const int maximumEdge = 512;
  static const int targetBytes = 256 * 1024;

  static const int _blockEdge = 16;

  /// 每压一次，整块颜色朝同一方向偏约 1 级；肉眼可辨的改动在 4 级以上。
  static const int _blockTolerance = 3;

  /// 比较时最多再压几次。每压一次抵消掉一次偏移，经多台设备转手的图也认得出。
  static const int _maximumRepeats = 2;

  /// 已是备份格式的图原样返回，其余解码、缩放并编码，都在后台 isolate 进行。
  /// 源图无法解码时抛出 [UndecodableThumbnailException]。
  Future<CompressedTagThumbnail> compress(Uint8List original) =>
      ComputeGate().runIsolate(() {
        if (!_hasBackupHeader(original)) return compressBytes(original);
        decodeOriginal(original);
        return CompressedTagThumbnail(original);
      });

  /// 再压一次会降低画质，字节也会变，没改过的图就要重传。损坏的图只看文件头认不出，
  /// 传出去会让其他设备报错，所以要完整解码一遍。
  static bool isBackupFormat(Uint8List bytes) =>
      _hasBackupHeader(bytes) && _tryDecode(bytes) != null;

  static bool _hasBackupHeader(Uint8List bytes) {
    if (bytes.length > targetBytes || !ExifContainer.isCompleteJpeg(bytes)) {
      return false;
    }
    final size = DecodedImageSize.readHeader(bytes);
    return size != null &&
        math.max(size.$1, size.$2) <= maximumEdge &&
        _hasPlainFrame(bytes) &&
        !ExifOrientation.transformsPixels(bytes);
  }

  /// 只认 8 位灰度或三通道的基线图，帧头依次是位深、高、宽、通道数。image 包不看位深，
  /// 会把 12 位图解成乱码；CMYK 在各平台上颜色不一。
  static bool _hasPlainFrame(Uint8List bytes) =>
      ExifContainer.jpegHeaderSegments(bytes).any(
        (segment) => switch (segment) {
          (marker: 0xC0, payload: [8, _, _, _, _, 1 || 3, ...]) => true,
          _ => false,
        },
      );

  /// 同步压缩，供后台 isolate 调用；源图无法解码时抛出
  /// [UndecodableThumbnailException]。
  static CompressedTagThumbnail compressBytes(Uint8List bytes) {
    final decoded = decodeOriginal(bytes);

    var targetWidth = decoded.width;
    var targetHeight = decoded.height;
    final longest = math.max(targetWidth, targetHeight);
    if (longest > maximumEdge) {
      final scale = maximumEdge / longest;
      targetWidth = math.max(1, (targetWidth * scale).round());
      targetHeight = math.max(1, (targetHeight * scale).round());
    }
    var image = targetWidth == decoded.width && targetHeight == decoded.height
        ? decoded
        : PicaLanczosResizer.resizeImage(
            decoded,
            width: targetWidth,
            height: targetHeight,
          );
    image = _flattenAlpha(image);

    while (true) {
      Uint8List? smallest;
      for (final quality in const [82, 74, 66, 58, 50]) {
        final encoded = Uint8List.fromList(
          img.encodeJpg(image, quality: quality),
        );
        smallest = encoded;
        if (encoded.length <= targetBytes) {
          return CompressedTagThumbnail(encoded);
        }
      }
      if (image.width <= 64 && image.height <= 64) {
        return CompressedTagThumbnail(smallest!);
      }
      final scale = math.min(
        0.85,
        math.sqrt(targetBytes / smallest!.length) * 0.92,
      );
      image = PicaLanczosResizer.resizeImage(
        image,
        width: math.max(1, (image.width * scale).round()),
        height: math.max(1, (image.height * scale).round()),
      );
    }
  }

  /// [backup] 是否由 [exported] 反复压缩而来。各版本图片库编码的字节不同，只能比较画面；
  /// 有一张无法解码就不算。
  Future<bool> isRecompressed({
    required Uint8List exported,
    required Uint8List backup,
  }) => ComputeGate().runIsolate(() => isRecompressedBytes(exported, backup));

  static bool isRecompressedBytes(Uint8List exported, Uint8List backup) {
    final there = _decodeRgb(backup);
    if (there == null) return false;
    var candidate = exported;
    for (var repeats = 0; ; repeats++) {
      final here = _decodeRgb(candidate);
      if (here == null) return false;
      if (_looksSame(here, there)) return true;
      if (repeats == _maximumRepeats) return false;
      candidate = compressBytes(candidate).bytes;
    }
  }

  static _RgbPixels? _decodeRgb(Uint8List bytes) {
    final decoded = _tryDecode(bytes);
    if (decoded == null) return null;
    return (
      width: decoded.width,
      height: decoded.height,
      bytes: decoded.getBytes(order: img.ChannelOrder.rgb),
    );
  }

  static img.Image? _tryDecode(Uint8List bytes) {
    try {
      return decodeOriginal(bytes);
    } on UndecodableThumbnailException {
      return null;
    }
  }

  @visibleForTesting
  static img.Image decodeOriginal(
    Uint8List bytes, {
    img.Image? Function(Uint8List bytes) decode = ExifOrientation.decodeUpright,
  }) {
    try {
      return decode(bytes) ?? (throw const UndecodableThumbnailException());
    } on img.ImageException catch (error) {
      // image 包把解码时的一切错误都包成 ImageException，内存不足也在内。
      throw UndecodableThumbnailException(
        ranOutOfMemory: error.message.contains('${const OutOfMemoryError()}'),
      );
    } on OutOfMemoryError {
      throw const UndecodableThumbnailException(ranOutOfMemory: true);
    }
  }

  static bool _looksSame(_RgbPixels one, _RgbPixels other) {
    if (one.width != other.width || one.height != other.height) return false;
    final blockWidth = math.min(_blockEdge, one.width);
    final blockHeight = math.min(_blockEdge, one.height);
    final limit = _blockTolerance * blockWidth * blockHeight;
    for (final top in _blockStarts(one.height)) {
      for (final left in _blockStarts(one.width)) {
        for (var channel = 0; channel < 3; channel++) {
          var difference = 0;
          for (var y = top; y < top + blockHeight; y++) {
            final row = (y * one.width + left) * 3 + channel;
            for (var at = row; at < row + blockWidth * 3; at += 3) {
              difference += one.bytes[at] - other.bytes[at];
            }
          }
          if (difference.abs() > limit) return false;
        }
      }
    }
    return true;
  }

  /// 最后一块与前一块重叠，边缘不足一块的部分也比较到。
  static Iterable<int> _blockStarts(int length) sync* {
    for (var start = 0; start + _blockEdge < length; start += _blockEdge) {
      yield start;
    }
    yield math.max(0, length - _blockEdge);
  }

  static img.Image _flattenAlpha(img.Image source) {
    if (!source.hasAlpha) return source;
    final background = img.Image(
      width: source.width,
      height: source.height,
      numChannels: 3,
    );
    img.fill(background, color: img.ColorRgb8(32, 32, 32));
    img.compositeImage(background, source);
    return background;
  }
}
