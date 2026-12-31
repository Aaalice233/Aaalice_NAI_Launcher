import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/queue/replication_task.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/queue_execution_provider.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';
import 'package:nai_launcher/presentation/widgets/queue/execution_stats_panel.dart';

import '../../../helpers/queue_execution_harness.dart';

const _hintKey = Key('queue-manual-mode-hint');

void main() {
  Future<_FixedQueueExecution> pumpPanel(
    WidgetTester tester, {
    required QueueExecutionState state,
    required bool autoContinue,
    GenerationCooldownState cooldown = const GenerationCooldownState(),
    Size size = const Size(460, 900),
    double textScale = 1,
    Locale locale = const Locale('zh'),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final execution = _FixedQueueExecution(state);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          queueExecutionNotifierProvider.overrideWith(() => execution),
          replicationQueueNotifierProvider.overrideWith(
            _QueueWithTaskNotifier.new,
          ),
          generationCooldownProvider.overrideWith(
            () => _FixedCooldown(cooldown),
          ),
          autoContinueOverride(autoContinue),
        ],
        child: MaterialApp(
          locale: locale,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(
              child: ExecutionStatsPanel(onAddCurrentTask: _doNothing),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return execution;
  }

  testWidgets('移动端统计项与队列操作各自保持单行', (tester) async {
    await pumpPanel(
      tester,
      size: const Size(320, 700),
      autoContinue: true,
      state: const QueueExecutionState(
        status: QueueExecutionStatus.running,
        totalTasksInSession: 1,
      ),
    );

    final pauseButton = find.ancestor(
      of: find.text('暂停队列'),
      matching: find.byType(FilledButton),
    );
    final addButton = find.byKey(const Key('queue-add-current-task'));
    final statLabels = [
      find.text('总数'),
      find.text('已完成'),
      find.text('失败'),
      find.text('剩余'),
    ];

    expect(pauseButton, findsOneWidget);
    expect(addButton, findsOneWidget);
    for (final label in statLabels) {
      expect(label, findsOneWidget);
    }
    final statCenters = statLabels.map(tester.getCenter).toList();
    expect(statCenters.map((offset) => offset.dy).toSet(), hasLength(1));
    expect(tester.getTopLeft(pauseButton).dy, tester.getTopLeft(addButton).dy);
    expect(
      tester.getSize(pauseButton).height,
      tester.getSize(addButton).height,
    );
    expect(tester.takeException(), isNull);
  });

  group('不允许自动连续生成时', () {
    testWidgets('开始按钮写明只跑一条，并说明在哪里打开连跑', (tester) async {
      final execution = await pumpPanel(
        tester,
        autoContinue: false,
        state: const QueueExecutionState(),
      );

      expect(find.byKey(_hintKey), findsOneWidget);
      expect(find.text('开始队列'), findsNothing);

      await tester.tap(find.text('生成下一条'));
      expect(execution.calls, ['start']);
    });

    testWidgets('一条跑完后显示等待继续，点一次再跑一条', (tester) async {
      final execution = await pumpPanel(
        tester,
        autoContinue: false,
        state: QueueExecutionState(
          status: QueueExecutionStatus.paused,
          awaitingContinue: true,
          completedCount: 1,
          totalTasksInSession: 2,
          sessionStartTime: DateTime(2026),
        ),
      );

      expect(find.text('等待继续'), findsOneWidget);
      expect(find.text('已暂停'), findsNothing);
      expect(find.textContaining('预计'), findsNothing);

      await tester.tap(find.text('生成下一条'));
      expect(execution.calls, ['resume']);
    });

    testWidgets('用户自己暂停的仍显示已暂停', (tester) async {
      await pumpPanel(
        tester,
        autoContinue: false,
        state: const QueueExecutionState(status: QueueExecutionStatus.paused),
      );

      expect(find.text('已暂停'), findsOneWidget);
      expect(find.text('等待继续'), findsNothing);
    });
  });

  testWidgets('允许自动连续生成时保留连跑的文案与剩余时间', (tester) async {
    await pumpPanel(
      tester,
      autoContinue: true,
      state: QueueExecutionState(
        status: QueueExecutionStatus.paused,
        completedCount: 1,
        totalTasksInSession: 2,
        sessionStartTime: DateTime.now(),
      ),
    );

    expect(find.byKey(_hintKey), findsNothing);
    expect(find.text('继续队列'), findsOneWidget);
    expect(find.text('生成下一条'), findsNothing);
    expect(find.textContaining('预计'), findsOneWidget);
  });

  testWidgets('下一条在等生图间隔时显示还要等几秒', (tester) async {
    await pumpPanel(
      tester,
      autoContinue: true,
      cooldown: const GenerationCooldownState(remainingSeconds: 7),
      state: const QueueExecutionState(status: QueueExecutionStatus.ready),
    );

    expect(find.text('等待 7 秒'), findsOneWidget);
    expect(find.text('就绪'), findsNothing);
  });

  for (final locale in const ['zh', 'en', 'ja']) {
    for (final width in const [320.0, 460.0, 840.0, 1180.0, 1600.0]) {
      for (final textScale in const [1.0, 3.0]) {
        final scenario = '$locale ${width.toInt()} ${textScale}x';
        testWidgets('$scenario 下等待继续的面板完整，说明与按钮都看得到', (tester) async {
          await pumpPanel(
            tester,
            autoContinue: false,
            size: Size(width, 700),
            textScale: textScale,
            locale: Locale(locale),
            state: const QueueExecutionState(
              status: QueueExecutionStatus.paused,
              awaitingContinue: true,
              completedCount: 1,
              totalTasksInSession: 2,
            ),
          );
          expect(tester.takeException(), isNull, reason: scenario);

          final l10n = lookupAppLocalizations(Locale(locale));
          for (final target in [
            find.text(l10n.queue_awaitingContinue),
            find.text(l10n.queue_manualModeHint),
            find.text(l10n.queue_generateNext),
          ]) {
            await tester.ensureVisible(target);
            await tester.pump();
            final rect = tester.getRect(target);
            expect(rect.left, greaterThanOrEqualTo(0), reason: scenario);
            expect(rect.right, lessThanOrEqualTo(width), reason: scenario);
          }
          expect(
            find.text(l10n.queue_generateNext).hitTestable(),
            findsOneWidget,
            reason: scenario,
          );
        });
      }
    }
  }
}

void _doNothing() {}

class _FixedQueueExecution extends QueueExecutionNotifier {
  _FixedQueueExecution(this.initial);

  final QueueExecutionState initial;
  final calls = <String>[];

  @override
  QueueExecutionState build() => initial;

  @override
  Future<QueueStartResult> startQueue() async {
    calls.add('start');
    return QueueStartResult.started;
  }

  @override
  Future<void> resume() async => calls.add('resume');
}

class _FixedCooldown extends GenerationCooldownNotifier {
  _FixedCooldown(this.initial);

  final GenerationCooldownState initial;

  @override
  GenerationCooldownState build() => initial;
}

class _QueueWithTaskNotifier extends ReplicationQueueNotifier {
  @override
  ReplicationQueueState build() =>
      ReplicationQueueState(tasks: [ReplicationTask.create(prompt: 'test')]);
}
