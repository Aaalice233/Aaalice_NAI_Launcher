import 'prompt_scan_primitives.dart';

abstract final class PromptTagUtils {
  static final RegExp _numericWeightPrefix = RegExp(
    r'^[\(\[\{]*\s*[+-]?(?:\d+(?:\.\d+)?|\.\d+)\s*$',
  );
  static final RegExp _numericWeightGroup = RegExp(
    r'^[+-]?(?:\d+(?:\.\d+)?|\.\d+)\s*::([\s\S]*)::$',
  );

  /// Splits NovelAI prompts only at top-level separators. Commas inside
  /// matched emphasis wrappers, random-choice blocks (`||...||`), and numeric
  /// weights remain part of the same tag; unmatched opening delimiters do not
  /// poison subsequent tags.
  static List<String> splitTopLevel(String prompt) {
    if (prompt.trim().isEmpty) return const [];
    final delta = _protectedDepthDelta(prompt);
    final tags = <String>[];
    var tokenStart = 0;
    var depth = 0;
    var escaped = false;

    void addTag(int end) {
      final (left, right) = PromptScanPrimitives.trimRange(
        prompt,
        tokenStart,
        end,
      );
      if (left < right) tags.add(prompt.substring(left, right));
    }

    for (var index = 0; index < prompt.length; index++) {
      depth += delta[index];
      final character = prompt[index];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (character == r'\') {
        escaped = true;
        continue;
      }
      if ((character == ',' || character == '，' || character == '\n') &&
          depth == 0) {
        addTag(index);
        tokenStart = index + 1;
      }
    }
    addTag(prompt.length);
    return List.unmodifiable(tags);
  }

  static List<int> _protectedDepthDelta(String prompt) {
    final length = prompt.length;
    final delta = List<int>.filled(length + 1, 0);

    // 1. Pair unescaped `||` fences left-to-right so matched `||...||` random
    //    choice blocks stay opaque and an odd trailing `||` cannot poison the
    //    remaining prompt.
    final randomChoiceRanges = PromptScanPrimitives.findPairedDoublePipeRanges(
      prompt,
    );
    for (final (start, end) in randomChoiceRanges) {
      delta[start]++;
      delta[end]--;
    }

    // 2. Match paired brackets outside `||...||`.
    PromptScanPrimitives.addPairedDelimiterDelta(
      prompt,
      delta,
      pairs: PromptScanPrimitives.bracketPairs,
      opaqueRanges: randomChoiceRanges,
    );

    // 3. Match numeric weight scopes (`w::...::`) outside paired `||...||`.
    int? openNumericWeight;
    var segmentStart = 0;
    var rangeCursor = 0;
    var escaped = false;

    for (var i = 0; i < length; i++) {
      if (rangeCursor < randomChoiceRanges.length &&
          i == randomChoiceRanges[rangeCursor].$1) {
        i = randomChoiceRanges[rangeCursor].$2 - 1;
        rangeCursor++;
        escaped = false;
        continue;
      }

      final ch = prompt[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch == r'\') {
        escaped = true;
        continue;
      }

      if (ch == ':' && i + 1 < length && prompt[i + 1] == ':') {
        if (openNumericWeight != null) {
          delta[openNumericWeight]++;
          delta[i + 2]--;
          openNumericWeight = null;
        } else {
          final prefix = prompt.substring(segmentStart, i).trimLeft();
          if (_numericWeightPrefix.hasMatch(prefix)) {
            openNumericWeight = i;
          }
        }
        i++;
        continue;
      }

      if (ch == ',' || ch == '，' || ch == '\n') {
        segmentStart = i + 1;
      }
    }

    return delta;
  }

  /// Produces individually actionable tags for display. Numeric weight groups
  /// keep their exact syntax in the prompt itself, but their inner tags are
  /// flattened here so one weighted group does not become a single giant chip.
  static List<String> splitForDisplay(String prompt) {
    final tags = <String>[];
    for (final token in splitTopLevel(prompt)) {
      final match = _numericWeightGroup.firstMatch(token);
      if (match == null) {
        tags.add(token);
        continue;
      }
      final innerTags = splitTopLevel(match.group(1) ?? '');
      tags.addAll(innerTags.isEmpty ? [token] : innerTags);
    }
    return List.unmodifiable(tags);
  }

  /// Removes empty and repeated display tags while preserving the first
  /// occurrence and its original spelling.
  static List<String> uniqueForDisplay(Iterable<String> tags) {
    final seen = <String>{};
    return List.unmodifiable([
      for (final tag in tags)
        if (tag.trim().isNotEmpty && seen.add(tag.trim().toLowerCase()))
          tag.trim(),
    ]);
  }

  static List<String> parseForDisplay(String prompt) =>
      uniqueForDisplay(splitForDisplay(prompt));

  /// NovelAI reads artist tags as `artist:name`; an existing prefix keeps the
  /// name but is normalized to lowercase instead of being doubled.
  static String artistPromptTag(String tag) {
    const prefix = 'artist:';
    return tag.toLowerCase().startsWith(prefix)
        ? '$prefix${tag.substring(prefix.length)}'
        : '$prefix$tag';
  }
}
