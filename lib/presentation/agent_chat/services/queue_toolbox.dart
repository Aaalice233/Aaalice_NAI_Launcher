import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/agent/agent_types.dart';
import '../../../core/network/nai_api_endpoint.dart';
import '../../../core/network/nai_api_endpoint_service.dart';
import '../../../core/storage/replication_queue_blob_store.dart';
import '../../../core/storage/replication_queue_blob_store_provider.dart';
import '../../../core/services/anlas_calculator.dart';
import '../../../core/utils/isolate_pool.dart';
import '../../../core/utils/json_utf8_stream.dart';
import '../../../data/models/queue/replication_task.dart';
import '../../../data/models/queue/replication_task_generation_snapshot.dart';
import '../../../data/models/queue/replication_task_status.dart';
import '../../../data/services/auth_provider.dart';
import '../../providers/generation/image_workflow_controller.dart';
import '../../providers/image_generation_provider.dart';
import '../../providers/queue_execution_provider.dart';
import '../../providers/queued_generation_request.dart';
import '../../providers/replication_queue_provider.dart';
import '../../providers/subscription_billing.dart';
import '../../providers/subscription_provider.dart';
import '../../utils/paid_dispatch_authorization.dart';
import 'defined_agent_tool.dart';
import 'generation_anlas_estimator.dart';
import 'queue_toolbox_serialization.dart';
import 'toolbox_json.dart';

enum QueueControlPreparationKind { start, resume }

class QueueControlPreparation {
  QueueControlPreparation({
    required this.kind,
    required this.taskIds,
    required this.taskFingerprints,
    required this.estimatedAnlas,
    required this.billing,
    this.contentFingerprintsById = const {},
    SubscriptionBillingView? liveBillingSnapshot,
    this.accountId,
    String? endpointSignature,
    this.subscriptionUnsupported = false,
  }) : liveBillingSnapshot = liveBillingSnapshot ?? billing,
       endpointSignature =
           endpointSignature ??
           PaidDispatchIdentity.endpointSignatureOf(
             NaiApiEndpointConfig.official,
           ),
       id = const Uuid().v4(),
       createdAt = DateTime.now();

  final String id;
  final DateTime createdAt;
  final QueueControlPreparationKind kind;
  final List<String> taskIds;
  final List<String> taskFingerprints;
  final Map<String, String> contentFingerprintsById;
  final int estimatedAnlas;

  /// 估出 [estimatedAnlas] 时依据的订阅视图；审批时与当前视图不同就不能沿用。
  final SubscriptionBillingView billing;
  final SubscriptionBillingView liveBillingSnapshot;
  final String? accountId;
  final String endpointSignature;
  final bool subscriptionUnsupported;

  PaidDispatchIdentity get identity => PaidDispatchIdentity(
    accountId: accountId,
    endpointSignature: endpointSignature,
    billing: subscriptionUnsupported
        ? SubscriptionBillingView.unverified
        : liveBillingSnapshot,
  );
}

class QueueControlRuntime {
  final Map<String, QueueControlPreparation> _values = {};

  QueueControlPreparation add(QueueControlPreparation value) {
    _values[value.id] = value;
    return value;
  }

  QueueControlPreparation? take(String id) => _values.remove(id);

  QueueControlPreparation? get(String id) => _values[id];
}

/// Full lifecycle controls for the application's persistent generation queue.
class QueueToolbox {
  QueueToolbox(this._ref, this._runtime);

  final Ref _ref;
  final QueueControlRuntime _runtime;

  List<AgentTool> tools() => [
    _inspectQueue(),
    _inspectTask(),
    _reorder(),
    _deleteTask(),
    _prepareControl(),
    _start(),
    _pause(),
    _resume(),
    _stop(),
    _retryFailed(),
    _retryAllFailed(),
    _clearFailed(),
    _clearCompleted(),
  ];

