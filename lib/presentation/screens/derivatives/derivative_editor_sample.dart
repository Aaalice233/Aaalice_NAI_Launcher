import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../../core/utils/picture_png_encoder.dart';

const _sampleSize = ui.Size(1200, 800);

/// 编辑默认样式用的示例图：有可打码的主体，也有明暗不同的背景供水印参照。
Future<Uint8List> buildDerivativeSampleImage({
  ui.Size size = _sampleSize,
}) async {
  final recorder = ui.PictureRecorder();
  _paintSample(ui.Canvas(recorder), size);
  return encodePictureAsPng(
    recorder.endRecording(),
    size.width.toInt(),
    size.height.toInt(),
  );
}

void _paintSample(ui.Canvas canvas, ui.Size size) {
  ui.Paint fill(int argb) => ui.Paint()..color = ui.Color(argb);
  canvas
    ..drawRect(
      ui.Offset.zero & size,
      ui.Paint()
        ..shader = ui.Gradient.linear(
          ui.Offset.zero,
          ui.Offset(size.width, size.height),
          const [
            ui.Color(0xFF1D2636),
            ui.Color(0xFF566C8D),
            ui.Color(0xFFC88E7A),
          ],
          const [0, 0.52, 1],
        ),
    )
    ..drawCircle(const ui.Offset(390, 340), 150, fill(0xFFE9C7A9))
    ..drawCircle(const ui.Offset(345, 315), 18, fill(0xFF2D3441))
    ..drawCircle(const ui.Offset(435, 315), 18, fill(0xFF2D3441))
    ..drawRRect(
      ui.RRect.fromRectAndRadius(
        const ui.Rect.fromLTWH(655, 205, 350, 220),
        const ui.Radius.circular(30),
      ),
      fill(0x44FFFFFF),
    );
}
