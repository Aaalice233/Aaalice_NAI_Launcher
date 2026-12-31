import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/step_progress.dart';

void main() {
  test('reports reach the listener of their own operation', () async {
    final first = <(int, int)>[];
    final second = <(int, int)>[];
    Future<void> work(int total) async {
      for (var completed = 1; completed <= total; completed++) {
        await Future<void>.delayed(Duration.zero);
        StepProgress.report(completed, total);
      }
    }

    await Future.wait([
      StepProgress.listen((completed, total) {
        first.add((completed, total));
      }, () => work(3)),
      StepProgress.listen((completed, total) {
        second.add((completed, total));
      }, () => work(2)),
      work(5),
    ]);

    expect(first, [(1, 3), (2, 3)]);
    expect(second, [(1, 2)]);
  });
}
