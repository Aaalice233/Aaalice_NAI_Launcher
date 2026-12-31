import 'package:flutter/material.dart';

import '../core/editor_state.dart';
import '../tools/selection/magnetic_lasso_selection_tool.dart';

/// 磁性套索的锚点，按屏幕像素定尺寸，缩放视图时大小不变；起点画成圆，点回它即可闭合
class MagneticLassoAnchorPainter extends CustomPainter {
  MagneticLassoAnchorPainter({required this.state, required this.tool})
    : super(
        repaint: Listenable.merge([state.renderNotifier, state.frameNotifier]),
      );

  final EditorState state;
  final MagneticLassoSelectionTool tool;

  static const double _side = 7;
  static const double _startRadius = 5;

  // 白底黑边，深浅图像上都可辨
  static final Paint _fill = Paint()..color = Colors.white;
  static final Paint _border = Paint()
    ..color = Colors.black
    ..strokeWidth = 1
    ..style = PaintingStyle.stroke;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (index, anchor) in tool.anchorPoints.indexed) {
      final center = state.canvasController.canvasToScreen(
        anchor,
        frame: state.frame,
      );
      for (final paint in [_fill, _border]) {
        if (index == 0) {
          canvas.drawCircle(center, _startRadius, paint);
        } else {
          canvas.drawRect(
            Rect.fromCenter(center: center, width: _side, height: _side),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(MagneticLassoAnchorPainter oldDelegate) =>
      oldDelegate.state != state || oldDelegate.tool != tool;
}
