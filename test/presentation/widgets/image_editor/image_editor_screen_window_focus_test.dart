import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/windows_focus_loss_key_release.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/adaptive/interaction_policy.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/canvas/editor_canvas.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/canvas/layer_painter.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/image_editor_screen.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/image_editor_workspace.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/window_focus_simulation.dart';

final _desktop = TargetPlatformVariant.only(TargetPlatform.windows);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('编辑器开着时按住 Alt 切走窗口，回来后画笔可用', (tester) async {
    final navigator = await _pumpHost(tester);
    await _openInpaintEditor(tester, navigator);

    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.altLeft,
      platform: 'windows',
    );
    expect(_workspace(tester).debugCurrentToolId, 'color_picker');
    await _leaveAndReturn(tester);

    await _expectBrushPaints(tester);
  }, variant: _desktop);

  testWidgets('打开编辑器前按住 Alt 切走过窗口，画笔可用', (tester) async {
    final navigator = await _pumpHost(tester);
    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.altLeft,
      platform: 'windows',
    );
    await _leaveAndReturn(tester);

    await _openInpaintEditor(tester, navigator);

    await _expectBrushPaints(tester);
  }, variant: _desktop);

  testWidgets('编辑器开着时按住空格切走窗口，回来后拖动是涂抹而不是平移', (tester) async {
    final navigator = await _pumpHost(tester);
    await _openInpaintEditor(tester, navigator);

    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.space,
      platform: 'windows',
    );
    await _leaveAndReturn(tester);

    await _expectBrushPaints(tester);
  }, variant: _desktop);
}

Future<GlobalKey<NavigatorState>> _pumpHost(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1600, 900);
  addTearDown(tester.view.reset);

  final keyRelease = WindowsFocusLossKeyRelease();
  tester.binding.addObserver(keyRelease);
  addTearDown(() => tester.binding.removeObserver(keyRelease));
  // 焦点管理器创建时平台还不是 Windows，不补这一步失焦时就不会挂起焦点。
  tester.binding.focusManager.listenToApplicationLifecycleChangesIfSupported();

  final navigator = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    MaterialApp(
      navigatorKey: navigator,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => InteractionPolicyScope(
        initialPolicy: InteractionPolicy.neutral,
        child: child!,
      ),
      home: const Scaffold(body: TextField()),
    ),
  );
  await tester.pumpAndSettle();
  return navigator;
}

Future<void> _openInpaintEditor(
  WidgetTester tester,
  GlobalKey<NavigatorState> navigator,
) async {
  navigator.currentState!.push<ImageEditorResult>(
    MaterialPageRoute(
      builder: (_) => const ImageEditorScreen(
        initialSize: Size(512, 512),
        mode: ImageEditorMode.inpaint,
        debugDisableDropRegion: true,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// 切走窗口再回来，期间不送来任何真实的按键抬起。
Future<void> _leaveAndReturn(WidgetTester tester) async {
  await blurWindow(tester);
  await focusWindow(tester);
}

Future<void> _expectBrushPaints(WidgetTester tester) async {
  final workspace = _workspace(tester);
  expect(workspace.debugCurrentToolId, 'brush');

  final center = tester.getCenter(find.byType(EditorCanvas));
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  await mouse.moveTo(center);
  await tester.pump();
  expect(_brushRing, paints..circle());

  final strokes = workspace.debugActiveLayerStrokeCount;
  await mouse.down(center);
  await mouse.moveBy(const Offset(60, 30));
  await mouse.moveBy(const Offset(60, 30));
  await mouse.up();
  await tester.pump();
  expect(workspace.debugActiveLayerStrokeCount, strokes + 1);
}

ImageEditorWorkspaceState _workspace(WidgetTester tester) =>
    tester.state(find.byType(ImageEditorWorkspace));

final Finder _brushRing = find.byWidgetPredicate(
  (widget) => widget is CustomPaint && widget.painter is CursorPainter,
);
