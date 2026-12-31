import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

/// 按 Windows 引擎的顺序模拟窗口失去焦点：先是视图焦点，再是 lifecycle。
Future<void> blurWindow(WidgetTester tester) => _changeWindowFocus(
  tester,
  ViewFocusState.unfocused,
  AppLifecycleState.inactive,
);

/// 与 [blurWindow] 相对，模拟窗口重新获得焦点。
Future<void> focusWindow(WidgetTester tester) => _changeWindowFocus(
  tester,
  ViewFocusState.focused,
  AppLifecycleState.resumed,
);

Future<void> _changeWindowFocus(
  WidgetTester tester,
  ViewFocusState focus,
  AppLifecycleState lifecycle,
) async {
  tester.binding.handleViewFocusChanged(
    ViewFocusEvent(
      viewId: tester.view.viewId,
      state: focus,
      direction: ViewFocusDirection.undefined,
    ),
  );
  tester.binding.handleAppLifecycleStateChanged(lifecycle);
  await tester.pumpAndSettle();
}
