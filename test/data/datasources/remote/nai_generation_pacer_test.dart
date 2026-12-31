import 'package:dio/dio.dart' show CancelToken, DioException, DioExceptionType;
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/generation_rate_limit_provider.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_generation_pacer.dart';

import '../../../helpers/memory_local_storage.dart';

const _interval = Duration(seconds: 5);
const _tick = Duration(milliseconds: 1);
const _recheck = Duration(milliseconds: 250);

void main() {
  void drive(
    void Function(_Pace pace) body, {
    Duration interval = _interval,
    List<double>? jitters,
  }) {
    fakeAsync((async) => body(_Pace(async, interval, jitters)));
  }

  group('without an interval', () {
    test('requests go at once, even next to each other', () {
      drive(interval: Duration.zero, (pace) {
        final first = pace.request();
        final second = pace.request();

        expect(first.hasTurn, isTrue);
        expect(second.hasTurn, isTrue);
        expect(pace.pacer.isHolding, isFalse);
      });
    });

    test('turning it on counts from the request that ended before', () {
      drive(interval: Duration.zero, (pace) {
        pace.request().end();
        pace.elapse(const Duration(seconds: 2));

        pace.interval = _interval;

        expect(pace.pacer.remaining, const Duration(seconds: 3));
      });
    });
  });

  group('with an interval', () {
    test('the first request goes at once', () {
      drive((pace) {
        expect(pace.request().hasTurn, isTrue);
      });
    });

    test('the next one waits from the end of the request, not its start', () {
      drive((pace) {
        final slow = pace.request();
        pace.elapse(const Duration(seconds: 30));
        slow.end();

        final next = pace.request();
        pace.elapse(_interval - _tick);
        expect(next.hasTurn, isFalse);

        pace.elapse(_tick);
        expect(next.hasTurn, isTrue);
      });
    });

    test('a request does not start while another one is running', () {
      drive((pace) {
        final running = pace.request();
        final next = pace.request();
        pace.elapse(const Duration(minutes: 2));
        expect(next.hasTurn, isFalse);

        running.end();
        pace.elapse(_interval - _tick);
        expect(next.hasTurn, isFalse);

        pace.elapse(_recheck);
        expect(next.hasTurn, isTrue);
      });
    });

    test('waiting requests go one by one, a full interval apart', () {
      drive((pace) {
        pace.request().end();
        final waiting = [pace.request(), pace.request()];

        pace.elapse(_interval);
        final first = waiting.singleWhere((request) => request.hasTurn);
        final second = waiting.singleWhere((request) => !request.hasTurn);

        first.end();
        pace.elapse(_interval - _tick);
        expect(second.hasTurn, isFalse);

        pace.elapse(_recheck);
        expect(second.hasTurn, isTrue);
      });
    });

    test('a request NovelAI never worked on does not hold the next one', () {
      drive((pace) {
        pace.request().end(restartsInterval: false);

        expect(pace.request().hasTurn, isTrue);
      });
    });

    test('asking again for a turn already held changes nothing', () {
      drive((pace) {
        final running = pace.request()..take();
        expect(pace.pacer.isHolding, isFalse);

        running.end();
        pace.elapse(_interval);

        expect(pace.request().hasTurn, isTrue);
      });
    });

    test('a cancelled request stops waiting and leaves the turn free', () {
      drive((pace) {
        pace.request().end();
        final cancelled = pace.request();
        pace.elapse(const Duration(seconds: 1));
        expect(pace.pacer.isHolding, isTrue);

        cancelled.cancelToken.cancel('stop');
        pace.elapse(Duration.zero);
        expect(
          cancelled.failure,
          isA<DioException>().having(
            (error) => error.type,
            'type',
            DioExceptionType.cancel,
          ),
        );
        expect(pace.pacer.isHolding, isFalse);

        final next = pace.request();
        pace.elapse(const Duration(seconds: 4));
        expect(next.hasTurn, isTrue);
        expect(cancelled.hasTurn, isFalse);
      });
    });

    test('a request already waiting follows a changed setting', () {
      drive((pace) {
        pace.request().end();
        final waiting = pace.request();
        pace.elapse(const Duration(seconds: 1));
        expect(waiting.hasTurn, isFalse);

        pace.interval = Duration.zero;
        pace.elapse(_recheck);

        expect(waiting.hasTurn, isTrue);
      });
    });

    test('a clock set back waits one interval, not until it catches up', () {
      drive((pace) {
        pace.request().end();
        pace.clockShift = const Duration(hours: -1);

        final next = pace.request();
        pace.elapse(_interval - _tick);
        expect(next.hasTurn, isFalse);

        pace.elapse(_tick);
        expect(next.hasTurn, isTrue);
      });
    });

    test('listeners hear about a request being held and ended', () {
      drive((pace) {
        final events = <({bool holding, Duration remaining})>[];
        pace.request().end();
        pace.pacer.addListener(
          () => events.add((
            holding: pace.pacer.isHolding,
            remaining: pace.pacer.remaining,
          )),
        );

        final next = pace.request();
        expect(events, [(holding: true, remaining: _interval)]);

        pace.elapse(_interval);
        expect(events.last, (holding: false, remaining: Duration.zero));

        next.end();
        expect(events.last, (holding: false, remaining: _interval));
      });
    });

    test('a request that ends after disposal is ignored', () {
      drive((pace) {
        final running = pace.request();
        pace.pacer.dispose();

        expect(running.end, returnsNormally);
      });
    });
  });

  group('with a random extension', () {
    test('the wait stays between the interval and a fifth more', () {
      for (final (jitter, wait) in [
        (0.0, const Duration(seconds: 5)),
        (0.5, const Duration(milliseconds: 5500)),
        (1.0, const Duration(seconds: 6)),
      ]) {
        drive(jitters: [0, jitter], (pace) {
          pace.request().end();
          final next = pace.request();

          pace.elapse(wait - _tick);
          expect(next.hasTurn, isFalse, reason: 'jitter $jitter');

          pace.elapse(_tick);
          expect(next.hasTurn, isTrue, reason: 'jitter $jitter');
        });
      }
    });

    test('is drawn when a request ends, not each time it is read', () {
      drive(jitters: [0, 0.5, 1], (pace) {
        pace.request().end();
        expect(pace.pacer.remaining, const Duration(milliseconds: 5500));
        expect(pace.pacer.remaining, const Duration(milliseconds: 5500));

        final next = pace.request();
        pace.elapse(const Duration(seconds: 3));
        expect(pace.pacer.remaining, const Duration(milliseconds: 2500));

        pace.elapse(const Duration(milliseconds: 2500));
        next.end();
        expect(pace.pacer.remaining, const Duration(seconds: 6));
      });
    });

    test('is kept when a request does not restart the interval', () {
      drive(jitters: [0, 0.5], (pace) {
        pace.request().end();
        final unsent = pace.request();
        pace.elapse(const Duration(milliseconds: 5500));
        expect(unsent.hasTurn, isTrue);

        unsent.end(restartsInterval: false);

        expect(pace.request().hasTurn, isTrue);
      });
    });

    test('scales with an interval changed while waiting', () {
      drive(jitters: [0, 0.5], (pace) {
        pace.request().end();
        final waiting = pace.request();
        pace.elapse(const Duration(seconds: 1));

        pace.interval = const Duration(seconds: 10);
        expect(pace.pacer.remaining, const Duration(seconds: 10));

        pace.interval = const Duration(seconds: 2);
        expect(pace.pacer.remaining, const Duration(milliseconds: 1200));

        pace.interval = Duration.zero;
        expect(pace.pacer.remaining, Duration.zero);
        pace.elapse(_recheck);
        expect(waiting.hasTurn, isTrue);
      });
    });

    test('a clock set back waits the same lengthened interval once', () {
      drive(jitters: [0, 0.5], (pace) {
        pace.request().end();
        pace.elapse(const Duration(seconds: 2));
        pace.clockShift = const Duration(hours: -1);

        expect(pace.pacer.remaining, const Duration(milliseconds: 5500));
      });
    });
  });

  group('across restarts', () {
    late MemoryLocalStorage storage;

    setUp(() => storage = MemoryLocalStorage());

    ProviderContainer launch(
      DateTime Function() now, {
      double Function()? nextJitter,
    }) {
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          naiGenerationPacerClockProvider.overrideWithValue(now),
          naiGenerationPacerJitterProvider.overrideWithValue(
            nextJitter ?? () => 0,
          ),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    void runOneRequest(ProviderContainer container) {
      final request = Object();
      container.read(naiGenerationPacerProvider)
        ..takeTurn(request, CancelToken())
        ..endTurn(request, restartsInterval: true);
    }

    test('the interval keeps counting from the last request', () async {
      var now = DateTime.utc(2026, 7, 27, 12);
      final before = launch(() => now);
      await before
          .read(generationRateLimitProvider.notifier)
          .setIntervalSeconds(20);
      await before.read(generationRateLimitProvider.notifier).setEnabled(true);
      runOneRequest(before);

      now = now.add(const Duration(seconds: 7));

      expect(
        launch(() => now).read(naiGenerationPacerProvider).remaining,
        const Duration(seconds: 13),
      );
    });

    test('a restored interval is lengthened, never cut short', () {
      final endedAt = DateTime.utc(2026, 7, 27, 12);
      storage.values.addAll({
        StorageKeys.protectionLimitGenerationInterval: true,
        StorageKeys.protectionGenerationIntervalSeconds: 20,
        StorageKeys.generationLastEndedAt: endedAt.millisecondsSinceEpoch,
      });
      DateTime now() => endedAt.add(const Duration(seconds: 7));

      for (final (jitter, remaining) in [(0.0, 13), (0.5, 15), (1.0, 17)]) {
        expect(
          launch(
            now,
            nextJitter: () => jitter,
          ).read(naiGenerationPacerProvider).remaining,
          Duration(seconds: remaining),
        );
      }
    });

    test('nothing is written while there is no interval', () {
      runOneRequest(launch(() => DateTime.utc(2026)));

      expect(
        storage.values,
        isNot(contains(StorageKeys.generationLastEndedAt)),
      );
    });

    test('a failed write does not disturb the running session', () async {
      storage = _ReadOnlyStorage();
      final container = launch(() => DateTime.utc(2026));

      runOneRequest(container);
      await pumpEventQueue();

      expect(
        container.read(naiGenerationPacerProvider).remaining,
        const Duration(seconds: 5),
      );
    });
  });
}

class _Pace {
  /// The first of [jitters] is drawn on creation, then one per ended request.
  _Pace(this._async, this.interval, List<double>? jitters) {
    DateTime now() => DateTime.utc(2026).add(_async.elapsed).add(clockShift);
    final draws = jitters?.iterator;
    pacer = draws == null
        ? NaiGenerationPacer(readInterval: () => interval, now: now)
        : NaiGenerationPacer(
            readInterval: () => interval,
            now: now,
            nextJitter: () => (draws..moveNext()).current,
          );
  }

  final FakeAsync _async;
  late final NaiGenerationPacer pacer;
  Duration interval;
  Duration clockShift = Duration.zero;

  _Request request() {
    final request = _Request(pacer)..take();
    elapse(Duration.zero);
    return request;
  }

  void elapse(Duration duration) => _async.elapse(duration);
}

class _Request {
  _Request(this._pacer);

  final NaiGenerationPacer _pacer;
  final cancelToken = CancelToken();
  bool hasTurn = false;
  Object? failure;

  void take() => _pacer
      .takeTurn(this, cancelToken)
      .then<void>(
        (_) => hasTurn = true,
        onError: (Object error) => failure = error,
      );

  void end({bool restartsInterval = true}) =>
      _pacer.endTurn(this, restartsInterval: restartsInterval);
}

class _ReadOnlyStorage extends MemoryLocalStorage {
  _ReadOnlyStorage() {
    values[StorageKeys.protectionLimitGenerationInterval] = true;
  }

  @override
  Future<void> setSetting<T>(String key, T value) async =>
      throw StateError('read-only');
}
