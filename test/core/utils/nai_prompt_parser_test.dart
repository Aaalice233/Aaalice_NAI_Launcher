import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/nai_prompt_parser.dart';
import 'package:nai_launcher/data/models/prompt/prompt_tag.dart';

void main() {
  group('NaiPromptParser.splitSegments', () {
    test('keeps nested weighted syntax in one segment', () {
      expect(NaiPromptParser.splitSegments('{a, [b, (c, d)]}, tail'), [
        '{a, [b, (c, d)]}',
        'tail',
      ]);
    });

    test('handles unmatched delimiters without corrupting later depth', () {
      expect(NaiPromptParser.splitSegments('a}, b], c), d'), [
        'a}',
        'b]',
        'c)',
        'd',
      ]);
      expect(NaiPromptParser.splitSegments('{a, b, c'), ['{a, b, c']);
    });

    test('protects commas inside paired double pipes', () {
      expect(NaiPromptParser.splitSegments('||a, b||, c'), ['||a, b||', 'c']);
      expect(NaiPromptParser.splitSegments(r'\|\|a,b, c'), [
        r'\|\|a',
        'b',
        'c',
      ]);
    });

    test('escaped syntax characters do not split or change depth', () {
      expect(
        NaiPromptParser.splitSegments(
          r'a\,b, \{c\,d\}, \[e\,f\], \(g\,h\), i\|j',
        ),
        [r'a\,b', r'\{c\,d\}', r'\[e\,f\]', r'\(g\,h\)', r'i\|j'],
      );
    });

    test('continuous backslashes use odd-even escaping semantics', () {
      expect(NaiPromptParser.splitSegments(r'a\\,b'), [r'a\\', 'b']);
      expect(NaiPromptParser.splitSegments(r'a\\\,b, c'), [r'a\\\,b', 'c']);
    });
  });

  group('NaiPromptParser.containsFragment', () {
    test('matches complete consecutive fragments', () {
      expect(
        NaiPromptParser.containsFragment(
          'head, {{{masterpiece, best quality}}}, tail',
          '{{{masterpiece, best quality}}}',
        ),
        isTrue,
      );
      expect(
        NaiPromptParser.containsFragment('head, blue eyes, tail', 'blue eyes'),
        isTrue,
      );
    });

    test('does not match substrings or non-consecutive fragments', () {
      expect(
        NaiPromptParser.containsFragment('masterpiece portrait', 'masterpiece'),
        isFalse,
      );
      expect(NaiPromptParser.containsFragment('a, middle, b', 'a, b'), isFalse);
    });
  });

  group('NaiPromptParser.parse and stripWeightSyntax', () {
    test('preserves numeric weight across comma-separated tags in a numeric scope', () {
      final tags = NaiPromptParser.parse('1.2::masterpiece, best quality::, 1girl');

      expect(tags.map((t) => t.text).toList(), [
        'masterpiece',
        'best quality',
        '1girl',
      ]);
      expect(tags[0].weight, closeTo(1.2, 1e-6));
      expect(tags[0].syntaxType, WeightSyntaxType.numeric);
      expect(tags[1].weight, closeTo(1.2, 1e-6));
      expect(tags[1].syntaxType, WeightSyntaxType.numeric);
      expect(tags[2].weight, closeTo(1.0, 1e-6));
      expect(tags[2].syntaxType, WeightSyntaxType.none);
    });

    test('does not strip non-enclosing outer braces like {cat} and {dog}', () {
      expect(
        NaiPromptParser.stripWeightSyntax('{cat} and {dog}'),
        '{cat} and {dog}',
      );
      final parsed = NaiPromptParser.parse('{cat} and {dog}').single;
      expect(parsed.text, '{cat} and {dog}');
      expect(parsed.weight, closeTo(1.0, 1e-6));
      expect(parsed.syntaxType, WeightSyntaxType.none);
    });

    test('peels nested bracket and brace layers in outermost-pair order', () {
      expect(NaiPromptParser.stripWeightSyntax('[{tag}]'), 'tag');
      final balanced = NaiPromptParser.parse('[{tag}]').single;
      expect(balanced.text, 'tag');
      expect(balanced.weight, closeTo(1.0, 1e-6));

      final weakened = NaiPromptParser.parse('[[{tag}]]').single;
      expect(weakened.text, 'tag');
      expect(weakened.weight, closeTo(0.95, 1e-6));
      expect(weakened.syntaxType, WeightSyntaxType.bracket);
    });
  });
}