  DefinedAgentTool _inspectQueue() => DefinedAgentTool(
    name: 'inspect_generation_queue',
    label: 'Inspect Generation Queue',
    description:
        'Inspect queue execution state and safe summaries of pending, failed, and completed tasks. '
        'Snapshot summaries are read from the stored index only: index_valid reports its structure, '
        'and referenced images are not checked until the queue is estimated or executed.',
    parameters: toolboxObject(
      properties: {
        'include_completed': {'type': 'boolean'},
        'limit': {'type': 'integer', 'minimum': 1, 'maximum': 100},
      },
    ),
    executeFn: (_, params) async {
      final queue = _ref.read(replicationQueueNotifierProvider);
      final execution = _ref.read(queueExecutionNotifierProvider);
      final limit = (params['limit'] as int? ?? 50).clamp(1, 100);
      return agentToolJsonResult({
        'ok': true,
        'execution': queueExecutionJson(execution),
        'capacity': kMaxQueueCapacity,
        'remaining_capacity': queue.remainingCapacity,
        'pending': [
          for (final task in queue.tasks.take(limit)) replicationTaskJson(task),
        ],
        'failed': [
          for (final task in queue.failedTasks.take(limit))
            replicationTaskJson(task),
        ],
        if (params['include_completed'] == true)
          'completed': [
            for (final task in queue.completedTasks.reversed.take(limit))
              replicationTaskJson(task),
          ],
      });
    },
  );

  DefinedAgentTool _inspectTask() => DefinedAgentTool(
    name: 'inspect_generation_queue_task',
    label: 'Inspect Generation Queue Task',
    description:
        'Inspect one pending, running, failed, or completed queue task. '
        'The snapshot summary does not check referenced images; see inspect_generation_queue.',
    parameters: _taskIdSchema,
    executeFn: (_, params) async {
      final task = _findTask(params['task_id'] as String);
      return task == null
          ? agentToolError('not_found', 'Queue task not found.')
          : agentToolJsonResult({
              'ok': true,
              'task': replicationTaskJson(task, full: true),
            });
    },
  );

  DefinedAgentTool _reorder() => DefinedAgentTool(
    name: 'reorder_generation_queue_task',
    label: 'Reorder Generation Queue Task',
    description: 'Move a pending queue task to a new zero-based queue index.',
    parameters: toolboxObject(
      properties: {
        'task_id': {'type': 'string'},
        'new_index': {'type': 'integer', 'minimum': 0},
      },
      required: const ['task_id', 'new_index'],
    ),
    executeFn: (_, params) async {
      final state = _ref.read(replicationQueueNotifierProvider);
      final oldIndex = state.tasks.indexWhere(
        (task) => task.id == params['task_id'],
      );
      if (oldIndex < 0) {
        return agentToolError('not_found', 'Queue task not found.');
      }
      final moved = await _ref
          .read(replicationQueueNotifierProvider.notifier)
          .reorder(oldIndex, params['new_index'] as int);
      return moved
          ? agentToolJsonResult({
              'ok': true,
              'task_id': params['task_id'],
              'new_index': params['new_index'],
            })
          : agentToolError(
              'not_pending',
              'Only pending tasks can be reordered.',
            );
    },
  );

  DefinedAgentTool _deleteTask() => DefinedAgentTool(
    name: 'delete_generation_queue_task',
    label: 'Delete Generation Queue Task',
    description:
        'Delete one queued task. The task the queue is currently executing '
        'cannot be deleted.',
    parameters: _taskIdSchema,
    executeFn: (_, params) async {
      final id = params['task_id'] as String;
      final queue = _ref.read(replicationQueueNotifierProvider);
      final locked = queue.tasks.any(
        (task) => task.id == id && queue.isExecutionLocked(task),
      );
      if (locked) {
        return agentToolError(
          'task_locked',
          'The queue is executing this task; it cannot be deleted.',
        );
      }
      final removed = await _ref
          .read(replicationQueueNotifierProvider.notifier)
          .remove(id);
      return removed
          ? agentToolJsonResult({'ok': true, 'task_id': id})
          : agentToolError('not_pending', 'Pending queue task not found.');
    },
  );

