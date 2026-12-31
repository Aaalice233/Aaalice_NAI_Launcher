import 'dart:math';
import 'dart:typed_data';

/// A stretch of text that the other version has as well, or not.
class ComparedText {
  const ComparedText(this.text, {required this.differs});

  final String text;
  final bool differs;
}

/// Finds out in which tags two versions of a prompt differ.
class TextComparison {
  factory TextComparison(String left, String right) {
    final mine = _split(left);
    final theirs = _split(right);
    final (sharedLeft, sharedRight) = _shared(mine, theirs);
    // Marking every word would point at nothing.
    if (!sharedLeft.contains(true)) {
      return TextComparison._(
        [ComparedText(left, differs: false)],
        [ComparedText(right, differs: false)],
      );
    }
    return TextComparison._(
      _join(mine, sharedLeft),
      _join(theirs, sharedRight),
    );
  }

  const TextComparison._(this.left, this.right);

  final List<ComparedText> left;
  final List<ComparedText> right;

  static const _maxCells = 250000;
  static final _tag = RegExp(r'[^,，、|\n]+[,，、|\s]*|[,，、|\n][,，、|\s]*');
  static final _separators = RegExp(r'[,，、|\s]+$');

  static List<String> _split(String text) => [
    for (final match in _tag.allMatches(text)) match[0]!,
  ];

  static (List<bool>, List<bool>) _shared(
    List<String> left,
    List<String> right,
  ) {
    final a = [
      for (final tag in left) tag.trimLeft().replaceAll(_separators, ''),
    ];
    final b = [
      for (final tag in right) tag.trimLeft().replaceAll(_separators, ''),
    ];
    final inLeft = List.filled(a.length, false);
    final inRight = List.filled(b.length, false);
    void pair(int i, int j) => inLeft[i] = inRight[j] = true;

    var start = 0;
    while (start < min(a.length, b.length) && a[start] == b[start]) {
      pair(start, start);
      start++;
    }
    var endA = a.length;
    var endB = b.length;
    while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
      pair(--endA, --endB);
    }
    final rows = endA - start;
    final columns = endB - start;
    if (rows == 0 || columns == 0 || rows * columns > _maxCells) {
      return (inLeft, inRight);
    }

    // Length of the longest common sequence of what follows each pair.
    final width = columns + 1;
    final longest = Uint32List((rows + 1) * width);
    for (var i = rows - 1; i >= 0; i--) {
      for (var j = columns - 1; j >= 0; j--) {
        longest[i * width + j] = a[start + i] == b[start + j]
            ? longest[(i + 1) * width + j + 1] + 1
            : max(longest[(i + 1) * width + j], longest[i * width + j + 1]);
      }
    }
    var i = 0;
    var j = 0;
    while (i < rows && j < columns) {
      if (a[start + i] == b[start + j]) {
        pair(start + i++, start + j++);
      } else if (longest[(i + 1) * width + j] >= longest[i * width + j + 1]) {
        i++;
      } else {
        j++;
      }
    }
    return (inLeft, inRight);
  }

  static List<ComparedText> _join(List<String> tags, List<bool> shared) {
    final parts = <ComparedText>[];
    final text = StringBuffer();
    void close({required bool differs}) {
      if (text.isEmpty) return;
      parts.add(ComparedText('$text', differs: differs));
      text.clear();
    }

    for (var index = 0; index < tags.length; index++) {
      final tag = tags[index];
      if (shared[index]) {
        text.write(tag);
        continue;
      }
      final separator = _separators.stringMatch(tag) ?? '';
      if (index == 0 || shared[index - 1]) close(differs: false);
      text.write(tag.substring(0, tag.length - separator.length));
      if (index == tags.length - 1 || shared[index + 1]) close(differs: true);
      text.write(separator);
    }
    close(differs: false);
    return parts;
  }
}
