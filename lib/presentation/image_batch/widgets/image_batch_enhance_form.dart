import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/localization_extension.dart';
import '../../adaptive/adaptive_form_footer.dart';
import '../../adaptive/content_sized_adaptive_form.dart';
import '../../providers/dlss_provider.dart';
import '../../screens/derivatives/derivative_source.dart';
import '../../screens/dlss/dlss_environment_card.dart';
import '../../screens/dlss/dlss_preset_editor.dart';
import '../../screens/dlss/dlss_settings_navigation.dart';
import 'image_batch_sources_card.dart';

/// 批量 RTX（DLSSNR）增强前选参数；开始时返回定下来的参数。
class ImageBatchEnhanceForm extends ConsumerWidget {
  const ImageBatchEnhanceForm({
    super.key,
    required this.sources,
    required this.outputHint,
    required this.scrollController,
  });

  final List<DerivativeSource> sources;
  final String outputHint;
  final ScrollController scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final dlss = ref.watch(dlssProvider);
    return ContentSizedAdaptiveForm(
      scrollController: scrollController,
      content: [
        ImageBatchSourcesCard(sources: sources, outputHint: outputHint),
        const SizedBox(height: 16),
        if (!dlss.enabled) ...[
          Text(
            dlss.ready
                ? l10n.dlss_disabled
                : dlssAvailabilityLabel(l10n, dlss.environment.availability),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => openDlssSettings(context),
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: Text(l10n.localGallery_openSettings),
            ),
          ),
          const SizedBox(height: 8),
        ],
        const DlssPresetEditor(),
      ],
      footer: AdaptiveFormFooter(
        primary: FilledButton(
          onPressed: dlss.enabled
              ? () => Navigator.of(context).pop(dlss.options)
              : null,
          child: Text(l10n.imageBatch_start(sources.length)),
        ),
      ),
    );
  }
}
