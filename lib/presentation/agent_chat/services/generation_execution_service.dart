import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/agent/agent_types.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/focused_inpaint_utils.dart';
import '../../providers/image_generation_provider.dart';
import 'defined_agent_tool.dart';
import 'generation_image_read_contract.dart';
import 'generation_preparation_runtime.dart';
import 'generation_save_path_exporter.dart';

class GenerationExecutionService {
  GenerationExecutionService(
    this._ref, {
    required GenerationImageReadContract imageReadContract,
    required GenerationSavePathExporter exporter,
  }) : _imageReadContract = imageReadContract,
       _exporter = exporter;
  final Ref _ref;
  final GenerationImageReadContract _imageReadContract;
  final GenerationSavePathExporter _exporter;

  // preparation 不含聚焦参数，沿用生成页状态会套上另一张图残留的选区。
  static const _unfocused = GenerationFocusedSnapshot(
    enabled: false,
    minimumContextMegaPixels: FocusedInpaintUtils.defaultContextPadding,
  );

  Future<AgentToolResult> generate(
    String toolCallId,
    Map<String, dynamic> args, [
    AbortSignal? signal,
    AgentToolUpdateCallback? onUpdate,
  ]) async {
    // 确认时报给调用方的请求就是要发出的请求，原始参数里没有 prompt_refs 等解析结果。
    final prepared = args['_prepared_generation'] as GenerationPreparation;
    final params = prepared.params;
    final count = prepared.count;

    // 用户停止时应连正在进行的 NAI 生成一起取消。
    void cancelRunningGeneration() {
      try {
        _ref.read(imageGenerationNotifierProvider.notifier).cancel();
      } catch (e) {
        AppLogger.w('cancel generation failed: $e', 'AgentChat');
      }
    }

    // 生成页忙时按顺序排队等待（默认行为）；空闲则立即通过。
    // 等待其他来源的生成期间，外部中止不应取消不属于本次调用的生成。
    onUpdate?.call(agentToolTextResult('Checking generation page...'));
    final pageReady = await _waitIfBusy(
      timeout: const Duration(seconds: 300),
      signal: signal,
    );
    if (!pageReady) {
      return agentToolError(
        'generation_page_busy',
        'Another generation is still running after 300s. Check '
            'get_generation_status.',
      );
    }

    // 生成间隔冷却中 generate() 会静默跳过，必须先等冷却结束。
    final cooldown = _ref.read(generationCooldownProvider);
    if (cooldown.isActive) {
      onUpdate?.call(
        agentToolTextResult(
          'Waiting for generation cooldown (${cooldown.remainingSeconds}s)...',
        ),
      );
      await _ref.read(generationCooldownProvider.notifier).waitUntilAvailable();
      throwIfAborted(signal);
    }

    try {
      onUpdate?.call(agentToolTextResult('Generating $count image(s)...'));
      var lastProgress = -1;
      final invocation = _ref
          .read(imageGenerationNotifierProvider.notifier)
          .generate(
            params,
            batchSizeOverride: prepared.batchSize,
            preserveCharacterSnapshot: true,
            focusedOverride: _unfocused,
            bypassRandomPrompt: true,
          );
      final outcome = await _waitForCompletion(
        invocation: invocation,
        expectedImages: count,
        signal: signal,
        onAborted: cancelRunningGeneration,
        onTick: () {
          // 实时转发生成页进度（第几张/共几张 + 百分比）到工具活动卡片。
          final state = _ref.read(imageGenerationNotifierProvider);
          if (state.status != GenerationStatus.generating) {
            return;
          }
          final percent = (state.progress * 100).round();
          if (percent != lastProgress) {
            lastProgress = percent;
            onUpdate?.call(
              agentToolTextResult(
                'Generating image '
                '${state.currentImage}/${state.totalImages}... $percent%',
              ),
            );
          }
        },
      );
      if (outcome == null) {
        return agentToolError(
          'generation_interrupted',
          'Generation timed out or was interrupted. Check '
              'get_generation_status for the latest state.',
        );
      }
      if (_unsuccessfulResult(outcome) case final error?) return error;
      final initialImages = List<GeneratedImage>.from(
        _ref.read(imageGenerationNotifierProvider).currentImages,
      );
      if (initialImages.isEmpty) {
        return agentToolError(
          'generation_interrupted',
          'Another generation replaced the results before they were read. '
              'Check get_recent_images.',
        );
      }
      final ownedIds = [for (final image in initialImages) image.id];
      List<GeneratedImage> resolveOwnedImages() {
        final state = _ref.read(imageGenerationNotifierProvider);
        return [
          for (var i = 0; i < ownedIds.length; i++)
            state.findImageById(ownedIds[i]) ?? initialImages[i],
        ];
      }

      onUpdate?.call(agentToolTextResult('Saving images...'));
      // 等待自动保存回填 filePath（保存是异步的，随张数放宽时限）。
      final saveDeadline = DateTime.now().add(
        Duration(seconds: 30 + 10 * count),
      );
      while (DateTime.now().isBefore(saveDeadline)) {
        throwIfAborted(signal);
        if (resolveOwnedImages().every((image) => image.filePath != null)) {
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      final ownedImages = resolveOwnedImages();
      final exports = await _exportToSavePath(
        prepared,
        ownedImages,
        signal,
        onUpdate,
      );
      return await _imageReadContract.buildResult(
        ownedImages,
        exports: exports,
      );
    } on Object catch (error) {
      AppLogger.w('Agent generation failed: $error', 'AgentChat');
      return agentToolError('generation_failed', 'Generation failed to start.');
    }
  }

  /// 只按这次调用的结局判断，状态里可能还留着上一次生成的终态与结果。
  AgentToolResult? _unsuccessfulResult(GenerationOutcome outcome) {
    return switch (outcome) {
      GenerationRunCompleted() => null,
      GenerationBusy() => agentToolError(
        'generation_page_busy',
        'Another generation started first. Check get_generation_status.',
      ),
      GenerationAuthRequired() => agentToolError(
        'generation_not_started',
        'Generation was not started: authentication is required.',
      ),
      GenerationCooldownActive() => agentToolError(
        'generation_not_started',
        'Generation was not started: the generation interval has not '
            'elapsed.',
      ),
      GenerationRejected(:final errorCode) => agentToolError(
        'generation_failed',
        'Generation failed: $errorCode.',
      ),
      GenerationRunFailed(:final errorMessage) => agentToolError(
        'generation_failed',
        'Generation failed: $errorMessage.',
      ),
      GenerationCancelledBeforeStart() ||
      GenerationSuperseded() ||
      GenerationRunCancelled() => agentToolError(
        'generation_cancelled',
        'Generation was cancelled.',
      ),
      GenerationDisposed() => agentToolError(
        'generation_interrupted',
        'Generation was interrupted. Check get_generation_status.',
      ),
    };
  }

  /// 按 preparation 选定的落盘来源逐张处理；失败只记在该图的结果里。
  Future<Map<String, GeneratedImageExportOutcome>> _exportToSavePath(
    GenerationPreparation prepared,
    List<GeneratedImage> images,
    AbortSignal? signal,
    AgentToolUpdateCallback? onUpdate,
  ) async {
    final source = prepared.savePathSource;
    if (source == null) return const <String, GeneratedImageExportOutcome>{};
    throwIfAborted(signal);
    onUpdate?.call(
      agentToolTextResult(
        source == GenerationSavePathSource.galleryOriginal
            ? 'Resolving saved images...'
            : 'Exporting images...',
      ),
    );
    final outcomes = <String, GeneratedImageExportOutcome>{};
    for (var index = 0; index < images.length; index++) {
      final image = images[index];
      outcomes[image.id] = await _exporter.export(
        source: source,
        id: image.id,
        template: prepared.savePath,
        originalPath: image.filePath,
        index: index + 1,
        total: images.length,
        seed: image.metadata?.seed,
        bytes: image.bytes,
        label: '${image.id}.png',
      );
    }
    return outcomes;
  }

  /// 排队等待：生成页忙时等其结束；空闲立即通过（不空转）。
  Future<bool> _waitIfBusy({
    required Duration timeout,
    AbortSignal? signal,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      throwIfAborted(signal);
      if (!_ref.read(imageGenerationNotifierProvider).isBusy) {
        return true;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    return false;
  }

  /// 等待刚触发的 generation invocation 真正结束。
  ///
  /// 基础超时随 [expectedImages] 放宽；生成推进中（进度签名变化）自动
  /// 续期，因此大批量不会因固定时限被误判超时。
  Future<GenerationOutcome?> _waitForCompletion({
    required Future<GenerationOutcome> invocation,
    required int expectedImages,
    required AbortSignal? signal,
    required void Function()? onAborted,
    required void Function()? onTick,
  }) async {
    GenerationOutcome? outcome;
    var invocationCompleted = false;
    Object? invocationError;
    StackTrace? invocationStackTrace;
    unawaited(
      invocation.then<void>(
        (value) {
          outcome = value;
          invocationCompleted = true;
        },
        onError: (Object error, StackTrace stackTrace) {
          invocationError = error;
          invocationStackTrace = stackTrace;
          invocationCompleted = true;
        },
      ),
    );
    var deadline = DateTime.now().add(
      Duration(seconds: 240 + 120 * (expectedImages - 1)),
    );
    var lastSignature = '';
    while (DateTime.now().isBefore(deadline)) {
      if (signal?.aborted == true) {
        onAborted?.call();
        throwIfAborted(signal);
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (signal?.aborted == true) {
        onAborted?.call();
        throwIfAborted(signal);
      }
      onTick?.call();
      if (invocationCompleted) {
        if (invocationError != null) {
          Error.throwWithStackTrace(invocationError!, invocationStackTrace!);
        }
        return outcome;
      }
      final state = _ref.read(imageGenerationNotifierProvider);
      final status = state.status;
      if (status == GenerationStatus.generating) {
        // 有进度推进就续期，只有彻底停滞才等到超时。
        final signature =
            '${state.currentImage}/${state.totalImages}/'
            '${(state.progress * 100).round()}';
        if (signature != lastSignature) {
          lastSignature = signature;
          deadline = DateTime.now().add(const Duration(seconds: 180));
        }
        continue;
      }
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // queue_image_task
  // -------------------------------------------------------------------------
}
