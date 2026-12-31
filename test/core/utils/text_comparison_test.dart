import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/text_comparison.dart';

/// Writes differing parts in brackets.
(String, String) compare(String left, String right) {
  final comparison = TextComparison(left, right);
  String marked(List<ComparedText> parts) => [
    for (final part in parts) part.differs ? '[${part.text}]' : part.text,
  ].join();
  return (marked(comparison.left), marked(comparison.right));
}

void main() {
  test('marks the tags only one version has', () {
    expect(
      compare(
        'soft lighting, lens flare, blurry background',
        'soft lighting, rim light, depth of field, blurry background',
      ),
      (
        'soft lighting, [lens flare], blurry background',
        'soft lighting, [rim light, depth of field], blurry background',
      ),
    );
  });

  test('separators and line breaks between equal tags do not matter', () {
    expect(compare('a, b,\nc', 'a，b、 c'), ('a, b,\nc', 'a，b、 c'));
    expect(compare('a, b', 'a, b, c'), ('a, b', 'a, b, [c]'));
    expect(compare('x, a, b', 'a, b'), ('[x], a, b', 'a, b'));
  });

  test('a moved tag is marked in both places', () {
    expect(compare('a, b, c, d', 'b, c, d, a'), (
      '[a], b, c, d',
      'b, c, d, [a]',
    ));
  });

  test('marks nothing when the versions have nothing in common', () {
    expect(compare('sun', 'moon, stars'), ('sun', 'moon, stars'));
    expect(compare('', 'moon'), ('', 'moon'));
    expect(compare('', ''), ('', ''));
  });

  test('keeps every character of both versions', () {
    const left = ' 1.2::a::, ,\n\n{b}, c |\nd,, ';
    const right = ',a, {b},c\n|d';
    final comparison = TextComparison(left, right);
    expect(comparison.left.map((part) => part.text).join(), left);
    expect(comparison.right.map((part) => part.text).join(), right);
  });

  test('very long prompts are compared in no time', () {
    String prompt(int shift) => [
      for (var index = 0; index < 6000; index++) 'tag ${index * shift}',
    ].join(', ');
    final watch = Stopwatch()..start();
    final comparison = TextComparison(prompt(1), prompt(2));
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    expect(comparison.left.first.text, 'tag 0, ');
    expect(comparison.left.last.differs, isTrue);
  });
}
