import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/agent/agent_types.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/focused_inpaint_utils.dart';
import '../../providers/generation/generation_error_classifier.dart';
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

    // 用户停止时连正在进行的 NAI 生成一起取消，除非设置不允许取消。
    void cancelRunningGeneration() {
      try {
        _ref.read(imageGenerationNotifierProvider.notifier).cancelIfAllowed();
      } catch (e) {
        AppLogger.w('cancel generation failed: $e', 'AgentChat');
      }
    }

    // 生成页忙时按顺序排队等待（默认行为）；空闲则立即通过。
    // 此时跑的是别人的生成，中止等待不能把它取消。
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

    // 生图间隔没过时 generate() 直接返回冷却中，必须先等它过去。
    await _waitForInterval(signal, onUpdate);

    try {
      onUpdate?.call(agentToolTextResult('Generating $count image(s)...'));
      var lastProgress = -1;
      var completedImages = const <GeneratedImage>[];
      final invocation = _ref
          .read(imageGenerationNotifierProvider.notifier)
          .generate(
            params,
            batchSizeOverride: prepared.batchSize,
            preserveCharacterSnapshot: true,
            focusedOverride: _unfocused,
            bypassRandomPrompt: true,
          )
          .then((outcome) {
            // 轮询发现结束前，下一次生成可能已经清空当前结果
            completedImages = List.of(
              _ref.read(imageGenerationNotifierProvider).currentImages,
            );
            return outcome;
          });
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
          final cooldown = _ref.read(generationCooldownProvider);
          if (cooldown.isHoldingRequest) {
            _reportInterval(cooldown.remainingSeconds, onUpdate);
            lastProgress = -1;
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
      if (completedImages.isEmpty) {
        return agentToolError(
          'generation_interrupted',
          'Another generation replaced the results before they were read. '
              'Check get_recent_images.',
        );
      }
      // 保存后的图片带 filePath，仍按 ID 取最新的那份
      List<GeneratedImage> resolveOwnedImages() {
        final state = _ref.read(imageGenerationNotifierProvider);
        return [
          for (final image in completedImages)
            state.findImageById(image.id) ?? image,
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
      GenerationRunFailed(:final errorMessage)
          when isGenerationRateLimitError(errorMessage) =>
        agentToolError(
          'generation_rate_limited',
          'NovelAI answered HTTP 429 and the run was stopped. Do not retry '
              'or submit any other generation; tell the user to wait and '
              'start again themselves.',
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

  Future<void> _waitForInterval(
    AbortSignal? signal,
    AgentToolUpdateCallback? onUpdate,
  ) async {
    final cooldown = _ref.read(generationCooldownProvider.notifier);
    while (!cooldown.canStartGeneration()) {
      _reportInterval(
        _ref.read(generationCooldownProvider).remainingSeconds,
        onUpdate,
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      throwIfAborted(signal);
    }
  }

  void _reportInterval(int seconds, AgentToolUpdateCallback? onUpdate) =>
      onUpdate?.call(
        agentToolTextResult(
          'Waiting for the generation interval (${seconds}s)...',
        ),
      );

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
  /// 基础超时随 [expectedImages] 放宽；生成推进中（进度签名变化）或在等
  /// 生图间隔时自动续期，因此大批量不会因固定时限被误判超时。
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
        if (signature != lastSignature ||
            _ref.read(generationCooldownProvider).isHoldingRequest) {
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
