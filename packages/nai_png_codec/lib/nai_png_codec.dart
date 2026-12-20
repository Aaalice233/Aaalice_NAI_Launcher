import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

const int _kUnsupportedBitDepth = -1003;
const int _kAnimatedPng = -1004;

/// Test hook to simulate an environment without the native `nai_png_codec`
/// library (such as a standalone CLI VM without bundled code assets).
bool debugDisableNativePngDecode = false;

/// Straight (unpremultiplied) RGBA8 image decoded by [tryDecodePngRgba].
class DecodedPngRgba {
  const DecodedPngRgba({
    required this.width,
    required this.height,
    required this.bytes,
  });

  final int width;
  final int height;
  final Uint8List bytes;
}

@Native<
  Int Function(Pointer<Uint8>, Size, Pointer<Pointer<Void>>, Pointer<Size>)
>(symbol: 'nai_png_sanitize')
external int _sanitize(
  Pointer<Uint8> input,
  int inputSize,
  Pointer<Pointer<Void>> output,
  Pointer<Size> outputSize,
);

@Native<Void Function(Pointer<Void>)>(symbol: 'nai_png_free')
external void _free(Pointer<Void> memory);

@Native<Pointer<Char> Function(Int)>(symbol: 'nai_png_error')
external Pointer<Char> _error(int code);

@Native<
  Int Function(
    Pointer<Uint8>,
    Size,
    Uint32,
    Uint32,
    Pointer<Pointer<Void>>,
    Pointer<Size>,
  )
>(symbol: 'nai_png_encode_rgba')
external int _encodeRgba(
  Pointer<Uint8> pixels,
  int length,
  int width,
  int height,
  Pointer<Pointer<Void>> output,
  Pointer<Size> outputSize,
);

@Native<
  Int Function(
    Pointer<Uint8>,
    Size,
    Uint64,
    Pointer<Uint32>,
    Pointer<Uint32>,
    Pointer<Pointer<Void>>,
    Pointer<Size>,
  )
>(symbol: 'nai_png_decode_rgba')
external int _decodeRgba(
  Pointer<Uint8> input,
  int inputSize,
  int maxPixels,
  Pointer<Uint32> outWidth,
  Pointer<Uint32> outHeight,
  Pointer<Pointer<Void>> output,
  Pointer<Size> outputSize,
);

/// Decodes an 8-bit still PNG to a temporary straight RGBA8 native buffer and
/// passes a zero-copy view to [onDecoded], releasing the input buffer before
/// invoking [onDecoded] and freeing the output buffer immediately on return.
///
/// Calls [onFallback] instead when:
/// - the native `nai_png_codec` shared library is unavailable (e.g. CLI VM),
/// - the PNG has a non-8-bit sample depth (such as 16-bit PNG), or
/// - the PNG is animated (contains an `acTL` chunk).
///
/// Throws [FormatException] for malformed/truncated PNGs or inputs exceeding
/// [maxPixels] or the 512 MiB native decode budget.
///
/// The `rgba` view supplied to [onDecoded] is backed by native memory freed as
/// soon as [onDecoded] returns; callers needing owned pixels must copy it or
/// use [tryDecodePngRgba].
T decodePngRgbaWith<T>(
  Uint8List bytes, {
  required T Function(int width, int height, Uint8List rgba) onDecoded,
  required T Function() onFallback,
  int maxPixels = 0,
}) {
  if (maxPixels < 0) {
    throw ArgumentError.value(maxPixels, 'maxPixels', 'must be non-negative');
  }
  if (bytes.isEmpty) {
    throw const FormatException('PNG decode failed (-1002): Empty PNG input');
  }
  if (debugDisableNativePngDecode) {
    return onFallback();
  }

  Pointer<Uint8>? input = calloc<Uint8>(bytes.length);
  final outWidth = calloc<Uint32>();
  final outHeight = calloc<Uint32>();
  final output = calloc<Pointer<Void>>();
  final outputSize = calloc<Size>();
  try {
    input.asTypedList(bytes.length).setAll(0, bytes);
    final int result;
    try {
      result = _decodeRgba(
        input,
        bytes.length,
        maxPixels,
        outWidth,
        outHeight,
        output,
        outputSize,
      );
    } on ArgumentError {
      return onFallback();
    } on UnsupportedError {
      return onFallback();
    } finally {
      calloc.free(input);
      input = null;
    }

    if (result == _kUnsupportedBitDepth || result == _kAnimatedPng) {
      return onFallback();
    }
    if (result != 0) {
      final message = _error(result).cast<Utf8>().toDartString();
      throw FormatException('PNG decode failed ($result): $message');
    }

    final width = outWidth.value;
    final height = outHeight.value;
    final length = outputSize.value;
    final view = output.value.cast<Uint8>().asTypedList(length);
    return onDecoded(width, height, view);
  } finally {
    if (output.value != nullptr) {
      _free(output.value);
    }
    if (input != null) {
      calloc.free(input);
    }
    calloc.free(outWidth);
    calloc.free(outHeight);
    calloc.free(output);
    calloc.free(outputSize);
  }
}

/// Decodes an 8-bit still PNG to an owned straight RGBA8 [DecodedPngRgba].
///
/// Returns [fallback]`(bytes)` (or `null` if omitted) when native decoding is
/// unavailable or declined (non-8-bit or APNG). Throws [FormatException] on
/// malformed/truncated PNGs or pixel/memory budget violations.
DecodedPngRgba? tryDecodePngRgba(
  Uint8List bytes, {
  int maxPixels = 0,
  DecodedPngRgba? Function(Uint8List bytes)? fallback,
}) {
  return decodePngRgbaWith<DecodedPngRgba?>(
    bytes,
    maxPixels: maxPixels,
    onDecoded: (width, height, rgba) => DecodedPngRgba(
      width: width,
      height: height,
      bytes: Uint8List.fromList(rgba),
    ),
    onFallback: () => fallback?.call(bytes),
  );
}

Uint8List encodePngRgba(Uint8List pixels, int width, int height) {
  if (width <= 0 || height <= 0 || pixels.length != width * height * 4) {
    throw ArgumentError('RGBA buffer does not match its dimensions');
  }
  return _withNativeBuffer(
    pixels,
    (input, output, outputSize) =>
        _encodeRgba(input, pixels.length, width, height, output, outputSize),
  );
}

/// Input must have its ancillary metadata and trailing data removed first.
/// Native errors are never converted into unprotected image bytes.
Uint8List sanitizePngPixels(Uint8List bytes) {
  return _withNativeBuffer(
    bytes,
    (input, output, outputSize) =>
        _sanitize(input, bytes.length, output, outputSize),
  );
}

Uint8List _withNativeBuffer(
  Uint8List bytes,
  int Function(Pointer<Uint8>, Pointer<Pointer<Void>>, Pointer<Size>) process,
) {
  final input = calloc<Uint8>(bytes.length);
  final output = calloc<Pointer<Void>>();
  final outputSize = calloc<Size>();
  try {
    input.asTypedList(bytes.length).setAll(0, bytes);
    final result = process(input, output, outputSize);
    if (result == 1) return bytes;
    if (result != 0) {
      final message = _error(result).cast<Utf8>().toDartString();
      throw FormatException('PNG sanitization failed ($result): $message');
    }
    return Uint8List.fromList(
      output.value.cast<Uint8>().asTypedList(outputSize.value),
    );
  } finally {
    _free(output.value);
    calloc.free(input);
    calloc.free(output);
    calloc.free(outputSize);
  }
}
