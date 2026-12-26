import '../../core/constants/api_constants.dart';
import '../../core/utils/nai_prompt_parser.dart';
import '../../data/models/fixed_tag/fixed_tag_entry.dart';
import '../../data/models/gallery/fixed_tag_usage_projection.dart';
import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/models/gallery/nai_metadata_prompt_projection.dart';

typedef _Candidate = ({FixedTagEntry entry, List<String> tags});

/// [text] 是固定词在图中的原文。
typedef _Match = ({FixedTagEntry entry, String text});

NaiImageMetadata matchMetadataFixedTags({
  required NaiImageMetadata metadata,
  required Iterable<FixedTagEntry> positiveEntries,
  required Iterable<FixedTagEntry> negativeEntries,
}) {
  if (metadata.hasExplicitFixedTagMetadata ||
      metadata.fixedPrefixTags.isNotEmpty ||
      metadata.fixedSuffixTags.isNotEmpty ||
      metadata.fixedNegativePrefixTags.isNotEmpty ||
      metadata.fixedNegativeSuffixTags.isNotEmpty) {
    return projectFixedTagUsageSnapshot(metadata);
  }
  return inferMetadataFixedTags(
    metadata: metadata,
    positiveEntries: positiveEntries,
    negativeEntries: negativeEntries,
  ).metadata;
}

/// 从没有固定词记录的图片里反推固定词。
///
/// `entries` 是认出的条目，依次为正向前缀、正向后缀、负向前缀、负向后缀。
({NaiImageMetadata metadata, List<FixedTagEntry> entries})
inferMetadataFixedTags({
  required NaiImageMetadata metadata,
  required Iterable<FixedTagEntry> positiveEntries,
  required Iterable<FixedTagEntry> negativeEntries,
}) {
  final positive = _inferMatches(
    metadata.prompt,
    positiveEntries,
    trailingBlockers: [
      metadata.qualityTags.expand(_extractTags).map(_normalizeTag).toList(),
      if (metadata.hasRecordedTransparentBackgroundTag)
        [_normalizeTag(QualityTags.transparentBackgroundTag)],
    ],
  );
  final negative = _inferMatches(
    metadata.negativePresetSplit.body,
    negativeEntries,
    trailingBlockers: const [],
  );
  List<String> textsOf(List<_Match> matches) => [
    for (final match in matches) match.text,
  ];

  return (
    metadata: metadata.copyWith(
      fixedPrefixTags: textsOf(positive.prefix),
      fixedSuffixTags: textsOf(positive.suffix),
      fixedNegativePrefixTags: textsOf(negative.prefix),
      fixedNegativeSuffixTags: textsOf(negative.suffix),
    ),
    entries: [
      for (final match in [
        ...positive.prefix,
        ...positive.suffix,
        ...negative.prefix,
        ...negative.suffix,
      ])
        match.entry,
    ],
  );
}

/// 后缀匹配的起点：让开 prompt 尾部那些不属于固定词的区块。
///
/// [blockers] 按"从尾往前"的顺序给出（质量词在外、透明背景标记在内）。
///
/// 某项对不上就跳过继续试下一项：自定义质量词模式下质量词列表为空，
/// 停在第一项会让透明背景标记也让不开。
int _initialSuffixCursor(
  List<String> normalizedPrompt,
  List<List<String>> blockers,
) {
  var cursor = normalizedPrompt.length;
  for (final blocker in blockers) {
    if (blocker.isEmpty) continue;
    final start = cursor - blocker.length;
    if (_matchesAt(normalizedPrompt, blocker, start)) cursor = start;
  }
  return cursor;
}

({List<_Match> prefix, List<_Match> suffix}) _inferMatches(
  String prompt,
  Iterable<FixedTagEntry> entries, {
  required List<List<String>> trailingBlockers,
}) {
  final promptTags = _extractTags(prompt);
  final normalizedPrompt = promptTags.map(_normalizeTag).toList();
  final candidates = entries.expand(_candidatesOf).toList();
  var prefixCursor = 0;
  var suffixCursor = _initialSuffixCursor(normalizedPrompt, trailingBlockers);
  final usedEntryIds = <String>{};
  final prefix = <_Match>[];
  final suffix = <_Match>[];

  while (prefixCursor < suffixCursor) {
    final match = _bestBoundaryMatch(
      promptTags,
      normalizedPrompt,
      candidates,
      cursor: prefixCursor,
      limit: suffixCursor,
      prefix: true,
      usedEntryIds: usedEntryIds,
    );
    if (match == null) break;
    final end = prefixCursor + match.tags.length;
    prefix.add((
      entry: match.entry,
      text: promptTags.sublist(prefixCursor, end).join(', '),
    ));
    prefixCursor = end;
    usedEntryIds.add(match.entry.id);
  }

  while (suffixCursor > prefixCursor) {
    final match = _bestBoundaryMatch(
      promptTags,
      normalizedPrompt,
      candidates,
      cursor: suffixCursor,
      limit: prefixCursor,
      prefix: false,
      usedEntryIds: usedEntryIds,
    );
    if (match == null) break;
    final start = suffixCursor - match.tags.length;
    suffix.insert(0, (
      entry: match.entry,
      text: promptTags.sublist(start, suffixCursor).join(', '),
    ));
    suffixCursor = start;
    usedEntryIds.add(match.entry.id);
  }

  return (prefix: prefix, suffix: suffix);
}

