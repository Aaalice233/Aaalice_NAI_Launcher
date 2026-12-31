import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken;
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/comfyui/comfyui_models.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';
import 'package:nai_launcher/core/network/critical_network_activity.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_generation_pacer.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_operation.dart';
import 'package:nai_launcher/presentation/image_batch/upscale_batch_operation.dart';
import 'package:nai_launcher/presentation/providers/comfyui/comfyui_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_auto_continue_setting_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_upscale_coordinator.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_source.dart';
import 'package:path/path.dart' as p;

import '../../helpers/memory_local_storage.dart';

void main() {
  final source = _png(64, 48);
  final result = _png(128, 96);

  test('the result keeps the source metadata, name and kinds', () async {
    final tagged = UnifiedMetadataParser.embedTextChunkOnly(
      source,
      'Comment',
      jsonEncode({'prompt': 'red fox', 'seed': 7, 'steps': 28}),
    );
    final harness = _Harness(
      UpscaleBackend.novelai,
      sources: [
        DerivativeSource(
          fileName: 'photo_redacted.webp',
          readBytes: () async => tagged,
          thumbnail: DerivativeSource.memory(
            bytes: tagged,
            fileName: '',
          ).thumbnail,
          kinds: const {DerivativeKind.mosaic},
        ),
      ],
    )..coordinator.succeedWith(result);

    final copy = await harness.operation.render(0, tagged, CancelToken());

    expect(copy.fileName, 'photo_upscaled_redacted.png');
    expect(copy.fileNameSuffix, '_upscaled_redacted');
    expect(copy.kinds, {DerivativeKind.mosaic});
    expect((copy.width, copy.height), (128, 96));
    expect(copy.metadataPreserved, isTrue);
    expect(
      UnifiedMetadataParser.extractPngTextData(copy.bytes)['Comment'],
      contains('red fox'),
    );
    final request = harness.coordinator.requests.single;
    expect(request.source, same(tagged));
    expect(request.settings, harness.settings);
    expect(request.announces, isFalse, reason: '进度面板统一汇报');
  });

  group('NovelAI', () {
    test('a source over the size limit never becomes a request', () async {
      final harness = _Harness(UpscaleBackend.novelai);
      final huge = _png(2048, 1600);
      await expectLater(
        harness.operation.render(0, huge, CancelToken()),
        throwsA(isA<UpscaleSourceTooLargeException>()),
      );
      expect(harness.coordinator.requests, isEmpty);
      expect(
        harness.operation.halts(const UpscaleSourceTooLargeException()),
        isFalse,
      );
    });

    test('every rejected request halts and none is sent again', () async {
      final harness = _Harness(UpscaleBackend.novelai);
      harness.coordinator.rejectWith(
        ImageUpscaleFailure.requestFailed,
        detail: '429',
      );
      final error = await _errorOf(
        harness.operation.render(0, source, CancelToken()),
      );
      expect(error, isA<UpscaleBatchException>());
      expect((error as UpscaleBatchException).detail, '429');
      expect(harness.operation.halts(error), isTrue);
      expect(harness.coordinator.requests, hasLength(1));
    });

    test('only problems of the image itself let the batch go on', () {
      final operation = _Harness(UpscaleBackend.novelai).operation;
      expect(
        operation.halts(const ImageBatchSourceException('unreadable')),
        isFalse,
      );
      expect(
        operation.halts(
          const UpscaleBatchException(ImageUpscaleFailure.sourceDecodeFailed),
        ),
        isFalse,
      );
      expect(operation.halts(StateError('unexpected')), isTrue);
    });

    test('continues by itself only while the user allows it', () async {
      final harness = _Harness(UpscaleBackend.novelai);
      expect(harness.operation.continuesAutomatically, isFalse);
      expect(harness.operation.canInterrupt, isFalse);
      final setting = harness.container.read(
        generationAutoContinueAllowedProvider.notifier,
      );
      await setting.set(true);
      expect(harness.operation.continuesAutomatically, isTrue);
      await setting.set(false);
      expect(harness.operation.continuesAutomatically, isFalse);
    });

    // 假时钟里不能让结果走到后台补元数据那一步：它会一直占着全局计算槽位
    test('waits until no other NovelAI request is running', () {
      fakeAsync((async) {
        final harness = _Harness(UpscaleBackend.novelai)
          ..coordinator.rejectWith(ImageUpscaleFailure.requestFailed);
        final generation = CriticalNetworkActivityCoordinator.instance.acquire(
          CriticalNetworkActivityType.imageGeneration,
        );
        harness.operation.render(0, source, CancelToken()).ignore();
        async.elapse(const Duration(seconds: 30));
        expect(harness.coordinator.requests, isEmpty);

        generation.release();
        async.elapse(const Duration(seconds: 1));
        expect(harness.coordinator.requests, hasLength(1));
      });
    });

    test('keeps the minimum interval between two images', () {
      fakeAsync((async) {
        final harness = _Harness(
          UpscaleBackend.novelai,
          interval: const Duration(seconds: 20),
          elapsed: () => async.elapsed,
        )..coordinator.rejectWith(ImageUpscaleFailure.requestFailed);
        harness.operation.render(0, source, CancelToken()).ignore();
        async.elapse(const Duration(seconds: 1));
        expect(harness.coordinator.requests, hasLength(1));

        harness.operation.render(0, source, CancelToken()).ignore();
        async.elapse(const Duration(seconds: 15));
        expect(harness.coordinator.requests, hasLength(1));
        expect(harness.pacer.isHolding, isTrue);
        async.elapse(const Duration(seconds: 5));
        expect(harness.coordinator.requests, hasLength(2));
      });
    });

    test('stopping before the request is sent costs nothing', () {
      fakeAsync((async) {
        final harness = _Harness(
          UpscaleBackend.novelai,
          interval: const Duration(seconds: 20),
          elapsed: () => async.elapsed,
        )..coordinator.rejectWith(ImageUpscaleFailure.requestFailed);
        harness.operation.render(0, source, CancelToken()).ignore();
        async.elapse(const Duration(seconds: 1));

        final cancelToken = CancelToken();
        Object? error;
        _errorOf(
          harness.operation.render(0, source, cancelToken),
        ).then((value) => error = value);
        async.elapse(const Duration(seconds: 2));
        cancelToken.cancel();
        async.elapse(const Duration(milliseconds: 1));
        expect(error, isA<ImageBatchInterruptedException>());
        async.elapse(const Duration(minutes: 1));
        expect(harness.coordinator.requests, hasLength(1));
      });
    });

    test('an upscale started elsewhere first only delays this one', () {
      fakeAsync((async) {
        final harness = _Harness(
          UpscaleBackend.novelai,
          interval: const Duration(seconds: 20),
          elapsed: () => async.elapsed,
        );
        harness.coordinator
          ..rejectOnce(ImageUpscaleFailure.busy)
          ..rejectWith(ImageUpscaleFailure.requestFailed);
        harness.operation.render(0, source, CancelToken()).ignore();
        async.elapse(const Duration(seconds: 1));
        // 没有发出的请求不占用间隔
        expect(harness.coordinator.requests, hasLength(2));
      });
    });
  });

  group('ComfyUI', () {
    test('runs through on its own without NovelAI pacing', () async {
      final harness = _Harness(
        UpscaleBackend.comfyui,
        interval: const Duration(hours: 1),
      )..coordinator.succeedWith(result);
      expect(harness.operation.continuesAutomatically, isTrue);
      expect(harness.operation.canInterrupt, isTrue);
      await harness.operation.render(0, source, CancelToken());
      await harness.operation.render(0, source, CancelToken());
      expect(harness.coordinator.requests, hasLength(2));
    });

    test('every image waits for the model list, dropped in between', () async {
      final harness = _Harness(
        UpscaleBackend.comfyui,
        comfyModule: ComfyUpscaleModule.seedvr2,
      )..coordinator.succeedWith(result);
      for (var image = 0; image < 3; image++) {
        await harness.operation.render(0, source, CancelToken());
        await pumpEventQueue();
      }
      // 没有别的界面订阅时，清单在两张之间会被回收
      expect(harness.modelListMounts, 3);
      expect(harness.coordinator.modelsReady, [true, true, true]);
    });

    test('a closed server is not reported as missing models', () async {
      final harness = _Harness(
        UpscaleBackend.comfyui,
        comfyModule: ComfyUpscaleModule.seedvr2,
        serverReachable: false,
      );
      final error = await _errorOf(
        harness.operation.render(0, source, CancelToken()),
      );
      expect(harness.coordinator.requests, isEmpty);
      expect(
        (error as UpscaleBatchException).comfyTask?.errorCode,
        ComfyUITaskErrorCode.connectionFailed,
      );
      expect(harness.operation.halts(error), isTrue);
    });

    test('RTX needs no model list', () async {
      final harness = _Harness(
        UpscaleBackend.comfyui,
        comfyModule: ComfyUpscaleModule.rtx,
      )..coordinator.succeedWith(result);
      await harness.operation.render(0, source, CancelToken());
      expect(harness.coordinator.requests, hasLength(1));
      expect(harness.modelListMounts, 0);
    });

    test('closing the app mid-way leaves nothing to cancel', () async {
      final harness = _Harness(UpscaleBackend.comfyui)..coordinator.hold();
      final cancelToken = CancelToken();
      harness.operation.render(0, source, cancelToken).ignore();
      await pumpEventQueue();

      harness.container.dispose();
      cancelToken.cancel();
      await pumpEventQueue();
      expect(harness.cancelCalls, 0);
    });

    test('stopping interrupts the workflow and is not a failure', () async {
      final harness = _Harness(UpscaleBackend.comfyui);
      final running = harness.coordinator.hold();
      final cancelToken = CancelToken();
      final rendering = _errorOf(
        harness.operation.render(0, source, cancelToken),
      );
      await pumpEventQueue();
      cancelToken.cancel();
      await pumpEventQueue();
      expect(harness.cancelCalls, 1);

      running.complete(
        const ImageUpscaleRejected(ImageUpscaleFailure.noResult),
      );
      expect(await rendering, isA<ImageBatchInterruptedException>());
    });

    test('a late stop never cancels a workflow of someone else', () async {
      final harness = _Harness(UpscaleBackend.comfyui)
        ..coordinator.succeedWith(result);
      final cancelToken = CancelToken();
      await harness.operation.render(0, source, cancelToken);
      cancelToken.cancel();
      await pumpEventQueue();
      expect(harness.cancelCalls, 0);
    });

    test('only problems shared by every image halt the batch', () async {
      final harness = _Harness(UpscaleBackend.comfyui);
      bool halts(ImageUpscaleFailure reason, [ComfyUITaskErrorCode? code]) =>
          harness.operation.halts(
            UpscaleBatchException(
              reason,
              comfyTask: ComfyUITaskState(errorCode: code),
            ),
          );
      expect(halts(ImageUpscaleFailure.regularModelUnavailable), isTrue);
      expect(halts(ImageUpscaleFailure.engineUnavailable), isTrue);
      expect(
        halts(
          ImageUpscaleFailure.noResult,
          ComfyUITaskErrorCode.connectionFailed,
        ),
        isTrue,
      );
      for (final code in [
        ComfyUITaskErrorCode.connectionLost,
        ComfyUITaskErrorCode.executionFailed,
      ]) {
        expect(halts(ImageUpscaleFailure.noResult, code), isFalse);
      }
      expect(halts(ImageUpscaleFailure.sourceDecodeFailed), isFalse);
      expect(harness.operation.halts(StateError('other')), isFalse);
    });
  });
}

