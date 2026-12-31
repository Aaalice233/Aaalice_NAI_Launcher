import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/watermark/watermark_auto_placement.dart';
import 'package:nai_launcher/core/watermark/watermark_scene.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_canvas.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_session.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_state.dart';

import '../../../helpers/derivative_editor_fixture.dart';

void main() {
  const canvasSize = Size(320, 240);
  late ui.Image source;

  setUp(() => source = derivativePreviewImage());
  tearDown(() => source.dispose());

  Future<DerivativeEditorSession> pump(
    WidgetTester tester,
    DerivativeEditorState state, {
    DerivativeEditorTool tool = DerivativeEditorTool.mosaic,
    WatermarkAutoDecision decision = WatermarkAutoDecision.none,
  }) async {
    final session = DerivativeEditorSession(state, tool: tool);
    final focusNode = FocusNode();
    addTearDown(session.dispose);
    addTearDown(focusNode.dispose);
    await tester.pumpWidget(
      DerivativeSessionHost(
        session: session,
        builder: (context) => Center(
          child: SizedBox.fromSize(
            size: canvasSize,
            child: DerivativeEditorCanvas(
              session: session,
              source: source,
              processed: null,
              logo: null,
              decision: decision,
              aspectRatio: 4 / 3,
              layoutKind: WatermarkLayoutKind.universal,
              focusNode: focusNode,
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return session;
  }

  Offset at(WidgetTester tester, double x, double y) =>
      tester.getTopLeft(find.byType(DerivativeEditorCanvas)) +
      Offset(x * canvasSize.width, y * canvasSize.height);

  MosaicRegion region(
    String id, {
    double left = .25,
    double top = .25,
    double width = .5,
    double height = .5,
    MosaicShape shape = MosaicShape.roundedRectangle,
  }) => MosaicRegion(
    id: id,
    left: left,
    top: top,
    width: width,
    height: height,
    shape: shape,
  );

  group('resizing', () {
    for (final shape in [MosaicShape.roundedRectangle, MosaicShape.ellipse]) {
      for (final kind in [PointerDeviceKind.mouse, PointerDeviceKind.touch]) {
        for (final corner in const [
          Offset(-1, -1),
          Offset(1, -1),
          Offset(-1, 1),
          Offset(1, 1),
        ]) {
          testWidgets('${shape.name} ${kind.name} from corner $corner after a '
              'press delay', (tester) async {
            final session = await pump(
              tester,
              derivativeEditorState(
                regions: [region('resize', shape: shape)],
                selectedRegionId: 'resize',
              ),
            );
            final start =
                tester.getCenter(find.byType(DerivativeEditorCanvas)) +
                Offset(80 * corner.dx, 60 * corner.dy);
            final gesture = await tester.startGesture(start, kind: kind);
            await tester.pump(const Duration(milliseconds: 150));
            await gesture.moveBy(corner * 30);
            await tester.pump();
            await gesture.moveBy(corner * 20);
            await tester.pump();
            await gesture.up();
            await tester.pump();

            final resized = session.state.regions.single;
            expect(session.state.selectedRegionId, 'resize');
            expect(resized.width, closeTo(.5 + 50 / 320, .00001));
            expect(resized.height, closeTo(.5 + 50 / 240, .00001));
            expect(
              corner.dx < 0 ? resized.left + resized.width : resized.left,
              closeTo(corner.dx < 0 ? .75 : .25, .00001),
            );
            expect(
              corner.dy < 0 ? resized.top + resized.height : resized.top,
              closeTo(corner.dy < 0 ? .75 : .25, .00001),
            );

            session.undo();
            expect(session.state.regions.single.width, .5);
            expect(session.canUndo, isFalse);
          });
        }
      }
    }
  });

  testWidgets('dragging empty space draws the chosen shape', (tester) async {
    final session = await pump(tester, derivativeEditorState());

    await tester.dragFrom(at(tester, .1, .1), const Offset(160, 120));
    await tester.pump();

    final drawn = session.state.regions.single;
    expect(drawn.shape, MosaicShape.roundedRectangle);
    expect(drawn.left, closeTo(.1, .001));
    expect(drawn.width, closeTo(.5, .001));
    expect(session.state.selectedRegionId, drawn.id);
  });

  testWidgets('brush strokes keep their points and a tap leaves no region', (
    tester,
  ) async {
    final session = await pump(
      tester,
      derivativeEditorState(
        mosaic: const MosaicSettings(
          effect: MosaicEffect.solid,
          defaultShape: MosaicShape.brush,
        ),
      ),
    );
    await tester.tapAt(at(tester, .5, .5));
    await tester.pump();
    expect(session.state.regions, isEmpty);

    final gesture = await tester.startGesture(at(tester, .2, .5));
    for (var step = 0; step < 4; step++) {
      await gesture.moveBy(const Offset(24, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();

    final stroke = session.state.regions.single;
    expect(stroke.shape, MosaicShape.brush);
    expect(stroke.points.length, greaterThan(2));
    expect(stroke.points.first.y, closeTo(.5, .001));
  });

  testWidgets('a tap selects the topmost region or clears the selection', (
    tester,
  ) async {
    final session = await pump(
      tester,
      derivativeEditorState(
        regions: [
          region('below'),
          region('above', left: .4, top: .4, width: .2, height: .2),
        ],
      ),
    );

    await tester.tapAt(at(tester, .5, .5));
    await tester.pump();
    expect(session.state.selectedRegionId, 'above');
    await tester.tapAt(at(tester, .3, .3));
    await tester.pump();
    expect(session.state.selectedRegionId, 'below');
    await tester.tapAt(at(tester, .05, .05));
    await tester.pump();
    expect(session.state.selectedRegionId, isNull);
    expect(session.canUndo, isFalse);
  });

  testWidgets('an edge-spanning stroke drags without leaving the image', (
    tester,
  ) async {
    final session = await pump(
      tester,
      derivativeEditorState(
        regions: const [
          MosaicRegion(
            id: 'edge',
            left: 0,
            top: 0,
            width: 1,
            height: 1,
            shape: MosaicShape.brush,
            points: [MosaicPoint(0, 0), MosaicPoint(.5, .5), MosaicPoint(1, 1)],
          ),
        ],
        selectedRegionId: 'edge',
      ),
    );

    await tester.dragFrom(at(tester, .5, .5), const Offset(40, 20));
    await tester.pump();

    final points = session.state.regions.single.points;
    expect(points.first.x, 0);
    expect(points.last.x, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching tools mid-drag drops the rest of the gesture', (
    tester,
  ) async {
    final session = await pump(
      tester,
      derivativeEditorState(
        regions: [region('moving')],
        selectedRegionId: 'moving',
        addsWatermark: true,
      ),
    );
    final gesture = await tester.startGesture(at(tester, .5, .5));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    final moved = session.state.regions.single.left;

    session.selectTool(DerivativeEditorTool.watermark);
    await tester.pump();
    session.selectTool(DerivativeEditorTool.mosaic);
    await tester.pump();
    await gesture.moveBy(const Offset(40, 0));
    await gesture.up();
    await tester.pump();

    expect(session.state.regions.single.left, moved);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a region drag never carries over to the watermark', (
    tester,
  ) async {
    final session = await pump(
      tester,
      derivativeEditorState(
        regions: [region('moving')],
        selectedRegionId: 'moving',
        addsWatermark: true,
      ),
    );
    final gesture = await tester.startGesture(at(tester, .5, .5));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();

    // 另一根手指点了“水印”
    session.selectTool(DerivativeEditorTool.watermark);
    await tester.pump();
    await gesture.moveBy(const Offset(40, 0));
    await gesture.up();
    await tester.pump();

    expect(session.watermarkOffset(WatermarkLayoutKind.universal), Offset.zero);
  });

  group('keyboard', () {
    testWidgets('arrows move the region and one hold is one undo', (
      tester,
    ) async {
      final session = await pump(
        tester,
        derivativeEditorState(
          regions: [region('key')],
          selectedRegionId: 'key',
        ),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.arrowRight);
      for (var repeat = 0; repeat < 4; repeat++) {
        await tester.sendKeyRepeatEvent(LogicalKeyboardKey.arrowRight);
      }
      await tester.sendKeyUpEvent(LogicalKeyboardKey.arrowRight);
      expect(session.state.regions.single.left, closeTo(.26, 1e-6));

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
      expect(session.state.regions.single.left, .25);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyY);
      expect(session.state.regions.single.left, closeTo(.26, 1e-6));
      await tester.sendKeyEvent(LogicalKeyboardKey.keyD);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(session.state.regions, hasLength(2));

      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(session.state.regions, hasLength(1));
    });

    testWidgets('page keys walk through the batch', (tester) async {
      final session = await pump(tester, derivativeEditorState(images: 3));
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      expect(session.state.imageIndex, 2);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
      expect(session.state.imageIndex, 1);
    });

    testWidgets('arrows move the watermark off its anchor', (tester) async {
      final session = await pump(
        tester,
        derivativeEditorState(addsWatermark: true, regions: [region('kept')]),
        tool: DerivativeEditorTool.watermark,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(
        session.watermarkOffset(WatermarkLayoutKind.universal).dx,
        closeTo(-.002, 1e-9),
      );

      // 打码专用的按键在水印工具下不生效
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      expect(session.state.regions, hasLength(1));
    });
  });

  group('watermark dragging', () {
    testWidgets('follows the pointer through a slow drag', (tester) async {
      final session = await pump(
        tester,
        derivativeEditorState(addsWatermark: true),
        tool: DerivativeEditorTool.watermark,
      );
      final gesture = await tester.startGesture(at(tester, .5, .5));
      await gesture.moveBy(const Offset(-24, 0));
      for (var step = 0; step < 24; step++) {
        await gesture.moveBy(const Offset(-1, 0));
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();

      final offset = session.watermarkOffset(WatermarkLayoutKind.universal);
      expect(offset.dx, lessThan(-24 / 240 + 1e-6));
      expect(offset.dy, 0);
      session.undo();
      expect(
        session.watermarkOffset(WatermarkLayoutKind.universal),
        Offset.zero,
      );
      expect(session.canUndo, isFalse);
    });

    testWidgets('moves with the pointer when auto placement mirrored it', (
      tester,
    ) async {
      final session = await pump(
        tester,
        derivativeEditorState(addsWatermark: true),
        tool: DerivativeEditorTool.watermark,
        decision: const WatermarkAutoDecision(mirror: WatermarkMirror.both),
      );
      await tester.dragFrom(at(tester, .5, .5), const Offset(60, 48));
      await tester.pump();

      final offset = session.watermarkOffset(WatermarkLayoutKind.universal);
      expect(offset.dx, lessThan(0));
      expect(offset.dy, lessThan(0));
    });

    testWidgets('a hidden watermark cannot be moved', (tester) async {
      final session = await pump(
        tester,
        derivativeEditorState(),
        tool: DerivativeEditorTool.watermark,
      );
      await tester.dragFrom(at(tester, .5, .5), const Offset(60, 0));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      expect(session.canUndo, isFalse);
    });
  });
}
