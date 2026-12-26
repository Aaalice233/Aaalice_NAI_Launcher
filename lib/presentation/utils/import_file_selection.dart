import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../../core/utils/image_file_signature.dart';
import '../../core/utils/localization_extension.dart';
import '../widgets/common/app_toast.dart';

// 留下能导入的文件，其余的提示用户已跳过。
// detectImages 为 true 时，扩展名对不上但内容是图片的也留下。
Future<List<PlatformFile>> takeSupportedImportFiles(
  BuildContext context,
  List<PlatformFile> files, {
  required List<String> extensions,
  bool detectImages = false,
}) async {
  final supported = [
    for (final file in files)
      if (_hasExtension(file.name, extensions) ||
          (detectImages && await _isImage(file)))
        file,
  ];
  if (context.mounted) {
    showSkippedImportFiles(
      context,
      files.length - supported.length,
      extensions: extensions,
    );
  }
  return supported;
}

void showSkippedImportFiles(
  BuildContext context,
  int count, {
  required List<String> extensions,
}) {
  if (count == 0) return;
  AppToast.warning(
    context,
    context.l10n.fileImport_skippedUnsupported(count, extensions.join(', ')),
  );
}

bool _hasExtension(String name, List<String> extensions) {
  final extension = p.extension(name);
  return extension.isNotEmpty &&
      extensions.contains(extension.substring(1).toLowerCase());
}

// 只读文件头，选错的大文件不会被整个读进内存
Future<bool> _isImage(PlatformFile file) async {
  final path = file.path;
  final header =
      file.bytes ??
      (path == null
          ? Uint8List(0)
          : Uint8List.fromList(
              await File(path).openRead(0, 12).expand((part) => part).toList(),
            ));
  return detectImageExtensionFromHeader(header) != null;
}
