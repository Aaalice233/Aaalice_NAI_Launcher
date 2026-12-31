import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// 窗口失去焦点时，抬起框架仍记为按下的键。
///
/// 此后的真实抬起会送往别的窗口，Flutter Windows Engine 只补报 Ctrl 与 Shift。
/// 上游问题：https://github.com/flutter/flutter/issues/193948
class WindowsFocusLossKeyRelease with WidgetsBindingObserver {
  @visibleForTesting
  WindowsFocusLossKeyRelease();

  static final WindowsFocusLossKeyRelease instance =
      WindowsFocusLossKeyRelease();

  // Engine 只对照自身记录校正这些键：代为抬起后，按着它们回到窗口不会再收到按下。
  static final Set<PhysicalKeyboardKey> _engineSyncedKeys = {
    PhysicalKeyboardKey.controlLeft,
    PhysicalKeyboardKey.controlRight,
    PhysicalKeyboardKey.shiftLeft,
    PhysicalKeyboardKey.shiftRight,
  };

  bool _installed = false;

  void install() {
    if (!Platform.isWindows || _installed) return;
    _installed = true;
    WidgetsBinding.instance.addObserver(this);
  }

  // 不能改用 lifecycle：inactive 与 resumed 到来时焦点都不在原控件上，控件收不到抬起。
  @override
  void didChangeViewFocus(ViewFocusEvent event) {
    if (event.state != ViewFocusState.unfocused) return;

    // 派发抬起会改动按键集合，须先生成全部事件。
    final keyboard = HardwareKeyboard.instance;
    final releases = [
      for (final physical in keyboard.physicalKeysPressed)
        if (!_engineSyncedKeys.contains(physical))
          _releaseOf(physical, keyboard.lookUpLayout(physical)!),
    ];
    for (final release in releases) {
      PlatformDispatcher.instance.onKeyData?.call(release);
    }
  }

  KeyData _releaseOf(PhysicalKeyboardKey physical, LogicalKeyboardKey logical) {
    return KeyData(
      timeStamp: Duration.zero,
      type: KeyEventType.up,
      physical: physical.usbHidUsage,
      logical: logical.keyId,
      character: null,
      synthesized: true,
    );
  }
}
