import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/services/anlas_calculator.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/queue_state_storage.dart';
import 'package:nai_launcher/core/storage/replication_queue_blob_store_provider.dart';
import 'package:nai_launcher/core/storage/replication_queue_storage.dart';
import 'package:nai_launcher/core/utils/focused_inpaint_input_exception.dart';
import 'package:nai_launcher/core/utils/inpaint_mask/empty_inpaint_mask_exception.dart';
import 'package:nai_launcher/core/utils/nai_resolution_adapter.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/queue/failure_handling_strategy.dart';
import 'package:nai_launcher/data/models/queue/replication_task.dart';
import 'package:nai_launcher/data/models/queue/replication_task_status.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_config_provider.dart';
import 'package:nai_launcher/presentation/providers/queue_execution_provider.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_billing.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/utils/paid_dispatch_authorization.dart';

import '../../helpers/memory_queue_blob_store.dart';
import '../../helpers/queue_execution_harness.dart';

const _defaultModelSeed = 0x5EED0B01;
const _paidSubscription = UserSubscription(
  tier: 1,
  active: true,
  trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 500),
);
const _opusSubscription = UserSubscription(
  tier: 3,
  active: true,
  trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 10000),
);

/// Command vocabulary for deterministic fake-time QueueExecutionNotifier exploration.
sealed class _QueueCmd {
  const _QueueCmd();
}

final class _CmdStartAuthorized extends _QueueCmd {
  const _CmdStartAuthorized({required this.zeroCeiling});
  final bool zeroCeiling;
  @override
  String toString() => 'startAuthorized(zeroCeiling=$zeroCeiling)';
}

final class _CmdPause extends _QueueCmd {
  const _CmdPause();
  @override
  String toString() => 'pause()';
}

final class _CmdResume extends _QueueCmd {
  const _CmdResume();
  @override
  String toString() => 'resume()';
}

final class _CmdStop extends _QueueCmd {
  const _CmdStop();
  @override
  String toString() => 'stop()';
}

final class _CmdReset extends _QueueCmd {
  const _CmdReset();
  @override
  String toString() => 'reset()';
}

final class _CmdCompleteActive extends _QueueCmd {
  const _CmdCompleteActive();
  @override
  String toString() => 'completeActive()';
}

final class _CmdFailActive extends _QueueCmd {
  const _CmdFailActive(this.errorMessage, {required this.deterministic});
  final String errorMessage;
  final bool deterministic;
  @override
  String toString() =>
      'failActive(det=$deterministic, msg="$errorMessage")';
}

final class _CmdRejectNextPrep extends _QueueCmd {
  const _CmdRejectNextPrep(this.errorCode);
  final String errorCode;
  @override
  String toString() => 'rejectNextPrep("$errorCode")';
}

final class _CmdCancelActive extends _QueueCmd {
  const _CmdCancelActive({required this.hasDeliveredImages});
  final bool hasDeliveredImages;
  @override
  String toString() => 'cancelActive(delivered=$hasDeliveredImages)';
}

final class _CmdSwitchAccount extends _QueueCmd {
  const _CmdSwitchAccount();
  @override
  String toString() => 'switchAccount()';
}

final class _CmdEditPendingTask extends _QueueCmd {
  const _CmdEditPendingTask(this.suffix);
  final int suffix;
  @override
  String toString() => 'editPendingTask($suffix)';
}

final class _CmdSetStrategy extends _QueueCmd {
  const _CmdSetStrategy(this.strategy);
  final FailureHandlingStrategy strategy;
  @override
  String toString() => 'setStrategy(${strategy.name})';
}

final class _CmdAddTask extends _QueueCmd {
  const _CmdAddTask(this.prompt);
  final String prompt;
  @override
  String toString() => 'addTask("$prompt")';
}

final class _CmdMoveFailedWithFault extends _QueueCmd {
  const _CmdMoveFailedWithFault({
    required this.failDestination,
    required this.failSourceCleanup,
  });
  final bool failDestination;
  final bool failSourceCleanup;
  @override
  String toString() =>
      'moveFailed(failDest=$failDestination, failSrc=$failSourceCleanup)';
}

final class _CmdRetryFailedWithFault extends _QueueCmd {
  const _CmdRetryFailedWithFault({
    required this.failDestination,
    required this.failSourceCleanup,
  });
  final bool failDestination;
  final bool failSourceCleanup;
  @override
  String toString() =>
      'retryFailed(failDest=$failDestination, failSrc=$failSourceCleanup)';
}

final class _CmdArmStorageFaultOnNextSave extends _QueueCmd {
  const _CmdArmStorageFaultOnNextSave({required this.failedBox});
  final bool failedBox;
  @override
  String toString() => 'armStorageFault(failedBox=$failedBox)';
}

final class _CmdElapse extends _QueueCmd {
  const _CmdElapse(this.milliseconds);
  final int milliseconds;
  @override
  String toString() => 'elapse(${milliseconds}ms)';
}

