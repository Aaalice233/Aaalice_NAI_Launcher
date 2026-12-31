import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/step_progress.dart';

void main() {
  test('steps add up for the listener of their own operation', () async {
    final first = <int>[];
    final second = <int>[];
    Future<void> work(List<int> counts) async {
      for (final count in counts) {
        await Future<void>.delayed(Duration.zero);
        StepProgress.add(count);
      }
    }

    await Future.wait([
      StepProgress.listen(first.add, () async {
        await work([1, 1]);
        await work([16, 2]);
      }),
      StepProgress.listen(second.add, () => work([3, 4])),
      work([5]),
    ]);

    expect(first, [1, 2, 18, 20]);
    expect(second, [3, 7]);
  });
}
