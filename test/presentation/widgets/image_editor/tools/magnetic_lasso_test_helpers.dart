import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/editor_state.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/tools/selection/magnetic_lasso_edges.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/tools/selection/magnetic_lasso_selection_tool.dart';

/// 测试画面里黑色方块的范围，边缘在它的四条边上
const lassoSquare = Rect.fromLTRB(26, 26, 94, 94);

/// 120×120 的画布，工具用 [build] 计算边缘
(EditorState, MagneticLassoSelectionTool) createLassoTool(
  MagneticLassoEdgeBuilder build,
) {
  final state = EditorState()..initNewCanvas(const Size(120, 120));
  final tool = MagneticLassoSelectionTool(buildEdgeMap: build);
  state.setTool(tool);
  addTearDown(state.dispose);
  addTearDown(tool.dispose);
  return (state, tool);
}

/// 白底上画一个黑色方块
void paintLassoSquare(EditorState state) {
  final recorder = ui.PictureRecorder();
  Canvas(recorder)
    ..drawColor(Colors.white, BlendMode.src)
    ..drawRect(lassoSquare, Paint()..color = Colors.black);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(120, 120);
  picture.dispose();
  state.layerManager.replaceLayerBaseImageSync(
    state.layerManager.activeLayer!.id,
    image,
    null,
  );
}

/// 等边缘图备好并接到路径上；引擎读回像素要多少轮事件循环并不固定，不能按次数等
Future<void> lassoEdgesReady(MagneticLassoSelectionTool tool) async {
  do {
    await pumpEventQueue();
  } while (tool.isPreparingEdges);
}

void lassoTap(
  EditorState state,
  Offset at, {
  PointerDeviceKind kind = PointerDeviceKind.mouse,
}) => lassoDrag(state, [at], kind: kind);

/// 沿 [points] 按下、移动、抬起，坐标为画布坐标
void lassoDrag(
  EditorState state,
  List<Offset> points, {
  PointerDeviceKind kind = PointerDeviceKind.touch,
}) {
  final tool = state.currentTool!;
  tool.onPointerDown(
    PointerDownEvent(position: points.first, kind: kind),
    state,
  );
  for (final point in points.skip(1)) {
    tool.onPointerMove(PointerMoveEvent(position: point, kind: kind), state);
  }
  tool.onPointerUp(PointerUpEvent(position: points.last, kind: kind), state);
}

void lassoHover(EditorState state, Offset at) =>
    state.currentTool!.onPointerHover(
      PointerHoverEvent(position: at, kind: PointerDeviceKind.mouse),
      state,
    );

/// 从 [from] 到 [to] 每 6 像素一个点
List<Offset> lassoSteps(Offset from, Offset to) {
  final count = ((to - from).distance / 6).ceil();
  return [for (var i = 0; i <= count; i++) Offset.lerp(from, to, i / count)!];
}

double pathLength(Path path) =>
    path.computeMetrics().fold(0, (sum, metric) => sum + metric.length);
