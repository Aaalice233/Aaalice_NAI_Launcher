import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../data/models/mosaic/mosaic_settings.dart';

bool mosaicProcessedStyleChanged(MosaicSettings a, MosaicSettings b) =>
    a.effect != b.effect ||
    a.pixelSizeRatio != b.pixelSizeRatio ||
    a.blurSigmaRatio != b.blurSigmaRatio;

MosaicRegion createCenteredMosaicRegion({
  required String id,
  required MosaicSettings settings,
  MosaicShape? shape,
}) {
  final resolvedShape =
      shape ??
      (settings.defaultShape == MosaicShape.brush
          ? MosaicShape.roundedRectangle
          : settings.defaultShape);
  return MosaicRegion(
    id: id,
    left: 0.33,
    top: 0.39,
    width: 0.34,
    height: 0.18,
    shape: resolvedShape,
    brushSizeRatio: settings.brushSizeRatio,
  );
}

MosaicRegion createCenteredBrushMosaicRegion({
  required String id,
  required double brushSizeRatio,
}) {
  final points = <MosaicPoint>[
    const MosaicPoint(0.40, 0.50),
    const MosaicPoint(0.45, 0.48),
    const MosaicPoint(0.50, 0.52),
    const MosaicPoint(0.55, 0.48),
    const MosaicPoint(0.60, 0.50),
  ];
  final bounds = boundsForMosaicBrush(points, brushSizeRatio);
  return MosaicRegion(
    id: id,
    left: bounds.left,
    top: bounds.top,
    width: bounds.width,
    height: bounds.height,
    shape: MosaicShape.brush,
    points: points,
    brushSizeRatio: brushSizeRatio,
  );
}

MosaicRegion createFullImageMosaicRegion({
  required String id,
  required double brushSizeRatio,
}) {
  return MosaicRegion(
    id: id,
    left: 0,
    top: 0,
    width: 1,
    height: 1,
    shape: MosaicShape.roundedRectangle,
    brushSizeRatio: brushSizeRatio,
  );
}

MosaicRegion duplicateMosaicRegion({
  required MosaicRegion selected,
  required String id,
}) {
  if (selected.shape == MosaicShape.brush) {
    final points = <MosaicPoint>[
      for (final point in selected.points) point.translated(0.025, 0.025),
    ];
    final bounds = boundsForMosaicBrush(points, selected.brushSizeRatio);
    return selected.copyWith(
      id: id,
      left: bounds.left,
      top: bounds.top,
      width: bounds.width,
      height: bounds.height,
      points: points,
      locked: false,
    );
  }
  return selected.copyWith(
    id: id,
    left: (selected.left + 0.025).clamp(0.0, 1.0 - selected.width).toDouble(),
    top: (selected.top + 0.025).clamp(0.0, 1.0 - selected.height).toDouble(),
    locked: false,
  );
}

MosaicRegion changeMosaicRegionShape({
  required MosaicRegion selected,
  required MosaicShape shape,
  required double defaultBrushSizeRatio,
}) {
  var next = selected.copyWith(shape: shape);
  if (shape == MosaicShape.brush && selected.points.isEmpty) {
    final centerY = selected.top + selected.height / 2;
    final points = <MosaicPoint>[
      MosaicPoint(selected.left + selected.width * 0.15, centerY),
      MosaicPoint(selected.left + selected.width * 0.5, centerY),
      MosaicPoint(selected.left + selected.width * 0.85, centerY),
    ];
    final bounds = boundsForMosaicBrush(points, defaultBrushSizeRatio);
    next = next.copyWith(
      left: bounds.left,
      top: bounds.top,
      width: bounds.width,
      height: bounds.height,
      points: points,
      brushSizeRatio: defaultBrushSizeRatio,
    );
  }
  return next;
}

MosaicRegion resizeMosaicBrushRegion({
  required MosaicRegion selected,
  required double brushSizeRatio,
}) {
  final bounds = boundsForMosaicBrush(selected.points, brushSizeRatio);
  return selected.copyWith(
    left: bounds.left,
    top: bounds.top,
    width: bounds.width,
    height: bounds.height,
    brushSizeRatio: brushSizeRatio,
  );
}

MosaicRegion? moveMosaicRegion({
  required MosaicRegion selected,
  required Offset delta,
}) {
  if (selected.shape == MosaicShape.brush) {
    if (selected.points.isEmpty) return null;
    var minX = selected.points.first.x;
    var maxX = selected.points.first.x;
    var minY = selected.points.first.y;
    var maxY = selected.points.first.y;
    for (final point in selected.points.skip(1)) {
      minX = math.min(minX, point.x);
      maxX = math.max(maxX, point.x);
      minY = math.min(minY, point.y);
      maxY = math.max(maxY, point.y);
    }
    final dx = delta.dx.clamp(-minX, 1 - maxX).toDouble();
    final dy = delta.dy.clamp(-minY, 1 - maxY).toDouble();
    final points = <MosaicPoint>[
      for (final point in selected.points)
        MosaicPoint(point.x + dx, point.y + dy),
    ];
    final bounds = boundsForMosaicBrush(points, selected.brushSizeRatio);
    return selected.copyWith(
      left: bounds.left,
      top: bounds.top,
      width: bounds.width,
      height: bounds.height,
      points: points,
    );
  }
  return selected.copyWith(
    left: (selected.left + delta.dx)
        .clamp(0.0, 1.0 - selected.width)
        .toDouble(),
    top: (selected.top + delta.dy).clamp(0.0, 1.0 - selected.height).toDouble(),
  );
}

