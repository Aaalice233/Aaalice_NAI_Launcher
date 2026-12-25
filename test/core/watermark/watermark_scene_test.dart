import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/watermark/watermark_scene.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('extreme aspect ratios keep every resolved layer on canvas', () async {
    final logoBytes = await _logoPng();
    final codec = await ui.instantiateImageCodec(logoBytes);
    final logo = (await codec.getNextFrame()).image;
    addTearDown(() {
      logo.dispose();
      codec.dispose();
    });
    const settings = WatermarkSettings(
      textStyle: WatermarkTextStyle(
        text: 'A very long watermark 书法签名 that still must fit',
      ),
      logoStyle: WatermarkLogoStyle(enabled: true),
      composition: WatermarkComposition(
        arrangement: WatermarkLayerArrangement.horizontal,
      ),
    );

    for (final size in const [Size(24, 1000), Size(1000, 24), Size(32, 32)]) {
      final recorder = ui.PictureRecorder();
      final result = WatermarkScene.paint(
        canvas: Canvas(recorder),
        canvasSize: size,
        settings: settings,
        logo: logo,
      );
      recorder.endRecording().dispose();
      expect(result.layers, hasLength(2));
      for (final layer in result.layers) {
        expect(layer.bounds.left, greaterThanOrEqualTo(-0.01));
        expect(layer.bounds.top, greaterThanOrEqualTo(-0.01));
        expect(layer.bounds.right, lessThanOrEqualTo(size.width + 0.01));
        expect(layer.bounds.bottom, lessThanOrEqualTo(size.height + 0.01));
      }
    }
  });
}

Future<Uint8List> _logoPng() async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawCircle(
    const Offset(20, 20),
    18,
    Paint()..color = const Color(0x99FF3366),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(40, 40);
  picture.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
