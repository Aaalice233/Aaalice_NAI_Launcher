import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../core/constants/model_capabilities.dart';
import '../../core/platform/platform_capabilities.dart';
import '../../core/services/android_foreground_task_service.dart';
import '../../core/services/anlas_calculator.dart';
import '../../core/services/character_conversion_service.dart';
import '../../core/services/system_gallery_publisher.dart';
import '../../core/storage/local_storage_service.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/character_center_resolver.dart';
import '../../core/utils/image_save_utils.dart';
import '../../core/utils/image_share_sanitizer.dart';
import '../../core/utils/focused_inpaint_input_exception.dart';
import '../../core/utils/nai_resolution_adapter.dart';
import '../../core/utils/prompt_preset_resolution.dart';
import '../../data/datasources/remote/nai_image_generation_api_service.dart';
import '../../data/models/character/character_prompt.dart' as ui_character;
import '../../data/models/fixed_tag/fixed_tag_usage_snapshot.dart';
import '../../data/models/gallery/nai_image_metadata.dart';
import '../../data/models/image/image_params.dart';
import '../../data/models/image/image_stream_chunk.dart';
import '../../data/repositories/gallery_folder_repository.dart';
import 'alias_resolver_service.dart';
import '../../data/services/gallery/gallery_image_file_deleter.dart';
import '../../data/services/statistics_cache_service.dart';
import '../services/generation_history_storage_service.dart';
import '../services/prompt_formatting_policy.dart';
import '../../data/services/auth_provider.dart';
import 'dlss_provider.dart';
import 'character_prompt_provider.dart';
import 'fixed_tags_provider.dart';
import 'generation/generation_command.dart';
import 'generation/generation_cooldown_provider.dart';
import 'generation/generation_error_classifier.dart';
import 'generation/generation_models.dart';
import 'generation/generation_outcome.dart';
import 'generation/generation_params_notifier.dart';
import 'generation/generation_request_preparation_service.dart';
import 'generation/generation_request_resolution.dart';
import 'generation/generation_result_lifecycle_service.dart';
import 'generation/generation_settings_notifiers.dart';
import 'generation/image_generation_coordinator.dart';
import 'generation/image_workflow_controller.dart';
import 'generation/pending_failed_snapshots.dart';
import 'generation/stream_preview_decode.dart';
import 'generation/stream_preview_publication.dart';
import 'generation/stream_preview_snapshot.dart';
import 'generation/stream_snapshot_composition.dart';
import 'image_save_settings_provider.dart';
import 'local_gallery_provider.dart';
import 'prompt_config_provider.dart';
import 'quality_preset_provider.dart';
import 'queue_execution_provider.dart';
import 'subscription_provider.dart';
import 'uc_preset_provider.dart';

export 'generation/generation_models.dart';
export 'generation/generation_outcome.dart';
export 'generation/generation_cooldown_provider.dart';
export 'generation/generation_params_notifier.dart';
export 'generation/generation_auxiliary_notifiers.dart';
export 'generation/generation_settings_notifiers.dart';
export 'generation/reference_panel_notifier.dart';
export 'generation/generation_command.dart';
export 'generation/image_generation_coordinator.dart';
export 'generation/generation_request_preparation_service.dart';
export 'generation/generation_result_lifecycle_service.dart';
export 'generation/image_generation_service.dart';
export 'generation/batch_generation_notifier.dart';
export 'generation/stream_generation_notifier.dart';
export 'generation/retry_policy_notifier.dart';

part 'image_generation_provider.g.dart';

@Riverpod(keepAlive: true)
class ImageGenerationNotifier extends _$ImageGenerationNotifier {
  Future<void>? _historyRestoreInFlight;
  bool _hasRestoredHistory = false;
  Completer<GenerationRunEnded?>? _generationInvocationSettled;
  _GenerationInvocation? _activeInvocation;
  int _runCounter = 0;
  int _activeRunId = 0;
  GenerationRunHandle? _activeRun;
  ImageGenerationCoordinator? _coordinator;
  final Map<String, String?> _persistedHistoryFilePaths = <String, String?>{};

  // 清空历史或超出上限只移出记录、保留文件；只有用户删过的结果，晚到的保存要连文件一起清掉。
  final Set<String> _deletedImageIds = <String>{};
  final StreamPreviewSnapshotStore _streamPreviews =
      StreamPreviewSnapshotStore();
  late StreamPreviewPublication _previewPublication;
  final Set<String> _failedSnapshotKeys = {};
  final PendingFailedSnapshots _pendingFailedSnapshots =
      PendingFailedSnapshots();
  ImageComparisonSource? _activeComparisonSource;
  FixedTagUsageSnapshot? _activeFixedTagUsageSnapshot;
  bool _isDisposed = false;
  int _lifecycleEpoch = 0;
  int _historyEpoch = 0;

  @override
  ImageGenerationState build() {
    _previewPublication = StreamPreviewPublication(
      resolve: ref.read(streamPreviewImageResolverProvider),
      lifecycle: ref.read(streamPreviewLifecycleReaderProvider),
    );
    ref.onDispose(() {
      _isDisposed = true;
      _lifecycleEpoch++;
      _activeComparisonSource = null;
      _previewPublication.clear();
      _streamPreviews.clear();
      _pendingFailedSnapshots.discardAll();
      final invocationSettled = _generationInvocationSettled;
      _generationInvocationSettled = null;
      if (invocationSettled != null && !invocationSettled.isCompleted) {
        invocationSettled.complete();
      }
      final coordinator = _coordinator;
      final handle = _activeRun;
      if (coordinator != null && handle != null) coordinator.cancel(handle);
    });
    return const ImageGenerationState();
  }

  bool _isCurrentLifecycle(int epoch) =>
      !_isDisposed && epoch == _lifecycleEpoch;

  bool _isCurrentHistory(int epoch, int historyEpoch) =>
      _isCurrentLifecycle(epoch) && historyEpoch == _historyEpoch;

  static double _safeProgress(num numerator, int totalImages) {
    if (totalImages <= 0) return 0.0;
    final ratio = numerator / totalImages;
    if (!ratio.isFinite) return 0.0;
    return ratio.clamp(0.0, 1.0).toDouble();
  }

  /// copyWith 省略 errorMessage 等于清空，切换提交标志时必须原样带回。
  void _setSubmitting(bool value) {
    if (state.isSubmitting == value) return;
    state = state.copyWith(
      isSubmitting: value,
      errorMessage: state.errorMessage,
    );
  }

  GenerationResultLifecycleService _lifecycle() {
    final gallery = ref.read(localGalleryNotifierProvider.notifier);
    final statistics = ref.read(statisticsCacheServiceProvider);
    final saveSettings = ref.read(imageSaveSettingsNotifierProvider);
    final systemGallery = SystemGalleryPublisher(
      syncEnabled: saveSettings.syncToSystemGallery,
      capabilities: PlatformCapabilities.operatingSystem,
    );
    return GenerationResultLifecycleService(
      GenerationResultLifecycleDependencies(
        historyStorage: ref.read(generationHistoryStorageServiceProvider),
        resolveGalleryRootPath: GalleryFolderRepository.instance.getRootPath,
        saveNaming: saveSettings.naming,
        addGalleryImages: gallery.addNewlySavedImages,
        removeGalleryImages: gallery.removeDeletedImages,
        deleteGalleryFile: GalleryImageFileDeleter(
          ref.read(localStorageServiceProvider),
        ).delete,
        incrementStatistics: statistics.incrementImageCount,
        publishToSystemGallery: systemGallery.isActive
            ? (sourcePath, fileName) async {
                final outcome = await systemGallery.publishFile(
                  sourcePath: sourcePath,
                  fileName: fileName,
                  mimeType: 'image/png',
                );
                outcome.throwIfFailed();
              }
            : null,
      ),
    );
  }