  DefinedAgentTool _prepareControl() => DefinedAgentTool(
    name: 'prepare_generation_queue_execution',
    label: 'Prepare Generation Queue Execution',
    description:
        'Prepare queue start or resume and return an exact current estimated Anlas total. No task is started.',
    parameters: toolboxObject(
      properties: {
        'action': {
          'type': 'string',
          'enum': QueueControlPreparationKind.values
              .map((value) => value.name)
              .toList(),
        },
      },
      required: const ['action'],
    ),
    executeFn: (_, params) async {
      final kind = QueueControlPreparationKind.values.firstWhere(
        (value) => value.name == params['action'],
      );
      final tasks = _pendingTasks();
      if (tasks.isEmpty) {
        return agentToolError('queue_empty', 'Queue is empty.');
      }
      final authBefore = _ref.read(authNotifierProvider);
      final endpointBefore = PaidDispatchIdentity.endpointSignatureOf(
        _ref.read(naiApiEndpointServiceProvider).current,
      );
      final subscriptionSub = _ref.listen(
        subscriptionNotifierProvider,
        (_, __) {},
      );
      final SubscriptionBillingView rawBilling;
      final SubscriptionBillingView liveBillingSnapshot;
      try {
        final estimator = GenerationAnlasEstimator(_ref);
        rawBilling = await estimator.freshBilling();
        liveBillingSnapshot = _ref
            .read(subscriptionNotifierProvider.notifier)
            .billingView;
      } finally {
        subscriptionSub.close();
      }
      final authAfterBilling = _ref.read(authNotifierProvider);
      final endpointAfterBilling = PaidDispatchIdentity.endpointSignatureOf(
        _ref.read(naiApiEndpointServiceProvider).current,
      );
      if (authAfterBilling.accountId != authBefore.accountId ||
          authAfterBilling.subscriptionUnsupported !=
              authBefore.subscriptionUnsupported) {
        return agentToolError(
          'account_changed',
          'Account changed during estimation; prepare it again.',
        );
      }
      if (endpointAfterBilling != endpointBefore) {
        return agentToolError(
          'endpoint_changed',
          'API endpoint changed during estimation; prepare it again.',
        );
      }
      final billing = PaidDispatchIdentity.effectiveBillingOf(
        authAfterBilling,
        rawBilling,
      );
      final estimator = GenerationAnlasEstimator(_ref);
      late final int estimate;
      try {
        estimate = await _estimate(tasks, estimator, billing);
      } on QueueBlobReadFailedException catch (error) {
        // Windows 上读到正在删除的文件会报拒绝访问，同样可能只是并发变更的结果
        if (!_samePendingTasks(tasks)) {
          return agentToolError(
            'queue_changed',
            'Queue changed during estimation; prepare it again.',
          );
        }
        return agentToolError(
          'queue_images_unavailable',
          'Queued images could not be read right now (${error.message}); '
              'prepare the queue again shortly.',
        );
      } on FormatException catch (error) {
        // 估价期间任务被删或被改时，缺图只是并发变更的结果
        if (!_samePendingTasks(tasks)) {
          return agentToolError(
            'queue_changed',
            'Queue changed during estimation; prepare it again.',
          );
        }
        return agentToolError(
          'invalid_queue_snapshot',
          'A queued generation snapshot is invalid: ${error.message}',
        );
      }
      if (estimate == AnlasCalculator.invalidCost || estimate < 0) {
        return agentToolError('invalid_cost', 'Unable to estimate queue cost.');
      }
      final fingerprints = await _taskFingerprints(tasks);
      if (!_samePendingTasks(tasks)) {
        return agentToolError(
          'queue_changed',
          'Queue changed during estimation; prepare it again.',
        );
      }
      final authFinal = _ref.read(authNotifierProvider);
      final endpointFinal = PaidDispatchIdentity.endpointSignatureOf(
        _ref.read(naiApiEndpointServiceProvider).current,
      );
      if (authFinal.accountId != authAfterBilling.accountId ||
          authFinal.subscriptionUnsupported !=
              authAfterBilling.subscriptionUnsupported) {
        return agentToolError(
          'account_changed',
          'Account changed during estimation; prepare it again.',
        );
      }
      if (endpointFinal != endpointAfterBilling) {
        return agentToolError(
          'endpoint_changed',
          'API endpoint changed during estimation; prepare it again.',
        );
      }
      final pageParams = _ref.read(generationParamsNotifierProvider);
      final pageBatchSize = _ref.read(imagesPerRequestProvider).clamp(1, 4);
      final pageFocused = _ref
          .read(imageWorkflowControllerProvider)
          .focusedSnapshot;
      final contentFingerprintsById = <String, String>{
        for (final task in tasks)
          task.id: QueueBatchAuthorization.fingerprintTaskContent(
            task,
            pageParams: pageParams,
            pageBatchSize: pageBatchSize,
            pageFocused: pageFocused,
          ),
      };
      final preparation = _runtime.add(
        QueueControlPreparation(
          kind: kind,
          taskIds: tasks.map((task) => task.id).toList(),
          taskFingerprints: fingerprints,
          contentFingerprintsById: contentFingerprintsById,
          estimatedAnlas: estimate,
          billing: billing,
          liveBillingSnapshot: liveBillingSnapshot,
          accountId: authFinal.accountId,
          endpointSignature: endpointFinal,
          subscriptionUnsupported: authFinal.subscriptionUnsupported,
        ),
      );
      return agentToolJsonResult({
        'ok': true,
        'queue_preparation_id': preparation.id,
        'action': kind.name,
        'task_count': tasks.length,
        'estimated_anlas': estimate,
        'confirmation_required': true,
      });
    },
  );

