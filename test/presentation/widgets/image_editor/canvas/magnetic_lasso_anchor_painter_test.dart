import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/magnetic_lasso/edge_cost_map.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/canvas/editor_canvas.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/canvas/magnetic_lasso_anchor_painter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tools/magnetic_lasso_test_helpers.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('anchors stay on the path at a fixed size on screen', (
    tester,
  ) async {
    final (state, tool) = createLassoTool(EdgeCostMap.build);
    await tester.pumpWidget(MaterialApp(home: EditorCanvas(state: state)));
    final overlay = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.painter is MagneticLassoAnchorPainter,
    );
    expect(overlay, paintsNothing);

    lassoTap(state, const Offset(20, 20));
    lassoTap(state, const Offset(80, 20));
    expect(tool.anchorCount, 2);
    final view = state.canvasController;
    for (final change in [
      () {},
      () => view.setScale(4),
      () => view
        ..rotateRight(degrees: 30)
        ..toggleMirrorHorizontal(),
    ]) {
      change();
      await tester.pump();
      final [start, next] = [
        for (final anchor in tool.anchorPoints)
          view.canvasToScreen(anchor, frame: state.frame),
      ];
      expect(
        overlay,
        paints
          ..circle(x: start.dx, y: start.dy, radius: 5, color: Colors.white)
          ..circle(x: start.dx, y: start.dy, radius: 5, color: Colors.black)
          ..rect(rect: Rect.fromCenter(center: next, width: 7, height: 7)),
      );
    }

    tool.onEscape(state);
    await tester.pump();
    expect(overlay, paintsNothing);
    state.setToolById('brush');
    await tester.pump();
    expect(overlay, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
