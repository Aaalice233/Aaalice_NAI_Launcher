import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/utils/inpaint_mask/empty_inpaint_mask_exception.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/data/services/statistics_cache_service.dart';
import 'package:nai_launcher/presentation/providers/dlss_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/services/generation_history_storage_service.dart';

import '../../../helpers/image_generation_test_environment.dart';

const _defaultGenModelSeed = 0x5EED0B02;

final Uint8List _samplePng = Uint8List.fromList(
  img.encodePng(img.Image(width: 2, height: 2)),
);

enum _SeedKind {
  autoSentinel(-1, true),
  validZero(0, true),
  validMax(4294967295, true),
  invalidNegative(-2, false),
  invalidOverflow(4294967296, false);

  const _SeedKind(this.value, this.isValid);
  final int value;
  final bool isValid;
}

sealed class _GenCmd {
  const _GenCmd();
}

final class _CmdStartGen extends _GenCmd {
  const _CmdStartGen({
    required this.seedKind,
    this.batchSizeOverride,
  });
  final _SeedKind seedKind;
  final int? batchSizeOverride;

  bool get expectsRejection =>
      !seedKind.isValid ||
      (batchSizeOverride != null &&
          (batchSizeOverride! < 1 || batchSizeOverride! > 4));

  @override
  String toString() =>
      'startGen(seed=${seedKind.name}:${seedKind.value}, '
      'batch=$batchSizeOverride)';
}

final class _CmdEmitPreview extends _GenCmd {
  const _CmdEmitPreview();
  @override
  String toString() => 'emitPreview()';
}

final class _CmdEmitComplete extends _GenCmd {
  const _CmdEmitComplete();
  @override
  String toString() => 'emitComplete()';
}

final class _CmdEmitStreamError extends _GenCmd {
  const _CmdEmitStreamError();
  @override
  String toString() => 'emitStreamError()';
}

final class _CmdFinishPostprocess extends _GenCmd {
  const _CmdFinishPostprocess();
  @override
  String toString() => 'finishPostprocess()';
}

final class _CmdFailPostprocess extends _GenCmd {
  const _CmdFailPostprocess();
  @override
  String toString() => 'failPostprocess()';
}

final class _CmdCancel extends _GenCmd {
  const _CmdCancel();
  @override
  String toString() => 'cancel()';
}

final class _CmdCancelDuringAutosave extends _GenCmd {
  const _CmdCancelDuringAutosave();
  @override
  String toString() => 'cancelDuringAutosave()';
}

final class _CmdFinishAutosave extends _GenCmd {
  const _CmdFinishAutosave();
  @override
  String toString() => 'finishAutosave()';
}

final class _CmdStartHistoryLoad extends _GenCmd {
  const _CmdStartHistoryLoad();
  @override
  String toString() => 'startHistoryLoad()';
}

final class _CmdCompleteHistoryLoad extends _GenCmd {
  const _CmdCompleteHistoryLoad();
  @override
  String toString() => 'completeHistoryLoad()';
}

final class _CmdClearHistory extends _GenCmd {
  const _CmdClearHistory();
  @override
  String toString() => 'clearHistory()';
}

class _DlssMock extends Mock implements DlssController {}

class _NoCooldownNotifier extends GenerationCooldownNotifier {
  @override
  GenerationCooldownState build() => const GenerationCooldownState();

  @override
  bool tryStartGeneration() => true;

  @override
  Future<void> waitUntilAvailable() async {}
}

class _GatedStatsService extends StatisticsCacheService {
  Completer<void>? started;
  Completer<void>? release;

  bool get isAwaitingRelease => release != null && !release!.isCompleted;

  void armNext() {
    started = Completer<void>();
    release = Completer<void>();
  }

  void completePending() {
    final gate = release;
    if (gate != null && !gate.isCompleted) {
      gate.complete();
    }
  }

  @override
  Future<void> incrementImageCount(int addedCount) async {
    final s = started;
    if (s != null && !s.isCompleted) s.complete();
    final r = release;
    if (r != null) {
      await r.future;
    }
  }
}

class _GatedHistoryStorage extends GenerationHistoryStorageService {
  _GatedHistoryStorage(this.staleImage) : super(enabled: true);

