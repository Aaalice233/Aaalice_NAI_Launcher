import 'dart:math' as math;
import 'dart:ui' as ui;

import '../../data/models/mosaic/mosaic_settings.dart';

/// Paints the redaction layer; the editor preview, the watermark analysis and
/// the full-resolution export share these operations.
class MosaicScene {
  const MosaicScene._();

  /// Without a usable region the layer is absent, even with an inverted mask.
  static bool covers(List<MosaicRegion> regions) =>
      regions.any((region) => region.isUsable);

  /// Builds the processed image displayed below the editable mask.
  ///
  /// Pixelation intentionally returns a small image. The caller must scale it
  /// with [ui.FilterQuality.none] so the blocks stay crisp.
  static Future<ui.Image?> buildProcessedImage(
    ui.Image source,
    MosaicSettings settings,
  ) async {
    if (settings.effect == MosaicEffect.solid) return null;

    if (settings.effect == MosaicEffect.pixelate) {
      final shortEdge = math.min(source.width, source.height).toDouble();
      final blockPixels = math.max(2.0, shortEdge * settings.pixelSizeRatio);
      final targetWidth = math.max(1, (source.width / blockPixels).round());
      final targetHeight = math.max(1, (source.height / blockPixels).round());
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawImageRect(
        source,
        ui.Rect.fromLTWH(
          0,
          0,
          source.width.toDouble(),
          source.height.toDouble(),
        ),
        ui.Rect.fromLTWH(0, 0, targetWidth.toDouble(), targetHeight.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.low,
      );
      final picture = recorder.endRecording();
      try {
        return await picture.toImage(targetWidth, targetHeight);
      } finally {
        picture.dispose();
      }
    }

    final sigma = math.max(
      0.5,
      math.min(source.width, source.height) * settings.blurSigmaRatio,
    );
    final bounds = ui.Rect.fromLTWH(
      0,
      0,
      source.width.toDouble(),
      source.height.toDouble(),
    );
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.saveLayer(
      bounds,
      ui.Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: sigma,
          sigmaY: sigma,
          tileMode: ui.TileMode.clamp,
        ),
    );
    canvas.drawImage(source, ui.Offset.zero, ui.Paint());
    canvas.restore();
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(source.width, source.height);
    } finally {
      picture.dispose();
    }
  }

  static ui.Path buildMaskPath({
    required ui.Size size,
    required MosaicSettings settings,
    required List<MosaicRegion> regions,
  }) {
    final selected = ui.Path();
    for (final rawRegion in regions) {
      final region = rawRegion.normalized();
      if (!region.isUsable) continue;
      selected.addPath(
        _regionPath(size: size, settings: settings, region: region),
        ui.Offset.zero,
      );
    }
    if (!settings.invertMask) return selected;
    final whole = ui.Path()..addRect(ui.Offset.zero & size);
    // An even-odd fallback would redact intersections of overlapping exclusions.
    // A failed mask operation must fail the export instead of changing coverage.
    return ui.Path.combine(ui.PathOperation.difference, whole, selected);
  }

  static ui.Path _regionPath({
    required ui.Size size,
    required MosaicSettings settings,
    required MosaicRegion region,
  }) {
    final path = ui.Path();
    if (region.shape == MosaicShape.roundedRectangle) {
      final rect = ui.Rect.fromLTWH(
        region.left * size.width,
        region.top * size.height,
        region.width * size.width,
        region.height * size.height,
      );
      // Full-image coverage must not expose the corners at any style setting.
      final radius = region.coversFullImage
          ? 0.0
          : math.min(rect.width, rect.height) * settings.cornerRadiusRatio;
      path.addRRect(
        ui.RRect.fromRectAndRadius(rect, ui.Radius.circular(radius)),
      );
      return path;
    }
    if (region.shape == MosaicShape.ellipse) {
      path.addOval(
        ui.Rect.fromLTWH(
          region.left * size.width,
          region.top * size.height,
          region.width * size.width,
          region.height * size.height,
        ),
      );
      return path;
    }

    if (region.points.isEmpty) return path;
    // Keep coverage proportional even when the on-screen canvas is very small.
    final radius =
        math.min(size.width, size.height) * region.brushSizeRatio / 2;
    ui.Offset toOffset(MosaicPoint point) =>
        ui.Offset(point.x * size.width, point.y * size.height);
    var previous = toOffset(region.points.first);
    path.addOval(ui.Rect.fromCircle(center: previous, radius: radius));
    for (var i = 1; i < region.points.length; i++) {
      final current = toOffset(region.points[i]);
      final distance = (current - previous).distance;
      final steps = math.max(1, (distance / (radius * 0.55)).ceil());
      for (var step = 1; step <= steps; step++) {
        final t = step / steps;
        final point = ui.Offset(
          previous.dx + (current.dx - previous.dx) * t,
          previous.dy + (current.dy - previous.dy) * t,
        );
        path.addOval(ui.Rect.fromCircle(center: point, radius: radius));
      }
      previous = current;
    }
    return path;
  }

  /// 会先擦掉画布上的原图再盖上打码结果；底下还有别的内容时，调用方要把原图和打码放进同一层。
  static void paint({
    required ui.Canvas canvas,
    required ui.Size canvasSize,
    required MosaicSettings settings,
    required List<MosaicRegion> regions,
    required ui.Image? processed,
  }) {
    if (!covers(regions)) return;
    final bounds = ui.Offset.zero & canvasSize;
    final alpha = (settings.opacity * 255).round().clamp(0, 255);
    canvas
      ..save()
      ..clipPath(
        buildMaskPath(size: canvasSize, settings: settings, regions: regions),
        doAntiAlias: true,
      );
    if (settings.effect == MosaicEffect.solid) {
      canvas.drawRect(
        bounds,
        ui.Paint()..color = ui.Color(settings.fillColorArgb).withAlpha(alpha),
      );
    } else if (processed != null) {
      // 透明底上的小块内容处理后会变淡，直接叠上去遮不住下面清晰的原图
      canvas
        ..drawRect(
          bounds,
          ui.Paint()
            ..blendMode = ui.BlendMode.dstOut
            ..color = ui.Color.fromARGB(alpha, 0, 0, 0),
        )
        ..drawImageRect(
          processed,
          ui.Rect.fromLTWH(
            0,
            0,
            processed.width.toDouble(),
            processed.height.toDouble(),
          ),
          bounds,
          ui.Paint()
            ..blendMode = ui.BlendMode.plus
            ..color = ui.Color.fromARGB(alpha, 255, 255, 255)
            ..filterQuality = settings.effect == MosaicEffect.pixelate
                ? ui.FilterQuality.none
                : ui.FilterQuality.medium,
        );
    }
    canvas.restore();
  }

  /// Returns a new image of the same size; the caller owns both images.
  static Future<ui.Image> flatten(
    ui.Image source,
    MosaicSettings settings,
    List<MosaicRegion> regions,
  ) async {
    final processed = await buildProcessedImage(source, settings);
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawImage(source, ui.Offset.zero, ui.Paint());
    paint(
      canvas: canvas,
      canvasSize: ui.Size(source.width.toDouble(), source.height.toDouble()),
      settings: settings,
      regions: regions,
      processed: processed,
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(source.width, source.height);
    } finally {
      picture.dispose();
      processed?.dispose();
    }
  }
}
