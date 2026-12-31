import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/canvas/editor_canvas.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/canvas/layer_painter.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/editor_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('zooming out keeps the outline one pixel wide on screen', (
    tester,
  ) async {
    final state = EditorState()..initNewCanvas(const Size(1000, 1000));
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(home: EditorCanvas(state: state)),
      ),
    );
    state.setSelection(Path()..addRect(const Rect.fromLTWH(100, 100, 400, 80)));
    final overlay = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is SelectionPainter,
    );
    for (final (scale, width) in [(1.0, 1.0), (4.0, 1.0), (0.25, 4.0)]) {
      state.canvasController.setScale(scale);
      await tester.pump();
      expect(
        overlay,
        paints
          ..path(color: Colors.white, strokeWidth: width)
          ..path(color: Colors.black, strokeWidth: width),
        reason: '$scale',
      );
      // 960 像素的周长：每 16 个线宽画一段虚线
      expect(
        overlay,
        paintsExactlyCountTimes(#drawPath, 1 + 960 ~/ (16 * width)),
        reason: '$scale',
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
