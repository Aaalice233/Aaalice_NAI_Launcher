import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/prompt_scan_primitives.dart';

void main() {
  group('PromptScanPrimitives', () {
    test('bracket classification matches NAI emphasis/grouping brackets', () {
      expect(PromptScanPrimitives.closingBracketFor('('), ')');
      expect(PromptScanPrimitives.closingBracketFor('['), ']');
      expect(PromptScanPrimitives.closingBracketFor('{'), '}');
      expect(PromptScanPrimitives.closingBracketFor('<'), isNull);
      expect(PromptScanPrimitives.isClosingBracket(')'), isTrue);
      expect(PromptScanPrimitives.isClosingBracket(']'), isTrue);
      expect(PromptScanPrimitives.isClosingBracket('}'), isTrue);
      expect(PromptScanPrimitives.isClosingBracket('>'), isFalse);
    });

    test('isEscaped uses odd/even preceding backslash semantics', () {
      expect(PromptScanPrimitives.isEscaped('a', 0), isFalse);
      expect(PromptScanPrimitives.isEscaped(r'\a', 1), isTrue);
      expect(PromptScanPrimitives.isEscaped(r'\\a', 2), isFalse);
      expect(PromptScanPrimitives.isEscaped(r'\\\a', 3), isTrue);
      // Trailing backslash checks index == source.length.
      expect(PromptScanPrimitives.isEscaped(r'bad\', 4), isTrue);
      expect(PromptScanPrimitives.isEscaped(r'bad\\', 5), isFalse);
    });

    test(
      'findNextDoublePipe and findPairedDoublePipeRanges respect escapes',
      () {
        expect(PromptScanPrimitives.findNextDoublePipe('a||b', 0), 1);
        expect(PromptScanPrimitives.findNextDoublePipe(r'a\||b', 0), isNull);
        expect(PromptScanPrimitives.findNextDoublePipe(r'a\|||b', 0), 3);
        expect(PromptScanPrimitives.findNextDoublePipe(r'a\\||b', 0), 3);
        expect(PromptScanPrimitives.findNextDoublePipe(r'\||', 1), isNull);
        expect(PromptScanPrimitives.findNextDoublePipe(r'\\||', 2), 2);
        expect(PromptScanPrimitives.findNextDoublePipe('||', 2), isNull);

        expect(
          PromptScanPrimitives.findPairedDoublePipeRanges(
            '||a, b||, ||c||, ||odd',
          ),
          [(0, 8), (10, 15)],
        );
        expect(
          PromptScanPrimitives.findPairedDoublePipeRanges(
            '||||, |||a||, ||b|||',
          ),
          [(0, 4), (6, 12), (14, 19)],
        );
      },
    );

    test(
      'findMatchingDelimiter and isEnclosedByPair handle nesting and escapes',
      () {
        expect(
          PromptScanPrimitives.findMatchingDelimiter('(a (b) c)', 0, '(', ')'),
          8,
        );
        expect(
          PromptScanPrimitives.findMatchingDelimiter(r'(a \) b)', 0, '(', ')'),
          7,
        );
        expect(
          PromptScanPrimitives.findMatchingDelimiter(r'(a \\) b)', 0, '(', ')'),
          5,
        );
        expect(
          PromptScanPrimitives.findMatchingDelimiter('(unclosed', 0, '(', ')'),
          isNull,
        );
        expect(
          PromptScanPrimitives.findMatchingDelimiter('abc', 0, '(', ')'),
          isNull,
        );

        expect(
          PromptScanPrimitives.isEnclosedByPair('{tag}', '{', '}'),
          isTrue,
        );
        expect(
          PromptScanPrimitives.isEnclosedByPair('{cat} and {dog}', '{', '}'),
          isFalse,
        );
        expect(
          PromptScanPrimitives.isEnclosedByPair(r'{a\}', '{', '}'),
          isFalse,
        );
        expect(
          PromptScanPrimitives.isEnclosedByPair(r'{a\\}', '{', '}'),
          isTrue,
        );
      },
    );

    test(
      'addPairedDelimiterDelta protects matched spans without poisoning',
      () {
        const source = '<3 <alias name> <<nested>>';
        final delta = List<int>.filled(source.length + 1, 0);
        PromptScanPrimitives.addPairedDelimiterDelta(
          source,
          delta,
          pairs: const {'<': '>'},
          respectEscapes: false,
        );
        var depth = 0;
        final inside = <int>[];
        for (var i = 0; i < source.length; i++) {
          depth += delta[i];
          if (depth > 0) inside.add(i);
        }
        expect(inside.first, source.indexOf('<alias'));
        expect(inside.contains(0), isFalse); // `<3` stays unprotected.

        // Opaque ranges prevent inner brackets from pairing with outer ones.
        const withOpaque = '||(||, a), b';
        final opaqueRanges = PromptScanPrimitives.findPairedDoublePipeRanges(
          withOpaque,
        );
        final bracketDelta = List<int>.filled(withOpaque.length + 1, 0);
        PromptScanPrimitives.addPairedDelimiterDelta(
          withOpaque,
          bracketDelta,
          pairs: PromptScanPrimitives.bracketPairs,
          opaqueRanges: opaqueRanges,
        );
        expect(bracketDelta.every((d) => d == 0), isTrue);
      },
    );

    test(
      'trimRange trims UTF-16 whitespace without mutating inner content',
      () {
        const source = '  🐱 hello \t ';
        final (left, right) = PromptScanPrimitives.trimRange(
          source,
          0,
          source.length,
        );
        expect(source.substring(left, right), '🐱 hello');
        expect(PromptScanPrimitives.trimRange('   ', 0, 3), (3, 3));
      },
    );

    test('ClampedBracketDepth clamps unmatched closers at zero', () {
      final depth = ClampedBracketDepth();
      expect(depth.isTopLevel, isTrue);
      depth
        ..consume('}')
        ..consume(']')
        ..consume(')');
      expect(depth.isTopLevel, isTrue);
      depth.consume('{');
      expect(depth.isTopLevel, isFalse);
      expect(depth.brace, 1);
      depth.consume('}');
      expect(depth.isTopLevel, isTrue);
    });
  });
}
