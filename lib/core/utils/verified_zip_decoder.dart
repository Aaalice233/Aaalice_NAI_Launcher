import 'package:archive/archive_io.dart';

// ZipDecoder 默认把损坏的成员读成空内容或半截内容。这里打开时核对目录与文件头，
// 读取成员时核对长度与 CRC，不符即抛 ArchiveException（属于 FormatException）

Archive decodeVerifiedZip(List<int> bytes) =>
    ZipDecoder().decodeBytes(bytes, verify: true);

/// [input] 须保持打开，直到成员读取完毕。
Archive decodeVerifiedZipStream(InputStream input) =>
    ZipDecoder().decodeStream(input, verify: true);
