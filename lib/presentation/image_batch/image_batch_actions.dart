import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/platform/platform_capabilities.dart';
import '../../core/utils/localization_extension.dart';
import '../providers/derivative_tools_settings_provider.dart';
import '../screens/derivatives/derivative_source.dart';
import '../widgets/common/image_card_action.dart';
import 'image_batch_labels.dart';
import 'image_batch_launcher.dart';
import 'image_batch_operation.dart';

/// 多选图片可用的处理动作，历史记录、中央预览与本地图库共用。
///
/// 在 build 中调用；真正开始处理后回调 [onStarted]。
List<ImageCardAction> imageBatchActions({
  required BuildContext context,
  required WidgetRef ref,
  required Future<List<DerivativeSource>> Function() resolveSources,
  required bool addsToHistory,
  required VoidCallback onStarted,
}) {
  final l10n = context.l10n;
  final derivativeToolsEnabled = ref.watch(
    derivativeToolsSettingsProvider.select((tools) => tools.enabled),
  );

  ImageCardAction action(
    ImageCardActionId id,
    ImageBatchKind kind,
    String label,
    Future<bool> Function(List<DerivativeSource> sources) launch,
  ) => ImageCardAction(
    id: id,
    icon: kind.icon,
    label: label,
    supportsBatch: true,
    invoke: () async {
      final sources = await resolveSources();
      if (!context.mounted) return;
      if (await launch(sources) && context.mounted) onStarted();
    },
  );

  return [
    action(
      ImageCardActionId.upscale,
      ImageBatchKind.upscale,
      l10n.gallery_upscale,
      (sources) => ImageBatchLauncher.upscale(
        context: context,
        sources: sources,
        addsToHistory: addsToHistory,
      ),
    ),
    if (PlatformCapabilities.current.supportsDlssEnhancement)
      action(
        ImageCardActionId.dlssEnhance,
        ImageBatchKind.enhance,
        l10n.dlss_menu,
        (sources) => ImageBatchLauncher.enhance(
          context: context,
          sources: sources,
          addsToHistory: addsToHistory,
        ),
      ),
    if (derivativeToolsEnabled)
      action(
        ImageCardActionId.watermarkMosaic,
        ImageBatchKind.watermarkMosaic,
        l10n.derivative_action,
        (sources) => ImageBatchLauncher.watermarkMosaic(
          context: context,
          sources: sources,
        ),
      ),
  ];
}
