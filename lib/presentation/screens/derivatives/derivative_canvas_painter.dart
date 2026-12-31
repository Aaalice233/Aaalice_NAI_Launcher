import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../core/mosaic/mosaic_scene.dart';
import '../../../core/watermark/watermark_scene.dart';
import '../../../data/models/mosaic/mosaic_settings.dart';
import '../../themes/core/legible_color.dart';
import 'derivative_editor_state.dart';
import 'mosaic_canvas_gestures.dart';

/// 预览画布：与导出相同的图层次序，再叠加当前工具的辅助线。
class DerivativeCanvasPainter extends CustomPainter {
  DerivativeCanvasPainter({
    required this.source,
    required this.processed,
    required this.logo,
    required this.state,
    required this.decision,
    required this.tool,
    required this.layer,
    required this.gestures,
    required this.imageRect,
    required this.selectionColor,
    required this.backgroundColor,
  }) : super(repaint: gestures);

  final ui.Image source;
  final ui.Image? processed;
  final ui.Image? logo;
  final DerivativeEditorState state;
  final WatermarkAutoDecision decision;
  final DerivativeEditorTool tool;
  final WatermarkEditableLayer layer;
  final MosaicCanvasGestures gestures;
  final Rect imageRect;
  final Color selectionColor;
  final Color backgroundColor;

