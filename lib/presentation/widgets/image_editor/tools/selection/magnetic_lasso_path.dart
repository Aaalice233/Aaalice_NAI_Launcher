import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../../core/utils/magnetic_lasso/edge_cost_map.dart';
import '../../../../../core/utils/magnetic_lasso/live_wire.dart';
import 'magnetic_lasso_settings.dart';

typedef LassoPixel = math.Point<int>;
typedef _Step = ({Offset point, bool anchored, bool snap});

/// 一条待闭合的磁性套索路径：已固定的轮廓，加上最后一个锚点到指针的预览段
class MagneticLassoPath {
  MagneticLassoPath(
    this.frame,
    this._startPoint, {
    required MagneticLassoSettings settings,
    required bool snapStart,
  }) : _settings = settings,
       _snapStart = snapStart {
    _restart();
  }

  /// 起笔时的取景框，边缘图与它逐像素对应
  final Rect frame;
  final Offset _startPoint;
  final bool _snapStart;
  MagneticLassoSettings _settings;

  /// 为空时边缘图还没备好，先用直线连接
  LiveWire? _wire;

  final _outline = <Offset>[];

  /// 锚点所在像素，以及固定到该锚点为止的轮廓顶点数
  final _anchors = <({LassoPixel pixel, int outlineEnd})>[];
  List<LassoPixel> _preview = const [];

  /// 边缘图备好之前的操作，备好后据此沿边缘重描
  final _steps = <_Step>[];

  int get anchorCount => _anchors.length;
  List<Offset> get anchorPoints => [
    for (final anchor in _anchors) _centerOf(anchor.pixel),
  ];
  LassoPixel get _first => _anchors.first.pixel;
  LassoPixel get _last => _anchors.last.pixel;

  void updateSettings(MagneticLassoSettings value) {
    final previous = _settings;
    _settings = value;
    final map = _wire?.map;
    if (map != null &&
        (value.contrast != previous.contrast ||
            value.searchRadius != previous.searchRadius)) {
      _connect(map);
      _seed();
    }
  }

  void attachEdges(EdgeCostMap map) {
    _connect(map);
    _restart();
    final steps = List.of(_steps);
    _steps.clear();
    for (final step in steps) {
      if (step.anchored) {
        addAnchor(step.point, snap: step.snap);
      } else {
        trace(step.point);
      }
    }
  }

  void addAnchor(Offset point, {required bool snap}) {
    _record(point, anchored: true, snap: snap);
    final target = _pixelFor(point, snap: snap);
    _fix(_route(target) ?? [_last, target]);
    _preview = const [];
  }

  void removeAnchor() {
    _anchors.removeLast();
    _outline.length = _anchors.last.outlineEnd;
    _seed();
    discardPreview();
    if (_steps.isEmpty) return;
    _steps.removeLast();
    discardPreview();
  }

  /// 退回到最后一个锚点，之后的移动也不再重描
  void discardPreview() {
    _preview = const [];
    _steps.length = _steps.lastIndexWhere((step) => step.anchored) + 1;
  }

  void trace(Offset point, {bool fixAnchors = true}) {
    _record(point, anchored: false, snap: true);
    final target = _pixelFor(point, snap: true);
    var segment = _route(target);
    if (_wire == null || !fixAnchors) {
      _preview = segment ?? [_last, target];
      return;
    }
    if (segment == null) {
      // 指针一步走出寻路范围：先固定已有的预览段，再从它的末端继续
      _fix(_preview);
      segment = _route(target);
    }
    if (segment == null || segment.length >= _settings.anchorInterval) {
      _fix(segment ?? [_last, target]);
      _preview = const [];
    } else {
      _preview = segment;
    }
  }

  /// 从起点到指针的折线
  Path openPath() => Path()
    ..addPolygon([
      ..._outline,
      for (final pixel in _preview.skip(1)) _centerOf(pixel),
    ], false);

  /// 闭合后的区域，面积太小时返回 null
  Path? closedPath() {
    final closing = _simplify(_route(_first) ?? [_last, _first]);
    final points = [
      ..._outline,
      for (var i = 1; i < closing.length - 1; i++) closing[i],
    ];
    if (points.length < 3) return null;
    final path = Path()..addPolygon(points, true);
    final bounds = path.getBounds();
    return bounds.width <= 2 || bounds.height <= 2 ? null : path;
  }

  void _connect(EdgeCostMap map) =>
      _wire = LiveWire(map, contrast: _settings.contrast);

  void _seed() =>
      _wire?.setSeed(_last.x, _last.y, radius: _settings.searchRadius);

  void _restart() {
    _outline.clear();
    _anchors.clear();
    _preview = const [];
    final pixel = _pixelFor(_startPoint, snap: _snapStart);
    _outline.add(_centerOf(pixel));
    _anchors.add((pixel: pixel, outlineEnd: _outline.length));
    _seed();
  }

  LassoPixel _pixelFor(Offset point, {required bool snap}) {
    final pixel = LassoPixel(
      (point.dx - frame.left).floor().clamp(0, frame.width.round() - 1),
      (point.dy - frame.top).floor().clamp(0, frame.height.round() - 1),
    );
    final wire = _wire;
    return !snap || wire == null
        ? pixel
        : wire.snap(pixel.x, pixel.y, width: _settings.width);
  }

  Offset _centerOf(LassoPixel pixel) =>
      frame.topLeft.translate(pixel.x + 0.5, pixel.y + 0.5);

  List<LassoPixel>? _route(LassoPixel target) =>
      _wire?.pathTo(target.x, target.y);

  void _fix(List<LassoPixel> segment) {
    if (segment.length < 2) return;
    _outline.addAll(_simplify(segment).skip(1));
    _anchors.add((pixel: segment.last, outlineEnd: _outline.length));
    _seed();
  }

  void _record(Offset point, {required bool anchored, required bool snap}) {
    if (_wire != null) return;
    final last = _steps.lastOrNull;
    // 悬停事件很密，相距不足 4 像素的移动不影响重描结果
    if (!anchored && last != null && (last.point - point).distance < 4) return;
    _steps.add((point: point, anchored: anchored, snap: snap));
  }

  /// Ramer–Douglas–Peucker 简化，保留两端
  List<Offset> _simplify(List<LassoPixel> pixels) {
    final points = [for (final pixel in pixels) _centerOf(pixel)];
    final last = points.length - 1;
    final keep = List.filled(points.length, false);
    keep[0] = keep[last] = true;
    final pending = [(0, last)];
    while (pending.isNotEmpty) {
      final (start, end) = pending.removeLast();
      var split = -1;
      var farthest = 0.75 * 0.75;
      for (var i = start + 1; i < end; i++) {
        final distance = _distanceSquared(
          points[i],
          points[start],
          points[end],
        );
        if (distance > farthest) {
          split = i;
          farthest = distance;
        }
      }
      if (split >= 0) {
        keep[split] = true;
        pending
          ..add((start, split))
          ..add((split, end));
      }
    }
    return [
      for (var i = 0; i < points.length; i++)
        if (keep[i]) points[i],
    ];
  }
}

double _distanceSquared(Offset point, Offset start, Offset end) {
  final delta = end - start;
  final relative = point - start;
  final length = delta.distanceSquared;
  if (length == 0) return relative.distanceSquared;
  final t = ((relative.dx * delta.dx + relative.dy * delta.dy) / length).clamp(
    0.0,
    1.0,
  );
  return (relative - delta * t).distanceSquared;
}
