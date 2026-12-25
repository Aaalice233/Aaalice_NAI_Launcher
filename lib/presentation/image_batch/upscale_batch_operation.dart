import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart' show CancelToken, DioException;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/comfyui/comfyui_models.dart';
import '../../core/derivatives/derivative_kind.dart';
import '../../core/derivatives/derivative_metadata_transfer.dart';
import '../../core/derivatives/derivative_render.dart';
import '../../core/network/critical_network_activity.dart';
import '../../core/services/anlas_calculator.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/localization_extension.dart';
import '../../core/utils/nai_resolution_adapter.dart';
import '../../data/datasources/remote/nai_generation_pacer.dart';
import '../providers/comfyui/comfyui_provider.dart';
import '../providers/generation/generation_auto_continue_setting_provider.dart';
import '../providers/generation/image_upscale_coordinator.dart';
import '../providers/generation/image_workflow_controller.dart';
import '../providers/generation/novel_ai_upscale_task_provider.dart';
import '../utils/image_upscale_failure_label.dart';
import 'image_batch_operation.dart';

/// 放大后端没有给出结果。
class UpscaleBatchException implements Exception {
  const UpscaleBatchException(this.reason, {this.detail, this.comfyTask});

  final ImageUpscaleFailure reason;
  final String? detail;

  /// ComfyUI 执行失败时的任务状态，带有错误码。
  final ComfyUITaskState? comfyTask;

  @override
  String toString() =>
      ['UpscaleBatchException', reason.name, ?detail].join(': ');
}

/// 超过 NovelAI 放大的尺寸上限，没有发出请求。
class UpscaleSourceTooLargeException implements Exception {
  const UpscaleSourceTooLargeException();
}

/// 逐张放大。走 NovelAI 时遵守“每次请求由人发起”：没有允许自动连续就每张等一次点击，
/// 请求一旦失败就整个停下，从不重发。
class UpscaleBatchOperation extends ImageBatchOperation {
  UpscaleBatchOperation(
    this._ref, {
    required super.sources,
    required this.settings,
    this.anlasCosts = const [],
    super.addsToHistory,
  });

  static const _logTag = 'ImageBatch';
  static const _fileNameSuffix = '_upscaled';
  static const _idlePollInterval = Duration(milliseconds: 500);

  final Ref _ref;
  final UpscaleWorkflowSettings settings;

  /// 与 [sources] 同序；本机放大不花 Anlas，为空。
  final List<int> anlasCosts;

  bool get _usesNovelAi => settings.backend == UpscaleBackend.novelai;

  @override
  ImageBatchKind get kind => ImageBatchKind.upscale;

  @override
  bool get continuesAutomatically =>
      !_usesNovelAi || _ref.read(generationAutoContinueAllowedProvider);

  @override
  bool get canInterrupt => !_usesNovelAi;

  @override
  int anlasCostOf(int index) => anlasCosts.elementAtOrNull(index) ?? 0;

  @override
  Future<DerivativeRenderedCopy> render(
    int index,
    Uint8List sourceBytes,
    CancelToken cancelToken,
  ) async {
    final output = _usesNovelAi
        ? await _viaNovelAi(sourceBytes, cancelToken)
        : await _viaComfyUi(sourceBytes, cancelToken);
    final (:bytes, :preserved) = await _carryMetadata(
      sourceBytes,
      output.bytes,
    );
    final source = sources[index];
    return DerivativeRenderedCopy(
      bytes: bytes,
      fileName: DerivativeFileName.forOutput(
        source.fileName,
        source.kinds,
        processing: _fileNameSuffix,
      ),
      processing: _fileNameSuffix,
      kinds: source.kinds,
      width: output.width!,
      height: output.height!,
      metadataPreserved: preserved,
    );
  }

  @override
  bool halts(Object error) => switch (error) {
    // 图片自身的问题，没有发出请求
    ImageBatchSourceException() ||
    UpscaleSourceTooLargeException() ||
    UpscaleBatchException(
      reason: ImageUpscaleFailure.sourceDecodeFailed,
    ) => false,
    _ when _usesNovelAi => true,
    UpscaleBatchException(
      reason: ImageUpscaleFailure.noResult,
      :final comfyTask,
    ) =>
      switch (comfyTask?.errorCode) {
        ComfyUITaskErrorCode.connectionFailed ||
        ComfyUITaskErrorCode.connectionUnavailable ||
        ComfyUITaskErrorCode.workflowNotFound => true,
        // 下一张会重新连接，连不上时再停
        ComfyUITaskErrorCode.connectionLost ||
        ComfyUITaskErrorCode.executionFailed ||
        ComfyUITaskErrorCode.timeout ||
        null => false,
      },
    UpscaleBatchException() => true,
    _ => false,
  };

  @override
  String describeError(BuildContext context, Object error) {
    final l10n = context.l10n;
    return switch (error) {
      UpscaleSourceTooLargeException() => l10n.imageBatch_sourceTooLarge,
      UpscaleBatchException(
        reason: ImageUpscaleFailure.authenticationRequired,
      ) =>
        l10n.auth_loginRequiredNovelAiUpscale,
      UpscaleBatchException(:final reason, :final detail, :final comfyTask) =>
        imageUpscaleFailureLabel(l10n, reason) ??
            comfyTask?.localizedError(l10n) ??
            detail ??
            l10n.imageBatch_noResult,
      _ => l10n.imageBatch_noResult,
    };
  }

