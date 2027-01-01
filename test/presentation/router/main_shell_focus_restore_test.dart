import 'dart:ui'
    show
        PointerDeviceKind,
        ViewFocusDirection,
        ViewFocusEvent,
        ViewFocusState;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nai_launcher/core/constants/app_version.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/core/shortcuts/default_shortcuts.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/data/services/account_manager_provider.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/agent_chat/providers/agent_chat_state.dart';
import 'package:nai_launcher/presentation/mcp/providers/mcp_server_notifier.dart';
import 'package:nai_launcher/presentation/mcp/services/mcp_approval_coordinator.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/router/app_branch.dart';
import 'package:nai_launcher/presentation/router/app_shell.dart';
import 'package:nai_launcher/presentation/widgets/shortcuts/shortcut_aware_widget.dart';
import 'package:package_info_plus/package_info_plus.dart';

class _Harness {
  _Harness(this.tester, this.router, this.container);

  final WidgetTester tester;
  final GoRouter router;
  final ProviderContainer container;
  int generations = 0;
  int refreshes = 0;
  int pageButtonPresses = 0;

  String get location => router.routerDelegate.currentConfiguration.uri.path;

  Future<void> go(AppBranch branch) async {
    router.go(_path(branch));
    await tester.pumpAndSettle();
  }

