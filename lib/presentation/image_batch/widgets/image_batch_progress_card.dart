import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/localization_extension.dart';
import '../../providers/generation/generation_auto_continue_setting_provider.dart';
import '../../providers/generation/generation_cooldown_provider.dart';
import '../../screens/settings/widgets/settings_card.dart';
import '../../utils/asset_protection_guard.dart';
import '../image_batch_job.dart';
import '../image_batch_labels.dart';
import '../image_batch_notifier.dart';
import '../image_batch_operation.dart';
import 'image_batch_continuous_notice.dart';

/// 整个任务的进度、当前状况，以及此刻能做的操作。
class ImageBatchProgressCard extends ConsumerWidget {
  const ImageBatchProgressCard({super.key, required this.job});

  final ImageBatchJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final finished = job.savedCount + job.failedCount;
    final progress = l10n.imageBatch_progress(job.savedCount, job.items.length);
    return SettingsCard(
      title: progress,
      icon: job.operation.kind.icon,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            LinearProgressIndicator(
              value: finished / job.items.length,
              minHeight: 6,
              borderRadius: BorderRadius.circular(3),
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              semanticsLabel: progress,
            ),
            if (job.failedCount > 0)
              Text(
                l10n.imageBatch_failedCount(job.failedCount),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            _Status(job: job),
            _Actions(job: job),
          ],
        ),
      ),
    );
  }
}

class _Status extends ConsumerWidget {
  const _Status({required this.job});

  final ImageBatchJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final awaiting = job.phase == ImageBatchPhase.awaitingUser;
    final lines = [
      ...switch (job.phase) {
        ImageBatchPhase.running => _runningLines(context, ref),
        ImageBatchPhase.stopping => [
          (
            job.operation.canInterrupt
                ? context.l10n.imageBatch_stopping
                : context.l10n.imageBatch_stoppingAfterCurrent,
            false,
          ),
        ],
        ImageBatchPhase.awaitingUser => const <(String, bool)>[],
        ImageBatchPhase.ended => _endedLines(context),
      },
      ..._problemLines(context),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        if (awaiting) const ImageBatchContinuousNotice(),
        for (final (text, isError) in lines)
          Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: isError ? colors.error : colors.onSurfaceVariant,
            ),
          ),
      ],
    );
  }

  List<(String, bool)> _runningLines(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final cooldown = ref.watch(generationCooldownProvider);
    return [
      if (job.operation.kind == ImageBatchKind.upscale &&
          !job.operation.canInterrupt &&
          cooldown.isHoldingRequest &&
          cooldown.isActive)
        (l10n.imageBatch_waitingForInterval(cooldown.remainingSeconds), false),
      (l10n.imageBatch_closeHint, false),
    ];
  }

  List<(String, bool)> _endedLines(BuildContext context) {
    final l10n = context.l10n;
    return [
      if (job.haltedBy case final error?)
        (job.operation.errorLabel(context, error), true),
      if (job.pendingCount > 0)
        (l10n.imageBatch_remainingCount(job.pendingCount), false),
      if (job.savedCount > 0)
        (
          imageBatchOutputHint(
            l10n,
            addsToHistory:
                job.operation.addsToHistory && job.leftOutOfHistoryCount == 0,
          ),
          false,
        ),
    ];
  }

  /// 已经存好的图出了什么岔子；逐张确认的任务可能很久才结束，不能等到最后才说。
  List<(String, bool)> _problemLines(BuildContext context) {
    final l10n = context.l10n;
    final leftOutOfHistory = job.leftOutOfHistoryCount;
    return [
      if (leftOutOfHistory > 0)
        (l10n.imageBatch_leftOutOfHistory(leftOutOfHistory), false),
      if (job.galleryIndexFailed) (l10n.derivative_galleryIndexFailed, true),
      if (job.systemGalleryFailed) (l10n.derivative_systemGalleryFailed, true),
    ];
  }
}

class _Actions extends ConsumerWidget {
  const _Actions({required this.job});

  final ImageBatchJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final notifier = ref.read(imageBatchProvider.notifier);
    // 允许自动连续后，同一个按钮就从“下一张”变成“全部继续”
    ref.watch(generationAutoContinueAllowedProvider);
    final awaiting = job.phase == ImageBatchPhase.awaitingUser;
    final ended = job.phase == ImageBatchPhase.ended;
    final canContinue = !job.isProcessing && job.pendingCount > 0;
    final retryLabel = Text(
      l10n.imageBatch_retryFailed(
        job.indexesFor(ImageBatchItemStatus.failed).length,
      ),
    );
    void retry() => _resume(
      context,
      ref,
      ImageBatchItemStatus.failed,
      notifier.retryFailed,
    );
    final buttons = [
      if (canContinue)
        FilledButton(
          onPressed: () => _resume(
            context,
            ref,
            ImageBatchItemStatus.pending,
            notifier.continueRemaining,
          ),
          child: Text(
            job.operation.continuesAutomatically
                ? l10n.imageBatch_continueRemaining(job.pendingCount)
                : l10n.imageBatch_next,
          ),
        ),
      if (!job.isProcessing && job.failedCount > 0)
        canContinue
            ? OutlinedButton(onPressed: retry, child: retryLabel)
            : FilledButton(onPressed: retry, child: retryLabel),
      if (job.isProcessing || awaiting)
        OutlinedButton(
          onPressed: job.phase == ImageBatchPhase.stopping
              ? null
              : notifier.stop,
          child: Text(l10n.imageBatch_stop),
        ),
      if (ended && !job.isComplete)
        TextButton(
          onPressed: () {
            notifier.dismiss();
            Navigator.of(context).pop();
          },
          child: Text(l10n.imageBatch_discardRest),
        ),
    ];
    if (buttons.isEmpty) return const SizedBox.shrink();
    return Wrap(spacing: 8, runSpacing: 8, children: buttons);
  }

  Future<void> _resume(
    BuildContext context,
    WidgetRef ref,
    ImageBatchItemStatus status,
    VoidCallback resume,
  ) async {
    final cost = job.anlasCostOf(status);
    final confirmed = await AssetProtectionGuard.confirmHighAnlasCost(
      context: context,
      ref: ref,
      estimateCost: () async => (knownCost: cost, confirmationCost: cost),
    );
    if (confirmed) resume();
  }
}
