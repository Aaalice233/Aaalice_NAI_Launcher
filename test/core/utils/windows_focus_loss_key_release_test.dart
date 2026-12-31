import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/windows_focus_loss_key_release.dart';

import '../../helpers/window_focus_simulation.dart';

void main() {
  for (final key in [
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.keyB,
  ]) {
    testWidgets('失焦时抬起 ${key.debugName}，焦点控件收到合成抬起', (tester) async {
      final received = await _pumpFocusedControl(tester);
      await _press(tester, key);

      await blurWindow(tester);

      expect(received, [_isSynthesizedUp(key)]);
      expect(HardwareKeyboard.instance.logicalKeysPressed, isEmpty);
    });
  }

  for (final key in [
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
  ]) {
    testWidgets('失焦时 ${key.debugName} 保持按下', (tester) async {
      final received = await _pumpFocusedControl(tester);
      await _press(tester, key);

      await blurWindow(tester);

      expect(received, isEmpty);
      expect(HardwareKeyboard.instance.logicalKeysPressed, {key});
    });
  }

  testWidgets('同时按着多个键时只留下引擎会校正的键', (tester) async {
    final received = await _pumpFocusedControl(tester);
    await _press(tester, LogicalKeyboardKey.controlLeft);
    await _press(tester, LogicalKeyboardKey.altLeft);
    await _press(tester, LogicalKeyboardKey.space);

    await blurWindow(tester);

    expect(received, [
      _isSynthesizedUp(LogicalKeyboardKey.altLeft),
      _isSynthesizedUp(LogicalKeyboardKey.space),
    ]);
    expect(HardwareKeyboard.instance.logicalKeysPressed, {
      LogicalKeyboardKey.controlLeft,
    });
  });

  testWidgets('重映射到其他物理键的 Ctrl 照常抬起', (tester) async {
    final received = await _pumpFocusedControl(tester);
    await _press(
      tester,
      LogicalKeyboardKey.controlLeft,
      physicalKey: PhysicalKeyboardKey.capsLock,
    );
    expect(HardwareKeyboard.instance.isControlPressed, isTrue);

    await blurWindow(tester);

    expect(received, [_isSynthesizedUp(LogicalKeyboardKey.controlLeft)]);
    expect(HardwareKeyboard.instance.isControlPressed, isFalse);
  });

  testWidgets('窗口获得焦点时不抬起按键', (tester) async {
    final received = await _pumpFocusedControl(tester);
    await _press(tester, LogicalKeyboardKey.altLeft);

    await focusWindow(tester);

    expect(received, isEmpty);
    expect(HardwareKeyboard.instance.isAltPressed, isTrue);
  });

  testWidgets('没有按着的键时失焦不发送事件', (tester) async {
    final received = await _pumpFocusedControl(tester);

    await blurWindow(tester);

    expect(received, isEmpty);
  });

  testWidgets('引擎随后补发重复的抬起不影响下一次按键', (tester) async {
    await _pumpFocusedControl(tester);
    await _press(tester, LogicalKeyboardKey.altLeft);
    await blurWindow(tester);
    await focusWindow(tester);

    PlatformDispatcher.instance.onKeyData!(
      KeyData(
        timeStamp: Duration.zero,
        type: KeyEventType.up,
        physical: PhysicalKeyboardKey.altLeft.usbHidUsage,
        logical: LogicalKeyboardKey.altLeft.keyId,
        character: null,
        synthesized: true,
      ),
    );
    expect(tester.takeException(), isNull);
    expect(HardwareKeyboard.instance.isAltPressed, isFalse);

    await tester.sendKeyDownEvent(
      LogicalKeyboardKey.altLeft,
      platform: 'windows',
    );
    expect(HardwareKeyboard.instance.isAltPressed, isTrue);
    await tester.sendKeyUpEvent(
      LogicalKeyboardKey.altLeft,
      platform: 'windows',
    );
    expect(HardwareKeyboard.instance.isAltPressed, isFalse);
  });
}

/// 注册被测监听器并放一个持有焦点的控件，返回它收到的抬起事件。
Future<List<KeyUpEvent>> _pumpFocusedControl(WidgetTester tester) async {
  final keyRelease = WindowsFocusLossKeyRelease();
  tester.binding.addObserver(keyRelease);
  addTearDown(() => tester.binding.removeObserver(keyRelease));

  final received = <KeyUpEvent>[];
  await tester.pumpWidget(
    Focus(
      autofocus: true,
      onKeyEvent: (_, event) {
        if (event is KeyUpEvent) received.add(event);
        return KeyEventResult.handled;
      },
      child: const SizedBox.shrink(),
    ),
  );
  await tester.pump();
  return received;
}

Future<void> _press(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  PhysicalKeyboardKey? physicalKey,
}) async {
  await tester.sendKeyDownEvent(
    key,
    platform: 'windows',
    physicalKey: physicalKey,
  );
  expect(HardwareKeyboard.instance.logicalKeysPressed, contains(key));
}

Matcher _isSynthesizedUp(LogicalKeyboardKey key) => isA<KeyUpEvent>()
    .having((event) => event.logicalKey, 'logicalKey', key)
    .having((event) => event.synthesized, 'synthesized', isTrue);