final class _CmdColdRestartCheck extends _QueueCmd {
  const _CmdColdRestartCheck();
  @override
  String toString() => 'coldRestartCheck()';
}

class _ModelQueueStorage extends ReplicationQueueStorage {
  List<ReplicationTask> tasks = <ReplicationTask>[];
  bool failNextSave = false;

  @override
  List<ReplicationTask> load() => List<ReplicationTask>.from(tasks);

  @override
  Future<void> save(List<ReplicationTask> value) async {
    if (failNextSave) {
      failNextSave = false;
      throw const FileSystemException('injected queue box write failure');
    }
    tasks = List<ReplicationTask>.from(value);
  }

  @override
  Future<void> clear() async {
    tasks = <ReplicationTask>[];
  }
}

class _ModelStateStorage extends QueueStateStorage {
  QueueExecutionStateData executionState = const QueueExecutionStateData();
  List<ReplicationTask> failedTasks = <ReplicationTask>[];
  bool failNextFailedSave = false;

  @override
  QueueExecutionStateData loadExecutionState() => executionState;

  @override
  Future<void> saveExecutionState(QueueExecutionStateData state) async {
    executionState = state;
  }

  @override
  List<ReplicationTask> loadFailedTasks() =>
      List<ReplicationTask>.from(failedTasks);

  @override
  Future<void> saveFailedTasks(List<ReplicationTask> tasks) async {
    if (failNextFailedSave) {
      failNextFailedSave = false;
      throw const FileSystemException('injected failed box write failure');
    }
    failedTasks = List<ReplicationTask>.from(tasks);
  }
}

class _SwitchableAuthNotifier extends AuthNotifier {
  _SwitchableAuthNotifier(this._accountId);
  String _accountId;

  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    accountId: _accountId,
  );

  void toggleAccount() {
    _accountId = _accountId == 'acc-0' ? 'acc-1' : 'acc-0';
    state = state.copyWith(accountId: _accountId);
  }
}

class _FixedSubscriptionNotifier extends SubscriptionNotifier {
  _FixedSubscriptionNotifier(this._subscription);
  final UserSubscription _subscription;

  @override
  SubscriptionState build() => SubscriptionState.loaded(_subscription);

  @override
  Future<SubscriptionBillingView> freshBillingView() async =>
      SubscriptionBillingView(
        isOpus: _subscription.isOpus,
        opusQuotaExhausted: false,
      );
}

class _ModelParamsNotifier extends QueueTestGenerationParamsNotifier {
  _ModelParamsNotifier(this._params);
  final ImageParams _params;

  @override
  ImageParams build() => _params;
}

class _ModelWorkflowController extends ImageWorkflowController {
  @override
  ImageWorkflowState build() => const ImageWorkflowState();
}

class _ObservedGenerationNotifier extends ControlledImageGenerationNotifier {
  ImageParams? lastSubmittedParams;
  int _lastInvocationIndex = -1;
  int _activeIndex = -1;

  int? get activeIndex => _activeIndex >= 0 ? _activeIndex : null;
  int get lastInvocationIndex => _lastInvocationIndex;

  @override
  Future<GenerationOutcome> generate(
    ImageParams params, {
    int? batchSizeOverride,
    bool preserveCharacterSnapshot = false,
    GenerationFocusedSnapshot? focusedOverride,
    bool bypassRandomPrompt = false,
  }) {
    lastSubmittedParams = params;
    final wasSubmitting = state.isSubmitting;
    final future = super.generate(
      params,
      batchSizeOverride: batchSizeOverride,
      preserveCharacterSnapshot: preserveCharacterSnapshot,
      focusedOverride: focusedOverride,
      bypassRandomPrompt: bypassRandomPrompt,
    );
    if (!wasSubmitting && state.isSubmitting) {
      _lastInvocationIndex++;
    }
    return future;
  }

  @override
  void cancel() {
    clearActiveIndex();
    super.cancel();
  }

  void markActive(int index) {
    _activeIndex = index;
  }

  void clearActiveIndex() {
    _activeIndex = -1;
  }
}

class _QueueModelCoverage {
  int dispatches = 0;
  int paidDispatches = 0;
  int accountSwitches = 0;
  int taskEdits = 0;
  int deterministicErrors = 0;
  int transientRetries = 0;
  int resets = 0;
  int pausedSkipHits = 0;
  int storageFaultTransfers = 0;
}

