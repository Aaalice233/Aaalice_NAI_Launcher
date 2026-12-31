import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/generation_rate_limit_provider.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../widgets/common/themed_confirm_dialog.dart';

/// 打开自动连续生成前说明封号风险，返回用户是否仍要打开。
///
/// 还没限制生图频率时附带默认勾选的同时开启；限制保存失败会抛出，此时不应继续打开。
Future<bool> confirmGenerationAutoContinue({
  required BuildContext context,
  required WidgetRef ref,
}) async {
  final l10n = context.l10n;
  final rateLimit = ref.read(generationRateLimitProvider);
  final rateLimiter = ref.read(generationRateLimitProvider.notifier);
  if (rateLimit.enabled) {
    return ThemedConfirmDialog.show(
      context: context,
      title: l10n.settings_autoContinueConfirmTitle,
      content: l10n.settings_autoContinueConfirmLimited(
        rateLimit.intervalSeconds,
      ),
      confirmText: l10n.settings_autoContinueConfirmAction,
      type: ThemedConfirmDialogType.warning,
      icon: Icons.warning_amber_rounded,
    );
  }
  final outcome = await ThemedConfirmDialog.showWithOption(
    context: context,
    title: l10n.settings_autoContinueConfirmTitle,
    content: l10n.settings_autoContinueConfirmUnlimited,
    optionLabel: l10n.settings_autoContinueConfirmLimitOption(
      rateLimit.intervalSeconds,
    ),
    optionInitiallyChecked: true,
    confirmText: l10n.settings_autoContinueConfirmAction,
    type: ThemedConfirmDialogType.warning,
    icon: Icons.warning_amber_rounded,
  );
  if (outcome.optionChecked) await rateLimiter.setEnabled(true);
  return outcome.confirmed;
}
