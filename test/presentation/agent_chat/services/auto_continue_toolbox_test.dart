import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/services/anlas_calculator.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/queue/replication_task.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/presentation/agent_chat/services/generation_preparation_runtime.dart';
import 'package:nai_launcher/presentation/agent_chat/services/generation_toolbox.dart';
import 'package:nai_launcher/presentation/agent_chat/services/queue_toolbox.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/queue_execution_provider.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';

import '../../../helpers/memory_local_storage.dart';
import '../../../helpers/queue_execution_harness.dart';

const _pageParams = ImageParams(width: 832, height: 1216, steps: 28);

void main() {
  late ProviderContainer container;
  late _RecordingGeneration generation;
  late _FixedQueueExecution execution;

  void build({
    bool autoContinue = false,
    List<ReplicationTask> tasks = const [],
    QueueExecutionState queueState = const QueueExecutionState(),
    GenerationCooldownState? cooldown,
  }) {
    generation = _RecordingGeneration();
    execution = _FixedQueueExecution(queueState);
    container = ProviderContainer(
      overrides: <Override>[
        localStorageServiceProvider.overrideWithValue(MemoryLocalStorage()),
        autoContinueOverride(autoContinue),
        imageGenerationNotifierProvider.overrideWith(() => generation),
        generationParamsNotifierProvider.overrideWith(_PageParams.new),
        characterPromptNotifierProvider.overrideWith(
          () => TestCharacterPromptNotifier(const []),
        ),
        subscriptionNotifierProvider.overrideWith(_PaidSubscription.new),
        queueExecutionNotifierProvider.overrideWith(() => execution),
        replicationQueueNotifierProvider.overrideWith(
          () => _MemoryQueue(tasks),
        ),
        if (cooldown != null)
          generationCooldownProvider.overrideWith(
            () => _FixedCooldown(cooldown),
          ),
      ],
    );
    addTearDown(container.dispose);
  }

  Ref ref() => container.read(_refProvider);

  Future<Map<String, dynamic>> call(
    List<AgentTool> tools,
    String name,
    Map<String, dynamic> params, [
    AbortSignal? signal,
    AgentToolUpdateCallback? onUpdate,
  ]) async {
    final result = await tools
        .firstWhere((tool) => tool.name == name)
        .execute(name, params, signal, onUpdate);
    return jsonDecode(
          result.content.whereType<ToolResultTextContent>().single.text,
        )
        as Map<String, dynamic>;
  }

  Future<void> setAutoContinue(bool allowed) => container
      .read(generationAutoContinueAllowedProvider.notifier)
      .set(allowed);

  group('生成工具', () {
    List<AgentTool> tools() => GenerationToolbox(
      ref(),
      runtime: GenerationPreparationRuntime(),
    ).tools();

    test('不允许自动连续生成时，要多张在准备阶段就明确拒绝', () async {
      build();

      final rejected = await call(tools(), 'prepare_generation', const {
        'operation': 'generate',
        'prompt': '1girl',
        'count': 3,
      });
      expect(rejected['code'], 'auto_continue_disabled');
      expect(rejected['message'], contains('count 1'));

      final single = await call(tools(), 'prepare_generation', const {
        'operation': 'generate',
        'prompt': '1girl',
        'count': 1,
      });
      expect(single['ok'], isTrue);
    });

    test('准备多张之后设置被关掉，提交时同样拒绝且不发请求', () async {
      build(autoContinue: true);
      final toolbox = tools();
      final prepared = await call(toolbox, 'prepare_generation', const {
        'operation': 'generate',
        'prompt': '1girl',
        'count': 3,
      });
      expect(prepared['ok'], isTrue);

      await setAutoContinue(false);
      final submitted = await call(toolbox, 'submit_generation', {
        'preparation_id': prepared['preparation_id'],
        'confirmed': true,
      });

      expect(submitted['code'], 'auto_continue_disabled');
      expect(generation.submitted, isEmpty);
    });

    test('允许时多张照常提交', () async {
      build(autoContinue: true);
      final toolbox = tools();
      final prepared = await call(toolbox, 'prepare_generation', const {
        'operation': 'generate',
        'prompt': '1girl',
        'count': 3,
      });
      await call(toolbox, 'submit_generation', {
        'preparation_id': prepared['preparation_id'],
        'confirmed': true,
      });

      expect(generation.submitted.single.nSamples, 3);
    });

    test('一次入队多条仍可以，结果写明队列只跑一条就停', () async {
      build();
      final toolbox = tools();
      final prepared = await call(toolbox, 'prepare_generation', const {
        'operation': 'queue',
        'prompt': '1girl',
        'count': 3,
      });
      final queued = await call(toolbox, 'submit_generation', {
        'preparation_id': prepared['preparation_id'],
        'confirmed': true,
      });

      expect(
        container.read(replicationQueueNotifierProvider).tasks,
        hasLength(3),
      );
      expect(queued['execution_note'], contains('one task'));
    });

    test('等生图间隔时可以中止，不会再提交', () async {
      build(cooldown: const GenerationCooldownState(remainingSeconds: 90));
      final toolbox = tools();
      final prepared = await call(toolbox, 'prepare_generation', const {
        'operation': 'generate',
        'prompt': '1girl',
      });
      final abort = AbortController();
      final updates = <String>[];

      await expectLater(
        call(
          toolbox,
          'submit_generation',
          {'preparation_id': prepared['preparation_id'], 'confirmed': true},
          abort.signal,
          (update) {
            final text = update.content
                .whereType<ToolResultTextContent>()
                .map((content) => content.text)
                .join();
            updates.add(text);
            if (text.contains('90s')) abort.abort();
          },
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Operation aborted',
          ),
        ),
      );

      expect(
        updates,
        contains(contains('Waiting for the generation interval')),
      );
      expect(generation.submitted, isEmpty);
    });

    test('状态写明请求还在等间隔、队列在等用户继续', () async {
      build(
        cooldown: const GenerationCooldownState(
          remainingSeconds: 12,
          isHoldingRequest: true,
        ),
        queueState: const QueueExecutionState(
          status: QueueExecutionStatus.paused,
          awaitingContinue: true,
        ),
      );

      final status = await call(tools(), 'get_generation_status', const {});

      expect(status['generation']['waiting_for_interval_seconds'], 12);
      expect(status['queue']['awaiting_user_continue'], isTrue);
    });
  });

  group('队列工具', () {
    final tasks = [
      for (final prompt in ['first', 'second', 'third'])
        ReplicationTask.create(prompt: prompt),
    ];
    final singlePrice = AnlasCalculator.calculate(_pageParams);

    List<AgentTool> tools() =>
        QueueToolbox(ref(), QueueControlRuntime()).tools();

    test('不允许自动连续生成时只为这次会跑的一条估价', () async {
      build(tasks: tasks);

      final prepared = await call(
        tools(),
        'prepare_generation_queue_execution',
        const {'action': 'start'},
      );

      expect(singlePrice, greaterThan(0));
      expect(prepared['estimated_anlas'], singlePrice);
      expect(prepared['task_count'], 1);
      expect(prepared['pending_count'], 3);
      expect(prepared['execution_note'], contains('one task'));
    });

    test('允许时按整条队列估价', () async {
      build(autoContinue: true, tasks: tasks);

      final prepared = await call(
        tools(),
        'prepare_generation_queue_execution',
        const {'action': 'start'},
      );

      expect(prepared['estimated_anlas'], singlePrice * 3);
      expect(prepared['task_count'], 3);
      expect(prepared, isNot(contains('execution_note')));
    });

    test('估价后切换了设置，原来的准备作废', () async {
      build(tasks: tasks);
      final toolbox = tools();
      final prepared = await call(
        toolbox,
        'prepare_generation_queue_execution',
        const {'action': 'start'},
      );

      await setAutoContinue(true);
      final started = await call(toolbox, 'start_generation_queue', {
        'queue_preparation_id': prepared['queue_preparation_id'],
        'confirmed': true,
      });

      expect(started['code'], 'queue_changed');
      expect(execution.startCalls, 0);
    });

    test('对等待继续的队列调用开始会被告知要用继续', () async {
      build(
        tasks: tasks,
        queueState: const QueueExecutionState(
          status: QueueExecutionStatus.paused,
          awaitingContinue: true,
        ),
      );
      final toolbox = tools();
      final prepared = await call(
        toolbox,
        'prepare_generation_queue_execution',
        const {'action': 'start'},
      );

      final started = await call(toolbox, 'start_generation_queue', {
        'queue_preparation_id': prepared['queue_preparation_id'],
        'confirmed': true,
      });

      expect(started['code'], 'queue_paused');
    });
  });
}

