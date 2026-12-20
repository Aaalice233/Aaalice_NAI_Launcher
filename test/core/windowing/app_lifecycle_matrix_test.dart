import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/core/services/interactive_work_gate.dart';
import 'package:nai_launcher/core/utils/app_background_return.dart';
import 'package:nai_launcher/core/utils/app_lifecycle_visibility.dart';
import 'package:nai_launcher/core/utils/window_state_persistence.dart';

bool _expectedVisible(AppLifecycleState? state) => switch (state) {
  null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
  AppLifecycleState.hidden ||
  AppLifecycleState.paused ||
  AppLifecycleState.detached => false,
};

AppVisibilityChange _expectedTransition(
  AppLifecycleState? from,
  AppLifecycleState to,
) {
  final wasVisible = _expectedVisible(from);
  final nowVisible = _expectedVisible(to);
  if (wasVisible == nowVisible) return AppVisibilityChange.unchanged;
  return nowVisible
      ? AppVisibilityChange.returnedToView
      : AppVisibilityChange.leftView;
}

void main() {
  group('Bucket B4 — AppLifecycleVisibility & 5×5 AppBackgroundReturnTracker matrix', () {
    test('AppLifecycleVisibility partitions null + all 5 AppLifecycleState values', () {
      expect(AppLifecycleVisibility.isVisible(null), isTrue);
      for (final state in AppLifecycleState.values) {
        expect(
          AppLifecycleVisibility.isVisible(state),
          _expectedVisible(state),
          reason: 'Unexpected visibility for $state',
        );
      }
    });

    test(
      'exhaustive 5×5 AppLifecycleState transition matrix (+ null initial = 30 pairs)',
      () {
        final initialStates = <AppLifecycleState?>[
          null,
          ...AppLifecycleState.values,
        ];
        var checkedPairs = 0;

        for (final from in initialStates) {
          for (final to in AppLifecycleState.values) {
            final tracker = AppBackgroundReturnTracker(initialState: from);
            expect(
              tracker.isVisible,
              _expectedVisible(from),
              reason: 'Initial visibility mismatch for from=$from',
            );

            final change = tracker.observe(to);
            final expected = _expectedTransition(from, to);
            expect(
              change,
              expected,
              reason: 'Transition $from -> $to produced $change, expected $expected',
            );
            expect(
              tracker.isVisible,
              _expectedVisible(to),
              reason: 'Post-transition visibility mismatch for $from -> $to',
            );

            final boolTracker = AppBackgroundReturnTracker(initialState: from);
            expect(
              boolTracker.returnedToView(to),
              expected == AppVisibilityChange.returnedToView,
              reason: 'returnedToView($to) mismatch from $from',
            );
            checkedPairs++;
          }
        }

        // 6 initial states (null + 5 lifecycle states) × 5 target states = 30.
        expect(checkedPairs, 30);
      },
    );

    test('multi-step platform lifecycle sequences maintain exact return semantics', () {
      final scenarios = <String, List<(AppLifecycleState, AppVisibilityChange)>>{
        'desktop focus loss and regain (never leaves view)': [
          (AppLifecycleState.inactive, AppVisibilityChange.unchanged),
          (AppLifecycleState.resumed, AppVisibilityChange.unchanged),
          (AppLifecycleState.inactive, AppVisibilityChange.unchanged),
          (AppLifecycleState.resumed, AppVisibilityChange.unchanged),
        ],
        'Windows minimize and restore': [
          (AppLifecycleState.inactive, AppVisibilityChange.unchanged),
          (AppLifecycleState.hidden, AppVisibilityChange.leftView),
          (AppLifecycleState.inactive, AppVisibilityChange.returnedToView),
          (AppLifecycleState.resumed, AppVisibilityChange.unchanged),
        ],
        'Android background, pause, and foreground resume': [
          (AppLifecycleState.inactive, AppVisibilityChange.unchanged),
          (AppLifecycleState.hidden, AppVisibilityChange.leftView),
          (AppLifecycleState.paused, AppVisibilityChange.unchanged),
          (AppLifecycleState.hidden, AppVisibilityChange.unchanged),
          (AppLifecycleState.inactive, AppVisibilityChange.returnedToView),
          (AppLifecycleState.resumed, AppVisibilityChange.unchanged),
        ],
        'macOS tray hide and Dock reopen': [
          (AppLifecycleState.hidden, AppVisibilityChange.leftView),
          (AppLifecycleState.detached, AppVisibilityChange.unchanged),
          (AppLifecycleState.resumed, AppVisibilityChange.returnedToView),
        ],
      };

      for (final MapEntry(:key, :value) in scenarios.entries) {
        final tracker = AppBackgroundReturnTracker(
          initialState: AppLifecycleState.resumed,
        );
        for (final (nextState, expectedChange) in value) {
          expect(
            tracker.observe(nextState),
            expectedChange,
            reason: '$key failed at $nextState',
          );
        }
      }
    });
  });

  group('Bucket B4 — Exhaustive 5×5 InteractiveWorkGate admission matrix', () {
    tearDown(() {
      WidgetsBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
    });

    testWidgets(
      'blocks queued work on hidden/paused/detached and admits on resumed/inactive across all 25 pairs',
      (tester) async {
        for (final from in AppLifecycleState.values) {
          for (final to in AppLifecycleState.values) {
            final gate = InteractiveWorkGate.forTesting();
            tester.binding.handleAppLifecycleStateChanged(from);
            gate.handleLifecycleStateChanged(from);
            tester.binding.handleAppLifecycleStateChanged(to);
            gate.handleLifecycleStateChanged(to);

            var executed = false;
            final work = gate.runWhenIdle(
              quietPeriod: Duration.zero,
              pollInterval: const Duration(milliseconds: 5),
              action: () async => executed = true,
            );
            await tester.pump(const Duration(milliseconds: 25));

            final shouldAdmit = _expectedVisible(to);
            expect(
              executed,
              shouldAdmit,
              reason: 'InteractiveWorkGate admission mismatch for $from -> $to',
            );

            if (!shouldAdmit) {
              // Restore to resumed so queued work drains cleanly before next pair.
              tester.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
              gate.handleLifecycleStateChanged(AppLifecycleState.resumed);
              await tester.pump(const Duration(milliseconds: 25));
            }
            await work;
            expect(executed, isTrue);
          }
        }
      },
    );

    testWidgets(
      'defers quiet-period work on background return (hidden/paused/detached -> resumed) '
      'but not on focus-only bounce (inactive -> resumed)',
      (tester) async {
        // InteractiveWorkGate compares real DateTime.now() against quietPeriod,
        // so deferral timing must run inside tester.runAsync().
        await tester.runAsync(() async {
          for (final backgroundState in const [
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
            AppLifecycleState.detached,
          ]) {
            final gate = InteractiveWorkGate.forTesting();
            tester.binding.handleAppLifecycleStateChanged(backgroundState);
            gate.handleLifecycleStateChanged(backgroundState);
            tester.binding.handleAppLifecycleStateChanged(
              AppLifecycleState.resumed,
            );
            gate.handleLifecycleStateChanged(AppLifecycleState.resumed);

            var ran = false;
            final sw = Stopwatch()..start();
            final future = gate.runWhenIdle(
              quietPeriod: const Duration(milliseconds: 80),
              pollInterval: const Duration(milliseconds: 10),
              action: () async => ran = true,
            );
            await Future<void>.delayed(const Duration(milliseconds: 20));
            expect(
              ran,
              isFalse,
              reason:
                  'Expected return deferral after $backgroundState -> resumed',
            );
            await future;
            expect(ran, isTrue);
            expect(
              sw.elapsed,
              greaterThanOrEqualTo(const Duration(milliseconds: 60)),
              reason:
                  'Background return $backgroundState -> resumed bypassed quietPeriod',
            );
          }

          // Focus-only bounce (inactive -> resumed) does NOT create an interaction delay.
          final focusGate = InteractiveWorkGate.forTesting();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          focusGate.handleLifecycleStateChanged(AppLifecycleState.inactive);
          focusGate.setWindowFocused(false);
          focusGate.setWindowFocused(true);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          focusGate.handleLifecycleStateChanged(AppLifecycleState.resumed);

          var ranOnRefocus = false;
          final focusSw = Stopwatch()..start();
          await focusGate.runWhenIdle(
            quietPeriod: const Duration(seconds: 2),
            pollInterval: const Duration(milliseconds: 10),
            action: () async => ranOnRefocus = true,
          );
          expect(ranOnRefocus, isTrue);
          expect(
            focusSw.elapsed,
            lessThan(const Duration(milliseconds: 500)),
            reason: 'Focus-only bounce (inactive -> resumed) must not defer work',
          );
        });
      },
    );
  });

  group('Bucket B4 — Windows / Android / macOS platform lifecycle & window contracts', () {
    test('PlatformCapabilities matrix separates Windows, macOS, and Android contracts', () {
      final win = PlatformCapabilities.forPlatform(TargetPlatform.windows);
      final mac = PlatformCapabilities.forPlatform(TargetPlatform.macOS);
      final android = PlatformCapabilities.forPlatform(TargetPlatform.android);

      expect(win.isDesktop, isTrue);
      expect(win.supportsDesktopWindowControls, isTrue);
      expect(win.supportsSystemTray, isTrue);
      expect(win.requiresExternalInstallerFlow, isFalse);

      expect(mac.isDesktop, isTrue);
      expect(mac.supportsDesktopWindowControls, isTrue);
      expect(mac.supportsSystemTray, isTrue);

      expect(android.isMobile, isTrue);
      expect(android.supportsDesktopWindowControls, isFalse);
      expect(android.supportsSystemTray, isFalse);
      expect(android.supportsInAppPackageInstall, isTrue);
      expect(android.requiresExternalInstallerFlow, isTrue);
    });

    test('Windows window restore clamps minimized -32000 sentinel and off-screen bounds', () {
      const workAreas = [Rect.fromLTWH(0, 0, 1920, 1040)];

      for (final corruptSnapshot in const [
        WindowStateSnapshot(
          normalBounds: Rect.fromLTWH(-32000, -32000, 160, 28),
          maximized: false,
        ),
        WindowStateSnapshot(
          normalBounds: Rect.fromLTWH(-32000, -32000, 0, 0),
          maximized: true,
        ),
        WindowStateSnapshot(
          normalBounds: Rect.fromLTWH(99999, 99999, 1280, 800),
          maximized: false,
        ),
      ]) {
        final plan = resolveWindowRestorePlan(
          snapshot: corruptSnapshot,
          workAreas: workAreas,
          primaryWorkArea: workAreas.first,
        );
        expect(plan.normalBounds.width, greaterThanOrEqualTo(minimumWindowWidth));
        expect(plan.normalBounds.height, greaterThanOrEqualTo(minimumWindowHeight));
        expect(
          plan.normalBounds.overlaps(workAreas.first),
          isTrue,
          reason: 'Restored bounds fell off-screen for $corruptSnapshot',
        );
        expect(plan.normalBounds.left, greaterThan(-32000));
        expect(plan.normalBounds.top, greaterThan(-32000));
      }
    });

    test('Windows runner keeps dual WM_SIZE/WM_WINDOWPOSCHANGED resize & iconic guard', () {
      final win32 = File('windows/runner/win32_window.cpp').readAsStringSync();
      expect(win32, contains('case WM_SIZE:'));
      expect(win32, contains('case WM_WINDOWPOSCHANGED:'));
      expect(win32, contains('QueueChildContentResize()'));
      expect(win32, contains('IsIconic(window_handle_)'));
      expect(win32, contains('child_resize_pending_ = false;'));
    });

    test('macOS AppDelegate preserves tray persistence, Dock reopen, and lock release', () {
      final delegate = File('macos/Runner/AppDelegate.swift').readAsStringSync();
      expect(
        delegate,
        contains('applicationShouldTerminateAfterLastWindowClosed'),
      );
      expect(delegate, contains('return false'));
      expect(delegate, contains('applicationShouldHandleReopen'));
      expect(delegate, contains('makeKeyAndOrderFront'));
      expect(delegate, contains('applicationSupportsSecureRestorableState'));
      expect(delegate, contains('applicationWillTerminate'));
      expect(delegate, contains('flock(Self.primaryInstanceLock, LOCK_UN)'));
    });

    test('Android MainActivity wires foreground generation service and cleans channels onDestroy', () {
      final activity = File(
        'android/app/src/main/kotlin/com/aaalice/nai_launcher/MainActivity.kt',
      ).readAsStringSync();
      expect(activity, contains('GenerationForegroundService'));
      expect(activity, contains('override fun onNewIntent('));
      expect(activity, contains('override fun onActivityResult('));
      expect(activity, contains('override fun onDestroy()'));
      expect(activity, contains('generationServiceChannel?.setMethodCallHandler(null)'));
      expect(activity, contains('fileExportChannel?.dispose()'));
      expect(activity, contains('appInstaller?.dispose()'));
    });
  });
}
