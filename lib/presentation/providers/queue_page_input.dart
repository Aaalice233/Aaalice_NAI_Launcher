import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/character/character_prompt.dart';
import '../../data/models/queue/replication_task.dart';
import 'character_prompt_provider.dart';
import 'generation/generation_params_notifier.dart';

typedef _PageInput = ({
  String prompt,
  String negativePrompt,
  CharacterPromptConfig characters,
});

/// 队列把任务填进生成页的提示词与角色，停下后还给用户。
///
/// 队列执行期间编辑框不跟随参数变化，不还回去的话，用户接着手动生成时
/// 看到的是自己的提示词，发出去的却是队列任务的。
class QueuePageInput {
  QueuePageInput(this._ref);

  final Ref _ref;
  ({_PageInput own, _PageInput filled})? _loan;

  void fill(ReplicationTask task) {
    final own = _ownInput(_read());
    final negativePrompt = task.applyNegativePrompt
        ? task.negativePrompt
        : own.negativePrompt;
    _writePrompts(task.prompt, negativePrompt);
    _fillCharacters(task, own.characters);
    _loan = (
      own: own,
      filled: (
        prompt: task.prompt,
        negativePrompt: negativePrompt,
        characters: _ref.read(characterPromptNotifierProvider),
      ),
    );
  }

  void restore() {
    if (_loan == null) return;
    final own = _ownInput(_read());
    _loan = null;
    _writePrompts(own.prompt, own.negativePrompt);
    _writeCharacters(own.characters);
  }

  _PageInput _read() {
    final params = _ref.read(generationParamsNotifierProvider);
    return (
      prompt: params.prompt,
      negativePrompt: params.negativePrompt,
      characters: _ref.read(characterPromptNotifierProvider),
    );
  }

  /// 执行期间被用户改过的部分以用户改后的为准。
  _PageInput _ownInput(_PageInput current) {
    final loan = _loan;
    if (loan == null) return current;
    final (:own, :filled) = loan;
    return (
      prompt: current.prompt == filled.prompt ? own.prompt : current.prompt,
      negativePrompt: current.negativePrompt == filled.negativePrompt
          ? own.negativePrompt
          : current.negativePrompt,
      characters: current.characters == filled.characters
          ? own.characters
          : current.characters,
    );
  }

  void _writePrompts(String prompt, String negativePrompt) {
    _ref.read(generationParamsNotifierProvider.notifier)
      ..updatePrompt(prompt)
      ..updateNegativePrompt(negativePrompt);
  }

  void _fillCharacters(ReplicationTask task, CharacterPromptConfig own) {
    final characterPrompts = task.characterPrompts;
    if (characterPrompts == null) {
      _writeCharacters(own);
      return;
    }
    _ref.read(characterPromptNotifierProvider.notifier)
      ..replaceAll([
        for (var index = 0; index < characterPrompts.length; index++)
          characterPrompts[index].toCharacterPrompt(
            id: '${task.id}-character-$index',
            index: index,
          ),
      ])
      ..setGlobalAiChoice(
        !characterPrompts.any(
          (character) =>
              character.positionX != null && character.positionY != null,
        ),
      );
  }

  void _writeCharacters(CharacterPromptConfig characters) {
    if (_ref.read(characterPromptNotifierProvider) == characters) return;
    // 先切选位方式再换角色，否则会按队列任务的手动布局给用户的角色补坐标
    _ref.read(characterPromptNotifierProvider.notifier)
      ..setGlobalAiChoice(characters.globalAiChoice)
      ..replaceAll(characters.characters);
  }
}
