/// Thin, lossless UTF-16 scanning primitives shared across prompt utilities.
///
/// Each prompt dialect (`PromptTagUtils`, `CharacterPromptBlockParser`,
/// `NaiPromptParser`, `PromptEditDocument`, `TextSpaceConverter`) retains its
/// own parsing contract, separator rules, and numeric-weight grammar. This
/// library holds only low-level, syntax-preserving scanning helpers that are
/// identical across two or more callers.
abstract final class PromptScanPrimitives {
  /// Standard NovelAI emphasis and grouping bracket pairs.
  static const Map<String, String> bracketPairs = {
    '(': ')',
    '[': ']',
    '{': '}',
  };

  /// Returns the matching closing bracket for `(`, `[`, or `{`, or `null`.
  static String? closingBracketFor(String char) => bracketPairs[char];

  /// Returns `true` when [char] is `)`, `]`, or `}`.
  static bool isClosingBracket(String char) =>
      char == ')' || char == ']' || char == '}';

  /// Returns `true` iff an odd number of backslashes immediately precedes the
  /// UTF-16 offset [index] (`0 <= index <= source.length`).
  static bool isEscaped(String source, int index) {
    var backslashes = 0;
    for (
      var cursor = index - 1;
      cursor >= 0 && source[cursor] == r'\';
      cursor--
    ) {
      backslashes++;
    }
    return backslashes.isOdd;
  }

  /// Finds the index of the next unescaped `||` starting at or after [start]
  /// within `[start, end)`, or `null` if none exists.
  static int? findNextDoublePipe(String source, int start, {int? end}) {
    final limit = end ?? source.length;
    if (start < 0 || start + 1 >= limit) return null;
    var escaped = start > 0 && isEscaped(source, start);
    for (var i = start; i + 1 < limit; i++) {
      final ch = source[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch == r'\') {
        escaped = true;
        continue;
      }
      if (ch == '|' && source[i + 1] == '|') {
        return i;
      }
    }
    return null;
  }

  /// Returns half-open `(start, end)` UTF-16 spans of paired unescaped
  /// `||...||` random-choice blocks matched left-to-right within `[start, end)`.
  /// An odd trailing `||` is ignored rather than poisoning subsequent text.
  static List<(int, int)> findPairedDoublePipeRanges(
    String source, {
    int start = 0,
    int? end,
  }) {
    final limit = end ?? source.length;
    final ranges = <(int, int)>[];
    var cursor = start;
    while (cursor + 1 < limit) {
      final open = findNextDoublePipe(source, cursor, end: limit);
      if (open == null) break;
      final close = findNextDoublePipe(source, open + 2, end: limit);
      if (close == null) break;
      final rangeEnd = close + 2;
      ranges.add((open, rangeEnd));
      cursor = rangeEnd;
    }
    return ranges;
  }

  /// Finds the index of the matching unescaped [close] delimiter for the [open]
  /// delimiter at [openIndex] within `[openIndex, end)`, or `null` if unmatched.
  static int? findMatchingDelimiter(
    String source,
    int openIndex,
    String open,
    String close, {
    int? end,
  }) {
    final limit = end ?? source.length;
    if (openIndex < 0 || openIndex >= limit || source[openIndex] != open) {
      return null;
    }
    var depth = 1;
    var escaped = false;
    for (var i = openIndex + 1; i < limit; i++) {
      final ch = source[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch == r'\') {
        escaped = true;
        continue;
      }
      if (ch == open) {
        depth++;
      } else if (ch == close) {
        depth--;
        if (depth == 0) return i;
      }
    }
    return null;
  }

  /// Returns `true` iff [text] starts with [open], ends with [close], and those
  /// outermost unescaped delimiters pair with each other.
  static bool isEnclosedByPair(String text, String open, String close) {
    if (text.length < 2 || !text.startsWith(open) || !text.endsWith(close)) {
      return false;
    }
    return findMatchingDelimiter(text, 0, open, close) == text.length - 1;
  }

  /// Accumulates `+1` at each matched opening delimiter and `-1` after each
  /// matched closing delimiter into [delta] (length `source.length + 1`).
  ///
  /// Unmatched openers are ignored so a stray opener (such as `<3` or `:(`)
  /// never poisons the remaining text. Sorted, non-overlapping half-open
  /// [opaqueRanges] are skipped verbatim.
  static void addPairedDelimiterDelta(
    String source,
    List<int> delta, {
    required Map<String, String> pairs,
    bool respectEscapes = true,
    List<(int, int)> opaqueRanges = const [],
  }) {
    final openStack = <(String closeChar, int openIndex)>[];
    var rangeCursor = 0;
    var escaped = false;

    for (var i = 0; i < source.length; i++) {
      while (rangeCursor < opaqueRanges.length &&
          i >= opaqueRanges[rangeCursor].$2) {
        rangeCursor++;
      }
      if (rangeCursor < opaqueRanges.length &&
          i >= opaqueRanges[rangeCursor].$1) {
        i = opaqueRanges[rangeCursor].$2 - 1;
        rangeCursor++;
        escaped = false;
        continue;
      }

      final ch = source[i];
      if (respectEscapes) {
        if (escaped) {
          escaped = false;
          continue;
        }
        if (ch == r'\') {
          escaped = true;
          continue;
        }
      }

      final closing = pairs[ch];
      if (closing != null) {
        openStack.add((closing, i));
        continue;
      }

      if (pairs.containsValue(ch)) {
        final matchIndex = openStack.lastIndexWhere((entry) => entry.$1 == ch);
        if (matchIndex >= 0) {
          final openIndex = openStack[matchIndex].$2;
          delta[openIndex]++;
          delta[i + 1]--;
          openStack.removeRange(matchIndex, openStack.length);
        }
      }
    }
  }

  /// Trims leading and trailing whitespace from UTF-16 range `[start, end)`.
  static (int, int) trimRange(String source, int start, int end) {
    while (start < end && source[start].trim().isEmpty) {
      start++;
    }
    while (end > start && source[end - 1].trim().isEmpty) {
      end--;
    }
    return (start, end);
  }
}

/// Tracks `{}`, `[]`, and `()` nesting depth independently, clamping at zero so
/// unmatched closing brackets never drive depth negative.
final class ClampedBracketDepth {
  int brace = 0;
  int bracket = 0;
  int paren = 0;

  bool get isTopLevel => brace == 0 && bracket == 0 && paren == 0;

  void consume(String char) {
    switch (char) {
      case '{':
        brace++;
      case '}':
        if (brace > 0) brace--;
      case '[':
        bracket++;
      case ']':
        if (bracket > 0) bracket--;
      case '(':
        paren++;
      case ')':
        if (paren > 0) paren--;
    }
  }
}
