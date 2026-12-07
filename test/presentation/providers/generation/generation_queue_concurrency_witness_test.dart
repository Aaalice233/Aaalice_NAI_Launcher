import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/replication_queue_blob_store_provider.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/data/models/queue/failure_handling_strategy.dart';
import 'package:nai_launcher/data/models/queue/replication_task.dart';
import 'package:nai_launcher/data/models/queue/replication_task_status.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/data/services/statistics_cache_service.dart';
import 'package:nai_launcher/presentation/providers/dlss_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/queue_execution_provider.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';
import 'package:nai_launcher/presentation/services/generation_history_storage_service.dart';

import '../../../helpers/image_generation_test_environment.dart';
import '../../../helpers/memory_queue_blob_store.dart';
import '../../../helpers/queue_execution_harness.dart';

class _Dlss extends Mock implements DlssController {}

class _GatedStatisticsCacheService extends StatisticsCacheService {
  final Completer<void> started = Completer<void>();
  final Completer<void> release = Completer<void>();

  @override
  Future<void> incrementImageCount(int addedCount) async {
    if (!started.isCompleted) started.complete();
    await release.future;
  }
}

class _GatedHistoryStorage extends GenerationHistoryStorageService {
  _GatedHistoryStorage(this._restored) : super(enabled: true);

  final List<GeneratedImage> _restored;
  final Completer<void> loadStarted = Completer<void>();
  final Completer<void> releaseLoad = Completer<void>();
  final List<String> ops = <String>[];
  List<GeneratedImage> persisted = <GeneratedImage>[];

  @override
  Future<List<GeneratedImage>> load() async {
    ops.add('load:start');
    if (!loadStarted.isCompleted) loadStarted.complete();
    await releaseLoad.future;
    ops.add('load:end');
    return _restored;
  }

  @override
  Future<void> persistImages({
    required Iterable<GeneratedImage> changedImages,
    required List<String> order,
  }) async {
    ops.add('persist:${order.join(",")}');
    persisted = changedImages.toList();
  }

  @override
  Future<void> clear() async {
    ops.add('clear');
    persisted = const [];
  }

  @override
  Future<void> flush() async {}
}

class _FixedRandom implements Random {
  _FixedRandom(this.value);
  final int value;

  @override
  int nextInt(int max) => value % max;

  @override
  bool nextBool() => false;

  @override
  double nextDouble() => 0.0;
}

Uint8List _pngBytes() =>
    Uint8List.fromList(img.encodePng(img.Image(width: 2, height: 2)));

