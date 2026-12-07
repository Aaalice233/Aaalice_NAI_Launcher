import 'package:file_picker/file_picker.dart';

// file_picker 默认在 Android 上把所选图片重编码为质量 30 的 JPEG
Future<FilePickerResult?> pickImageFiles({
  bool allowMultiple = false,
  bool withData = false,
}) {
  return FilePicker.pickFiles(
    type: FileType.image,
    allowMultiple: allowMultiple,
    withData: withData,
    // 显式置零：确保插件不会在 Android/iOS 上重编码压缩原图
    compressionQuality: 0,
  );
}
