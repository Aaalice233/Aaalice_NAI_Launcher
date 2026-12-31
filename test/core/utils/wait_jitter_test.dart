import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/wait_jitter.dart';

void main() {
  test('按随机系数加长，最多两成', () {
    const wait = Duration(seconds: 5);

    expect(WaitJitter.lengthen(wait, 0), wait);
    expect(WaitJitter.lengthen(wait, 0.5), const Duration(milliseconds: 5500));
    expect(WaitJitter.longest(wait), const Duration(seconds: 6));
  });

  test('任意随机值都不短于原时长，也不超过最长时长', () {
    final random = Random(1);
    for (var i = 0; i < 1000; i++) {
      final wait = Duration(seconds: 1 + random.nextInt(3600));
      expect(
        WaitJitter.lengthen(wait, random.nextDouble()),
        allOf(
          greaterThanOrEqualTo(wait),
          lessThanOrEqualTo(WaitJitter.longest(wait)),
        ),
      );
    }
  });
}
