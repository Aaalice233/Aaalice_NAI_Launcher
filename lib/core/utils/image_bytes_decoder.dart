import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 同 `img.decodeImage`，但不是图片的字节一律返回 null；真图片损坏时照常抛出。
img.Image? decodeImageBytes(Uint8List bytes) {
  final decoder = img.findDecoderForData(bytes);
  // TGA 没有签名，普通文本也可能被认成它，再按乱码宽高抛“超过像素上限”
  if (decoder is img.TgaDecoder &&
      decoder.info?.imageType == img.TgaImageType.none) {
    return null;
  }
  return decoder?.decode(bytes);
}