  final GeneratedImage staleImage;
  bool holdNextLoad = false;
  Completer<void>? loadStarted;
  Completer<List<GeneratedImage>>? loadGate;
  final List<String> ops = <String>[];
  List<String> lastPersistedOrder = const [];

  bool get hasPendingLoad => loadGate != null && !loadGate!.isCompleted;

  void releasePendingLoad() {
    final gate = loadGate;
    if (gate != null && !gate.isCompleted) {
      gate.complete([staleImage]);
    }
  }

  @override
  Future<List<GeneratedImage>> load() async {
    ops.add('load:start');
    final started = loadStarted;
    if (started != null && !started.isCompleted) {
      started.complete();
    }
    if (!holdNextLoad) {
      ops.add('load:end');
      return const [];
    }
    holdNextLoad = false;
    final gate = Completer<List<GeneratedImage>>();
    loadGate = gate;
    final items = await gate.future;
    ops.add('load:end');
    return items;
  }

  @override
  Future<void> persistImages({
    required Iterable<GeneratedImage> changedImages,
    required List<String> order,
  }) async {
    ops.add('persist:${order.join(",")}');
    lastPersistedOrder = List<String>.of(order);
  }

  @override
  Future<void> clear() async {
    ops.add('clear');
    lastPersistedOrder = const [];
  }

  @override
  Future<void> flush() async {}
}

class _GenModelCoverage {
  int validDispatches = 0;
  int rejectedBounds = 0;
  int postprocessCancels = 0;
  int autosaveDoubleCancels = 0;
  int historyClearRaces = 0;
}

