import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/watermark/watermark_scene.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_session.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_state.dart';

void main() {
  DerivativeEditorSession open({
    int images = 1,
    MosaicSettings mosaic = const MosaicSettings(),
    WatermarkSettings watermark = const WatermarkSettings(),
    bool addsWatermark = true,
  }) {
    final session = DerivativeEditorSession(
      DerivativeEditorState(
        mosaic: mosaic,
        watermark: watermark,
        addsWatermark: addsWatermark,
        preservesMetadata: false,
        images: List.filled(
          images,
          DerivativeImageEdits(invertsMask: mosaic.invertMask),
        ),
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  const drawn = Rect.fromLTWH(0.1, 0.1, 0.4, 0.3);
  List<bool> invertedMasks(DerivativeEditorSession session) => [
    for (var index = 0; index < session.state.images.length; index++)
      session.state.mosaicFor(index).invertMask,
  ];

  group('undo', () {
    test('redaction and watermark edits share one history', () {
      final session = open();
      session.addDrawnRegion(drawn);
      session.editWatermark((settings) => settings.copyWith(enabled: true));
      session.setAddsWatermark(false);

      session.undo();
      expect(session.state.addsWatermark, isTrue);
      session.undo();
      expect(session.state.watermark.enabled, isFalse);
      expect(session.state.regions, hasLength(1));
      session.undo();
      expect(session.state.regions, isEmpty);
      expect(session.canUndo, isFalse);

      session.redo();
      session.redo();
      session.redo();
      expect(session.state.regions, hasLength(1));
      expect(session.state.watermark.enabled, isTrue);
      expect(session.state.addsWatermark, isFalse);
      expect(session.canRedo, isFalse);
    });

    test('a whole drag is one step and an idle press is none', () {
      final session = open();
      void dragOpacity(double value) => session.editMosaic(
        (settings) => settings.copyWith(opacity: value),
        step: DerivativeEditStep.drag,
      );

      session.beginDrag();
      session.beginDrag();
      for (final value in [0.9, 0.7, 0.5]) {
        dragOpacity(value);
      }
      session.beginDrag();
      dragOpacity(0.3);

      session.undo();
      expect(session.state.mosaic.opacity, 0.5);
      session.undo();
      expect(session.state.mosaic.opacity, 1);
      expect(session.canUndo, isFalse);
    });

    test('typing merges until another edit interrupts it', () {
      final session = open();
      void type(String text) => session.editWatermark(
        (settings) => settings.copyWith(
          textStyle: settings.textStyle.copyWith(text: text),
        ),
        step: DerivativeEditStep.typing,
      );

      type('a');
      type('ab');
      session.setPreservesMetadata(true);
      type('abc');

      session.undo();
      expect(session.state.watermark.textStyle.text, 'ab');
      session.undo();
      expect(session.state.preservesMetadata, isFalse);
      session.undo();
      expect(session.state.watermark.textStyle.text, 'NovelAI');
      expect(session.canUndo, isFalse);
    });

    test('keeps the newest sixty steps', () {
      final session = open();
      for (var step = 0; step < 80; step++) {
        session.setPreservesMetadata(step.isEven);
      }
      var undone = 0;
      while (session.canUndo) {
        session.undo();
        undone++;
      }
      expect(undone, 60);
    });

    test('returns to the image where the change was made', () {
      final session = open(images: 3);
      session.showImage(1);
      session.addDrawnRegion(drawn);
      session.showImage(2);

      session.undo();
      expect(session.state.imageIndex, 1);
      expect(session.state.regions, isEmpty);

      session.showImage(0);
      session.redo();
      expect(session.state.imageIndex, 1);
      expect(session.state.regions, hasLength(1));
    });

    test('reset restores the opening state and can be undone', () {
      final session = open(images: 2);
      session.showImage(1);
      session.addDrawnRegion(drawn);
      session.editMosaic((settings) => settings.copyWith(opacity: 0.4));

      session.reset();
      expect(session.state.imageIndex, 1);
      expect(session.state.regions, isEmpty);
      expect(session.state.mosaic.opacity, 1);

      session.undo();
      expect(session.state.regions, hasLength(1));
      expect(session.state.mosaic.opacity, 0.4);
    });

    test('reset keeps a style that was just saved as the default', () {
      final session = open();
      session.editMosaic((settings) => settings.copyWith(opacity: 0.4));
      session.setInvertsMask(true);
      session.editWatermark(
        (settings) => settings.copyWith(autoPlacement: true),
      );
      session.markDefaultsSaved({DerivativeEditorTool.mosaic});
      session.editMosaic((settings) => settings.copyWith(opacity: 0.9));
      session.setInvertsMask(false);

      session.reset();
      expect(session.state.mosaic.opacity, 0.4);
      expect(session.state.mosaic.invertMask, isTrue);
      expect(session.state.watermark.autoPlacement, isFalse);
    });
  });

  group('images', () {
    test('regions belong to one image while styles are shared', () {
      final session = open(images: 3);
      session.addDrawnRegion(drawn);
      session.editMosaic(
        (settings) => settings.copyWith(effect: MosaicEffect.blur),
      );
      session.showImage(1);

      expect(session.state.selectedRegionId, isNull);
      expect(session.state.regions, isEmpty);
      expect(session.state.mosaic.effect, MosaicEffect.blur);
      expect(
        [for (var i = 0; i < 3; i++) session.state.redactsImage(i)],
        [true, false, false],
      );
    });

    test('inverting the mask only affects the image on screen', () {
      final session = open(images: 3);
      session.addDrawnRegion(drawn);
      session.showImage(1);
      session.setInvertsMask(true);
      session.addDrawnRegion(drawn);
      expect(session.state.mosaic.invertMask, isTrue);
      expect(invertedMasks(session), [
        false,
        true,
        false,
      ], reason: '还没看过的第三张不能悄悄反过来');

      session.showImage(0);
      expect(session.state.mosaic.invertMask, isFalse);
      session.undo();
      expect(session.state.imageIndex, 1);
      expect(session.state.mosaic.invertMask, isTrue);
      session.undo();
      expect(invertedMasks(session), [false, false, false]);
    });

    test('covering one whole image keeps inverted masks elsewhere', () {
      final session = open(
        images: 3,
        mosaic: const MosaicSettings(invertMask: true),
      );
      session.addDrawnRegion(drawn);
      session.showImage(1);
      session.addFullImageRegion();

      expect(invertedMasks(session), [true, false, true]);
    });

    test('one image can opt out of the watermark', () {
      final session = open(images: 2);
      session.showImage(1);
      session.setSkipsWatermark(true);

      expect(session.state.watermarksImage(0), isTrue);
      expect(session.state.watermarksImage(1), isFalse);
      expect(session.state.changesImage(1), isFalse);
      session.setAddsWatermark(false);
      expect(session.state.watermarksImage(0), isFalse);
    });

    test('applying regions to every image is one undoable step', () {
      final session = open(images: 3);
      session.showImage(2);
      session.addDrawnRegion(const Rect.fromLTWH(0, 0, 0.2, 0.2));
      session.showImage(0);
      session.addDrawnRegion(drawn);
      session.setInvertsMask(true);

      session.applyRegionsToAllImages();
      for (final image in session.state.images) {
        expect(image.regions.single.left, closeTo(0.1, 1e-9));
        expect(image.invertsMask, isTrue);
      }

      session.undo();
      expect(invertedMasks(session), [true, false, false]);
      expect(session.state.images[1].regions, isEmpty);
      expect(session.state.images[2].regions.single.width, closeTo(0.2, 1e-9));
    });

    test('navigation ignores positions outside the batch', () {
      final session = open(images: 2);
      session.showImage(-1);
      session.showImage(2);
      expect(session.state.imageIndex, 0);
      expect(session.canUndo, isFalse);
    });
  });

  group('regions', () {
    test('new regions follow the drawing shape and become selected', () {
      final session = open();
      session.editMosaic(
        (settings) => settings.copyWith(defaultShape: MosaicShape.ellipse),
      );
      session.addDrawnRegion(drawn);
      expect(session.state.selectedRegion?.shape, MosaicShape.ellipse);

      session.editMosaic(
        (settings) => settings.copyWith(defaultShape: MosaicShape.brush),
      );
      session.addCenteredRegion();
      expect(session.state.selectedRegion?.shape, MosaicShape.brush);
      expect(session.state.selectedRegion?.points, isNotEmpty);
    });

    test('covering the whole image turns the inverted mask off', () {
      final session = open(mosaic: const MosaicSettings(invertMask: true));
      session.addFullImageRegion();
      expect(session.state.selectedRegion?.coversFullImage, isTrue);
      expect(session.state.mosaic.invertMask, isFalse);

      session.undo();
      expect(session.state.mosaic.invertMask, isTrue);
      expect(session.state.regions, isEmpty);
    });

    test('deleting selects a neighbour, duplicating selects the copy', () {
      final session = open();
      session.addDrawnRegion(drawn);
      final first = session.state.selectedRegionId;
      session.duplicateSelectedRegion();
      expect(session.state.regions, hasLength(2));
      expect(session.state.selectedRegionId, isNot(first));

      session.deleteSelectedRegion();
      expect(session.state.selectedRegionId, first);
      session.deleteSelectedRegion();
      expect(session.state.selectedRegionId, isNull);
      expect(session.state.regions, isEmpty);
    });

    test('locked regions refuse moves and shape changes', () {
      final session = open();
      session.addDrawnRegion(drawn);
      session.updateRegion(
        session.state.selectedRegion!.copyWith(locked: true),
      );
      final before = session.state.selectedRegion!;

      session.nudgeSelectedRegion(const Offset(0.1, 0));
      session.changeSelectedShape(MosaicShape.ellipse);

      expect(session.state.selectedRegion, same(before));
    });

    test('brush size drives new strokes and the selected stroke', () {
      final session = open(
        mosaic: const MosaicSettings(defaultShape: MosaicShape.brush),
      );
      session.addCenteredRegion();

      session.beginDrag();
      session.changeBrushSize(0.1);
      expect(session.state.mosaic.brushSizeRatio, 0.1);
      expect(session.state.selectedRegion?.brushSizeRatio, 0.1);

      session.beginDrag();
      session.resizeSelectedBrush(0.02);
      expect(session.state.mosaic.brushSizeRatio, 0.1);
      expect(session.state.selectedRegion?.brushSizeRatio, 0.02);
    });
  });

  group('watermark position', () {
    const kind = WatermarkLayoutKind.universal;

    test('small precise steps leave the anchor', () {
      final session = open();
      session.beginDrag();
      session.moveWatermark(kind, const Offset(0.002, -0.002), snaps: false);

      expect(session.watermarkOffset(kind), const Offset(0.002, -0.002));
    });

    test('dragging snaps near the anchor and stays inside the limits', () {
      final session = open();
      session.beginDrag();
      session.moveWatermark(kind, const Offset(0.01, 0.2), snaps: true);
      expect(session.watermarkOffset(kind), const Offset(0, 0.2));

      session.moveWatermark(kind, const Offset(0.9, -0.9), snaps: true);
      expect(session.watermarkOffset(kind), const Offset(0.5, -0.5));

      session.undo();
      expect(session.watermarkOffset(kind), Offset.zero);
    });

    test('moves the selected layer, or the group when combined', () {
      final session = open()..selectLayer(WatermarkEditableLayer.logo);
      session.beginDrag();
      session.moveWatermark(kind, const Offset(0.1, 0), snaps: true);
      expect(
        session.state.watermark.universalLayout.logoPlacement.offsetXRatio,
        0.1,
      );

      session.editWatermark(
        (settings) => settings.copyWith(
          composition: const WatermarkComposition(
            arrangement: WatermarkLayerArrangement.horizontal,
          ),
        ),
      );
      session.beginDrag();
      session.moveWatermark(kind, const Offset(0.2, 0), snaps: true);
      final layout = session.state.watermark.universalLayout;
      expect(layout.textPlacement.offsetXRatio, 0.2);
      expect(layout.logoPlacement.offsetXRatio, 0.1);
    });

    test('orientation layouts are edited separately', () {
      final session = open(
        watermark: const WatermarkSettings(rememberLayoutsByOrientation: true),
      );
      session.editPlacement(
        WatermarkLayoutKind.portrait,
        (placement) => placement.copyWith(sizeRatio: 0.2),
      );

      expect(session.placementFor(WatermarkLayoutKind.portrait).sizeRatio, 0.2);
      expect(
        session.placementFor(WatermarkLayoutKind.landscape).sizeRatio,
        0.1,
      );
      expect(
        session.state.watermark.universalLayout.textPlacement.sizeRatio,
        0.1,
      );
    });
  });
}
