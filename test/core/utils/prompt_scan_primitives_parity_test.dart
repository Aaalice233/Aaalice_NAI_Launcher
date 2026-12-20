import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/character_prompt_block_parser.dart';
import 'package:nai_launcher/core/utils/nai_multi_character_prompt_codec.dart';
import 'package:nai_launcher/core/utils/nai_prompt_parser.dart';
import 'package:nai_launcher/core/utils/prompt_edit_document.dart';
import 'package:nai_launcher/core/utils/prompt_literal_scanner.dart';
import 'package:nai_launcher/core/utils/prompt_tag_utils.dart';
import 'package:nai_launcher/core/utils/text_space_converter.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/models/gallery/nai_prompt_export_codec.dart';
import 'package:nai_launcher/data/models/prompt/prompt_tag.dart';

import '../../helpers/pbt/pbt.dart';

void main() {
  group('Per-dialect golden corpora (post-Wave-0B baseline)', () {
    test('PromptTagUtils golden corpus', () {
      const cases = <(String, List<String>, List<String>)>[
        ('', [], []),
        ('   \n  ', [], []),
        (
          '1girl, solo，smile\nblue eyes',
          ['1girl', 'solo', 'smile', 'blue eyes'],
          ['1girl', 'solo', 'smile', 'blue eyes'],
        ),
        (
          r'a\,b, a\\,b, a\\\,b, c',
          [r'a\,b', r'a\\', 'b', r'a\\\,b', 'c'],
          [r'a\,b', r'a\\', 'b', r'a\\\,b', 'c'],
        ),
        (
          '||a, b||, ||c|d, e||, 1girl',
          ['||a, b||', '||c|d, e||', '1girl'],
          ['||a, b||', '||c|d, e||', '1girl'],
        ),
        (r'||a\||, b', [r'||a\||', 'b'], [r'||a\||', 'b']),
        (r'||c\\||, d', [r'||c\\||', 'd'], [r'||c\\||', 'd']),
        // Escaped `\||` does not close the opening `||`, so it pairs with the
        // next unescaped `||` before `c`, while the trailing `||` stays odd.
        (
          r'||a\||, b, ||c\\||, d',
          [r'||a\||, b, ||c\\||', 'd'],
          [r'||a\||, b, ||c\\||', 'd'],
        ),
        (
          '||||, |||a, b||, ||c, d|||, tail',
          ['||||', '|||a, b||', '||c, d|||', 'tail'],
          ['||||', '|||a, b||', '||c, d|||', 'tail'],
        ),
        (
          '||unclosed, 1girl, solo',
          ['||unclosed', '1girl', 'solo'],
          ['||unclosed', '1girl', 'solo'],
        ),
        (
          '1.2::a, b::, +0.8 ::c, d::, -2::e, f::, .5::g, h::',
          ['1.2::a, b::', '+0.8 ::c, d::', '-2::e, f::', '.5::g, h::'],
          ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'],
        ),
        // PromptTagUtils requires a fractional digit after `.` so `1.::` is not
        // treated as a numeric weight opening.
        ('1.::a, b::, c', ['1.::a', 'b::', 'c'], ['1.::a', 'b::', 'c']),
        (
          '1.2::||a, b||, c::, d',
          ['1.2::||a, b||, c::', 'd'],
          ['||a, b||', 'c', 'd'],
        ),
        (
          '(foo [bar), :(, <3, {a, b}, [unclosed, solo',
          ['(foo [bar)', ':(', '<3', '{a, b}', '[unclosed', 'solo'],
          ['(foo [bar)', ':(', '<3', '{a, b}', '[unclosed', 'solo'],
        ),
        // `:(, :)` contains a matched `(...)` pair so its inner comma stays intact.
        (':(, :), 1girl', [':(, :)', '1girl'], [':(, :)', '1girl']),
        (
          r'🐱, {中文, 🦊}, 1.5::✨, 🌸::, tail\',
          ['🐱', '{中文, 🦊}', '1.5::✨, 🌸::', r'tail\'],
          ['🐱', '{中文, 🦊}', '✨', '🌸', r'tail\'],
        ),
      ];

      for (final (prompt, expectedTop, expectedDisplay) in cases) {
        expect(
          PromptTagUtils.splitTopLevel(prompt),
          expectedTop,
          reason: 'splitTopLevel($prompt)',
        );
        expect(
          PromptTagUtils.splitForDisplay(prompt),
          expectedDisplay,
          reason: 'splitForDisplay($prompt)',
        );
      }
    });

    test('CharacterPromptBlockParser golden corpus', () {
      const parseCases = <(String, String, String, int, Set<CharacterPromptBlockIssue>)>[
        ('', '', '', 0, {}),
        (
          r'1girl, alice \(wonderland\), negative(bad hands, smile \(evil\), (round face))',
          r'1girl, alice \(wonderland\)',
          r'bad hands, smile \(evil\), (round face)',
          1,
          {},
        ),
        (
          '||1girl, negative(bad), 1boy||, negative(lowres)',
          '||1girl, negative(bad), 1boy||',
          'lowres',
          1,
          {},
        ),
        // Unclosed `||` inside `negative(...)` does not consume outer `||`.
        (
          'negative(||a), ||b, negative(c)||',
          '||b, negative(c)||',
          '||a',
          1,
          {},
        ),
        (r'1girl, ||a\||, negative(bad)', r'1girl, ||a\||', 'bad', 1, {}),
        (
          '1girl, {negative(a)}, [negative(b)], (negative(c)), 1.2::negative(d)::',
          '1girl, {negative(a)}, [negative(b)], (negative(c)), 1.2::negative(d)::',
          '',
          0,
          {},
        ),
        ('1girl, negative(a) suffix', '1girl, negative(a) suffix', '', 0, {}),
        (
          '1girl, negative(  )',
          '1girl',
          '',
          1,
          {CharacterPromptBlockIssue.emptyBlock},
        ),
        (
          '1girl, negative(a), negative(b)',
          '1girl',
          'a, b',
          2,
          {CharacterPromptBlockIssue.repeatedBlock},
        ),
        (
          '1girl, negative(unclosed, bad',
          '1girl, negative(unclosed, bad',
          '',
          0,
          {CharacterPromptBlockIssue.unclosedBlock},
        ),
        ('🐱, \u00a0negative(🦊, <3)', '🐱', '🦊, <3', 1, {}),
      ];

      for (final (source, expPos, expNeg, expBlocks, expIssues) in parseCases) {
        final parsed = CharacterPromptBlockParser.parse(source);
        expect(parsed.positivePrompt, expPos, reason: 'pos($source)');
        expect(parsed.negativePrompt, expNeg, reason: 'neg($source)');
        expect(parsed.blocks.length, expBlocks, reason: 'blocks($source)');
        expect(parsed.issues, expIssues, reason: 'issues($source)');
        for (final block in parsed.blocks) {
          expect(
            source.substring(block.keywordRange.start, block.keywordRange.end),
            'negative',
            reason: 'keywordRange($source)',
          );
          expect(
            source.substring(
              block.openingBoundaryRange.start,
              block.openingBoundaryRange.end,
            ),
            '(',
            reason: 'openingBoundaryRange($source)',
          );
          expect(
            source.substring(
              block.closingBoundaryRange.start,
              block.closingBoundaryRange.end,
            ),
            ')',
            reason: 'closingBoundaryRange($source)',
          );
          expect(
            block.range.start,
            block.keywordRange.start,
            reason: 'range.start($source)',
          );
          expect(
            block.range.end,
            block.closingBoundaryRange.end,
            reason: 'range.end($source)',
          );
        }
      }

      // Compose round-trip cases including unbalanced parens & trailing escapes.
      const composeCases = <(String, String)>[
        ('1girl', ':)'),
        ('1girl', ':('),
        ('1girl', ')('),
        ('1girl', '((a)'),
        ('1girl', '(a))'),
        ('1girl', r'smile \(evil\), :)'),
        ('1girl', r'slash\'),
        ('1girl', r'double\\'),
        ('1girl', r'triple\\\'),
        ('🐱, <3', ':), ||a|b||'),
      ];
      for (final (pos, neg) in composeCases) {
        final composed = CharacterPromptBlockParser.compose(
          positivePrompt: pos,
          negativePrompt: neg,
        );
        final parsed = CharacterPromptBlockParser.parse(composed);
        expect(parsed.isValid, isTrue, reason: 'composed=$composed');
        expect(parsed.positivePrompt, pos, reason: 'composed=$composed');
        expect(parsed.negativePrompt, neg, reason: 'composed=$composed');
      }
    });

    test('NaiPromptParser golden corpus', () {
      const splitCases = <(String, List<String>)>[
        ('', []),
        ('   ', []),
        ('a, b, c', ['a', 'b', 'c']),
        // Full-width comma and newline are NOT separators in NaiPromptParser.
        ('a，b\nc, d', ['a，b\nc', 'd']),
        ('{a, [b, (c, d)]}, tail', ['{a, [b, (c, d)]}', 'tail']),
        ('a}, b], c), d', ['a}', 'b]', 'c)', 'd']),
        // Unclosed opener/pipe keeps remaining text in the same segment.
        ('{a, b, c', ['{a, b, c']),
        ('||a, b||, c', ['||a, b||', 'c']),
        ('||unclosed, a, b', ['||unclosed, a, b']),
        (r'a\,b, a\\,b, a\\\,b, c\', [r'a\,b', r'a\\', 'b', r'a\\\,b', r'c\']),
        (r'\|\|a,b, c', [r'\|\|a', 'b', 'c']),
      ];

      for (final (prompt, expected) in splitCases) {
        expect(
          NaiPromptParser.splitSegments(prompt),
          expected,
          reason: 'splitSegments($prompt)',
        );
      }

      // Weight extraction & dialect specifics.
      const stripCases = <(String, String)>[
        ('{cat} and {dog}', '{cat} and {dog}'),
        ('[{tag}]', 'tag'),
        ('[[{tag}]]', 'tag'),
        (r'{escaped\}', r'{escaped\}'),
        (r'{escaped\\}', r'escaped\\'),
        ('1.2::masterpiece::', 'masterpiece'),
        ('1.::dog::', 'dog'),
        ('-0.5::blur::', 'blur'),
        // NAI parser dialect does not parse `.5::` or `+1.2::` as numeric.
        ('.5::cat::', '.5::cat'),
        ('+1.2::cat::', '+1.2::cat'),
        ('ucupumar::', 'ucupumar'),
        ('<3', '<3'),
        (':)', ':)'),
      ];
      for (final (segment, expected) in stripCases) {
        expect(
          NaiPromptParser.stripWeightSyntax(segment),
          expected,
          reason: 'stripWeightSyntax($segment)',
        );
      }

      // Multi-tag numeric scope propagation.
      final scoped = NaiPromptParser.parse(
        '1.2::masterpiece, best quality::, [{tag}], 1girl',
      );
      expect(scoped.map((t) => t.text).toList(), [
        'masterpiece',
        'best quality',
        'tag',
        '1girl',
      ]);
      expect(scoped.map((t) => t.syntaxType).toList(), [
        WeightSyntaxType.numeric,
        WeightSyntaxType.numeric,
        WeightSyntaxType.none,
        WeightSyntaxType.none,
      ]);
      expect(scoped[0].weight, closeTo(1.2, 1e-6));
      expect(scoped[1].weight, closeTo(1.2, 1e-6));
      expect(scoped[2].weight, closeTo(1.0, 1e-6));
    });

    test('PromptEditDocument golden corpus', () {
      const mixed =
          r'  1.20::{cat, [dog], -2::bird::}::, .5::fox::, 1.::owl::, '
          r'negative(red, :\)), ||a, b||, <3, a < b and c > d, '
          r'<span title="a > b, c">x, y</span>, "q, r", <!-- c,d -->, '
          r'/*disabled:h, i*/, escaped\,comma, 🐱';
      final roots = PromptEditDocument.parse(mixed);
      expect(roots.every((span) => span.complete), isTrue);
      for (final leaf in roots.expand((root) => root.leaves)) {
        expect(mixed.substring(leaf.start, leaf.end), leaf.raw);
        if (leaf.disabled) {
          expect(leaf.label, PromptEditDocument.decodeDisabled(leaf.raw));
        } else {
          expect(mixed.substring(leaf.editStart, leaf.editEnd), leaf.label);
        }
      }
      expect(roots.expand((r) => r.leaves).map((l) => l.label).toList(), [
        'cat',
        'dog',
        'bird',
        'fox',
        'owl',
        'red',
        r':\)',
        '||a, b||',
        '<3',
        'a < b and c > d',
        '<span title="a > b, c">x, y</span>',
        '"q, r"',
        '<!-- c,d -->',
        'h, i',
        r'escaped\,comma',
        '🐱',
      ]);
      // Unescaped extra `)` inside `negative(...)` stays lossless but incomplete.
      expect(
        PromptEditDocument.parse('negative(red, :))').single.complete,
        isFalse,
      );

      // UTF-16 selection spans including surrogate pair `🐱` (2 code units).
      const emojiSource = '🐱, 1.25::blue eyes::, tail';
      final emojiSpans = PromptEditDocument.parse(emojiSource);
      expect(emojiSpans[0].start, 0);
      expect(emojiSpans[0].end, 2);
      expect(emojiSpans[1].start, 4);
      expect(emojiSpans[1].end, 21);
      expect(emojiSpans[1].editStart, 10);
      expect(emojiSpans[1].editEnd, 19);
      expect(
        PromptEditDocument.singleSelected(emojiSource, 3, 21)?.label,
        'blue eyes',
      );
      expect(
        PromptEditDocument.singleSelected(emojiSource, 10, 19)?.label,
        'blue eyes',
      );

      // Stray `::`, stacked weights, incomplete structures.
      final stray = PromptEditDocument.parse('1.2::a:: b::').single;
      expect(stray.prefix, isEmpty);
      expect(stray.suffix, isEmpty);
      expect(
        PromptEditDocument.parse('cat, ||unclosed, dog').last.complete,
        isFalse,
      );
      expect(PromptEditDocument.parse('cat, {unclosed').last.complete, isFalse);
      expect(PromptEditDocument.parse('cat, a]').last.complete, isFalse);
      expect(
        PromptEditDocument.numericClosings('0.9::1.05::iu::::, 1.2::cat::'),
        [(11, 13), (24, 27)],
      );
    });

    test('TextSpaceConverter golden corpus', () {
      const cases = <(String, String, String)>[
        // (input, expected commaOnly, expected naiFormat)
        ('', '', ''),
        (
          'long hair, blue eyes',
          'long_hair, blue_eyes',
          'long_hair, blue_eyes',
        ),
        ('<3 long hair', '<3_long_hair', '<3_long_hair'),
        (
          'a < b and c > d, e f',
          'a_< b and c >_d, e_f',
          'a < b and c > d, e_f',
        ),
        (
          '<alias name> long hair',
          '<alias name>_long_hair',
          '<alias name> long_hair',
        ),
        (
          '<<nested name>> long hair',
          '<<nested name>>_long_hair',
          '<<nested name>> long_hair',
        ),
        ('<a b> <3 c d', '<a b>_<3_c_d', '<a b> <3_c_d'),
        // TextSpaceConverter does not treat `\` as escaping `<` or `>`.
        (r'\<a b> c d', r'\<a b>_c_d', r'\<a b> c_d'),
        (
          '1.5:: rain ::, {red dress}, ||a b|c d||',
          '1.5::_rain_::, {red_dress}, ||a_b|c_d||',
          '1.5:: rain ::, {red_dress}, ||a_b|c_d||',
        ),
        (
          'year_2025 ::, 🐱 cute cat',
          'year_2025_::, 🐱_cute_cat',
          'year_2025 ::, 🐱_cute_cat',
        ),
      ];

      for (final (input, expComma, expNai) in cases) {
        expect(
          TextSpaceConverter.convert(
            input,
            protectChars: TextSpaceConverter.commaOnly,
          ),
          expComma,
          reason: 'commaOnly($input)',
        );
        expect(
          TextSpaceConverter.convert(
            input,
            protectChars: TextSpaceConverter.naiFormat,
          ),
          expNai,
          reason: 'naiFormat($input)',
        );
      }
    });

    test(
      'gallery exports with more than six character prompts stay intact',
      () {
        final characterPrompts = List<String>.generate(
          8,
          (i) => 'char_$i, ||red, blue||, 1.${i + 1}::smile, <3::',
        );
        final characterNegativePrompts = List<String>.generate(
          8,
          (i) => 'bad_$i, :)',
        );
        final metadata = NaiImageMetadata(
          prompt: 'scene, 1.2::masterpiece, best quality::',
          negativePrompt: 'lowres, :)',
          characterPrompts: characterPrompts,
          characterNegativePrompts: characterNegativePrompts,
          characterInfos: [
            for (var i = 0; i < 8; i++)
              CharacterPromptInfo(
                prompt: characterPrompts[i],
                negativePrompt: characterNegativePrompts[i],
              ),
          ],
        );

        final exported = NaiPromptExportCodec.encode(metadata);
        final inline = NaiMultiCharacterPromptCodec.encodeInline(
          basePrompt: metadata.prompt,
          characterPrompts: characterPrompts,
        );

        for (var i = 0; i < 8; i++) {
          expect(exported, contains('char_$i'));
          expect(exported, contains('bad_$i'));
          expect(inline, contains('char_$i'));
        }
        // Decode cap (>6 characters) remains enforced for plain inline decode,
        // while gallery export with `metadata:` round-trips all 8 characters.
        expect(NaiMultiCharacterPromptCodec.tryDecode(inline), isNull);
        final decoded = NaiPromptExportCodec.tryDecode(exported);
        expect(decoded, isNotNull);
        expect(decoded!.characterPrompts, characterPrompts);
        expect(decoded.characterNegativePrompts, characterNegativePrompts);
      },
    );
  });

  group('Seeded differential parity against frozen post-Wave-0B oracles', () {
    const pinnedPrompts = <String>[
      '',
      ' ',
      r'\',
      r'\\',
      r'\\\',
      r'a\,b, a\\,b, a\\\,b',
      '||a, b||, ||c, d||, ||unclosed, e',
      r'||a\||, ||b\\||, |||c, d||, ||e, f|||',
      '1.2::a, b::, +1.2 ::c, d::, -0.5::e, f::, .5::g, h::, 1.::i, j::',
      '1.2::||a, b||, (c, d)::, 1.2::unclosed, e',
      '(foo [bar), :(, :), )(, ((a), (a)), [unclosed, {a, b}, solo',
      '{cat} and {dog}, [{tag}], [[{tag}]], {a\\}, {a\\\\}',
      '1girl, negative(a, :), (b), \\(c\\)), ||negative(d)||, negative(||e), ||f||',
      '1girl, negative(  ), negative(unclosed, negative(x) suffix',
      '1.2::a:: b::, 0.9::1.05::iu::::, 1.20::cat, 0.80::dog::::',
      '/*disabled:a, b*/, /*disabled:unclosed, \\/*disabled:c*/, a /*disabled:d*/ b',
      '<3 long hair, a < b and c > d, <alias name> x y, <<a b>> c d, \\<a b> c',
      '<span title="a > b, c">x, y</span>, "q, r", <!-- a,b -->, 🐱, 中文，换行\n下个',
    ];

    test('PromptTagUtils differential parity (300 seeded trials)', () {
      checkProperty<String>(
        description: 'PromptTagUtils differential parity',
        pinnedExamples: pinnedPrompts,
        generate: _generateAdversarialPrompt,
        shrink: shrinkString,
        runs: 300,
        seed: 20261201,
        property: (prompt) {
          expect(
            PromptTagUtils.splitTopLevel(prompt),
            _RefPromptTagUtils.splitTopLevel(prompt),
            reason: 'splitTopLevel mismatch',
          );
          expect(
            PromptTagUtils.splitForDisplay(prompt),
            _RefPromptTagUtils.splitForDisplay(prompt),
            reason: 'splitForDisplay mismatch',
          );
          expect(
            PromptTagUtils.parseForDisplay(prompt),
            _RefPromptTagUtils.parseForDisplay(prompt),
            reason: 'parseForDisplay mismatch',
          );
        },
      );
    });

    test(
      'CharacterPromptBlockParser differential parity (300 seeded trials)',
      () {
        checkProperty<String>(
          description: 'CharacterPromptBlockParser.parse differential parity',
          pinnedExamples: pinnedPrompts,
          generate: _generateCharacterBlockPrompt,
          shrink: shrinkString,
          runs: 300,
          seed: 20261202,
          property: (source) {
            final actual = CharacterPromptBlockParser.parse(source);
            final expected = _RefCharacterPromptBlockParser.parse(source);
            expect(
              _serializeBlockResult(actual),
              _serializeBlockResult(expected),
            );
          },
        );

        checkProperty<(String, String)>(
          description: 'CharacterPromptBlockParser.compose differential parity',
          pinnedExamples: const [
            ('1girl', ':)'),
            ('1girl', ':('),
            ('1girl', r'smile \(evil\), :)'),
            ('1girl', r'bad\'),
            ('1girl, negative(a)', 'b, :)'),
            ('', ':)'),
          ],
          generate: (rng, size) => (
            _generateCharacterBlockPrompt(rng, size ~/ 2),
            _generateCharacterBlockPrompt(rng, size ~/ 2),
          ),
          runs: 200,
          seed: 20261203,
          property: (pair) {
            final (pos, neg) = pair;
            final actualComposed = CharacterPromptBlockParser.compose(
              positivePrompt: pos,
              negativePrompt: neg,
            );
            final expectedComposed = _RefCharacterPromptBlockParser.compose(
              positivePrompt: pos,
              negativePrompt: neg,
            );
            expect(actualComposed, expectedComposed);
            expect(
              _serializeBlockResult(
                CharacterPromptBlockParser.parse(actualComposed),
              ),
              _serializeBlockResult(
                _RefCharacterPromptBlockParser.parse(expectedComposed),
              ),
            );
          },
        );
      },
    );

    test('NaiPromptParser differential parity (300 seeded trials)', () {
      checkProperty<String>(
        description: 'NaiPromptParser differential parity',
        pinnedExamples: pinnedPrompts,
        generate: _generateAdversarialPrompt,
        shrink: shrinkString,
        runs: 300,
        seed: 20261204,
        property: (prompt) {
          expect(
            NaiPromptParser.splitSegments(prompt),
            _RefNaiPromptParser.splitSegments(prompt),
            reason: 'splitSegments mismatch',
          );
          expect(
            NaiPromptParser.stripWeightSyntax(prompt),
            _RefNaiPromptParser.stripWeightSyntax(prompt),
            reason: 'stripWeightSyntax mismatch',
          );
          final actualTags = NaiPromptParser.parse(prompt);
          final expectedTags = _RefNaiPromptParser.parse(prompt);
          expect(
            actualTags.map(_serializePromptTag).toList(),
            expectedTags.map(_serializePromptTag).toList(),
            reason: 'parse mismatch',
          );
        },
      );
    });

    test('PromptEditDocument differential parity (300 seeded trials)', () {
      checkProperty<String>(
        description: 'PromptEditDocument differential parity',
        pinnedExamples: pinnedPrompts,
        generate: _generateEditDocumentPrompt,
        shrink: shrinkString,
        runs: 300,
        seed: 20261205,
        property: (source) {
          final actualRoots = PromptEditDocument.parse(source);
          final expectedRoots = _RefPromptEditDocument.parse(source);
          expect(
            actualRoots.map(_serializeEditSpan).toList(),
            expectedRoots.map(_serializeEditSpan).toList(),
            reason: 'parse mismatch',
          );
          expect(
            PromptEditDocument.emphasisRanges(source, 0, source.length),
            _RefPromptEditDocument.emphasisRanges(source, 0, source.length),
            reason: 'emphasisRanges mismatch',
          );
          expect(
            PromptEditDocument.numericClosings(source),
            _RefPromptEditDocument.numericClosings(source),
            reason: 'numericClosings mismatch',
          );
          expect(
            PromptEditDocument.disabledRanges(source, allowIncomplete: true),
            _RefPromptEditDocument.disabledRanges(
              source,
              allowIncomplete: true,
            ),
            reason: 'disabledRanges mismatch',
          );

          // Compare effectiveText (both throwing FormatException or returning identical text).
          String? actualEffective;
          String? expectedEffective;
          Object? actualErr;
          Object? expectedErr;
          try {
            actualEffective = PromptEditDocument.effectiveText(source);
          } catch (e) {
            actualErr = e;
          }
          try {
            expectedEffective = _RefPromptEditDocument.effectiveText(source);
          } catch (e) {
            expectedErr = e;
          }
          expect(
            actualErr.runtimeType,
            expectedErr.runtimeType,
            reason: 'effectiveText exception parity',
          );
          expect(actualEffective, expectedEffective);

          // Check singleSelected parity on every parsed leaf's raw and edit spans.
          for (final leaf in expectedRoots.expand((r) => r.leaves)) {
            final actualFull = PromptEditDocument.singleSelected(
              source,
              leaf.start,
              leaf.end,
            );
            final expectedFull = _RefPromptEditDocument.singleSelected(
              source,
              leaf.start,
              leaf.end,
            );
            expect(
              actualFull == null ? null : _serializeEditSpan(actualFull),
              expectedFull == null ? null : _serializeEditSpan(expectedFull),
            );
            final actualEdit = PromptEditDocument.singleSelected(
              source,
              leaf.editStart,
              leaf.editEnd,
            );
            final expectedEdit = _RefPromptEditDocument.singleSelected(
              source,
              leaf.editStart,
              leaf.editEnd,
            );
            expect(
              actualEdit == null ? null : _serializeEditSpan(actualEdit),
              expectedEdit == null ? null : _serializeEditSpan(expectedEdit),
            );
          }
        },
      );
    });

    test('TextSpaceConverter differential parity (300 seeded trials)', () {
      checkProperty<String>(
        description: 'TextSpaceConverter differential parity',
        pinnedExamples: pinnedPrompts,
        generate: _generateAdversarialPrompt,
        shrink: shrinkString,
        runs: 300,
        seed: 20261206,
        property: (text) {
          expect(
            TextSpaceConverter.convert(
              text,
              protectChars: TextSpaceConverter.commaOnly,
            ),
            _RefTextSpaceConverter.convert(
              text,
              protectChars: TextSpaceConverter.commaOnly,
            ),
            reason: 'commaOnly mismatch',
          );
          expect(
            TextSpaceConverter.convert(
              text,
              protectChars: TextSpaceConverter.naiFormat,
            ),
            _RefTextSpaceConverter.convert(
              text,
              protectChars: TextSpaceConverter.naiFormat,
            ),
            reason: 'naiFormat mismatch',
          );
        },
      );
    });
  });
}

// ============================================================================
// Adversarial Prompt Generators
// ============================================================================

const _adversarialTokens = <String>[
  'a',
  'b',
  'cat',
  'long hair',
  'year_2025',
  ',',
  ', ',
  '，',
  '\n',
  '\r\n',
  ' ',
  '  ',
  '\u00a0',
  r'\',
  r'\\',
  r'\,',
  r'\|',
  r'\(',
  r'\)',
  r'\{',
  r'\}',
  '{',
  '}',
  '[',
  ']',
  '(',
  ')',
  '<',
  '>',
  '<3',
  '<alias name>',
  '|',
  '||',
  '::',
  ' ::',
  '1.2::',
  '-0.5::',
  '+2::',
  '.5::',
  '1.::',
  ':)',
  ':(',
  '🐱',
  '中文',
];

String _generateAdversarialPrompt(Random rng, int size) {
  final count = rng.nextInt(3 + (size ~/ 4));
  final buffer = StringBuffer();
  for (var i = 0; i < count; i++) {
    buffer.write(_adversarialTokens[rng.nextInt(_adversarialTokens.length)]);
  }
  return buffer.toString();
}

const _characterBlockTokens = <String>[
  ..._adversarialTokens,
  'negative(',
  'negative( ',
  'negative(bad)',
  'notnegative(',
  'suffix',
  '||a, negative(b)||',
];

String _generateCharacterBlockPrompt(Random rng, int size) {
  final count = rng.nextInt(3 + (size ~/ 4));
  final buffer = StringBuffer();
  for (var i = 0; i < count; i++) {
    buffer.write(
      _characterBlockTokens[rng.nextInt(_characterBlockTokens.length)],
    );
  }
  return buffer.toString();
}

const _editDocTokens = <String>[
  ..._adversarialTokens,
  'negative(',
  '/*disabled:',
  '*/',
  '/*disabled:x*/',
  r'\/*disabled:y*/',
  '"q, r"',
  "'s, t'",
  '<!-- c,d -->',
  '<span title="a > b, c">x, y</span>',
];

String _generateEditDocumentPrompt(Random rng, int size) {
  final count = rng.nextInt(3 + (size ~/ 4));
  final buffer = StringBuffer();
  for (var i = 0; i < count; i++) {
    buffer.write(_editDocTokens[rng.nextInt(_editDocTokens.length)]);
  }
  return buffer.toString();
}

// ============================================================================
// Canonical Serializers for Exact Field-by-Field Assertions
// ============================================================================

Map<String, Object?> _serializeBlockResult(
  CharacterPromptBlockParseResult result,
) => {
  'source': result.source,
  'positivePrompt': result.positivePrompt,
  'negativePrompt': result.negativePrompt,
  'issues': result.issues.map((i) => i.name).toList()..sort(),
  'blocks': [
    for (final b in result.blocks)
      {
        'range': [b.range.start, b.range.end],
        'keyword': [b.keywordRange.start, b.keywordRange.end],
        'open': [b.openingBoundaryRange.start, b.openingBoundaryRange.end],
        'content': [b.contentRange.start, b.contentRange.end],
        'close': [b.closingBoundaryRange.start, b.closingBoundaryRange.end],
      },
  ],
};

Map<String, Object?> _serializePromptTag(PromptTag tag) => {
  'text': tag.text,
  'weight': tag.weight,
  'rawSyntax': tag.rawSyntax,
  'syntaxType': tag.syntaxType.name,
};

Map<String, Object?> _serializeEditSpan(PromptEditSpan span) => {
  'start': span.start,
  'end': span.end,
  'raw': span.raw,
  'complete': span.complete,
  'contentStart': span.contentStart,
  'contentEnd': span.contentEnd,
  'editStart': span.editStart,
  'editEnd': span.editEnd,
  'label': span.label,
  'prefix': span.prefix,
  'suffix': span.suffix,
  'disabled': span.disabled,
  'children': span.children.map(_serializeEditSpan).toList(),
};

// ============================================================================
// Frozen Pre-Wave-3A Reference Oracles (Verbatim Baseline Snapshots)
// ============================================================================

abstract final class _RefPromptTagUtils {
  static final RegExp _numericWeightPrefix = RegExp(
    r'^[\(\[\{]*\s*[+-]?(?:\d+(?:\.\d+)?|\.\d+)\s*$',
  );
  static final RegExp _numericWeightGroup = RegExp(
    r'^[+-]?(?:\d+(?:\.\d+)?|\.\d+)\s*::([\s\S]*)::$',
  );

  static List<String> splitTopLevel(String prompt) {
    if (prompt.trim().isEmpty) return const [];
    final delta = _protectedDepthDelta(prompt);
    final tags = <String>[];
    var tokenStart = 0;
    var depth = 0;
    var escaped = false;

    void addTag(int end) {
      final tag = prompt.substring(tokenStart, end).trim();
      if (tag.isNotEmpty) tags.add(tag);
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

    final randomChoiceRanges = <(int, int)>[];
    int? openPipe;
    var escaped = false;
    for (var i = 0; i < length; i++) {
      final ch = prompt[i];
      if (escaped) {
        escaped = false;
        continue;
      }
      if (ch == r'\') {
        escaped = true;
        continue;
      }
      if (ch == '|' && i + 1 < length && prompt[i + 1] == '|') {
        if (openPipe == null) {
          openPipe = i;
        } else {
          final end = i + 2;
          randomChoiceRanges.add((openPipe, end));
          delta[openPipe]++;
          delta[end]--;
          openPipe = null;
        }
        i++;
      }
    }

    final openBrackets = <(String closeChar, int openIndex)>[];
    int? openNumericWeight;
    var segmentStart = 0;
    var rangeCursor = 0;
    escaped = false;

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

      final closing = switch (ch) {
        '(' => ')',
        '[' => ']',
        '{' => '}',
        _ => null,
      };
      if (closing != null) {
        openBrackets.add((closing, i));
        continue;
      }

      if (ch == ')' || ch == ']' || ch == '}') {
        final matchIndex = openBrackets.lastIndexWhere(
          (entry) => entry.$1 == ch,
        );
        if (matchIndex >= 0) {
          final openIndex = openBrackets[matchIndex].$2;
          delta[openIndex]++;
          delta[i + 1]--;
          openBrackets.removeRange(matchIndex, openBrackets.length);
        }
        continue;
      }

      if (ch == ',' || ch == '，' || ch == '\n') {
        segmentStart = i + 1;
      }
    }

    return delta;
  }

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
}

abstract final class _RefCharacterPromptBlockParser {
  static const _keyword = 'negative';

  static String compose({
    required String positivePrompt,
    required String negativePrompt,
  }) {
    final parsedPositive = parse(positivePrompt.trim());
    final positive = parsedPositive.positivePrompt;
    final negative = parsedPositive.mergeNegativePrompt(negativePrompt);

    if (negative.isEmpty) return positive;
    final encodedNegative = _encodeBlockContent(negative);
    if (positive.isEmpty) return '$_keyword($encodedNegative)';
    return '$positive, $_keyword($encodedNegative)';
  }

  static CharacterPromptBlockParseResult parse(String source) {
    if (source.isEmpty) {
      return const CharacterPromptBlockParseResult(
        source: '',
        positivePrompt: '',
        negativePrompt: '',
        blocks: [],
        issues: {},
      );
    }

    final blocks = <CharacterNegativeBlock>[];
    final issues = <CharacterPromptBlockIssue>{};
    var braceDepth = 0;
    var bracketDepth = 0;
    var parenDepth = 0;
    var index = 0;

    while (index < source.length) {
      if (_isEscaped(source, index)) {
        index++;
        continue;
      }

      if (source.startsWith('||', index)) {
        final closingPipe = _findClosingDoublePipe(source, index + 2);
        if (closingPipe != null) {
          index = closingPipe + 2;
          continue;
        }
      }

      if (braceDepth == 0 &&
          bracketDepth == 0 &&
          parenDepth == 0 &&
          _startsReservedBlock(source, index)) {
        final close = _findClosingParen(source, index + _keyword.length);
        if (close == null) {
          issues.add(CharacterPromptBlockIssue.unclosedBlock);
          index += _keyword.length + 1;
          continue;
        }
        if (!_hasClosingBoundary(source, close + 1)) {
          index++;
          continue;
        }

        final contentStart = index + _keyword.length + 1;
        final block = CharacterNegativeBlock(
          range: CharacterPromptSourceRange(index, close + 1),
          keywordRange: CharacterPromptSourceRange(
            index,
            index + _keyword.length,
          ),
          openingBoundaryRange: CharacterPromptSourceRange(
            index + _keyword.length,
            index + _keyword.length + 1,
          ),
          contentRange: CharacterPromptSourceRange(contentStart, close),
          closingBoundaryRange: CharacterPromptSourceRange(close, close + 1),
        );
        blocks.add(block);
        if (source.substring(contentStart, close).trim().isEmpty) {
          issues.add(CharacterPromptBlockIssue.emptyBlock);
        }
        index = close + 1;
        continue;
      }

      switch (source[index]) {
        case '{':
          braceDepth++;
        case '}':
          if (braceDepth > 0) braceDepth--;
        case '[':
          bracketDepth++;
        case ']':
          if (bracketDepth > 0) bracketDepth--;
        case '(':
          parenDepth++;
        case ')':
          if (parenDepth > 0) parenDepth--;
      }
      index++;
    }

    if (blocks.length > 1) {
      issues.add(CharacterPromptBlockIssue.repeatedBlock);
    }

    final negativeParts = blocks
        .map(
          (block) => _decodeBlockContent(
            source
                .substring(block.contentRange.start, block.contentRange.end)
                .trim(),
          ),
        )
        .where((part) => part.isNotEmpty)
        .toList(growable: false);

    return CharacterPromptBlockParseResult(
      source: source,
      positivePrompt: _removeBlocks(source, blocks),
      negativePrompt: negativeParts.join(', '),
      blocks: List.unmodifiable(blocks),
      issues: Set.unmodifiable(issues),
    );
  }

  static bool _startsReservedBlock(String source, int index) {
    final openingParen = index + _keyword.length;
    if (openingParen >= source.length ||
        !source.startsWith('$_keyword(', index)) {
      return false;
    }

    var previous = index - 1;
    while (previous >= 0 && _isHorizontalWhitespace(source[previous])) {
      previous--;
    }
    return previous < 0 ||
        source[previous] == ',' ||
        source[previous] == '\n' ||
        source[previous] == '\r';
  }

  static bool _hasClosingBoundary(String source, int index) {
    while (index < source.length && _isHorizontalWhitespace(source[index])) {
      index++;
    }
    return index == source.length ||
        source[index] == ',' ||
        source[index] == '\n' ||
        source[index] == '\r';
  }

  static int? _findClosingParen(String source, int openingParen) {
    var depth = 1;
    for (var index = openingParen + 1; index < source.length; index++) {
      if (_isEscaped(source, index)) continue;
      if (source[index] == '(') {
        depth++;
      } else if (source[index] == ')') {
        depth--;
        if (depth == 0) return index;
      }
    }
    return null;
  }

  static String _removeBlocks(
    String source,
    List<CharacterNegativeBlock> blocks,
  ) {
    if (blocks.isEmpty) return source;

    var result = source;
    for (final block in blocks.reversed) {
      var start = block.range.start;
      var end = block.range.end;

      while (start > 0 && _isHorizontalWhitespace(result[start - 1])) {
        start--;
      }
      if (start > 0 && result[start - 1] == ',') {
        start--;
      } else {
        while (end < result.length && _isHorizontalWhitespace(result[end])) {
          end++;
        }
        if (end < result.length && result[end] == ',') {
          end++;
          while (end < result.length && _isHorizontalWhitespace(result[end])) {
            end++;
          }
        }
      }
      result = result.replaceRange(start, end, '');
    }
    return result.trim();
  }

  static int? _findClosingDoublePipe(String source, int start) {
    for (var index = start; index + 1 < source.length; index++) {
      if (_isEscaped(source, index)) continue;
      if (source[index] == '|' && source[index + 1] == '|') {
        return index;
      }
    }
    return null;
  }

  static String _encodeBlockContent(String content) {
    final openIndices = <int>[];
    final unbalanced = <int>{};
    for (var i = 0; i < content.length; i++) {
      if (_isEscaped(content, i)) continue;
      if (content[i] == '(') {
        openIndices.add(i);
      } else if (content[i] == ')') {
        if (openIndices.isNotEmpty) {
          openIndices.removeLast();
        } else {
          unbalanced.add(i);
        }
      }
    }
    unbalanced.addAll(openIndices);

    var encoded = content;
    if (unbalanced.isNotEmpty) {
      final buffer = StringBuffer();
      for (var i = 0; i < content.length; i++) {
        if (unbalanced.contains(i)) {
          buffer.write(r'\');
        }
        buffer.write(content[i]);
      }
      encoded = buffer.toString();
    }
    if (_isEscaped(encoded, encoded.length)) {
      encoded = '$encoded ';
    }
    return encoded;
  }

  static String _decodeBlockContent(String content) {
    final escapedOpens = <int>[];
    final stripBackslashAt = <int>{};
    for (var i = 0; i < content.length; i++) {
      if (!_isEscaped(content, i)) continue;
      if (content[i] == '(') {
        escapedOpens.add(i);
      } else if (content[i] == ')') {
        if (escapedOpens.isNotEmpty) {
          escapedOpens.removeLast();
        } else {
          stripBackslashAt.add(i - 1);
        }
      }
    }
    for (final open in escapedOpens) {
      stripBackslashAt.add(open - 1);
    }
    if (stripBackslashAt.isEmpty) return content;

    final buffer = StringBuffer();
    for (var i = 0; i < content.length; i++) {
      if (!stripBackslashAt.contains(i)) {
        buffer.write(content[i]);
      }
    }
    return buffer.toString();
  }

  static bool _isEscaped(String source, int index) {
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

  static bool _isHorizontalWhitespace(String value) =>
      value == ' ' || value == '\t' || value == '\f' || value == '\u00a0';
}

abstract final class _RefNaiPromptParser {
  static const double weightStep = 0.05;
  static final RegExp _numericWeightPrefixPattern = RegExp(
    r'^(-?\d+\.?\d*)::(.+?)(?:::)?$',
  );

  static List<PromptTag> parse(String prompt) {
    if (prompt.trim().isEmpty) return [];

    final tags = <PromptTag>[];
    final segments = splitSegments(prompt);
    double? activeNumericWeight;

    for (final segment in segments) {
      final trimmed = segment.trim();
      if (trimmed.isEmpty) continue;

      final openNumericMatch = _numericWeightPrefixPattern.firstMatch(trimmed);
      if (openNumericMatch != null) {
        final parsedWeight = double.tryParse(openNumericMatch.group(1)!);
        if (parsedWeight != null && parsedWeight.isFinite) {
          final closesHere = trimmed.endsWith('::');
          final body = openNumericMatch.group(2)!.trim();
          activeNumericWeight = closesHere ? null : parsedWeight;
          if (body.isNotEmpty) {
            tags.add(
              PromptTag.create(
                text: body,
                weight: parsedWeight,
                rawSyntax: trimmed,
                syntaxType: WeightSyntaxType.numeric,
              ),
            );
          }
          continue;
        }
      }

      if (activeNumericWeight != null) {
        final closesHere = trimmed.endsWith('::');
        final body = closesHere
            ? trimmed.substring(0, trimmed.length - 2).trim()
            : trimmed;
        final inheritedWeight = activeNumericWeight;
        if (closesHere) {
          activeNumericWeight = null;
        }
        if (body.isNotEmpty) {
          tags.add(
            PromptTag.create(
              text: body,
              weight: inheritedWeight,
              rawSyntax: trimmed,
              syntaxType: WeightSyntaxType.numeric,
            ),
          );
        }
        continue;
      }

      final tag = _parseSegment(trimmed);
      if (tag != null) {
        tags.add(tag);
      }
    }

    return tags;
  }

  static List<String> splitSegments(String prompt) {
    final segments = <String>[];
    final buffer = StringBuffer();
    var braceDepth = 0;
    var bracketDepth = 0;
    var parenDepth = 0;
    var inPipe = false;

    for (var i = 0; i < prompt.length; i++) {
      final char = prompt[i];

      if (char == '\\' && i + 1 < prompt.length) {
        buffer
          ..write(char)
          ..write(prompt[i + 1]);
        i++;
        continue;
      }

      if (char == '{') {
        braceDepth++;
      } else if (char == '}' && braceDepth > 0) {
        braceDepth--;
      } else if (char == '[') {
        bracketDepth++;
      } else if (char == ']' && bracketDepth > 0) {
        bracketDepth--;
      } else if (char == '(') {
        parenDepth++;
      } else if (char == ')' && parenDepth > 0) {
        parenDepth--;
      }

      if (char == '|' && i + 1 < prompt.length && prompt[i + 1] == '|') {
        inPipe = !inPipe;
        buffer.write('||');
        i++;
        continue;
      }

      if (char == ',' &&
          braceDepth == 0 &&
          bracketDepth == 0 &&
          parenDepth == 0 &&
          !inPipe) {
        final segment = buffer.toString().trim();
        if (segment.isNotEmpty) {
          segments.add(segment);
        }
        buffer.clear();
      } else {
        buffer.write(char);
      }
    }

    final lastSegment = buffer.toString().trim();
    if (lastSegment.isNotEmpty) {
      segments.add(lastSegment);
    }

    return segments;
  }

  static String stripWeightSyntax(String segment) {
    final trimmed = segment.trim();
    if (trimmed.isEmpty) return trimmed;
    return _extractWeight(trimmed).$1.trim();
  }

  static PromptTag? _parseSegment(String segment) {
    if (segment.isEmpty) return null;
    final (rawText, weight, syntaxType) = _extractWeight(segment);
    final text = rawText.trim();
    if (text.isEmpty) return null;
    return PromptTag.create(
      text: text,
      weight: weight,
      rawSyntax: segment,
      syntaxType: syntaxType,
    );
  }

  static (String, double, WeightSyntaxType) _extractWeight(String text) {
    var weight = 1.0;
    var processedText = text;
    var syntaxType = WeightSyntaxType.none;

    final naiWeightMatch = _numericWeightPrefixPattern.firstMatch(text);
    if (naiWeightMatch != null) {
      final weightValue = double.tryParse(naiWeightMatch.group(1)!);
      if (weightValue != null) {
        weight = weightValue;
        processedText = naiWeightMatch.group(2)!.trim();
        return (processedText, weight, WeightSyntaxType.numeric);
      }
    }

    if (text.endsWith('::')) {
      processedText = text.substring(0, text.length - 2).trim();
      if (processedText.isNotEmpty) {
        return (processedText, 1.0, WeightSyntaxType.none);
      }
    }

    var netLayers = 0;
    var hasBracketWrapper = false;
    while (true) {
      if (_isEnclosingPair(processedText, '{', '}')) {
        netLayers++;
        hasBracketWrapper = true;
        processedText = processedText.substring(1, processedText.length - 1);
      } else if (_isEnclosingPair(processedText, '[', ']')) {
        netLayers--;
        hasBracketWrapper = true;
        processedText = processedText.substring(1, processedText.length - 1);
      } else {
        break;
      }
    }

    if (hasBracketWrapper) {
      weight = 1.0 + (netLayers * weightStep);
      syntaxType = netLayers == 0
          ? WeightSyntaxType.none
          : WeightSyntaxType.bracket;
    }

    return (
      processedText.trim(),
      weight.clamp(PromptTag.minWeight, PromptTag.maxWeight),
      syntaxType,
    );
  }

  static bool _isEnclosingPair(String text, String open, String close) {
    if (text.length < 2 || !text.startsWith(open) || !text.endsWith(close)) {
      return false;
    }
    var depth = 0;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == r'\' && i + 1 < text.length) {
        i++;
        continue;
      }
      if (char == open) {
        depth++;
      } else if (char == close) {
        depth--;
        if (depth == 0) {
          return i == text.length - 1;
        }
      }
    }
    return false;
  }
}

abstract final class _RefPromptEditDocument {
  static const disabledPrefix = '/*disabled:';
  static final _numericOpening = RegExp(r'-?(?:\d+(?:\.\d*)?|\.\d+)::');
  static final _stackedWeight = RegExp(r'^-?(?:\d+(?:\.\d*)?|\.\d+)$');
  static final _bracketShell = RegExp(r'^[\{\[]+$');

  static int disabledEnd(String source, int start) {
    for (var i = start + disabledPrefix.length; i < source.length - 1; i++) {
      if (source[i] == r'\') {
        i++;
        continue;
      }
      if (source.startsWith('*/', i)) return i + 2;
    }
    return -1;
  }

  static List<(int, int)> disabledRanges(
    String source, {
    bool allowIncomplete = false,
  }) {
    final ranges = <(int, int)>[];
    for (var i = 0; i < source.length; i++) {
      if (source[i] == r'\') {
        i++;
        continue;
      }
      if (!source.startsWith(disabledPrefix, i)) continue;
      final end = disabledEnd(source, i);
      if (end < 0 && !allowIncomplete) {
        throw FormatException('Unclosed disabled prompt fragment', source, i);
      }
      ranges.add((i, end < 0 ? source.length : end));
      i = ranges.last.$2 - 1;
    }
    return ranges;
  }

  static List<PromptEditSpan> parse(String source) =>
      _parse(source, 0, source.length);

  static List<PromptEditSpan> _parse(String source, int lower, int upper) {
    final spans = <PromptEditSpan>[];
    var start = lower;
    final stack = <String>[];
    final skipper = _RefStructureSkipper(source, upper);
    var complete = true;
    void append(int end) {
      var left = start;
      var right = end;
      while (left < right && source[left].trim().isEmpty) {
        left++;
      }
      while (right > left && source[right - 1].trim().isEmpty) {
        right--;
      }
      if (left < right) {
        spans.add(
          _span(
            source,
            left,
            right,
            complete && stack.isEmpty && !skipper.insidePipe,
          ),
        );
      }
      start = end + 1;
      complete = true;
    }

    for (var i = lower; i < upper; i++) {
      final resume = skipper.skip(i);
      if (resume == _RefStructureSkipper.unterminated) {
        complete = false;
        break;
      }
      if (resume != null) {
        i = resume - 1;
        continue;
      }
      final char = source[i];
      final numeric = _numericOpeningAt(source, i, lower);
      if (numeric != null) {
        if (!stack.contains('::')) stack.add('::');
        i = numeric.end - 1;
        continue;
      }
      if (source.startsWith('::', i) &&
          stack.isNotEmpty &&
          stack.last == '::') {
        stack.removeLast();
        i++;
        continue;
      }
      if ('{[('.contains(char)) stack.add(char);
      if ('}])'.contains(char)) {
        if (stack.isEmpty || '{[('.indexOf(stack.last) != '}])'.indexOf(char)) {
          complete = false;
        } else {
          stack.removeLast();
        }
      }
      if ((char == ',' || char == '\n') && stack.isEmpty) append(i);
    }
    append(upper);
    return spans;
  }

  static PromptEditSpan _span(
    String source,
    int start,
    int end,
    bool complete,
  ) {
    final raw = source.substring(start, end);
    if (!complete || raw.startsWith(disabledPrefix)) {
      return PromptEditSpan(start, end, raw, complete: complete);
    }
    var innerStart = start;
    var innerEnd = end;
    final numeric = _numericOpening.matchAsPrefix(source, start);
    if (numeric != null &&
        raw.endsWith('::') &&
        !_hasUnmatchedNumericClose(source, numeric.end, end - 2)) {
      innerStart = numeric.end;
      innerEnd -= 2;
    } else if ((raw.startsWith('{') && raw.endsWith('}')) ||
        (raw.startsWith('[') && raw.endsWith(']'))) {
      innerStart++;
      innerEnd--;
    } else if (raw.startsWith('negative(') && raw.endsWith(')')) {
      innerStart += 'negative('.length;
      innerEnd--;
    }
    if (innerStart == start || innerStart >= innerEnd) {
      return PromptEditSpan(start, end, raw);
    }
    final children = _parse(source, innerStart, innerEnd);
    if (children.any((child) => !child.complete)) {
      return PromptEditSpan(start, end, raw);
    }
    if (children.length == 1 &&
        _bracketShell.hasMatch(raw.substring(0, innerStart - start)) &&
        _bracketShell.hasMatch(children.single.prefix)) {
      final child = children.single;
      return PromptEditSpan(
        start,
        end,
        raw,
        children: child.children,
        contentStart: child.editStart,
        contentEnd: child.editEnd,
      );
    }
    if (children.length == 1 &&
        children.single.children.isEmpty &&
        !raw.startsWith('negative(') &&
        !children.single.disabled) {
      return PromptEditSpan(
        start,
        end,
        raw,
        contentStart: children.single.editStart,
        contentEnd: children.single.editEnd,
      );
    }
    return PromptEditSpan(
      start,
      end,
      raw,
      children: children,
      contentStart: innerStart,
      contentEnd: innerEnd,
    );
  }

  static List<(int, int)> emphasisRanges(String source, int lower, int upper) {
    final ranges = <(int, int)>[];
    final brackets = <(int, String)>[];
    final skipper = _RefStructureSkipper(source, upper);
    int? numeric;
    for (var i = lower; i < upper; i++) {
      final resume = skipper.skip(i);
      if (resume == _RefStructureSkipper.unterminated) break;
      if (resume != null) {
        i = resume - 1;
        continue;
      }
      final opening = _numericOpeningAt(source, i, lower);
      if (opening != null && opening.end <= upper) {
        if (numeric != null) ranges.add((numeric, i));
        numeric = i;
        i = opening.end - 1;
        continue;
      }
      if (numeric != null && i + 1 < upper && source.startsWith('::', i)) {
        ranges.add((numeric, i + 2));
        numeric = null;
        i++;
        continue;
      }
      final char = source[i];
      if (char == '{' || char == '[') brackets.add((i, char));
      if ((char == '}' || char == ']') &&
          brackets.isNotEmpty &&
          brackets.last.$2 == (char == '}' ? '{' : '[')) {
        final open = brackets.removeLast().$1;
        if (ranges.isNotEmpty &&
            ranges.last == (open + 1, i) &&
            '{['.contains(source[open + 1])) {
          ranges.removeLast();
        }
        ranges.add((open, i + 1));
      }
    }
    return ranges;
  }

  static List<(int, int)> numericClosings(String source) {
    final closings = <(int, int)>[];
    final skipper = _RefStructureSkipper(source, source.length);
    int? contentStart;
    for (var i = 0; i < source.length; i++) {
      final resume = skipper.skip(i);
      if (resume == _RefStructureSkipper.unterminated) break;
      if (resume != null) {
        i = resume - 1;
        continue;
      }
      final opening = _numericOpeningAt(source, i, 0);
      if (opening != null) {
        contentStart = opening.end;
        i = opening.end - 1;
        continue;
      }
      if (!source.startsWith('::', i)) continue;
      final start = contentStart;
      if (start != null &&
          _stackedWeight.hasMatch(source.substring(start, i))) {
        contentStart = i + 2;
      } else {
        if (start != null) closings.add((start, i));
        contentStart = null;
      }
      i++;
    }
    return closings;
  }

  static bool _hasUnmatchedNumericClose(String source, int lower, int upper) {
    final skipper = _RefStructureSkipper(source, upper);
    var numericDepth = 0;
    for (var i = lower; i < upper; i++) {
      final resume = skipper.skip(i);
      if (resume == _RefStructureSkipper.unterminated) return false;
      if (resume != null) {
        i = resume - 1;
        continue;
      }
      final opening =
          _numericOpeningAt(source, i, lower) ??
          (i >= lower + 2 && source.startsWith('::', i - 2)
              ? _numericOpening.matchAsPrefix(source, i)
              : null);
      if (opening != null && opening.end <= upper) {
        numericDepth++;
        i = opening.end - 1;
        continue;
      }
      if (i + 1 < upper && source.startsWith('::', i)) {
        if (numericDepth == 0) return true;
        numericDepth--;
        i++;
      }
    }
    return false;
  }

  static Match? _numericOpeningAt(String source, int index, int lower) {
    if (index > lower &&
        source[index - 1].trim().isNotEmpty &&
        !'{[,'.contains(source[index - 1])) {
      return null;
    }
    return _numericOpening.matchAsPrefix(source, index);
  }

  static PromptEditSpan? singleSelected(String source, int start, int end) {
    if (start < 0 || end > source.length || start >= end) return null;
    while (start < end && source[start].trim().isEmpty) {
      start++;
    }
    while (end > start && source[end - 1].trim().isEmpty) {
      end--;
    }
    for (final root in parse(source)) {
      for (final leaf in root.leaves) {
        if (leaf.complete &&
            ((start == leaf.start && end == leaf.end) ||
                (start == leaf.editStart && end == leaf.editEnd))) {
          return leaf;
        }
      }
    }
    return null;
  }

  static String effectiveText(String source) {
    final markers = disabledRanges(source);
    if (markers.isEmpty) return source;
    final ranges = <(int, int)>[];
    bool excluded(PromptEditSpan span) =>
        span.disabled ||
        (span.children.isNotEmpty && span.children.every(excluded));
    void visit(List<PromptEditSpan> siblings) {
      for (var i = 0; i < siblings.length; i++) {
        if (!excluded(siblings[i])) {
          visit(siblings[i].children);
          continue;
        }
        final first = i;
        while (i + 1 < siblings.length && excluded(siblings[i + 1])) {
          i++;
        }
        final start = i + 1 == siblings.length && first > 0
            ? siblings[first - 1].end
            : siblings[first].start;
        final end = i + 1 < siblings.length
            ? siblings[i + 1].start
            : siblings[i].end;
        ranges.add((start, end));
      }
    }

    visit(parse(source));
    ranges.addAll(
      markers
          .where(
            (marker) => !ranges.any(
              (range) => range.$1 <= marker.$1 && range.$2 >= marker.$2,
            ),
          )
          .toList(),
    );
    ranges.sort((a, b) => a.$1.compareTo(b.$1));
    final result = StringBuffer();
    var cursor = 0;
    for (final range in ranges) {
      if (range.$1 > cursor) result.write(source.substring(cursor, range.$1));
      if (range.$2 > cursor) cursor = range.$2;
    }
    result.write(source.substring(cursor));
    return result.toString();
  }
}

final class _RefStructureSkipper {
  _RefStructureSkipper(this._source, this._upper);

  static const unterminated = -1;

  final String _source;
  final int _upper;
  bool _insidePipe = false;

  bool get insidePipe => _insidePipe;

  int? skip(int index) {
    final source = _source;
    if (source[index] == r'\') return index + 2;
    if (source.startsWith(_RefPromptEditDocument.disabledPrefix, index)) {
      final end = _RefPromptEditDocument.disabledEnd(source, index);
      return end < 0 ? unterminated : end;
    }
    final literalEnd = PromptLiteralScanner.endAt(source, index, _upper);
    if (literalEnd != null) return literalEnd;
    if (source.startsWith('||', index)) {
      _insidePipe = !_insidePipe;
      return index + 2;
    }
    return _insidePipe ? index + 1 : null;
  }
}

abstract final class _RefTextSpaceConverter {
  static String convert(
    String text, {
    Set<String> protectChars = TextSpaceConverter.commaOnly,
  }) {
    if (text.isEmpty) return text;

    final chars = text.split('');
    final length = chars.length;
    final prevNonSpaceIdx = List<int>.filled(length, -1);
    final nextNonSpaceIdx = List<int>.filled(length, -1);

    var lastNonSpaceIdx = -1;
    for (var i = 0; i < length; i++) {
      prevNonSpaceIdx[i] = lastNonSpaceIdx;
      if (chars[i] != ' ') lastNonSpaceIdx = i;
    }

    lastNonSpaceIdx = -1;
    for (var i = length - 1; i >= 0; i--) {
      nextNonSpaceIdx[i] = lastNonSpaceIdx;
      if (chars[i] != ' ') lastNonSpaceIdx = i;
    }

    final inAngleBracket = List<bool>.filled(length, false);
    final angleDelta = List<int>.filled(length + 1, 0);
    final openAngles = <int>[];
    for (var i = 0; i < length; i++) {
      if (chars[i] == '<') {
        openAngles.add(i);
      } else if (chars[i] == '>' && openAngles.isNotEmpty) {
        final start = openAngles.removeLast();
        angleDelta[start]++;
        angleDelta[i + 1]--;
      }
    }
    var angleDepth = 0;
    for (var i = 0; i < length; i++) {
      angleDepth += angleDelta[i];
      inAngleBracket[i] = angleDepth > 0;
    }

    final result = StringBuffer();
    for (var i = 0; i < length; i++) {
      final char = chars[i];
      if (char != ' ') {
        result.write(char);
        continue;
      }
      final prevIdx = prevNonSpaceIdx[i];
      final nextIdx = nextNonSpaceIdx[i];
      if (inAngleBracket[i]) {
        result.write(' ');
        continue;
      }
      final shouldPreserve =
          (prevIdx >= 0 && _endsWithAny(text, prevIdx + 1, protectChars)) ||
          (nextIdx >= 0 && _startsWithAny(text, nextIdx, protectChars));
      result.write(shouldPreserve ? ' ' : '_');
    }

    return result.toString();
  }

  static bool _endsWithAny(String text, int end, Set<String> tokens) =>
      tokens.any(
        (token) =>
            end >= token.length && text.startsWith(token, end - token.length),
      );

  static bool _startsWithAny(String text, int start, Set<String> tokens) =>
      tokens.any((token) => text.startsWith(token, start));
}
