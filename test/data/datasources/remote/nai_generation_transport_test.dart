import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_generation_pacer.dart';
import 'package:nai_launcher/data/datasources/remote/nai_generation_transport.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_upload_cache.dart';

const _quietPeriod = NaiGenerationTransport.orphanQuietPeriod;
const _tick = Duration(milliseconds: 1);

void main() {
  late _PendingAdapter adapter;
  late NaiGenerationTransport transport;

  setUp(() {
    adapter = _PendingAdapter();
    transport = NaiGenerationTransport(
      Dio()..httpClientAdapter = adapter,
      NaiApiEndpointService(),
    );
  });

  _Sent<Uint8List> sendZip([NaiGenerationCancellationLease? lease]) {
    final request = transport.beginRequest(lease);
    return _Sent(
      request,
      transport
          .sendZip(_requestData, request)
          .whenComplete(() => transport.completeRequest(request)),
    );
  }

  _Sent<ResponseBody> sendStream() {
    final request = transport.beginRequest();
    return _Sent(request, transport.sendStream(_requestData, request));
  }

  void orphanOne(FakeAsync async) {
    sendZip();
    async.elapse(Duration.zero);
    transport.cancelCurrentRequest();
    async.elapse(Duration.zero);
    expect(adapter.sent, 1);
  }

  group('after a request is cut off', () {
    test('the next request waits out the quiet period', () {
      fakeAsync((async) {
        orphanOne(async);

        sendZip();
        async.elapse(_quietPeriod - _tick);
        expect(adapter.sent, 1);

        async.elapse(_tick);
        expect(adapter.sent, 2);
      });
    });

    test('the wait counts from the cut-off, not from the next request', () {
      fakeAsync((async) {
        orphanOne(async);
        async.elapse(const Duration(seconds: 6));

        sendZip();
        async.elapse(_quietPeriod - const Duration(seconds: 6) - _tick);
        expect(adapter.sent, 1);

        async.elapse(_tick);
        expect(adapter.sent, 2);
      });
    });

    test('a request made after the quiet period is sent at once', () {
      fakeAsync((async) {
        orphanOne(async);
        async.elapse(_quietPeriod);

        sendZip();
        async.elapse(Duration.zero);

        expect(adapter.sent, 2);
      });
    });

    test('cancelling a held request sends nothing and keeps the deadline', () {
      fakeAsync((async) {
        orphanOne(async);
        async.elapse(const Duration(seconds: 3));

        final held = sendZip();
        async.elapse(const Duration(seconds: 2));
        transport.cancelCurrentRequest();
        async.elapse(Duration.zero);
        expect(held.failure, _isCancellation);
        expect(adapter.sent, 1);

        sendZip();
        async.elapse(_quietPeriod - const Duration(seconds: 5) - _tick);
        expect(adapter.sent, 1);

        async.elapse(_tick);
        expect(adapter.sent, 2);
      });
    });

    test('a later cut-off restarts the wait for requests already held', () {
      fakeAsync((async) {
        final first = transport.createCancellationLease();
        final second = transport.createCancellationLease();
        sendZip(first);
        sendZip(second);
        async.elapse(Duration.zero);
        expect(adapter.sent, 2);

        transport.cancelLease(first);
        sendZip();
        async.elapse(const Duration(seconds: 5));
        transport.cancelLease(second);

        async.elapse(_quietPeriod - _tick);
        expect(adapter.sent, 2);

        async.elapse(_tick);
        expect(adapter.sent, 3);
      });
    });

    test('releasing a lease with a request in flight counts as a cut-off', () {
      fakeAsync((async) {
        final lease = transport.createCancellationLease();
        sendZip(lease);
        async.elapse(Duration.zero);
        transport.releaseLease(lease);

        sendZip();
        async.elapse(_quietPeriod - _tick);
        expect(adapter.sent, 1);

        async.elapse(_tick);
        expect(adapter.sent, 2);
      });
    });
  });

  group('cut off, so the next request is held', () {
    void expectNextRequestHeld(FakeAsync async, {required int sentBefore}) {
      sendZip();
      async.elapse(_quietPeriod - _tick);
      expect(adapter.sent, sentBefore);

      async.elapse(_tick);
      expect(adapter.sent, sentBefore + 1);
    }

    test('no response before the receive timeout', () {
      fakeAsync((async) {
        sendZip();
        async.elapse(Duration.zero);
        adapter.fail(0, DioExceptionType.receiveTimeout);
        async.elapse(Duration.zero);

        expectNextRequestHeld(async, sentBefore: 1);
      });
    });

    test('a stream cancelled before it ends', () {
      fakeAsync((async) {
        final stream = sendStream();
        async.elapse(Duration.zero);
        final body = adapter.respondWithStream(0);
        async.elapse(Duration.zero);
        stream.response!.data!.stream.listen((_) {}, onError: (_) {});
        body.add(Uint8List.fromList([1]));
        async.elapse(Duration.zero);

        transport.cancelCurrentRequest();
        async.elapse(Duration.zero);

        expectNextRequestHeld(async, sentBefore: 1);
      });
    });

    test('a stream that breaks off', () {
      fakeAsync((async) {
        final stream = sendStream();
        async.elapse(Duration.zero);
        final body = adapter.respondWithStream(0);
        async.elapse(Duration.zero);
        stream.response!.data!.stream.listen((_) {}, onError: (_) {});
        body.addError(const _ConnectionLost());
        async.elapse(Duration.zero);

        expectNextRequestHeld(async, sentBefore: 1);
      });
    });
  });

  group('not cut off, so the next request is sent at once', () {
    void expectNextRequestSent(FakeAsync async, {required int sentBefore}) {
      sendZip();
      async.elapse(Duration.zero);
      expect(adapter.sent, sentBefore + 1);
    }

    test('a response received in full', () {
      fakeAsync((async) {
        sendZip();
        async.elapse(Duration.zero);
        adapter.respond(0, ResponseBody.fromBytes(const [0x50, 0x4b], 200));
        async.elapse(Duration.zero);

        expectNextRequestSent(async, sentBefore: 1);
      });
    });

    test('a stream read to its end', () {
      fakeAsync((async) {
        final stream = sendStream();
        async.elapse(Duration.zero);
        final body = adapter.respondWithStream(0);
        async.elapse(Duration.zero);
        stream.response!.data!.stream.listen((_) {});
        body
          ..add(Uint8List.fromList([1]))
          ..close();
        async.elapse(Duration.zero);

        expectNextRequestSent(async, sentBefore: 1);
      });
    });

    test('a stream the reader left without cancelling', () {
      fakeAsync((async) {
        final stream = sendStream();
        async.elapse(Duration.zero);
        final body = adapter.respondWithStream(0);
        async.elapse(Duration.zero);
        final reader = stream.response!.data!.stream.listen((_) {});
        body.add(Uint8List.fromList([1]));
        async.elapse(Duration.zero);
        reader.cancel();
        transport.completeRequest(stream.request);
        async.elapse(Duration.zero);

        expectNextRequestSent(async, sentBefore: 1);
      });
    });

    test('an error status from the server', () {
      fakeAsync((async) {
        final rejected = sendZip();
        async.elapse(Duration.zero);
        adapter.respond(0, ResponseBody.fromString('{"statusCode":429}', 429));
        async.elapse(Duration.zero);
        expect(rejected.failure, isA<DioException>());

        expectNextRequestSent(async, sentBefore: 1);
      });
    });

    test('a connection that was never made', () {
      fakeAsync((async) {
        sendZip();
        async.elapse(Duration.zero);
        adapter.fail(0, DioExceptionType.connectionError);
        async.elapse(Duration.zero);

        expectNextRequestSent(async, sentBefore: 1);
      });
    });

    test('a request cancelled while its upload was still prepared', () {
      fakeAsync((async) {
        final credential = Completer<String?>();
        transport = NaiGenerationTransport(
          Dio()..httpClientAdapter = adapter,
          NaiApiEndpointService(),
          NaiImageUploadCache(() => credential.future),
        );
        final preparing = sendZip();
        async.elapse(Duration.zero);
        transport.cancelCurrentRequest();
        credential.complete('pst-account');
        async.elapse(Duration.zero);
        expect(preparing.failure, _isCancellation);
        expect(adapter.sent, 0);

        expectNextRequestSent(async, sentBefore: 0);
      });
    });
  });

  group('with a minimum interval', () {
    const interval = Duration(seconds: 5);

    void drive(void Function(FakeAsync async) body) => fakeAsync((async) {
      transport = NaiGenerationTransport(
        Dio()..httpClientAdapter = adapter,
        NaiApiEndpointService(),
        null,
        _quietPeriod,
        NaiGenerationPacer(
          readInterval: () => interval,
          now: () => DateTime.utc(2026).add(async.elapsed),
        ),
      );
      body(async);
    });

    void expectNextRequestAfter(Duration wait, FakeAsync async) {
      final sentBefore = adapter.sent;
      sendZip();
      async.elapse(wait - _tick);
      expect(adapter.sent, sentBefore);

      async.elapse(_tick);
      expect(adapter.sent, sentBefore + 1);
    }

    void respondZip(int index, FakeAsync async, {int status = 200}) {
      adapter.respond(index, ResponseBody.fromBytes(const [0x50], status));
      async.elapse(Duration.zero);
    }

    test('the next request waits from the end of the response', () {
      drive((async) {
        sendZip();
        async.elapse(const Duration(seconds: 20));
        respondZip(0, async);

        expectNextRequestAfter(interval, async);
      });
    });

    test('a stream holds its turn until it is read to the end', () {
      drive((async) {
        final stream = sendStream();
        async.elapse(Duration.zero);
        final body = adapter.respondWithStream(0);
        async.elapse(Duration.zero);
        stream.response!.data!.stream.listen((_) {});

        sendZip();
        async.elapse(const Duration(minutes: 1));
        expect(adapter.sent, 1);

        body.close();
        async.elapse(Duration.zero);
        transport.completeRequest(stream.request);
        async.elapse(interval);
        expect(adapter.sent, 2);
      });
    });

    test('a request the server refused counts as well', () {
      drive((async) {
        sendZip();
        async.elapse(Duration.zero);
        respondZip(0, async, status: 500);

        expectNextRequestAfter(interval, async);
      });
    });

    test('a request that never reached the server does not count', () {
      drive((async) {
        sendZip();
        async.elapse(Duration.zero);
        adapter.fail(0, DioExceptionType.connectionError);
        async.elapse(Duration.zero);

        sendZip();
        async.elapse(Duration.zero);
        expect(adapter.sent, 2);
      });
    });

    test('a refusal resent in another form is still the same generation', () {
      drive((async) {
        final stream = sendStream();
        async.elapse(Duration.zero);
        adapter.respond(0, ResponseBody.fromBytes(const [], 405));
        async.elapse(Duration.zero);
        expect(stream.failure, isA<DioException>());
        transport
          ..discountRequest(stream.request)
          ..completeRequest(stream.request);

        sendZip();
        async.elapse(Duration.zero);
        expect(adapter.sent, 2);
      });
    });

    test('waiting ahead of sending takes the turn only once', () {
      drive((async) {
        sendZip();
        async.elapse(Duration.zero);
        respondZip(0, async);

        final request = transport.beginRequest();
        var hasTurn = false;
        transport.waitForTurn(request).then((_) => hasTurn = true);
        async.elapse(interval);
        expect(hasTurn, isTrue);
        expect(adapter.sent, 1);

        transport.sendZip(_requestData, request);
        async.elapse(Duration.zero);
        expect(adapter.sent, 2);
      });
    });

    test('cancelling a held request sends nothing and frees the turn', () {
      drive((async) {
        sendZip();
        async.elapse(Duration.zero);
        respondZip(0, async);

        final held = sendZip();
        async.elapse(const Duration(seconds: 2));
        transport.cancelCurrentRequest();
        async.elapse(Duration.zero);
        expect(held.failure, _isCancellation);

        expectNextRequestAfter(interval - const Duration(seconds: 2), async);
      });
    });

    test('a cut-off request still holds the next one for longer', () {
      drive((async) {
        orphanOne(async);

        expectNextRequestAfter(_quietPeriod, async);
      });
    });
  });
}