  ImageComparisonSource? _comparisonSourceFor(Uint8List bytes) {
    return ImageComparisonSource.fromBytes(
      bytes,
      reuseCandidates: _retainedComparisonSources(),
    );
  }

  /// Reuses only sources already owned by live results; there is deliberately
  /// no separate cache that could outlive history eviction or display cleanup.
  Iterable<ImageComparisonSource> _retainedComparisonSources() sync* {
    final seen = <ImageComparisonSource>{};
    final active = _activeComparisonSource;
    if (active != null && seen.add(active)) yield active;

    for (final images in <List<GeneratedImage>>[
      state.currentImages,
      state.history,
      state.displayImages,
    ]) {
      for (final image in images) {
        final source = image.comparisonSource;
        if (source != null && seen.add(source)) yield source;
      }
    }
  }

  Future<void> ensureGenerationHistoryRestored() {
    if (_isDisposed || _hasRestoredHistory) return Future<void>.value();
    final current = _historyRestoreInFlight;
    if (current != null) return current;
    final epoch = _lifecycleEpoch;
    final historyEpoch = _historyEpoch;
    final lifecycle = _lifecycle();
    late final Future<void> restore;
    restore = _restoreGenerationHistory(lifecycle, epoch, historyEpoch)
        .whenComplete(() {
          if (_isCurrentHistory(epoch, historyEpoch) &&
              identical(_historyRestoreInFlight, restore)) {
            _historyRestoreInFlight = null;
          }
        });
    _historyRestoreInFlight = restore;
    return restore;
  }

  Future<void> _restoreGenerationHistory(
    GenerationResultLifecycleService lifecycle,
    int epoch,
    int historyEpoch,
  ) async {
    try {
      final restored = await lifecycle.loadHistory();
      if (!_isCurrentHistory(epoch, historyEpoch)) return;
      _hasRestoredHistory = true;
      if (restored.isEmpty) return;
      _pendingFailedSnapshots.placeBelowAll(restored.map((image) => image.id));
      final merged = lifecycle.mergeHistory(state.history, restored);
      final restorePreview =
          !state.isGenerating &&
          state.displayImages.isEmpty &&
          merged.isNotEmpty;
      _persistedHistoryFilePaths
        ..clear()
        ..addEntries(
          restored.map((image) => MapEntry(image.id, image.filePath)),
        );
      state = state.copyWith(
        status: state.status == GenerationStatus.idle
            ? GenerationStatus.completed
            : state.status,
        history: merged,
        displayImages: restorePreview ? [merged.first] : state.displayImages,
        displayWidth: restorePreview ? merged.first.width : state.displayWidth,
        displayHeight: restorePreview
            ? merged.first.height
            : state.displayHeight,
      );
      _retainHistoryCaches();
    } catch (error, stackTrace) {
      AppLogger.e('Failed to restore generation history', error, stackTrace);
    }
  }

  /// 等仍在合成的失败快照落地后，把历史写入存储。
  Future<void> flushGenerationHistory() async {
    if (_isDisposed) return;
    final lifecycle = _lifecycle();
    await _pendingFailedSnapshots.settled();
    await lifecycle.flushHistory();
  }

  void _retainShareHistoryCache() {
    final retainedIds = <String>{
      for (final image in state.currentImages) image.id,
      for (final image in state.history) image.id,
    };
    unawaited(
      ShareImagePreparationService.instance.retainHistoryImageIds(retainedIds),
    );
  }

  void _retainHistoryCaches() {
    if (_isDisposed) return;
    _retainShareHistoryCache();
    final changed = state.history
        .where(
          (image) =>
              !_persistedHistoryFilePaths.containsKey(image.id) ||
              _persistedHistoryFilePaths[image.id] != image.filePath,
        )
        .toList();
    final historyIds = state.history.map((image) => image.id).toSet();
    final epoch = _lifecycleEpoch;
    final historyEpoch = _historyEpoch;
    final lifecycle = _lifecycle();
    unawaited(
      lifecycle
          .persistHistory(
            changedImages: changed,
            order: state.history.map((image) => image.id).toList(),
          )
          .then((_) {
            if (!_isCurrentHistory(epoch, historyEpoch)) return;
            _persistedHistoryFilePaths
              ..removeWhere((id, _) => !historyIds.contains(id))
              ..addEntries(
                changed.map((image) => MapEntry(image.id, image.filePath)),
              );
          })
          .catchError((Object _) {}),
    );
  }

  Future<GenerationRunEnded?> waitUntilGenerationInvocationSettled() =>
      _generationInvocationSettled?.future ?? Future.value();

  /// [bypassRandomPrompt]：智能体、MCP 等外部提交方显式给出的提示词不被随机模式替换。
  ///
  /// 返回这次调用自己的结局；准备阶段抛出的异常照常抛出，此时没有进入生成。
  Future<GenerationOutcome> generate(
    ImageParams params, {
    int? batchSizeOverride,
    bool preserveCharacterSnapshot = false,
    GenerationFocusedSnapshot? focusedOverride,
    bool bypassRandomPrompt = false,
  }) async {
    if (_isDisposed) return const GenerationDisposed();
    if (state.isBusy) return const GenerationBusy();
    // 必须在第一个 await 之前置忙：队列靠这段同步窗口判定生成归属
    _setSubmitting(true);
    _previewPublication.clear();
    final invocationSettled = Completer<GenerationRunEnded?>();
    _generationInvocationSettled = invocationSettled;
    final invocation = _GenerationInvocation(_lifecycleEpoch);
    _activeInvocation = invocation;
    GenerationResultLifecycleService? lifecycle;
    SubscriptionNotifier? subscription;
    Future<void> Function()? releaseForeground;
    GenerationRunEnded? runOutcome;

    try {
      lifecycle = _lifecycle();
      subscription = ref.read(subscriptionNotifierProvider.exists)
          ? ref.read(subscriptionNotifierProvider.notifier)
          : null;
      if (!requireAuthenticatedAction(ref, AuthPromptReason.imageGeneration)) {
        return const GenerationAuthRequired();
      }
      final result = await _validatedRequest(
        params,
        focusedOverride,
        invocation,
        batchSizeOverride: batchSizeOverride,
      );
      if (_interruption(invocation) case final interrupted?) return interrupted;
      final request = result!;
      if (request.error case final error?) return _rejectLocally(error);
      if (!ref.read(generationCooldownProvider.notifier).tryStartGeneration()) {
        return const GenerationCooldownActive();
      }

      releaseForeground = await _acquireGenerationForeground();
      if (_interruption(invocation) case final interrupted?) return interrupted;

      final outcome = await _runGeneration(
        request.params,
        invocation: invocation,
        batchSizeOverride: batchSizeOverride,
        preparation: _preparationService(
          preserveCharacterSnapshot: preserveCharacterSnapshot,
          focused: request.focused,
          bypassRandomPrompt: bypassRandomPrompt,
        ),
      );
      if (outcome is GenerationRunEnded) runOutcome = outcome;
      return outcome;
    } finally {
      // 归属判断不可省：被取消后新一次提交已经接管标志，这里不能替它复位。
      if (_isCurrentLifecycle(invocation.epoch) &&
          identical(_activeInvocation, invocation)) {
        _activeInvocation = null;
        _setSubmitting(false);
        _activeComparisonSource = null;
        _activeFixedTagUsageSnapshot = null;
      }
      if (!invocationSettled.isCompleted) {
        invocationSettled.complete(runOutcome);
      }
      if (identical(_generationInvocationSettled, invocationSettled)) {
        _generationInvocationSettled = null;
      }
      if (releaseForeground != null) {
        try {
          await releaseForeground();
        } catch (error, stackTrace) {
          AppLogger.e(
            'Unable to stop Android generation foreground service',
            error,
            stackTrace,
          );
        }
      }
      try {
        await lifecycle?.flushHistory();
      } catch (error, stackTrace) {
        AppLogger.e(
          'Failed to flush generation history after generation',
          error,
          stackTrace,
        );
      }
      if (_isCurrentLifecycle(invocation.epoch)) {
        subscription?.schedulePostBillingRefresh();
      }
    }
  }