Future<void> _pumpEventLoopTurns([int turns = 4]) async {
  for (var i = 0; i < turns; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Executes a deterministic command trace against real [ImageGenerationNotifier].
/// Returns `null` when all invariants hold, or a violation string otherwise.
Future<String?> _evaluateGenTrace(
  List<_GenCmd> trace, {
  required String saveDirPath,
  _GenModelCoverage? coverage,
}) async {
  final api = MockNAIImageGenerationApiService();
  final dlss = _DlssMock();
  final stats = _GatedStatsService();
  final staleHistoryImage = GeneratedImage.create(
    _samplePng,
    width: 512,
    height: 768,
  );
  final historyStorage = _GatedHistoryStorage(staleHistoryImage);

  String? violation;
  StreamController<ImageStreamChunk>? activeStream;
  Completer<void>? streamOpened;
  Completer<Uint8List>? activePostprocess;
  Completer<void>? postprocessStarted;
  Future<GenerationOutcome>? activeGenFuture;
  Future<void>? activeHistoryRestoreFuture;
  GenerationOutcome? lastOutcome;
  var activeRunSettled = true;
  var activeRunCancelled = false;
  var activeRunDeliveredOriginal = false;
  var activeRunStartedPostprocess = false;
  var clearHappenedWhileLoadInFlight = false;
  var historyWasCleared = false;
  var dispatchedCount = 0;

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
    final params = call.positionalArguments.single as ImageParams;
    dispatchedCount++;
    coverage?.validDispatches++;

    // Invariant: pre-dispatch seed & nSamples bounds.
    if (params.seed != ImageGenerationCoordinator.automaticSeedSentinel &&
        !ImageGenerationCoordinator.isValidSeed(params.seed)) {
      violation ??=
          'API received out-of-range seed=${params.seed} (must be -1 or uint32)';
    }
    if (params.nSamples < 1 || params.nSamples > 4) {
      violation ??= 'API received invalid nSamples=${params.nSamples}';
    }

    final controller = StreamController<ImageStreamChunk>();
    activeStream = controller;
    if (streamOpened != null && !streamOpened.isCompleted) {
      streamOpened.complete();
    }
    return controller.stream;
  });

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
  ).thenAnswer((_) async => throw const EmptyInpaintMaskException());

  when(() => api.cancelGeneration(any())).thenReturn(null);

  when(dlss.automaticSnapshot).thenReturn((
    bytes,
    cancelled,
    onPhase,
  ) async {
    final gate = Completer<Uint8List>();
    activePostprocess = gate;
    activeRunStartedPostprocess = true;
    if (postprocessStarted != null && !postprocessStarted.isCompleted) {
      postprocessStarted.complete();
    }
    unawaited(
      cancelled.then((_) {
        if (!gate.isCompleted) {
          gate.completeError(StateError('NR cancelled'));
        }
      }),
    );
    return gate.future;
  });

  await Hive.box(StorageKeys.settingsBox).put(
    StorageKeys.imageSavePath,
    saveDirPath,
  );

  final container = ProviderContainer(
    overrides: [
      authNotifierProvider.overrideWith(AuthenticatedAuthNotifier.new),
      generationCooldownProvider.overrideWith(_NoCooldownNotifier.new),
      naiImageGenerationApiServiceProvider.overrideWithValue(api),
      dlssProvider.overrideWithBuild((_, _) => dlss),
      statisticsCacheServiceProvider.overrideWithValue(stats),
      generationSessionPersistenceEnabledProvider.overrideWithValue(true),
      generationHistoryStorageServiceProvider.overrideWithValue(historyStorage),
    ],
  );

  final notifier = container.read(imageGenerationNotifierProvider.notifier);

  String? checkInvariants(int step, _GenCmd cmd) {
    final s = container.read(imageGenerationNotifierProvider);

    // 1. Progress is always finite and within [0.0, 1.0].
    if (s.progress.isNaN ||
        s.progress.isInfinite ||
        s.progress < 0.0 ||
        s.progress > 1.0) {
      return 'step $step ($cmd): non-finite or out-of-bounds progress=${s.progress}';
    }

    // 2. History clear monotonicity: stale restored image must NEVER reappear or re-persist.
    if (historyWasCleared) {
      if (s.history.any((img) => img.id == staleHistoryImage.id)) {
        return 'step $step ($cmd): stale history image resurrected in state.history after clearHistory()';
      }
      final clearIdx = historyStorage.ops.lastIndexOf('clear');
      if (clearIdx >= 0) {
        final opsAfterClear = historyStorage.ops.sublist(clearIdx + 1);
        for (final op in opsAfterClear) {
          if (op.startsWith('persist:') && op.contains(staleHistoryImage.id)) {
            return 'step $step ($cmd): stale history image re-persisted after clear ($op)';
          }
        }
      }
    }

    // 3. Cancellation monotonicity once settled.
    if (activeRunSettled && activeRunCancelled && lastOutcome != null) {
      if (lastOutcome is GenerationRunCompleted) {
        return 'step $step ($cmd): cancelled invocation settled as GenerationRunCompleted';
      }
      if (s.status == GenerationStatus.completed) {
        return 'step $step ($cmd): cancelled invocation ended with GenerationStatus.completed';
      }
      if (activeRunDeliveredOriginal) {
        final outcome = lastOutcome;
        if (outcome is! GenerationRunCancelled || !outcome.hasDeliveredImages) {
          return 'step $step ($cmd): postprocess-cancelled run with delivered original '
              'settled as $outcome instead of GenerationRunCancelled(hasDeliveredImages: true)';
        }
      }
    }
    return null;
  }

  try {
    await container
        .read(imageSaveSettingsNotifierProvider.notifier)
        .setAutoSave(true);
    await container
        .read(notificationSettingsNotifierProvider.notifier)
        .setSoundEnabled(false);

    for (var i = 0; i < trace.length && violation == null; i++) {
      final cmd = trace[i];
      switch (cmd) {
        case _CmdStartGen(:final seedKind, :final batchSizeOverride):
          if (!activeRunSettled) break;
          final beforeDispatches = dispatchedCount;
          stats.armNext();
          streamOpened = Completer<void>();
          postprocessStarted = Completer<void>();
          activeRunSettled = false;
          activeRunCancelled = false;
          activeRunDeliveredOriginal = false;
          activeRunStartedPostprocess = false;
          lastOutcome = null;

          final future = notifier.generate(
            ImageParams(
              prompt: 'model-prompt-$i',
              width: 512,
              height: 512,
              steps: 10,
              nSamples: 1,
              seed: seedKind.value,
            ),
            batchSizeOverride: batchSizeOverride,
          );
          activeGenFuture = future;
          unawaited(
            future.then((outcome) {
              lastOutcome = outcome;
              activeRunSettled = true;
            }),
          );

          if (cmd.expectsRejection) {
            if (!historyStorage.hasPendingLoad) {
              final outcome = await future;
              lastOutcome = outcome;
              activeRunSettled = true;
              coverage?.rejectedBounds++;
              if (dispatchedCount != beforeDispatches) {
                violation =
                    'step $i ($cmd): invalid request reached API transport';
              } else if (outcome is! GenerationRejected) {
                violation =
                    'step $i ($cmd): expected GenerationRejected, got $outcome';
              }
            }
          } else if (!historyStorage.hasPendingLoad) {
            await Future.any<Object?>([streamOpened.future, future]);
          }

        case _CmdEmitPreview():
          final stream = activeStream;
          if (stream != null && !stream.isClosed) {
            stream.add(
              ImageStreamChunk.progress(progress: 0.5, previewImage: _samplePng),
            );
            await _pumpEventLoopTurns(2);
          }

        case _CmdEmitComplete():
          final stream = activeStream;
          if (stream != null && !stream.isClosed) {
            activeRunDeliveredOriginal = true;
            stream.add(ImageStreamChunk.complete(_samplePng));
            await stream.close();
            activeStream = null;
            await Future.any<Object?>([
              postprocessStarted!.future,
              if (activeGenFuture != null) activeGenFuture,
            ]);
          }

        case _CmdEmitStreamError():
          final stream = activeStream;
          if (stream != null && !stream.isClosed) {
            stream.addError(const EmptyInpaintMaskException());
            await stream.close();
            activeStream = null;
            if (activeGenFuture != null) {
              await activeGenFuture;
            }
          }

        case _CmdFinishPostprocess():
          final gate = activePostprocess;
          if (gate != null && !gate.isCompleted) {
            gate.complete(_samplePng);
            activePostprocess = null;
            await Future.any<Object?>([
              if (stats.started != null) stats.started!.future,
              if (activeGenFuture != null) activeGenFuture,
            ]);
          }

        case _CmdFailPostprocess():
          final gate = activePostprocess;
          if (gate != null && !gate.isCompleted) {
            gate.completeError(StateError('injected postprocess failure'));
            activePostprocess = null;
            await Future.any<Object?>([
              if (stats.started != null) stats.started!.future,
              if (activeGenFuture != null) activeGenFuture,
            ]);
          }

        case _CmdCancel():
          final currentState = container.read(imageGenerationNotifierProvider);
          final cancelBeforeCompletion =
              !activeRunSettled &&
              (currentState.isGenerating ||
                  (!activeRunDeliveredOriginal && currentState.isPreparing));
          if (cancelBeforeCompletion) {
            activeRunCancelled = true;
            if (activeRunStartedPostprocess &&
                activePostprocess != null &&
                !activePostprocess!.isCompleted) {
              coverage?.postprocessCancels++;
            }
          }
          notifier.cancel();
          final stream = activeStream;
          if (stream != null && !stream.isClosed) {
            await stream.close();
            activeStream = null;
          }
          if (activeRunStartedPostprocess &&
              stats.started != null &&
              !stats.started!.isCompleted) {
            await Future.any<Object?>([
              stats.started!.future,
              if (activeGenFuture != null) activeGenFuture,
            ]);
          } else {
            await _pumpEventLoopTurns(2);
          }

        case _CmdCancelDuringAutosave():
          if (!activeRunSettled &&
              activePostprocess != null &&
              !activePostprocess!.isCompleted) {
            activeRunCancelled = true;
            coverage?.postprocessCancels++;
            // Cancel #1 during postprocessing triggers original delivery + autosave.
            notifier.cancel();
            if (stats.started != null) {
              await Future.any<Object?>([
                stats.started!.future,
                if (activeGenFuture != null) activeGenFuture,
              ]);
              if (stats.started!.isCompleted) {
                // Cancel #2 while autosave is in flight.
                coverage?.autosaveDoubleCancels++;
                notifier.cancel();
                stats.completePending();
              }
              await activeGenFuture;
            }
          }

        case _CmdFinishAutosave():
          final autosaveWasInFlight =
              stats.started != null && stats.started!.isCompleted;
          stats.completePending();
          if (autosaveWasInFlight && activeGenFuture != null) {
            await activeGenFuture;
          } else {
            await _pumpEventLoopTurns(2);
          }

        case _CmdStartHistoryLoad():
          if (!historyStorage.hasPendingLoad &&
              activeHistoryRestoreFuture == null) {
            historyStorage.holdNextLoad = true;
            historyStorage.loadStarted = Completer<void>();
            activeHistoryRestoreFuture = notifier
                .ensureGenerationHistoryRestored();
            await Future.any<Object?>([
              historyStorage.loadStarted!.future,
              activeHistoryRestoreFuture,
            ]);
          }

        case _CmdCompleteHistoryLoad():
          if (historyStorage.hasPendingLoad) {
            historyStorage.releasePendingLoad();
            if (activeHistoryRestoreFuture != null) {
              await activeHistoryRestoreFuture;
              activeHistoryRestoreFuture = null;
            }
            if (clearHappenedWhileLoadInFlight) {
              coverage?.historyClearRaces++;
            }
          }

        case _CmdClearHistory():
          if (historyStorage.hasPendingLoad) {
            clearHappenedWhileLoadInFlight = true;
          }
          historyWasCleared = true;
          notifier.clearHistory();
          await _pumpEventLoopTurns(2);
      }

      violation ??= checkInvariants(i, cmd);
    }

    // Drain any still-open gates cleanly before container disposal.
    // Release pending history loads first so any waiting generate() unblocks,
    // and cancel any still-pending generation rather than hanging on new gates.
    historyStorage.releasePendingLoad();
    if (activeHistoryRestoreFuture != null) {
      await activeHistoryRestoreFuture;
    }
    if (!activeRunSettled) {
      notifier.cancel();
    }
    if (activeStream != null && !activeStream!.isClosed) {
      await activeStream!.close();
    }
    if (activePostprocess != null && !activePostprocess!.isCompleted) {
      activePostprocess!.complete(_samplePng);
    }
    stats.completePending();
    if (activeGenFuture != null) {
      await activeGenFuture;
    }
    await _pumpEventLoopTurns();
    violation ??= checkInvariants(trace.length, const _CmdFinishAutosave());
  } finally {
    container.dispose();
  }

  return violation;
}

