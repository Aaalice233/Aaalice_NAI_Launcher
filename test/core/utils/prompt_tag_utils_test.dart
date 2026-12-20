import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/prompt_tag_utils.dart';

void main() {
  group('PromptTagUtils.splitTopLevel', () {
    test('splits ordinary comma, full-width comma, and newline separators', () {
      expect(PromptTagUtils.splitTopLevel('1girl, solo，smile\nblue eyes'), [
        '1girl',
        'solo',
        'smile',
        'blue eyes',
      ]);
    });

    test('keeps emphasis wrappers and numeric weights intact', () {
      expect(
        PromptTagUtils.splitTopLevel(
          '{red hair, blue eyes}, 1.2::artist:foo,bar::, solo',
        ),
        ['{red hair, blue eyes}', '1.2::artist:foo,bar::', 'solo'],
      );
    });

    test('keeps escaped separators inside a tag', () {
      expect(PromptTagUtils.splitTopLevel(r'foo\,bar, baz'), [
        r'foo\,bar',
        'baz',
      ]);
    });

    test('flattens numeric weight groups into display tags', () {
      expect(
        PromptTagUtils.splitForDisplay(
          '0.6::mignon, artist:quasarcake, artist:houkisei::, solo',
        ),
        ['mignon', 'artist:quasarcake', 'artist:houkisei', 'solo'],
      );
    });

    test('parses display tags with stable case-insensitive deduplication', () {
      expect(
        PromptTagUtils.parseForDisplay(
          'masterpiece, location, Masterpiece, 1.2::location, no text::',
        ),
        ['masterpiece', 'location', 'no text'],
      );
    });

    test('keeps commas inside paired random choice blocks intact', () {
      expect(
        PromptTagUtils.splitTopLevel(
          '||red dress, blue dress|green dress||, 1girl',
        ),
        ['||red dress, blue dress|green dress||', '1girl'],
      );
      expect(
        PromptTagUtils.splitTopLevel('||a, b||, ||c, d||, e'),
        ['||a, b||', '||c, d||', 'e'],
      );
      expect(
        PromptTagUtils.splitTopLevel('1.2::||a, b||, c::, d'),
        ['1.2::||a, b||, c::', 'd'],
      );
    });

    test('unmatched opening delimiters do not poison remaining tags', () {
      expect(
        PromptTagUtils.splitTopLevel('(foo [bar), 1girl, solo'),
        ['(foo [bar)', '1girl', 'solo'],
      );
      expect(
        PromptTagUtils.splitTopLevel(':(, 1girl, solo'),
        [':(', '1girl', 'solo'],
      );
      expect(
        PromptTagUtils.splitTopLevel('1girl, [unclosed, {a, b}, solo'),
        ['1girl', '[unclosed', '{a, b}', 'solo'],
      );
      expect(
        PromptTagUtils.splitTopLevel('||unclosed, 1girl, solo'),
        ['||unclosed', '1girl', 'solo'],
      );
      expect(
        PromptTagUtils.splitTopLevel('1.2::unclosed, 1girl, solo'),
        ['1.2::unclosed', '1girl', 'solo'],
      );
    });

    test('seeded property: splitTopLevel preserves matched blocks and recovers from stray openers', () {
      const seed = 20260402;
      final random = Random(seed);
      const blocks = [
        '1girl',
        'solo',
        '{red hair, blue eyes}',
        '[soft, lighting]',
        '(summer, dress)',
        '||red dress, blue dress|green dress||',
        '1.2::artist:foo, bar::',
        r'foo\,bar',
      ];
      const strayBracketOpeners = ['(', '[', '{'];
      const plainBlocks = [
        '1girl',
        'solo',
        '{red hair, blue eyes}',
        '[soft, lighting]',
        '(summer, dress)',
        r'foo\,bar',
      ];

      for (var trial = 0; trial < 200; trial++) {
        final expected = List.generate(
          1 + random.nextInt(5),
          (_) => blocks[random.nextInt(blocks.length)],
        );
        final prompt = expected.join(', ');
        expect(
          PromptTagUtils.splitTopLevel(prompt),
          expected,
          reason: 'seed=$seed trial=$trial prompt=$prompt',
        );

        final bracketOpener =
            strayBracketOpeners[random.nextInt(strayBracketOpeners.length)];
        final bracketPoisoned = '$bracketOpener broken, $prompt';
        final bracketSplit = PromptTagUtils.splitTopLevel(bracketPoisoned);
        expect(
          bracketSplit.first,
          '$bracketOpener broken',
          reason: 'seed=$seed trial=$trial poisoned=$bracketPoisoned',
        );
        expect(
          bracketSplit.sublist(1),
          expected,
          reason: 'seed=$seed trial=$trial poisoned=$bracketPoisoned',
        );

        final plainExpected = List.generate(
          1 + random.nextInt(4),
          (_) => plainBlocks[random.nextInt(plainBlocks.length)],
        );
        final symOpener = random.nextBool() ? '||' : '1.2::';
        final symPoisoned = '$symOpener broken, ${plainExpected.join(', ')}';
        final symSplit = PromptTagUtils.splitTopLevel(symPoisoned);
        expect(
          symSplit,
          ['$symOpener broken', ...plainExpected],
          reason: 'seed=$seed trial=$trial poisoned=$symPoisoned',
        );
      }
    });
  });
  group('PromptTagUtils.artistPromptTag', () {
    test('adds the NovelAI artist prefix once', () {
      expect(PromptTagUtils.artistPromptTag('kujiran'), 'artist:kujiran');
      expect(
        PromptTagUtils.artistPromptTag('artist:kujiran'),
        'artist:kujiran',
      );
      expect(
        PromptTagUtils.artistPromptTag('Artist:Kujiran'),
        'artist:Kujiran',
      );
    });
  });
}
