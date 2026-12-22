import 'package:file_picker/file_picker.dart';

import 'platform_capabilities.dart';

/// 须在首次弹出文件对话框之前完成。
Future<void> prepareFilePicker() async {
  if (!PlatformCapabilities.current.isMacOS) return;
  // 应用不走沙盒，签名里没有 user-selected 权限声明；插件默认会因此在弹窗前报错
  await FilePicker.skipEntitlementsChecks();
}
