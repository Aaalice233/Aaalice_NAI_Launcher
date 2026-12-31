import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/mosaic/mosaic_scene.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';

void main() {
  const full = MosaicRegion(
    id: 'full',
    left: 0,
    top: 0,
    width: 1,
    height: 1,
    shape: MosaicShape.roundedRectangle,
  );
  const solid = MosaicSettings(effect: MosaicEffect.solid);

  test(
    'brush coverage scales identically between small preview and export',
    () {
      const brush = MosaicRegion(
        id: 'brush',
        left: 0.4,
        top: 0.4,
        width: 0.2,
        height: 0.2,
        shape: MosaicShape.brush,
        brushSizeRatio: 0.005,
        points: [MosaicPoint(0.5, 0.5)],
      );
      for (final edge in [100.0, 1000.0]) {
        final mask = MosaicScene.buildMaskPath(
          size: ui.Size.square(edge),
          settings: solid,
          regions: const [brush],
        );
        expect(mask.contains(ui.Offset(edge * 0.501, edge * 0.5)), isTrue);
        expect(mask.contains(ui.Offset(edge * 0.505, edge * 0.5)), isFalse);
      }
    },
  );

  test(
    'inverted overlapping masks preserve the union without intersection holes',
    () {
      final mask = MosaicScene.buildMaskPath(
        size: const ui.Size(100, 100),
        settings: solid.copyWith(invertMask: true, cornerRadiusRatio: 0),
        regions: [
          full.copyWith(left: 0.1, top: 0.1, width: 0.5, height: 0.5),
          full.copyWith(
            id: 'second',
            left: 0.4,
            top: 0.4,
            width: 0.5,
            height: 0.5,
          ),
        ],
      );
      expect(mask.contains(const ui.Offset(5, 5)), isTrue);
      expect(mask.contains(const ui.Offset(20, 20)), isFalse);
      expect(mask.contains(const ui.Offset(50, 50)), isFalse);
      expect(mask.contains(const ui.Offset(80, 80)), isFalse);
    },
  );

  test(
    'without a usable region nothing is covered, even when inverted',
    () async {
      final source = await _solidImage(const ui.Color(0xFFFFFFFF));
      addTearDown(source.dispose);
      final disabled = full.copyWith(enabled: false);

      expect(MosaicScene.covers(const []), isFalse);
      expect(MosaicScene.covers([disabled]), isFalse);
      expect(MosaicScene.covers([disabled, full]), isTrue);
      for (final regions in [
        const <MosaicRegion>[],
        [disabled],
      ]) {
        final flattened = await MosaicScene.flatten(
          source,
          solid.copyWith(invertMask: true),
          regions,
        );
        addTearDown(flattened.dispose);
        expect(await _pixel(flattened, 4, 4), [255, 255, 255]);
      }
    },
  );

  test('flattening redacts the regions into a new image', () async {
    final source = await _solidImage(const ui.Color(0xFFFFFFFF));
    addTearDown(source.dispose);

    final flattened = await MosaicScene.flatten(source, solid, [
      full.copyWith(width: 0.5),
    ]);
    addTearDown(flattened.dispose);

    expect((flattened.width, flattened.height), (16, 16));
    expect(await _pixel(flattened, 4, 8), [0, 0, 0]);
    expect(await _pixel(flattened, 12, 8), [255, 255, 255]);
    expect(await _pixel(source, 4, 8), [255, 255, 255]);
  });
}

Future<ui.Image> _solidImage(ui.Color color) async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(color, ui.BlendMode.src);
  final picture = recorder.endRecording();
  final image = await picture.toImage(16, 16);
  picture.dispose();
  return image;
}

Future<List<int>> _pixel(ui.Image image, int x, int y) async {
  final data = (await image.toByteData())!;
  final offset = (y * image.width + x) * 4;
  return [
    for (var channel = 0; channel < 3; channel++)
      data.getUint8(offset + channel),
  ];
}