  Future<Future<void> Function()?> _acquireGenerationForeground() async {
    try {
      return await ref.read(androidForegroundTaskServiceProvider).acquire();
    } catch (error, stackTrace) {
      AppLogger.e(
        'Unable to start Android generation foreground service',
        error,
        stackTrace,
      );
      return null;
    }
  }

  Future<
    ({ImageParams params, GenerationFocusedSnapshot focused, String? error})?
  >
  _validatedRequest(
    ImageParams params,
    GenerationFocusedSnapshot? focusedOverride,
    _GenerationInvocation invocation, {
    int? batchSizeOverride,
  }) async {
    final liveParams = ref.read(generationParamsNotifierProvider);
    final useRestoredLiveParams = identical(params, liveParams);
    if (ref.read(generationSessionPersistenceEnabledProvider)) {
      await Future.wait<void>([
        ensureGenerationHistoryRestored(),
        ref
            .read(generationParamsNotifierProvider.notifier)
            .restoreGenerationState(),
      ]);
      if (_interruption(invocation) != null) return null;
    }
    final effectiveParams = useRestoredLiveParams
        ? ref.read(generationParamsNotifierProvider)
        : params;
    final focused =
        focusedOverride ??
        ref.read(imageWorkflowControllerProvider).focusedSnapshot;
    final boundsError = _requestBoundsError(
      effectiveParams,
      batchSizeOverride: batchSizeOverride,
    );
    if (boundsError != null) {
      return (params: effectiveParams, focused: focused, error: boundsError);
    }
    final error = await _requestResolutionError(effectiveParams, focused);
    return (params: effectiveParams, focused: focused, error: error);
  }

  String? _requestBoundsError(
    ImageParams params, {
    required int? batchSizeOverride,
  }) {
    if (!ImageGenerationCoordinator.isValidSeed(params.seed)) {
      return ImageGenerationCoordinator.invalidSeedErrorCode;
    }
    if (params.nSamples < 1) {
      return ImageGenerationCoordinator.invalidBatchCountErrorCode;
    }
    if (batchSizeOverride != null &&
        (batchSizeOverride < 1 || batchSizeOverride > 4)) {
      return ImageGenerationCoordinator.invalidBatchSizeErrorCode;
    }
    return null;
  }

  Future<String?> _requestResolutionError(
    ImageParams params,
    GenerationFocusedSnapshot focused,
  ) async {
    final input = focused.inputFor(params);
    try {
      final geometry = input == null
          ? null
          : await ref.read(focusedRequestGeometryProvider(input));
      return validateRequestResolution(
        params.width,
        params.height,
        geometry,
      )?.errorCode;
    } on FocusedInpaintInputException catch (error) {
      AppLogger.w(error.logMessage, 'ImgGen');
      return error.code;
    }
  }

  /// 准备阶段每次 await 之后核对这次调用是否仍然有效。
  GenerationOutcome? _interruption(_GenerationInvocation invocation) {
    if (!_isCurrentLifecycle(invocation.epoch)) {
      return const GenerationDisposed();
    }
    if (identical(_activeInvocation, invocation)) return null;
    return _activeInvocation == null
        ? const GenerationCancelledBeforeStart()
        : const GenerationSuperseded();
  }

  GenerationRejected _rejectLocally(String errorCode) {
    state = state.copyWith(
      status: GenerationStatus.error,
      errorMessage: errorCode,
      progress: 0,
    );
    return GenerationRejected(errorCode);
  }

  Future<GenerationOutcome> _runGeneration(
    ImageParams effectiveParams, {
    required _GenerationInvocation invocation,
    required int? batchSizeOverride,
    required GenerationRequestPreparationService preparation,
  }) async {
    final GenerationPreparationResult prepared;
    try {
      prepared = await preparation.prepareInitial(effectiveParams);
    } on UnsupportedRandomPromptModelException catch (error, stackTrace) {
      AppLogger.e(
        'Generation preparation rejected an unsupported random model',
        error.runtimeType,
        stackTrace,
      );
      return _interruption(invocation) ?? _rejectLocally(error.encodedMessage);
    }
    if (_interruption(invocation) case final interrupted?) return interrupted;

    final runId = ++_runCounter;
    _activeRunId = runId;
    _activeFixedTagUsageSnapshot = prepared.fixedTagUsageSnapshot;
    _streamPreviews.clear();
    _failedSnapshotKeys.clear();
    final dlss = ref.read(dlssProvider);
    final coordinator = ImageGenerationCoordinator(
      apiService: ref.read(naiImageGenerationApiServiceProvider),
      postprocess: dlss.automaticSnapshot(),
      onPostprocessError: dlss.reportEnhancementError,
    );
    _coordinator = coordinator;
    final int rawBatchSize =
        batchSizeOverride ?? ref.read(imagesPerRequestProvider);
    final effectiveBatchSize = rawBatchSize.clamp(1, 4);
    final command = GenerationCommand(
      runId: runId,
      params: prepared.params,
      batchCount: prepared.params.nSamples,
      batchSize: effectiveBatchSize,
      prepareBatch: (batch, current) async {
        if (batch == 0) return current;
        final next = await preparation.prepareSubsequentBatch(current);
        return next;
      },
      focusedInpaintEnabled: prepared.focusedSnapshot.enabled,
      minimumContextMegaPixels:
          prepared.focusedSnapshot.minimumContextMegaPixels,
      focusedSelectionRect: prepared.focusedSnapshot.selectionRect,
      focusedContextCrop: prepared.focusedSnapshot.contextCrop,
      streamPreviewEnabled: ref.read(generationStreamPreviewSettingsProvider),
    );
    final handle = coordinator.start(command);
    _activeRun = handle;
    try {
      await for (final event in coordinator.execute(command, handle)) {
        await _reduce(event, invocation);
      }
    } catch (error, stackTrace) {
      if (!invocation.entered) rethrow;
      AppLogger.e(
        'Generation run failed with ${error.runtimeType}',
        null,
        stackTrace,
      );
    }
    _failStalledRun(runId, invocation);
    if (!_isCurrentLifecycle(invocation.epoch)) {
      return const GenerationDisposed();
    }
    if (invocation.cancelled) {
      final delivered = switch (invocation.ended) {
        GenerationRunCancelled(:final hasDeliveredImages) => hasDeliveredImages,
        _ => invocation.deliveredImages,
      };
      return invocation.entered
          ? GenerationRunCancelled(hasDeliveredImages: delivered)
          : const GenerationCancelledBeforeStart();
    }
    if (!invocation.entered) {
      throw StateError('Generation run ended without starting');
    }
    return invocation.ended ??
        const GenerationRunFailed(generationInternalErrorCode);
  }

