import 'dart:async';

import 'package:nai_launcher/core/cloud_sync/outage_wait.dart';

/// Time that passes only while something sleeps, so that minutes take no time.
class VirtualClock {
  Duration now = Duration.zero;
  final List<({Duration due, Completer<void> awake})> _sleepers = [];
  bool _isAdvancing = false;

  OutageWait outageWait({void Function(bool isWaiting)? onChanged}) =>
      OutageWait(onChanged: onChanged, elapsed: () => now, sleep: sleep);

  Future<void> sleep(Duration duration) {
    final awake = Completer<void>();
    _sleepers.add((due: now + duration, awake: awake));
    unawaited(_advance());
    return awake.future;
  }

  /// Lets other requests of the operation get through until [request] ends.
  Future<T> amongOthers<T>(
    OutageWait outage,
    Future<T> request, {
    Duration every = const Duration(milliseconds: 500),
  }) async {
    var hasEnded = false;
    final ending = request.whenComplete(() => hasEnded = true);
    unawaited(ending.then<void>((_) {}, onError: (_) {}));
    while (!hasEnded) {
      await sleep(every);
      outage.recordAnswer();
    }
    return ending;
  }

  Future<void> _advance() async {
    if (_isAdvancing) return;
    _isAdvancing = true;
    while (_sleepers.isNotEmpty) {
      // Everything that needs no sleep comes first, and sending a request takes
      // a few turns of the event loop.
      for (var turn = 0; turn < 10; turn++) {
        await Future<void>.delayed(Duration.zero);
      }
      _sleepers.sort((first, second) => first.due.compareTo(second.due));
      final next = _sleepers.removeAt(0);
      if (next.due > now) now = next.due;
      next.awake.complete();
    }
    _isAdvancing = false;
  }
}
