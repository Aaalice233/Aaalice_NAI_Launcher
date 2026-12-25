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
    final names = {fixedTag.name, updated.name, ?previous?.name};
    final mirrorsSource = fixedTag.content.trim() == previous?.content.trim();
    final synced =
        mirrorsSource || !AliasParser.refersTo(fixedTag.content, names)
        ? fixedTag.copyWith(content: updated.content)
        : _retargetAlias(fixedTag, names, updated);
    return synced.copyWith(
      name: updated.name,
      categoryId: updated.categoryId,
      sourceEntryId: updated.id,
    );
  }

  static String _sourceContent(
    FixedTagEntry previous,
    FixedTagEntry updated,
    TagLibraryEntry source,
  ) {
    if (updated.content == previous.content) return source.content;

    // 指向条目自己的别名写进词库会顶掉原文；原文本来就含同名片段时照常同步。
    final names = {source.name, previous.name, updated.name};
    if (AliasParser.refersTo(updated.content, names) &&
        !AliasParser.refersTo(source.content, names)) {
      return source.content;
    }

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

  /// 把指向 [names] 的别名改指 [target]；新名称写不成别名时换成条目原文
  static FixedTagEntry _retargetAlias(
    FixedTagEntry fixedTag,
    Set<String> names,
    TagLibraryEntry target,
  ) {
    final renamed = AliasParser.replaceReferences(
      fixedTag.content,
      names,
      '<${target.name}>',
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