Rect boundsForMosaicBrush(List<MosaicPoint> points, double sizeRatio) {
  if (points.isEmpty) return Rect.zero;
  var left = points.first.x;
  var top = points.first.y;
  var right = points.first.x;
  var bottom = points.first.y;
  for (final point in points.skip(1)) {
    left = math.min(left, point.x);
    top = math.min(top, point.y);
    right = math.max(right, point.x);
    bottom = math.max(bottom, point.y);
  }
  final radius = sizeRatio / 2;
  return Rect.fromLTRB(
    (left - radius).clamp(0.0, 1.0).toDouble(),
    (top - radius).clamp(0.0, 1.0).toDouble(),
    (right + radius).clamp(0.0, 1.0).toDouble(),
    (bottom + radius).clamp(0.0, 1.0).toDouble(),
  );
}

String mosaicPercentText(double value) =>
    '${(value * 100).toStringAsFixed(0)}%';

enum MosaicResizeHandle {
  topLeft,
  topRight,
  bottomLeft,
  bottomRight;

  bool get movesLeft => this == topLeft || this == bottomLeft;
  bool get movesTop => this == topLeft || this == topRight;
}

/// 画布坐标换算成图片上的 0–1 坐标，越界时贴边。
Offset normalizeMosaicPoint(Offset point, Rect imageRect) => Offset(
  ((point.dx - imageRect.left) / imageRect.width).clamp(0.0, 1.0),
  ((point.dy - imageRect.top) / imageRect.height).clamp(0.0, 1.0),
);

Rect _displayedRect(MosaicRegion region, Rect imageRect) => Rect.fromLTWH(
  imageRect.left + region.left * imageRect.width,
  imageRect.top + region.top * imageRect.height,
  region.width * imageRect.width,
  region.height * imageRect.height,
);

MosaicResizeHandle? hitTestMosaicHandle(
  Offset position,
  Rect imageRect,
  MosaicRegion region,
) {
  const radius = 14.0;
  final rect = _displayedRect(region, imageRect);
  for (final (handle, corner) in [
    (MosaicResizeHandle.topLeft, rect.topLeft),
    (MosaicResizeHandle.topRight, rect.topRight),
    (MosaicResizeHandle.bottomLeft, rect.bottomLeft),
    (MosaicResizeHandle.bottomRight, rect.bottomRight),
  ]) {
    if ((position - corner).distance <= radius) return handle;
  }
  return null;
}

/// 后添加的区域画在上面，命中时也优先。
MosaicRegion? hitTestMosaicRegion(
  Offset position,
  Rect imageRect,
  List<MosaicRegion> regions,
) {
  for (final region in regions.reversed) {
    final hit = switch (region.shape) {
      MosaicShape.roundedRectangle => _displayedRect(
        region,
        imageRect,
      ).contains(position),
      MosaicShape.ellipse => _hitsEllipse(
        position,
        _displayedRect(region, imageRect),
      ),
      MosaicShape.brush => _hitsBrush(position, imageRect, region),
    };
    if (hit) return region;
  }
  return null;
}

bool _hitsEllipse(Offset position, Rect rect) {
  if (rect.isEmpty) return false;
  final dx = (position.dx - rect.center.dx) / (rect.width / 2);
  final dy = (position.dy - rect.center.dy) / (rect.height / 2);
  return dx * dx + dy * dy <= 1;
}

bool _hitsBrush(Offset position, Rect imageRect, MosaicRegion region) {
  const slop = 8.0;
  final radius =
      math.min(imageRect.width, imageRect.height) * region.brushSizeRatio / 2 +
      slop;
  return region.points.any(
    (point) =>
        (Offset(
                  imageRect.left + point.x * imageRect.width,
                  imageRect.top + point.y * imageRect.height,
                ) -
                position)
            .distance <=
        radius,
  );
}

/// 被拖的角跟随 [point]，对角不动；宽高不小于最小可用尺寸。
MosaicRegion resizeMosaicRegion(
  MosaicRegion region,
  Offset point,
  MosaicResizeHandle handle,
) {
  const minimum = 0.015;
  final right = region.left + region.width;
  final bottom = region.top + region.height;
  final (left, width) = _resizeSpan(
    fixed: handle.movesLeft ? right : region.left,
    moving: point.dx,
    fixedIsEnd: handle.movesLeft,
    minimum: minimum,
  );
  final (top, height) = _resizeSpan(
    fixed: handle.movesTop ? bottom : region.top,
    moving: point.dy,
    fixedIsEnd: handle.movesTop,
    minimum: minimum,
  );
  return region.copyWith(left: left, top: top, width: width, height: height);
}

(double start, double extent) _resizeSpan({
  required double fixed,
  required double moving,
  required bool fixedIsEnd,
  required double minimum,
}) {
  var start = fixedIsEnd ? math.min(moving, fixed - minimum) : fixed;
  var end = fixedIsEnd ? fixed : math.max(moving, fixed + minimum);
  start = start.clamp(0.0, 1.0);
  end = end.clamp(0.0, 1.0);
  // 固定边本身贴着画面边缘时，向另一侧让出最小尺寸
  if (end - start < minimum) {
    if (start + minimum <= 1) {
      end = start + minimum;
    } else {
      start = end - minimum;
    }
  }
  return (start, end - start);
}
