import 'package:collection/collection.dart';

import '../../core/constants/api_constants.dart';
import '../../core/utils/nai_prompt_parser.dart';
import '../../core/utils/unweighted_prompt.dart';
import '../../data/models/fixed_tag/fixed_tag_entry.dart';
import '../../data/models/gallery/fixed_tag_usage_projection.dart';
import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/models/gallery/nai_metadata_prompt_projection.dart';

typedef _Candidate = ({FixedTagEntry entry, UnweightedPrompt content});
typedef _BoundaryMatch = ({_Candidate candidate, SegmentRange range});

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
      _joinedPrompt(metadata.qualityTags),
      if (metadata.hasRecordedTransparentBackgroundTag)
        UnweightedPrompt.parse(QualityTags.transparentBackgroundTag),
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
  UnweightedPrompt prompt,
  List<UnweightedPrompt> blockers,
) {
  var cursor = prompt.segments.length;
  for (final blocker in blockers) {
    cursor = prompt.matchBefore(cursor, blocker)?.start ?? cursor;
  }
  return cursor;
}

({List<_Match> prefix, List<_Match> suffix}) _inferMatches(
  String prompt,
  Iterable<FixedTagEntry> entries, {
  required List<UnweightedPrompt> trailingBlockers,
}) {
  final source = UnweightedPrompt.parse(prompt);
  if (source.segments.isEmpty) return (prefix: const [], suffix: const []);

  var body = (start: 0, end: _initialSuffixCursor(source, trailingBlockers));

  List<_Match> takeEntries({required bool prefix}) {
    final candidates = [
      for (final entry in entries)
        if (entry.isPrefix == prefix)
          (entry: entry, content: UnweightedPrompt.parse(entry.content)),
    ];
    final taken = <_Match>[];
    while (true) {
      final match = _bestBoundaryMatch(
        source,
        body,
        candidates,
        prefix: prefix,
      );
      if (match == null) return taken;
      final (:candidate, :range) = match;
      taken.add((entry: candidate.entry, text: source.textOf(range)));
      body = prefix
          ? (start: range.end, end: body.end)
          : (start: body.start, end: range.start);
      candidates.removeWhere((other) => other.entry.id == candidate.entry.id);
    }
  }

  return (
    prefix: takeEntries(prefix: true),
    suffix: takeEntries(prefix: false).reversed.toList(),
  );
}

/// [body] 开头（[prefix]）或结尾最可信的一条固定词。
_BoundaryMatch? _bestBoundaryMatch(
  UnweightedPrompt prompt,
  SegmentRange body,
  List<_Candidate> candidates, {
  required bool prefix,
}) {
  final matches = <_BoundaryMatch>[];
  for (final candidate in candidates) {
    final range = prefix
        ? prompt.matchFrom(body.start, candidate.content)
        : prompt.matchBefore(body.end, candidate.content);
    if (range != null && range.start >= body.start && range.end <= body.end) {
      matches.add((candidate: candidate, range: range));
    }
  }
  if (matches.length < 2) return matches.firstOrNull;

  // 标签相同但分组不同，可能只是几条固定词挨在一起，没有别的可选时才取。
  final sameGrouping = matches
      .where(
        (match) => prompt.keepsGrouping(match.range, match.candidate.content),
      )
      .toList();
  final eligible = sameGrouping.isEmpty ? matches : sameGrouping;

  int tagCount(_BoundaryMatch match) => match.candidate.content.tags.length;
  final longest = eligible.map(tagCount).max;
  final rivals = eligible
      .where((match) => tagCount(match) == longest)
      .sortedBy<num>((match) {
        final order = match.candidate.entry.sortOrder;
        return prefix ? order : -order;
      });
  if (rivals.length == 1) return rivals.single;

  // 内容相同、权重不同的条目，优先取现在发送时与图中原文一致的那条。
  return rivals.firstWhere(
    (match) => promptSegmentsMatchAt(
      prompt.segments,
      _extractTags(match.candidate.entry.weightedContent),
      match.range.start,
    ),
    orElse: () => rivals.first,
  );
}

/// [leadingTagCount] 是固定前缀之前不属于固定词的段数，例如负面开头的 UC 预设。
Set<int> fixedPromptTagIndexes({
  required List<String> promptTags,
  required List<String> prefixEntries,
  required List<String> suffixEntries,
  int leadingTagCount = 0,
}) {
  final prompt = UnweightedPrompt.fromSegments(promptTags);
  final bodyStart = leadingTagCount.clamp(0, promptTags.length);
  final prefix = prompt.matchFrom(bodyStart, _joinedPrompt(prefixEntries));
  final suffix = prompt.matchBefore(
    promptTags.length,
    _joinedPrompt(suffixEntries),
  );
  return {
    if (prefix != null)
      for (var index = prefix.start; index < prefix.end; index++) index,
    if (suffix != null && suffix.start >= bodyStart)
      for (var index = suffix.start; index < suffix.end; index++) index,
  };
}

UnweightedPrompt _joinedPrompt(Iterable<String> entries) =>
    UnweightedPrompt.fromSegments(entries.expand(_extractTags));

List<String> _extractTags(String prompt) =>
    NaiPromptParser.splitSegments(prompt);