  MosaicSettings get _mosaic => state.mosaic;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = backgroundColor);
    // 打码会擦掉原图，单独成层才不会连背景一起擦穿
    if (state.redactsCurrent) canvas.saveLayer(imageRect, Paint());
    canvas.drawImageRect(
      source,
      Rect.fromLTWH(0, 0, source.width.toDouble(), source.height.toDouble()),
      imageRect,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final canvasSize = imageRect.size;
    if (state.redactsCurrent) {
      canvas.translate(imageRect.left, imageRect.top);
      MosaicScene.paint(
        canvas: canvas,
        canvasSize: canvasSize,
        settings: _mosaic,
        regions: state.regions,
        processed: processed,
      );
      canvas.restore();
    }
    canvas
      ..save()
      ..clipRect(imageRect)
      ..translate(imageRect.left, imageRect.top);
    final watermark = state.showsWatermark
        ? WatermarkScene.paint(
            canvas: canvas,
            canvasSize: canvasSize,
            settings: state.watermark,
            logo: logo,
            decision: decision,
          )
        : null;
    switch (tool) {
      case DerivativeEditorTool.mosaic:
        _paintMosaicGuides(canvas, canvasSize);
      case DerivativeEditorTool.watermark:
        _paintWatermarkGuide(canvas, watermark);
    }
    canvas.restore();
  }

  void _paintWatermarkGuide(Canvas canvas, WatermarkSceneResult? result) {
    final bounds = result?.boundsFor(switch (layer) {
      WatermarkEditableLayer.text => WatermarkLayerKind.text,
      WatermarkEditableLayer.logo => WatermarkLayerKind.logo,
    });
    if (bounds == null) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds.inflate(4), const Radius.circular(4)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = selectionColor,
    );
  }

  void _paintMosaicGuides(Canvas canvas, Size size) {
    for (final (index, region) in state.regions.indexed) {
      _paintRegionGuide(canvas, size, region, index + 1);
    }
    final draftRect = gestures.draftRect;
    if (draftRect != null) _paintDraftShape(canvas, size, draftRect);
    if (gestures.draftPoints.isNotEmpty) {
      _paintBrushDraft(canvas, size, gestures.draftPoints);
    }
  }

  static Rect _scaled(Rect normalized, Size size) => Rect.fromLTWH(
    normalized.left * size.width,
    normalized.top * size.height,
    normalized.width * size.width,
    normalized.height * size.height,
  );

  static Path _strokePath(List<MosaicPoint> points, Size size) {
    final path = Path()
      ..moveTo(points.first.x * size.width, points.first.y * size.height);
    for (final point in points.skip(1)) {
      path.lineTo(point.x * size.width, point.y * size.height);
    }
    return path;
  }

  void _paintRegionGuide(
    Canvas canvas,
    Size size,
    MosaicRegion region,
    int number,
  ) {
    final selected = region.id == state.selectedRegionId;
    final guideColor = selected
        ? selectionColor
        : region.enabled
        ? Colors.white.withValues(alpha: 0.78)
        : Colors.grey.withValues(alpha: 0.78);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = selected ? 2.4 : 1.3
      ..color = guideColor;
    final rect = _scaled(
      Rect.fromLTWH(region.left, region.top, region.width, region.height),
      size,
    );
    final isStroke =
        region.shape == MosaicShape.brush && region.points.isNotEmpty;
    switch (region.shape) {
      case MosaicShape.brush:
        if (isStroke) {
          canvas.drawPath(
            _strokePath(region.points, size),
            paint
              ..strokeWidth = selected ? 3.2 : 2
              ..strokeCap = StrokeCap.round
              ..strokeJoin = StrokeJoin.round,
          );
        }
      case MosaicShape.ellipse:
        canvas.drawOval(rect, paint);
      case MosaicShape.roundedRectangle:
        canvas.drawRRect(
          _rounded(rect, isFullImage: region.coversFullImage),
          paint,
        );
    }
    if (selected && !region.locked && region.shape != MosaicShape.brush) {
      _paintHandles(canvas, rect);
    }
    if (_mosaic.showRegionLabels) {
      _paintLabel(
        canvas,
        isStroke
            ? Offset(
                region.points.first.x * size.width,
                region.points.first.y * size.height,
              )
            : rect.topLeft,
        region.locked ? '$number L' : '$number',
        guideColor,
      );
    }
  }

  RRect _rounded(Rect rect, {bool isFullImage = false}) =>
      RRect.fromRectAndRadius(
        rect,
        Radius.circular(
          isFullImage
              ? 0
              : math.min(rect.width, rect.height) * _mosaic.cornerRadiusRatio,
        ),
      );

  void _paintHandles(Canvas canvas, Rect rect) {
    final fill = Paint()..color = selectionColor;
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Colors.white;
    for (final corner in [
      rect.topLeft,
      rect.topRight,
      rect.bottomLeft,
      rect.bottomRight,
    ]) {
      canvas
        ..drawCircle(corner, 5, fill)
        ..drawCircle(corner, 5, outline);
    }
  }

  void _paintLabel(Canvas canvas, Offset anchor, String text, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          // 底色随选中状态和主题变，深浅都有
          color: contrastRatio(Colors.white, color) >= minimumTextContrast
              ? Colors.white
              : Colors.black,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final rect = Rect.fromLTWH(
      anchor.dx + 4,
      anchor.dy + 4,
      painter.width + 10,
      painter.height + 6,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(5)),
      Paint()..color = color.withValues(alpha: 0.9),
    );
    painter
      ..paint(canvas, rect.topLeft + const Offset(5, 3))
      ..dispose();
  }

  void _paintDraftShape(Canvas canvas, Size size, Rect normalized) {
    final rect = _scaled(normalized, size);
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = selectionColor;
    if (_mosaic.defaultShape == MosaicShape.ellipse) {
      canvas.drawOval(rect, outline);
    } else {
      canvas.drawRRect(_rounded(rect), outline);
    }
    canvas.drawRect(
      rect,
      Paint()..color = selectionColor.withValues(alpha: 0.12),
    );
  }

  void _paintBrushDraft(Canvas canvas, Size size, List<MosaicPoint> points) {
    canvas.drawPath(
      _strokePath(points, size),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth =
            math.min(size.width, size.height) * _mosaic.brushSizeRatio
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = selectionColor.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(DerivativeCanvasPainter oldDelegate) =>
      oldDelegate.source != source ||
      oldDelegate.processed != processed ||
      oldDelegate.logo != logo ||
      oldDelegate.state != state ||
      oldDelegate.decision != decision ||
      oldDelegate.tool != tool ||
      oldDelegate.layer != layer ||
      oldDelegate.gestures != gestures ||
      oldDelegate.imageRect != imageRect ||
      oldDelegate.selectionColor != selectionColor ||
      oldDelegate.backgroundColor != backgroundColor;
}
