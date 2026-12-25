import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/queue/failure_handling_strategy.dart';
import 'package:nai_launcher/data/models/queue/replication_task.dart';
import 'package:nai_launcher/data/models/queue/replication_task_status.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/queue_execution_provider.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';

import '../../helpers/queue_execution_harness.dart';

const _longWait = Duration(minutes: 5);

void main() {
  void drive(
    List<String> prompts,
    void Function(QueueRun run) body, {
    FailureHandlingStrategy strategy = FailureHandlingStrategy.skip,
    bool autoContinue = false,
    bool limitInterval = false,
  }) => driveQueueRun(
    (async) => QueueRun(
      async,
      prompts: prompts,
      strategy: strategy,
      localStorage: queueRetries(3),
      autoContinue: autoContinue,
      extraOverrides: limitInterval ? limitedGenerationInterval(async) : [],
    ),
    body,
  );

  void allowAutoContinue(QueueRun run, bool allowed) {
    run.container
        .read(generationAutoContinueAllowedProvider.notifier)
        .set(allowed);
    run.flush();
  }

  void expectAwaitingContinue(QueueRun run) {
    expect(run.state.isPaused, isTrue);
    expect(run.state.awaitingContinue, isTrue);
    expect(run.state.currentTaskId, isNull);
  }

  void continueQueue(QueueRun run) {
    run.execution.resume();
    run.flush();
  }

  group('不允许自动连续生成时', () {
    test('每点一次继续只跑一条，最后一条跑完队列结束', () {
      drive(['first', 'second', 'third'], (run) {
        run.completeAndSettle(0);
        run.elapse(_longWait);
        expect(run.started, ['first']);
        expectAwaitingContinue(run);
        expect(run.state.completedCount, 1);

        continueQueue(run);
        expect(run.started, ['first', 'second']);
        expect(run.state.awaitingContinue, isFalse);

        run.completeAndSettle(1);
        run.elapse(_longWait);
        expect(run.started, ['first', 'second']);
        expectAwaitingContinue(run);

        continueQueue(run);
        run.completeAndSettle(2);
        run.elapse(_longWait);
        expect(run.started, ['first', 'second', 'third']);
        expect(run.state.isCompleted, isTrue);
        expect(run.state.completedCount, 3);
      });
    });

    test('等待继续的队列不能再用开始启动', () {
      drive(['first', 'second'], (run) {
        run.completeAndSettle(0);

        QueueStartResult? result;
        run.execution.startQueue().then((value) => result = value);
        run.flush();

        expect(result, QueueStartResult.paused);
        expect(run.started, ['first']);
        expectAwaitingContinue(run);
      });
    });

    for (final strategy in [
      FailureHandlingStrategy.skip,
      FailureHandlingStrategy.autoRetry,
    ]) {
      test('${strategy.name} 下失败一次就进失败池并停下，不自动重发', () {
        drive(['first', 'second'], strategy: strategy, (run) {
          run.generation.fail(0, message: 'API_ERROR_500');
          run.generation.settle(0);
          run.elapse(_longWait);

          expect(run.started, ['first']);
          expectAwaitingContinue(run);
          expect(run.state.failedCount, 1);
          final queue = run.container.read(replicationQueueNotifierProvider);
          expect(queue.failedTasks.single.id, run.tasks.first.id);
          expect(queue.failedTasks.single.errorMessage, 'API_ERROR_500');
          expect(queue.tasks.single.id, run.tasks.last.id);

          continueQueue(run);
          expect(run.started, ['first', 'second']);
        });
      });
    }

    test('失败后暂停等待的策略停在失败的那一条，继续时重发它', () {
      drive(
        ['first', 'second'],
        strategy: FailureHandlingStrategy.pauseAndWait,
        (run) {
          run.generation.fail(0);
          run.generation.settle(0);
          run.elapse(_longWait);

          expect(run.started, ['first']);
          expect(run.state.isPaused, isTrue);
          expect(run.state.pausedForFailure, isTrue);
          expect(run.state.awaitingContinue, isFalse);
          expect(
            run.container
                .read(replicationQueueNotifierProvider)
                .tasks
                .first
                .status,
            ReplicationTaskStatus.failed,
          );

          continueQueue(run);
          expect(run.started, ['first', 'first']);
        },
      );
    });

    test('唯一的一条失败后队列直接结束，不留下等待继续', () {
      drive(['only'], (run) {
        run.generation.fail(0);
        run.generation.settle(0);
        run.elapse(_longWait);

        expect(run.started, ['only']);
        expect(run.state.isCompleted, isTrue);
        expect(run.state.awaitingContinue, isFalse);
        expect(run.state.failedCount, 1);
      });
    });

    test('跑的途中点了暂停，这一条结束后同样等待继续', () {
      drive(['first', 'second'], (run) {
        run.execution.pause();
        run.flush();
        expect(run.state.awaitingContinue, isFalse);

        run.completeAndSettle(0);
        run.elapse(_longWait);
        expect(run.started, ['first']);
        expectAwaitingContinue(run);

        continueQueue(run);
        expect(run.started, ['first', 'second']);
      });
    });

    test('等待继续时追加任务，总数跟着增加，完成数不会超过总数', () {
      drive(['first', 'second'], (run) {
        run.completeAndSettle(0);
        expect(run.state.totalTasksInSession, 2);

        for (final prompt in ['third', 'fourth']) {
          run.queue.add(ReplicationTask.create(prompt: prompt));
        }
        run.flush();
        expect(run.state.totalTasksInSession, 4);
        expect(run.state.progress, 0.25);

        for (var index = 1; index < 4; index++) {
          continueQueue(run);
          run.completeAndSettle(index);
        }
        expect(run.state.isCompleted, isTrue);
        expect(run.state.completedCount, 4);
        expect(run.state.progress, 1);
      });
    });

    test('等待继续时停止队列，下次开始从剩下的第一条跑起', () {
      drive(['first', 'second'], (run) {
        run.completeAndSettle(0);
        run.execution.stopExecution();
        run.flush();
        expect(run.state.isIdle, isTrue);
        expect(run.state.awaitingContinue, isFalse);

        run.execution.startQueue();
        run.flush();
        expect(run.started, ['first', 'second']);
      });
    });
  });

  group('中途切换', () {
    test('连跑时关掉，手上这条结束后停下等继续', () {
      drive(['first', 'second', 'third'], autoContinue: true, (run) {
        run.completeAndSettle(0);
        expect(run.started, ['first', 'second']);

        allowAutoContinue(run, false);
        run.completeAndSettle(1);
        run.elapse(_longWait);

        expect(run.started, ['first', 'second']);
        expectAwaitingContinue(run);
      });
    });

    test('重试等待中关掉，不再重发，继续时才重跑这一条', () {
      drive(['first', 'second'], autoContinue: true, (run) {
        run.generation.fail(0);
        run.generation.settle(0);
        run.flush();
        allowAutoContinue(run, false);
        run.elapse(_longWait);

        expect(run.started, ['first']);
        expectAwaitingContinue(run);
        final queued = run.container
            .read(replicationQueueNotifierProvider)
            .tasks
            .first;
        expect(queued.id, run.tasks.first.id);
        expect(queued.status, ReplicationTaskStatus.pending);

        continueQueue(run);
        expect(run.started, ['first', 'first']);
      });
    });

    test('下一条正等着生图间隔时关掉，它也不再发出', () {
      drive(['first', 'second'], autoContinue: true, limitInterval: true, (
        run,
      ) {
        run.completeAndSettle(0);
        run.elapse(const Duration(seconds: 2));
        expect(run.state.isReady, isTrue);

        allowAutoContinue(run, false);
        run.elapse(_longWait);

        expect(run.started, ['first']);
        expectAwaitingContinue(run);
      });
    });

    test('用户点了继续、正等着生图间隔的一条照常发出', () {
      drive(['first', 'second'], limitInterval: true, (run) {
        run.completeAndSettle(0);
        continueQueue(run);
        run.elapse(const Duration(seconds: 2));
        expect(run.started, ['first']);
        expect(run.state.isReady, isTrue);

        run.elapse(const Duration(seconds: 4));
        expect(run.started, ['first', 'second']);
      });
    });

    test('等待继续时打开，要点一次继续，之后自动跑完', () {
      drive(['first', 'second', 'third'], (run) {
        run.completeAndSettle(0);
        allowAutoContinue(run, true);
        run.elapse(_longWait);
        expect(run.started, ['first']);
        expectAwaitingContinue(run);

        continueQueue(run);
        run.completeAndSettle(1);
        run.flush();
        expect(run.started, ['first', 'second', 'third']);
      });
    });
  });
}