/// 权重为 1 时内容逐段铺开，否则整体包成一段。图中是哪种取决于生成时的权重，
/// 之后可能改过，两种都要认。
List<_Candidate> _candidatesOf(FixedTagEntry entry) {
  final tags = _extractTags(entry.content).map(_normalizeTag).toList();
  if (tags.isEmpty) return const [];
  return [
    (entry: entry, tags: tags),
    (entry: entry, tags: [_normalizeTag('{${entry.content}}')]),
  ];
}

int _matchedBoundaryLength(
  List<String> promptTags,
  List<String> entries, {
  required bool fromStart,
}) {
  final expected = entries
      .expand(_extractTags)
      .map(_normalizeTag)
      .where((tag) => tag.isNotEmpty)
      .toList();
  if (expected.isEmpty || expected.length > promptTags.length) return 0;
  final start = fromStart ? 0 : promptTags.length - expected.length;
  return _matchesAt(promptTags, expected, start) ? expected.length : 0;
}

_Candidate? _bestBoundaryMatch(
  List<String> promptTags,
  List<String> normalizedPrompt,
  List<_Candidate> candidates, {
  required int cursor,
  required int limit,
  required bool prefix,
  required Set<String> usedEntryIds,
}) {
  int startOf(_Candidate candidate) =>
      prefix ? cursor : cursor - candidate.tags.length;

  final matches = candidates.where((candidate) {
    if (candidate.entry.isPrefix != prefix ||
        usedEntryIds.contains(candidate.entry.id)) {
      return false;
    }
    final start = startOf(candidate);
    final end = start + candidate.tags.length;
    if (start < (prefix ? 0 : limit) ||
        end > (prefix ? limit : normalizedPrompt.length)) {
      return false;
    }
    return _matchesAt(normalizedPrompt, candidate.tags, start);
  }).toList();
  if (matches.isEmpty) return null;

  // 内容相同、权重不同的条目，优先取现在发送时与图中原文一致的那条。
  bool rendersAsFound(_Candidate candidate) => promptSegmentsMatchAt(
    promptTags,
    _extractTags(candidate.entry.weightedContent),
    startOf(candidate),
  );

  matches.sort((a, b) {
    final lengthOrder = b.tags.length.compareTo(a.tags.length);
    if (lengthOrder != 0) return lengthOrder;
    final aRendersAsFound = rendersAsFound(a);
    if (aRendersAsFound != rendersAsFound(b)) return aRendersAsFound ? -1 : 1;
    return prefix
        ? a.entry.sortOrder.compareTo(b.entry.sortOrder)
        : b.entry.sortOrder.compareTo(a.entry.sortOrder);
  });
  return matches.first;
}

bool _matchesAt(List<String> source, List<String> expected, int start) {
  if (start < 0 || start + expected.length > source.length) return false;
  for (var offset = 0; offset < expected.length; offset++) {
    if (source[start + offset] != expected[offset]) return false;
  }
  return true;
}

/// [leadingTagCount] 是固定前缀之前不属于固定词的段数，例如负面开头的 UC 预设。
Set<int> fixedPromptTagIndexes({
  required List<String> promptTags,
  required List<String> prefixEntries,
  required List<String> suffixEntries,
  int leadingTagCount = 0,
}) {
  final bodyStart = leadingTagCount.clamp(0, promptTags.length);
  final normalizedBody = promptTags
      .sublist(bodyStart)
      .map(_normalizeTag)
      .toList();
  final prefixLength = _matchedBoundaryLength(
    normalizedBody,
    prefixEntries,
    fromStart: true,
  );
  final suffixLength = _matchedBoundaryLength(
    normalizedBody,
    suffixEntries,
    fromStart: false,
  );
  return {
    for (var index = 0; index < prefixLength; index++) bodyStart + index,
    for (
      var index = normalizedBody.length - suffixLength;
      index < normalizedBody.length;
      index++
    )
      if (index >= prefixLength) bodyStart + index,
  };
}

List<String> _extractTags(String prompt) =>
    NaiPromptParser.splitSegments(prompt);

final _weightBrackets = RegExp(r'[\{\}\[\]]');
final _numericWeight = RegExp(r'^-?\d+(?:\.\d+)?::(.+?)(?:::)?$');

/// 去掉权重语法后的比较形式；权重括号里有多个标签时用逗号相连。
///
/// 数字权重可能写在括号外，也可能写在括号里，两处都要去。
String _normalizeTag(String tag) {
  final text = _stripNumericWeight(
    tag.toLowerCase(),
  ).replaceAll(_weightBrackets, ' ');
  if (!text.contains(',')) return _stripNumericWeight(text);
  return _extractTags(text).map(_stripNumericWeight).join(',');
}

String _stripNumericWeight(String tag) {
  final text = tag.trim();
  return _numericWeight.firstMatch(text)?[1]?.trim() ?? text;
}
