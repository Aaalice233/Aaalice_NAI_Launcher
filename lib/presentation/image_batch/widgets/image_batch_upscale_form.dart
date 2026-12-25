import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/services/anlas_calculator.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../core/utils/nai_resolution_adapter.dart';
import '../../adaptive/adaptive_form_footer.dart';
import '../../adaptive/content_sized_adaptive_form.dart';
import '../../providers/comfyui/comfyui_provider.dart';
import '../../providers/generation/generation_auto_continue_setting_provider.dart';
import '../../providers/generation/image_workflow_controller.dart';
import '../../providers/subscription_provider.dart';
import '../../screens/derivatives/derivative_source.dart';
import '../../screens/generation/widgets/upscale_settings_fields.dart';
import '../../screens/settings/widgets/settings_card.dart';
import '../../utils/asset_protection_guard.dart';
import '../image_batch_labels.dart';
import '../image_batch_operation.dart';
import 'image_batch_continuous_notice.dart';
import 'image_batch_sources_card.dart';

/// 用户确认后要放大的图片与这次使用的设置。
typedef UpscaleBatchPlan = ({
  List<DerivativeSource> sources,
  UpscaleWorkflowSettings settings,

  /// 与 sources 同序；只有 NovelAI 要花 Anlas，其余为空。
  List<int> anlasCosts,
});

/// 批量放大前选后端与参数；走 NovelAI 时先算清费用，剔除放不了的图。
class ImageBatchUpscaleForm extends ConsumerStatefulWidget {
  const ImageBatchUpscaleForm({
    super.key,
    required this.sources,
    required this.outputHint,
    required this.scrollController,
  });

  final List<DerivativeSource> sources;
  final String outputHint;
  final ScrollController scrollController;

  @override
  ConsumerState<ImageBatchUpscaleForm> createState() =>
      _ImageBatchUpscaleFormState();
}

class _ImageBatchUpscaleFormState extends ConsumerState<ImageBatchUpscaleForm> {
  // 与 widget.sources 同序；只有 NovelAI 按尺寸计费，用到时才逐张读
  final _sizes = <(int, int)?>[];
  bool _measuring = false;

  bool get _measured => _sizes.length == widget.sources.length;

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      imageWorkflowControllerProvider.select(
        (workflow) => workflow.upscale.backend,
      ),
      (_, _) => unawaited(_measure()),
      fireImmediately: true,
    );
  }

  bool get _usesNovelAi =>
      ref.read(imageWorkflowControllerProvider).upscale.backend ==
      UpscaleBackend.novelai;

  Future<void> _measure() async {
    if (_measuring) return;
    _measuring = true;
    while (mounted && _usesNovelAi && !_measured) {
      final size = await _readSize(widget.sources[_sizes.length]);
      if (!mounted) return;
      _sizes.add(size);
    }
    _measuring = false;
    if (mounted && _measured) setState(() {});
  }

  static Future<(int, int)?> _readSize(DerivativeSource source) async {
    try {
      return NaiResolutionAdapter.readImageSize(await source.readBytes());
    } on Object {
      return null;
    }
  }

  /// 每张能放大的图与它的费用。
  List<({DerivativeSource source, int cost})> _quoteNovelAi(bool isOpus) => [
    for (final (index, size) in _sizes.indexed)
      if (size != null)
        if (AnlasCalculator.calculateNovelAiUpscaleCost(
              inputWidth: size.$1,
              inputHeight: size.$2,
              scale: 2,
              isOpus: isOpus,
            )
            case final cost when cost != AnlasCalculator.invalidCost)
          (source: widget.sources[index], cost: cost),
  ];

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(
      imageWorkflowControllerProvider.select((workflow) => workflow.upscale),
    );
    final usesNovelAi = settings.backend == UpscaleBackend.novelai;
    final continuous =
        !usesNovelAi || ref.watch(generationAutoContinueAllowedProvider);
    final isOpus = ref.watch(
      subscriptionBillingViewProvider.select((billing) => billing.isOpus),
    );
    final quotes = usesNovelAi ? _quoteNovelAi(isOpus) : null;
    final sources = quotes == null
        ? widget.sources
        : [for (final quote in quotes) quote.source];
    final ready = usesNovelAi
        ? _measured && sources.isNotEmpty
        : _comfyUiReady(settings);
    final l10n = context.l10n;
    return ContentSizedAdaptiveForm(
      scrollController: widget.scrollController,
      content: [
        ImageBatchSourcesCard(
          sources: widget.sources,
          outputHint: widget.outputHint,
        ),
        const SizedBox(height: 16),
        SettingsCard(
          title: l10n.image_upscale,
          icon: ImageBatchKind.upscale.icon,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const UpscaleSettingsFields(),
                if (quotes != null) ...[
                  const SizedBox(height: 12),
                  _CostSummary(
                    cost: _measured ? _total(quotes) : null,
                    skipped: _measured
                        ? widget.sources.length - quotes.length
                        : 0,
                  ),
                  const SizedBox(height: 8),
                  const ImageBatchContinuousNotice(),
                ],
              ],
            ),
          ),
        ),
      ],
      footer: AdaptiveFormFooter(
        primary: FilledButton(
          onPressed: ready
              ? () => _confirm((
                  sources: sources,
                  settings: settings,
                  anlasCosts: [
                    if (quotes != null)
                      for (final quote in quotes) quote.cost,
                  ],
                ), continuous)
              : null,
          child: Text(
            continuous
                ? l10n.imageBatch_start(sources.length)
                : l10n.imageBatch_startFirst,
          ),
        ),
      ),
    );
  }

  static int _total(List<({DerivativeSource source, int cost})> quotes) =>
      quotes.fold(0, (total, quote) => total + quote.cost);

  bool _comfyUiReady(UpscaleWorkflowSettings settings) {
    final enabled = ref.watch(
      comfyUISettingsProvider.select((comfyUi) => comfyUi.enabled),
    );
    final availableModels = ref.watch(comfyUISeedvr2ModelsProvider);
    if (!enabled) return false;
    if (settings.comfyModule == ComfyUpscaleModule.rtx) return true;
    final notifier = ref.read(comfyUISeedvr2ModelsProvider.notifier);
    final target = resolveComfyUpscaleTarget(
      settings,
      availableModels: availableModels,
      capabilities: notifier.capabilities,
    );
    // 还没拿到服务器的清单时，先按设置里记着的模型算；拿到后以清单为准
    return notifier.hasFetchedFromServer
        ? target.models.isNotEmpty
        : target.model != null;
  }

  /// 逐张点击时，这一次点击只花第一张的钱。
  Future<void> _confirm(UpscaleBatchPlan plan, bool continuous) async {
    final costs = plan.anlasCosts;
    final cost = (continuous ? costs : costs.take(1)).fold(
      0,
      (total, cost) => total + cost,
    );
    final confirmed = await AssetProtectionGuard.confirmHighAnlasCost(
      context: context,
      ref: ref,
      estimateCost: () async => (knownCost: cost, confirmationCost: cost),
    );
    if (confirmed && mounted) Navigator.of(context).pop(plan);
  }
}

class _CostSummary extends StatelessWidget {
  const _CostSummary({required this.cost, required this.skipped});

  /// 还没算完时为 null。
  final int? cost;
  final int skipped;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(switch (cost) {
          null => l10n.imageBatch_costCalculating,
          0 => l10n.imageBatch_costFree,
          final cost => l10n.imageBatch_cost(cost),
        }, style: theme.textTheme.titleSmall),
        if (skipped > 0)
          Text(
            l10n.imageBatch_skippedSources(skipped),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
      ],
    );
  }
}
