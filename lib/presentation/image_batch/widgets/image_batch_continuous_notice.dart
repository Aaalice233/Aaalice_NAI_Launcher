import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/app_logger.dart';
import '../../../core/utils/localization_extension.dart';
import '../../providers/generation/generation_auto_continue_setting_provider.dart';
import '../../screens/settings/widgets/generation_auto_continue_confirmation.dart';
import '../../widgets/common/app_toast.dart';

/// 说明 NovelAI 放大是一次一张还是连续发送；没有允许时可就地打开。
class ImageBatchContinuousNotice extends ConsumerWidget {
  const ImageBatchContinuousNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final allowed = ref.watch(generationAutoContinueAllowedProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          allowed
              ? l10n.imageBatch_continuousNotice
              : l10n.imageBatch_oneByOneNotice,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (!allowed)
          TextButton.icon(
            onPressed: () => _allow(context, ref),
            icon: const Icon(Icons.fast_forward_outlined, size: 18),
            label: Text(l10n.imageBatch_allowContinuous),
          ),
      ],
    );
  }

  Future<void> _allow(BuildContext context, WidgetRef ref) async {
    final setting = ref.read(generationAutoContinueAllowedProvider.notifier);
    try {
      if (!await confirmGenerationAutoContinue(context: context, ref: ref)) {
        return;
      }
      await setting.set(true);
    } on Object catch (error, stackTrace) {
      AppLogger.e(
        'Failed to allow automatic continuous requests',
        error,
        stackTrace,
        'ImageBatch',
      );
      if (context.mounted) {
        AppToast.error(
          context,
          context.l10n.globalSettings_saveFailed('$error'),
        );
      }
    }
  }
}