  DefinedAgentTool _start() => _confirmedControl(
    name: 'start_generation_queue',
    label: 'Start Generation Queue',
    kind: QueueControlPreparationKind.start,
    action: (authorization) async {
      final result = await _ref
          .read(queueExecutionNotifierProvider.notifier)
          .startAuthorizedQueue(authorization);
      return switch (result) {
        QueueStartResult.started => null,
        QueueStartResult.empty => 'queue_empty',
        QueueStartResult.busy => 'queue_busy',
        QueueStartResult.authRequired => 'authentication_required',
      };
    },
  );

  DefinedAgentTool _pause() => DefinedAgentTool(
    name: 'pause_generation_queue',
    label: 'Pause Generation Queue',
    description: 'Pause queue execution after the active request settles.',
    parameters: toolboxObject(),
    executeFn: (_, __) async {
      final execution = _ref.read(queueExecutionNotifierProvider);
      if (!execution.isRunning && !execution.isReady) {
        return agentToolError('not_running', 'Queue is not running.');
      }
      await _ref.read(queueExecutionNotifierProvider.notifier).pause();
      return agentToolJsonResult({'ok': true, 'status': 'paused'});
    },
  );

  DefinedAgentTool _resume() => _confirmedControl(
    name: 'resume_generation_queue',
    label: 'Resume Generation Queue',
    kind: QueueControlPreparationKind.resume,
    action: (authorization) async {
      if (!_ref.read(queueExecutionNotifierProvider).isPaused) {
        return 'not_paused';
      }
      await _ref
          .read(queueExecutionNotifierProvider.notifier)
          .resumeAuthorizedQueue(authorization);
      return null;
    },
  );

  DefinedAgentTool _stop() => DefinedAgentTool(
    name: 'stop_generation_queue',
    label: 'Stop Generation Queue',
    description:
        'Stop queue execution and preserve remaining pending tasks for later.',
    parameters: toolboxObject(),
    executeFn: (_, __) async {
      await _ref.read(queueExecutionNotifierProvider.notifier).stopExecution();
      return agentToolJsonResult({'ok': true, 'status': 'stopped'});
    },
  );

  DefinedAgentTool _retryFailed() => DefinedAgentTool(
    name: 'retry_failed_generation_queue_task',
    label: 'Retry Failed Generation Queue Task',
    description: 'Move one failed task back to the pending queue.',
    parameters: _taskIdSchema,
    executeFn: (_, params) async {
      final id = params['task_id'] as String;
      final retried = await _ref
          .read(queueExecutionNotifierProvider.notifier)
          .retryFailedTask(id);
      return retried
          ? agentToolJsonResult({'ok': true, 'task_id': id})
          : agentToolError(
              'not_found_or_full',
              'Failed task could not be retried.',
            );
    },
  );

