import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/utils/alias_parser.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/character_prompt_block_parser.dart';
import '../../core/utils/last_result_memo.dart';
import '../../core/utils/prompt_edit_document.dart';
import '../../core/utils/tag_normalizer.dart';
import '../../data/models/fixed_tag/fixed_tag_entry.dart';
import '../../data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'tag_library_page_provider.dart';
import '../../data/models/tag_library/tag_library_entry.dart';

part 'alias_resolver_service.g.dart';

typedef _EntryIndex = ({
  Map<String, TagLibraryEntry> byId,
  Map<String, TagLibraryEntry> byName,
});

/// 别名解析服务
///
/// 负责将别名引用解析为实际的提示词内容
/// 依赖 TagLibraryPageNotifier 获取词库数据
@Riverpod(keepAlive: true)
class AliasResolverService extends _$AliasResolverService {
  @override
  void build() {
    // 初始化时不需要特殊操作
  }

  /// 获取所有词库条目
  List<TagLibraryEntry> get _entries {
    return ref.read(tagLibraryPageNotifierProvider).entries;
  }

  // 识别固定词时会连续查几百次，词库上万条时逐条扫描会卡住界面。
  final _indexMemo = LastResultMemo<List<TagLibraryEntry>, _EntryIndex>();

  _EntryIndex get _index => _indexMemo.resolve(_entries, _buildIndex);

  static _EntryIndex _buildIndex(List<TagLibraryEntry> entries) {
    final byId = <String, TagLibraryEntry>{};
    final byName = <String, TagLibraryEntry>{};
    for (final entry in entries) {
      byId.putIfAbsent(entry.id, () => entry);
      byName.putIfAbsent(_nameKey(entry.name), () => entry);
    }
    return (byId: byId, byName: byName);
  }

  /// 别名语法会去掉名称首尾的空格，查找时要同样处理
  static String _nameKey(String name) => name.trim().toLowerCase();

  /// 解析文本中的所有别名引用
  ///
  /// [text] 包含别名的原始文本
  /// 返回解析后的文本（别名被替换为实际内容）
  String resolveAliases(String text) => _expand(text, onMissing: _warnMissing);

  /// 固定词的生效内容，用于拼接和计数
  ///
  /// 正向固定词只取词库条目的正面部分，固定词自己写的 `negative(...)` 保持原样。
  String expandFixedTag(FixedTagEntry fixedTag) =>
      _expandFixedTag(fixedTag, onMissing: _warnMissing);

  /// 识别或记录固定词时使用的生效内容，内容解析不了时按原文处理
  String expandFixedTagOrOriginal(FixedTagEntry fixedTag) {
    try {
      return _expandFixedTag(fixedTag);
    } on FormatException {
      return fixedTag.content;
    }
  }

  String _expandFixedTag(
    FixedTagEntry fixedTag, {
    void Function(AliasReference reference)? onMissing,
  }) => _expand(
    fixedTag.content,
    owner: fixedTag,
    positiveOnly: fixedTag.promptType == FixedTagPromptType.positive,
    onMissing: onMissing,
  );

  String _expand(
    String text, {
    FixedTagEntry? owner,
    bool positiveOnly = false,
    void Function(AliasReference reference)? onMissing,
  }) {
    final source = PromptEditDocument.effectiveText(text);
    var result = source;
    // 从后往前替换，避免位置偏移
    for (final reference in AliasParser.parseExpandable(source).reversed) {
      final content = _resolveReference(reference, owner);
      if (content == null) {
        onMissing?.call(reference);
        continue;
      }
      final activeContent = PromptEditDocument.effectiveText(content);
      final replacement = positiveOnly
          ? CharacterPromptBlockParser.parse(activeContent).positivePrompt
          : activeContent;
      result = replacement.trim().isEmpty
          ? CharacterPromptBlockParser.removeSegment(
              result,
              reference.start,
              reference.end,
            )
          : result.replaceRange(reference.start, reference.end, replacement);
    }
    return result;
  }

  void _warnMissing(AliasReference reference) =>
      AppLogger.w('别名未找到: ${reference.rawText}，请检查词库中是否存在该条目', 'AliasResolver');

  /// 获取别名的详细信息（用于悬停浮窗）
  ///
  /// 返回词库条目，若别名无效则返回 null
  TagLibraryEntry? getAliasEntry(AliasReference reference) {
    if (reference.type != AliasReferenceType.simple) {
      return null;
    }

    final entryName = reference.primaryName;
    return findEntryByName(entryName);
  }

  /// 根据名称查找词库条目（不区分大小写），重名时取词库里的第一条
  TagLibraryEntry? findEntryByName(String name) {
    final key = _nameKey(name);
    return key.isEmpty ? null : _index.byName[key];
  }

  /// 检查别名是否有效（对应的词库条目存在）
  bool isAliasValid(AliasReference reference) {
    return getAliasEntry(reference) != null;
  }

  /// 检查名称对应的词库条目是否存在
  bool isEntryNameValid(String name) {
    return findEntryByName(name) != null;
  }