/// Evaluates a single command trace deterministically under [fakeAsync].
/// Returns `null` when every invariant holds, or a failure description otherwise.
String? _evaluateQueueTrace(
  List<_QueueCmd> trace, {
  required bool paidMode,
  _QueueModelCoverage? coverage,
}) {
  String? violation;
  fakeAsync((async) {
    final queueStorage = _ModelQueueStorage();
    final stateStorage = _ModelStateStorage();
    final initialTasks = [
      ReplicationTask.create(prompt: 'seed-task-0'),
      ReplicationTask.create(prompt: 'seed-task-1'),
      ReplicationTask.create(prompt: 'seed-task-2'),
    ];
    queueStorage.tasks = List<ReplicationTask>.from(initialTasks);

    final knownTaskIds = <String>{for (final t in initialTasks) t.id};
    final completedTaskIds = <String>{};
    final auth = _SwitchableAuthNotifier('acc-0');
    final subscription = paidMode ? _paidSubscription : _opusSubscription;
    const baseParams = ImageParams(
      prompt: 'base',
      width: 1024,
      height: 1024,
      steps: 28,
      nSamples: 1,
    );

    late ProviderContainer container;
    final generation = _ObservedGenerationNotifier();
    QueueBatchAuthorization? expectedAuthSnapshot;
    var expectedBatchSpent = 0;

    void onDispatch(ImageParams params) {
      if (violation != null) return;
      coverage?.dispatches++;
      final exec = container.read(queueExecutionNotifierProvider);
      final execNotifier =
          container.read(queueExecutionNotifierProvider.notifier)
              as TestQueueExecutionNotifier;
      final queueState = container.read(replicationQueueNotifierProvider);
      final currentId = exec.currentTaskId;
      if (currentId == null) {
        violation =
            'Dispatched generation "${params.prompt}" with null currentTaskId';
        return;
      }
      final taskIndex = queueState.tasks.indexWhere((t) => t.id == currentId);
      if (taskIndex < 0) {
        violation =
            'Dispatched generation for task $currentId not found in active queue';
        return;
      }
      final task = queueState.tasks[taskIndex];
      final billing = SubscriptionBillingView(
        isOpus: subscription.isOpus,
        opusQuotaExhausted: false,
      );
      final pageFocused = container
          .read(imageWorkflowControllerProvider)
          .focusedSnapshot;
      final unitCost = AnlasCalculator.calculate(
        baseParams.copyWith(prompt: task.prompt),
        batchCount: 1,
        batchSize: 1,
        isOpus: billing.isOpus,
      );
      if (paidMode) {
        final authSnapshot = expectedAuthSnapshot;
        final liveAuth = execNotifier.activeBatchAuthorization;
        if (authSnapshot == null || liveAuth == null) {
          violation =
              'Unauthorized paid dispatch of ${task.id} without active batch authorization';
          return;
        }
        final currentAccount = container.read(authNotifierProvider).accountId;
        if (currentAccount != authSnapshot.identity.accountId) {
          violation =
              'Paid dispatch of ${task.id} occurred under switched account '
              '$currentAccount (authorized for ${authSnapshot.identity.accountId})';
          return;
        }
        final currentFp = QueueBatchAuthorization.fingerprintTaskContent(
          task,
          pageParams: baseParams,
          pageBatchSize: 1,
          pageFocused: pageFocused,
        );
        if (authSnapshot.taskFingerprintsById[task.id] != currentFp) {
          violation =
              'Paid dispatch of ${task.id} occurred after task content mutation';
          return;
        }
        if (exec.retryCount > 0 && unitCost > 0) {
          violation =
              'Chargeable retry #${exec.retryCount} of ${task.id} dispatched without fresh approval';
          return;
        }
        expectedBatchSpent += unitCost;
        coverage?.paidDispatches++;
        if (expectedBatchSpent > authSnapshot.authorizedCostCeiling) {
          violation =
              'Paid dispatch exceeded authorized cost ceiling '
              '($expectedBatchSpent > ${authSnapshot.authorizedCostCeiling})';
          return;
        }
      }
    }

    container = ProviderContainer(
      overrides: [
        replicationQueueStorageProvider.overrideWithValue(queueStorage),
        queueStateStorageProvider.overrideWithValue(stateStorage),
        replicationQueueBlobStoreProvider.overrideWithValue(
          memoryQueueBlobStore(),
        ),
        localStorageServiceProvider.overrideWithValue(
          ConfiguredLocalStorageService(
            retryCount: 2,
            retryIntervalSeconds: 1.0,
          ),
        ),
        notificationSettingsNotifierProvider.overrideWith(
          DisabledNotificationSettingsNotifier.new,
        ),
        authNotifierProvider.overrideWith(() => auth),
        subscriptionNotifierProvider.overrideWith(
          () => _FixedSubscriptionNotifier(subscription),
        ),
        characterPromptNotifierProvider.overrideWith(
          () => TestCharacterPromptNotifier(const []),
        ),
        imageGenerationNotifierProvider.overrideWith(() => generation),
        kritaBridgeNotifierProvider.overrideWith(TestKritaBridgeNotifier.new),
        queueExecutionNotifierProvider.overrideWith(
          TestQueueExecutionNotifier.new,
        ),
        generationParamsNotifierProvider.overrideWith(
          () => _ModelParamsNotifier(baseParams),
        ),
        imageWorkflowControllerProvider.overrideWith(
          _ModelWorkflowController.new,
        ),
      ],
    );
    final subKeepAlive = container.listen(
      subscriptionNotifierProvider,
      (_, __) {},
    );
    var observedStarted = 0;
    final genSub = container.listen(imageGenerationNotifierProvider, (_, __) {
      if (generation.startedPrompts.length > observedStarted) {
        observedStarted = generation.startedPrompts.length;
        generation.markActive(generation.lastInvocationIndex);
        final params = generation.lastSubmittedParams;
        if (params != null) onDispatch(params);
      }
    });

    void flush() => async.flushMicrotasks();

    final execution =
        container.read(queueExecutionNotifierProvider.notifier)
            as TestQueueExecutionNotifier;
    final queue = container.read(replicationQueueNotifierProvider.notifier);

    QueueBatchAuthorization buildAuth({required bool zeroCeiling}) {
      final tasks = container.read(replicationQueueNotifierProvider).tasks;
      final billing = SubscriptionBillingView(
        isOpus: subscription.isOpus,
        opusQuotaExhausted: false,
      );
      final pageFocused = container
          .read(imageWorkflowControllerProvider)
          .focusedSnapshot;
      final singleCost = AnlasCalculator.calculate(
        baseParams,
        batchCount: 1,
        batchSize: 1,
        isOpus: billing.isOpus,
      );
      final totalCost = zeroCeiling ? 0 : singleCost * tasks.length;
      return QueueBatchAuthorization(
        identity: PaidDispatchIdentity.capture(container, billing: billing),
        orderedTaskIds: [for (final t in tasks) t.id],
        taskFingerprintsById: {
          for (final t in tasks)
            t.id: QueueBatchAuthorization.fingerprintTaskContent(
              t,
              pageParams: baseParams,
              pageBatchSize: 1,
              pageFocused: pageFocused,
            ),
        },
        estimatedTotalAnlas: totalCost,
        authorizedCostCeiling: totalCost,
      );
    }

    String? checkInvariants(int stepIndex, _QueueCmd cmd) {
      final exec = container.read(queueExecutionNotifierProvider);
      final q = container.read(replicationQueueNotifierProvider);

      // 1. Execution lock & currentTaskId referential integrity.
      if (q.executionLockedTaskId != exec.currentTaskId) {
        return 'step $stepIndex ($cmd): lock mismatch '
            'locked=${q.executionLockedTaskId} current=${exec.currentTaskId}';
      }
      if ((exec.isIdle || exec.isCompleted) && exec.currentTaskId != null) {
        return 'step $stepIndex ($cmd): ${exec.status} still holds '
            'currentTaskId=${exec.currentTaskId}';
      }
      if (exec.currentTaskId != null &&
          !q.tasks.any((t) => t.id == exec.currentTaskId)) {
        return 'step $stepIndex ($cmd): dangling currentTaskId '
            '${exec.currentTaskId} not in active tasks';
      }

      // 2. Disjoint task pools & zero duplicates.
      final activeIds = <String>{};
      for (final t in q.tasks) {
        if (!activeIds.add(t.id)) {
          return 'step $stepIndex ($cmd): duplicate task ${t.id} in active pool';
        }
      }
      final failedIds = <String>{};
      for (final t in q.failedTasks) {
        if (!failedIds.add(t.id)) {
          return 'step $stepIndex ($cmd): duplicate task ${t.id} in failed pool';
        }
        if (activeIds.contains(t.id)) {
          return 'step $stepIndex ($cmd): task ${t.id} present in both active and failed pools';
        }
      }

      // 3. Conservation of created tasks (no silent disappearance).
      for (final id in knownTaskIds) {
        if (!completedTaskIds.contains(id) &&
            !activeIds.contains(id) &&
            !failedIds.contains(id)) {
          return 'step $stepIndex ($cmd): task $id disappeared from all pools';
        }
      }
      return null;
    }

    String? checkColdRestart(int stepIndex, _QueueCmd cmd) {
      // Skip if storage was intentionally left with a failed add, otherwise verify
      // cold restart always reconciles pools to zero duplicates and zero task loss.
      final restarted = ProviderContainer(
        overrides: [
          replicationQueueStorageProvider.overrideWithValue(queueStorage),
          queueStateStorageProvider.overrideWithValue(stateStorage),
          replicationQueueBlobStoreProvider.overrideWithValue(
            memoryQueueBlobStore(),
          ),
        ],
      );
      try {
        final restored = restarted.read(replicationQueueNotifierProvider);
        final activeIds = <String>{};
        for (final t in restored.tasks) {
          if (!activeIds.add(t.id)) {
            return 'step $stepIndex ($cmd) cold restart: duplicate ${t.id} in tasks';
          }
          if (t.status == ReplicationTaskStatus.running) {
            return 'step $stepIndex ($cmd) cold restart: task ${t.id} remained running';
          }
        }
        final failedIds = <String>{};
        for (final t in restored.failedTasks) {
          if (!failedIds.add(t.id)) {
            return 'step $stepIndex ($cmd) cold restart: duplicate ${t.id} in failedTasks';
          }
          if (activeIds.contains(t.id)) {
            return 'step $stepIndex ($cmd) cold restart: task ${t.id} duplicated across pools';
          }
        }
        for (final id in knownTaskIds) {
          if (!completedTaskIds.contains(id) &&
              !activeIds.contains(id) &&
              !failedIds.contains(id)) {
            return 'step $stepIndex ($cmd) cold restart: task $id lost on disk';
          }
        }
        return null;
      } finally {
        restarted.dispose();
      }
    }

    void settleActiveIfAny({required void Function(int idx) action}) {
      final idx = generation.activeIndex;
      if (idx == null) return;
      if (container.read(imageGenerationNotifierProvider).status !=
          GenerationStatus.generating) {
        generation.clearActiveIndex();
        return;
      }
      action(idx);
      generation.settle(idx);
      generation.clearActiveIndex();
      flush();
    }

    try {
      for (var i = 0; i < trace.length && violation == null; i++) {
        final cmd = trace[i];
        switch (cmd) {
          case _CmdStartAuthorized(:final zeroCeiling):
            final authBatch = buildAuth(zeroCeiling: zeroCeiling);
            final prevAuth = expectedAuthSnapshot;
            final prevSpent = expectedBatchSpent;
            expectedAuthSnapshot = authBatch;
            expectedBatchSpent = 0;
            QueueStartResult? startResult;
            unawaited(
              execution
                  .startAuthorizedQueue(authBatch)
                  .then((value) => startResult = value),
            );
            flush();
            if (startResult != QueueStartResult.started) {
              expectedAuthSnapshot = prevAuth;
              expectedBatchSpent = prevSpent;
            }

          case _CmdPause():
            unawaited(execution.pause());
            flush();

          case _CmdResume():
            final exec = container.read(queueExecutionNotifierProvider);
            if (!exec.isPaused) break;
            if (execution.hasInFlightRunningTask) {
              unawaited(execution.resume());
            } else {
              final authBatch = buildAuth(zeroCeiling: false);
              expectedAuthSnapshot = authBatch;
              expectedBatchSpent = 0;
              unawaited(execution.resumeAuthorizedQueue(authBatch));
            }
            flush();

          case _CmdStop():
            unawaited(execution.stopExecution());
            flush();

          case _CmdReset():
            coverage?.resets++;
            final startedBeforeReset = generation.startedPrompts.length;
            execution.reset();
            flush();
            // After reset, no task may remain running and elapsing stale retry timers
            // must never hijack the reset session.
            final qAfterReset = container.read(replicationQueueNotifierProvider);
            if (qAfterReset.tasks.any(
              (t) => t.status == ReplicationTaskStatus.running,
            )) {
              violation =
                  'step $i ($cmd): reset() left a task in running status';
              break;
            }
            async.elapse(const Duration(seconds: 3));
            flush();
            if (generation.startedPrompts.length != startedBeforeReset) {
              violation =
                  'step $i ($cmd): stale timer fired a generation after reset()';
            }

          case _CmdCompleteActive():
            final currentId = container
                .read(queueExecutionNotifierProvider)
                .currentTaskId;
            if (generation.activeIndex != null && currentId != null) {
              settleActiveIfAny(action: generation.complete);
              final qNow = container.read(replicationQueueNotifierProvider);
              if (!qNow.tasks.any((t) => t.id == currentId) &&
                  !qNow.failedTasks.any((t) => t.id == currentId)) {
                completedTaskIds.add(currentId);
              }
            }

          case _CmdFailActive(:final errorMessage, :final deterministic):
            final activeIdx = generation.activeIndex;
            if (activeIdx == null) break;
            final execBefore = container.read(queueExecutionNotifierProvider);
            final currentId = execBefore.currentTaskId;
            final strategyBefore = execBefore.failureStrategy;
            final wasPaused = execBefore.isPaused;
            final hadFault =
                queueStorage.failNextSave || stateStorage.failNextFailedSave;
            settleActiveIfAny(
              action: (idx) => generation.fail(idx, message: errorMessage),
            );
            if (deterministic) {
              coverage?.deterministicErrors++;
            } else if (container.read(queueExecutionNotifierProvider).retryCount >
                0) {
              coverage?.transientRetries++;
            }
            if (wasPaused && strategyBefore == FailureHandlingStrategy.skip) {
              coverage?.pausedSkipHits++;
            }
            if (deterministic && !hadFault && currentId != null) {
              final execAfter = container.read(queueExecutionNotifierProvider);
              if (execAfter.retryCount != 0) {
                violation =
                    'step $i ($cmd): deterministic error "$errorMessage" '
                    'scheduled retryCount=${execAfter.retryCount}';
                break;
              }
              if (strategyBefore == FailureHandlingStrategy.skip ||
                  strategyBefore == FailureHandlingStrategy.autoRetry) {
                final stillInActive = container
                    .read(replicationQueueNotifierProvider)
                    .tasks
                    .any((t) => t.id == currentId);
                if (stillInActive) {
                  violation =
                      'step $i ($cmd): deterministic error "$errorMessage" '
                      'was not moved out of active queue under ${strategyBefore.name}';
                }
              }
            }

          case _CmdRejectNextPrep(:final errorCode):
            generation.endNextPreparation = () =>
                generation.rejectPreparation(errorCode);

          case _CmdCancelActive(:final hasDeliveredImages):
            final activeIdx = generation.activeIndex;
            if (activeIdx == null) break;
            final currentId = container
                .read(queueExecutionNotifierProvider)
                .currentTaskId;
            settleActiveIfAny(
              action: (idx) {
                if (hasDeliveredImages) {
                  generation.emitCancelled(idx);
                } else {
                  generation.emitCancelled(idx);
                }
              },
            );
            if (currentId != null &&
                !container
                    .read(replicationQueueNotifierProvider)
                    .tasks
                    .any((t) => t.id == currentId)) {
              completedTaskIds.add(currentId);
            }

          case _CmdSwitchAccount():
            container.read(authNotifierProvider);
            coverage?.accountSwitches++;
            auth.toggleAccount();
            flush();

          case _CmdEditPendingTask(:final suffix):
            final qState = container.read(replicationQueueNotifierProvider);
            final editable = qState.tasks.where(qState.isEditable).toList();
            if (editable.isEmpty) break;
            coverage?.taskEdits++;
            final target = editable[suffix % editable.length];
            unawaited(
              queue
                  .updateTask(target.copyWith(prompt: '${target.prompt}-e$suffix'))
                  .then((_) {}, onError: (_) {}),
            );
            flush();

          case _CmdSetStrategy(:final strategy):
            execution.setStrategyForTest(strategy);
            flush();

          case _CmdAddTask(:final prompt):
            final task = ReplicationTask.create(prompt: prompt);
            var failed = false;
            unawaited(
              queue.add(task).then(
                (_) {},
                onError: (_) {
                  failed = true;
                },
              ),
            );
            flush();
            if (!failed &&
                container
                    .read(replicationQueueNotifierProvider)
                    .tasks
                    .any((t) => t.id == task.id)) {
              knownTaskIds.add(task.id);
            }

          case _CmdMoveFailedWithFault(
            :final failDestination,
            :final failSourceCleanup,
          ):
            final qState = container.read(replicationQueueNotifierProvider);
            final movable = qState.tasks.where(qState.isEditable).toList();
            if (movable.isEmpty) break;
            if (failDestination || failSourceCleanup) {
              coverage?.storageFaultTransfers++;
            }
            stateStorage.failNextFailedSave = failDestination;
            queueStorage.failNextSave = failSourceCleanup;
            unawaited(
              queue
                  .moveToFailedPool(movable.first.id)
                  .then((_) {}, onError: (_) {}),
            );
            flush();
            stateStorage.failNextFailedSave = false;
            queueStorage.failNextSave = false;
            violation ??= checkColdRestart(i, cmd);

          case _CmdRetryFailedWithFault(
            :final failDestination,
            :final failSourceCleanup,
          ):
            final qState = container.read(replicationQueueNotifierProvider);
            if (qState.failedTasks.isEmpty) break;
            if (failDestination || failSourceCleanup) {
              coverage?.storageFaultTransfers++;
            }
            queueStorage.failNextSave = failDestination;
            stateStorage.failNextFailedSave = failSourceCleanup;
            unawaited(
              queue
                  .retryFailedTask(qState.failedTasks.first.id)
                  .then((_) {}, onError: (_) {}),
            );
            flush();
            queueStorage.failNextSave = false;
            stateStorage.failNextFailedSave = false;
            violation ??= checkColdRestart(i, cmd);

          case _CmdArmStorageFaultOnNextSave(:final failedBox):
            if (failedBox) {
              stateStorage.failNextFailedSave = true;
            } else {
              queueStorage.failNextSave = true;
            }

          case _CmdElapse(:final milliseconds):
            async.elapse(Duration(milliseconds: milliseconds));
            flush();

          case _CmdColdRestartCheck():
            violation ??= checkColdRestart(i, cmd);
        }

        violation ??= checkInvariants(i, cmd);
      }

      if (violation == null) {
        queueStorage.failNextSave = false;
        stateStorage.failNextFailedSave = false;
        violation = checkColdRestart(trace.length, const _CmdColdRestartCheck());
      }
    } finally {
      genSub.close();
      subKeepAlive.close();
      container.dispose();
      flush();
    }
  });
  return violation;
}

