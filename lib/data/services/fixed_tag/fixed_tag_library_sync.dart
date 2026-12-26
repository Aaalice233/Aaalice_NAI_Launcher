import '../../../core/utils/alias_parser.dart';
import '../../../core/utils/character_prompt_block_parser.dart';
import '../../models/fixed_tag/fixed_tag_entry.dart';
import '../../models/fixed_tag/fixed_tag_prompt_type.dart';
import '../../models/tag_library/tag_library_entry.dart';

/// 固定词与来源词库条目之间的双向同步规则
abstract final class FixedTagLibrarySync {
  /// 一次固定词编辑在两侧的结果
  ///
  /// 词库条目只接收本次改过的字段；固定词改名后，内容里指向来源条目的别名
  /// 跟着换成新名称。
  static ({FixedTagEntry fixedTag, TagLibraryEntry source}) applyFixedTagEdit({
    required FixedTagEntry previous,
    required FixedTagEntry updated,
    required TagLibraryEntry source,
  }) {
    final renamed = updated.name != previous.name;
    final updatedSource = source.copyWith(
      name: renamed ? updated.name : source.name,
      content: _sourceContent(previous, updated, source),
      categoryId: updated.categoryId != previous.categoryId
          ? updated.categoryId
          : source.categoryId,
    );
    return (
      fixedTag: renamed
          ? _retargetAlias(updated, {source.name, previous.name}, updatedSource)
          : updated,
      source: updatedSource,
    );
  }

  /// 词库条目更新后，关联固定词应有的名称、内容、分类和关联
  ///
  /// 固定词用别名引用来源条目时保留原有写法，只让别名跟随改名；否则取条目内容。
  static FixedTagEntry applySourceEdit({
    required FixedTagEntry fixedTag,
    required TagLibraryEntry updated,
    TagLibraryEntry? previous,
  }) {
    // 新名称可能恰好是固定词里引用的另一个条目，知道旧名称时不拿它来认别名。
    final names = {fixedTag.name, previous?.name ?? updated.name};
    final synced = _aliasesSource(fixedTag, previous, names)
        ? _retargetAlias(fixedTag, names, updated)
        : fixedTag.copyWith(content: updated.content);
    return synced.copyWith(
      name: updated.name,
      categoryId: updated.categoryId,
      sourceEntryId: updated.id,
    );
  }

  /// 来源条目因另一条固定词改名后，让指向它的别名跟着换名，其余不动
  static FixedTagEntry followSourceRename({
    required FixedTagEntry fixedTag,
    required TagLibraryEntry previous,
    required TagLibraryEntry updated,
  }) {
    final names = {previous.name};
    return _aliasesSource(fixedTag, previous, names)
        ? _retargetAlias(fixedTag, names, updated)
        : fixedTag;
  }

  /// 固定词是否用别名引用来源条目；内容与条目相同的是照抄，不是引用
  static bool _aliasesSource(
    FixedTagEntry fixedTag,
    TagLibraryEntry? source,
    Set<String> names,
  ) =>
      fixedTag.content.trim() != source?.content.trim() &&
      AliasParser.refersTo(fixedTag.content, names);

  static String _sourceContent(
    FixedTagEntry previous,
    FixedTagEntry updated,
    TagLibraryEntry source,
  ) {
    if (updated.content == previous.content) return source.content;

    if (_pointsToSource(previous, updated, source)) return source.content;

    final block = CharacterPromptBlockParser.parse(source.content);
    final fixedTagHadBlock = CharacterPromptBlockParser.parse(
      previous.content,
    ).hasNegativeBlock;
    if (!block.hasNegativeBlock || fixedTagHadBlock) return updated.content;
    return CharacterPromptBlockParser.compose(
      positivePrompt: updated.content,
      negativePrompt: block.negativePrompt,
    );
  }

  /// 编辑后的内容是否用别名指向来源条目，这样的内容写进词库会顶掉原文
  ///
  /// 照抄条目的固定词里，原文本来就有的同名片段不算。
  static bool _pointsToSource(
    FixedTagEntry previous,
    FixedTagEntry updated,
    TagLibraryEntry source,
  ) {
    final names = {source.name, previous.name};
    final wasAlias =
        AliasParser.refersTo(previous.content, names) &&
        !AliasParser.refersTo(source.content, names);
    return {...names, updated.name}.any(
      (name) =>
          AliasParser.refersTo(updated.content, {name}) &&
          (wasAlias || !AliasParser.refersTo(source.content, {name})),
    );
  }

  /// 把指向 [names] 的别名改指 [target]；新名称写不成别名时换成条目原文
  static FixedTagEntry _retargetAlias(
    FixedTagEntry fixedTag,
    Set<String> names,
    TagLibraryEntry target,
  ) {
    final renamed = AliasParser.replaceReferences(
      fixedTag.content,
      names,
      '<${target.name.trim()}>',
    );
    if (AliasParser.refersTo(renamed, {target.name})) {
      return fixedTag.copyWith(content: renamed);
    }
    return fixedTag.copyWith(
      content: AliasParser.replaceReferences(
        fixedTag.content,
        names,
        fixedTag.promptType == FixedTagPromptType.positive
            ? CharacterPromptBlockParser.parse(target.content).positivePrompt
            : target.content,
      ),
    );
  }
}
