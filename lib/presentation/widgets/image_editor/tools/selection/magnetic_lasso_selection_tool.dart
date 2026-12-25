import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../../core/utils/magnetic_lasso/edge_cost_map.dart';
import '../../core/editor_state.dart';
import '../../core/transform_geometry.dart';
import 'base_selection_tool.dart';
import 'magnetic_lasso_edges.dart';
import 'magnetic_lasso_options.dart';
import 'magnetic_lasso_path.dart';
import 'magnetic_lasso_settings.dart';

/// 磁性套索：沿图像边缘描出路径，闭合后成为普通选区
class MagneticLassoSelectionTool extends BaseSelectionTool {
  MagneticLassoSelectionTool({
    MagneticLassoEdgeBuilder buildEdgeMap = EdgeCostMap.buildAsync,
  }) : _edges = MagneticLassoEdges(buildEdgeMap);

  static const toolId = 'magnetic_lasso_selection';

  final MagneticLassoEdges _edges;
  final _anchorCount = ValueNotifier(0);

  /// 锚点数或边缘准备状态变化
  late final Listenable pathListenable = Listenable.merge([
    _anchorCount,
    _edges.preparing,
  ]);
  int get anchorCount => _anchorCount.value;
  bool get canClose => anchorCount >= 3;
  bool get isPreparingEdges => _edges.preparing.value;

  /// 按落下的先后排列，画布坐标
  List<Offset> get anchorPoints => _path?.anchorPoints ?? const [];

  var _settings = const MagneticLassoSettings();
  int get width => _settings.width;
  int get contrast => _settings.contrast;
  int get frequency => _settings.frequency;

  MagneticLassoPath? _path;

  /// 按下后先不落锚：点按在抬起时才算数，超出容差才算拖动描边
  _Press? _press;

  /// 拖动描边起笔前与起笔后的锚点数；为空表示没有在描边
  ({int before, int begun})? _stroke;
  _Press? _lastTap;
  Offset? _pointer;

  @override
  String get id => toolId;
  @override
  String get name => 'Magnetic Lasso';
  @override
  IconData get icon => Icons.polyline;
  @override
  LogicalKeyboardKey get shortcutKey => LogicalKeyboardKey.keyL;

  @override
  Widget buildToolOptions(BuildContext context, EditorState state) =>
      MagneticLassoOptions(tool: this, state: state);

  @override
  void onPointerDown(PointerDownEvent event, EditorState state) {
    if (_path == null) {
      if (beginOutlineDrag(state, event.localPosition)) return;
      if (state.frame.isEmpty) return;
      unawaited(_edges.load(state, state.frame));
    }
    _press = _Press.of(event, state.canvasController.scale);
  }

  @override
  void onPointerMove(PointerMoveEvent event, EditorState state) {
    final point = event.localPosition;
    if (updateOutlineDrag(state, point)) return;
    final press = _press;
    if (press == null) return;
    if (_stroke == null) {
      if (press.isTapAt(point)) return;
      _beginTrace(state, press);
    }
    _trace(state, point);
  }

  @override
  void onPointerHover(PointerHoverEvent event, EditorState state) =>
      _trace(state, event.localPosition);

  @override
  void onPointerUp(PointerUpEvent event, EditorState state) {
    if (endOutlineDrag(state)) return;
    final point = event.localPosition;
    final press = _press;
    if (press == null) return;
    if (_stroke == null) {
      if (press.isTapAt(point)) {
        _tap(state, press);
        return;
      }
      _beginTrace(state, press);
    }
    _resetGesture();
    _path!
      ..trace(point)
      ..addAnchor(point, snap: true);
    _publish(state);
  }

  void _tap(EditorState state, _Press press) {
    final path = _path;
    if (path != null && _closes(path, press)) {
      onConfirm(state);
      return;
    }
    _resetGesture();
    _lastTap = press;
    if (path == null) {
      _startPath(state, press);
    } else {
      path.addAnchor(press.point, snap: press.isImprecise);
    }
    _publish(state);
  }

  bool _closes(MagneticLassoPath path, _Press press) {
    if (canClose && press.reaches(path.anchorPoints.first)) return true;
    final last = _lastTap;
    if (last == null) return false;
    final elapsed = press.time - last.time;
    return elapsed >= Duration.zero &&
        elapsed <= const Duration(milliseconds: 350) &&
        press.isTapAt(last.point);
  }

  void _beginTrace(EditorState state, _Press press) {
    _lastTap = null;
    final path = _path;
    final before = path?.anchorCount ?? 0;
    if (path == null) {
      _startPath(state, press);
    } else if (!press.reaches(path.anchorPoints.last)) {
      path.addAnchor(press.point, snap: press.isImprecise);
    }
    _stroke = (before: before, begun: _path!.anchorCount);
  }

