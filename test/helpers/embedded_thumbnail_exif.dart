import 'dart:convert';
import 'dart:typed_data';

/// 缩略图与 MakerNote 的内容，测试据此确认它们没有跟到新文件里。
final thumbnailMarker = ascii.encode('UNREDACTED-THUMBNAIL');
final makerNoteMarker = ascii.encode('VENDOR-PREVIEW-DATA');
const exifCameraMake = 'Aaalice Camera';
const exifUserComment = 'keep this comment';

/// 相机写出的典型 EXIF：IFD0、Exif 目录（带 MakerNote）与接在 IFD0 后面的缩略图目录。
///
/// [asStrips] 时缩略图按未压缩的两段条带存放。
Uint8List exifWithEmbeddedImages({
  Endian endian = Endian.little,
  bool asStrips = false,
}) {
  final make = [...ascii.encode(exifCameraMake), 0];
  final comment = ascii.encode(exifUserComment);
  const firstDirectory = 8;
  const exifDirectory = firstDirectory + 2 + 2 * 12 + 4;
  const thumbnailDirectory = exifDirectory + 2 + 2 * 12 + 4;
  const data = thumbnailDirectory + 2 + 2 * 12 + 4;
  final commentAt = data + make.length;
  final makerNoteAt = commentAt + comment.length;
  final thumbnailAt = makerNoteAt + makerNoteMarker.length;
  // 两段条带的位置与长度各占一个数组
  final stripPositionsAt = thumbnailAt + thumbnailMarker.length;
  final half = thumbnailMarker.length ~/ 2;

  final bytes = Uint8List(stripPositionsAt + 16);
  final view = ByteData.sublistView(bytes);
  void entry(int at, int tag, int type, int count, int value) {
    view
      ..setUint16(at, tag, endian)
      ..setUint16(at + 2, type, endian)
      ..setUint32(at + 4, count, endian)
      ..setUint32(at + 8, value, endian);
  }

  bytes.setAll(0, ascii.encode(endian == Endian.little ? 'II' : 'MM'));
  view
    ..setUint16(2, 42, endian)
    ..setUint32(4, firstDirectory, endian)
    ..setUint16(firstDirectory, 2, endian)
    ..setUint32(exifDirectory - 4, thumbnailDirectory, endian)
    ..setUint16(exifDirectory, 2, endian)
    ..setUint16(thumbnailDirectory, 2, endian);
  entry(firstDirectory + 2, 0x010F, 2, make.length, data);
  entry(firstDirectory + 14, 0x8769, 4, 1, exifDirectory);
  entry(exifDirectory + 2, 0x927C, 7, makerNoteMarker.length, makerNoteAt);
  entry(exifDirectory + 14, 0x9286, 7, comment.length, commentAt);
  if (asStrips) {
    entry(thumbnailDirectory + 2, 0x0111, 4, 2, stripPositionsAt);
    entry(thumbnailDirectory + 14, 0x0117, 4, 2, stripPositionsAt + 8);
    view
      ..setUint32(stripPositionsAt, thumbnailAt, endian)
      ..setUint32(stripPositionsAt + 4, thumbnailAt + half, endian)
      ..setUint32(stripPositionsAt + 8, half, endian)
      ..setUint32(stripPositionsAt + 12, thumbnailMarker.length - half, endian);
  } else {
    entry(thumbnailDirectory + 2, 0x0201, 4, 1, thumbnailAt);
    entry(thumbnailDirectory + 14, 0x0202, 4, 1, thumbnailMarker.length);
  }
  return bytes
    ..setAll(data, make)
    ..setAll(commentAt, comment)
    ..setAll(makerNoteAt, makerNoteMarker)
    ..setAll(thumbnailAt, thumbnailMarker);
}

/// 在 [jpeg] 的开头插入载荷为 [tiff] 的 EXIF 段。
Uint8List withJpegExif(Uint8List jpeg, Uint8List tiff) {
  final payload = [...ascii.encode('Exif\u0000\u0000'), ...tiff];
  final length = payload.length + 2;
  return Uint8List.fromList([
    ...jpeg.sublist(0, 2),
    0xFF,
    0xE1,
    length >> 8,
    length & 0xFF,
    ...payload,
    ...jpeg.sublist(2),
  ]);
}

/// 只要有连续 8 个字节对得上，就算内容还留着。
bool containsPartOf(Uint8List bytes, List<int> marker) {
  final text = latin1.decode(bytes);
  final wanted = latin1.decode(marker);
  return [
    for (var start = 0; start + 8 <= wanted.length; start++)
      wanted.substring(start, start + 8),
  ].any(text.contains);
}