/// Delta-debugging style trace minimizer returning a short reproducing subsequence.
List<T> _minimizeTrace<T>(
  List<T> failingTrace,
  String? Function(List<T> candidate) evaluate,
) {
  var best = List<T>.of(failingTrace);
  var chunkSize = (best.length + 1) ~/ 2;
  while (chunkSize >= 1 && best.length > 1) {
    var reduced = false;
    for (var start = 0; start < best.length; start += chunkSize) {
      final end = min(start + chunkSize, best.length);
      final candidate = <T>[
        ...best.sublist(0, start),
        ...best.sublist(end),
      ];
      if (candidate.isEmpty) continue;
      if (evaluate(candidate) != null) {
        best = candidate;
        reduced = true;
        break;
      }
    }
    if (!reduced) {
      chunkSize = chunkSize == 1 ? 0 : (chunkSize + 1) ~/ 2;
    }
  }
  return best;
}

String _formatFailureReport<T>({
  required int seed,
  required int trial,
  required String violation,
  required int originalLength,
  required List<T> minimized,
}) {
  final buffer = StringBuffer()
    ..writeln(
      'Command-sequence invariant violated '
      '(seed=$seed, trial=$trial, originalSteps=$originalLength, '
      'minimizedSteps=${minimized.length})',
    )
    ..writeln('Violation: $violation')
    ..writeln('Minimized trace:');
  for (var i = 0; i < minimized.length; i++) {
    buffer.writeln('  [$i] ${minimized[i]}');
  }
  return buffer.toString();
}

