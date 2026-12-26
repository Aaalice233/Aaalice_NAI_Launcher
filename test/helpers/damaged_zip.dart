import 'dart:convert';
import 'dart:typed_data';

/// 破坏 [member] 的本地文件头签名，中央目录与其它成员保持完好。
Uint8List zipWithBrokenLocalHeader(Uint8List zip, String member) {
  final damaged = Uint8List.fromList(zip);
  damaged[_localHeaderOffset(damaged, member)] = 0;
  return damaged;
}

/// 翻转 [member] 数据区的首字节。成员须不压缩存储，这样长度不变，只有 CRC 对不上。
Uint8List zipWithFlippedContent(Uint8List zip, String member) {
  final damaged = Uint8List.fromList(zip);
  final data = ByteData.sublistView(damaged);
  final header = _localHeaderOffset(damaged, member);
  final nameLength = data.getUint16(header + 26, Endian.little);
  final extraLength = data.getUint16(header + 28, Endian.little);
  damaged[header + 30 + nameLength + extraLength] ^= 0xff;
  return damaged;
}

int _localHeaderOffset(Uint8List zip, String member) {
  final data = ByteData.sublistView(zip);
  var directoryEnd = zip.length - 22;
  while (data.getUint32(directoryEnd, Endian.little) != 0x06054b50) {
    directoryEnd--;
  }
  var entry = data.getUint32(directoryEnd + 16, Endian.little);
  while (data.getUint32(entry, Endian.little) == 0x02014b50) {
    final nameLength = data.getUint16(entry + 28, Endian.little);
    final nameStart = entry + 46;
    final name = utf8.decode(zip.sublist(nameStart, nameStart + nameLength));
    if (name == member) return data.getUint32(entry + 42, Endian.little);
    entry =
        nameStart +
        nameLength +
        data.getUint16(entry + 30, Endian.little) +
        data.getUint16(entry + 32, Endian.little);
  }
  throw ArgumentError.value(member, 'member', '归档中没有该成员');
}
