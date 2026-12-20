import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/nai_api_endpoint_service.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../core/services/file_export_service.dart';
import '../../core/utils/localization_extension.dart';
import '../../data/models/queue/replication_task.dart';
import '../../data/models/queue/replication_task_status.dart';
import '../../data/services/auth_provider.dart';
import '../providers/cost_estimate_provider.dart';
import '../providers/generation/image_workflow_controller.dart';
import '../providers/image_generation_provider.dart';
import '../providers/krita/krita_bridge_notifier.dart';
import '../providers/queue_execution_provider.dart';
import '../providers/replication_queue_provider.dart';
import '../providers/share_image_settings_provider.dart';
import '../providers/subscription_billing.dart';
import '../providers/subscription_provider.dart';
import '../widgets/common/themed_confirm_dialog.dart';
import 'paid_dispatch_authorization.dart';

export 'paid_dispatch_authorization.dart';

class AssetProtectionGuard {
  const AssetProtectionGuard._();

  static ShareImageSettings settings(WidgetRef ref) =>
      ref.read(shareImageSettingsProvider);

  static bool isEnabled(WidgetRef ref) =>
      ref.read(shareImageSettingsProvider).protectionMode;

  static bool shouldPreventOverwrite(WidgetRef ref) =>
      ref.read(shareImageSettingsProvider).effectivePreventOverwrite;

  static Future<bool> confirmDangerousAction({
    required BuildContext context,
    required WidgetRef ref,
    required String title,
    required String content,
    String? confirmText,
    IconData icon = Icons.shield_outlined,
  }) async {
    if (!ref
        .read(shareImageSettingsProvider)
        .effectiveConfirmDangerousActions) {
      return true;
    }
    return ThemedConfirmDialog.show(
      context: context,
      title: title,
      content: content,
      confirmText: confirmText ?? context.l10n.common_continue,
      cancelText: context.l10n.common_cancel,
      type: ThemedConfirmDialogType.warning,
      icon: icon,
    );
  }

  static Future<bool> confirmExternalImageSend({
    required BuildContext context,
    required WidgetRef ref,
    required String targetName,
    int imageCount = 1,
  }) {
    if (!ref.read(shareImageSettingsProvider).effectiveWarnExternalImageSend) {
      return Future.value(true);
    }
    final l10n = context.l10n;
    return ThemedConfirmDialog.show(
      context: context,
      title: l10n.settings_confirmExternalSendTitle,
      content: l10n.settings_confirmExternalSendContent(
        imageCount,
        targetName,
      ),
      confirmText: l10n.settings_confirmExternalSend,
      cancelText: l10n.common_cancel,
      type: ThemedConfirmDialogType.warning,
      icon: Icons.cloud_upload_outlined,
    );
  }

