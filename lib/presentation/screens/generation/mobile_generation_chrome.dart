import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/localization_extension.dart';
import '../../adaptive/window_size_class.dart';
import '../../agent_chat/widgets/agent_chat_entry_button.dart';
import '../../providers/generation/generation_cooldown_provider.dart';
import '../../providers/generation/image_generation_selectors.dart';
import '../../themes/design_tokens.dart';
import '../../widgets/anlas/anlas_balance_chip.dart';
import '../../widgets/anlas/opus_usage_chip.dart';
import '../../widgets/common/anlas_cost_badge.dart';
import '../../widgets/common/owned_scroll_controller.dart';
import '../../widgets/common/themed_button.dart';
import '../../widgets/common/themed_scaffold.dart';
import '../../widgets/raster_cache/raster_cache_boundary.dart';
import 'mobile_generation_controller.dart';
import 'mobile_generation_gestures.dart';
import 'mobile_generation_view_data.dart';
import 'widgets/history_panel.dart';
import 'widgets/parameter_panel.dart';
import 'widgets/generation_controls/generate_button.dart';
import 'widgets/generation_controls/random_mode_toggle.dart';

class MobileGenerationChrome extends ConsumerWidget {
  const MobileGenerationChrome({
    super.key,
    required this.controller,
    required this.data,
    required this.historyViewport,
    required this.body,
  });

  final MobileGenerationController controller;
  final MobileGenerationViewData data;
  final OwnedViewportOffset historyViewport;
  final Widget body;

