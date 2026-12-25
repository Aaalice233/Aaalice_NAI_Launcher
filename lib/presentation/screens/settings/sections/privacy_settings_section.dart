import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/network/generation_rate_limit_provider.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../adaptive/adaptive_presenter.dart';
import '../../../adaptive/adaptive_form_footer.dart';
import '../../../adaptive/content_sized_adaptive_form.dart';
import '../../../providers/share_image_settings_provider.dart';
import '../../../widgets/online_gallery/blacklist_settings_panel.dart';
import '../widgets/derivative_tools_settings_card.dart';
import '../widgets/settings_card.dart';
import '../widgets/settings_page_layout.dart';

/// 安全与分享设置板块
///
/// 集中管理保护模式（分享脱敏、危险操作确认、高消耗警告等）、
/// 生图频率与在线画廊内容屏蔽。
class PrivacySettingsSection extends ConsumerStatefulWidget {
  const PrivacySettingsSection({super.key});

  @override
  ConsumerState<PrivacySettingsSection> createState() =>
      _PrivacySettingsSectionState();
}

class _PrivacySettingsSectionState
    extends ConsumerState<PrivacySettingsSection> {
  Future<int?> _showNumberEditor({
    required String title,
    required String initialValue,
    required String label,
    required String suffix,
    required String helperText,
    required bool Function(int value) isValid,
  }) async {
    return AdaptivePresenter.showForm<int>(
      context: context,
      titleBuilder: (panelContext) => Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(panelContext).textTheme.titleMedium,
      ),
      dialogWidth: 420,
      headerScrollsWithContent: true,
      builder: (panelContext, scrollController) => _NumberEditorForm(
        initialValue: initialValue,
        label: label,
        suffix: suffix,
        helperText: helperText,
        isValid: isValid,
        scrollController: scrollController,
      ),
    );
  }

  Future<void> _editHighAnlasThreshold() async {
    final settings = ref.read(shareImageSettingsProvider);
    final result = await _showNumberEditor(
      title: context.l10n.settings_setHighAnlasCostThresholdTitle,
      initialValue: settings.highAnlasCostThreshold.toString(),
      label: context.l10n.settings_threshold,
      suffix: 'Anlas',
      helperText: context.l10n.settings_highAnlasCostThresholdHelper,
      isValid: (value) => value > 0,
    );
    if (result == null) return;
    await ref
        .read(shareImageSettingsProvider.notifier)
        .setHighAnlasCostThreshold(result);
  }

  Future<void> _editGenerationInterval() async {
    final rateLimit = ref.read(generationRateLimitProvider);
    final result = await _showNumberEditor(
      title: context.l10n.settings_setGenerationIntervalTitle,
      initialValue: rateLimit.intervalSeconds.toString(),
      label: context.l10n.settings_generationIntervalTitle,
      suffix: context.l10n.unit_seconds,
      helperText: context.l10n.settings_generationIntervalHelper,
      isValid: (value) =>
          value >= GenerationRateLimit.minIntervalSeconds &&
          value <= GenerationRateLimit.maxIntervalSeconds,
    );
    if (result == null) return;
    await ref
        .read(generationRateLimitProvider.notifier)
        .setIntervalSeconds(result);
  }

  @override
  Widget build(BuildContext context) {
    final shareSettings = ref.watch(shareImageSettingsProvider);
    final rateLimit = ref.watch(generationRateLimitProvider);

    return SettingsPageLayout(
      title: context.l10n.settings_privacySharing,
      children: [
        SettingsCard(
          title: context.l10n.settings_protectionMode,
          icon: Icons.shield_outlined,
          onTap: () async {
            await ref
                .read(shareImageSettingsProvider.notifier)
                .setProtectionMode(!shareSettings.protectionMode);
          },
          trailing: Switch.adaptive(
            value: shareSettings.protectionMode,
            onChanged: (value) async {
              await ref
                  .read(shareImageSettingsProvider.notifier)
                  .setProtectionMode(value);
            },
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Text(context.l10n.settings_protectionModeSubtitle),
          ),
        ),
        SettingsCard(
          title: context.l10n.settings_protectionFeatures,
          icon: Icons.security_outlined,
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.cleaning_services_outlined),
                title: Text(context.l10n.settings_stripMetadataTitle),
                subtitle: Text(context.l10n.settings_stripMetadataSubtitle),
                value: shareSettings.stripMetadataForCopyAndDrag,
                onChanged: shareSettings.protectionMode
                    ? (value) async {
                        await ref
                            .read(shareImageSettingsProvider.notifier)
                            .setStripMetadataForCopyAndDrag(value);
                      }
                    : null,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.branding_watermark_outlined),
                title: Text(context.l10n.settings_copyDragWatermarkTitle),
                subtitle: Text(context.l10n.settings_copyDragWatermarkSubtitle),
                value: shareSettings.watermarkForCopyAndDrag,
                onChanged: (value) async {
                  await ref
                      .read(shareImageSettingsProvider.notifier)
                      .setWatermarkForCopyAndDrag(value);
                },
              ),
              SwitchListTile(
                secondary: const Icon(Icons.warning_amber_rounded),
                title: Text(context.l10n.settings_confirmDangerousActionsTitle),
                subtitle: Text(
                  context.l10n.settings_confirmDangerousActionsSubtitle,
                ),
                value: shareSettings.confirmDangerousActions,
                onChanged: shareSettings.protectionMode
                    ? (value) async {
                        await ref
                            .read(shareImageSettingsProvider.notifier)
                            .setConfirmDangerousActions(value);
                      }
                    : null,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.cloud_upload_outlined),
                title: Text(context.l10n.settings_warnExternalImageSendTitle),
                subtitle: Text(
                  context.l10n.settings_warnExternalImageSendSubtitle,
                ),
                value: shareSettings.warnExternalImageSend,
                onChanged: shareSettings.protectionMode
                    ? (value) async {
                        await ref
                            .read(shareImageSettingsProvider.notifier)
                            .setWarnExternalImageSend(value);
                      }
                    : null,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.file_copy_outlined),
                title: Text(context.l10n.settings_preventOverwriteTitle),
                subtitle: Text(context.l10n.settings_preventOverwriteSubtitle),
                value: shareSettings.preventOverwrite,
                onChanged: shareSettings.protectionMode
                    ? (value) async {
                        await ref
                            .read(shareImageSettingsProvider.notifier)
                            .setPreventOverwrite(value);
                      }
                    : null,
              ),
              SwitchListTile(
                secondary: const Icon(Icons.toll_outlined),
                title: Text(context.l10n.settings_warnHighAnlasCostTitle),
                subtitle: Text(
                  context.l10n.settings_warnHighAnlasCostSubtitle(
                    shareSettings.highAnlasCostThreshold,
                  ),
                ),
                value: shareSettings.warnHighAnlasCost,
                onChanged: shareSettings.protectionMode
                    ? (value) async {
                        await ref
                            .read(shareImageSettingsProvider.notifier)
                            .setWarnHighAnlasCost(value);
                      }
                    : null,
              ),
              ListTile(
                enabled:
                    shareSettings.protectionMode &&
                    shareSettings.warnHighAnlasCost,
                leading: const Icon(Icons.speed_outlined),
                title: Text(context.l10n.settings_highAnlasCostThresholdTitle),
                subtitle: Text('${shareSettings.highAnlasCostThreshold} Anlas'),
                trailing: const Icon(Icons.chevron_right),
                onTap:
                    shareSettings.protectionMode &&
                        shareSettings.warnHighAnlasCost
                    ? _editHighAnlasThreshold
                    : null,
              ),
            ],
          ),
        ),
        SettingsCard(
          title: context.l10n.settings_generationFrequencySection,
          icon: Icons.schedule_outlined,
          child: Column(
            children: [
              SwitchListTile(
                secondary: const Icon(Icons.timer_outlined),
                title: Text(context.l10n.settings_limitGenerationIntervalTitle),
                subtitle: Text(
                  context.l10n.settings_limitGenerationIntervalSubtitle,
                ),
                value: rateLimit.enabled,
                onChanged: (value) async {
                  await ref
                      .read(generationRateLimitProvider.notifier)
                      .setEnabled(value);
                },
              ),
              ListTile(
                enabled: rateLimit.enabled,
                leading: const Icon(Icons.hourglass_bottom_outlined),
                title: Text(context.l10n.settings_generationIntervalTitle),
                subtitle: Text(
                  context.l10n.settings_generationIntervalValue(
                    rateLimit.intervalSeconds,
                    NumberFormat(
                      '0.#',
                    ).format(rateLimit.longestIntervalSeconds),
                  ),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: rateLimit.enabled ? _editGenerationInterval : null,
              ),
            ],
          ),
        ),
        const DerivativeToolsSettingsCard(),
        const SettingsCard(
          child: OnlineGalleryBlacklistSettingsPanel(embedded: true),
        ),
      ],
    );
  }
}

class _NumberEditorForm extends StatefulWidget {
  const _NumberEditorForm({
    required this.initialValue,
    required this.label,
    required this.suffix,
    required this.helperText,
    required this.isValid,
    required this.scrollController,
  });

  final String initialValue;
  final String label;
  final String suffix;
  final String helperText;
  final bool Function(int value) isValid;
  final ScrollController scrollController;

  @override
  State<_NumberEditorForm> createState() => _NumberEditorFormState();
}

class _NumberEditorFormState extends State<_NumberEditorForm> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = int.tryParse(_controller.text.trim());
    if (value != null && widget.isValid(value)) {
      Navigator.of(context).pop(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ContentSizedAdaptiveForm(
      scrollController: widget.scrollController,
      padding: const EdgeInsets.all(20),
      content: [
        TextField(
          controller: _controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(
            labelText: widget.label,
            suffixText: widget.suffix,
            helperText: widget.helperText,
            helperMaxLines: 12,
            border: const OutlineInputBorder(),
          ),
        ),
      ],
      footer: AdaptiveFormFooter(
        primary: FilledButton(
          onPressed: _save,
          child: Text(context.l10n.common_save),
        ),
      ),
    );
  }
}
