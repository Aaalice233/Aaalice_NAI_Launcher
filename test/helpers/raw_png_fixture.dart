import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// PNG 规范允许的颜色类型与位深组合；[bitDepth] 为单通道位数。
enum RawPngLayout {
  gray1(0, 1, 1),
  gray2(0, 2, 1),
  gray4(0, 4, 1),
  gray8(0, 8, 1),
  gray16(0, 16, 1),
  grayAlpha8(4, 8, 2),
  grayAlpha16(4, 16, 2),
  rgb8(2, 8, 3),
  rgb16(2, 16, 3),
  rgba8(6, 8, 4),
  rgba16(6, 16, 4),
  palette1(3, 1, 1),
  palette2(3, 2, 1),
  palette4(3, 4, 1),
  palette8(3, 8, 1);

  const RawPngLayout(this.colorType, this.bitDepth, this.channels);

  final int colorType;
  final int bitDepth;
  final int channels;

  int get maxSample => (1 << bitDepth) - 1;
  bool get isPalette => colorType == 3;
  bool get isColor => colorType == 2 || colorType == 6;
  bool get hasAlpha => colorType == 4 || colorType == 6;
}

/// 直接按规范拼出的渐变图；不经 package:image 编码，避免夹具与被测代码同错。
class RawPngFixture {
  RawPngFixture(
    this.layout, {
    required this.width,
    required this.height,
    this.paletteAlpha = 255,
  });

  final RawPngLayout layout;
  final int width;
  final int height;

  /// 调色板图写进 tRNS 的不透明度；255 时不写该块。
  final int paletteAlpha;

  /// 该像素按 8 位显示时应有的 RGB。
  (int, int, int) rgbAt(int x, int y) {
    if (layout.isPalette) {
      final index = _sample(x, y, 0);
      return _paletteColor(index);
    }
    int channel(int c) => (_sample(x, y, c) * 255 / layout.maxSample).round();
    if (!layout.isColor) return (channel(0), channel(0), channel(0));
    return (channel(0), channel(1), channel(2));
  }

  Uint8List encode() {
    final header = ByteData(13)
      ..setUint32(0, width)
      ..setUint32(4, height)
      ..setUint8(8, layout.bitDepth)
      ..setUint8(9, layout.colorType);
    final out = BytesBuilder()
      ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    _chunk(out, 'IHDR', header.buffer.asUint8List());
    if (layout.isPalette) {
      final palette = BytesBuilder();
      for (var index = 0; index <= layout.maxSample; index++) {
        final (r, g, b) = _paletteColor(index);
        palette.add([r, g, b]);
      }
      _chunk(out, 'PLTE', palette.takeBytes());
      if (paletteAlpha < 255) {
        _chunk(out, 'tRNS', List.filled(layout.maxSample + 1, paletteAlpha));
      }
    }
    _chunk(out, 'IDAT', ZLibCodec().encode(_scanlines()));
    _chunk(out, 'IEND', const []);
    return out.takeBytes();
  }

  int _sample(int x, int y, int channel) {
    final alphaChannel = layout.hasAlpha && channel == layout.channels - 1;
    if (alphaChannel) return layout.maxSample;
    final ramp = (x * 3 + y * 5 + channel * 41) % 256;
    return (ramp * layout.maxSample / 255).round();
  }

  (int, int, int) _paletteColor(int index) {
    final spread = (index * 255 / layout.maxSample).round();
    return (spread, 255 - spread, (spread * 3 + 60) % 256);
  }

  Uint8List _scanlines() {
    final bitsPerPixel = layout.channels * layout.bitDepth;
    final rowBytes = (width * bitsPerPixel + 7) ~/ 8;
    final raw = Uint8List((rowBytes + 1) * height);
    for (var y = 0; y < height; y++) {
      final row = y * (rowBytes + 1) + 1;
      var bit = 0;
      for (var x = 0; x < width; x++) {
        for (var c = 0; c < layout.channels; c++) {
          final value = _sample(x, y, c);
          final byte = row + (bit >> 3);
          if (layout.bitDepth == 16) {
            raw[byte] = value >> 8;
            raw[byte + 1] = value & 0xFF;
          } else {
            raw[byte] |= value << (8 - layout.bitDepth - (bit & 7));
          }
          bit += layout.bitDepth;
        }
      }
    }
    return raw;
  }

  static void _chunk(BytesBuilder out, String type, List<int> data) {
    final body = Uint8List.fromList([...type.codeUnits, ...data]);
    final framing = ByteData(8)
      ..setUint32(0, data.length)
      ..setUint32(4, getCrc32(body));
    out
      ..add(framing.buffer.asUint8List(0, 4))
      ..add(body)
      ..add(framing.buffer.asUint8List(4, 4));
  }
}
