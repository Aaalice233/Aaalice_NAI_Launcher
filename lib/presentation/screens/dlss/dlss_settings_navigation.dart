import 'package:flutter/material.dart';

import '../settings/settings_screen.dart';
import '../settings/settings_section.dart';

/// 打开设置里的 DLSSNR 环境与运行库页面。
Future<void> openDlssSettings(BuildContext context) =>
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const SettingsScreen(
          initialSection: SettingsSection.integrations,
          initiallyShowDlss: true,
        ),
      ),
    );