  DefinedAgentTool _retryAllFailed() => DefinedAgentTool(
    name: 'retry_all_failed_generation_queue_tasks',
    label: 'Retry All Failed Queue Tasks',
    description:
        'Move failed tasks back to pending until queue capacity is full.',
    parameters: toolboxObject(),
    executeFn: (_, __) async {
      final ids = _ref
          .read(replicationQueueNotifierProvider)
          .failedTasks
          .map((task) => task.id)
          .toList();
      var count = 0;
      for (final id in ids) {
        if (await _ref
            .read(queueExecutionNotifierProvider.notifier)
            .retryFailedTask(id)) {
          count++;
        }
      }
      return agentToolJsonResult({'ok': true, 'retried': count});
    },
  );

  DefinedAgentTool _clearFailed() => DefinedAgentTool(
    name: 'clear_failed_generation_queue_tasks',
    label: 'Clear Failed Queue Tasks',
    description: 'Permanently remove all failed task records.',
    parameters: toolboxObject(),
    executeFn: (_, __) async {
      await _ref
          .read(queueExecutionNotifierProvider.notifier)
          .clearFailedTasks();
      return agentToolJsonResult({'ok': true});
    },
  );

  DefinedAgentTool _clearCompleted() => DefinedAgentTool(
    name: 'clear_completed_generation_queue_tasks',
    label: 'Clear Completed Queue Tasks',
    description:
        'Remove completed task records from the current runtime history.',
    parameters: toolboxObject(),
    executeFn: (_, __) async {
      _ref
          .read(replicationQueueNotifierProvider.notifier)
          .clearCompletedTasks();
      return agentToolJsonResult({'ok': true});
    },
  );

  DefinedAgentTool _confirmedControl({
    required String name,
    required String label,
    required QueueControlPreparationKind kind,
    required Future<String?> Function(QueueBatchAuthorization authorization)
    action,
  }) => DefinedAgentTool(
    name: name,
    label: label,
    description:
        'Execute a prepared queue action. confirmed must be explicitly true.',
    parameters: toolboxObject(
      properties: {
        'queue_preparation_id': {'type': 'string'},
        'confirmed': {'type': 'boolean', 'const': true},
      },
      required: const ['queue_preparation_id', 'confirmed'],
    ),
    executeFn: (_, params) async {
      if (params['confirmed'] != true) {
        return agentToolError(
          'confirmation_required',
          'confirmed must be true.',
        );
      }
      final preparation = _runtime.take(
        params['queue_preparation_id'] as String,
      );
      if (preparation == null || preparation.kind != kind) {
        return agentToolError(
          'preparation_not_found',
          'Prepare this queue action again.',
        );
      }
      final currentAuth = _ref.read(authNotifierProvider);
      final currentEndpoint = PaidDispatchIdentity.endpointSignatureOf(
        _ref.read(naiApiEndpointServiceProvider).current,
      );
      final currentLiveBilling = _ref
          .read(subscriptionNotifierProvider.notifier)
          .billingView;
      if (currentAuth.accountId != preparation.accountId ||
          currentAuth.subscriptionUnsupported !=
              preparation.subscriptionUnsupported) {
        return agentToolError(
          'account_changed',
          'Account changed after estimation; prepare it again.',
        );
      }
      if (currentEndpoint != preparation.endpointSignature) {
        return agentToolError(
          'endpoint_changed',
          'API endpoint changed after estimation; prepare it again.',
        );
      }
      if (currentLiveBilling != preparation.liveBillingSnapshot) {
        return agentToolError(
          'billing_changed',
          'Subscription tier or billing status changed after estimation; prepare it again.',
        );
      }
      final currentTasks = _pendingTasks();
      if (!_sameList(
            currentTasks.map((task) => task.id).toList(),
            preparation.taskIds,
          ) ||
          !_sameList(
            await _taskFingerprints(currentTasks),
            preparation.taskFingerprints,
          ) ||
          !_samePendingTasks(currentTasks)) {
        return agentToolError(
          'queue_changed',
          'Queue changed after estimation; prepare it again.',
        );
      }
      final authorization = QueueBatchAuthorization(
        identity: preparation.identity,
        orderedTaskIds: List<String>.unmodifiable(preparation.taskIds),
        taskFingerprintsById: Map<String, String>.unmodifiable(
          preparation.contentFingerprintsById,
        ),
        estimatedTotalAnlas: preparation.estimatedAnlas,
        authorizedCostCeiling: preparation.estimatedAnlas,
      );
      final error = await action(authorization);
      return error == null
          ? agentToolJsonResult({
              'ok': true,
              'status': kind == QueueControlPreparationKind.start
                  ? 'running'
                  : 'resumed',
              'estimated_anlas': preparation.estimatedAnlas,
            })
          : agentToolError(error, 'Queue action could not be completed.');
    },
  );

