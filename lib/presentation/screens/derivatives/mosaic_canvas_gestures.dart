import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../../../data/models/mosaic/mosaic_settings.dart';
import 'derivative_editor_session.dart';
import 'mosaic_region_geometry.dart';

/// 打码画布的指针状态机：分辨拖动是缩放、移动还是绘制，并保存未落笔的草稿形状。
class MosaicCanvasGestures extends ChangeNotifier {
  MosaicCanvasGestures(this._session);

  static const _minDraftExtent = 0.01;
  static const _minBrushStep = 0.002;

  final DerivativeEditorSession _session;
  MosaicResizeHandle? _handle;
  MosaicRegion? _origin;
  Offset? _start;
  Rect? _draftRect;
  List<MosaicPoint> _draftPoints = [];

  Rect? get draftRect => _draftRect;
  List<MosaicPoint> get draftPoints => _draftPoints;

  void tap(Offset position, Rect imageRect) {
    if (_hitHandle(position, imageRect) != null) return;
    _session.selectRegion(
      imageRect.contains(position)
          ? hitTestMosaicRegion(position, imageRect, _session.state.regions)?.id
          : null,
    );
  }

  /// [position] 是按下时的位置：识别出拖动时指针可能已经离开控制点或区域。
  void start(Offset position, Rect imageRect) {
    final point = normalizeMosaicPoint(position, imageRect);
    _handle = _hitHandle(position, imageRect);
    if (_handle != null) {
      _beginTransform(_session.state.selectedRegion!, point);
      return;
    }
    if (!imageRect.contains(position)) return;
    final hit = hitTestMosaicRegion(
      position,
      imageRect,
      _session.state.regions,
    );
    _session.selectRegion(hit?.id);
    if (hit != null) {
      if (!hit.locked) _beginTransform(hit, point);
      return;
    }
    _start = point;
    if (_session.state.mosaic.defaultShape == MosaicShape.brush) {
      _draftPoints = [MosaicPoint(point.dx, point.dy)];
    } else {
      _draftRect = point & Size.zero;
    }
    notifyListeners();
  }

  void update(Offset position, Rect imageRect) {
    final start = _start;
    if (start == null) return;
    final point = normalizeMosaicPoint(position, imageRect);
    if (_draftRect != null) {
      _draftRect = Rect.fromPoints(start, point);
      notifyListeners();
      return;
    }
    if (_draftPoints.isNotEmpty) {
      final last = _draftPoints.last;
      if ((point - Offset(last.x, last.y)).distance < _minBrushStep) return;
      _draftPoints.add(MosaicPoint(point.dx, point.dy));
      notifyListeners();
      return;
    }
    final origin = _origin;
    if (origin == null) return;
    final handle = _handle;
    final next = handle == null
        ? moveMosaicRegion(selected: origin, delta: point - start)
        : resizeMosaicRegion(origin, point, handle);
    if (next != null) {
      _session.updateRegion(next, step: DerivativeEditStep.drag);
    }
  }

  void end() {
    final rect = _draftRect;
    if (rect != null &&
        rect.width >= _minDraftExtent &&
        rect.height >= _minDraftExtent) {
      _session.addDrawnRegion(rect);
    } else if (_draftPoints.isNotEmpty) {
      _session.addDrawnRegion(
        boundsForMosaicBrush(
          _draftPoints,
          _session.state.mosaic.brushSizeRatio,
        ),
        points: _draftPoints,
      );
    }
    cancel();
  }

  void cancel() {
    final hadDraft = _draftRect != null || _draftPoints.isNotEmpty;
    _handle = null;
    _origin = null;
    _start = null;
    _draftRect = null;
    // 画完的笔画已交给会话，草稿换新列表而不是清空
    _draftPoints = [];
    if (hadDraft) notifyListeners();
  }

  void _beginTransform(MosaicRegion region, Offset point) {
    _origin = region;
    _start = point;
    _session.beginDrag();
  }

  MosaicResizeHandle? _hitHandle(Offset position, Rect imageRect) {
    final selected = _session.state.selectedRegion;
    if (selected == null ||
        selected.locked ||
        selected.shape == MosaicShape.brush) {
      return null;
    }
    return hitTestMosaicHandle(position, imageRect, selected);
  }
}