Future<Object> _errorOf(Future<Object?> future) => future
    .then((_) => throw StateError('expected a failure'))
    .then((value) => value as Object, onError: (Object error) => error);

Uint8List _png(int width, int height) =>
    img.encodePng(img.Image(width: width, height: height), level: 1);

class _Harness {
  _Harness(
    UpscaleBackend backend, {
    ComfyUpscaleModule comfyModule = ComfyUpscaleModule.regular,
    bool serverReachable = true,
    Duration interval = Duration.zero,
    Duration Function()? elapsed,
    List<DerivativeSource>? sources,
  }) : settings = UpscaleWorkflowSettings(
         backend: backend,
         comfyModule: comfyModule,
       ) {
    pacer = NaiGenerationPacer(
      readInterval: () => interval,
      now: elapsed == null
          ? DateTime.now
          : () => DateTime.utc(2026).add(elapsed()),
    );
    container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(MemoryLocalStorage()),
        imageUpscaleCoordinatorProvider.overrideWith(
          (ref) => coordinator = _ScriptedCoordinator(ref),
        ),
        naiGenerationPacerProvider.overrideWithValue(pacer),
        comfyUIConnectionProvider.overrideWith(
          () => _ScriptedConnection(reachable: serverReachable),
        ),
        // 两个 ComfyUI provider 是 autoDispose，每次重新挂载都是新的一份
        comfyUITaskProvider.overrideWith(
          () => _RecordingComfyTask(() => cancelCalls++),
        ),
        comfyUISeedvr2ModelsProvider.overrideWith(
          () => _RecordingModels(() => modelListMounts++),
        ),
      ],
    )..read(imageUpscaleCoordinatorProvider);
    addTearDown(container.dispose);
    operation = container.read(
      Provider(
        (ref) => UpscaleBatchOperation(
          ref,
          sources:
              sources ??
              [
                DerivativeSource.memory(
                  bytes: _png(1, 1),
                  fileName: p.join('photo.png'),
                ),
              ],
          settings: settings,
        ),
      ),
    );
  }

  final UpscaleWorkflowSettings settings;
  int cancelCalls = 0;
  int modelListMounts = 0;
  late final NaiGenerationPacer pacer;
  late final ProviderContainer container;
  late final UpscaleBatchOperation operation;
  late _ScriptedCoordinator coordinator;
}