const _deterministicErrors = <String>[
  EmptyInpaintMaskException.errorCode,
  FocusedInpaintInputException.invalidCropCode,
  FocusedInpaintInputException.decodeFailedCode,
  '${NaiGenerationResolutionIssue.errorCodePrefix}INVALID_SIZE',
  UnsupportedRandomPromptModelException.errorCode,
  ImageGenerationCoordinator.invalidSeedErrorCode,
  ImageGenerationCoordinator.invalidBatchCountErrorCode,
  ImageGenerationCoordinator.invalidBatchSizeErrorCode,
];

const _transientErrors = <String>[
  '503 Service Unavailable',
  'SocketException: connection reset by peer',
  'GENERATION_ERROR_INTERNAL',
];

List<_QueueCmd> _generateRandomQueueTrace(Random rng, int steps) {
  final trace = <_QueueCmd>[];
  for (var step = 0; step < steps; step++) {
    final roll = rng.nextInt(100);
    if (roll < 12) {
      trace.add(_CmdStartAuthorized(zeroCeiling: rng.nextInt(5) == 0));
    } else if (roll < 20) {
      trace.add(const _CmdPause());
    } else if (roll < 27) {
      trace.add(const _CmdResume());
    } else if (roll < 33) {
      trace.add(const _CmdStop());
    } else if (roll < 39) {
      trace.add(const _CmdReset());
    } else if (roll < 50) {
      trace.add(const _CmdCompleteActive());
    } else if (roll < 58) {
      final msg = _transientErrors[rng.nextInt(_transientErrors.length)];
      trace.add(_CmdFailActive(msg, deterministic: false));
    } else if (roll < 65) {
      final msg =
          _deterministicErrors[rng.nextInt(_deterministicErrors.length)];
      trace.add(_CmdFailActive(msg, deterministic: true));
    } else if (roll < 69) {
      trace.add(const _CmdRejectNextPrep('LOCAL_PREP_REJECTED'));
    } else if (roll < 73) {
      trace.add(_CmdCancelActive(hasDeliveredImages: rng.nextBool()));
    } else if (roll < 78) {
      trace.add(const _CmdSwitchAccount());
    } else if (roll < 83) {
      trace.add(_CmdEditPendingTask(step));
    } else if (roll < 88) {
      const strategies = FailureHandlingStrategy.values;
      trace.add(_CmdSetStrategy(strategies[rng.nextInt(strategies.length)]));
    } else if (roll < 92) {
      trace.add(
        _CmdMoveFailedWithFault(
          failDestination: rng.nextBool(),
          failSourceCleanup: rng.nextBool(),
        ),
      );
    } else if (roll < 95) {
      trace.add(
        _CmdRetryFailedWithFault(
          failDestination: rng.nextBool(),
          failSourceCleanup: rng.nextBool(),
        ),
      );
    } else if (roll < 97) {
      trace.add(_CmdAddTask('added-$step'));
    } else {
      trace.add(_CmdElapse(rng.nextBool() ? 1200 : 500));
    }
  }
  return trace;
}

