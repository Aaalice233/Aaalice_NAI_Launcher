import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/widgets/common/app_toast.dart';
import 'package:nai_launcher/presentation/widgets/common/draggable_number_input.dart';

/// 生成页的 ×N 张数；不允许自动连续生成时锁在 1，点按说明在哪里打开。
class RequestCountInput extends ConsumerWidget {
  const RequestCountInput({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final adjustable = ref.watch(generationAutoContinueAllowedProvider);
    final lockedHint = context.l10n.generation_autoContinueOffHint;
    return Tooltip(
      message: adjustable ? '' : lockedHint,
      child: DraggableNumberInput(
        value: ref.watch(generationRequestCountProvider),
        min: 1,
        prefix: '×',
        enabled: adjustable,
        onDisabledTap: () => AppToast.info(context, lockedHint),
        onChanged: (value) => ref
            .read(generationParamsNotifierProvider.notifier)
            .updateNSamples(value),
      ),
    );
  }
}
