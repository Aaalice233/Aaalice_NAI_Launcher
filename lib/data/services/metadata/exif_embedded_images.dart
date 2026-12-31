import 'dart:math' as math;
import 'dart:typed_data';

/// EXIF 里的缩略图与厂商私有数据可能存着改动前的画面；像素改过之后不能随 EXIF 一起搬走。
abstract final class ExifEmbeddedImages {
  static const int _exifDirectoryTag = 0x8769;
  static const int _makerNoteTag = 0x927C;

  /// 图像数据的位置标签与对应的长度标签：JPEG 缩略图、未压缩条带、分块。
  static const _imageDataTags = {
    0x0201: 0x0202,
    0x0111: 0x0117,
    0x0144: 0x0145,
  };

  /// 抹掉 IFD0 之后的全部目录及其图像，以及 MakerNote；其余字节与偏移不变。
  /// 没有这些内容时返回原数组。
  static Uint8List erasedFrom(Uint8List tiff) {
    if (tiff.length < 8) return tiff;
    final eraser = _TiffEraser(tiff);
    final first = eraser.long(4);
    eraser.eraseMakerNotes(first);

    // 先断开链接再逐个抹掉；抹过的目录读出来是空的，首尾相连的坏数据也会停下。
    // 文件头不会被抹，指进去的链接只能当作没有后续
    final link = eraser.nextLinkOf(first);
    var directory = eraser.long(link);
    eraser.erase(link, 4);
    while (directory >= _TiffEraser._headerLength && directory != first) {
      final next = eraser.long(eraser.nextLinkOf(directory));
      eraser.eraseDirectory(directory);
      directory = next;
    }
    return eraser.result;
  }
}

/// 越界的读取一律得 0，截断的目录就当作没有后续。
class _TiffEraser {
  _TiffEraser(this._source)
    : _bytes = Uint8List.fromList(_source),
      _endian = _source[0] == 0x49 ? Endian.little : Endian.big;

  static const _headerLength = 8;
  static const _entryLength = 12;
  static const _typeShort = 3;

  final Uint8List _source;
  final Uint8List _bytes;
  final Endian _endian;
  late final _view = ByteData.sublistView(_bytes);
  bool _changed = false;

  Uint8List get result => _changed ? _bytes : _source;

  int short(int at) =>
      at + 2 <= _bytes.length ? _view.getUint16(at, _endian) : 0;

  int long(int at) =>
      at + 4 <= _bytes.length ? _view.getUint32(at, _endian) : 0;

  void erase(int start, int length) {
    final end = math.min(start + length, _bytes.length);
    if (start < _headerLength || start >= end) return;
    _changed |= Uint8List.sublistView(_bytes, start, end).any((b) => b != 0);
    _bytes.fillRange(start, end, 0);
  }

  Iterable<int> _entriesOf(int directory) => Iterable.generate(
    short(directory),
    (index) => directory + 2 + index * _entryLength,
  );

  int nextLinkOf(int directory) =>
      directory + 2 + short(directory) * _entryLength;

  void eraseMakerNotes(int directory) {
    for (final entry in _entriesOf(directory)) {
      if (short(entry) != ExifEmbeddedImages._exifDirectoryTag) continue;
      for (final inner in _entriesOf(long(entry + 8))) {
        final length = long(inner + 4);
        // 不超过 4 字节的值直接写在条目里，放不下图像
        if (short(inner) == ExifEmbeddedImages._makerNoteTag && length > 4) {
          erase(long(inner + 8), length);
        }
      }
    }
  }

  void eraseDirectory(int directory) {
    final entries = {
      for (final entry in _entriesOf(directory)) short(entry): entry,
    };
    for (final MapEntry(key: positionTag, value: lengthTag)
        in ExifEmbeddedImages._imageDataTags.entries) {
      final positions = entries[positionTag];
      final lengths = entries[lengthTag];
      if (positions == null || lengths == null) continue;
      final sizes = _valuesOf(lengths);
      for (final (index, start) in _valuesOf(positions).indexed) {
        if (index < sizes.length) erase(start, sizes[index]);
      }
    }
    erase(directory, nextLinkOf(directory) + 4 - directory);
  }

  /// 位置与长度只会用 SHORT 或 LONG 记录；放不进条目的一串数值另存在别处。
  List<int> _valuesOf(int entry) {
    final isShort = short(entry + 2) == _typeShort;
    final size = isShort ? 2 : 4;
    final count = long(entry + 4);
    final start = count * size <= 4 ? entry + 8 : long(entry + 8);
    final available = math.max(0, _bytes.length - start) ~/ size;
    return [
      for (var index = 0; index < math.min(count, available); index++)
        isShort ? short(start + index * 2) : long(start + index * 4),
    ];
  }
}