  // 处理事件时抛出或事件流没给出终态，状态会停在 generating，忙碌永远不解除
  void _failStalledRun(int runId, _GenerationInvocation invocation) {
    if (!_isCurrentLifecycle(invocation.epoch) ||
        _activeRunId != runId ||
        !state.isGenerating) {
      return;
    }
    _streamPreviews.clear();
    _previewPublication.clear();
    _activeComparisonSource = null;
    invocation.ended = const GenerationRunFailed(generationInternalErrorCode);
    state = state.copyWith(
      status: GenerationStatus.error,
      errorMessage: generationInternalErrorCode,
      progress: 0,
      currentImage: 0,
      totalImages: 0,
      clearStreamPreview: true,
    );
  }

  GenerationRequestPreparationService _preparationService({
    bool preserveCharacterSnapshot = false,
    required GenerationFocusedSnapshot focused,
    bool bypassRandomPrompt = false,
  }) {
    var queueExecuting = false;
    try {
      final queue = ref.read(queueExecutionNotifierProvider);
      queueExecuting = queue.isRunning || queue.isReady;
    } catch (_) {
      queueExecuting = false;
    }
    final aliases = ref.read(aliasResolverServiceProvider.notifier);
    final fixedTags = ref.read(fixedTagsNotifierProvider);
    return GenerationRequestPreparationService(
      GenerationPreparationDependencies(
        prompt: GenerationPromptPreparation(
          randomModeEnabled:
              !bypassRandomPrompt && ref.read(randomPromptModeProvider),
          queueExecuting: queueExecuting,
          generateAndApplyRandomPrompt: (model) =>
              generateAndApplyRandomPrompt(model: model),
          resolveAliases: aliases.resolveAliases,
          applyFixedPositiveTags: fixedTags.applyToPrompt,
          applyFixedNegativeTags: fixedTags.applyToNegativePrompt,
          resolvePresets: _resolvePromptPresets,
          fixedTagUsageSnapshot: FixedTagUsageSnapshot.capture(
            fixedTags.entries,
          ),
        ),
        characters: GenerationCharacterPreparation(
          read: (_) {
            final config = ref.read(characterPromptNotifierProvider);
            final characters = _convertCharactersToApiFormat(config);
            return CharacterPreparationSnapshot(
              characters: characters,
              useCoords: characters.isNotEmpty && !config.globalAiChoice,
            );
          },
        ),
        focused: GenerationFocusedPreparation(read: () => focused),
        vibes: GenerationVibePreparation(prepare: _prepareVibesForGeneration),
      ),
      preserveCharacterSnapshot: preserveCharacterSnapshot,
    );
  }

