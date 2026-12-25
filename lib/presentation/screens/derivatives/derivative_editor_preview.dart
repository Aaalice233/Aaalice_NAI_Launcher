import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../core/watermark/watermark_scene.dart';
import 'derivative_editor_canvas.dart';
import 'derivative_editor_filmstrip.dart';
import 'derivative_editor_session.dart';
import 'derivative_source.dart';
import 'derivative_preview_images.dart';

/// 预览区：画布、批量时的图片条，以及读取与处理失败的提示。
class DerivativeEditorPreview extends StatelessWidget {
  const DerivativeEditorPreview({
    super.key,
    required this.session,
    required this.images,
    required this.sources,
    required this.logo,
    required this.decision,
    required this.aspectRatio,
    required this.layoutKind,
    required this.focusNode,
    required this.onRetryLoad,
    this.onChooseSource,
  });

  /// 软键盘压缩后的高度放不下画布时先收起图片条。
  static const double _filmstripMinHeight = 160;

  final DerivativeEditorSession session;
  final DerivativePreviewImages images;
  final List<DerivativeSource> sources;
  final ui.Image? logo;
  final WatermarkAutoDecision decision;
  final double aspectRatio;
  final WatermarkLayoutKind layoutKind;
  final FocusNode focusNode;
  final VoidCallback onRetryLoad;
  final VoidCallback? onChooseSource;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerLowest,
    child: LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: _buildCanvas(context),
            ),
          ),
          if (sources.length > 1)
            Visibility(
              visible: constraints.maxHeight >= _filmstripMinHeight,
              // 收起键盘后仍停在当前图片，不从头滚起
              maintainState: true,
              child: DerivativeEditorFilmstrip(
                sources: sources,
                state: session.state,
                onSelected: session.showImage,
              ),
            ),
        ],
      ),
    ),
  );

  Widget _buildCanvas(BuildContext context) {
    final l10n = context.l10n;
    final source = images.source;
    if (images.loadError != null) {
      final onChooseSource = this.onChooseSource;
      return _PreviewFailure(
        message: l10n.derivative_sourceLoadFailed,
        action: onChooseSource == null
            ? FilledButton.icon(
                onPressed: onRetryLoad,
                icon: const Icon(Icons.refresh),
                label: Text(l10n.common_retry),
              )
            : FilledButton.icon(
                onPressed: onChooseSource,
                icon: const Icon(Icons.image_search_outlined),
                label: Text(l10n.derivative_chooseOriginal),
              ),
      );
    }
    if (source == null) return const Center(child: _PreviewSpinner(size: 32));
    final processingError = images.processingError;
    if (processingError != null) {
      return _PreviewFailure(
        message: '${l10n.derivative_previewFailed}\n$processingError',
        action: FilledButton.icon(
          onPressed: images.retryProcessing,
          icon: const Icon(Icons.refresh),
          label: Text(l10n.common_retry),
        ),
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: DerivativeEditorCanvas(
            session: session,
            source: source,
            processed: images.processed,
            logo: logo,
            decision: decision,
            aspectRatio: aspectRatio,
            layoutKind: layoutKind,
            focusNode: focusNode,
          ),
        ),
        if (images.isProcessing)
          const Positioned(top: 8, right: 8, child: _ProcessingBadge()),
      ],
    );
  }
}

class _PreviewSpinner extends StatelessWidget {
  const _PreviewSpinner({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CircularProgressIndicator(
      strokeWidth: size < 24 ? 2 : 4,
      value: MediaQuery.disableAnimationsOf(context) ? 0.72 : null,
    ),
  );
}

class _ProcessingBadge extends StatelessWidget {
  const _ProcessingBadge();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(
        context,
      ).colorScheme.surfaceContainerHigh.withValues(alpha: 0.92),
      shape: BoxShape.circle,
    ),
    child: const Padding(
      padding: EdgeInsets.all(8),
      child: _PreviewSpinner(size: 18),
    ),
  );
}

class _PreviewFailure extends StatelessWidget {
  const _PreviewFailure({required this.message, required this.action});

  final String message;
  final Widget action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Icon(
              Icons.broken_image_outlined,
              size: 40,
              color: Theme.of(context).colorScheme.error,
            ),
            Text(message, textAlign: TextAlign.center),
            action,
          ],
        ),
      ),
    ),
  );
}
