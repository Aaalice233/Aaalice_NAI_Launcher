import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/network/critical_network_activity.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_generation_pacer.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_command.dart';
import 'package:nai_launcher/presentation/providers/generation/image_generation_coordinator.dart';

const _interval = Duration(seconds: 5);
const _tick = Duration(milliseconds: 1);
const _params = ImageParams(prompt: 'paced');

void main() {
  late _ScriptedAdapter adapter;
  late CriticalNetworkActivityCoordinator networkActivity;
  late NaiGenerationPacer pacer;
  late NAIImageGenerationApiService service;

  void drive(void Function(FakeAsync async) body) => fakeAsync((async) {
    adapter = _ScriptedAdapter();
    networkActivity = CriticalNetworkActivityCoordinator();
    pacer = NaiGenerationPacer(
      readInterval: () => _interval,
      now: () => DateTime.utc(2026).add(async.elapsed),
    );
    final dio = Dio()..httpClientAdapter = adapter;
    final endpoint = NaiApiEndpointService();
    service = NAIImageGenerationApiService(
      dio,
      NAIImageEnhancementApiService(dio, endpoint),
      endpoint,
      networkActivity,
      null,
      Duration.zero,
      pacer,
    );
    body(async);
  });

  void endOneRequest(FakeAsync async) {
    adapter.answer = _serverError;
    service.generateImage(_params).ignore();
    async.elapse(Duration.zero);
    expect(adapter.sent, 1);
    expect(pacer.remaining, _interval);
  }

  for (final streaming in [false, true]) {
    Future<Object?> generate() => streaming
        ? service.generateImageStream(_params).toList()
        : service.generateImage(_params);

    group(streaming ? 'a streamed request' : 'a request without streaming', () {
      test('is not network activity until its turn comes', () {
        drive((async) {
          endOneRequest(async);
          adapter.answer = null;

          generate().ignore();
          async.elapse(_interval - _tick);
          expect(pacer.isHolding, isTrue);
          expect(networkActivity.isActive, isFalse);
          expect(adapter.sent, 1);

          async.elapse(_tick);
          expect(pacer.isHolding, isFalse);
          expect(networkActivity.isActive, isTrue);
          expect(adapter.sent, 2);
        });
      });

      test('cancelled while it waits is never sent', () {
        drive((async) {
          endOneRequest(async);

          Object? result;
          generate().then(
            (value) => result = value,
            onError: (Object error) => result = error,
          );
          async.elapse(const Duration(seconds: 1));
          service.cancelGeneration();
          async.elapse(const Duration(minutes: 1));

          expect(adapter.sent, 1);
          expect(networkActivity.isActive, isFalse);
          expect(pacer.isHolding, isFalse);
          if (streaming) {
            expect(
              (result! as List<ImageStreamChunk>).single.error,
              'Cancelled',
            );
          } else {
            expect(
              result,
              isA<DioException>().having(
                (error) => error.type,
                'type',
                DioExceptionType.cancel,
              ),
            );
          }
        });
      });
    });
  }

  group('one click on an endpoint that', () {
    List<Duration> sentAt(
      FakeAsync async,
      ResponseBody Function(int request) answer,
    ) {
      final times = <Duration>[];
      adapter
        ..answer = (() => answer(times.length))
        ..onSent = () => times.add(async.elapsed);
      final coordinator = ImageGenerationCoordinator(
        apiService: service,
        mayContinue: () => false,
      );
      final command = GenerationCommand(
        runId: 1,
        params: _params,
        batchCount: 1,
        batchSize: 1,
        prepareBatch: (_, params) async => params,
      );
      coordinator
          .execute(command, coordinator.start(command))
          .drain<void>()
          .ignore();
      async.elapse(const Duration(minutes: 1));
      return times;
    }

    test('refuses streaming resends without it at once', () {
      drive((async) {
        final times = sentAt(
          async,
          (request) => request == 1
              ? ResponseBody.fromString(
                  '{"message":"Streaming is not allowed for this group"}',
                  400,
                )
              : _serverError(),
        );

        expect(times, [Duration.zero, Duration.zero]);
      });
    });

    test('ends the stream without an image is not asked again', () {
      drive((async) {
        final times = sentAt(
          async,
          (_) => ResponseBody.fromBytes(const [], 200),
        );

        expect(times, [Duration.zero]);
      });
    });

    test('fails is not asked again', () {
      drive((async) {
        expect(sentAt(async, (_) => _serverError()), [Duration.zero]);
      });
    });
  });
}

ResponseBody _serverError() =>
    ResponseBody.fromString('{"message":"Internal error"}', 500);

/// Answers with [answer]; leaves the request open while it is null.
class _ScriptedAdapter implements HttpClientAdapter {
  ResponseBody Function()? answer;
  void Function()? onSent;
  int sent = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    sent++;
    onSent?.call();
    final answer = this.answer;
    return answer == null
        ? Completer<ResponseBody>().future
        : Future.value(answer());
  }

  @override
  void close({bool force = false}) {}
}