  Future<void> _reduce(
    GenerationEvent event,
    _GenerationInvocation invocation,
  ) async {
    final epoch = invocation.epoch;
    if (!_isCurrentLifecycle(epoch) || event.runId != _activeRunId) return;
    switch (event) {
      case GenerationStarted(:final params, :final totalImages):
        invocation.entered = true;
        final sourceImage = params.sourceImage;
        // Generate may still carry canvas data, but only image transformations
        // have a source that represents the visual input to the result.
        _activeComparisonSource =
            sourceImage != null &&
                params.action != ImageGenerationAction.generate
            ? _comparisonSourceFor(sourceImage)
            : null;
        state = state.copyWith(
          currentImages: [],
          status: GenerationStatus.generating,
          progress: 0,
          currentImage: totalImages > 0 ? 1 : 0,
          totalImages: totalImages,
          batchWidth: params.width,
          batchHeight: params.height,
          completionPreviews: const {},
          clearStreamPreview: true,
        );
      case GenerationRequestStarted(
        :final params,
        :final startImage,
        :final requestSize,
        :final totalImages,
      ):
        _previewPublication.clear();
        state = state.copyWith(
          currentImage: startImage,
          totalImages: totalImages,
          progress: _safeProgress(startImage - 1, totalImages),
          batchWidth: params.width,
          batchHeight: params.height,
          streamPreviewSlots: [
            for (var i = 0; i < requestSize; i++)
              StreamPreviewSlot(
                imageNumber: startImage + i,
                totalImages: totalImages,
                progress: 0,
              ),
          ],
          clearStreamPreview: true,
        );
      case GenerationImageStarted(:final imageNumber, :final totalImages):
        _previewPublication.markGlobalPublished();
        state = state.copyWith(
          currentImage: imageNumber,
          progress: _safeProgress(imageNumber - 1, totalImages),
        );
      case GenerationPreviewReceived(
        :final params,
        :final imageNumber,
        :final bytes,
        :final focusedPreviewPlacement,
      ):
        _rememberPreview(
          event.runId,
          imageNumber,
          bytes,
          params,
          focusedPreviewPlacement,
        );
        _publishPreview(event, epoch);
      case GenerationImageFinalizing(:final imageNumber, :final totalImages):
        _previewPublication.markGlobalPublished();
        _previewPublication.closeSlot(imageNumber);
        state = state.copyWith(
          currentImage: imageNumber,
          progress: _safeProgress(imageNumber, totalImages),
          streamPreviewSlots: _replacePreviewSlot(
            state.streamPreviewSlots,
            _finalizedPreviewSlot(imageNumber, totalImages),
          ),
        );
      case GenerationPostprocessChanged(
        :final imageNumber,
        :final totalImages,
        :final phase,
      ):
        _previewPublication.closeSlot(imageNumber);
        state = state.copyWith(
          streamPreviewSlots: _replacePreviewSlot(
            state.streamPreviewSlots,
            _finalizedPreviewSlot(
              imageNumber,
              totalImages,
            ).copyWith(postprocessPhase: phase),
          ),
        );
      case GenerationRequestCompleted(
        :final params,
        :final startImage,
        :final totalImages,
        :final images,
        :final vibeEncodings,
        :final postprocessErrors,
      ):
        _previewPublication.clear();
        final generated = images.indexed
            .map(
              (entry) => GeneratedImage.create(
                entry.$2,
                postprocessError: postprocessErrors[entry.$1],
                width: params.width,
                height: params.height,
                comparisonSource: _activeComparisonSource,
                fixedTagUsageSnapshot: _activeFixedTagUsageSnapshot,
              ),
            )
            .toList();
        if (generated.isNotEmpty) {
          invocation.deliveredImages = true;
        }
        final current = [...state.currentImages, ...generated];
        final history = [
          ...generated,
          ...state.history,
        ].take(GenerationResultLifecycleService.historyLimit).toList();
        state = state.copyWith(
          currentImages: current,
          history: history,
          progress: _safeProgress(startImage - 1 + images.length, totalImages),
          completionPreviews: _captureCompletionPreviews(
            generated: generated,
            startImage: startImage,
            currentImages: current,
            history: history,
          ),
          clearStreamPreview: true,
        );
        for (var i = 0; i < max(images.length, params.nSamples); i++) {
          _streamPreviews.release(event.runId, startImage + i);
        }
        _saveVibeEncodings(vibeEncodings);
        _retainHistoryCaches();
      case GenerationRequestSkipped(:final startImage, :final requestSize):
        _previewPublication.clear();
        _appendFailedSnapshots(event.runId);
        for (var i = 0; i < requestSize; i++) {
          _streamPreviews.release(event.runId, startImage + i);
        }
        state = state.copyWith(clearStreamPreview: true);
      case GenerationRequestFailed(:final error, :final isTerminal):
        _previewPublication.clear();
        _appendFailedSnapshots(event.runId);
        if (isTerminal) {
          invocation.ended = GenerationRunFailed(error.toString());
          _activeComparisonSource = null;
          state = state.copyWith(
            status: GenerationStatus.error,
            errorMessage: error.toString(),
            progress: 0,
            currentImage: 0,
            totalImages: 0,
            clearStreamPreview: true,
          );
        }
      case GenerationCompleted(:final params):
        _previewPublication.clear();
        final images = List<GeneratedImage>.from(state.currentImages);
        final wasCancelled =
            invocation.cancelled || (_activeRun?.isCancelled ?? false);
        invocation.drainingCancelledOriginals = false;
        invocation.ended ??= wasCancelled
            ? GenerationRunCancelled(hasDeliveredImages: images.isNotEmpty)
            : const GenerationRunCompleted();
        _activeComparisonSource = null;
        _streamPreviews.clear();
        state = state.copyWith(
          status: wasCancelled
              ? GenerationStatus.cancelled
              : GenerationStatus.completed,
          displayImages: images.isNotEmpty || !wasCancelled
              ? images
              : state.displayImages,
          displayWidth: images.isEmpty
              ? (wasCancelled ? state.displayWidth : params.width)
              : images.first.width,
          displayHeight: images.isEmpty
              ? (wasCancelled ? state.displayHeight : params.height)
              : images.first.height,
          progress: wasCancelled ? 0 : 1,
          currentImage: 0,
          totalImages: 0,
          clearStreamPreview: true,
        );
        if (images.isNotEmpty) {
          final settings = ref.read(imageSaveSettingsNotifierProvider);
          if (settings.autoSave) {
            await _saveImages(images, epoch: epoch);
          }
        }
      case GenerationCancelled():
        _previewPublication.clear();
        final images = List<GeneratedImage>.from(state.currentImages);
        final hasDeliveredImages = images.isNotEmpty;
        invocation.drainingCancelledOriginals = false;
        invocation.ended ??= GenerationRunCancelled(
          hasDeliveredImages: hasDeliveredImages,
        );
        _appendFailedSnapshots(event.runId);
        _streamPreviews.clear();
        _activeComparisonSource = null;
        state = state.copyWith(
          status: GenerationStatus.cancelled,
          displayImages: hasDeliveredImages ? images : state.displayImages,
          displayWidth: hasDeliveredImages
              ? images.first.width
              : state.displayWidth,
          displayHeight: hasDeliveredImages
              ? images.first.height
              : state.displayHeight,
          progress: 0,
          currentImage: 0,
          totalImages: 0,
          clearStreamPreview: true,
        );
        if (hasDeliveredImages) {
          final settings = ref.read(imageSaveSettingsNotifierProvider);
          if (settings.autoSave) {
            await _saveImages(images, epoch: epoch);
          }
        }
      case GenerationFailed(:final error):
        _previewPublication.clear();
        invocation.ended = GenerationRunFailed(error.toString());
        _appendFailedSnapshots(event.runId);
        _streamPreviews.clear();
        _activeComparisonSource = null;
        state = state.copyWith(
          status: GenerationStatus.error,
          errorMessage: error.toString(),
          progress: 0,
          currentImage: 0,
          totalImages: 0,
          clearStreamPreview: true,
        );
    }
  }

  void _publishPreview(GenerationPreviewReceived event, int epoch) {
    _previewPublication.add(
      slot: event.imageNumber,
      frame: StreamPreviewFrame(
        bytes: event.bytes,
        placement: event.focusedPreviewPlacement,
      ),
      isCurrent: () =>
          _isCurrentLifecycle(epoch) &&
          event.runId == _activeRunId &&
          state.streamPreviewSlots.any(
            (slot) =>
                slot.imageNumber == event.imageNumber && slot.progress < 1,
          ),
      publish: (latest) => state = state.copyWith(
        currentImage: latest ? event.imageNumber : state.currentImage,
        progress: latest
            ? _safeProgress(
                (event.imageNumber - 1) + event.progress,
                event.totalImages,
              )
            : state.progress,
        streamPreview: latest ? event.bytes : state.streamPreview,
        focusedPreviewPlacement: latest
            ? event.focusedPreviewPlacement
            : state.focusedPreviewPlacement,
        clearFocusedPreviewPlacement:
            latest && event.focusedPreviewPlacement == null,
        streamPreviewSlots: _replacePreviewSlot(
          state.streamPreviewSlots,
          StreamPreviewSlot(
            imageNumber: event.imageNumber,
            totalImages: event.totalImages,
            progress: event.progress,
            previewBytes: event.bytes,
            focusedPreviewPlacement: event.focusedPreviewPlacement,
          ),
        ),
      ),
    );
  }

  // 预览帧字节由解码与协调层逐帧新建，不会被复用，直接持有即可。
  void _rememberPreview(
    int runId,
    int imageNumber,
    Uint8List bytes,
    ImageParams params,
    FocusedStreamPreviewPlacement? placement,
  ) {
    _streamPreviews.remember(
      runId: runId,
      imageNumber: imageNumber,
      bytes: bytes,
      params: params,
      placement: placement,
    );
  }

  String _snapshotKey(int runId, int imageNumber) => '$runId:$imageNumber';

  /// 为取消、跳过或失败那一刻各槽位的最后一帧留下只读快照。
  ///
  /// 需要贴回源图的重绘快照交给后台合成，这里只预留它在历史中的位置。
  void _appendFailedSnapshots(int runId) {
    final numbers = state.streamPreviewSlots.isNotEmpty
        ? state.streamPreviewSlots.map((slot) => slot.imageNumber).toList()
        : state.currentImage > 0
        ? [state.currentImage]
        : const <int>[];
    final fixedTagUsage = _activeFixedTagUsageSnapshot;
    final capturedAt = DateTime.now();
    for (final number in numbers.reversed) {
      final key = _snapshotKey(runId, number);
      final preview = _streamPreviews.preview(runId, number);
      if (preview == null || !_failedSnapshotKeys.add(key)) continue;
      _streamPreviews.release(runId, number);
      final frame = StreamPreviewFrame(
        bytes: preview.bytes,
        placement: preview.focusedPreviewPlacement,
      );
      if (streamSnapshotPlacement(frame) == null) {
        final snapshot = _failedSnapshot(
          frame.bytes,
          preview.params,
          fixedTagUsage,
          createdAt: capturedAt,
        );
        _commitHistory([snapshot, ...state.history]);
        continue;
      }
      final id = _pendingFailedSnapshots.reserve(state.history);
      _pendingFailedSnapshots.track(
        _landFailedSnapshot(
          id,
          frame,
          compose: ref.read(streamSnapshotComposerProvider),
          params: preview.params,
          fixedTagUsage: fixedTagUsage,
          capturedAt: capturedAt,
          epoch: _lifecycleEpoch,
          historyEpoch: _historyEpoch,
        ),
      );
    }
    _retainHistoryCaches();
  }