  /// 所有可能消耗 Anlas 的 UI 操作共用的统一扣费授权边界。
  ///
  /// - 永远先调用 [estimate]，授权上限取自估价结果；
  /// - 已知估价的最高消耗低于保护模式的高消耗阈值，或该提醒未开启时，直接授权不弹窗；
  ///   [applyHighCostThreshold] 为 false 时只有免费才直接授权，[confirmEvenWhenFree]
  ///   为 true 时任何估价都要确认；
  /// - 未知或不可算的估算（[UnknownPaidCostEstimate]）绝不按 0 放行；
  /// - 将授权绑定到账号、端点、订阅计费视图与请求指纹，确认前后任一项变化均中止派发。
  static Future<PaidDispatchAuthorization?> confirmPaidDispatch({
    required BuildContext context,
    required WidgetRef ref,
    required PaidOperationKind operation,
    required String Function() fingerprint,
    required Future<PaidCostEstimate?> Function(PaidDispatchIdentity identity)
    estimate,
    Future<SubscriptionBillingView> Function()? resolveBilling,
    bool confirmEvenWhenFree = false,
    bool applyHighCostThreshold = true,
    bool allowUnknownConfirmation = false,
    String? title,
    String? confirmText,
    String Function(BuildContext context, PaidCostEstimate estimate)?
    contentBuilder,
    Future<bool> Function(BuildContext context, PaidCostEstimate estimate)?
    showDialogOverride,
  }) async {
    final container = ProviderScope.containerOf(context, listen: false);
    final authBefore = container.read(authNotifierProvider);
    final endpointBefore = PaidDispatchIdentity.endpointSignatureOf(
      container.read(naiApiEndpointServiceProvider).current,
    );
    final fingerprintBefore = fingerprint();

    var accountChanged = false;
    final accountSub = container.listen<String?>(
      authNotifierProvider.select((auth) => auth.accountId),
      (_, __) => accountChanged = true,
    );
    // 保持 autoDispose 的订阅状态在异步估价与确认弹窗期间不被提前销毁。
    final subscriptionSub = container.listen(
      subscriptionNotifierProvider,
      (_, __) {},
    );

    try {
      final rawResolvedBilling = resolveBilling != null
          ? await resolveBilling()
          : container.read(subscriptionNotifierProvider.notifier).billingView;
      if (!context.mounted || accountChanged) return null;

      final authAfterBilling = container.read(authNotifierProvider);
      final endpointAfterBilling = PaidDispatchIdentity.endpointSignatureOf(
        container.read(naiApiEndpointServiceProvider).current,
      );
      if (authAfterBilling.accountId != authBefore.accountId ||
          authAfterBilling.subscriptionUnsupported !=
              authBefore.subscriptionUnsupported ||
          endpointAfterBilling != endpointBefore ||
          fingerprint() != fingerprintBefore) {
        return null;
      }

      final liveBillingBeforeDialog = container
          .read(subscriptionNotifierProvider.notifier)
          .billingView;
      final effectiveBilling = PaidDispatchIdentity.effectiveBillingOf(
        authAfterBilling,
        rawResolvedBilling,
      );
      final identityBefore = PaidDispatchIdentity(
        accountId: authAfterBilling.accountId,
        endpointSignature: endpointAfterBilling,
        billing: effectiveBilling,
      );

      final resolvedEstimate = await estimate(identityBefore);
      if (resolvedEstimate == null || !context.mounted || accountChanged) {
        return null;
      }

      final authAfterEstimate = container.read(authNotifierProvider);
      final endpointAfterEstimate = PaidDispatchIdentity.endpointSignatureOf(
        container.read(naiApiEndpointServiceProvider).current,
      );
      final liveBillingAfterEstimate = container
          .read(subscriptionNotifierProvider.notifier)
          .billingView;
      if (authAfterEstimate.accountId != identityBefore.accountId ||
          authAfterEstimate.subscriptionUnsupported !=
              authAfterBilling.subscriptionUnsupported ||
          endpointAfterEstimate != identityBefore.endpointSignature ||
          liveBillingAfterEstimate != liveBillingBeforeDialog ||
          fingerprint() != fingerprintBefore) {
        return null;
      }

      switch (resolvedEstimate) {
        case UnknownPaidCostEstimate():
          if (!allowUnknownConfirmation) return null;
        case KnownPaidCostEstimate(:final isFree, :final confirmationCost):
          final threshold = container
              .read(shareImageSettingsProvider)
              .effectiveHighAnlasCostThreshold;
          final belowHighCostThreshold =
              applyHighCostThreshold &&
              (threshold == null || confirmationCost < threshold);
          if (!confirmEvenWhenFree && (isFree || belowHighCostThreshold)) {
            return PaidDispatchAuthorization(
              identity: identityBefore,
              operation: operation,
              requestFingerprint: fingerprintBefore,
              estimate: resolvedEstimate,
              authorizedCostCeiling: confirmationCost,
            );
          }
      }

      final confirmed = showDialogOverride != null
          ? await showDialogOverride(context, resolvedEstimate)
          : await _showPaidConfirmDialog(
              context: context,
              container: container,
              operation: operation,
              estimate: resolvedEstimate,
              title: title,
              confirmText: confirmText,
              contentBuilder: contentBuilder,
            );
      if (!confirmed || !context.mounted || accountChanged) return null;

      final authAfterConfirm = container.read(authNotifierProvider);
      final endpointAfterConfirm = PaidDispatchIdentity.endpointSignatureOf(
        container.read(naiApiEndpointServiceProvider).current,
      );
      final liveBillingAfterConfirm = container
          .read(subscriptionNotifierProvider.notifier)
          .billingView;
      if (authAfterConfirm.accountId != identityBefore.accountId ||
          authAfterConfirm.subscriptionUnsupported !=
              authAfterBilling.subscriptionUnsupported ||
          endpointAfterConfirm != identityBefore.endpointSignature ||
          liveBillingAfterConfirm != liveBillingBeforeDialog ||
          fingerprint() != fingerprintBefore) {
        return null;
      }

      return PaidDispatchAuthorization(
        identity: identityBefore,
        operation: operation,
        requestFingerprint: fingerprintBefore,
        estimate: resolvedEstimate,
        authorizedCostCeiling: resolvedEstimate.authorizedCostCeiling,
      );
    } finally {
      subscriptionSub.close();
      accountSub.close();
    }
  }

