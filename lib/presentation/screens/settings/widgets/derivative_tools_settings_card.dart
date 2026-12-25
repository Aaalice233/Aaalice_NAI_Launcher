import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/localization_extension.dart';
import '../../../../data/models/mosaic/mosaic_settings.dart';
import '../../../../data/models/watermark/watermark_settings.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../providers/derivative_tools_settings_provider.dart';
import '../../../providers/mosaic_settings_provider.dart';
import '../../../providers/watermark_settings_provider.dart';
import '../../../image_batch/image_batch_launcher.dart';
import '../../derivatives/derivative_editor_launcher.dart';
import 'settings_card.dart';

/// 水印与打码的启用、默认行为与默认样式入口。
class DerivativeToolsSettingsCard extends ConsumerWidget {
  const DerivativeToolsSettingsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tools = ref.watch(derivativeToolsSettingsProvider);
    final watermark = ref.watch(watermarkSettingsProvider);
    final mosaic = ref.watch(mosaicSettingsProvider);
    final logoMissing =
        ref.watch(watermarkLocalLogoMissingProvider).value ?? false;
    // 配置读不出来时先让用户确认默认值，免得一次开关就覆盖掉原数据
    final editable = watermark.loadIssue == null && mosaic.loadIssue == null;
    final usable = editable && tools.enabled;
    final toolsNotifier = ref.read(derivativeToolsSettingsProvider.notifier);
    return SettingsCard(
      title: l10n.derivative_editorTitle,
      description: l10n.settings_derivativeSubtitle,
      icon: Icons.branding_watermark_outlined,
      child: Column(
        children: [
          if (!editable) _LoadIssueNotice(watermark: watermark, mosaic: mosaic),
          SwitchListTile(
            secondary: const Icon(Icons.toggle_on_outlined),
            title: Text(l10n.settings_derivativeEnable),
            subtitle: Text(l10n.settings_derivativeEnableHint),
            value: tools.enabled,
            onChanged: editable ? toolsNotifier.setEnabled : null,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.copyright_outlined),
            title: Text(l10n.settings_derivativeAddWatermark),
            subtitle: Text(l10n.settings_derivativeAddWatermarkHint),
            value: tools.addsWatermark,
            onChanged: usable ? toolsNotifier.setAddsWatermark : null,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.data_object_outlined),
            title: Text(l10n.derivative_preserveMetadata),
            subtitle: Text(l10n.derivative_preserveMetadataHint),
            value: tools.preservesMetadata,
            onChanged: editable ? toolsNotifier.setPreservesMetadata : null,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.screen_rotation_alt_outlined),
            title: Text(l10n.settings_watermarkLayoutByOrientation),
            subtitle: Text(l10n.settings_watermarkLayoutByOrientationHint),
            value: watermark.configuration.rememberLayoutsByOrientation,
            onChanged: editable
                ? (value) => ref
                      .read(watermarkSettingsProvider.notifier)
                      .updateConfiguration(
                        watermark.configuration.copyWith(
                          rememberLayoutsByOrientation: value,
                        ),
                      )
                : null,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.history_toggle_off_outlined),
            title: Text(l10n.settings_mosaicRememberStyle),
            subtitle: Text(l10n.settings_mosaicRememberStyleHint),
            value: mosaic.configuration.rememberLastStyle,
            onChanged: editable
                ? (value) => ref
                      .read(mosaicSettingsProvider.notifier)
                      .updateConfiguration(
                        mosaic.configuration.copyWith(rememberLastStyle: value),
                      )
                : null,
          ),
          ListTile(
            enabled: usable,
            leading: const Icon(Icons.add_photo_alternate_outlined),
            title: Text(l10n.settings_derivativePickImages),
            trailing: const Icon(Icons.chevron_right),
            onTap: usable ? () => _pickImages(context) : null,
          ),
          ListTile(
            leading: const Icon(Icons.tune_outlined),
            title: Text(l10n.settings_derivativeEditDefaults),
            subtitle: logoMissing
                ? Text(
                    l10n.watermark_logoMissing,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  )
                : Text(_redactionStyle(l10n, mosaic.configuration.effect)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                DerivativeEditorLauncher.editDefaults(context: context),
          ),
        ],
      ),
    );
  }
}

String _redactionStyle(AppLocalizations l10n, MosaicEffect effect) {
  final name = switch (effect) {
    MosaicEffect.pixelate => l10n.mosaic_effectPixelate,
    MosaicEffect.blur => l10n.mosaic_effectBlur,
    MosaicEffect.solid => l10n.mosaic_effectSolid,
  };
  return '${l10n.derivative_toolMosaic} · $name';
}

Future<void> _pickImages(BuildContext context) async {
  final paths = await DerivativeEditorLauncher.pickPaths(allowMultiple: true);
  if (paths.isEmpty || !context.mounted) return;
  await ImageBatchLauncher.watermarkMosaic(
    context: context,
    sources: DerivativeEditorLauncher.sourcesOf(context, paths),
  );
}

class _LoadIssueNotice extends ConsumerWidget {
  const _LoadIssueNotice({required this.watermark, required this.mosaic});

  final WatermarkSettingsState watermark;
  final MosaicSettingsState mosaic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final corrupted =
        watermark.loadIssue == WatermarkSettingsLoadIssue.corrupted ||
        mosaic.loadIssue == MosaicSettingsLoadIssue.corrupted;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.info_outline,
                size: 18,
                color: Theme.of(context).colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  corrupted
                      ? l10n.settings_derivativeConfigCorrupted
                      : l10n.settings_derivativeConfigMigrated,
                ),
              ),
            ],
          ),
          TextButton(
            onPressed: () => _confirm(ref),
            child: Text(l10n.common_save),
          ),
        ],
      ),
    );
  }

  Future<void> _confirm(WidgetRef ref) async {
    // 写盘期间可能离开设置页，之后不能再读 ref
    final watermarkSettings = ref.read(watermarkSettingsProvider.notifier);
    final mosaicSettings = ref.read(mosaicSettingsProvider.notifier);
    if (watermark.loadIssue != null) await watermarkSettings.saveDefaults();
    if (mosaic.loadIssue != null) await mosaicSettings.saveDefaults();
  }
}