final class _ScriptedCoordinator extends ImageUpscaleCoordinator {
  _ScriptedCoordinator(super.ref);

  final requests = <ImageUpscaleRequest>[];

  /// 每次执行时模型清单是否已经拉取好。
  final modelsReady = <bool>[];
  final _once = <ImageUpscaleRejected>[];
  Uint8List? _bytes;
  ImageUpscaleRejected? _rejection;
  Completer<ImageUpscaleResult>? _held;

  void succeedWith(Uint8List bytes) => _bytes = bytes;
  void rejectWith(ImageUpscaleFailure reason, {String? detail}) =>
      _rejection = ImageUpscaleRejected(reason, detail: detail);
  void rejectOnce(ImageUpscaleFailure reason) =>
      _once.add(ImageUpscaleRejected(reason));
  Completer<ImageUpscaleResult> hold() => _held = Completer();

  @override
  Future<ImageUpscaleResult> execute(
    ImageUpscaleRequest request, {
    required ImageUpscaleAdopter adopt,
  }) async {
    requests.add(request);
    if (request.settings.needsComfyModelList) {
      modelsReady.add(ref.read(comfyUISeedvr2ModelsProvider).isNotEmpty);
    }
    if (_once.isNotEmpty) return _once.removeAt(0);
    if (_held case final held?) return held.future;
    if (_rejection case final rejection?) return rejection;
    final size = img.PngDecoder().startDecode(_bytes!)!;
    await adopt(
      ImageUpscaleOutput(
        bytes: _bytes!,
        kind: ImageUpscaleKind.novelAi,
        width: size.width,
        height: size.height,
      ),
    );
    return const ImageUpscaleSuccess(kind: ImageUpscaleKind.novelAi);
  }
}

final class _ScriptedConnection extends ComfyUIConnection {
  _ScriptedConnection({required this.reachable});

  final bool reachable;

  @override
  ComfyUIConnectionStatus build() => ComfyUIConnectionStatus.disconnected;

  @override
  Future<bool> connect() async {
    if (reachable) state = ComfyUIConnectionStatus.connected;
    return reachable;
  }
}

final class _RecordingComfyTask extends ComfyUITask {
  _RecordingComfyTask(this._onCancel);

  final VoidCallback _onCancel;

  @override
  ComfyUITaskState build() => const ComfyUITaskState();

  @override
  void cancel() => _onCancel();
}

final class _RecordingModels extends ComfyUISeedvr2Models {
  _RecordingModels(this._onMount);

  final VoidCallback _onMount;

  @override
  List<String> build() {
    _onMount();
    return const [];
  }

  @override
  Future<void> fetch({bool force = false}) async {
    await Future<void>.delayed(Duration.zero);
    state = const ['seedvr2_7b.safetensors'];
  }
}
