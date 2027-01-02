import 'package:collection/collection.dart';

import 'nai_prompt_parser.dart';

/// 片段下标范围，不含 [end]。
typedef SegmentRange = ({int start, int end});
typedef _Boundary = ({int tag, bool insideWeight});

/// 跨片段的数字权重，如 `1.2::a, b::`。
///
/// [inside] 是每个片段之前的位置是否落在一组里面，末尾多一项。
/// 其余两项是自己只写了开头，或只写了结尾。
typedef _NumericWeights = ({
  List<bool> inside,
  bool leavesOpen,
  bool closesOutside,
});

/// 去掉权重语法、逐个标签展开的提示词，用来比较内容相同、权重写法不同的两段。
///
/// `{a, b}` 与 `1.2::a, b::` 都展开成 `a`、`b`。
class UnweightedPrompt {
  UnweightedPrompt._(
    this.segments,
    this.tags,
    this._firstTagOf,
    this._segmentOf,
  );

  factory UnweightedPrompt.parse(String prompt) =>
      UnweightedPrompt.fromSegments(NaiPromptParser.splitSegments(prompt));

  factory UnweightedPrompt.fromSegments(Iterable<String> source) {
    final segments = source.toList(growable: false);
    final tags = <String>[];
    final firstTagOf = <int>[];
    final segmentOf = <int>[];
    for (final (index, segment) in segments.indexed) {
      firstTagOf.add(tags.length);
      for (final tag in _tagsOf(segment)) {
        tags.add(tag);
        segmentOf.add(index);
      }
    }
    firstTagOf.add(tags.length);
    segmentOf.add(segments.length);
    return UnweightedPrompt._(segments, tags, firstTagOf, segmentOf);
  }

  static const _openings = '{[';
  static const _closings = '}]';
  static const _weightSyntax = ['{', '}', '[', ']', '::'];
  static final _numericOpening = RegExp(r'(-?\d+(?:\.\d+)?)::');

  /// `::`，连同紧挨在前面的数字；后面到下一个逗号都没有内容时带上第二组。
  static final _numericMarker = RegExp(r'(\d?)::(?=([}\]\s]*(?:,|$))|)');

  final List<String> segments;
  final List<String> tags;

  /// 每个片段的首个标签，末尾多一项标签总数。
  final List<int> _firstTagOf;

  /// 每个标签所在的片段，末尾多一项片段总数。
  /// 只有括号的片段没有标签，匹配时并入前一段。
  final List<int> _segmentOf;

  late final _NumericWeights _numericWeights = _numericWeightsOf(segments);

  /// 相邻两个标签之间的片段边界，[_Boundary.tag] 是后一个标签的下标。
  late final List<_Boundary> _boundaries = [
    for (var tag = 1; tag < tags.length; tag++)
      if (_segmentOf[tag] != _segmentOf[tag - 1])
        (tag: tag, insideWeight: _numericWeights.inside[_segmentOf[tag]]),
  ];

  String textOf(SegmentRange range) =>
      segments.sublist(range.start, range.end).join(', ');

  /// [fragment] 从片段 [start] 开始时占用的范围，对不上时为 null。
  SegmentRange? matchFrom(int start, UnweightedPrompt fragment) {
    final first = _firstTagOf[start];
    if (!_hasTagsAt(first, fragment.tags)) return null;
    final end = _segmentOf[first + fragment.tags.length];
    return _uncut((start: start, end: end), fragment);
  }

  /// [fragment] 在片段 [end] 之前结束时占用的范围，对不上时为 null。
  SegmentRange? matchBefore(int end, UnweightedPrompt fragment) {
    final first = _firstTagOf[end] - fragment.tags.length;
    if (!_hasTagsAt(first, fragment.tags)) return null;
    return _uncut((start: _segmentOf[first], end: end), fragment);
  }

  /// [range] 单独拿出来时分组与 [fragment] 一致，或整段包在同一组权重里。
  bool keepsGrouping(SegmentRange range, UnweightedPrompt fragment) {
    final boundaries = _cut(range)._boundaries;
    return boundaries.every((boundary) => boundary.insideWeight) ||
        const ListEquality<_Boundary>().equals(
          boundaries,
          fragment._boundaries,
        );
  }

  UnweightedPrompt _cut(SegmentRange range) =>
      UnweightedPrompt.fromSegments(segments.sublist(range.start, range.end));

  bool _hasTagsAt(int first, List<String> expected) {
    if (expected.isEmpty ||
        first < 0 ||
        first + expected.length > tags.length) {
      return false;
    }
    for (var index = 0; index < expected.length; index++) {
      if (tags[first + index] != expected[index]) return false;
    }
    return true;
  }

  /// [range] 截断了括号或一组数字权重时为 null。
  ///
  /// [fragment] 自己就只有数字权重的一头时不算：开头和结尾可能写在两条固定词里。
  SegmentRange? _uncut(SegmentRange range, UnweightedPrompt fragment) {
    final (:start, :end) = range;
    if (_firstTagOf[end] - _firstTagOf[start] != fragment.tags.length) {
      return null;
    }
    final inside = _numericWeights.inside;
    if (!inside.sublist(start, end + 1).contains(false)) return range;
    final own = fragment._numericWeights;
    return (inside[start] && !own.closesOutside) ||
            (inside[end] && !own.leavesOpen)
        ? null
        : range;
  }

  static _NumericWeights _numericWeightsOf(List<String> segments) {
    final inside = List.filled(segments.length + 1, false);
    var closesOutside = false;
    int? opening;
    for (final (index, segment) in segments.indexed) {
      if (!segment.contains('::')) continue;
      for (final marker in _numericMarker.allMatches(segment)) {
        // 紧跟数字又没有下文的 `::` 两可：`1.2::, a` 里是开头，
        // `1.2::a, 2024::` 里是结尾。
        final mayOpen = marker[1]!.isNotEmpty;
        final mayClose = !mayOpen || marker[2] != null;
        if (mayClose && opening != null) {
          inside.fillRange(opening + 1, index + 1, true);
          opening = null;
          continue;
        }
        closesOutside |= mayClose;
        if (mayOpen) opening = index;
      }
    }
    return (
      inside: inside,
      leavesOpen: opening != null,
      closesOutside: closesOutside,
    );
  }

  static List<String> _tagsOf(String segment) {
    final text = segment.toLowerCase();
    if (!_weightSyntax.any(text.contains)) return [text];
    return [
      for (final part in NaiPromptParser.splitTags(text))
        if (_withoutWeight(part) case final tag when tag.isNotEmpty) tag,
    ];
  }

  /// 首尾的权重语法不要求成对：同一组里的标签各占一头，
  /// `:}, smile` 加权重后发出去的 `{:}, smile}` 也本来就不成对。
  static String _withoutWeight(String tag) {
    bool isEdge(int index, String brackets) =>
        brackets.contains(tag[index]) || tag[index].trim().isEmpty;

    var start = 0;
    var end = tag.length;
    String? number;
    while (start < end) {
      if (isEdge(start, _openings)) {
        start++;
        continue;
      }
      final weight = _numericOpening.matchAsPrefix(tag, start);
      if (weight == null) break;
      number = weight[1];
      start = weight.end;
    }
    while (start < end) {
      if (isEdge(end - 1, _closings)) {
        end--;
      } else if (end - start > 2 && tag.startsWith('::', end - 2)) {
        end -= 2;
      } else {
        break;
      }
    }
    // `1.2::a, 2024::` 里的 `2024` 是标签，不是权重。
    return start < end ? tag.substring(start, end) : number ?? '';
  }
}