Future<List<T>> _minimizeAsyncTrace<T>(
  List<T> failingTrace,
  Future<String?> Function(List<T> candidate) evaluate,
) async {
  var best = List<T>.of(failingTrace);
  var chunkSize = (best.length + 1) ~/ 2;
  while (chunkSize >= 1 && best.length > 1) {
    var reduced = false;
    for (var start = 0; start < best.length; start += chunkSize) {
      final end = min(start + chunkSize, best.length);
      final candidate = <T>[
        ...best.sublist(0, start),
        ...best.sublist(end),
      ];
      if (candidate.isEmpty) continue;
      if (await evaluate(candidate) != null) {
        best = candidate;
        reduced = true;
        break;
      }
    }
    if (!reduced) {
      chunkSize = chunkSize == 1 ? 0 : (chunkSize + 1) ~/ 2;
    }
  }
  return best;
}

String _formatGenFailureReport<T>({
  required int seed,
  required int trial,
  required String violation,
  required int originalLength,
  required List<T> minimized,
}) {
  final buffer = StringBuffer()
    ..writeln(
      'ImageGenerationNotifier command-sequence invariant violated '
      '(seed=$seed, trial=$trial, originalSteps=$originalLength, '
      'minimizedSteps=${minimized.length})',
    )
    ..writeln('Violation: $violation')
    ..writeln('Minimized trace:');
  for (var i = 0; i < minimized.length; i++) {
    buffer.writeln('  [$i] ${minimized[i]}');
  }
  return buffer.toString();
}

