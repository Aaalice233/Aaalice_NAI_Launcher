import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/backend_http.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/outage_wait.dart';

import '../virtual_clock.dart';
import 'backend_test_support.dart';
import 'lossy_connection.dart';

final _file = Uri.https('cloud.example', '/file');
const _outage = Duration(seconds: 30);
const _forever = Duration(days: 1);

/// How long a request may try to reach the server.
const _connecting = Duration(seconds: 15);

/// More than the immediate repetitions take, less than any wait for the
/// network.
const _noTime = Duration(seconds: 2);

void main() {
  late VirtualClock clock;
  late _Server server;
  late LossyConnection connection;
  late BackendHttp http;

  /// When it was shown that the operation waits.
  late List<Duration> shownAt;

  setUp(() {
    clock = VirtualClock();
    shownAt = [];
    server = _Server();
    connection = LossyConnection(server, clock);
    http = BackendHttp(
      dio: Dio()..httpClientAdapter = connection,
      sleeper: clock.sleep,
      jitter: (delay, _) => delay,
    );
  });

  /// Runs [action] in an operation that has reached the server before.
  Future<T> online<T>(Future<T> Function() action) => clock
      .outageWait(
        onChanged: (isWaiting) {
          if (isWaiting) shownAt.add(clock.now);
        },
      )
      .run(() async {
        await http.request('GET', _file);
        connection.requests.clear();
        return action();
      });

  void loseNetwork({Duration lasting = _outage}) =>
      connection.dropAt((_) => true, loss: Loss.unsent, lasting: lasting);

  final isLostConnection = throwsA(isA<CloudConnectionLostException>());
  final areOncePerRound = everyElement(
    greaterThanOrEqualTo(const Duration(seconds: 1)),
  );

  for (final method in ['GET', 'HEAD', 'PROPFIND']) {
    test('a $method request sits out an outage', () async {
      final response = await online(() {
        loseNetwork();
        return http.request(method, _file);
      });

      expect(response.statusCode, 200);
      expect(clock.now, greaterThanOrEqualTo(_outage));
      expect(clock.now, lessThan(const Duration(seconds: 36)));
    });
  }

  test('a write leaves it to its caller to find out what arrived', () async {
    await online(() {
      loseNetwork();
      return expectLater(
        http.request('PUT', _file, data: [1], retryable: true),
        isLostConnection,
      );
    });

    expect(connection.requests, hasLength(1));
    expect(clock.now, Duration.zero);
  });

  group('without a wait', () {
    for (final (method, attempts) in [('GET', 3), ('PUT', 3), ('POST', 1)]) {
      test('a lost $method request gets $attempts attempts', () async {
        loseNetwork();

        await expectLater(
          http.request(method, _file, retryable: method == 'PUT' ? true : null),
          isLostConnection,
        );

        expect(connection.requests, hasLength(attempts));
        expect(clock.now, lessThan(_noTime));
      });
    }
  });

  test('a read does not wait when the operation starts offline', () async {
    loseNetwork();

    await expectLater(
      clock.outageWait().run(() => http.request('GET', _file)),
      isLostConnection,
    );

    expect(connection.requests, hasLength(3));
    expect(clock.now, lessThan(_noTime));
  });

  for (final status in [429, 503]) {
    for (final method in ['GET', 'PUT']) {
      test('$method requests answered with $status keep their three attempts '
          'and their Retry-After', () async {
        final response = await online(() {
          server.answer = (_) => TestHttpResponse(status, '', {
            'retry-after': ['7'],
          }).toResponseBody();
          return http.request(method, _file, retryable: true);
        });

        expect(response.statusCode, status);
        expect(connection.requests, hasLength(3));
        expect(clock.now, const Duration(seconds: 14));
      });
    }

    test('an outage does not add to the attempts after $status', () async {
      final answered = <Duration>[];
      final response = await online(() {
        loseNetwork();
        server.answer = (_) {
          answered.add(clock.now);
          return TestHttpResponse(status).toResponseBody();
        };
        return http.request('GET', _file);
      });

      expect(response.statusCode, status);
      expect(answered, hasLength(3));
      expect(answered.first, greaterThanOrEqualTo(_outage));
      expect(answered.last - answered.first, lessThan(_noTime));
    });
  }

  test('a lost read is repeated at once and then once per round', () async {
    await online(() {
      loseNetwork();
      return http.request('GET', _file);
    });

    final [first, ...others] = connection.pausesBetween(connection.sentOffline);
    expect(first, lessThan(const Duration(seconds: 1)));
    expect(others, allOf(isNotEmpty, areOncePerRound));
  });

  test('of the reads that get lost together one is repeated at once', () async {
    await online(() {
      loseNetwork();
      return Future.wait([
        for (var index = 0; index < 4; index++) http.request('GET', _file),
      ]);
    });

    final atOnce = connection
        .pausesBetween(connection.sentOffline)
        .takeWhile((pause) => pause < const Duration(milliseconds: 500));
    expect(atOnce, hasLength(4));
  });

  test('a read that gets lost after a quiet second waits at once', () async {
    await online(() async {
      await clock.sleep(const Duration(seconds: 1));
      loseNetwork();
      await http.request('GET', _file);
    });

    expect(
      connection.pausesBetween(connection.sentOffline),
      allOf(isNotEmpty, areOncePerRound),
    );
    // A second after the loss.
    expect(shownAt, [const Duration(seconds: 2)]);
  });

  test('a connection that went stale during a pause is replaced at once', () {
    final token = OperationToken();
    const paused = Duration(minutes: 5);

    return token.runInScope(
      () => online(() async {
        token.pause();
        await clock.sleep(paused);
        token.resume();
        loseNetwork(lasting: const Duration(milliseconds: 200));

        await http.request('GET', _file);

        expect(clock.now, lessThan(paused + const Duration(seconds: 1)));
        expect(shownAt, isEmpty);
      }),
    );
  });

  group('a large answer that takes its time', () {
    const pause = Duration(seconds: 10);
    late List<(bool, Duration)> changes;
    setUp(() => changes = []);

    /// Arrives in [pieces] with a [pause] after each.
    ResponseBody slowAnswer({int pieces = 4, Object? breaksOffWith}) {
      Stream<Uint8List> body() async* {
        for (var piece = 0; piece < pieces; piece++) {
          yield Uint8List(100);
          await clock.sleep(pause);
        }
        if (breaksOffWith != null) throw breaksOffWith;
      }

      return ResponseBody(body(), 200);
    }

    Future<void> download({required Duration outage}) => clock
        .outageWait(
          onChanged: (isWaiting) => changes.add((isWaiting, clock.now)),
        )
        .run(() async {
          await http.request('GET', _file);
          loseNetwork(lasting: outage);
          await http.request('GET', _file);
        });

    test('ends the wait as soon as it begins to arrive', () async {
      server.answer = (_) => slowAnswer();
      await clock.outageWait().run(() => http.request('GET', _file));
      final alone = clock.now;

      await download(outage: _outage);

      final [(shows, _), (stillShows, hiddenAt)] = changes;
      expect((shows, stillShows), (true, false));
      expect(clock.now - hiddenAt, alone);
    });

    test('gives a new minute when it breaks off again', () async {
      var answers = 0;
      server.answer = (_) => ++answers == 2
          ? slowAnswer(
              pieces: 1,
              breaksOffWith: const SocketException('Connection reset by peer'),
            )
          : const TestHttpResponse(200).toResponseBody();

      await download(outage: const Duration(seconds: 55));

      expect(answers, 3);
      // The first loss was more than a minute ago when it broke off.
      expect(clock.now, greaterThan(OutageWait.limit));
    });
  });

  test('an operation that gets only halves of answers fails at once', () async {
    server.breaksOffWith = const SocketException('Connection reset by peer');

    await expectLater(
      clock.outageWait().run(() => http.request('GET', _file)),
      isLostConnection,
    );

    expect(connection.requests, hasLength(3));
    expect(clock.now, lessThan(_noTime));
  });

  test('an answer that breaks off each time is given up', () async {
    await online(() {
      server.breaksOffWith = const SocketException('Connection reset by peer');
      return expectLater(http.request('GET', _file), isLostConnection);
    });

    // Three at once and then ten rounds.
    expect(connection.requests, hasLength(13));
    expect(clock.now, lessThan(OutageWait.limit));
  });

  test('a busy server does not end the wait', () async {
    final changes = <(bool, Duration)>[];
    final outage = clock.outageWait(
      onChanged: (isWaiting) => changes.add((isWaiting, clock.now)),
    );

    await outage.run(() async {
      await http.request('GET', _file);
      loseNetwork();
      var answers = 0;
      server.answer = (_) => ++answers < 3
          ? const TestHttpResponse(503, 'busy', {
              'retry-after': ['7'],
            }).toResponseBody()
          : const TestHttpResponse(200).toResponseBody();
      await http.request('GET', _file);
    });

    expect(changes.last, (false, clock.now));
    expect(changes, hasLength(2));
  });

  test('what is read after a lost write joins the wait', () async {
    await online(() async {
      loseNetwork();
      await expectLater(
        http.request('PUT', _file, data: [1]),
        isLostConnection,
      );
      await clock.sleep(const Duration(seconds: 1));
      await http.request('GET', _file);
    });

    expect(
      connection.pausesBetween(connection.sentOffline),
      allOf(isNotEmpty, areOncePerRound),
    );
  });

  test('a request that starts during an outage joins the wait', () async {
    final other = _file.replace(path: '/other');
    final isWaiting = Completer<void>();
    final outage = clock.outageWait(
      onChanged: (hasBegun) {
        if (hasBegun) isWaiting.complete();
      },
    );

    await outage.run(() async {
      await http.request('GET', _file);
      loseNetwork();
      final waiting = http.request('GET', _file);
      await isWaiting.future;
      await http.request('GET', other);
      await waiting;
    });

    expect(
      connection.pausesBetween(
        connection.requests.where((request) => request.uri == other),
      ),
      allOf(isNotEmpty, areOncePerRound),
    );
  });

  group('a network that swallows everything', () {
    setUp(() => connection.isSilent = true);

    test('is noticed and waited for', () async {
      final response = await online(() {
        loseNetwork(lasting: const Duration(seconds: 40));
        return http.request('GET', _file);
      });

      expect(response.statusCode, 200);
      expect(shownAt, [_connecting]);
      expect(clock.now, greaterThanOrEqualTo(const Duration(seconds: 40)));
      expect(clock.now, lessThan(const Duration(seconds: 60)));
    });

    test('is given up a minute after it was noticed', () async {
      await online(() {
        loseNetwork(lasting: _forever);
        return expectLater(http.request('GET', _file), isLostConnection);
      });

      // The last attempt begins within that minute.
      const minute = OutageWait.limit;
      expect(clock.now, greaterThanOrEqualTo(_connecting + minute));
      expect(clock.now, lessThanOrEqualTo(_connecting * 2 + minute));
    });

    test('is reported to the caller of a write', () async {
      await online(() {
        loseNetwork(lasting: _forever);
        return expectLater(
          http.request('PUT', _file, data: [1], retryable: true),
          isLostConnection,
        );
      });

      expect(clock.now, _connecting);
    });

    test('ends an operation that starts offline', () async {
      loseNetwork(lasting: _forever);

      await expectLater(
        clock.outageWait().run(() => http.request('GET', _file)),
        isLostConnection,
      );

      expect(connection.requests, hasLength(3));
      expect(clock.now, lessThan(_connecting * 3 + _noTime));
    });

    test('ends a request without a wait', () async {
      loseNetwork(lasting: _forever);

      await expectLater(http.request('GET', _file), isLostConnection);

      expect(connection.requests, hasLength(3));
      expect(clock.now, lessThan(_connecting * 3 + _noTime));
    });
  });

  test(
    'reaching the server is limited apart from everything after it',
    () async {
      await http.request(
        'PUT',
        _file,
        data: Uint8List(8 * 1024 * 1024),
        receiveTimeout: const Duration(minutes: 5),
      );

      final request = connection.requests.single;
      expect(request.connectTimeout, _connecting);
      expect(request.sendTimeout, greaterThan(const Duration(minutes: 8)));
      expect(request.receiveTimeout, const Duration(minutes: 5));
    },
  );

  test('a redirected request has the same limits', () async {
    server.answer = (request) => request.uri == _file
        ? const TestHttpResponse(302, '', {
            'location': ['/moved'],
          }).toResponseBody()
        : const TestHttpResponse(200).toResponseBody();

    await http.request(
      'GET',
      _file,
      receiveTimeout: const Duration(minutes: 5),
    );

    final [_, redirected] = connection.requests;
    expect(redirected.uri, _file.replace(path: '/moved'));
    expect(redirected.connectTimeout, _connecting);
    expect(redirected.receiveTimeout, const Duration(minutes: 5));
  });

  test('a read that alone keeps breaking the connection is given up', () async {
    final outage = clock.outageWait();

    await outage.run(() async {
      await http.request('GET', _file);
      connection
        ..requests.clear()
        ..refuses = (_) => true;
      await expectLater(
        clock.amongOthers(outage, http.request('GET', _file)),
        isLostConnection,
      );
    });

    expect(connection.requests.length, inInclusiveRange(11, 13));
    expect(
      connection.pausesBetween(connection.requests.skip(1)),
      areOncePerRound,
    );
  });

  test('cancelling before another attempt leaves no timer behind', () {
    fakeAsync((async) {
      server.answer = (_) => const TestHttpResponse(503, '', {
        'retry-after': ['30'],
      }).toResponseBody();
      final token = OperationToken();
      Object? failure;
      final request = token.runInScope(
        () => BackendHttp(
          dio: Dio()..httpClientAdapter = server,
        ).request('GET', _file),
      );
      unawaited(
        request.then<void>((_) {}, onError: (Object error) => failure = error),
      );
      async.elapse(const Duration(seconds: 1));
      expect(async.pendingTimers, hasLength(1));

      token.cancel();
      async.elapse(Duration.zero);

      expect(failure, isA<OperationCancelledException>());
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('cancelling ends the wait at once', () async {
    final token = OperationToken();
    unawaited(
      clock.sleep(const Duration(seconds: 10)).then((_) {
        token.cancel();
      }),
    );

    await expectLater(
      token.runInScope(
        () => online(() {
          loseNetwork();
          return http.request('GET', _file);
        }),
      ),
      throwsA(isA<OperationCancelledException>()),
    );

    expect(clock.now, const Duration(seconds: 10));
  });

  for (final error in [
    const SocketException('Connection reset by peer'),
    DioException.receiveTimeout(
      timeout: const Duration(minutes: 2),
      requestOptions: RequestOptions(),
    ),
  ]) {
    group('an answer that breaks off with ${error.runtimeType}', () {
      test('counts as a lost connection', () async {
        server.breaksOffWith = error;

        await expectLater(
          http.request('GET', _file, maxResponseBytes: 100),
          isLostConnection,
        );
      });

      test('is not waited for when its reader can ask for less', () async {
        await online(() {
          server.breaksOffWith = error;
          return expectLater(
            http.request(
              'GET',
              _file,
              bodyReader: BackendHttpBodyReader(
                maxBytes: 100,
                read: (body) => body.drain(),
                canAskForLess: true,
              ),
            ),
            throwsA(
              isA<CloudUnreadableResponseException>().having(
                (error) => error.kind,
                'kind',
                CloudBackendErrorKind.network,
              ),
            ),
          );
        });

        expect(connection.requests, hasLength(3));
        expect(clock.now, lessThan(_noTime));
      });
    });
  }

  test('a caller learns about every repetition of its upload', () async {
    final events = <String>[];
    server.answer = (_) {
      events.add('request');
      return TestHttpResponse(events.length < 4 ? 503 : 201).toResponseBody();
    };

    await http.request(
      'PUT',
      _file,
      data: [1],
      retryable: true,
      onRetry: () => events.add('retry'),
    );

    expect(events, ['request', 'retry', 'request', 'retry', 'request']);
  });

  group('failures', () {
    DioException failure({DioExceptionType? type, Object? cause}) =>
        DioException(
          requestOptions: RequestOptions(),
          type: type ?? DioExceptionType.unknown,
          error: cause,
        );

    for (final error in [
      failure(type: DioExceptionType.connectionTimeout),
      failure(type: DioExceptionType.sendTimeout),
      failure(type: DioExceptionType.receiveTimeout),
      failure(type: DioExceptionType.connectionError),
      failure(cause: const SocketException('Connection reset by peer')),
      failure(cause: const HttpException('Proxy failed to establish tunnel')),
      failure(cause: const HandshakeException('Connection terminated')),
    ]) {
      test('$error is a lost connection', () async {
        server.answer = (_) => throw error;

        await expectLater(http.request('GET', _file), isLostConnection);
      });
    }

    for (final error in [
      failure(type: DioExceptionType.badCertificate),
      failure(
        cause: const HandshakeException(
          'Handshake error in client (OS Error: CERTIFICATE_VERIFY_FAILED: '
          'self signed certificate(handshake.cc:393))',
        ),
      ),
    ]) {
      test('$error is a refused certificate, which stays refused', () async {
        await online(() {
          server.answer = (_) => throw error;
          return expectLater(
            http.request('GET', _file),
            throwsA(
              isA<CloudBackendException>()
                  .having(
                    (error) => error,
                    'type',
                    isNot(isA<CloudConnectionLostException>()),
                  )
                  .having((error) => error.message, 'message', contains('证书')),
            ),
          );
        });

        expect(connection.requests, hasLength(1));
        expect(clock.now, Duration.zero);
      });
    }

    test(
      'that have nothing to do with the network are not waited for',
      () async {
        await online(() {
          server.answer = (_) => throw failure(cause: const FormatException());
          return expectLater(
            http.request('GET', _file),
            throwsA(
              isA<CloudBackendException>().having(
                (error) => error,
                'type',
                isNot(isA<CloudConnectionLostException>()),
              ),
            ),
          );
        });

        expect(clock.now, lessThan(_noTime));
      },
    );
  });
}

class _Server implements HttpClientAdapter {
  ResponseBody Function(RequestOptions request) answer = (_) =>
      const TestHttpResponse(200).toResponseBody();

  /// Breaks the connection while an answer arrives.
  Object? breaksOffWith;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final error = breaksOffWith;
    if (error == null) return answer(options);
    Stream<Uint8List> body() async* {
      yield Uint8List(1);
      throw error;
    }

    return ResponseBody(body(), 200);
  }

  @override
  void close({bool force = false}) {}
}
