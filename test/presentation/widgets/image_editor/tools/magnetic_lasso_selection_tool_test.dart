import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/magnetic_lasso/edge_cost_map.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/canvas/editor_canvas.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/editor_state.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/input_handler.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/tools/selection/magnetic_lasso_selection_tool.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/tools/selection/magnetic_lasso_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'magnetic_lasso_test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('tracing', () {
    test('hover snaps to rendered edges; Enter closes a selection', () async {
      final (state, tool) = createLassoTool(EdgeCostMap.build);
      paintLassoSquare(state);
      tool.updateOptions(state, frequency: 75);
      lassoTap(state, const Offset(26, 26));
      await pumpEventQueue();
      final before = tool.anchorCount;
      lassoHover(state, const Offset(90, 22));
      expect(tool.anchorCount, before + 1);
      // 屏幕指针在边缘外 4px，路径和锚点被吸到边缘。
      expect(state.previewPath!.getBounds().top, greaterThan(22));
      lassoTap(state, const Offset(93, 26));
      lassoTap(state, const Offset(93, 93));
      lassoTap(state, const Offset(26, 93));
      expect(
        _press(_handler(state), LogicalKeyboardKey.enter),
        KeyEventResult.handled,
      );
      _expectSquare(state.selectionPath!);
      expect(state.previewPath, isNull);
    });

    test(
      'a finger traces the outline and closes on the starting point',
      () async {
        final (state, tool) = createLassoTool(EdgeCostMap.build);
        paintLassoSquare(state);
        // 起点先点一下：等边缘备好再描，手指始终偏在方块外侧 5 像素
        lassoTap(state, const Offset(21, 30), kind: PointerDeviceKind.touch);
        await pumpEventQueue();
        lassoDrag(state, [
          ...lassoSteps(const Offset(21, 30), const Offset(21, 99)),
          ...lassoSteps(const Offset(21, 99), const Offset(99, 99)),
        ]);
        lassoDrag(state, [
          ...lassoSteps(const Offset(99, 99), const Offset(99, 21)),
          ...lassoSteps(const Offset(99, 21), const Offset(26, 21)),
        ]);
        expect(tool.canClose, isTrue);
        lassoTap(state, const Offset(24, 28), kind: PointerDeviceKind.touch);
        expect(tool.anchorCount, 0);
        _expectSquare(state.selectionPath!);
      },
    );

    test('releasing a drag fixes exactly what the preview shows', () async {
      final (state, tool) = createLassoTool(EdgeCostMap.build);
      paintLassoSquare(state);
      lassoTap(state, const Offset(26, 30), kind: PointerDeviceKind.touch);
      await pumpEventQueue();
      const down = PointerDownEvent(position: Offset(26, 30));
      const end = Offset(32, 70);
      tool.onPointerDown(down, state);
      tool.onPointerMove(const PointerMoveEvent(position: end), state);
      final shown = state.previewPath!.getBounds();
      final shownLength = pathLength(state.previewPath!);
      expect(tool.anchorCount, 1);

      tool.onPointerUp(const PointerUpEvent(position: end), state);
      expect(tool.anchorCount, 2);
      expect(state.previewPath!.getBounds(), shown);
      expect(pathLength(state.previewPath!), closeTo(shownLength, 0.01));
      expect(tool.anchorPoints.last.dx, closeTo(26, 1.5));
    });

    test('a touch tap snaps to the edge, a mouse click stays put', () async {
      final (state, tool) = createLassoTool(EdgeCostMap.build);
      paintLassoSquare(state);
      lassoTap(state, const Offset(20, 40), kind: PointerDeviceKind.touch);
      await pumpEventQueue();
      // 边缘备好后，先落下的起点也跟着贴边
      expect(tool.anchorPoints.single.dx, closeTo(26, 1.5));
      lassoTap(state, const Offset(31, 80), kind: PointerDeviceKind.touch);
      expect(tool.anchorPoints.last.dx, closeTo(26, 1.5));

      lassoTap(state, const Offset(50, 84));
      expect(tool.anchorPoints.last, const Offset(50.5, 84.5));
    });
  });

  group('edges', () {
    test('moves made before the edges are ready are retraced', () async {
      final ready = Completer<void>();
      final (state, tool) = createLassoTool((rgba, width, height) async {
        await ready.future;
        return EdgeCostMap.build(rgba, width, height);
      });
      paintLassoSquare(state);
      tool.onPointerDown(
        const PointerDownEvent(position: Offset(26, 30)),
        state,
      );
      for (final point in [
        ...lassoSteps(const Offset(26, 30), const Offset(26, 94)),
        ...lassoSteps(const Offset(26, 94), const Offset(90, 94)),
      ]) {
        tool.onPointerMove(PointerMoveEvent(position: point), state);
      }
      await pumpEventQueue();
      expect(tool.isPreparingEdges, isTrue);
      expect(tool.anchorCount, 1);
      expect(pathLength(state.previewPath!), lessThan(95), reason: '直线');

      ready.complete();
      await pumpEventQueue();
      expect(tool.isPreparingEdges, isFalse);
      expect(tool.anchorCount, greaterThan(1));
      expect(pathLength(state.previewPath!), closeTo(128, 6));
      expect(state.previewPath!.getBounds().bottom, closeTo(94, 1.5));
    });

    test(
      'taps and removals made before the edges are ready still count',
      () async {
        final ready = Completer<void>();
        final (state, tool) = createLassoTool((rgba, width, height) async {
          await ready.future;
          return EdgeCostMap.build(rgba, width, height);
        });
        paintLassoSquare(state);
        for (final point in const [
          Offset(24, 30),
          Offset(24, 60),
          Offset(60, 60),
        ]) {
          lassoTap(state, point, kind: PointerDeviceKind.touch);
        }
        expect(tool.onDeleteKey(state), isTrue);
        expect(tool.anchorCount, 2);

        ready.complete();
        await pumpEventQueue();
        expect(tool.anchorCount, 2);
        for (final anchor in tool.anchorPoints) {
          expect(anchor.dx, closeTo(26, 1.5));
        }
      },
    );

    test('an interrupted drag is not retraced once the edges arrive', () async {
      final ready = Completer<void>();
      final (state, tool) = createLassoTool((rgba, width, height) async {
        await ready.future;
        return EdgeCostMap.build(rgba, width, height);
      });
      paintLassoSquare(state);
      tool.updateOptions(state, frequency: 100);
      lassoTap(state, const Offset(26, 30), kind: PointerDeviceKind.touch);
      tool.onPointerDown(
        const PointerDownEvent(position: Offset(26, 30)),
        state,
      );
      for (final point in lassoSteps(
        const Offset(26, 30),
        const Offset(26, 90),
      )) {
        tool.onPointerMove(PointerMoveEvent(position: point), state);
      }
      tool.onPointerHandoffToMultiTouch(state);
      expect(tool.anchorCount, 1);

      ready.complete();
      await pumpEventQueue();
      expect(tool.anchorCount, 1);
      expect(pathLength(state.previewPath!), 0);
    });

    test('edges arriving during a temporary color pick still attach', () async {
      final ready = Completer<void>();
      final (state, tool) = createLassoTool((rgba, width, height) async {
        await ready.future;
        return EdgeCostMap.build(rgba, width, height);
      });
      paintLassoSquare(state);
      lassoTap(state, const Offset(20, 40), kind: PointerDeviceKind.touch);
      state.enterTemporaryColorPicker();
      ready.complete();
      await pumpEventQueue();
      state.exitTemporaryColorPicker();

      expect(state.currentTool, same(tool));
      expect(tool.anchorPoints.single.dx, closeTo(26, 1.5));
      expect(state.previewPath, isNotNull);
    });

    test('abandoned paths leave their edges to the next one', () async {
      var builds = 0;
      final (state, tool) = createLassoTool((rgba, width, height) {
        builds++;
        return EdgeCostMap.build(rgba, width, height);
      });
      paintLassoSquare(state);
      lassoTap(state, const Offset(26, 26));
      expect(tool.onEscape(state), isTrue);
      lassoTap(state, const Offset(26, 26));
      await pumpEventQueue();
      expect(builds, 1);
      tool.onEscape(state);

      // 画面未变，新路径立即吸附
      lassoTap(state, const Offset(20, 26));
      lassoHover(state, const Offset(90, 22));
      expect(state.previewPath!.getBounds().bottom, closeTo(26, 1.5));
      tool.onEscape(state);

      state.layerManager.invalidateSnapshot();
      lassoTap(state, const Offset(26, 26));
      await pumpEventQueue();
      expect(builds, 2);
    });

    test('a failed read keeps straight lines and is retried', () async {
      var builds = 0;
      final (state, tool) = createLassoTool((rgba, width, height) {
        if (builds++ == 0) throw StateError('no edges');
        return EdgeCostMap.build(rgba, width, height);
      });
      paintLassoSquare(state);
      for (final point in const [
        Offset(20, 20),
        Offset(100, 20),
        Offset(100, 100),
      ]) {
        lassoTap(state, point);
        await pumpEventQueue();
      }
      expect(tool.isPreparingEdges, isFalse);
      expect(tool.onConfirm(state), isTrue);
      expect(state.selectionPath!.getBounds().right, closeTo(100.5, 0.1));

      lassoTap(state, const Offset(4, 4));
      await pumpEventQueue();
      expect(builds, 2);
    });
  });

  group('keys', () {
    test('Delete and Backspace edit anchors without erasing pixels', () {
      final (state, tool) = createLassoTool(EdgeCostMap.build);
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(Colors.black, BlendMode.src);
      final picture = recorder.endRecording();
      final image = picture.toImageSync(120, 120);
      picture.dispose();
      final layer = state.layerManager.activeLayer!;
      state.layerManager.replaceLayerBaseImageSync(layer.id, image, null);
      state.setSelection(Path()..addRect(const Rect.fromLTWH(0, 0, 12, 12)));
      final previous = state.selectionPath;
      final beforeHistory = state.historyManager.undoStackSize;
      final handler = _handler(state);
      lassoTap(state, const Offset(20, 20));
      lassoTap(state, const Offset(80, 20));
      expect(tool.anchorCount, 2);
      expect(
        _press(handler, LogicalKeyboardKey.delete),
        KeyEventResult.handled,
      );
      expect(tool.anchorCount, 1);
      expect(
        _press(handler, LogicalKeyboardKey.backspace),
        KeyEventResult.handled,
      );
      expect(tool.anchorCount, 0);
      expect(state.selectionPath, same(previous));
      expect(state.historyManager.undoStackSize, beforeHistory);
      expect(layer.baseImage, same(image));
      lassoTap(state, const Offset(20, 20));
      expect(
        _press(handler, LogicalKeyboardKey.escape),
        KeyEventResult.handled,
      );
      expect(tool.anchorCount, 0);
      expect(state.previewPath, isNull);
      expect(tool.onEscape(state), isFalse);
    });

    test('undo walks back the path before any earlier selection', () {
      final (state, tool) = createLassoTool(EdgeCostMap.build);
      final earlier = Path()..addRect(const Rect.fromLTWH(0, 0, 12, 12));
      state.setSelection(earlier);
      state.setSelection(Path()..addRect(const Rect.fromLTWH(0, 0, 6, 6)));
      state.undo();
      expect(state.canRedo, isTrue);
      final previous = state.selectionPath;

      for (final point in const [
        Offset(20, 20),
        Offset(80, 20),
        Offset(80, 80),
      ]) {
        lassoTap(state, point);
      }
      for (final remaining in const [2, 1, 0]) {
        expect(state.canUndo, isTrue);
        expect(state.canRedo, isFalse);
        expect(state.redo(), isFalse);
        expect(state.undo(), isTrue);
        expect(tool.anchorCount, remaining);
        expect(state.selectionPath, same(previous));
      }
      expect(state.previewPath, isNull);
      expect(state.canRedo, isTrue);

      expect(state.undo(), isTrue);
      expect(state.selectionPath, isNull);
    });

    test('Esc in the middle of a drag clears the whole path', () {
      final (state, tool) = createLassoTool(EdgeCostMap.build);
      final handler = _handler(state);
      lassoTap(state, const Offset(20, 20));
      lassoTap(state, const Offset(80, 20));
      handler.handlePointerDown(
        const PointerDownEvent(
          position: Offset(80, 60),
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        ),
      );
      handler.handlePointerMove(
        const PointerMoveEvent(
          position: Offset(40, 90),
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
        ),
      );
      expect(tool.anchorCount, 3);
      _press(handler, LogicalKeyboardKey.escape);
      expect(tool.anchorCount, 0);
      expect(state.previewPath, isNull);
      handler.handlePointerUp(
        const PointerUpEvent(
          position: Offset(40, 90),
          kind: PointerDeviceKind.mouse,
        ),
      );
      expect(tool.anchorCount, 0);
    });
  });

  test('only a nearby second mouse press inside 350 ms closes the path', () {
    final (state, tool) = createLassoTool(EdgeCostMap.build);
    final handler = _handler(state);
    void click(Offset point, int millis) {
      final position = state.canvasController.canvasToScreen(
        point,
        frame: state.frame,
      );
      handler.handlePointerDown(
        PointerDownEvent(
          position: position,
          kind: PointerDeviceKind.mouse,
          buttons: kPrimaryMouseButton,
          timeStamp: Duration(milliseconds: millis),
        ),
      );
      handler.handlePointerUp(
        PointerUpEvent(position: position, kind: PointerDeviceKind.mouse),
      );
    }

    click(const Offset(20, 20), 100);
    click(const Offset(80, 20), 250);
    click(const Offset(80, 80), 400);
    click(const Offset(78, 80), 800);
    expect(tool.anchorCount, 4);
    expect(state.selectionPath, isNull);
    click(const Offset(78, 80), 1000);
    expect(tool.anchorCount, 0);
    expect(state.selectionPath?.contains(const Offset(65, 45)), isTrue);
  });

  group('touch gestures', () {
    late EditorState state;
    late MagneticLassoSelectionTool tool;

    Future<Offset Function(double, double)> pumpCanvas(
      WidgetTester tester,
    ) async {
      (state, tool) = createLassoTool(EdgeCostMap.build);
      await tester.pumpWidget(MaterialApp(home: EditorCanvas(state: state)));
      return (x, y) => state.canvasController.canvasToScreen(
        Offset(x, y),
        frame: state.frame,
      );
    }

    testWidgets('a pinch leaves no anchors behind', (tester) async {
      final at = await pumpCanvas(tester);
      final view = state.canvasController;
      Future<void> pinch({Offset drift = Offset.zero}) async {
        final first = await tester.startGesture(const Offset(300, 300));
        await first.moveBy(drift);
        final second = await tester.startGesture(const Offset(400, 200));
        await first.moveBy(const Offset(-30, 30));
        await second.moveBy(const Offset(30, -30));
        await second.up();
        await first.up();
        expect(view.scale, greaterThan(1), reason: '缩放照常生效');
        view.reset();
      }

      await pinch();
      expect(tool.anchorCount, 0);
      expect(state.previewPath, isNull);
      // 第一指先滑出一段，第二指才落下
      await pinch(drift: const Offset(30, 0));
      expect(tool.anchorCount, 0);
      expect(state.previewPath, isNull);

      for (final (x, y) in [(20.0, 20.0), (60.0, 20.0), (60.0, 60.0)]) {
        await tester.tapAt(at(x, y));
      }
      final anchors = tool.anchorPoints;
      expect(anchors, hasLength(3));
      await pinch();
      await pinch(drift: const Offset(30, 0));
      expect(tool.anchorPoints, anchors);
      expect(state.selectionPath, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('a second finger keeps what was already traced', () async {
      (state, tool) = createLassoTool(EdgeCostMap.build);
      paintLassoSquare(state);
      // 间隔 45 像素：接着上一个锚点描到底，沿途只固定一个
      tool.updateOptions(state, frequency: 80);
      lassoTap(state, const Offset(26, 30), kind: PointerDeviceKind.touch);
      await pumpEventQueue();
      final handler = _handler(state);
      handler.handlePointerDown(
        const PointerDownEvent(pointer: 1, position: Offset(26, 30)),
      );
      for (final point in lassoSteps(
        const Offset(26, 30),
        const Offset(26, 86),
      )) {
        handler.handlePointerMove(
          PointerMoveEvent(pointer: 1, position: point),
        );
      }
      final traced = tool.anchorPoints;
      expect(traced, hasLength(2));

      handler.handlePointerDown(
        const PointerDownEvent(pointer: 2, position: Offset(90, 30)),
      );
      expect(tool.anchorPoints, traced);
      expect(
        state.previewPath!.getBounds().bottom,
        traced.last.dy,
        reason: '未固定的预览段不保留',
      );
    });

    testWidgets('a jittery tap places one anchor', (tester) async {
      final at = await pumpCanvas(tester);
      for (final (index, (x, y)) in [(20.0, 20.0), (90.0, 20.0)].indexed) {
        final finger = await tester.startGesture(at(x, y));
        await finger.moveBy(const Offset(9, 7));
        await finger.moveBy(const Offset(-3, 2));
        await finger.up();
        expect(tool.anchorCount, index + 1);
        expect(tool.anchorPoints.last, Offset(x + 0.5, y + 0.5));
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('dragging on from the last anchor adds only its end', (
      tester,
    ) async {
      final at = await pumpCanvas(tester);
      Future<void> drag(Offset from, Offset to) async {
        final finger = await tester.startGesture(from);
        await finger.moveTo(to);
        await finger.up();
      }

      await drag(at(25, 25), at(75, 25));
      expect(tool.anchorCount, 2);
      await drag(at(82, 34), at(75, 75));
      expect(tool.anchorPoints, const [
        Offset(25.5, 25.5),
        Offset(75.5, 25.5),
        Offset(75.5, 75.5),
      ]);
      // 从别处起笔时，起笔处也是锚点
      await drag(at(40, 100), at(10, 70));
      expect(tool.anchorCount, 5);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('a tap near the start closes the path', (tester) async {
      final at = await pumpCanvas(tester);
      for (final (x, y) in [(20.0, 20.0), (90.0, 20.0), (90.0, 90.0)]) {
        await tester.tapAt(at(x, y));
      }
      expect(tool.canClose, isTrue);
      await tester.tapAt(at(34, 32));
      expect(tool.anchorCount, 0);
      expect(state.selectionPath?.contains(const Offset(80, 40)), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  test('anchors get denser with frequency and search far enough', () {
    const settings = MagneticLassoSettings();
    final sparse = settings.copyWith(frequency: 0);
    final dense = settings.copyWith(frequency: 100);
    expect(sparse.anchorInterval, 160);
    expect(dense.anchorInterval, 16);
    for (final value in [settings, sparse, dense, dense.copyWith(width: 40)]) {
      expect(value.searchRadius, inInclusiveRange(96, 256));
      expect(value.searchRadius, greaterThan(value.anchorInterval));
      expect(value.searchRadius, greaterThan(value.width));
    }
  });

  testWidgets('L cycles through the two available lasso tools', (tester) async {
    final state = EditorState();
    addTearDown(state.dispose);
    await tester.pumpWidget(MaterialApp(home: EditorCanvas(state: state)));
    for (final id in [
      'lasso_selection',
      'magnetic_lasso_selection',
      'lasso_selection',
    ]) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
      await tester.pump();
      expect(state.currentTool!.id, id);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

void _expectSquare(Path path) {
  final bounds = path.getBounds();
  expect(bounds.left, closeTo(lassoSquare.left, 3));
  expect(bounds.top, closeTo(lassoSquare.top, 3));
  expect(bounds.right, closeTo(lassoSquare.right, 3));
  expect(bounds.bottom, closeTo(lassoSquare.bottom, 3));
  expect(path.contains(lassoSquare.center), isTrue);
}

InputHandler _handler(EditorState state) {
  final focus = FocusNode();
  addTearDown(focus.dispose);
  return InputHandler(state: state, focusNode: focus, onStateChanged: () {});
}

KeyEventResult _press(InputHandler handler, LogicalKeyboardKey key) =>
    handler.handleKeyEvent(
      handler.focusNode,
      KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyA,
        logicalKey: key,
        timeStamp: Duration.zero,
      ),
    );
