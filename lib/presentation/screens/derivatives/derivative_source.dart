import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/painting.dart';
import 'package:path/path.dart' as p;

import '../../../core/cache/local_file_image.dart';
import '../../../core/derivatives/derivative_kind.dart';
import '../../../core/derivatives/derivative_registry.dart';

/// 待处理的一张来源图；批量时逐张按需读取，不一次载入全部原图。
class DerivativeSource {
  const DerivativeSource({
    required this.fileName,
    required this.readBytes,
    required this.thumbnail,
    this.filePath,
    this.linkedOriginalPath,
    this.kinds = const {},
  });

  DerivativeSource.memory({
    required Uint8List bytes,
    required String fileName,
    String? filePath,
  }) : this(
         fileName: fileName,
         readBytes: () async => bytes,
         thumbnail: MemoryImage(bytes),
         filePath: filePath,
       );

  /// 以文件本身为准；内容已在内存里时传入 [bytes]，不再读一遍文件。
  factory DerivativeSource.file(
    String path,
    DerivativeLinks links, {
    Uint8List? bytes,
  }) => DerivativeSource(
    fileName: p.basename(path),
    readBytes: bytes == null ? File(path).readAsBytes : () async => bytes,
    thumbnail: bytes == null ? LocalFileImage(path) : MemoryImage(bytes),
    filePath: path,
    linkedOriginalPath: links.find(path)?.sourcePath,
    kinds: links.kindsOf(path),
  );

  final String fileName;
  final Future<Uint8List> Function() readBytes;
  final ImageProvider thumbnail;

  /// 来源自己的文件；只在内存里时为空。
  final String? filePath;

  /// 来源已是副本时，登记在案的原图。
  final String? linkedOriginalPath;

  /// 来源自身已带的处理。
  final Set<DerivativeKind> kinds;

  /// 新副本登记的原图：来源自己就是副本时仍指向最初的那张，都没有时不登记。
  String? get originalPath => linkedOriginalPath ?? filePath;
}