List<_GenCmd> _generateRandomGenTrace(Random rng, int steps) {
  final trace = <_GenCmd>[];
  if (rng.nextInt(3) == 0) {
    trace.add(const _CmdStartHistoryLoad());
  }
  for (var step = 0; step < steps; step++) {
    final roll = rng.nextInt(100);
    if (roll < 18) {
      final seedKind = _SeedKind.values[rng.nextInt(_SeedKind.values.length)];
      final batchRoll = rng.nextInt(6);
      final int? batchOverride = switch (batchRoll) {
        0 => null,
        1 => 1,
        2 => 0,
        3 => 5,
        _ => null,
      };
      trace.add(
        _CmdStartGen(
          seedKind: seedKind,
          batchSizeOverride: batchOverride,
        ),
      );
    } else if (roll < 26) {
      trace.add(const _CmdEmitPreview());
    } else if (roll < 42) {
      trace.add(const _CmdEmitComplete());
    } else if (roll < 47) {
      trace.add(const _CmdEmitStreamError());
    } else if (roll < 52) {
      trace.add(const _CmdFinishPostprocess());
    } else if (roll < 56) {
      trace.add(const _CmdFailPostprocess());
    } else if (roll < 64) {
      trace.add(const _CmdCancel());
    } else if (roll < 80) {
      trace.add(const _CmdCancelDuringAutosave());
    } else if (roll < 85) {
      trace.add(const _CmdFinishAutosave());
    } else if (roll < 90) {
      trace.add(const _CmdStartHistoryLoad());
    } else if (roll < 95) {
      trace.add(const _CmdClearHistory());
    } else {
      trace.add(const _CmdCompleteHistoryLoad());
    }
  }
  return trace;
}