  /// 搜索词库条目（用于智能补全）
  ///
  /// [query] 搜索关键词
  /// [limit] 最大返回数量
  List<TagLibraryEntry> searchEntries(String query, {int limit = 15}) {
    final entries = _entries;

    if (query.isEmpty) {
      // 返回最近使用的条目
      final sorted = entries.toList()
        ..sort((a, b) {
          // 先按收藏排序
          if (a.isFavorite != b.isFavorite) {
            return a.isFavorite ? -1 : 1;
          }
          // 再按使用次数排序
          return b.useCount.compareTo(a.useCount);
        });
      return sorted.take(limit).toList();
    }

    final foldedQuery = TagNormalizer.foldSearchText(query);

    // 搜索名称匹配的条目
    final matches = <(TagLibraryEntry, int)>[];
    for (final entry in entries) {
      final foldedName = TagNormalizer.foldSearchText(entry.name);

      // 计算匹配分数
      int score = 0;

      // 完全匹配
      if (foldedName == foldedQuery) {
        score = 100;
      }
      // 前缀匹配
      else if (foldedName.startsWith(foldedQuery)) {
        score = 80;
      }
      // 包含匹配
      else if (foldedName.contains(foldedQuery)) {
        score = 60;
      }
      // 内容匹配
      else if (TagNormalizer.foldSearchText(
        entry.content,
      ).contains(foldedQuery)) {
        score = 40;
      }
      // 标签匹配
      else {
        for (final tag in entry.tags) {
          if (TagNormalizer.foldSearchText(tag).contains(foldedQuery)) {
            score = 30;
            break;
          }
        }
      }

      if (score > 0) {
        // 收藏条目加分
        if (entry.isFavorite) score += 10;
        matches.add((entry, score));
      }
    }

    // 按分数排序
    matches.sort((a, b) => b.$2.compareTo(a.$2));

    return matches.take(limit).map((m) => m.$1).toList();
  }

  /// 记录词库条目使用（当别名被解析时调用）
  Future<void> recordEntryUsage(String entryName) async {
    final entry = findEntryByName(entryName);
    if (entry != null) {
      final notifier = ref.read(tagLibraryPageNotifierProvider.notifier);
      await notifier.recordUsage(entry.id);
    }
  }

  /// 解析单个引用，[owner] 是引用所在的固定词
  String? _resolveReference(AliasReference ref, FixedTagEntry? owner) {
    switch (ref.type) {
      case AliasReferenceType.simple:
        return _findReferencedEntry(ref.primaryName, owner)?.content;
      case AliasReferenceType.random:
        // 预留：随机选择一个词库
        return _resolveRandomReference(ref.entryNames);
      case AliasReferenceType.weighted:
        // 预留：按权重随机选择
        return _resolveWeightedReference(ref.entryNames, ref.weights);
    }
  }

  /// 重名时优先取固定词自己的来源条目；来源条目单独改名后，与固定词同名的
  /// 别名仍指向它
  TagLibraryEntry? _findReferencedEntry(String name, FixedTagEntry? owner) {
    final sourceEntryId = owner?.sourceEntryId;
    if (sourceEntryId == null) return findEntryByName(name);

    final source = _index.byId[sourceEntryId];
    final key = _nameKey(name);
    if (source != null && _nameKey(source.name) == key) return source;
    return findEntryByName(name) ??
        (_nameKey(owner!.name) == key ? source : null);
  }

  /// 解析随机引用（预留）
  String? _resolveRandomReference(List<String> entryNames) {
    // 随机选择一个有效的词库
    final validEntries = <TagLibraryEntry>[];
    for (final name in entryNames) {
      final entry = findEntryByName(name);
      if (entry != null) {
        validEntries.add(entry);
      }
    }

    if (validEntries.isEmpty) return null;

    // 随机选择
    final random = DateTime.now().microsecondsSinceEpoch % validEntries.length;
    return validEntries[random].content;
  }

  /// 解析带权重的随机引用（预留）
  String? _resolveWeightedReference(
    List<String> entryNames,
    Map<String, double>? weights,
  ) {
    if (weights == null || weights.isEmpty) {
      return _resolveRandomReference(entryNames);
    }

    // 收集有效条目和权重
    final validEntries = <(TagLibraryEntry, double)>[];
    double totalWeight = 0;

    for (final name in entryNames) {
      final entry = findEntryByName(name);
      if (entry != null) {
        final weight = weights[name] ?? 1.0;
        validEntries.add((entry, weight));
        totalWeight += weight;
      }
    }

    if (validEntries.isEmpty || totalWeight <= 0) return null;

    // 按权重随机选择
    final randomValue =
        (DateTime.now().microsecondsSinceEpoch % 10000) / 10000 * totalWeight;
    double cumulative = 0;

    for (final (entry, weight) in validEntries) {
      cumulative += weight;
      if (randomValue < cumulative) {
        return entry.content;
      }
    }

    // 兜底返回最后一个
    return validEntries.last.$1.content;
  }
}