  Future<void> _landFailedSnapshot(
    String id,
    StreamPreviewFrame frame, {
    required StreamSnapshotComposer compose,
    required ImageParams params,
    required FixedTagUsageSnapshot? fixedTagUsage,
    required DateTime capturedAt,
    required int epoch,
    required int historyEpoch,
  }) async {
    Uint8List bytes;
    try {
      bytes = await compose(frame);
    } catch (error, stackTrace) {
      AppLogger.e(
        'Failed to compose stream snapshot; keeping the raw preview',
        error,
        stackTrace,
      );
      bytes = frame.bytes;
    }
    if (!_isCurrentHistory(epoch, historyEpoch)) return;
    final floor = _pendingFailedSnapshots.take(id);
    if (floor == null) return;
    final snapshot = _failedSnapshot(
      bytes,
      params,
      fixedTagUsage,
      id: id,
      createdAt: capturedAt,
    );
    _commitHistory(
      PendingFailedSnapshots.insert(state.history, snapshot, floor),
    );
    _retainHistoryCaches();
  }

  GeneratedImage _failedSnapshot(
    Uint8List bytes,
    ImageParams params,
    FixedTagUsageSnapshot? fixedTagUsage, {
    required DateTime createdAt,
    String? id,
  }) {
    final size =
        NaiResolutionAdapter.readImageSize(bytes) ??
        (params.width, params.height);
    return GeneratedImage.create(
      bytes,
      id: id,
      createdAt: createdAt,
      width: size.$1,
      height: size.$2,
      kind: GeneratedImageKind.failedStreamSnapshot,
      fixedTagUsageSnapshot: fixedTagUsage,
      metadata: _metadataFromParams(
        params,
        outputWidth: size.$1,
        outputHeight: size.$2,
        fixedTagUsageSnapshot: fixedTagUsage,
      ),
    );
  }

  /// 快照可能在失败状态写入之后才落地，copyWith 省略 errorMessage 会把错误清掉。
  void _commitHistory(List<GeneratedImage> history) {
    state = state.copyWith(
      history: history
          .take(GenerationResultLifecycleService.historyLimit)
          .toList(),
      errorMessage: state.errorMessage,
    );
  }

  StreamPreviewSlot _finalizedPreviewSlot(int imageNumber, int totalImages) {
    for (final slot in state.streamPreviewSlots) {
      if (slot.imageNumber == imageNumber) return slot.copyWith(progress: 1);
    }
    return StreamPreviewSlot(
      imageNumber: imageNumber,
      totalImages: totalImages,
      progress: 1,
    );
  }

  Map<String, StreamPreviewFrame> _captureCompletionPreviews({
    required List<GeneratedImage> generated,
    required int startImage,
    required List<GeneratedImage> currentImages,
    required List<GeneratedImage> history,
  }) {
    final retainedIds = <String>{
      for (final image in currentImages) image.id,
      for (final image in history) image.id,
    };
    final previews = <String, StreamPreviewFrame>{
      for (final entry in state.completionPreviews.entries)
        if (retainedIds.contains(entry.key)) entry.key: entry.value,
    };
    for (var i = 0; i < generated.length; i++) {
      final frame = _completionFrameFor(startImage + i, generated.length);
      if (frame != null) previews[generated[i].id] = frame;
    }
    return previews;
  }

  /// ImageCache 以字节身份为键，必须交出槽位里的原实例，拷贝会让完成卡片重新解码。
  StreamPreviewFrame? _completionFrameFor(int imageNumber, int generatedCount) {
    for (final slot in state.streamPreviewSlots) {
      if (slot.imageNumber != imageNumber) continue;
      final bytes = slot.previewBytes;
      if (bytes == null || bytes.isEmpty) return null;
      return StreamPreviewFrame(
        bytes: bytes,
        placement: slot.focusedPreviewPlacement,
      );
    }
    if (state.streamPreviewSlots.isNotEmpty || generatedCount != 1) return null;
    final bytes = state.streamPreview;
    if (bytes == null || bytes.isEmpty) return null;
    return StreamPreviewFrame(
      bytes: bytes,
      placement: state.focusedPreviewPlacement,
    );
  }

  List<StreamPreviewSlot> _replacePreviewSlot(
    List<StreamPreviewSlot> slots,
    StreamPreviewSlot replacement,
  ) {
    final found = slots.any(
      (slot) => slot.imageNumber == replacement.imageNumber,
    );
    final result = <StreamPreviewSlot>[
      for (final slot in slots)
        if (slot.imageNumber == replacement.imageNumber) replacement else slot,
      if (!found) replacement,
    ];
    result.sort((a, b) => a.imageNumber.compareTo(b.imageNumber));
    return result;
  }

  void skipCurrentRequest() {
    final coordinator = _coordinator;
    final handle = _activeRun;
    if (coordinator == null || handle == null) {
      cancel();
      return;
    }
    final runId = _activeRunId;
    final skipped = coordinator.skipCurrentRequest(handle);
    _appendFailedSnapshots(runId);
    if (!skipped) return;
    _previewPublication.clear();
    state = state.copyWith(clearStreamPreview: true);
  }

  void cancel() {
    if (_isDisposed) return;
    _previewPublication.clear();
    final invocation = _activeInvocation;
    final processingCoordinator = _coordinator;
    final processingRun = _activeRun;
    if (processingCoordinator != null &&
        processingRun != null &&
        (processingCoordinator.isPostprocessing ||
            (invocation?.drainingCancelledOriginals ?? false))) {
      // Mark cancelled immediately and keep run ownership until already-arrived
      // originals are reduced and the single terminal GenerationCancelled lands.
      invocation?.cancelled = true;
      invocation?.drainingCancelledOriginals = true;
      processingCoordinator.cancel(processingRun);
      return;
    }
    // 状态里的终态可能是上一次运行留下的；只有这次运行确实已经结束（只剩落盘收尾）
    // 或根本没有运行时才保留它，仍在提交、准备或生成中的一律改为已取消
    final settled = invocation == null
        ? !state.isGenerating
        : invocation.ended != null;
    if (!settled) invocation?.cancelled = true;
    final runId = _activeRunId;
    _activeInvocation = null;
    _activeComparisonSource = null;
    final coordinator = _coordinator;
    final handle = _activeRun;
    if (coordinator != null && handle != null) coordinator.cancel(handle);
    _appendFailedSnapshots(runId);
    _streamPreviews.clear();
    _activeRunId = ++_runCounter;
    state = state.copyWith(
      status: settled ? state.status : GenerationStatus.cancelled,
      progress: settled ? state.progress : 0,
      currentImage: 0,
      totalImages: 0,
      clearStreamPreview: true,
      isSubmitting: false,
      preparationCancelled: !settled && state.isPreparing,
      errorMessage: settled ? state.errorMessage : null,
    );
  }

