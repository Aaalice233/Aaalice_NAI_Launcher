import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/outage_wait.dart';

import 'virtual_clock.dart';

void main() {
  late VirtualClock clock;
  late List<bool> changes;
  late OutageWait outage;

  setUp(() {
    clock = VirtualClock();
    changes = [];
    outage = clock.outageWait(onChanged: changes.add);
  });

  /// Fails until the network is back at [backAt] and counts the attempts.
  Future<int> requestDuringOutage({
    required Duration backAt,
    Duration minDelay = Duration.zero,
    List<Duration>? attemptedAt,
  }) {
    var attempts = 0;
    return OutageWait.retry(minDelay: minDelay, (_) async {
      attempts++;
      attemptedAt?.add(clock.now);
      if (clock.now < backAt) {
        outage.recordLoss();
        throw const CloudConnectionLostException('lost');
      }
      outage.recordAnswer();
      return attempts;
    });
  }

  const never = Duration(days: 1);
  final lost = throwsA(isA<CloudConnectionLostException>());

  group('an operation that has been online', () {
    setUp(() => outage.recordAnswer());

    test('continues once the network is back', () async {
      final attemptedAt = <Duration>[];

      final attempts = await outage.run(
        () => requestDuringOutage(
          backAt: const Duration(seconds: 40),
          attemptedAt: attemptedAt,
        ),
      );

      expect(attempts, greaterThan(5));
      expect(attemptedAt.first, Duration.zero);
      // Nobody waits much longer than the outage lasts.
      expect(clock.now, lessThanOrEqualTo(const Duration(seconds: 45)));
      expect(changes, [true, false]);
    });

    for (final (quiet, shown) in [
      (0, <bool>[]),
      // Large files keep the answers apart although all is well.
      (4, <bool>[]),
      (5, [true, false]),
    ]) {
      test('shows ${shown.isEmpty ? 'nothing' : 'at once that it waits'} when '
          'a request gets lost for a second after $quiet quiet ones', () async {
        await clock.sleep(const Duration(minutes: 1));
        outage.recordAnswer();
        await clock.sleep(Duration(seconds: quiet));

        await outage.run(
          () => requestDuringOutage(
            backAt: clock.now + const Duration(seconds: 1),
          ),
        );

        expect(changes, shown);
      });
    }

    test(
      'shows at once when a request failed because nobody answers',
      () async {
        final shownBefore = <List<bool>>[];

        await outage.run(
          () => OutageWait.retry((isRepeat) async {
            shownBefore.add([...changes]);
            if (isRepeat) return;
            // It has looked something up before.
            outage.recordAnswer();
            await clock.sleep(const Duration(seconds: 15));
            throw const CloudConnectionLostException('lost');
          }),
        );

        expect(shownBefore, [
          <bool>[],
          [true],
        ]);
      },
    );

    test('fails after 60 seconds with the error of the connection', () async {
      final attemptedAt = <Duration>[];

      await expectLater(
        outage.run(
          () => requestDuringOutage(backAt: never, attemptedAt: attemptedAt),
        ),
        lost,
      );

      expect(clock.now, const Duration(seconds: 60));
      expect(attemptedAt.last, const Duration(seconds: 60));
      expect(changes, [true]);
    });

    test('has 60 seconds again after every answer', () async {
      await outage.run(() async {
        await requestDuringOutage(backAt: const Duration(seconds: 55));
        final backAt = clock.now + const Duration(seconds: 55);
        await requestDuringOutage(backAt: backAt);
        expect(clock.now, greaterThanOrEqualTo(backAt));
      });

      expect(clock.now, greaterThan(const Duration(seconds: 100)));
      expect(changes, [true, false, true, false]);
    });

    test('has 60 seconds again when another request gets through', () async {
      await outage.run(() async {
        final first = requestDuringOutage(backAt: const Duration(seconds: 90));
        await clock.sleep(const Duration(seconds: 50));
        outage.recordAnswer();
        await first;
      });

      expect(clock.now, greaterThanOrEqualTo(const Duration(seconds: 90)));
    });

    test('counts the time from the first failure', () async {
      outage.recordLoss();
      await clock.sleep(const Duration(seconds: 45));

      await expectLater(
        outage.run(() => requestDuringOutage(backAt: never)),
        lost,
      );

      expect(clock.now, const Duration(seconds: 60));
    });

    group('a request that alone keeps failing', () {
      late int attempts;
      setUp(() => attempts = 0);

      Future<void> refused() => OutageWait.retry((_) async {
        attempts++;
        await clock.sleep(const Duration(milliseconds: 600));
        outage.recordLoss();
        throw const CloudConnectionLostException('refused');
      });

      for (final (isNested, every) in [
        (false, const Duration(milliseconds: 500)),
        (true, const Duration(milliseconds: 500)),
        (false, const Duration(seconds: 2)),
      ]) {
        final where = isNested ? ' within another' : '';
        test('is given up$where while others get through every '
            '${every.inMilliseconds} ms', () async {
          await expectLater(
            clock.amongOthers(
              outage,
              outage.run(
                () => isNested
                    ? OutageWait.retry<void>((_) => refused())
                    : refused(),
              ),
              every: every,
            ),
            lost,
          );

          // One more when nothing got through between its first two attempts.
          expect(attempts, inInclusiveRange(11, 12));
          expect(clock.now, lessThan(const Duration(seconds: 60)));
          // The operation makes progress all the time.
          expect(changes, isEmpty);
        });
      }

      for (final seconds in [3, 10]) {
        test('shows once at most while others get through every $seconds '
            'seconds', () async {
          await expectLater(
            clock.amongOthers(
              outage,
              outage.run(refused),
              every: Duration(seconds: seconds),
            ),
            lost,
          );

          // Until something gets through, this may be an outage.
          expect(changes, [true, false]);
        });
      }

      test('shows once at most when it takes long to send', () async {
        await expectLater(
          outage.run(
            () => OutageWait.retry<void>((_) async {
              attempts++;
              // It has been looked up first.
              outage.recordAnswer();
              await clock.sleep(const Duration(seconds: 15));
              outage.recordLoss();
              throw const CloudConnectionLostException('refused');
            }),
          ),
          lost,
        );

        expect(attempts, 11);
        expect(changes, [true, false]);
      });
    });

    test('shows each outage that hits the same request', () async {
      bool isOnline() =>
          clock.now >= const Duration(minutes: 1) ||
          (clock.now >= const Duration(seconds: 20) &&
              clock.now < const Duration(seconds: 30));

      await outage.run(
        () => OutageWait.retry((_) async {
          if (isOnline()) {
            // It has been looked up first and takes long to send.
            outage.recordAnswer();
            await clock.sleep(const Duration(seconds: 10));
            if (isOnline()) return;
          }
          outage.recordLoss();
          throw const CloudConnectionLostException('lost');
        }),
      );

      expect(changes, [true, false, true, false]);
    });

    test('keeps a minimum distance between attempts', () async {
      final attemptedAt = <Duration>[];

      await outage.run(
        () => requestDuringOutage(
          backAt: const Duration(seconds: 2),
          minDelay: const Duration(seconds: 5),
          attemptedAt: attemptedAt,
        ),
      );

      expect(attemptedAt, [Duration.zero, const Duration(seconds: 5)]);
    });

    for (final (left, attempts) in [(3, 1), (5, 2)]) {
      test('tries $attempts times with $left of the minimum 5 seconds '
          'left', () async {
        final attemptedAt = <Duration>[];
        outage.recordLoss();
        await clock.sleep(OutageWait.limit - Duration(seconds: left));

        await expectLater(
          outage.run(
            () => requestDuringOutage(
              backAt: never,
              minDelay: const Duration(seconds: 5),
              attemptedAt: attemptedAt,
            ),
          ),
          lost,
        );

        expect(attemptedAt, hasLength(attempts));
      });
    }

    test('tells repeated attempts apart from the first one', () async {
      final repeats = <bool>[];
      await outage.run(
        () => OutageWait.retry((isRepeat) async {
          repeats.add(isRepeat);
          if (repeats.length < 3) {
            throw const CloudConnectionLostException('lost');
          }
        }),
      );

      expect(repeats, [false, true, true]);
    });

    for (final error in [
      const CloudBackendException(CloudBackendErrorKind.network, 'HTTP 500'),
      for (final kind in CloudBackendErrorKind.values)
        CloudBackendException(kind, kind.name),
      StateError('bug'),
    ]) {
      test('does not wait after $error', () async {
        var attempts = 0;
        await expectLater(
          outage.run(
            () => OutageWait.retry<void>((_) async {
              attempts++;
              throw error;
            }),
          ),
          throwsA(same(error)),
        );

        expect(attempts, 1);
        expect(clock.now, Duration.zero);
        expect(changes, isEmpty);
      });
    }

    test('stops waiting as soon as it is cancelled', () async {
      final token = OperationToken();
      final waiting = token.runInScope(
        () => outage.run(() => requestDuringOutage(backAt: never)),
      );
      final sleeping = clock.sleep(const Duration(milliseconds: 9500));
      final stopped = expectLater(
        waiting,
        throwsA(isA<OperationCancelledException>()),
      );
      await sleeping;
      token.cancel();
      await stopped;

      expect(clock.now, const Duration(milliseconds: 9500));
    });

    test('does not start to wait once it is cancelled', () async {
      final token = OperationToken();
      final idle = OutageWait(
        onChanged: changes.add,
        elapsed: () => clock.now,
        sleep: (_) => fail('Nobody waits for this any more'),
      )..recordAnswer();

      await expectLater(
        token.runInScope(
          () => idle.run(
            () => OutageWait.retry<void>((_) async {
              token.cancel();
              throw const CloudConnectionLostException('lost');
            }),
          ),
        ),
        throwsA(isA<OperationCancelledException>()),
      );

      expect(changes, isEmpty);
    });

    test('neither tries nor counts the time while it is paused', () async {
      final token = OperationToken();
      final attemptedAt = <Duration>[];
      final waiting = token.runInScope(
        () => outage.run(
          () => requestDuringOutage(
            backAt: const Duration(minutes: 11),
            attemptedAt: attemptedAt,
          ),
        ),
      );
      const paused = Duration(seconds: 20);
      const resumed = Duration(minutes: 10, seconds: 20);
      await clock.sleep(paused);
      token.pause();
      await clock.sleep(resumed - paused);
      final triedBefore = attemptedAt.length;
      expect(attemptedAt.last, lessThanOrEqualTo(paused));
      token.resume();
      await waiting;

      expect(attemptedAt[triedBefore], resumed);
      expect(clock.now, greaterThanOrEqualTo(const Duration(minutes: 11)));
    });

    test('can be cancelled while it is paused', () async {
      final token = OperationToken();
      final waiting = token.runInScope(
        () => outage.run(() => requestDuringOutage(backAt: never)),
      );
      final stopped = expectLater(
        waiting,
        throwsA(isA<OperationCancelledException>()),
      );
      token.pause();
      await clock.sleep(const Duration(minutes: 5));
      token.cancel();
      await stopped;
    });

    /// Runs [action] in an operation that is paused [from] a second [to]
    /// another one.
    Future<T> withPause<T>(
      Future<T> Function() action, {
      required int from,
      required int to,
    }) async {
      final token = OperationToken();
      final running = token.runInScope(() => outage.run(action));
      unawaited(running.then<void>((_) {}, onError: (_) {}));
      await clock.sleep(Duration(seconds: from));
      token.pause();
      await clock.sleep(Duration(seconds: to - from));
      token.resume();
      return running;
    }

    // It tries at 52 and 57 seconds.
    for (final (from, to) in [(53, 55), (53, 61)]) {
      test(
        'has another minute after a pause of ${to - from} seconds',
        () async {
          await expectLater(
            withPause(
              () => requestDuringOutage(backAt: never),
              from: from,
              to: to,
            ),
            lost,
          );

          expect(clock.now, Duration(seconds: to) + OutageWait.limit);
        },
      );
    }

    for (final (minDelay, to, repeatedAt) in [
      (0, 100, 100),
      (5, 100, 100),
      // The minimum distance counts from the failure.
      (5, 82, 85),
    ]) {
      test('repeats at $repeatedAt seconds what ran out of time during a pause '
          'that lasts until $to, with a distance of $minDelay', () async {
        final attemptedAt = <Duration>[];

        await withPause(
          () => Future.wait([
            requestDuringOutage(backAt: Duration(seconds: to)),
            OutageWait.retry(minDelay: Duration(seconds: minDelay), (
              isRepeat,
            ) async {
              attemptedAt.add(clock.now);
              if (isRepeat) return 0;
              // It was on its way when the network went away.
              await clock.sleep(const Duration(seconds: 80));
              outage.recordLoss();
              throw const CloudConnectionLostException('timeout');
            }),
          ]),
          from: 20,
          to: to,
        );

        expect(attemptedAt, [Duration.zero, Duration(seconds: repeatedAt)]);
      });
    }

    test('can be cancelled once its time is up during a pause', () async {
      final token = OperationToken();
      final waiting = token.runInScope(
        () => outage.run(
          () => OutageWait.retry<void>((_) async {
            outage.recordLoss();
            await clock.sleep(const Duration(seconds: 80));
            throw const CloudConnectionLostException('timeout');
          }),
        ),
      );
      final stopped = expectLater(
        waiting,
        throwsA(isA<OperationCancelledException>()),
      );
      await clock.sleep(const Duration(seconds: 20));
      token.pause();
      await clock.sleep(const Duration(seconds: 70));
      token.cancel();
      await stopped;

      expect(clock.now, const Duration(seconds: 90));
    });

    test('does not take a pause for an outage', () async {
      final token = OperationToken();

      await token.runInScope(
        () => outage.run(() async {
          token.pause();
          await clock.sleep(const Duration(minutes: 5));
          token.resume();
          await requestDuringOutage(
            backAt: clock.now + const Duration(seconds: 1),
          );
        }),
      );

      expect(changes, isEmpty);
    });

    test('starts over when the device has been asleep', () async {
      const asleep = Duration(hours: 2);
      var hasSlept = false;
      final suspended = OutageWait(
        elapsed: () => clock.now + (hasSlept ? asleep : Duration.zero),
        sleep: (duration) async {
          await clock.sleep(duration);
          if (clock.now > const Duration(seconds: 30)) hasSlept = true;
        },
      )..recordAnswer();

      await suspended.run(
        () => OutageWait.retry((_) async {
          if (clock.now < const Duration(seconds: 70)) {
            throw const CloudConnectionLostException('lost');
          }
        }),
      );

      expect(clock.now, greaterThanOrEqualTo(const Duration(seconds: 70)));
    });
  });

  test('an operation that starts offline fails at once', () async {
    await expectLater(
      outage.run(() => requestDuringOutage(backAt: const Duration(seconds: 1))),
      lost,
    );

    expect(clock.now, Duration.zero);
    expect(changes, isEmpty);
  });

  test('outside of a wait the first failure counts', () async {
    outage.recordAnswer();

    await expectLater(
      requestDuringOutage(backAt: const Duration(seconds: 1)),
      lost,
    );

    expect(clock.now, Duration.zero);
  });

  test('cancelling leaves no timer behind', () {
    fakeAsync((async) {
      final token = OperationToken();
      Object? failure;
      final waiting = token.runInScope(
        () => (OutageWait()..recordAnswer()).run(
          () => OutageWait.retry<void>(
            (_) async => throw const CloudConnectionLostException('lost'),
          ),
        ),
      );
      unawaited(waiting.catchError((Object error) => failure = error));
      async.flushMicrotasks();
      expect(async.pendingTimers, hasLength(1));

      token.cancel();
      async.flushMicrotasks();

      expect(failure, isA<OperationCancelledException>());
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('the real clock is used by default', () async {
    final wait = OutageWait()..recordAnswer();
    var attempts = 0;
    final watch = Stopwatch()..start();
    await wait.run(
      () => OutageWait.retry((_) async {
        if (++attempts == 1) throw const CloudConnectionLostException('lost');
      }),
    );
    expect(watch.elapsedMilliseconds, inInclusiveRange(900, 5000));
  });
}
