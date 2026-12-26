import 'package:file_picker/file_picker.dart';

import 'image_file_picker.dart';
import 'platform_capabilities.dart';

// 手机系统只按登记过的类型筛选，应用自有格式会被忽略，对应的文件就选不到。
// 含这类扩展名时会列出全部文件，调用方须剔除选错的并提示用户。
Future<List<PlatformFile>?> pickImportFiles({
  required List<String> extensions,
  bool allowMultiple = true,
  String? dialogTitle,
  bool lockParentWindow = false,
}) async {
  final ownFormats = PlatformCapabilities.current.isMobile
      ? extensions.where((name) => !commonImageExtensions.contains(name))
      : const <String>[];
  final canFilter = ownFormats.isEmpty;
  final result = await FilePicker.platform.pickFiles(
    type: canFilter ? FileType.custom : FileType.any,
    allowedExtensions: canFilter ? extensions : null,
    allowMultiple: allowMultiple,
    dialogTitle: dialogTitle,
    withData: false,
    lockParentWindow: lockParentWindow,
  );
  final files = result?.files;
  if (files == null || canFilter) return files;
  return [for (final file in files) _restoreOwnFormat(file, ownFormats)];
}

// Android 保存自有格式时可能多补一个后缀，重名时编号插在中间：a.naiv4vibe (1).json
PlatformFile _restoreOwnFormat(PlatformFile file, Iterable<String> ownFormats) {
  final name = RegExp(
    '^(.+\\.(?:${ownFormats.join('|')}))(?: \\(\\d+\\))?\\.(?:json|zip)\$',
    caseSensitive: false,
  ).firstMatch(file.name)?.group(1);
  if (name == null) return file;
  return PlatformFile(
    name: name,
    size: file.size,
    path: file.path,
    bytes: file.bytes,
    readStream: file.readStream,
    identifier: file.identifier,
  );
}