  /// Registers a result produced outside the normal generation stream.
  ///
  /// [comparisonSourceImage] is supplied by single-source transformations such
  /// as NovelAI upscale and local upscale so their result can be compared.
  /// [fileNameSuffix] stays on the entry and is appended to the name produced
  /// by the save naming rule on every save, so sibling outputs of one
  /// operation stay distinguishable.
  /// [createdAt] defaults to now; sibling outputs of one operation pass the
  /// same instant so time-based file names keep them grouped.
  Future<String?> registerExternalImage(
    Uint8List imageBytes, {
    required ImageParams params,
    int? width,
    int? height,
    Uint8List? comparisonSourceImage,
    bool saveToLocal = false,
    String? saveDirectoryPath,
    bool syncToGalleryIndex = true,
    bool addToDisplay = false,
    bool replaceCurrentDisplay = false,
    bool embedNaiMetadata = true,
    String fileNameSuffix = '',
    DateTime? createdAt,
  }) async {
    final image = await registerExternalImageEntry(
      imageBytes,
      params: params,
      width: width,
      height: height,
      comparisonSourceImage: comparisonSourceImage,
      saveToLocal: saveToLocal,
      saveDirectoryPath: saveDirectoryPath,
      syncToGalleryIndex: syncToGalleryIndex,
      addToDisplay: addToDisplay,
      replaceCurrentDisplay: replaceCurrentDisplay,
      embedNaiMetadata: embedNaiMetadata,
      fileNameSuffix: fileNameSuffix,
      createdAt: createdAt,
    );
    return image?.filePath;
  }

  /// Same as [registerExternalImage], but returns the registered history entry
  /// so callers can address the result by its stable id.
  ///
  /// Returns null when the generation lifecycle ended or the entry was deleted
  /// before registration finished.
  Future<GeneratedImage?> registerExternalImageEntry(
    Uint8List imageBytes, {
    required ImageParams params,
    int? width,
    int? height,
    Uint8List? comparisonSourceImage,
    bool saveToLocal = false,
    String? saveDirectoryPath,
    bool syncToGalleryIndex = true,
    bool addToDisplay = false,
    bool replaceCurrentDisplay = false,
    bool embedNaiMetadata = true,
    String fileNameSuffix = '',
    DateTime? createdAt,
  }) async {
    assert(!addToDisplay || !replaceCurrentDisplay);
    if (_isDisposed) return null;
    final epoch = _lifecycleEpoch;
    final lifecycle = _lifecycle();
    final prepared = await lifecycle.prepareExternalImage(
      imageBytes,
      params: params,
      width: width,
      height: height,
      comparisonSource: comparisonSourceImage == null
          ? null
          : _comparisonSourceFor(comparisonSourceImage),
      fixedTagUsageSnapshot: embedNaiMetadata
          ? FixedTagUsageSnapshot.capture(
              ref.read(fixedTagsNotifierProvider).entries,
            )
          : null,
      embedNaiMetadata: embedNaiMetadata,
      fileNameSuffix: fileNameSuffix,
      createdAt: createdAt,
    );
    if (!_isCurrentLifecycle(epoch)) return null;
    var image = prepared.image;
    final shouldDisplay = addToDisplay || replaceCurrentDisplay;
    state = state.copyWith(
      currentImages: replaceCurrentDisplay
          ? [image]
          : addToDisplay
          ? [image, ...state.currentImages]
          : state.currentImages,
      history: [
        image,
        ...state.history,
      ].take(GenerationResultLifecycleService.historyLimit).toList(),
      displayImages: replaceCurrentDisplay
          ? [image]
          : addToDisplay
          ? [image, ...state.displayImages]
          : state.displayImages,
      displayWidth: shouldDisplay ? image.width : state.displayWidth,
      displayHeight: shouldDisplay ? image.height : state.displayHeight,
    );
    _retainHistoryCaches();
    if (saveToLocal) {
      final result = await _saveImages(
        [image],
        epoch: epoch,
        directoryPath: saveDirectoryPath,
        syncToGalleryIndex: syncToGalleryIndex,
      );
      image = result.images.first;
      return _deletedImageIds.contains(image.id) ? null : image;
    }
    return image;
  }

  Future<GenerationSaveResult> _saveImages(
    List<GeneratedImage> images, {
    required int epoch,
    String? directoryPath,
    bool syncToGalleryIndex = true,
  }) async {
    if (!_isCurrentLifecycle(epoch)) {
      return GenerationSaveResult(images, const []);
    }
    final lifecycle = _lifecycle();
    final result = await lifecycle.saveImages(
      images,
      directoryPath: directoryPath,
      syncToGalleryIndex: syncToGalleryIndex,
    );
    if (!_isCurrentLifecycle(epoch)) return result;
    final orphanedPaths = <String>[];
    for (final image in result.images) {
      final path = image.filePath;
      if (path == null) continue;
      if (_deletedImageIds.contains(image.id)) {
        orphanedPaths.add(path);
      } else {
        _replaceImage(image.id, image);
      }
    }
    if (orphanedPaths.isNotEmpty) {
      await lifecycle.deleteSavedFiles(orphanedPaths);
    }
    return result;
  }

  void _replaceImage(String id, GeneratedImage replacement) {
    state = state.copyWith(
      currentImages: state.currentImages
          .map((image) => image.id == id ? replacement : image)
          .toList(),
      history: state.history
          .map((image) => image.id == id ? replacement : image)
          .toList(),
      displayImages: state.displayImages
          .map((image) => image.id == id ? replacement : image)
          .toList(),
    );
    _retainHistoryCaches();
  }

  void clearCurrent() {
    state = state.copyWith(
      currentImages: [],
      status: GenerationStatus.idle,
      completionPreviews: const {},
    );
    _retainHistoryCaches();
  }

  void clearError() {
    if (state.status == GenerationStatus.error) {
      state = state.copyWith(status: GenerationStatus.idle, errorMessage: null);
    }
  }

  void clearHistory() {
    _historyEpoch++;
    _hasRestoredHistory = true;
    _historyRestoreInFlight = null;
    _persistedHistoryFilePaths.clear();
    _pendingFailedSnapshots.discardAll();
    final epoch = _lifecycleEpoch;
    final historyEpoch = _historyEpoch;
    ref
        .read(generationHistoryStorageServiceProvider)
        .clear()
        .then((_) {
          if (_isCurrentHistory(epoch, historyEpoch)) {
            _persistedHistoryFilePaths.clear();
          }
        })
        .ignore();
    state = state.copyWith(
      currentImages: [],
      history: [],
      completionPreviews: const {},
    );
    _retainShareHistoryCache();
  }

