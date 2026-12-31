import 'package:file_picker/file_picker.dart';

import 'platform_capabilities.dart';

const commonImageExtensions = ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'];

// file_picker 默认在 Android 上把所选图片重编码为质量 30 的 JPEG
Future<FilePickerResult?> pickImageFiles({
  bool allowMultiple = false,
  bool withData = false,
}) {
  // 桌面端的 FileType.image 不含 WebP；移动端要靠它打开系统相册
  final isDesktop = PlatformCapabilities.current.isDesktop;
  return FilePicker.platform.pickFiles(
    type: isDesktop ? FileType.custom : FileType.image,
    allowedExtensions: isDesktop ? commonImageExtensions : null,
    allowMultiple: allowMultiple,
    withData: withData,
    // 两项都关：插件改动任一参数语义都不会恢复压缩
    allowCompression: false,
    compressionQuality: 0,
  );
}