  Future<ImageUpscaleOutput> _viaNovelAi(
    Uint8List source,
    CancelToken cancelToken,
  ) async {
    _rejectOversizedSource(source);
    final pacer = _ref.read(naiGenerationPacerProvider);
    while (true) {
      await _waitUntilIdle(
        () =>
            _ref.read(novelAiUpscaleTaskProvider).isRunning ||
            CriticalNetworkActivityCoordinator.instance.isActive,
        cancelToken,
      );
      final request = Object();
      try {
        await pacer.takeTurn(request, cancelToken);
      } on DioException {
        throw const ImageBatchInterruptedException();
      }
      var reachedServer = true;
      try {
        return await _execute(source);
      } on UpscaleBatchException catch (error) {
        reachedServer = switch (error.reason) {
          ImageUpscaleFailure.busy ||
          ImageUpscaleFailure.authenticationRequired => false,
          _ => true,
        };
        // 别处抢先开始了一次放大，这张还没有发出
        if (error.reason != ImageUpscaleFailure.busy) rethrow;
      } finally {
        pacer.endTurn(request, restartsInterval: reachedServer);
      }
    }
  }

  static void _rejectOversizedSource(Uint8List source) {
    final size = NaiResolutionAdapter.readImageSize(source);
    if (size == null) {
      throw const UpscaleBatchException(ImageUpscaleFailure.sourceDecodeFailed);
    }
    if (size.$1 * size.$2 > AnlasCalculator.novelAiUpscaleMaxInputPixels) {
      throw const UpscaleSourceTooLargeException();
    }
  }

  Future<ImageUpscaleOutput> _viaComfyUi(
    Uint8List source,
    CancelToken cancelToken,
  ) async {
    // 两个 ComfyUI provider 是 autoDispose，生成页没挂载时要自己订阅住拉取与执行全程
    final keepAlive = [
      _ref.listen(comfyUITaskProvider, (_, _) {}),
      if (settings.needsComfyModelList)
        _ref.listen(comfyUISeedvr2ModelsProvider, (_, _) {}),
    ];
    var executing = false;
    try {
      if (settings.needsComfyModelList) {
        await _connectComfyUi();
        // 清单随订阅一起回收，每张都要等它就绪；还在时立即返回
        await _ref.read(comfyUISeedvr2ModelsProvider.notifier).fetch();
      }
      await _waitUntilIdle(
        () => _ref.read(comfyUITaskProvider).isRunning,
        cancelToken,
      );
      executing = true;
      unawaited(
        cancelToken.whenCancel.then((_) {
          // 退出应用也会走到这里，那时已经没有任务状态可以取消
          if (executing && _ref.mounted) {
            _ref.read(comfyUITaskProvider.notifier).cancel();
          }
        }),
      );
      return await _execute(source);
    } on UpscaleBatchException {
      if (cancelToken.isCancelled) throw const ImageBatchInterruptedException();
      rethrow;
    } finally {
      executing = false;
      for (final subscription in keepAlive) {
        subscription.close();
      }
    }
  }

  /// 服务器没开时清单也拉不到；先连上，报出来的才是连接问题而不是缺模型。
  Future<void> _connectComfyUi() async {
    if (_ref.read(comfyUIConnectionProvider) ==
            ComfyUIConnectionStatus.connected ||
        await _ref.read(comfyUIConnectionProvider.notifier).connect()) {
      return;
    }
    const code = ComfyUITaskErrorCode.connectionFailed;
    throw UpscaleBatchException(
      ImageUpscaleFailure.noResult,
      detail: code.name,
      comfyTask: const ComfyUITaskState(
        status: ComfyUITaskStatus.failed,
        errorCode: code,
      ),
    );
  }

  Future<ImageUpscaleOutput> _execute(Uint8List source) async {
    ImageUpscaleOutput? output;
    final result = await _ref
        .read(imageUpscaleCoordinatorProvider)
        .execute(
          ImageUpscaleRequest(
            source: source,
            settings: settings,
            announces: false,
          ),
          // 先只留住字节：保存失败时不能连同已付费的结果一起丢掉
          adopt: (value) async => output = value,
        );
    if (result case ImageUpscaleRejected(:final reason, :final detail)) {
      throw UpscaleBatchException(
        reason,
        detail: detail,
        comfyTask: _usesNovelAi ? null : _ref.read(comfyUITaskProvider),
      );
    }
    final value = output;
    if (value?.width == null || value?.height == null) {
      throw const UpscaleBatchException(ImageUpscaleFailure.noResult);
    }
    return value!;
  }

  static Future<void> _waitUntilIdle(
    bool Function() isBusy,
    CancelToken cancelToken,
  ) async {
    while (!cancelToken.isCancelled && isBusy()) {
      await Future.any<void>([
        Future<void>.delayed(_idlePollInterval),
        cancelToken.whenCancel,
      ]);
    }
    if (cancelToken.isCancelled) throw const ImageBatchInterruptedException();
  }

  static Future<({Uint8List bytes, bool preserved})> _carryMetadata(
    Uint8List source,
    Uint8List output,
  ) async {
    try {
      final transfer = await DerivativeMetadataTransfer.preserveInBackground(
        source: source,
        targetPng: output,
      );
      return (bytes: transfer.bytes, preserved: transfer.preserved);
    } on Object catch (error) {
      // 结果可能已经付费，元数据搬不过去也要留下图片
      AppLogger.w(
        'Upscaled image kept without the source metadata: $error',
        _logTag,
      );
      return (bytes: output, preserved: false);
    }
  }
}