  ReplicationTask? _findTask(String id) {
    final state = _ref.read(replicationQueueNotifierProvider);
    return [
      ...state.tasks,
      ...state.failedTasks,
      ...state.completedTasks,
    ].where((task) => task.id == id).firstOrNull;
  }

  List<ReplicationTask> _pendingTasks() => _ref
      .read(replicationQueueNotifierProvider)
      .tasks
      .where((task) => task.status == ReplicationTaskStatus.pending)
      .toList();

  // 任务对象不可变，任何修改都会换实例；按引用比较即可确认等待期间队列未变
  bool _samePendingTasks(List<ReplicationTask> expected) {
    final current = _pendingTasks();
    if (current.length != expected.length) return false;
    for (var index = 0; index < current.length; index++) {
      if (!identical(current[index], expected[index])) return false;
    }
    return true;
  }

  // 与执行端同源：快照记录的批量与聚焦状态优先，缺失时跟随生成页当前设置
  Future<int> _estimate(
    List<ReplicationTask> tasks,
    GenerationAnlasEstimator estimator,
    SubscriptionBillingView billing,
  ) async {
    final base = _ref.read(generationParamsNotifierProvider);
    final pageFocused = _ref
        .read(imageWorkflowControllerProvider)
        .focusedSnapshot;
    final blobStore = _ref.read(replicationQueueBlobStoreProvider);
    var total = 0;
    // 逐个解码：同一时刻只持有一份任务的图片
    for (final task in tasks) {
      final snapshot = task.generationSnapshot;
      final snapshotParams = snapshot == null
          ? null
          : await ReplicationTaskGenerationSnapshot.decode(
              snapshot,
              blobStore,
              // 估价只需参数与图片尺寸，完整摘要校验留给执行前
              verify: QueueBlobVerification.lengthOnly,
            );
      final focused = snapshot == null
          ? null
          : queuedFocusedOverride(
              ReplicationTaskGenerationSnapshot.decodeFocused(snapshot),
            );
      final params = await resolveFocusedBillingParams(
        resolveQueuedTaskParams(
          task,
          base: base,
          snapshotParams: snapshotParams,
        ),
        focused ?? pageFocused,
      );
      final cost = estimator.estimate(
        params,
        requestCount: 1,
        batchSize: snapshot == null
            ? null
            : ReplicationTaskGenerationSnapshot.decodeBatchSize(snapshot),
        billing: billing,
      );
      if (cost == AnlasCalculator.invalidCost) return cost;
      total += cost;
    }
    return total;
  }
}

final _taskIdSchema = toolboxObject(
  properties: {
    'task_id': {'type': 'string'},
  },
  required: const ['task_id'],
);

// 顶层函数：闭包不能捕获持有 Ref 的工具箱实例，否则无法发送到 isolate
Future<List<String>> _taskFingerprints(List<ReplicationTask> tasks) =>
    ComputeGate().runIsolate(
      () => [
        for (final task in tasks)
          JsonUtf8Stream.sha256Digest(task.toJson()).toString(),
      ],
      debugName: 'QueueToolbox.fingerprints',
    );

bool _sameList(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    if (a[index] != b[index]) return false;
  }
  return true;
}
