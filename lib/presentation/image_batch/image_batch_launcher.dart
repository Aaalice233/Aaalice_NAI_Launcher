import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/localization_extension.dart';
import '../../data/services/dlss/dlss_options.dart';
import '../adaptive/adaptive_presenter.dart';
import '../providers/dlss_provider.dart';
import '../screens/derivatives/derivative_editor_launcher.dart';
import '../screens/derivatives/derivative_source.dart';
import '../widgets/common/app_toast.dart';
import 'derivative_batch_operation.dart';
import 'dlss_batch_operation.dart';
import 'image_batch_job.dart';
import 'image_batch_labels.dart';
import 'image_batch_notifier.dart';
import 'image_batch_operation.dart';
import 'upscale_batch_operation.dart';
import 'widgets/image_batch_enhance_form.dart';
import 'widgets/image_batch_progress_panel.dart';
import 'widgets/image_batch_upscale_form.dart';

/// 对选中的图片发起批量处理；各入口返回是否真的开始了。
class ImageBatchLauncher {
  const ImageBatchLauncher._();

  static Future<bool> upscale({
    required BuildContext context,
    required List<DerivativeSource> sources,
    required bool addsToHistory,
  }) async {
    if (!_isAvailable(context, sources)) return false;
    final navigator = Navigator.of(context, rootNavigator: true);
    final l10n = context.l10n;
    final plan = await AdaptivePresenter.showForm<UpscaleBatchPlan>(
      context: context,
      title: ImageBatchKind.upscale.title(l10n),
      dialogWidth: 640,
      builder: (_, scrollController) => ImageBatchUpscaleForm(
        sources: sources,
        outputHint: imageBatchOutputHint(l10n, addsToHistory: addsToHistory),
        scrollController: scrollController,
      ),
    );
    if (plan == null) return false;
    return _start(
      navigator,
      (ref) => UpscaleBatchOperation(
        ref,
        sources: plan.sources,
        settings: plan.settings,
        anlasCosts: plan.anlasCosts,
        addsToHistory: addsToHistory,
      ),
    );
  }

  static Future<bool> enhance({
    required BuildContext context,
    required List<DerivativeSource> sources,
    required bool addsToHistory,
  }) async {
    if (!_isAvailable(context, sources)) return false;
    final navigator = Navigator.of(context, rootNavigator: true);
    final l10n = context.l10n;
    final options = await AdaptivePresenter.showForm<DlssOptions>(
      context: context,
      title: ImageBatchKind.enhance.title(l10n),
      dialogWidth: 640,
      builder: (_, scrollController) => ImageBatchEnhanceForm(
        sources: sources,
        outputHint: imageBatchOutputHint(l10n, addsToHistory: addsToHistory),
        scrollController: scrollController,
      ),
    );
    if (options == null) return false;
    return _start(
      navigator,
      (ref) => DlssBatchOperation(
        controller: ref.read(dlssProvider),
        options: options,
        sources: sources,
        addsToHistory: addsToHistory,
      ),
    );
  }

  /// 先在编辑器里定好每张的水印与打码，保存时才开始逐张处理；
  /// 只有一张时由编辑器当场保存，不占用批量任务。
  static Future<bool> watermarkMosaic({
    required BuildContext context,
    required List<DerivativeSource> sources,
  }) async {
    if (sources.length == 1) {
      final saved = await DerivativeEditorLauncher.openSingle(
        context: context,
        source: sources.single,
      );
      return saved != null;
    }
    if (!_isAvailable(context, sources)) return false;
    final navigator = Navigator.of(context, rootNavigator: true);
    var started = false;
    await DerivativeEditorLauncher.openSources(
      context: context,
      sources: sources,
      onSubmitBatch: (tasks) =>
          started = _start(navigator, (_) => DerivativeBatchOperation(tasks)),
    );
    return started;
  }

  /// 上一个任务还不能让位时，改为打开它的进度。
  static bool _isAvailable(
    BuildContext context,
    List<DerivativeSource> sources,
  ) {
    if (sources.isEmpty) return false;
    final job = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(imageBatchProvider);
    final l10n = context.l10n;
    final reason = switch (job) {
      ImageBatchJob(isActive: true) => l10n.imageBatch_alreadyRunning,
      ImageBatchJob(hasUnsavedResults: true) => l10n.imageBatch_unsavedResults,
      _ => null,
    };
    if (reason == null) return true;
    AppToast.info(context, reason);
    unawaited(ImageBatchProgressPanel.show(context));
    return false;
  }

  /// 表单或编辑器开着时若缩放窗口、转屏，发起处的面板可能已经换掉；
  /// 从根导航器继续，用户确认过的内容才不会丢。
  static bool _start(
    NavigatorState navigator,
    ImageBatchOperation Function(Ref ref) createOperation,
  ) {
    final context = navigator.context;
    final notifier = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(imageBatchProvider.notifier);
    final started = notifier.start(
      createOperation,
      onPaused: _announcer(navigator, notifier),
    );
    unawaited(ImageBatchProgressPanel.show(context));
    return started;
  }

  /// 任务停下时页面可能早已换掉，提示用的 Overlay 与文案要先取好。
  static void Function(ImageBatchJob job) _announcer(
    NavigatorState navigator,
    ImageBatchNotifier notifier,
  ) {
    final overlay = navigator.overlay;
    final l10n = navigator.context.l10n;
    return (job) {
      if (notifier.isPanelOpen) return;
      final title = job.operation.kind.title(l10n);
      final total = job.items.length;
      if (job.savedCount == total) {
        AppToast.successOnOverlay(
          overlay,
          l10n.imageBatch_finishedToast(title, total),
        );
      } else {
        AppToast.warningOnOverlay(
          overlay,
          l10n.imageBatch_pausedToast(title, job.savedCount, total),
        );
      }
    };
  }
}