  /// 从当前批次、历史与中央预览移除这些结果，并永久删除它们关联的图库文件。
  ///
  /// 仍被其他结果引用的文件不会删除。
  Future<GeneratedImageRemovalResult> removeImages(
    Iterable<String> imageIds,
  ) async {
    if (_isDisposed) return const GeneratedImageRemovalResult();
    final ids = imageIds.toSet();
    final removed = <String, GeneratedImage>{
      for (final image in [
        ...state.currentImages,
        ...state.history,
        ...state.displayImages,
      ])
        if (ids.contains(image.id)) image.id: image,
    };
    if (removed.isEmpty) return const GeneratedImageRemovalResult();
    _deletedImageIds.addAll(removed.keys);

    bool retained(GeneratedImage image) => !removed.containsKey(image.id);
    final displayImages = state.displayImages.where(retained).toList();
    state = state.copyWith(
      currentImages: state.currentImages.where(retained).toList(),
      history: state.history.where(retained).toList(),
      displayImages: displayImages,
      displayWidth: displayImages.isEmpty ? null : displayImages.first.width,
      displayHeight: displayImages.isEmpty ? null : displayImages.first.height,
      completionPreviews: {
        for (final entry in state.completionPreviews.entries)
          if (!removed.containsKey(entry.key)) entry.key: entry.value,
      },
      errorMessage: state.errorMessage,
    );
    _retainHistoryCaches();

    final referencedPaths = <String?>{
      for (final image in [
        ...state.currentImages,
        ...state.history,
        ...state.displayImages,
      ])
        image.filePath,
    };
    final paths = <String>[
      for (final image in removed.values)
        if (image.filePath case final String path
            when path.isNotEmpty && !referencedPaths.contains(path))
          path,
    ];
    final files = paths.isEmpty
        ? const SavedFileDeletionResult()
        : await _lifecycle().deleteSavedFiles(paths);
    return GeneratedImageRemovalResult(
      removedCount: removed.length,
      files: files,
    );
  }

  void updateDisplayImages(List<GeneratedImage> images) {
    state = state.copyWith(displayImages: images);
  }

  void updateImageFilePath(String imageId, String filePath) {
    if (_deletedImageIds.contains(imageId)) {
      unawaited(_lifecycle().deleteSavedFiles([filePath]));
      return;
    }
    final image = state.findImageById(imageId);
    if (image == null) return;
    _replaceImage(imageId, image.copyWithFilePath(filePath));
  }

  Future<ImageParams> _prepareVibesForGeneration(ImageParams params) async {
    if (!AnlasCalculator.usesVibeReferences(params) ||
        !params.capabilities.supportsEncodedVibeTransfer) {
      return params;
    }
    final encoded = await ref
        .read(generationParamsNotifierProvider.notifier)
        .ensureVibeReferencesEncoded(
          params.vibeReferencesV4,
          model: params.model,
          syncCurrentState: true,
        );
    return identical(encoded, params.vibeReferencesV4)
        ? params
        : params.copyWith(vibeReferencesV4: encoded);
  }

  PromptPresetResolution _resolvePromptPresets(ImageParams params) {
    final quality = ref.read(qualityPresetNotifierProvider);
    final uc = ref.read(ucPresetNotifierProvider);
    return resolvePromptPresetSettings(
      prompt: params.prompt,
      negativePrompt: params.negativePrompt,
      qualityMode: quality.mode,
      qualityContent: ref
          .read(qualityPresetNotifierProvider.notifier)
          .getEffectiveContent(params.model),
      ucPresetType: uc.presetType,
      ucPresetContent: ref
          .read(ucPresetNotifierProvider.notifier)
          .getEffectiveContent(params.model),
      useCustomUcPreset: uc.isCustom,
    );
  }

  List<CharacterPrompt> _convertCharactersToApiFormat(
    ui_character.CharacterPromptConfig config,
  ) {
    return CharacterConversionService(
      aliasResolver: ref
          .read(aliasResolverServiceProvider.notifier)
          .resolveAliases,
    ).convert(config).characters;
  }

  Future<String> generateAndApplyRandomPrompt({
    int? seed,
    String? model,
  }) async {
    if (_isDisposed) return '';
    final epoch = _lifecycleEpoch;
    final params = ref.read(generationParamsNotifierProvider);
    final selectedModel = model ?? params.model;
    final capabilities = ModelCapabilityRegistry.of(selectedModel);
    final result = await ref
        .read(promptConfigNotifierProvider.notifier)
        .generateRandomPrompt(model: selectedModel, seed: seed);
    if (!_isCurrentLifecycle(epoch)) return result.mainPrompt;
    final policy = ref.read(promptFormattingPolicyProvider);
    String format(String prompt) =>
        policy.apply(prompt, convertSdSyntax: false);
    final formatted = format(result.mainPrompt);
    ref.read(generationParamsNotifierProvider.notifier).updatePrompt(formatted);
    if (result.hasCharacters &&
        capabilities.randomPromptProfile.supportsCharacterPrompts) {
      final characters = result.toCharacterPrompts().map((character) {
        return character.copyWith(
          prompt: format(character.prompt),
          negativePrompt: format(character.negativePrompt),
        );
      }).toList();
      ref.read(characterPromptNotifierProvider.notifier).replaceAll(characters);
    } else if (result.noHumans) {
      ref.read(characterPromptNotifierProvider.notifier).clearAll();
    }
    return formatted;
  }

  void _saveVibeEncodings(Map<int, String> encodings) {
    for (final entry in encodings.entries) {
      if (entry.value.isEmpty) continue;
      ref
          .read(generationParamsNotifierProvider.notifier)
          .updateVibeReference(entry.key, vibeEncoding: entry.value);
    }
  }

  NaiImageMetadata _metadataFromParams(
    ImageParams params, {
    required int outputWidth,
    required int outputHeight,
    required FixedTagUsageSnapshot? fixedTagUsageSnapshot,
  }) {
    final effective = params.resolveFixedSettings().copyWith(
      width: outputWidth,
      height: outputHeight,
    );
    final charCaptions = <Map<String, dynamic>>[];
    final charNegCaptions = <Map<String, dynamic>>[];
    for (var index = 0; index < effective.characters.length; index++) {
      final character = effective.characters[index];
      final center = CharacterCenterResolver.resolve(
        character,
        index: index,
        total: effective.characters.length,
        useCoords: effective.useCoords,
      );
      final x = center.x;
      final y = center.y;
      charCaptions.add({
        'char_caption': character.prompt,
        'centers': [
          {'x': x, 'y': y},
        ],
      });
      charNegCaptions.add({
        'char_caption': character.negativePrompt,
        'centers': [
          {'x': x, 'y': y},
        ],
      });
    }
    final comment = ImageSaveUtils.buildCommentJson(
      params: effective,
      actualSeed: effective.seed,
      charCaptions: charCaptions,
      charNegCaptions: charNegCaptions,
      useCoords: effective.useCoords,
    );
    final textFields = ImageSaveUtils.buildMetadata(
      commentJson: comment,
      params: effective,
    );
    final metadata = NaiImageMetadata.fromNaiComment(
      textFields,
      rawJson: textFields['Comment'] as String,
    );
    // 快照不再进 PNG，内存元数据仍要带上供历史面板与详情页判定固定词。
    return fixedTagUsageSnapshot == null
        ? metadata
        : metadata.withFixedTagUsageData(fixedTagUsageSnapshot.toJson());
  }
}

// 一次 generate() 调用的运行记录，结局只从这里得出，不读可能属于上一次运行的状态
class _GenerationInvocation {
  _GenerationInvocation(this.epoch);

  final int epoch;

  /// 本次运行的 GenerationStarted 已归约，状态进入过 generating。
  bool entered = false;

  /// 本次运行最后一个终态事件。
  GenerationRunEnded? ended;

  /// cancel() 在本次运行结束前到达。
  bool cancelled = false;

  /// 后处理取消后正在收尾已到达原图的交付与终态事件。
  bool drainingCancelledOriginals = false;

  /// 本次运行已有至少一张成品图完成归约。
  bool deliveredImages = false;
}
