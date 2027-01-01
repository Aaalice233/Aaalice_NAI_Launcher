import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';

void main() {
  test('scope remains available across asynchronous work', () async {
    final token = OperationToken();

    await token.runInScope(() async {
      expect(OperationToken.current, same(token));
      await Future<void>.delayed(Duration.zero);
      expect(OperationToken.current, same(token));
    });

    expect(OperationToken.current, isNull);
  });

  test('uninterrupted work does not see its operation', () async {
    final token = OperationToken();

    await token.runInScope(
      () => OperationToken.runUninterrupted(() async {
        token.cancel();
        expect(OperationToken.current, isNull);
        await Future<void>.delayed(Duration.zero);
        expect(OperationToken.current, isNull);
      }),
    );
  });

  test('removed cancellation listener is not called', () {
    final token = OperationToken();
    var calls = 0;
    final remove = token.addCancellationListener(() => calls++);

    remove();
    remove();
    token.cancel();

    expect(calls, 0);
  });

  group('a paused operation', () {
    late OperationToken token;
    late List<String> events;
    setUp(() {
      events = [];
      token = OperationToken()
        ..addResumeListener(() => events.add('listener'))
        ..pause();
      unawaited(
        token.checkpoint().then(
          (_) => events.add('goes on'),
          onError: (_) => events.add('cancelled'),
        ),
      );
    });

    test('tells its listeners before it goes on', () async {
      token.resume();
      await pumpEventQueue();

      expect(events, ['listener', 'goes on']);
    });

    test('tells them each time, but only after a pause', () {
      token
        ..resume()
        ..resume()
        ..pause()
        ..resume();

      expect(events, ['listener', 'listener']);
    });

    test('does not go on when it is cancelled', () async {
      token.cancel();
      await pumpEventQueue();

      expect(events, ['cancelled']);
    });
  });

  test(
    'race cancels the wait and continues observing the source future',
    () async {
      final token = OperationToken();
      final source = Completer<int>();
      final raced = token.race(source.future);

      token.cancel();

      await expectLater(raced, throwsA(isA<OperationCancelledException>()));
      source.completeError(StateError('late source failure'));
      await Future<void>.delayed(Duration.zero);
    },
  );

  group('sleeping', () {
    const duration = Duration(seconds: 5);

    /// Sleeps in [token] and cancels it after [cancelledAt].
    void sleep({
      OperationToken? token,
      Duration? cancelledAt,
      required Duration endsAt,
      required Matcher failure,
    }) => fakeAsync((async) {
      Duration? endedAt;
      Object? error;
      final sleeping =
          token?.runInScope(() => OperationToken.sleep(duration)) ??
          OperationToken.sleep(duration);
      unawaited(
        sleeping
            .then<void>((_) {}, onError: (Object thrown) => error = thrown)
            .whenComplete(() => endedAt = async.elapsed),
      );
      if (cancelledAt != null) {
        async.elapse(cancelledAt);
        token!.cancel();
      }
      async.flushMicrotasks();
      expect(async.pendingTimers, hasLength(endedAt == null ? 1 : 0));

      async.elapse(const Duration(minutes: 1));

      expect(endedAt, endsAt);
      expect(error, failure);
    });

    test('takes its time without an operation', () {
      sleep(endsAt: duration, failure: isNull);
    });

    test('takes its time in an operation', () {
      sleep(token: OperationToken(), endsAt: duration, failure: isNull);
    });

    test('ends together with a cancelled operation', () {
      sleep(
        token: OperationToken(),
        cancelledAt: const Duration(seconds: 2),
        endsAt: const Duration(seconds: 2),
        failure: isA<OperationCancelledException>(),
      );
    });

    test('is over before the operation gets cancelled', () {
      sleep(
        token: OperationToken(),
        cancelledAt: const Duration(seconds: 6),
        endsAt: duration,
        failure: isNull,
      );
    });

    test('does not begin in a cancelled operation', () {
      fakeAsync((async) {
        final token = OperationToken();

        token.runInScope(() {
          token.cancel();
          expect(
            () => OperationToken.sleep(duration),
            throwsA(isA<OperationCancelledException>()),
          );
        });

        expect(async.pendingTimers, isEmpty);
      });
    });
  });
}
