import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/models/queue/replication_task.dart';
import 'package:nai_launcher/data/repositories/character_prompt_repository.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/queue_page_input.dart';

import '../../helpers/queue_execution_harness.dart';

const _ownCharacters = CharacterPromptConfig(
  characters: [
    CharacterPrompt(id: 'own-1', name: 'Own 1', prompt: '1girl, red hair'),
    CharacterPrompt(id: 'own-2', name: 'Own 2', prompt: '1boy, black hair'),
  ],
);

void main() {
  group('借用生成页的提示词与角色', () {
    late ProviderContainer container;
    late QueuePageInput pageInput;

    setUp(() {
      container = ProviderContainer(
        overrides: [
          generationParamsNotifierProvider.overrideWith(
            QueueTestGenerationParamsNotifier.new,
          ),
          characterPromptRepositoryProvider.overrideWithValue(
            _MemoryCharacterRepository(_ownCharacters),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(generationParamsNotifierProvider.notifier)
        ..updatePrompt('own prompt')
        ..updateNegativePrompt('own negative');
      pageInput = QueuePageInput(container.read(_refProvider));
    });

    String prompt() => container.read(generationParamsNotifierProvider).prompt;
    String negativePrompt() =>
        container.read(generationParamsNotifierProvider).negativePrompt;
    CharacterPromptConfig characters() =>
        container.read(characterPromptNotifierProvider);

    ReplicationTask fullTask(String name) => ReplicationTask.create(
      prompt: '$name prompt',
      negativePrompt: '$name negative',
      applyNegativePrompt: true,
      characterPrompts: [
        ReplicationCharacterPromptSnapshot(
          prompt: '$name character',
          positionX: 0.8,
          positionY: 0.2,
        ),
      ],
    );

    test('归还后与借出前完全一致，手动选位的任务也不会给角色补坐标', () {
      pageInput.fill(fullTask('first'));
      expect(prompt(), 'first prompt');
      expect(negativePrompt(), 'first negative');
      expect(characters().characters.single.prompt, 'first character');
      expect(characters().globalAiChoice, isFalse);

      pageInput.fill(fullTask('second'));
      pageInput.restore();

      expect(prompt(), 'own prompt');
      expect(negativePrompt(), 'own negative');
      expect(characters(), _ownCharacters);
    });

    test('没带负向提示词和角色的任务用用户的，不沿用上一条任务的', () {
      pageInput
        ..fill(fullTask('first'))
        ..fill(ReplicationTask.create(prompt: 'second prompt'));

      expect(prompt(), 'second prompt');
      expect(negativePrompt(), 'own negative');
      expect(characters(), _ownCharacters);
    });

    test('执行期间用户改过的部分归还时保留', () {
      pageInput.fill(fullTask('first'));
      container
          .read(generationParamsNotifierProvider.notifier)
          .updateNegativePrompt('edited negative');

      pageInput.fill(fullTask('second'));
      container
          .read(generationParamsNotifierProvider.notifier)
          .updatePrompt('edited prompt');
      pageInput.restore();

      expect(prompt(), 'edited prompt');
      expect(negativePrompt(), 'edited negative');
      expect(characters(), _ownCharacters);
    });

    test('没有借出时归还什么都不动', () {
      pageInput.restore();
      expect(prompt(), 'own prompt');

      pageInput
        ..fill(fullTask('first'))
        ..restore();
      container
          .read(generationParamsNotifierProvider.notifier)
          .updatePrompt('typed later');
      pageInput.restore();

      expect(prompt(), 'typed later');
    });
  });

  group('队列停下后把页面还给用户', () {
    String pagePrompt(QueueRun run) =>
        run.container.read(generationParamsNotifierProvider).prompt;

    void drive(
      List<String> prompts,
      void Function(QueueRun run) body, {
      bool autoContinue = false,
    }) => driveQueueRun((async) {
      final run = QueueRun(
        async,
        prompts: prompts,
        autoStart: false,
        autoContinue: autoContinue,
      );
      run.container
          .read(generationParamsNotifierProvider.notifier)
          .updatePrompt('own prompt');
      run.execution.startQueue();
      run.flush();
      expect(pagePrompt(run), prompts.first);
      return run;
    }, body);

    test('一条跑完等待继续时', () {
      drive(['first', 'second'], (run) {
        run.completeAndSettle(0);
        expect(pagePrompt(run), 'own prompt');

        run.execution.resume();
        run.flush();
        expect(pagePrompt(run), 'second');
      });
    });

    test('自动跑完全部时，中途不归还', () {
      drive(['first', 'second'], autoContinue: true, (run) {
        run.completeAndSettle(0);
        expect(pagePrompt(run), 'second');

        run.completeAndSettle(1);
        expect(run.state.isCompleted, isTrue);
        expect(pagePrompt(run), 'own prompt');
      });
    });

    test('请求还在跑时停止，等它结束才归还', () {
      drive(['first', 'second'], (run) {
        run.execution.stopExecution();
        run.flush();
        expect(run.state.isIdle, isTrue);
        expect(pagePrompt(run), 'first');

        run.completeAndSettle(0);
        expect(pagePrompt(run), 'own prompt');
      });
    });

    test('用户取消生成时', () {
      drive(['first', 'second'], (run) {
        run.generation.cancel();
        run.generation.settle(0);
        run.flush();

        expect(run.state.isIdle, isTrue);
        expect(pagePrompt(run), 'own prompt');
      });
    });
  });
}

final _refProvider = Provider<Ref>((ref) => ref);

class _MemoryCharacterRepository extends CharacterPromptRepository {
  _MemoryCharacterRepository(this._config);

  final CharacterPromptConfig _config;

  @override
  CharacterPromptConfig load() => _config;

  @override
  Future<bool> save(CharacterPromptConfig config) async => true;
}