  Future<void> press(LogicalKeyboardKey key, {bool control = false}) async {
    if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(key);
    if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  Future<void> pressGenerate() =>
      press(LogicalKeyboardKey.enter, control: true);

  Future<void> pressRefresh() => press(LogicalKeyboardKey.f5);
}

String _path(AppBranch branch) => '/branch/${branch.index}';

Widget _stubPage(
  AppBranch branch,
  ShortcutContext contextType,
  String shortcutId,
  VoidCallback onShortcut, {
  VoidCallback? onButton,
}) {
  return Material(
    child: PageShortcuts(
      contextType: contextType,
      shortcuts: {shortcutId: onShortcut},
      child: Column(
        children: [
          SizedBox(
            width: 240,
            child: TextField(key: ValueKey('field-${branch.name}')),
          ),
          Expanded(
            child: SizedBox.expand(key: ValueKey('blank-${branch.name}')),
          ),
          TextButton(
            onPressed: onButton ?? () {},
            child: Text('last-${branch.name}'),
          ),
        ],
      ),
    ),
  );
}

Future<_Harness> _pumpShell(WidgetTester tester) async {
  final container = ProviderContainer(
    overrides: [
      accountManagerNotifierProvider.overrideWith(_TestAccountManager.new),
      authNotifierProvider.overrideWith(_UnauthenticatedAuth.new),
      shortcutConfigNotifierProvider.overrideWith(_DefaultShortcutConfig.new),
      mcpServerNotifierProvider.overrideWith(_TestMcpServer.new),
    ],
  );
  addTearDown(container.dispose);
  late final _Harness harness;
  final router = GoRouter(
    initialLocation: _path(AppBranch.generation),
    routes: [
      StatefulShellRoute(
        navigatorContainerBuilder: (context, navigationShell, children) =>
            MainShell(navigationShell: navigationShell, children: children),
        builder: (context, state, navigationShell) => navigationShell,
        branches: [
          for (final branch in AppBranch.values)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: _path(branch),
                  builder: (context, state) => switch (branch) {
                    AppBranch.generation => _stubPage(
                      branch,
                      ShortcutContext.generation,
                      ShortcutIds.generateImage,
                      () => harness.generations++,
                      onButton: () => harness.pageButtonPresses++,
                    ),
                    AppBranch.localGallery => _stubPage(
                      branch,
                      ShortcutContext.gallery,
                      ShortcutIds.refreshGallery,
                      () => harness.refreshes++,
                    ),
                    _ => const SizedBox.expand(),
                  },
                ),
              ],
            ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  harness = _Harness(tester, router, container);

  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1400, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return harness;
}

FocusNode _focusOf(WidgetTester tester, Finder finder) =>
    Focus.of(tester.element(finder));

bool _focusInside(WidgetTester tester, Finder finder) {
  final primaryContext = FocusManager.instance.primaryFocus?.context;
  if (primaryContext == null) return false;
  final target = tester.element(finder);
  var inside = false;
  primaryContext.visitAncestorElements((element) {
    inside = identical(element, target);
    return !inside;
  });
  return inside || identical(primaryContext, target);
}

final _desktop = TargetPlatformVariant.only(TargetPlatform.windows);

// 模拟引擎发来的视图焦点事件；窗口重新获得焦点时 Windows 引擎发的方向是 undefined
Future<void> _sendViewFocus(WidgetTester tester, ViewFocusState state) async {
  tester.binding.platformDispatcher.onViewFocusChange?.call(
    ViewFocusEvent(
      viewId: tester.view.viewId,
      state: state,
      direction: ViewFocusDirection.undefined,
    ),
  );
  await tester.pump();
}

// 让视图先处于聚焦态；清理放在用例结束后，它会对仍聚焦的视图补发一次失焦
Future<void> _focusView(WidgetTester tester) async {
  addTearDown(tester.binding.platformDispatcher.resetFocusedViewTestValues);
  await _sendViewFocus(tester, ViewFocusState.focused);
}

// 框架经 requestViewFocusChange 发给引擎的请求数
int _viewFocusRequests(WidgetTester tester) =>
    tester.binding.platformDispatcher.testFocusEvents.length;

bool _focusParkedAtRoot() => identical(
  FocusManager.instance.primaryFocus,
  FocusManager.instance.rootScope,
);

void main() {
  setUpAll(() async {
    PackageInfo.setMockInitialValues(
      appName: 'Aaalice NAI Launcher',
      packageName: 'nai_launcher',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    await AppVersion.initialize();
  });

  testWidgets('切回已访问的分支后页面快捷键可用，隐藏分支的快捷键不触发', (tester) async {
    final harness = await _pumpShell(tester);
    await harness.go(AppBranch.localGallery);
    await harness.go(AppBranch.generation);

    await harness.pressGenerate();
    await harness.pressRefresh();
    expect(harness.generations, 1);
    expect(harness.refreshes, 0);

    await harness.go(AppBranch.localGallery);
    await harness.pressRefresh();
    await harness.pressGenerate();
    expect(harness.refreshes, 1);
    expect(harness.generations, 1);
  });

  testWidgets('关闭外壳面板后焦点回到当前页面', (tester) async {
    final harness = await _pumpShell(tester);

    harness.container.read(shellPanelProvider.notifier).open(ShellPanel.queue);
    await tester.pumpAndSettle();
    harness.container.read(shellPanelProvider.notifier).close();
    await tester.pumpAndSettle();

    await harness.pressGenerate();
    expect(harness.generations, 1);
  });

  testWidgets('离开时停在输入框的分支切回后不重新聚焦输入框，页面快捷键可用', (tester) async {
    final harness = await _pumpShell(tester);
    await harness.go(AppBranch.localGallery);
    final field = find.byKey(const ValueKey('field-localGallery'));
    await tester.tap(field, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(_focusInside(tester, field), isTrue);

    await harness.go(AppBranch.generation);
    await harness.go(AppBranch.localGallery);

    expect(_focusInside(tester, field), isFalse);
    await harness.pressRefresh();
    expect(harness.refreshes, 1);
  }, variant: _desktop);

  testWidgets('焦点在导航栏时切换分支不把焦点抢回页面', (tester) async {
    final harness = await _pumpShell(tester);
    await harness.go(AppBranch.localGallery);
    final navItem = _focusOf(
      tester,
      find
          .descendant(
            of: find.byKey(const ValueKey('nav-branch-0')),
            matching: find.byType(Icon),
          )
          .first,
    );
    navItem.requestFocus();
    await tester.pump();
    expect(navItem.hasPrimaryFocus, isTrue);

    await harness.go(AppBranch.generation);

    expect(navItem.hasPrimaryFocus, isTrue);
  });

  testWidgets('Tab 能从页面末尾离开分支进入导航栏', (tester) async {
    await _pumpShell(tester);
    _focusOf(tester, find.text('last-generation')).requestFocus();
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();

    expect(
      _focusInside(tester, find.byKey(const ValueKey('main-nav-rail'))),
      isTrue,
    );
  });

  testWidgets('焦点在页面内时外壳的导航快捷键仍然生效', (tester) async {
    final harness = await _pumpShell(tester);

    await harness.press(LogicalKeyboardKey.digit2, control: true);

    expect(harness.location, _path(AppBranch.localGallery));
  });

  // #467：窗口收进托盘后不能对已隐藏的窗口再请求聚焦
  testWidgets('视图失焦时不把焦点要回页面，也不请求引擎聚焦视图', (tester) async {
    await _pumpShell(tester);
    await _focusView(tester);
    final requests = _viewFocusRequests(tester);

    await _sendViewFocus(tester, ViewFocusState.unfocused);

    expect(_focusParkedAtRoot(), isTrue);
    expect(_viewFocusRequests(tester), requests);
  }, variant: _desktop);

  testWidgets('视图失焦后重新获得焦点时焦点回到页面，页面快捷键可用', (tester) async {
    final harness = await _pumpShell(tester);
    await _focusView(tester);
    await _sendViewFocus(tester, ViewFocusState.unfocused);
    expect(_focusParkedAtRoot(), isTrue);

    await _sendViewFocus(tester, ViewFocusState.focused);

    expect(_focusParkedAtRoot(), isFalse);
    await harness.pressGenerate();
    expect(harness.generations, 1);
  }, variant: _desktop);

  testWidgets('失焦前焦点在输入框里，重新获得焦点后回到这个输入框', (tester) async {
    await _pumpShell(tester);
    await _focusView(tester);
    final field = find.byKey(const ValueKey('field-generation'));
    await tester.tap(field, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect(_focusInside(tester, field), isTrue);

    await _sendViewFocus(tester, ViewFocusState.unfocused);
    expect(_focusParkedAtRoot(), isTrue);
    await _sendViewFocus(tester, ViewFocusState.focused);

    // 框架沿各级作用域记住的上次焦点下钻，桌面端回到原输入框
    expect(_focusInside(tester, field), isTrue);
  }, variant: _desktop);

  testWidgets('失焦前焦点在外壳面板里，重新获得焦点后仍在面板内', (tester) async {
    final harness = await _pumpShell(tester);
    await _focusView(tester);
    harness.container.read(shellPanelProvider.notifier).open(ShellPanel.queue);
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('shell-panel-surface'));
    expect(_focusInside(tester, panel), isTrue);

    await _sendViewFocus(tester, ViewFocusState.unfocused);
    expect(_focusParkedAtRoot(), isTrue);
    await _sendViewFocus(tester, ViewFocusState.focused);

    expect(_focusInside(tester, panel), isTrue);
  }, variant: _desktop);

  testWidgets('应用转入非活动时不把焦点要回页面，也不请求引擎聚焦视图', (tester) async {
    final harness = await _pumpShell(tester);
    FocusManager.instance.listenToApplicationLifecycleChangesIfSupported();
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await _focusView(tester);
    final requests = _viewFocusRequests(tester);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();

    expect(_focusParkedAtRoot(), isTrue);
    expect(_viewFocusRequests(tester), requests);

    // 恢复活动后由框架把挂起的焦点交还页面
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(_focusParkedAtRoot(), isFalse);
    await harness.pressGenerate();
    expect(harness.generations, 1);
  }, variant: _desktop);

  testWidgets('在审批卡片上按住回车只裁决一次，不会接着按下页面里的按钮', (tester) async {
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.windows,
    );
    addTearDown(() => PlatformCapabilities.debugOverride = null);
    final harness = await _pumpShell(tester);
    final l10n = await AppLocalizations.delegate.load(const Locale('zh'));
    _focusOf(tester, find.text('last-generation')).requestFocus();
    await tester.pump();

    final server =
        harness.container.read(mcpServerNotifierProvider.notifier)
            as _TestMcpServer;
    server.showApproval();
    await tester.pump();
    _focusOf(tester, find.text(l10n.agentChat_approvalAllow)).requestFocus();
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(server.resolutions, [true]);
    expect(find.byKey(const ValueKey('mcp-approval-banner')), findsNothing);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(harness.pageButtonPresses, 0);
    await harness.pressGenerate();
    expect(harness.generations, 1);
  }, variant: _desktop);
}

class _TestMcpServer extends McpServerNotifier {
  final List<bool> resolutions = [];

  @override
  McpServerState build() => const McpServerState();

  void showApproval() => state = state.copyWith(
    pendingApproval: McpApprovalRequest(
      request: const AgentToolApprovalRequest(
        toolCallId: 'call-1',
        toolName: 'generate_image',
        args: {'preparation_id': 'prep-1'},
        estimatedAnlas: 24,
      ),
      clientLabel: 'codex',
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
    ),
  );

  @override
  bool resolveApproval(String toolCallId, bool approved) {
    resolutions.add(approved);
    state = state.copyWith(clearApproval: true);
    return true;
  }
}

class _TestAccountManager extends AccountManagerNotifier {
  @override
  AccountManagerState build() => const AccountManagerState();
}

class _UnauthenticatedAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

class _DefaultShortcutConfig extends ShortcutConfigNotifier {
  @override
  Future<ShortcutConfig> build() async => ShortcutConfig.createDefault();
}