void main() {
  setUpImageGenerationTestEnvironment();

  late Directory saveDir;
  setUpAll(() async {
    saveDir = await Directory.systemTemp.createTemp('nai_gen_model_');
  });
  tearDownAll(() async {
    if (Hive.isBoxOpen(StorageKeys.settingsBox)) {
      await Hive.box(StorageKeys.settingsBox).delete(StorageKeys.imageSavePath);
    }
    if (await saveDir.exists()) {
      await saveDir.delete(recursive: true);
    }
  });

  group('Real ImageGenerationNotifier Command-Sequence Model', () {
    test(
      '40 seeded trials hold double-cancel, history-clear monotonicity, seed/batch bounds, and progress invariants',
      () async {
        const seed = _defaultGenModelSeed;
        final rng = Random(seed);
        final coverage = _GenModelCoverage();

        for (var trial = 0; trial < 40; trial++) {
          final trace = _generateRandomGenTrace(rng, 24);
          final violation = await _evaluateGenTrace(
            trace,
            saveDirPath: saveDir.path,
            coverage: coverage,
          );
          if (violation != null) {
            final minimized = await _minimizeAsyncTrace(
              trace,
              (candidate) => _evaluateGenTrace(
                candidate,
                saveDirPath: saveDir.path,
              ),
            );
            fail(
              _formatGenFailureReport(
                seed: seed,
                trial: trial,
                violation: violation,
                originalLength: trace.length,
                minimized: minimized,
              ),
            );
          }
        }

        expect(coverage.validDispatches, greaterThan(0));
        expect(coverage.rejectedBounds, greaterThan(0));
        expect(coverage.postprocessCancels, greaterThan(0));
        expect(coverage.autosaveDoubleCancels, greaterThan(0));
        expect(coverage.historyClearRaces, greaterThan(0));
      },
    );

    test(
      'targeted double-cancel, history-clear race, and seed/batch boundary sequences pass cleanly',
      () async {
        final targeted = <String, List<_GenCmd>>{
          'double-cancel across postprocess and autosave': const [
            _CmdStartGen(seedKind: _SeedKind.autoSentinel),
            _CmdEmitComplete(),
            _CmdCancelDuringAutosave(),
          ],
          'history clear racing in-flight loadHistory': const [
            _CmdStartHistoryLoad(),
            _CmdClearHistory(),
            _CmdCompleteHistoryLoad(),
          ],
          'seed and batch boundaries reject invalid inputs and allow -1/0/uint32max':
              const [
                _CmdStartGen(seedKind: _SeedKind.invalidNegative),
                _CmdStartGen(seedKind: _SeedKind.invalidOverflow),
                _CmdStartGen(
                  seedKind: _SeedKind.validZero,
                  batchSizeOverride: 0,
                ),
                _CmdStartGen(
                  seedKind: _SeedKind.validMax,
                  batchSizeOverride: 5,
                ),
                _CmdStartGen(seedKind: _SeedKind.validZero),
                _CmdEmitComplete(),
                _CmdFinishPostprocess(),
                _CmdFinishAutosave(),
                _CmdStartGen(seedKind: _SeedKind.validMax),
                _CmdEmitComplete(),
                _CmdFinishPostprocess(),
                _CmdFinishAutosave(),
              ],
        };

        for (final entry in targeted.entries) {
          final violation = await _evaluateGenTrace(
            entry.value,
            saveDirPath: saveDir.path,
          );
          expect(violation, isNull, reason: 'Scenario "${entry.key}" failed');
        }
      },
    );
  });
}