final _refProvider = Provider<Ref>((ref) => ref);

class _PageParams extends GenerationParamsNotifier {
  @override
  ImageParams build() => _pageParams;
}

// 非 Opus 档，单张价格非零，估价差异不会被免费额度抹平
class _PaidSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() =>
      const SubscriptionState.loaded(UserSubscription(tier: 1, active: true));
}

class _FixedCooldown extends GenerationCooldownNotifier {
  _FixedCooldown(this.initial);

  final GenerationCooldownState initial;

  @override
  GenerationCooldownState build() => initial;

  @override
  bool canStartGeneration() => !state.isActive;
}

class _FixedQueueExecution extends QueueExecutionNotifier {
  _FixedQueueExecution(this.initial);

  final QueueExecutionState initial;
  int startCalls = 0;

  @override
  QueueExecutionState build() => initial;

  @override
  Future<QueueStartResult> startQueue() async {
    startCalls++;
    return state.isPaused ? QueueStartResult.paused : QueueStartResult.started;
  }
}

class _MemoryQueue extends ReplicationQueueNotifier {
  _MemoryQueue(this.initial);

  final List<ReplicationTask> initial;

  @override
  ReplicationQueueState build() => ReplicationQueueState(tasks: initial);

  @override
  Future<EnqueueResult> addAll(List<ReplicationTask> tasks) async {
    state = state.copyWith(tasks: [...state.tasks, ...tasks]);
    return EnqueueResult.saved([for (final task in tasks) task.id]);
  }
}

class _RecordingGeneration extends ImageGenerationNotifier {
  final submitted = <ImageParams>[];

  @override
  ImageGenerationState build() => const ImageGenerationState();

  @override
  Future<GenerationOutcome> generate(
    ImageParams params, {
    int? batchSizeOverride,
    bool preserveCharacterSnapshot = false,
    GenerationFocusedSnapshot? focusedOverride,
    bool bypassRandomPrompt = false,
  }) async {
    submitted.add(params);
    return const GenerationRunFailed('API_ERROR_500');
  }
}
