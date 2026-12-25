import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/watermark/watermark_scene.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_canvas_painter.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_session.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_state.dart';
import 'package:nai_launcher/presentation/screens/derivatives/mosaic_canvas_gestures.dart';
import 'package:nai_launcher/presentation/themes/core/legible_color.dart';

import '../../../helpers/derivative_editor_fixture.dart';

const _size = Size(320, 240);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Color Function(Offset)> paint(
    DerivativeEditorState state, {
    required Color selectionColor,
  }) async {
    final session = DerivativeEditorSession(
      state,
      tool: DerivativeEditorTool.mosaic,
    );
    final gestures = MosaicCanvasGestures(session);
    final source = derivativePreviewImage();
    final recorder = ui.PictureRecorder();
    DerivativeCanvasPainter(
      source: source,
      processed: null,
      logo: null,
      state: state,
      decision: WatermarkAutoDecision.none,
      tool: DerivativeEditorTool.mosaic,
      layer: WatermarkEditableLayer.text,
      gestures: gestures,
      imageRect: Offset.zero & _size,
      selectionColor: selectionColor,
      backgroundColor: Colors.black,
    ).paint(Canvas(recorder), _size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      _size.width.toInt(),
      _size.height.toInt(),
    );
    final pixels = (await image.toByteData())!;
    image.dispose();
    picture.dispose();
    source.dispose();
    gestures.dispose();
    session.dispose();
    return (at) => _pixel(pixels, at);
  }

  test('redacting a transparent image keeps the backdrop solid', () async {
    Future<ui.Image> filled(int size, Color color) {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(color, BlendMode.src);
      final picture = recorder.endRecording();
      return picture.toImage(size, size).whenComplete(picture.dispose);
    }

    final source = await filled(64, const Color(0x00000000));
    final processed = await filled(4, const Color(0x40FF0000));
    addTearDown(source.dispose);
    addTearDown(processed.dispose);
    final session = DerivativeEditorSession(
      derivativeEditorState(
        mosaic: const MosaicSettings(effect: MosaicEffect.pixelate),
        regions: const [
          MosaicRegion(
            id: 'all',
            left: 0,
            top: 0,
            width: 1,
            height: 1,
            shape: MosaicShape.roundedRectangle,
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    final gestures = MosaicCanvasGestures(session);
    addTearDown(gestures.dispose);
    final recorder = ui.PictureRecorder();
    DerivativeCanvasPainter(
      source: source,
      processed: processed,
      logo: null,
      state: session.state,
      decision: WatermarkAutoDecision.none,
      tool: DerivativeEditorTool.watermark,
      layer: WatermarkEditableLayer.text,
      gestures: gestures,
      imageRect: Offset.zero & _size,
      selectionColor: Colors.white,
      backgroundColor: const Color(0xFF0000FF),
    ).paint(Canvas(recorder), _size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(320, 240);
    addTearDown(image.dispose);
    picture.dispose();

    final pixels = (await image.toByteData())!;
    const center = (120 * 320 + 160) * 4;
    // 四分之一透明的红色盖在蓝色背景上
    expect(pixels.getUint8(center + 3), 255);
    expect(pixels.getUint8(center), closeTo(64, 2));
    expect(pixels.getUint8(center + 2), closeTo(191, 2));
  });

  group('region numbers stay readable', () {
    for (final (name, selectionColor, selected, enabled) in [
      ('on a light selection colour', const Color(0xFFF4ECD8), true, true),
      ('on a mid selection colour', const Color(0xFF9A86E8), true, true),
      ('on a dark selection colour', const Color(0xFF3B2A6B), true, true),
      ('when not selected', const Color(0xFF3B2A6B), false, true),
      ('when switched off', const Color(0xFF3B2A6B), false, false),
    ]) {
      test(name, () async {
        final colorAt = await paint(
          derivativeEditorState(
            regions: [
              MosaicRegion(
                id: 'labelled',
                left: .25,
                top: .25,
                width: .5,
                height: .5,
                shape: MosaicShape.roundedRectangle,
                enabled: enabled,
              ),
            ],
            selectedRegionId: selected ? 'labelled' : null,
          ),
          selectionColor: selectionColor,
        );
        // 标签在区域左上角内侧 4 像素处，左右各留 5 像素、上下各留 3 像素；
        // 测试字体把数字画成实心方块
        const label = Offset(320 * .25 + 4, 240 * .25 + 4);
        final background = colorAt(label + const Offset(2.5, 8.5));
        final digit = colorAt(label + const Offset(10.5, 8.5));
        expect(digit, isNot(background));
        expect(
          contrastRatio(digit, background),
          greaterThanOrEqualTo(minimumTextContrast),
        );
      });
    }
  });
}

Color _pixel(ByteData pixels, Offset at) {
  final offset = (at.dy.toInt() * _size.width.toInt() + at.dx.toInt()) * 4;
  return Color.fromARGB(
    255,
    pixels.getUint8(offset),
    pixels.getUint8(offset + 1),
    pixels.getUint8(offset + 2),
  );
}
