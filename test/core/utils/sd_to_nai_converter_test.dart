import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/sd_to_nai_converter.dart';

void main() {
  group('SdToNaiConverter', () {
    test(
      'should not treat tag names with trailing parenthetical qualifiers as SD weights',
      () {
        expect(
          SdToNaiConverter.convert('summer dress (blue_archive)'),
          equals('summer dress (blue_archive)'),
        );
      },
    );

    test('should preserve inline parenthetical qualifiers with spaces', () {
      expect(
        SdToNaiConverter.convert('summer dress (blue archive)'),
        equals('summer dress (blue archive)'),
      );
      expect(
        SdToNaiConverter.convert('artist name (fate grand order)'),
        equals('artist name (fate grand order)'),
      );
      expect(
        SdToNaiConverter.convert('preset tag (1.2)'),
        equals('preset tag (1.2)'),
      );
    });

    test(
      'should preserve bare brackets while converting explicit SD weights',
      () {
        expect(
          SdToNaiConverter.convert(
            'summer dress (blue archive), (cinematic lighting), '
            '[bad anatomy], (dramatic shadows:1.25)',
          ),
          equals(
            'summer dress (blue archive), (cinematic lighting), '
            '[bad anatomy], 1.25::dramatic shadows::',
          ),
        );
      },
    );

    test('should preserve standalone NAI-compatible brackets', () {
      expect(
        SdToNaiConverter.convert('(masterpiece)'),
        equals('(masterpiece)'),
      );
      expect(
        SdToNaiConverter.convert('[bad anatomy]'),
        equals('[bad anatomy]'),
      );
      expect(
        SdToNaiConverter.convert('((masterpiece))'),
        equals('((masterpiece))'),
      );
    });

    test('should preserve spaces when only converting SD syntax', () {
      expect(
        SdToNaiConverter.convert('(cinematic lighting:1.3)'),
        equals('1.3::cinematic lighting::'),
      );
    });

    test('should unescape escaped parentheses without SD weights', () {
      expect(
        SdToNaiConverter.convert(r'\(literal parentheses\)'),
        equals('(literal parentheses)'),
      );
    });

    test('should unescape escaped parentheses when NAI syntax is present', () {
      expect(
        SdToNaiConverter.convert(r'1.2::tag::, \(literal\)'),
        equals('1.2::tag::, (literal)'),
      );
    });

    test('should convert SD weights when NAI numeric syntax is present', () {
      expect(
        SdToNaiConverter.convert(
          '1.2::masterpiece::, (cinematic lighting:1.3), [bad anatomy]',
        ),
        equals('1.2::masterpiece::, 1.3::cinematic lighting::, [bad anatomy]'),
      );
    });

    test('should convert SD weights when NAI brace syntax is present', () {
      expect(
        SdToNaiConverter.convert('{best quality}, (cinematic lighting:1.3)'),
        equals('{best quality}, 1.3::cinematic lighting::'),
      );
    });

    test('should unescape escaped parentheses while converting SD weights', () {
      expect(
        SdToNaiConverter.convert(r'\(literal\), (cinematic lighting:1.3)'),
        equals('(literal), 1.3::cinematic lighting::'),
      );
    });

    test('should only detect explicit bracket weights as SD syntax', () {
      expect(SdToNaiConverter.hasSDWeightSyntax('(masterpiece)'), isFalse);
      expect(SdToNaiConverter.hasSDWeightSyntax('[bad anatomy]'), isFalse);
      expect(SdToNaiConverter.hasSDWeightSyntax('(masterpiece:1.2)'), isTrue);
      expect(SdToNaiConverter.hasSDWeightSyntax('[bad anatomy:0.8]'), isTrue);
      expect(SdToNaiConverter.hasSDWeightSyntax('(red hair:.5)'), isTrue);
      expect(SdToNaiConverter.hasSDWeightSyntax('(tag:-.5)'), isTrue);
      expect(SdToNaiConverter.hasSDWeightSyntax('((red hair):1.2)'), isTrue);
    });

    test('should convert leading-decimal and nested explicit weights', () {
      expect(
        SdToNaiConverter.convert('(red hair:.5)'),
        equals('0.5::red hair::'),
      );
      expect(SdToNaiConverter.convert('(tag:-.5)'), equals('-0.5::tag::'));
      expect(
        SdToNaiConverter.convert('((red hair):1.2)'),
        equals('1.2::(red hair)::'),
      );
    });

    test('should convert explicit square-bracket weights', () {
      expect(
        SdToNaiConverter.convert('[bad anatomy:0.8]'),
        equals('0.8::bad anatomy::'),
      );
    });

    test('rejects NaN, Infinity, and exponential weights instead of emitting invalid NAI weights', () {
      for (final input in const [
        '(cat:NaN)',
        '(cat:Infinity)',
        '(cat:-Infinity)',
        '(cat:+Infinity)',
        '[cat:NaN]',
        '[cat:Infinity]',
        '(cat:1e25)',
        '(cat:1e309)',
        '(cat:9999999999999999999999)',
      ]) {
        expect(
          SdToNaiConverter.hasSDWeightSyntax(input),
          isFalse,
          reason: 'input=$input',
        );
        final converted = SdToNaiConverter.convert(input);
        expect(converted, equals(input), reason: 'input=$input');
        expect(converted, isNot(contains('NaN::')), reason: 'input=$input');
        expect(converted, isNot(contains('Infinity::')), reason: 'input=$input');
      }

      expect(
        SdToNaiConverter.convert('(cat:NaN), (dog:1.2), (bird:Infinity)'),
        equals('(cat:NaN), 1.2::dog::, (bird:Infinity)'),
      );
    });

    test('unescapes literal backslashes only once when converting SD weights', () {
      expect(
        SdToNaiConverter.convert(r'a\\\(b\), (c:1.5)'),
        equals(r'a\(b), 1.5::c::'),
      );
      expect(
        SdToNaiConverter.convert(r'(foo\\\\bar:1.5)'),
        equals(r'1.5::foo\\bar::'),
      );
    });

    test('seeded property: convert never emits non-finite or scientific weight prefixes', () {
      const seed = 20260404;
      final random = Random(seed);
      final invalidWeightPrefix = RegExp(
        r'(?:NaN|Infinity|[+-]?\d+(?:\.\d+)?[eE][+-]?\d+)::',
      );
      const weights = [
        'NaN',
        'Infinity',
        '-Infinity',
        '+Infinity',
        '1e25',
        '1e-3',
        '9999999999999999999999',
        '1.2',
        '0.85',
        '.5',
        '-.5',
        '2',
        'abc',
      ];
      const subjects = ['cat', '1girl', 'blue eyes', r'a\\b', r'foo\(bar\)'];

      for (var trial = 0; trial < 250; trial++) {
        final parts = List.generate(1 + random.nextInt(4), (_) {
          final open = random.nextBool() ? '(' : '[';
          final close = open == '(' ? ')' : ']';
          final subj = subjects[random.nextInt(subjects.length)];
          final w = weights[random.nextInt(weights.length)];
          return '$open$subj:$w$close';
        });
        final input = parts.join(', ');
        final converted = SdToNaiConverter.convert(input);
        expect(
          invalidWeightPrefix.hasMatch(converted),
          isFalse,
          reason: 'seed=$seed trial=$trial input=$input converted=$converted',
        );
      }
    });
  });
}
