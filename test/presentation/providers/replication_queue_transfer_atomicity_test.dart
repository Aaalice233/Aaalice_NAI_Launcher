import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/storage/queue_state_storage.dart';
import 'package:nai_launcher/core/storage/replication_queue_blob_store_provider.dart';
import 'package:nai_launcher/core/storage/replication_queue_storage.dart';
import 'package:nai_launcher/data/models/queue/replication_task.dart';
import 'package:nai_launcher/data/models/queue/replication_task_status.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';

import '../../helpers/memory_queue_blob_store.dart';

class _FaultyQueueStorage extends ReplicationQueueStorage {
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

class _FaultyStateStorage extends QueueStateStorage {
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
      throw const FileSystemException('injected failed pool write failure');
    }
    failedTasks = List<ReplicationTask>.from(tasks);
  }
}

ProviderContainer _buildContainer(
  _FaultyQueueStorage queueStorage,
  _FaultyStateStorage stateStorage,
) {
  return ProviderContainer(
    overrides: [
      replicationQueueStorageProvider.overrideWithValue(queueStorage),
      queueStateStorageProvider.overrideWithValue(stateStorage),
      replicationQueueBlobStoreProvider.overrideWithValue(
        memoryQueueBlobStore(),
      ),
    ],
  );
}

void main() {
  group('CE-Q2A: Atomic active<->failed task transfers across injected failures & cold restart', () {
    test(
      'moveToFailedPool failure on failedTasks write loses zero tasks and rolls back cleanly',
      () async {
        final queueStorage = _FaultyQueueStorage();
        final stateStorage = _FaultyStateStorage();
        final task = ReplicationTask.create(prompt: 'never lose me');
        queueStorage.tasks = [task];

        final container = _buildContainer(queueStorage, stateStorage);
        addTearDown(container.dispose);
        final notifier = container.read(
          replicationQueueNotifierProvider.notifier,
        );
        await notifier.updateTaskStatus(task.id, ReplicationTaskStatus.running);

        stateStorage.failNextFailedSave = true;
        await expectLater(
          notifier.moveToFailedPool(task.id),
          throwsA(isA<ReplicationQueueWriteException>()),
        );

        // In-memory and persisted storage must still preserve the task with zero loss.
        final live = container.read(replicationQueueNotifierProvider);
        expect(live.tasks.map((t) => t.id), [task.id]);
        expect(live.failedTasks, isEmpty);

        // Simulate cold restart from persisted boxes.
        final restarted = _buildContainer(queueStorage, stateStorage);
        addTearDown(restarted.dispose);
        final restored = restarted.read(replicationQueueNotifierProvider);
        final totalOccurrences =
            restored.tasks.where((t) => t.id == task.id).length +
            restored.failedTasks.where((t) => t.id == task.id).length;
        expect(totalOccurrences, 1);
        expect(restored.tasks.map((t) => t.id), [task.id]);
        expect(restored.failedTasks, isEmpty);
      },
    );

    test(
      'moveToFailedPool crash after writing failedTasks reconciles to failedTasks with zero duplicates on cold restart',
      () async {
        final queueStorage = _FaultyQueueStorage();
        final stateStorage = _FaultyStateStorage();
        final task = ReplicationTask.create(prompt: 'running then failed');
        queueStorage.tasks = [task];

        final container = _buildContainer(queueStorage, stateStorage);
        addTearDown(container.dispose);
        final notifier = container.read(
          replicationQueueNotifierProvider.notifier,
        );
        await notifier.updateTaskStatus(task.id, ReplicationTaskStatus.running);

        // Fail removal from active box after destination write succeeds.
        queueStorage.failNextSave = true;
        await expectLater(
          notifier.moveToFailedPool(task.id),
          throwsA(isA<ReplicationQueueWriteException>()),
        );

        // Cold restart must reconcile cleanly: task appears ONCE (in failedTasks).
        final restarted = _buildContainer(queueStorage, stateStorage);
        addTearDown(restarted.dispose);
        final restored = restarted.read(replicationQueueNotifierProvider);
        expect(restored.tasks, isEmpty);
        expect(restored.failedTasks.map((t) => t.id), [task.id]);
      },
    );

    test(
      'retryFailedTask crash after writing tasks reconciles to tasks with zero duplicates on cold restart',
      () async {
        final queueStorage = _FaultyQueueStorage();
        final stateStorage = _FaultyStateStorage();
        final failedTask = ReplicationTask.create(
          prompt: 'retry me',
        ).copyWith(status: ReplicationTaskStatus.failed);
        stateStorage.failedTasks = [failedTask];

        final container = _buildContainer(queueStorage, stateStorage);
        addTearDown(container.dispose);
        final notifier = container.read(
          replicationQueueNotifierProvider.notifier,
        );

        stateStorage.failNextFailedSave = true;
        await expectLater(
          notifier.retryFailedTask(failedTask.id),
          throwsA(isA<ReplicationQueueWriteException>()),
        );

        // Cold restart must reconcile cleanly: task appears ONCE (in active tasks).
        final restarted = _buildContainer(queueStorage, stateStorage);
        addTearDown(restarted.dispose);
        final restored = restarted.read(replicationQueueNotifierProvider);
        expect(restored.tasks.map((t) => t.id), [failedTask.id]);
        expect(restored.failedTasks, isEmpty);
      },
    );

    test(
      'requeueFailedTask failure on tasks write rolls back cleanly into failedTasks',
      () async {
        final queueStorage = _FaultyQueueStorage();
        final stateStorage = _FaultyStateStorage();
        final failedTask = ReplicationTask.create(
          prompt: 'requeue me',
        ).copyWith(status: ReplicationTaskStatus.failed);
        stateStorage.failedTasks = [failedTask];

        final container = _buildContainer(queueStorage, stateStorage);
        addTearDown(container.dispose);
        final notifier = container.read(
          replicationQueueNotifierProvider.notifier,
        );

        queueStorage.failNextSave = true;
        await expectLater(
          notifier.requeueFailedTask(failedTask.id),
          throwsA(isA<ReplicationQueueWriteException>()),
        );

        final live = container.read(replicationQueueNotifierProvider);
        expect(live.tasks, isEmpty);
        expect(live.failedTasks.map((t) => t.id), [failedTask.id]);

        final restarted = _buildContainer(queueStorage, stateStorage);
        addTearDown(restarted.dispose);
        final restored = restarted.read(replicationQueueNotifierProvider);
        expect(restored.tasks, isEmpty);
        expect(restored.failedTasks.map((t) => t.id), [failedTask.id]);
      },
    );
  });
}