void main() {
  setUpImageGenerationTestEnvironment();

  group('CE-G1A: Double-cancel during postprocessing and autosave', () {
    test(
      'second cancel during autosave never settles as completed or advances queue',
      () async {
        final api = MockNAIImageGenerationApiService();
        final dlss = _Dlss();
        final stats = _GatedStatisticsCacheService();
        final postprocessStarted = Completer<void>();
        final saveDir = await Directory.systemTemp.createTemp(
          'nai_double_cancel_',
        );
        addTearDown(() async {
          await Hive.box(
            StorageKeys.settingsBox,
          ).delete(StorageKeys.imageSavePath);
          if (await saveDir.exists()) {
            await saveDir.delete(recursive: true);
          }
        });
        await Hive.box(
          StorageKeys.settingsBox,
        ).put(StorageKeys.imageSavePath, saveDir.path);

        final original = _pngBytes();
        final submitted = <String>[];
        when(
          () => api.generateImageStream(
            any(),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
            focusedContextCrop: any(named: 'focusedContextCrop'),
            cancellationLease: any(named: 'cancellationLease'),
          ),
        ).thenAnswer((call) {
          submitted.add((call.positionalArguments.single as ImageParams).prompt);
          return Stream.value(ImageStreamChunk.complete(original));
        });
        when(() => api.cancelGeneration(any())).thenReturn(null);
        when(dlss.automaticSnapshot).thenReturn((
          bytes,
          cancelled,
          onPhase,
        ) async {
          if (postprocessStarted.isCompleted) return bytes;
          postprocessStarted.complete();
          await cancelled;
          throw StateError('NR cancelled');
        });

        final tasks = [
          ReplicationTask.create(prompt: 'first'),
          ReplicationTask.create(prompt: 'second'),
        ];
        final generation = ImageGenerationNotifier();
        final container = buildControlledQueueContainer(
          tasks,
          generation,
          localStorage: NoRetryLocalStorageService(),
          extraOverrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            dlssProvider.overrideWithBuild((_, _) => dlss),
            statisticsCacheServiceProvider.overrideWithValue(stats),
            replicationQueueBlobStoreProvider.overrideWithValue(
              memoryQueueBlobStore(),
            ),
            generationSessionPersistenceEnabledProvider.overrideWithValue(false),
          ],
        );
        addTearDown(container.dispose);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(true);
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);

        final queue = container.read(queueExecutionNotifierProvider.notifier);
        expect(await queue.startQueue(), QueueStartResult.started);
        await postprocessStarted.future;

        final settled = generation.waitUntilGenerationInvocationSettled();
        // Cancel #1 during postprocessing.
        generation.cancel();
        // Wait until autosave of the arrived original image is in-flight.
        await stats.started.future;
        // Cancel #2 during autosave.
        generation.cancel();
        stats.release.complete();

        final outcome = await settled;
        await container.pump();
        await Future<void>.delayed(Duration.zero);

        expect(outcome, isA<GenerationRunCancelled>());
        final imageState = container.read(imageGenerationNotifierProvider);
        expect(imageState.status, GenerationStatus.cancelled);
        expect(imageState.displayImages.single.bytes, original);
        expect(container.read(queueExecutionNotifierProvider).isIdle, isTrue);
        expect(
          container.read(queueExecutionNotifierProvider).completedCount,
          1,
        );
        expect(container.read(replicationQueueNotifierProvider).tasks, [
          tasks[1],
        ]);
        expect(submitted, ['first']);
      },
    );
  });

  group('CE-G2A: History clear vs async loadHistory resurrection', () {
    test(
      'clearHistory during in-flight loadHistory prevents stale history from reappearing or re-persisting',
      () async {
        final stale = GeneratedImage.create(
          _pngBytes(),
          width: 512,
          height: 768,
        );
        final storage = _GatedHistoryStorage([stale]);
        final container = ProviderContainer(
          overrides: [
            authNotifierProvider.overrideWith(AuthenticatedAuthNotifier.new),
            generationSessionPersistenceEnabledProvider.overrideWithValue(true),
            generationHistoryStorageServiceProvider.overrideWithValue(storage),
          ],
        );
        addTearDown(container.dispose);
        final notifier = container.read(imageGenerationNotifierProvider.notifier);

        final restoreFuture = notifier.ensureGenerationHistoryRestored();
        await storage.loadStarted.future;

        notifier.clearHistory();
        storage.releaseLoad.complete();
        await restoreFuture;
        await Future<void>.delayed(Duration.zero);

        final state = container.read(imageGenerationNotifierProvider);
        expect(state.history, isEmpty);
        expect(state.displayImages, isEmpty);
        expect(storage.persisted, isEmpty);
        expect(
          storage.ops.where((op) => op.startsWith('persist:')),
          isEmpty,
        );
      },
    );
  });

  group('CE-G3A: Seed uint32 bounds, -1 sentinel, and batch/totalImages guards', () {
    test(
      'coordinator preserves -1 sentinel and wraps derived uint32 batch/image seeds',
      () async {
        final api = MockNAIImageGenerationApiService();
        final capturedSeeds = <int>[];
        final imageBytes = _pngBytes();
        when(
          () => api.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
            focusedContextCrop: any(named: 'focusedContextCrop'),
            cancellationLease: any(named: 'cancellationLease'),
          ),
        ).thenAnswer((call) async {
          final params = call.positionalArguments.single as ImageParams;
          capturedSeeds.add(params.seed);
          return (<Uint8List>[imageBytes], <int, String>{});
        });

        when(
          () => api.generateImageWithEncodingsCancellable(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
            focusedContextCrop: any(named: 'focusedContextCrop'),
            cancellationLease: any(named: 'cancellationLease'),
          ),
        ).thenAnswer((call) async {
          final params = call.positionalArguments.single as ImageParams;
          capturedSeeds.add(params.seed);
          return (<Uint8List>[imageBytes], <int, String>{});
        });

        final coordinator = ImageGenerationCoordinator(
          apiService: api,
          delay: (_) async {},
          random: _FixedRandom(4294967294),
        );

        // 1. Preserve -1 automatic seed sentinel when materializeRandomSeed is false.
        final autoCmd = GenerationCommand(
          runId: 1,
          params: const ImageParams(prompt: 'auto', seed: -1),
          batchCount: 2,
          batchSize: 2,
          materializeRandomSeed: false,
          requestEachImage: true,
          streamPreviewEnabled: false,
          prepareBatch: (_, p) async => p,
        );
        final autoHandle = coordinator.start(autoCmd);
        final autoEvents = await coordinator
            .execute(autoCmd, autoHandle)
            .toList();
        expect(autoEvents.last, isA<GenerationCompleted>());
        expect(capturedSeeds, [-1, -1, -1, -1]);

        // 2. Derived batch + image seeds wrap within uint32 (0..4294967295).
        capturedSeeds.clear();
        final wrapCmd = GenerationCommand(
          runId: 2,
          params: const ImageParams(prompt: 'wrap', seed: 4294967294),
          batchCount: 3,
          batchSize: 2,
          materializeRandomSeed: false,
          requestEachImage: true,
          streamPreviewEnabled: false,
          prepareBatch: (_, p) async => p,
        );
        final wrapHandle = coordinator.start(wrapCmd);
        final wrapEvents = await coordinator
            .execute(wrapCmd, wrapHandle)
            .toList();
        expect(wrapEvents.last, isA<GenerationCompleted>());
        expect(capturedSeeds, [4294967294, 4294967295, 4294967295, 0, 0, 1]);
        expect(
          capturedSeeds.every((seed) => seed >= 0 && seed <= 4294967295),
          isTrue,
        );
      },
    );

    test(
      'provider rejects out-of-range explicit seeds and invalid batch sizes before dispatch',
      () async {
        final api = MockNAIImageGenerationApiService();
        final container = ProviderContainer(
          overrides: [
            authNotifierProvider.overrideWith(AuthenticatedAuthNotifier.new),
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
          ],
        );
        addTearDown(container.dispose);
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);

        final notifier = container.read(imageGenerationNotifierProvider.notifier);
        const base = ImageParams(
          prompt: '1girl',
          width: 512,
          height: 768,
          nSamples: 1,
        );

        final negSeed = await notifier.generate(base.copyWith(seed: -2));
        expect(negSeed, isA<GenerationRejected>());

        final overflowSeed = await notifier.generate(
          base.copyWith(seed: 4294967296),
        );
        expect(overflowSeed, isA<GenerationRejected>());

        final zeroBatchOverride = await notifier.generate(
          base,
          batchSizeOverride: 0,
        );
        expect(zeroBatchOverride, isA<GenerationRejected>());

        final tooLargeBatchOverride = await notifier.generate(
          base,
          batchSizeOverride: 5,
        );
        expect(tooLargeBatchOverride, isA<GenerationRejected>());

        final zeroSamples = await notifier.generate(base.copyWith(nSamples: 0));
        expect(zeroSamples, isA<GenerationRejected>());

        verifyNever(
          () => api.generateImageStream(
            any(),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
            focusedContextCrop: any(named: 'focusedContextCrop'),
            cancellationLease: any(named: 'cancellationLease'),
          ),
        );
        verifyNever(
          () => api.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
            focusedContextCrop: any(named: 'focusedContextCrop'),
            cancellationLease: any(named: 'cancellationLease'),
          ),
        );
      },
    );

    test(
      'corrupted restored imagesPerRequest=0 never divides by zero or produces NaN progress',
      () async {
        final api = MockNAIImageGenerationApiService();
        final imageBytes = _pngBytes();
        when(
          () => api.generateImageStream(
            any(),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
            focusedContextCrop: any(named: 'focusedContextCrop'),
            cancellationLease: any(named: 'cancellationLease'),
          ),
        ).thenAnswer((_) => Stream.value(ImageStreamChunk.complete(imageBytes)));

        await Hive.box(
          StorageKeys.settingsBox,
        ).put(StorageKeys.imagesPerRequest, 0);

        final container = ProviderContainer(
          overrides: [
            authNotifierProvider.overrideWith(AuthenticatedAuthNotifier.new),
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
          ],
        );
        addTearDown(container.dispose);
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);

        final progresses = <double>[];
        final sub = container.listen<double>(
          imageGenerationNotifierProvider.select((s) => s.progress),
          (_, next) => progresses.add(next),
        );
        addTearDown(sub.close);

        final notifier = container.read(imageGenerationNotifierProvider.notifier);
        final outcome = await notifier.generate(
          const ImageParams(prompt: '1girl', width: 512, height: 768, nSamples: 1),
        );

        expect(outcome, isA<GenerationRunCompleted>());
        expect(progresses.every((p) => p.isFinite && p >= 0 && p <= 1), isTrue);
      },
    );
  });

  group('CE-Q1A & CE-Q1B: Queue reset() revision isolation and paused+skip lock cleanup', () {
    test(
      'CE-Q1A: reset() fences in-flight retry timer and resets running task',
      () {
        fakeAsync((async) {
          final run = QueueRun(
            async,
            prompts: ['first', 'second'],
            localStorage: ConfiguredLocalStorageService(
              retryCount: 3,
              retryIntervalSeconds: 2.0,
            ),
          );
          try {
            // Task 0 fails -> enters 2s retry timer.
            run.generation.fail(0);
            run.generation.settle(0);
            run.flush();
            expect(run.state.retryCount, 1);

            // Reset mid-retry.
            run.execution.reset();
            run.flush();
            expect(run.state.isIdle, isTrue);
            expect(run.state.currentTaskId, isNull);
            expect(
              run.container
                  .read(replicationQueueNotifierProvider)
                  .tasks
                  .first
                  .status,
              ReplicationTaskStatus.pending,
            );

            // Start a brand-new queue session.
            run.execution.startQueue();
            run.flush();
            expect(run.state.status, QueueExecutionStatus.running);
            final startedCountBeforeTimer = run.started.length;

            // Advance past the stale 2s retry timer.
            async.elapse(const Duration(seconds: 3));
            run.flush();

            // Stale retry timer MUST NOT overwrite new running session to ready or re-submit.
            expect(run.state.status, QueueExecutionStatus.running);
            expect(run.started.length, startedCountBeforeTimer);
          } finally {
            run.dispose();
          }
        });
      },
    );

    test(
      'CE-Q1B: paused + skip failure clears currentTaskId and executionLockedTaskId',
      () {
        fakeAsync((async) {
          final run = QueueRun(
            async,
            prompts: ['first', 'second'],
            strategy: FailureHandlingStrategy.skip,
            localStorage: NoRetryLocalStorageService(),
          );
          try {
            // Pause while task 0 is running.
            run.execution.pause();
            run.flush();
            expect(run.state.isPaused, isTrue);

            // Task 0 fails with skip strategy -> moves to failed pool.
            run.generation.fail(0);
            run.generation.settle(0);
            run.flush();

            final queueState = run.container.read(
              replicationQueueNotifierProvider,
            );
            expect(queueState.failedTasks.map((t) => t.id), [run.tasks[0].id]);
            expect(queueState.tasks.map((t) => t.id), [run.tasks[1].id]);
            expect(run.state.isPaused, isTrue);
            expect(run.state.currentTaskId, isNull);
            expect(queueState.executionLockedTaskId, isNull);
          } finally {
            run.dispose();
          }
        });
      },
    );
  });
}