  static Future<bool> _showPaidConfirmDialog({
    required BuildContext context,
    required ProviderContainer container,
    required PaidOperationKind operation,
    required PaidCostEstimate estimate,
    String? title,
    String? confirmText,
    String Function(BuildContext context, PaidCostEstimate estimate)?
    contentBuilder,
  }) {
    final l10n = context.l10n;
    final threshold = container
        .read(shareImageSettingsProvider)
        .effectiveHighAnlasCostThreshold;
    final isGeneration =
        operation == PaidOperationKind.generation ||
        operation == PaidOperationKind.inpaint;
    final isHighThresholdReached =
        threshold != null &&
        estimate is KnownPaidCostEstimate &&
        estimate.confirmationCost >= threshold;

    final resolvedTitle =
        title ??
        (isGeneration && isHighThresholdReached
            ? l10n.settings_highAnlasCostTitle
            : l10n.img2img_directorConfirmTitle);
    final resolvedConfirmText =
        confirmText ??
        (isGeneration ? l10n.settings_continueGeneration : l10n.common_confirm);
    final resolvedContent =
        contentBuilder?.call(context, estimate) ??
        _defaultPaidContent(
          context: context,
          estimate: estimate,
          threshold: isHighThresholdReached ? threshold : null,
        );

    return ThemedConfirmDialog.show(
      context: context,
      title: resolvedTitle,
      content: resolvedContent,
      confirmText: resolvedConfirmText,
      cancelText: l10n.common_cancel,
      type: ThemedConfirmDialogType.warning,
      icon: Icons.toll_outlined,
    );
  }

  static String _defaultPaidContent({
    required BuildContext context,
    required PaidCostEstimate estimate,
    required int? threshold,
  }) {
    final l10n = context.l10n;
    return switch (estimate) {
      UnknownPaidCostEstimate() =>
        '${l10n.img2img_directorConfirmTitle}: ${l10n.diy_unknown}',
      KnownPaidCostEstimate(:final knownCost, :final confirmationCost)
          when threshold != null =>
        confirmationCost == knownCost
            ? l10n.settings_highAnlasCostContent(confirmationCost, threshold)
            : l10n.settings_highAnlasCostUnverifiedContent(
                confirmationCost,
                threshold,
              ),
      KnownPaidCostEstimate(:final knownCost, :final confirmationCost)
          when confirmationCost != knownCost =>
        '${l10n.agentChat_approvalEstimatedAnlas(confirmationCost)} '
            '(${l10n.diy_unknown}: $knownCost–$confirmationCost Anlas)',
      KnownPaidCostEstimate(:final confirmationCost) =>
        l10n.agentChat_approvalEstimatedAnlas(confirmationCost),
    };
  }

  /// 生成页与兼容调用方使用的付费确认入口。
  ///
  /// 最高消耗达到保护模式的高消耗阈值才弹确认，低于阈值或未开启该提醒时直接放行；
  /// `estimateCost` 返回 `null` 或负数时一律拒绝派发。
  static Future<bool> confirmHighAnlasCost({
    required BuildContext context,
    required WidgetRef ref,
    required Future<GenerationCostEstimate?> Function() estimateCost,
    PaidOperationKind operation = PaidOperationKind.generation,
    String Function()? fingerprint,
  }) async {
    final authorization = await confirmPaidDispatch(
      context: context,
      ref: ref,
      operation: operation,
      fingerprint: fingerprint ?? () => 'generation-cost-confirm',
      estimate: (_) async {
        final raw = await estimateCost();
        if (raw == null) return null;
        return KnownPaidCostEstimate.fromRaw(
          knownCost: raw.knownCost,
          confirmationCost: raw.confirmationCost,
          reason: 'invalid_generation_cost',
        );
      },
    );
    return authorization != null;
  }