final _requestData = <String, dynamic>{
  'input': 'quiet period',
  'model': 'nai-diffusion-4-5-full',
  'action': 'generate',
  'parameters': <String, dynamic>{'width': 832},
};

final _isCancellation = isA<DioException>().having(
  (error) => error.type,
  'type',
  DioExceptionType.cancel,
);

class _ConnectionLost implements Exception {
  const _ConnectionLost();
}

class _Sent<T> {
  _Sent(this.request, Future<Response<T>> sending) {
    sending.then<void>(
      (value) => response = value,
      onError: (Object error) => failure = error,
    );
  }

  final NaiGenerationRequest request;
  Response<T>? response;
  Object? failure;
}

class _PendingAdapter implements HttpClientAdapter {
  final List<RequestOptions> _requests = [];
  final List<Completer<ResponseBody>> _responses = [];

  int get sent => _requests.length;

  void respond(int index, ResponseBody body) =>
      _responses[index].complete(body);

  StreamController<Uint8List> respondWithStream(int index) {
    final body = StreamController<Uint8List>();
    respond(index, ResponseBody(body.stream, 200));
    return body;
  }

  void fail(int index, DioExceptionType type) =>
      _responses[index].completeError(
        DioException(requestOptions: _requests[index], type: type),
      );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    _requests.add(options);
    final response = Completer<ResponseBody>();
    _responses.add(response);
    return response.future;
  }

  @override
  void close({bool force = false}) {}
}