  PreferredSizeWidget? _buildAppBar(BuildContext context) {
    if (controller.agentFullScreen) return null;
    return AppBar(
      automaticallyImplyLeading: false,
      leading: data.isPromptMaximized
          ? IconButton(
              key: const ValueKey('generation-prompt-editor-close'),
              icon: const Icon(Icons.arrow_back_rounded),
              tooltip: context.l10n.toolbar_fullscreenEdit,
              onPressed: controller.closePromptEditor,
            )
          : null,
      title: data.isPromptMaximized
          ? MobileVerticalCloseGesture(
              key: const ValueKey('generation-prompt-editor-drag-handle'),
              closeDirection: AxisDirection.up,
              onClose: controller.closePromptEditor,
              child: _FullscreenHeaderTitle(
                label: context.l10n.promptToken_prompt,
              ),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.brush_outlined,
                  size: 20,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Flexible(child: Text(context.l10n.nav_canvas)),
              ],
            ),
      actions: data.isPromptMaximized
          ? null
          : [
              IconButton(
                key: const ValueKey('generation-parameters-drawer-action'),
                icon: const Icon(Icons.tune_rounded),
                onPressed: controller.openParameterDrawer,
                tooltip: context.l10n.generation_paramsSettings,
              ),
              AgentChatEntryButton(
                onPressed: controller.openAgentChat,
              ),
              IconButton(
                key: const ValueKey('generation-history-drawer-action'),
                icon: const Icon(Icons.history_rounded),
                onPressed: controller.openHistoryDrawer,
                tooltip: context.l10n.generation_history,
              ),
            ],
    );
  }

  Widget? _buildParameterDrawer(BuildContext context) {
    if (data.isPromptMaximized || controller.agentFullScreen) return null;
    final theme = Theme.of(context);
    return Drawer(
      key: const ValueKey('generation-parameters-drawer'),
      width: (AdaptiveWindowMetrics.of(context).usableSize.width * 0.9).clamp(
        0.0,
        520.0,
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
              child: Row(
                children: [
                  IconButton(
                    onPressed: controller.closeParameterDrawer,
                    icon: const Icon(Icons.arrow_back_rounded),
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).backButtonTooltip,
                    constraints: const BoxConstraints.tightFor(
                      width: 48,
                      height: 48,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      context.l10n.generation_paramsSettings,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: theme.dividerColor),
            const Expanded(child: ParameterPanel()),
          ],
        ),
      ),
    );
  }

  Widget? _buildHistoryDrawer(BuildContext context) {
    if (data.isPromptMaximized || controller.agentFullScreen) return null;
    return Drawer(
      key: const ValueKey('generation-history-drawer'),
      width: (AdaptiveWindowMetrics.of(context).usableSize.width * 0.9).clamp(
        0.0,
        520.0,
      ),
      child: SafeArea(
        child: HistoryPanel(
          onClose: controller.closeHistoryDrawer,
          viewportOffset: historyViewport,
        ),
      ),
    );
  }

  Widget? _buildBottomBar(BuildContext context, WidgetRef ref) {
    if (data.keyboardVisible || controller.agentFullScreen) return null;
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: RasterCacheBoundary(
        child: Container(
          key: const ValueKey('generation-mobile-bottom-bar'),
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 7),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            border: Border(top: BorderSide(color: theme.dividerColor)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                key: const ValueKey('generation-mobile-status-row'),
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: [
                  const Wrap(
                    key: ValueKey('generation-mobile-balance-group'),
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OpusUsageChip(compact: true),
                      AnlasBalanceChip(compact: true),
                    ],
                  ),
                  Row(
                    key: const ValueKey('generation-mobile-queue-actions'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (data.showRandomTools)
                        SizedBox.square(
                          dimension: 44,
                          child: RandomModeToggle(
                            enabled: data.randomModeEnabled,
                            compact: true,
                          ),
                        ),
                      IconButton(
                        key: const ValueKey('generation-add-current-to-queue'),
                        style: IconButton.styleFrom(
                          minimumSize: const Size.square(44),
                          padding: EdgeInsets.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.standard,
                        ),
                        onPressed: () =>
                            controller.addCurrentPromptToQueue(context),
                        icon: const Icon(Icons.playlist_add_rounded),
                        tooltip: context.l10n.queue_addCurrentTask,
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 2),
              _MobileGenerateButton(
                isGenerating: data.isGenerating,
                showCancel: data.isLauncherGenerating,
                cancelAllowed: data.cancelAllowed,
                batchStatus: data.batchStatus,
                cooldown: data.cooldown,
                onGenerate: () => controller.generate(context),
                onCancel: controller.cancelGeneration,
                onSkipCurrent: controller.skipCurrentRequest,
                showCost: !data.isUpscaleMode,
                requiresLogin: data.requiresLogin,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ThemedScaffold(
      scaffoldKey: controller.scaffoldKey,
      drawer: _buildParameterDrawer(context),
      endDrawer: _buildHistoryDrawer(context),
      appBar: _buildAppBar(context),
      body: body,
      bottomNavigationBar: _buildBottomBar(context, ref),
    );
  }
}

class _FullscreenHeaderTitle extends StatelessWidget {
  const _FullscreenHeaderTitle({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 3,
          decoration: BoxDecoration(
            color: Theme.of(
              context,
            ).colorScheme.onSurfaceVariant.withValues(alpha: 0.34),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(height: DesignTokens.spacingXxs),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    );
  }
}

class _MobileGenerateButton extends StatelessWidget {
  const _MobileGenerateButton({
    required this.isGenerating,
    required this.showCancel,
    required this.cancelAllowed,
    required this.batchStatus,
    required this.cooldown,
    required this.onGenerate,
    required this.onCancel,
    required this.onSkipCurrent,
    required this.showCost,
    required this.requiresLogin,
  });

  final bool isGenerating;
  final bool showCancel;
  final bool cancelAllowed;
  final GenerationButtonViewData batchStatus;
  final GenerationCooldownState cooldown;
  final VoidCallback onGenerate;
  final VoidCallback onCancel;
  final VoidCallback onSkipCurrent;
  final bool showCost;
  final bool requiresLogin;

  bool get _canSkipCurrentBatch =>
      showCancel &&
      batchStatus.currentImage > 0 &&
      batchStatus.totalImages > batchStatus.currentImage;

  /// 已提交但还没开跑，此时按钮必须立刻反馈，否则点击会被静默吞掉。
  bool get _isPreparing => batchStatus.isPreparing;

  bool get _showCancelAction => cancelAllowed && (showCancel || _isPreparing);

  bool get _isBusy => isGenerating || _isPreparing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cancelTheme = theme.copyWith(
      colorScheme: theme.colorScheme.copyWith(
        primary: theme.colorScheme.errorContainer,
        onPrimary: theme.colorScheme.onErrorContainer,
        primaryContainer: theme.colorScheme.error,
        onPrimaryContainer: theme.colorScheme.onError,
      ),
    );
    // Krita 占用时启动器自身没有可取消的任务，只能转圈禁用等待。
    final isLoading = _isBusy && !_showCancelAction;
    final primaryButton = AnimatedTheme(
      data: _showCancelAction ? cancelTheme : theme,
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      child: ThemedButton(
        // 按下时是取消、松手时已变回生成，共用同一个按钮会误触发生成
        key: ValueKey(_showCancelAction ? 'cancel' : 'generate'),
        onPressed: _showCancelAction
            ? onCancel
            : requiresLogin
            ? onGenerate
            : _isBusy || cooldown.isActive
            ? null
            : onGenerate,
        isLoading: isLoading,
        label: IndexedStack(
          index: _showCancelAction ? 1 : 0,
          alignment: Alignment.center,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!isLoading) ...[
                  Icon(
                    requiresLogin
                        ? Icons.login_rounded
                        : cooldown.isActive
                        ? Icons.hourglass_bottom_outlined
                        : Icons.auto_awesome,
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    showCancel && cancelAllowed
                        ? context.l10n.generation_generate
                        : requiresLogin
                        ? context.l10n.auth_login
                        : _isBusy
                        ? context.l10n.generation_generating
                        : cooldown.isActive
                        ? context.l10n.generation_cooldownRemaining(
                            cooldown.remainingSeconds,
                          )
                        : context.l10n.generation_generate,
                    textAlign: TextAlign.center,
                  ),
                ),
                if (showCost && !requiresLogin)
                  AnlasCostBadge(isGenerating: isLoading),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isPreparing)
                  const GenerateButtonSpinner()
                else
                  const Icon(Icons.stop_circle_outlined),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    generationCancelLabel(context, cooldown),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ],
        ),
        style: ThemedButtonStyle.filled,
      ),
    );
    if (!_canSkipCurrentBatch) return primaryButton;
    final progress = '${batchStatus.currentImage}/${batchStatus.totalImages}';
    final skipButton = ThemedButton(
      onPressed: onSkipCurrent,
      icon: const Icon(Icons.skip_next),
      label: Text(
        '${context.l10n.generation_skipCurrentBatch} $progress',
        textAlign: TextAlign.center,
      ),
      style: ThemedButtonStyle.outlined,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(1) > 1.3;
        if (largeText || constraints.maxWidth < 440) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(width: double.infinity, child: skipButton),
              const SizedBox(height: 8),
              SizedBox(width: double.infinity, child: primaryButton),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: skipButton),
            const SizedBox(width: 8),
            Expanded(child: primaryButton),
          ],
        );
      },
    );
  }
}