  /// 为单账号下的不可变队列批次执行一次性估算与上限确认。
  static Future<QueueBatchAuthorization?> confirmQueueBatchDispatch({
    required BuildContext context,
    required WidgetRef ref,
    required List<ReplicationTask> tasks,
    required String actionLabel,
  }) async {
    if (tasks.isEmpty) return null;
    final container = ProviderScope.containerOf(context, listen: false);
    List<String> orderedTaskIds = const [];
    Map<String, String> fingerprintsById = const {};

    String currentQueueSignature() {
      final liveTasks = container.read(replicationQueueNotifierProvider).tasks;
      final pageParams = container.read(generationParamsNotifierProvider);
      final pageBatchSize = container
          .read(imagesPerRequestProvider)
          .clamp(1, 4);
      final pageFocused = container
          .read(imageWorkflowControllerProvider)
          .focusedSnapshot;
      final buffer = StringBuffer();
      for (final task in liveTasks) {
        buffer
          ..write(task.id)
          ..write(':')
          ..write(
            QueueBatchAuthorization.fingerprintTaskContent(
              task,
              pageParams: pageParams,
              pageBatchSize: pageBatchSize,
              pageFocused: pageFocused,
            ),
          )
          ..write('|');
      }
      return buffer.toString();
    }

    PaidDispatchIdentity? liveIdentityForDispatch;
    final authorization = await confirmPaidDispatch(
      context: context,
      ref: ref,
      operation: PaidOperationKind.queueBatch,
      resolveBilling: () =>
          container.read(subscriptionNotifierProvider.notifier).freshBillingView(),
      fingerprint: currentQueueSignature,
      estimate: (identity) async {
        // 批次授权身份绑定当前实时计费视图（确认前后已校对未漂移），
        // 同时以保守刷新结果作为 worstCaseBilling 计算授权上限，避免 Opus 刷新失败时启动死锁。
        final liveIdentity = PaidDispatchIdentity.capture(container);
        liveIdentityForDispatch = liveIdentity;
        final batch = await QueueBatchAuthorization.estimateBatch(
          container: container,
          tasks: tasks,
          billing: liveIdentity.billing,
          worstCaseBilling: identity.billing,
        );
        orderedTaskIds = batch.orderedTaskIds;
        fingerprintsById = batch.fingerprintsById;
        return batch.estimate;
      },
      title: context.l10n.img2img_directorConfirmTitle,
      confirmText: actionLabel,
      contentBuilder: (ctx, estimate) => switch (estimate) {
        KnownPaidCostEstimate(:final confirmationCost) =>
          ctx.l10n.img2img_directorConfirmContent(
            actionLabel,
            confirmationCost,
          ),
        UnknownPaidCostEstimate() =>
          '${ctx.l10n.img2img_directorConfirmTitle}: ${ctx.l10n.diy_unknown}',
      },
    );

    if (authorization == null) return null;
    final known = authorization.estimate;
    if (known is! KnownPaidCostEstimate) return null;

    return QueueBatchAuthorization(
      identity: liveIdentityForDispatch ?? authorization.identity,
      orderedTaskIds: List<String>.unmodifiable(orderedTaskIds),
      taskFingerprintsById: Map<String, String>.unmodifiable(fingerprintsById),
      estimatedTotalAnlas: known.knownCost,
      authorizedCostCeiling: known.confirmationCost,
    );
  }

  /// UI 入口启动队列：先校验空队列/登录/忙碌，再对不可变批次执行一次上限确认并派发。
  /// 返回 `null` 表示用户取消或上下文变化中止启动。
  static Future<QueueStartResult?> confirmAndStartQueue(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final queueState = ref.read(replicationQueueNotifierProvider);
    if (queueState.isEmpty) return QueueStartResult.empty;

    if (!requireAuthenticatedWidgetAction(
      ref,
      AuthPromptReason.queueExecution,
    )) {
      return QueueStartResult.authRequired;
    }

    final generationState = ref.read(imageGenerationNotifierProvider);
    final isKritaGenerating =
        PlatformCapabilities.current.supportsKritaBridge &&
        ref.read(kritaBridgeNotifierProvider).isBridgeGenerating;
    if (generationState.isBusy || isKritaGenerating) {
      return QueueStartResult.busy;
    }

    final authorization = await confirmQueueBatchDispatch(
      context: context,
      ref: ref,
      tasks: queueState.tasks,
      actionLabel: context.l10n.queue_startExecution,
    );
    if (authorization == null || !context.mounted) return null;

    return ref
        .read(queueExecutionNotifierProvider.notifier)
        .startAuthorizedQueue(authorization);
  }

  /// UI 入口恢复队列：
  /// - 恢复已在途运行或未变动的已授权批次时直接解除暂停，不重复索要确认；
  /// - 若发生冷恢复、任务修改、账号/端点/计费变更或超出上限，则重新取得一次批次确认。
  static Future<bool> confirmAndResumeQueue(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final executionState = ref.read(queueExecutionNotifierProvider);
    if (!executionState.isPaused) return false;

    final queueState = ref.read(replicationQueueNotifierProvider);
    final notifier = ref.read(queueExecutionNotifierProvider.notifier);
    if (queueState.isEmpty) {
      await notifier.resume();
      return true;
    }

    if (!requireAuthenticatedWidgetAction(
      ref,
      AuthPromptReason.queueExecution,
    )) {
      return false;
    }

    if (!await notifier.needsResumeAuthorization()) {
      if (!context.mounted) return false;
      await notifier.resume();
      return true;
    }

    if (!context.mounted) return false;
    final pendingTasks = ref
        .read(replicationQueueNotifierProvider)
        .tasks
        .where((task) => task.status != ReplicationTaskStatus.running)
        .toList();
    if (pendingTasks.isEmpty) {
      await notifier.resume();
      return true;
    }

    final authorization = await confirmQueueBatchDispatch(
      context: context,
      ref: ref,
      tasks: pendingTasks,
      actionLabel: context.l10n.queue_resumeExecution,
    );
    if (authorization == null || !context.mounted) return false;

    await notifier.resumeAuthorizedQueue(authorization);
    return true;
  }

  static Future<String> resolveNonOverwritingPath(String requestedPath) =>
      FileExportService.resolveNonOverwritingPath(requestedPath);
}