  void _startPath(EditorState state, _Press press) {
    final path = MagneticLassoPath(
      state.frame,
      press.point,
      settings: _settings,
      snapStart: press.isImprecise,
    );
    _path = path;
    unawaited(_attachEdges(state, path));
  }

  Future<void> _attachEdges(EditorState state, MagneticLassoPath path) async {
    final map =
        _edges.peek(state, path.frame) ?? await _edges.load(state, path.frame);
    // 读取失败时路径保持直线，仍可手动描完
    if (map == null || !identical(_path, path)) return;
    path.attachEdges(map);
    final pointer = _pointer;
    if (pointer != null) path.trace(pointer);
    _publish(state);
  }

  void _trace(EditorState state, Offset point, {bool fixAnchors = true}) {
    final path = _path;
    if (path == null) return;
    _pointer = point;
    path.trace(point, fixAnchors: fixAnchors);
    _publish(state);
  }

  void _publish(EditorState state) {
    final path = _path;
    _anchorCount.value = path?.anchorCount ?? 0;
    if (path == null) {
      state.clearPreview();
    } else {
      state.setPreviewPath(path.openPath());
    }
  }

  void updateOptions(
    EditorState state, {
    int? width,
    int? contrast,
    int? frequency,
  }) {
    _settings = _settings.copyWith(
      width: width,
      contrast: contrast,
      frequency: frequency,
    );
    _path?.updateSettings(_settings);
    final pointer = _pointer;
    if (pointer != null) _trace(state, pointer, fixAnchors: false);
  }

  @override
  bool onConfirm(EditorState state) {
    final path = _path;
    if (path == null) return false;
    final selection = path.closedPath();
    onSelectionCancel();
    if (selection == null) {
      state.clearPreview();
    } else {
      commitNewSelection(state, selection);
    }
    return true;
  }

  @override
  bool onDeleteKey(EditorState state) {
    final path = _path;
    if (path == null) return false;
    if (path.anchorCount == 1) return onEscape(state);
    _resetGesture();
    path.removeAnchor();
    _publish(state);
    return true;
  }

  @override
  bool onEscape(EditorState state) {
    if (_path == null) return false;
    onSelectionCancel();
    state.clearPreview();
    return true;
  }

  @override
  ValueListenable<int> get pendingSteps => _anchorCount;

  @override
  void onUndoStep(EditorState state) => onDeleteKey(state);

  @override
  void onPointerCancel(EditorState state) {
    final path = _path;
    final stroke = _stroke;
    if (path == null) {
      super.onPointerCancel(state);
      return;
    }
    _resetGesture();
    path.discardPreview();
    // 双指缩放的第一指常先滑出一小段：沿途还没固定锚点就撤回这次描边
    if (stroke != null &&
        stroke.begun > stroke.before &&
        path.anchorCount == stroke.begun) {
      if (stroke.before == 0) {
        _path = null;
      } else {
        path.removeAnchor();
      }
    }
    _publish(state);
  }

  @override
  void onSelectionCancel() {
    _path = null;
    _resetGesture();
    _anchorCount.value = 0;
  }

  void _resetGesture() {
    _press = null;
    _stroke = null;
    _lastTap = null;
    _pointer = null;
  }

  @override
  void dispose() {
    _path = null;
    _edges.dispose();
    _anchorCount.dispose();
    super.dispose();
  }
}

/// 一次按下的位置与容差；容差按屏幕像素给定，换算成画布单位
class _Press {
  const _Press._({
    required this.point,
    required this.time,
    required this.isImprecise,
    required double slop,
    required double reach,
  }) : _slop = slop,
       _reach = reach;

  factory _Press.of(PointerDownEvent event, double viewScale) {
    final precise =
        event.kind == PointerDeviceKind.mouse ||
        event.kind == PointerDeviceKind.trackpad;
    return _Press._(
      point: event.localPosition,
      time: event.timeStamp,
      isImprecise: !precise,
      slop: (precise ? 6 : kTouchSlop) / viewScale,
      reach:
          (precise ? 10 : TransformHandleMetrics.touch.hitRadius) / viewScale,
    );
  }

  final Offset point;
  final Duration time;

  /// 手指与触控笔看不清落点，锚点吸附到附近的边缘；鼠标点在哪就落在哪
  final bool isImprecise;
  final double _slop;
  final double _reach;

  bool isTapAt(Offset other) => (other - point).distance <= _slop;
  bool reaches(Offset anchor) => (anchor - point).distance <= _reach;
}
