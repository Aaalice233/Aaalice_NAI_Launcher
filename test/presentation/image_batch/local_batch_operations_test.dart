import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/derivatives/derivative_copy_renderer.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';
import 'package:nai_launcher/core/derivatives/derivative_render.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/data/services/dlss/dlss_device_probe.dart';
import 'package:nai_launcher/data/services/dlss/dlss_environment_service.dart';
import 'package:nai_launcher/data/services/dlss/dlss_options.dart';
import 'package:nai_launcher/data/services/dlss/dlss_worker.dart';
import 'package:nai_launcher/presentation/image_batch/derivative_batch_operation.dart';
import 'package:nai_launcher/presentation/image_batch/dlss_batch_operation.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_operation.dart';
import 'package:nai_launcher/presentation/providers/dlss_provider.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_copy_task.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_source.dart';

import '../../helpers/derivative_editor_fixture.dart';

void main() {
  final bytes = derivativeSourcePng();
  DerivativeSource source(String name) =>
      DerivativeSource.memory(bytes: bytes, fileName: name);

  group('RTX enhancement', () {
    late _MockDlss controller;
    late DlssBatchOperation operation;
    const options = DlssOptions();

    setUpAll(() {
      registerFallbackValue(Uint8List(0));
      registerFallbackValue(options);
    });
    setUp(() {
      controller = _MockDlss();
      when(() => controller.preferenceEnabled).thenReturn(true);
      operation = DlssBatchOperation(
        controller: controller,
        options: options,
        sources: [source('photo.png')],
      );
    });

    void enhanceWith(Future<Uint8List> Function(Future<void>? cancelled) run) =>
        when(
          () => controller.enhance(
            any(),
            any(),
            cancelled: any(named: 'cancelled'),
          ),
        ).thenAnswer(
          (call) => run(call.namedArguments[#cancelled] as Future<void>?),
        );

    test('uses the options fixed at the start', () async {
      enhanceWith((_) async => bytes);
      final copy = await operation.render(0, bytes, CancelToken());
      expect(copy.fileName, 'photo_enhanced.png');
      expect(copy.bytes, same(bytes));
      expect((copy.width, copy.height), (80, 60));
      verify(
        () => controller.enhance(
          bytes,
          options,
          cancelled: any(named: 'cancelled'),
        ),
      ).called(1);
    });

    test('stopping cancels the worker and is not a failure', () async {
      enhanceWith((cancelled) async {
        await cancelled;
        throw const DlssCancelled();
      });
      final cancelToken = CancelToken();
      final rendering = operation.render(0, bytes, cancelToken);
      cancelToken.cancel();
      await expectLater(
        rendering,
        throwsA(isA<ImageBatchInterruptedException>()),
      );
    });

    test('only a broken environment halts the batch', () {
      const environment = DlssEnvironmentException(
        DlssAvailability.initializationFailed,
        'driver',
      );
      expect(operation.halts(environment), isTrue);
      expect(operation.halts(TimeoutException('slow')), isFalse);
      when(() => controller.preferenceEnabled).thenReturn(false);
      expect(operation.halts(StateError('disabled')), isTrue);
    });
  });

  group('watermark and redaction', () {
    const region = MosaicRegion(
      id: 'region',
      left: 0,
      top: 0,
      width: 1,
      height: 1,
      shape: MosaicShape.roundedRectangle,
    );

    test('every image keeps the regions drawn for it', () async {
      final requests = <DerivativeRenderRequest>[];
      final operation = DerivativeBatchOperation(
        [
          DerivativeCopyTask(
            source: source('a.png'),
            preservesMetadata: true,
            mosaic: const DerivativeMosaicLayer(
              settings: MosaicSettings(),
              regions: [region],
            ),
          ),
          DerivativeCopyTask(source: source('b.png'), preservesMetadata: false),
        ],
        renderCopy: (request, {cancellationToken}) async {
          requests.add(request);
          return DerivativeRenderedCopy(
            bytes: bytes,
            fileName: request.sourceFileName,
            kinds: const {DerivativeKind.mosaic},
            width: 1,
            height: 1,
            metadataPreserved: request.preserveMetadata,
          );
        },
      );
      expect(operation.sources.map((source) => source.fileName), [
        'a.png',
        'b.png',
      ]);

      await operation.render(1, bytes, CancelToken());
      await operation.render(0, bytes, CancelToken());
      expect(requests.first.mosaic, isNull);
      expect(requests.first.preserveMetadata, isFalse);
      expect(requests.last.mosaic?.regions, [region]);
      expect(requests.last.sourceBytes, same(bytes));
    });

    test('stopping drops a stalled render at once', () async {
      DerivativeRenderCancellationToken? received;
      final operation = DerivativeBatchOperation(
        [DerivativeCopyTask(source: source('a.png'), preservesMetadata: false)],
        renderCopy: (request, {cancellationToken}) {
          received = cancellationToken;
          return Completer<DerivativeRenderedCopy>().future;
        },
      );
      final cancelToken = CancelToken();
      final rendering = operation.render(0, bytes, cancelToken);
      cancelToken.cancel();
      await expectLater(
        rendering,
        throwsA(isA<ImageBatchInterruptedException>()),
      );
      expect(received?.isCancelled, isTrue);
    });
  });
}

class _MockDlss extends Mock implements DlssController {}
