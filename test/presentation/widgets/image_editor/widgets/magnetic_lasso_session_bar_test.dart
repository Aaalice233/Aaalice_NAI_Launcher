import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/magnetic_lasso/edge_cost_map.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/adaptive/interaction_policy.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/canvas/editor_canvas.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/core/editor_state.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/image_editor_types.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/tools/selection/magnetic_lasso_selection_tool.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/widgets/magnetic_lasso_session_bar.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/widgets/outpaint_edge_drag_overlay.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../image_editor_workspace_harness.dart';
import '../tools/magnetic_lasso_test_helpers.dart';

const _corners = [Offset(100, 100), Offset(300, 100), Offset(300, 300)];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final bar = find.byKey(const ValueKey('magnetic-lasso-session-bar'));
  Finder button(String label) => find.descendant(
    of: bar,
    matching: find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((widget) => widget is ButtonStyleButton),
    ),
  );
  bool isEnabled(WidgetTester tester, String label) =>
      tester.widget<ButtonStyleButton>(button(label)).enabled;

  /// 等边缘图备好：读回像素走真实异步，后续步骤排在测试时钟里，两边要轮流推进
  Future<void> pumpUntilEdgesReady(
    WidgetTester tester,
    MagneticLassoSelectionTool tool,
  ) async {
    do {
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
    } while (tool.isPreparingEdges);
  }

  /// 换成同步计算边缘的工具，不启动后台 isolate
  Future<(EditorState, MagneticLassoSelectionTool)> pumpWorkspace(
    WidgetTester tester, {
    Size viewSize = const Size(1180, 760),
    double textScale = 1,
    String locale = 'en',
    ImageEditorMode mode = ImageEditorMode.edit,
    InteractionPolicy policy = InteractionPolicy.touchFirst,
  }) async {
    final (_, session) = await pumpEditorWorkspace(
      tester,
      viewSize: viewSize,
      textScale: textScale,
      locale: locale,
      mode: mode,
      policy: policy,
    );
    final state = session.editorState;
    final tool = MagneticLassoSelectionTool(buildEdgeMap: EdgeCostMap.build);
    addTearDown(tool.dispose);
    state.setTool(tool);
    await tester.pump();
    addTearDown(() => state.setToolById('brush'));
    return (state, tool);
  }

  for (final locale in ['en', 'ja']) {
    for (final viewSize in [...editorPanelViewSizes, const Size(780, 360)]) {
      for (final textScale in [1.0, 3.0]) {
        testWidgets('$locale ${viewSize.width.toInt()}x'
            '${viewSize.height.toInt()} ${textScale}x keeps the path actions '
            'on the canvas', (tester) async {
          final l10n = lookupAppLocalizations(Locale(locale));
          final (state, tool) = await pumpWorkspace(
            tester,
            viewSize: viewSize,
            textScale: textScale,
            locale: locale,
          );
          expect(bar, findsNothing);

          for (final corner in _corners) {
            lassoTap(state, corner);
          }
          await tester.pump();
          expect(tester.takeException(), isNull);
          final canvas = tester.getRect(find.byType(EditorCanvas));
          final surface = tester.getRect(bar);
          expect(surface.left, greaterThanOrEqualTo(canvas.left));
          expect(surface.right, lessThanOrEqualTo(canvas.right));
          expect(surface.bottom, lessThanOrEqualTo(canvas.bottom));
          for (final label in [
            l10n.common_cancel,
            l10n.editor_magneticLassoRemoveAnchor,
            l10n.editor_magneticLassoClose,
          ]) {
            expect(tester.getSize(button(label)).height, greaterThan(43));
          }

          tool.onEscape(state);
          await tester.pump();
          expect(bar, findsNothing);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }
  }

  testWidgets('the buttons remove, close and cancel', (tester) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final (state, tool) = await pumpWorkspace(tester);
    lassoTap(state, _corners.first);
    await pumpUntilEdgesReady(tester, tool);
    lassoTap(state, _corners[1]);
    lassoTap(state, _corners[2]);
    await tester.pump();
    expect(isEnabled(tester, l10n.editor_magneticLassoClose), isTrue);

    await tester.tap(button(l10n.editor_magneticLassoRemoveAnchor));
    await tester.pump();
    expect(tool.anchorCount, 2);
    expect(isEnabled(tester, l10n.editor_magneticLassoClose), isFalse);

    lassoTap(state, _corners[2]);
    await tester.pump();
    await tester.tap(button(l10n.editor_magneticLassoClose));
    await tester.pump();
    expect(state.selectionPath?.contains(const Offset(280, 140)), isTrue);
    expect(bar, findsNothing);

    state.clearSelection();
    lassoTap(state, _corners.first);
    await tester.pump();
    await tester.tap(button(l10n.common_cancel));
    await tester.pump();
    expect(tool.anchorCount, 0);
    expect(state.previewPath, isNull);
    expect(bar, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  Future<void> pumpBar(WidgetTester tester, EditorState state) =>
      tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: InteractionPolicyScope(
            initialPolicy: InteractionPolicy.touchFirst,
            child: Center(child: MagneticLassoSessionBar(state: state)),
          ),
        ),
      );

  testWidgets('closing waits for the edges', (tester) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final ready = Completer<void>();
    final (state, tool) = createLassoTool((rgba, width, height) async {
      await ready.future;
      return EdgeCostMap.build(rgba, width, height);
    });
    await pumpBar(tester, state);
    for (final point in const [
      Offset(20, 20),
      Offset(90, 20),
      Offset(90, 90),
    ]) {
      lassoTap(state, point);
    }
    await tester.pump();
    final progress = find.descendant(
      of: bar,
      matching: find.byType(CircularProgressIndicator),
    );
    expect(tool.canClose, isTrue);
    expect(progress, findsOneWidget);
    expect(isEnabled(tester, l10n.editor_magneticLassoClose), isFalse);
    expect(isEnabled(tester, l10n.common_cancel), isTrue);

    ready.complete();
    await pumpUntilEdgesReady(tester, tool);
    expect(progress, findsNothing);
    expect(isEnabled(tester, l10n.editor_magneticLassoClose), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a closed path can go straight into the mask', (tester) async {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final fillBar = find.byKey(const ValueKey('magnetic-lasso-fill-bar'));
    final (state, _) = createLassoTool(EdgeCostMap.build);
    await pumpBar(tester, state);
    final selection = Path()..addRect(const Rect.fromLTWH(20, 20, 60, 60));
    state.setSelection(selection);
    await tester.pump();
    expect(fillBar, findsNothing, reason: '没有蒙版的会话不提供填入');

    var fills = 0;
    state.setSelectionMaskFillHandler(() async => fills++);
    state.clearSelection();
    state.setSelection(selection);
    await tester.pump();
    final fill = find.widgetWithText(FilledButton, l10n.selection_fillIntoMask);
    expect(tester.getSize(fill).height, greaterThanOrEqualTo(44));
    await tester.tap(fill);
    expect(fills, 1);

    // 描下一条路径时让位给路径操作
    lassoTap(state, const Offset(100, 100));
    await tester.pump();
    expect(fillBar, findsNothing);
    expect(bar, findsOneWidget);
    await tester.tap(button(l10n.common_cancel));
    await tester.pump();
    expect(fillBar, findsOneWidget);
    await tester.tap(find.text(l10n.selection_clear_selection));
    await tester.pump();
    expect(state.selectionPath, isNull);
    expect(fillBar, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a mouse-only session shows no buttons', (tester) async {
    final (state, tool) = await pumpWorkspace(
      tester,
      policy: const InteractionPolicy(
        modality: InteractionModality.pointer,
        touchAvailable: false,
        precisePointerAvailable: true,
      ),
    );
    for (final corner in _corners) {
      lassoTap(state, corner);
    }
    await tester.pump();
    expect(tool.anchorCount, 3);
    expect(bar, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('frame edges take anchors instead of resizing the frame', (
    tester,
  ) async {
    final (state, tool) = await pumpWorkspace(
      tester,
      mode: ImageEditorMode.inpaint,
    );
    final frame = state.frame;
    expect(find.byType(OutpaintEdgeDragOverlay), findsNothing);

    final canvas = tester.getTopLeft(find.byType(EditorCanvas));
    final view = state.canvasController;
    // 左上角有聚焦卡片、底部有操作条，只点右侧的框边
    for (final point in [
      frame.topRight + const Offset(-1, 1),
      frame.centerRight,
      frame.centerRight + const Offset(0, 80),
    ]) {
      await tester.tapAt(canvas + view.canvasToScreen(point, frame: frame));
    }
    await tester.pump();
    expect(tool.anchorCount, 3);
    expect(state.previewPath, isNotNull);
    expect(state.frame, frame);

    state.setToolById('brush');
    await tester.pump();
    expect(find.byType(OutpaintEdgeDragOverlay), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