void main() {
  group('Fake-Time QueueExecutionNotifier Command-Sequence Model', () {
    test(
      '40 seeded paid-mode trials hold lock, pool, cold-restart, classifier, and 0-unauthorized-spend invariants',
      () {
        const seed = _defaultModelSeed;
        final rng = Random(seed);
        final coverage = _QueueModelCoverage();
        for (var trial = 0; trial < 40; trial++) {
          final trace = _generateRandomQueueTrace(rng, 35);
          final violation = _evaluateQueueTrace(
            trace,
            paidMode: true,
            coverage: coverage,
          );
          if (violation != null) {
            final minimized = _minimizeTrace(
              trace,
              (candidate) => _evaluateQueueTrace(candidate, paidMode: true),
            );
            fail(
              _formatFailureReport(
                seed: seed,
                trial: trial,
                violation: violation,
                originalLength: trace.length,
                minimized: minimized,
              ),
            );
          }
        }
        expect(coverage.paidDispatches, greaterThan(0));
        expect(coverage.accountSwitches, greaterThan(0));
        expect(coverage.taskEdits, greaterThan(0));
        expect(coverage.deterministicErrors, greaterThan(0));
        expect(coverage.resets, greaterThan(0));
        expect(coverage.storageFaultTransfers, greaterThan(0));
      },
    );

    test(
      '30 seeded free-tier trials exercise retries, classifier boundaries, reset(), paused+skip, and storage faults',
      () {
        const seed = _defaultModelSeed + 17;
        final rng = Random(seed);
        final coverage = _QueueModelCoverage();
        for (var trial = 0; trial < 30; trial++) {
          final trace = _generateRandomQueueTrace(rng, 35);
          final violation = _evaluateQueueTrace(
            trace,
            paidMode: false,
            coverage: coverage,
          );
          if (violation != null) {
            final minimized = _minimizeTrace(
              trace,
              (candidate) => _evaluateQueueTrace(candidate, paidMode: false),
            );
            fail(
              _formatFailureReport(
                seed: seed,
                trial: trial,
                violation: violation,
                originalLength: trace.length,
                minimized: minimized,
              ),
            );
          }
        }
        expect(coverage.dispatches, greaterThan(0));
        expect(coverage.transientRetries, greaterThan(0));
        expect(coverage.deterministicErrors, greaterThan(0));
        expect(coverage.resets, greaterThan(0));
        expect(coverage.storageFaultTransfers, greaterThan(0));
      },
    );

    test(
      'targeted edge-case sequences verify classifier boundary, paused+skip, reset() timer cancellation, account switch, and mid-transfer faults',
      () {
        final targetedTraces = <String, ({bool paidMode, List<_QueueCmd> trace})>{
          'paused + skip clears dangling currentTaskId & lock': (
            paidMode: false,
            trace: const [
              _CmdSetStrategy(FailureHandlingStrategy.skip),
              _CmdStartAuthorized(zeroCeiling: false),
              _CmdPause(),
              _CmdFailActive(
                ImageGenerationCoordinator.invalidSeedErrorCode,
                deterministic: true,
              ),
              _CmdResume(),
            ],
          ),
          'reset() cancels pending retry timer and resets running task': (
            paidMode: false,
            trace: const [
              _CmdStartAuthorized(zeroCeiling: false),
              _CmdFailActive('503 Service Unavailable', deterministic: false),
              _CmdReset(),
              _CmdElapse(2000),
            ],
          ),
          'deterministic classifier never retries under autoRetry': (
            paidMode: false,
            trace: const [
              _CmdSetStrategy(FailureHandlingStrategy.autoRetry),
              _CmdStartAuthorized(zeroCeiling: false),
              _CmdFailActive(
                EmptyInpaintMaskException.errorCode,
                deterministic: true,
              ),
              _CmdElapse(2000),
            ],
          ),
          'paid account switch + task edit + chargeable retry block dispatch': (
            paidMode: true,
            trace: const [
              _CmdStartAuthorized(zeroCeiling: false),
              _CmdFailActive('503 Service Unavailable', deterministic: false),
              _CmdElapse(1500),
              _CmdStop(),
              _CmdStartAuthorized(zeroCeiling: false),
              _CmdSwitchAccount(),
              _CmdCompleteActive(),
              _CmdStop(),
              _CmdEditPendingTask(99),
              _CmdStartAuthorized(zeroCeiling: true),
            ],
          ),
          'injected storage fault during settlement & transfers reconciles cleanly': (
            paidMode: false,
            trace: const [
              _CmdMoveFailedWithFault(
                failDestination: false,
                failSourceCleanup: true,
              ),
              _CmdRetryFailedWithFault(
                failDestination: false,
                failSourceCleanup: true,
              ),
              _CmdStartAuthorized(zeroCeiling: false),
              _CmdArmStorageFaultOnNextSave(failedBox: false),
              _CmdCompleteActive(),
              _CmdColdRestartCheck(),
            ],
          ),
        };

        for (final entry in targetedTraces.entries) {
          final violation = _evaluateQueueTrace(
            entry.value.trace,
            paidMode: entry.value.paidMode,
          );
          expect(violation, isNull, reason: 'Scenario "${entry.key}" failed');
        }
      },
    );

    test(
      'trace minimizer shrinks noisy failing sequences and logs seed + trial + minimized trace',
      () {
        const syntheticTrace = <String>[
          'noise-1',
          'trigger-A',
          'noise-2',
          'noise-3',
          'trigger-B',
          'noise-4',
        ];
        String? eval(List<String> candidate) {
          final a = candidate.indexOf('trigger-A');
          final b = candidate.indexOf('trigger-B');
          if (a >= 0 && b > a) return 'A before B violation';
          return null;
        }

        final minimized = _minimizeTrace(syntheticTrace, eval);
        expect(minimized, ['trigger-A', 'trigger-B']);

        final report = _formatFailureReport(
          seed: _defaultModelSeed,
          trial: 7,
          violation: 'A before B violation',
          originalLength: syntheticTrace.length,
          minimized: minimized,
        );
        expect(report, contains('seed=$_defaultModelSeed'));
        expect(report, contains('trial=7'));
        expect(report, contains('minimizedSteps=2'));
        expect(report, contains('[0] trigger-A'));
        expect(report, contains('[1] trigger-B'));
      },
    );
  });
}
