import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/constants/app_version.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/auth/saved_account.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/data/services/account_manager_provider.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_notifier.dart';
import 'package:nai_launcher/presentation/image_batch/widgets/image_batch_progress_panel.dart';
import 'package:nai_launcher/presentation/providers/queue_execution_provider.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';
import 'package:nai_launcher/presentation/providers/theme_provider.dart';
import 'package:nai_launcher/presentation/widgets/navigation/main_nav_rail.dart';
import 'package:nai_launcher/presentation/widgets/navigation/nav_rail_items.dart';
import 'package:nai_launcher/presentation/widgets/settings/account_profile_sheet.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../helpers/adaptive_panel_expectations.dart';
import '../../helpers/scripted_batch_operation.dart';

class _MockNavigationShell extends Mock implements StatefulNavigationShell {
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      '_MockNavigationShell';
}

class _FakeAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

class _AuthenticatedAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

class _FakeAccountManagerNotifier extends AccountManagerNotifier {
  @override
  AccountManagerState build() => const AccountManagerState();
}

class _SavedAccountManagerNotifier extends AccountManagerNotifier {
  @override
  AccountManagerState build() => AccountManagerState(
    accounts: [
      SavedAccount.create(email: 'saved@example.com', nickname: 'Saved Alice'),
    ],
  );
}

final _signedInAccount = SavedAccount(
  id: 'signed-in',
  email: 'alice@example.com',
  nickname: 'Signed Alice',
  createdAt: DateTime(2026),
);

class _SignedInAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    accountId: _signedInAccount.id,
  );
}

class _SignedInAccountManagerNotifier extends AccountManagerNotifier {
  @override
  AccountManagerState build() =>
      AccountManagerState(accounts: [_signedInAccount]);
}

class _FakeQueueExecutionNotifier extends QueueExecutionNotifier {
  @override
  QueueExecutionState build() => const QueueExecutionState();
}

class _FakeReplicationQueueNotifier extends ReplicationQueueNotifier {
  @override
  ReplicationQueueState build() => const ReplicationQueueState();
}

class _FakeMainNavStorage extends LocalStorageService {
  bool isExpanded = false;
  int themeIndex = 0;
  String? themeMode;
  int? lightThemeIndex;
  int? darkThemeIndex;

  @override
  bool getMainNavRailExpanded() => isExpanded;

  @override
  Future<void> setMainNavRailExpanded(bool expanded) async {
    isExpanded = expanded;
  }

  @override
  int getThemeIndex() => themeIndex;

  @override
  Future<void> setThemeIndex(int index) async {
    themeIndex = index;
  }

  @override
  String? getThemeMode() => themeMode;

  @override
  Future<void> setThemeMode(String mode) async {
    themeMode = mode;
  }

  @override
  int? getLightThemeIndex() => lightThemeIndex;

  @override
  Future<void> setLightThemeIndex(int index) async {
    lightThemeIndex = index;
  }

  @override
  int? getDarkThemeIndex() => darkThemeIndex;

  @override
  Future<void> setDarkThemeIndex(int index) async {
    darkThemeIndex = index;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    PackageInfo.setMockInitialValues(
      appName: 'NAI Launcher',
      packageName: 'nai_launcher',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    await AppVersion.initialize();
  });

  testWidgets('600px 高度下主导航可滚动且不溢出', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigationShell = _MockNavigationShell();
    final storage = _FakeMainNavStorage();
    when(() => navigationShell.currentIndex).thenReturn(0);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWith((ref) => storage),
          authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
          accountManagerNotifierProvider.overrideWith(
            _FakeAccountManagerNotifier.new,
          ),
          queueExecutionNotifierProvider.overrideWith(
            _FakeQueueExecutionNotifier.new,
          ),
          replicationQueueNotifierProvider.overrideWith(
            _FakeReplicationQueueNotifier.new,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MainNavRail(navigationShell: navigationShell)),
        ),
      ),
    );
    await tester.pump();

    expect(find.byKey(const Key('main-nav-primary-scroll')), findsOneWidget);
    expect(find.byIcon(Icons.settings), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_double_arrow_right), findsOneWidget);
    expect(
      tester.getCenter(find.byKey(const Key('nav-branch-6'))).dy,
      lessThan(tester.getCenter(find.byKey(const Key('nav-branch-5'))).dy),
    );
    expect(
      tester.getCenter(find.byKey(const Key('nav-branch-5'))).dy,
      lessThan(tester.getCenter(find.byKey(const Key('nav-branch-7'))).dy),
    );
    expect(
      tester.getCenter(find.byKey(const Key('main-nav-toggle'))).dy,
      greaterThan(tester.getCenter(find.byIcon(Icons.settings)).dy),
    );
    expect(
      tester.getSize(find.byKey(const Key('main-nav-rail'))).width,
      MainNavRail.collapsedWidth,
    );
    expect(_labelOpacity(tester, '画布'), 0);

    final agentIcon = find.byIcon(Icons.smart_toy_outlined);
    final agentTooltip = find.ancestor(
      of: agentIcon,
      matching: find.byType(Tooltip),
    );
    expect(agentTooltip, findsOneWidget);
    expect(tester.getSize(agentTooltip), const Size.square(48));
    expect(tester.getCenter(agentTooltip), tester.getCenter(agentIcon));
    final tooltip = tester.widget<Tooltip>(agentTooltip);
    expect(tooltip.message, '智能体');
    expect(tooltip.verticalOffset, 24);

    await tester.scrollUntilVisible(
      find.byKey(const Key('main-nav-toggle')),
      120,
      scrollable: find.descendant(
        of: find.byKey(const Key('main-nav-secondary-scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.byKey(const Key('main-nav-toggle')));
    await tester.pumpAndSettle();

    expect(storage.isExpanded, isTrue);
    expect(
      tester.getSize(find.byKey(const Key('main-nav-rail'))).width,
      MainNavRail.expandedWidth,
    );
    expect(find.text('画布'), findsOneWidget);
    expect(find.text('本地图库'), findsOneWidget);
    expect(find.text('在线画廊'), findsOneWidget);
    expect(find.text('统计'), findsOneWidget);
    expect(find.text('Discord 社群'), findsOneWidget);
    expect(find.text('GitHub 仓库'), findsOneWidget);
    expect(find.text('智能体'), findsOneWidget);
    expect(find.text('队列管理'), findsOneWidget);
    expect(find.text('收起侧边栏'), findsOneWidget);
    expect(find.text('v${AppVersion.versionName}'), findsOneWidget);
    expect(find.byIcon(Icons.keyboard_double_arrow_left), findsOneWidget);

    await tester.tap(find.byKey(const Key('main-nav-toggle')));
    await tester.pumpAndSettle();

    expect(storage.isExpanded, isFalse);
    expect(
      tester.getSize(find.byKey(const Key('main-nav-rail'))).width,
      MainNavRail.collapsedWidth,
    );
    expect(_labelOpacity(tester, '画布'), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('高侧栏下次级操作组锚定底部', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _pumpAuthenticatedRail(tester);

    final railBottom = tester
        .getBottomRight(find.byKey(const Key('main-nav-rail')))
        .dy;
    final toggleBottom = tester
        .getBottomRight(find.byKey(const Key('main-nav-toggle')))
        .dy;
    expect(toggleBottom, closeTo(railBottom - 6, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('批量任务有进度入口，没处理完会一直留着', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await _pumpAuthenticatedRail(tester);
    final item = find.byKey(const Key('image-batch-nav-item'));
    expect(
      find.descendant(of: item, matching: find.byType(NavRailIcon)),
      findsNothing,
    );

    final operation = ScriptedBatchOperation(3);
    ProviderScope.containerOf(
      tester.element(find.byType(MainNavRail)),
    ).read(imageBatchProvider.notifier).start((_) => operation);
    await tester.pump();
    await tester.pump();
    expect(find.descendant(of: item, matching: find.text('3')), findsOneWidget);
    await tester.tap(item);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(ImageBatchProgressPanel), findsOneWidget);

    operation.fail(0, 'broken');
    await tester.pump();
    ProviderScope.containerOf(
      tester.element(find.byType(MainNavRail)),
    ).read(imageBatchProvider.notifier).stop();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ImageBatchProgressPanel), findsNothing);
    expect(
      find.descendant(of: item, matching: find.byType(NavRailIcon)),
      findsOneWidget,
    );
    expect(find.descendant(of: item, matching: find.text('3')), findsNothing);

    await tester.tap(item);
    await tester.pumpAndSettle();
    await tester.tap(find.text('不再处理'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: item, matching: find.byType(NavRailIcon)),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('展开动画保持内容布局稳定且快速反向切换连续', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 860));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigationShell = _MockNavigationShell();
    final storage = _FakeMainNavStorage();
    when(() => navigationShell.currentIndex).thenReturn(0);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWith((ref) => storage),
          authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
          accountManagerNotifierProvider.overrideWith(
            _FakeAccountManagerNotifier.new,
          ),
          queueExecutionNotifierProvider.overrideWith(
            _FakeQueueExecutionNotifier.new,
          ),
          replicationQueueNotifierProvider.overrideWith(
            _FakeReplicationQueueNotifier.new,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MainNavRail(navigationShell: navigationShell)),
        ),
      ),
    );
    await tester.pump();

    final collapsedIconCenter = tester.getCenter(find.byIcon(Icons.brush));
    final anchoredToggleBottom = tester
        .getBottomRight(find.byKey(const Key('main-nav-toggle')))
        .dy;
    await tester.tap(find.byKey(const Key('main-nav-toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    final expandingWidth = _railWidth(tester);
    expect(
      expandingWidth,
      inExclusiveRange(MainNavRail.collapsedWidth, MainNavRail.expandedWidth),
    );
    expect(_railContentWidth(tester), MainNavRail.expandedWidth);
    expect(tester.getCenter(find.byIcon(Icons.brush)), collapsedIconCenter);
    expect(
      tester.getBottomRight(find.byKey(const Key('main-nav-toggle'))).dy,
      anchoredToggleBottom,
    );
    final sharedLabelAnimation = _labelFade(tester, '画布').opacity;
    final normalizedWidth =
        (expandingWidth - MainNavRail.collapsedWidth) /
        (MainNavRail.expandedWidth - MainNavRail.collapsedWidth);
    expect(sharedLabelAnimation.value, lessThan(normalizedWidth));
    final sharedFadeCount = tester
        .widgetList<FadeTransition>(
          find.byType(FadeTransition, skipOffstage: false),
        )
        .where((fade) => identical(fade.opacity, sharedLabelAnimation))
        .length;
    expect(sharedFadeCount, greaterThan(5));
    expect(find.byType(AnimatedOpacity), findsNothing);

    await tester.tap(find.byKey(const Key('main-nav-toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    final reversingWidth = _railWidth(tester);
    expect(reversingWidth, lessThan(expandingWidth));

    await tester.tap(find.byKey(const Key('main-nav-toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(_railWidth(tester), greaterThan(reversingWidth));
    expect(_railContentWidth(tester), MainNavRail.expandedWidth);
    expect(tester.getCenter(find.byIcon(Icons.brush)), collapsedIconCenter);

    await tester.pumpAndSettle();
    expect(_railWidth(tester), MainNavRail.expandedWidth);
    expect(_labelOpacity(tester, '画布'), 1);
    expect(storage.isExpanded, isTrue);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const Key('main-nav-toggle')));
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('disableAnimations 下切换首帧到达终态', (tester) async {
    await tester.binding.setSurfaceSize(const Size(620, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigationShell = _MockNavigationShell();
    final storage = _FakeMainNavStorage();
    when(() => navigationShell.currentIndex).thenReturn(1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWith((ref) => storage),
          authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
          accountManagerNotifierProvider.overrideWith(
            _FakeAccountManagerNotifier.new,
          ),
          queueExecutionNotifierProvider.overrideWith(
            _FakeQueueExecutionNotifier.new,
          ),
          replicationQueueNotifierProvider.overrideWith(
            _FakeReplicationQueueNotifier.new,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(620, 600),
              disableAnimations: true,
            ),
            child: Scaffold(
              body: MainNavRail(navigationShell: navigationShell),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final selectedBefore = tester.widget<Icon>(find.byIcon(Icons.folder)).color;
    await tester.scrollUntilVisible(
      find.byKey(const Key('main-nav-toggle')),
      120,
      scrollable: find.descendant(
        of: find.byKey(const Key('main-nav-secondary-scroll')),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(find.byKey(const Key('main-nav-toggle')));
    await tester.pump();

    expect(_railWidth(tester), MainNavRail.expandedWidth);
    expect(_labelOpacity(tester, '画布'), 1);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.folder)).color,
      selectedBefore,
    );
    verifyNever(() => navigationShell.goBranch(any()));
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px、3x 字号、IME 与 SafeArea 下添加账号表单可滚动并正确返回', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final mediaQuery = ValueNotifier(
      const MediaQueryData(
        size: Size(320, 900),
        padding: EdgeInsets.fromLTRB(12, 24, 12, 20),
        viewPadding: EdgeInsets.fromLTRB(12, 24, 12, 20),
      ),
    );
    addTearDown(mediaQuery.dispose);
    await _pumpAuthenticatedRail(tester, mediaQuery: mediaQuery);
    await _openAddAccountForm(tester);

    final surface = find.byKey(const ValueKey('adaptive-bottom-sheet'));
    expect(surface, findsOneWidget);
    expect(find.byKey(const Key('main-nav-add-account-form')), findsOneWidget);
    expectPanelHeaderScrollsWithContent(tester);
    var rect = tester.getRect(surface);
    expect(rect.left, greaterThanOrEqualTo(12));
    expect(rect.top, greaterThanOrEqualTo(24));
    expect(rect.right, lessThanOrEqualTo(308));
    expect(rect.bottom, lessThanOrEqualTo(900));
    expect(
      tester
          .widget<ScrollView>(
            find.byKey(const Key('main-nav-add-account-form')),
          )
          .controller,
      isNotNull,
    );
    expect(tester.takeException(), isNull);

    mediaQuery.value = mediaQuery.value.copyWith(
      padding: const EdgeInsets.fromLTRB(12, 24, 12, 0),
      viewInsets: const EdgeInsets.only(bottom: 260),
      textScaler: const TextScaler.linear(3),
    );
    await tester.pumpAndSettle();

    rect = tester.getRect(surface);
    expect(rect.top, greaterThanOrEqualTo(24));
    expect(rect.bottom, lessThanOrEqualTo(640));
    expect(tester.takeException(), isNull);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(surface, findsNothing);
  });

  for (final width in <double>[700, 1000]) {
    testWidgets('${width.toInt()}px 下添加账号表单保持有界', (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final mediaQuery = ValueNotifier(MediaQueryData(size: Size(width, 760)));
      addTearDown(mediaQuery.dispose);
      await _pumpAuthenticatedRail(tester, mediaQuery: mediaQuery);
      await _openAddAccountForm(tester);

      final surfaceKey = ValueKey(
        width < 600 ? 'adaptive-bottom-sheet' : 'adaptive-centered-form',
      );
      final surface = find.byKey(surfaceKey);
      expect(surface, findsOneWidget);
      expect(tester.getSize(surface).width, lessThanOrEqualTo(width));
      if (width >= 840) {
        expect(tester.getSize(surface).width, lessThanOrEqualTo(450));
        expect(tester.getSize(surface).width, lessThan(width));
      }
      expect(
        find.byKey(const Key('main-nav-add-account-form')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('未认证时侧栏及账号菜单不显示本地保存身份', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigationShell = _MockNavigationShell();
    final storage = _FakeMainNavStorage()..isExpanded = true;
    when(() => navigationShell.currentIndex).thenReturn(0);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWith((ref) => storage),
          authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
          accountManagerNotifierProvider.overrideWith(
            _SavedAccountManagerNotifier.new,
          ),
          queueExecutionNotifierProvider.overrideWith(
            _FakeQueueExecutionNotifier.new,
          ),
          replicationQueueNotifierProvider.overrideWith(
            _FakeReplicationQueueNotifier.new,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MainNavRail(navigationShell: navigationShell)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Saved Alice'), findsNothing);
    expect(find.text('登录'), findsOneWidget);

    await tester.tap(find.byKey(const Key('main-nav-account-menu-button')));
    await tester.pumpAndSettle();

    expect(find.text('Saved Alice'), findsNothing);
    expect(find.text('登录'), findsNWidgets(2));
    expect(find.text('添加账号'), findsNothing);
    expect(find.text('管理账号'), findsNothing);
  });

  testWidgets('已登录时账号菜单在添加与退出之间提供管理账号，并打开账号资料面板', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigationShell = _MockNavigationShell();
    final storage = _FakeMainNavStorage()..isExpanded = true;
    when(() => navigationShell.currentIndex).thenReturn(0);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWith((ref) => storage),
          authNotifierProvider.overrideWith(_SignedInAuthNotifier.new),
          accountManagerNotifierProvider.overrideWith(
            _SignedInAccountManagerNotifier.new,
          ),
          queueExecutionNotifierProvider.overrideWith(
            _FakeQueueExecutionNotifier.new,
          ),
          replicationQueueNotifierProvider.overrideWith(
            _FakeReplicationQueueNotifier.new,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: MainNavRail(navigationShell: navigationShell)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('main-nav-account-menu-button')));
    await tester.pumpAndSettle();

    final manage = find.byKey(const Key('main-nav-manage-accounts'));
    expect(manage, findsOneWidget);
    expect(
      tester.getCenter(manage).dy,
      greaterThan(tester.getCenter(find.text('添加账号')).dy),
    );
    expect(
      tester.getCenter(manage).dy,
      lessThan(tester.getCenter(find.text('退出登录')).dy),
    );

    await tester.tap(manage);
    await tester.pumpAndSettle();

    final sheet = tester.widget<AccountProfileBottomSheet>(
      find.byType(AccountProfileBottomSheet),
    );
    expect(sheet.account.id, _signedInAccount.id);
    expect(
      find.byKey(const Key('account-profile-remove-button')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  const menuCases = [
    (width: 360.0, locale: 'en', scale: 3.0, signedIn: true),
    (width: 360.0, locale: 'ja', scale: 3.0, signedIn: true),
    (width: 360.0, locale: 'en', scale: 3.0, signedIn: false),
    (width: 1000.0, locale: 'en', scale: 1.0, signedIn: true),
    (width: 1000.0, locale: 'ja', scale: 3.0, signedIn: false),
  ];
  for (final c in menuCases) {
    final state = c.signedIn ? '已登录' : '未登录';
    testWidgets(
      '${c.width.toInt()} ${c.locale} ${c.scale}x $state账号菜单不溢出且每项可点',
      (tester) async {
        await tester.binding.setSurfaceSize(Size(c.width, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final navigationShell = _MockNavigationShell();
        when(() => navigationShell.currentIndex).thenReturn(0);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageServiceProvider.overrideWith(
                (ref) => _FakeMainNavStorage()..isExpanded = true,
              ),
              authNotifierProvider.overrideWith(
                c.signedIn ? _SignedInAuthNotifier.new : _FakeAuthNotifier.new,
              ),
              accountManagerNotifierProvider.overrideWith(
                c.signedIn
                    ? _SignedInAccountManagerNotifier.new
                    : _FakeAccountManagerNotifier.new,
              ),
              queueExecutionNotifierProvider.overrideWith(
                _FakeQueueExecutionNotifier.new,
              ),
              replicationQueueNotifierProvider.overrideWith(
                _FakeReplicationQueueNotifier.new,
              ),
            ],
            child: MaterialApp(
              locale: Locale(c.locale),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(c.scale)),
                child: child!,
              ),
              home: Scaffold(
                body: MainNavRail(navigationShell: navigationShell),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await tester.tap(find.byKey(const Key('main-nav-account-menu-button')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final l10n = lookupAppLocalizations(Locale(c.locale));
        final labels = c.signedIn
            ? [l10n.auth_addAccount, l10n.auth_manageAccounts, l10n.auth_logout]
            : [l10n.auth_login];
        for (final label in labels) {
          final item = find.descendant(
            of: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
            matching: find.text(label),
          );
          expect(item, findsOneWidget, reason: label);
          await tester.ensureVisible(item);
          await tester.pumpAndSettle();
          expect(item.hitTestable(), findsOneWidget, reason: label);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('左下角一键切换深浅模式并随系统亮度反向切换', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final navigationShell = _MockNavigationShell();
    final storage = _FakeMainNavStorage()..isExpanded = true;
    when(() => navigationShell.currentIndex).thenReturn(0);

    final platformBrightness = ValueNotifier<Brightness>(Brightness.light);
    addTearDown(platformBrightness.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWith((ref) => storage),
          authNotifierProvider.overrideWith(_FakeAuthNotifier.new),
          accountManagerNotifierProvider.overrideWith(
            _FakeAccountManagerNotifier.new,
          ),
          queueExecutionNotifierProvider.overrideWith(
            _FakeQueueExecutionNotifier.new,
          ),
          replicationQueueNotifierProvider.overrideWith(
            _FakeReplicationQueueNotifier.new,
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => ValueListenableBuilder<Brightness>(
            valueListenable: platformBrightness,
            builder: (context, brightness, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(platformBrightness: brightness),
              child: child!,
            ),
          ),
          home: Scaffold(body: MainNavRail(navigationShell: navigationShell)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final toggle = find.byKey(const Key('theme-mode-toggle-nav-item'));
    expect(toggle, findsOneWidget);
    expect(
      tester.getCenter(toggle).dy,
      greaterThan(tester.getCenter(find.byKey(const Key('queue-nav-item'))).dy),
    );
    expect(
      tester.getCenter(toggle).dy,
      lessThan(tester.getCenter(find.byKey(const Key('nav-branch-8'))).dy),
    );
    expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);
    expect(find.text('切换浅色模式'), findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(tester.element(toggle));
    expect(container.read(themeNotifierProvider).themeMode, ThemeMode.light);
    expect(storage.themeMode, 'light');
    expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);
    expect(find.text('切换深色模式'), findsOneWidget);

    await container.read(themeNotifierProvider.notifier).setThemeMode(ThemeMode.system);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.dark_mode_outlined), findsOneWidget);
    expect(find.text('切换深色模式'), findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(container.read(themeNotifierProvider).themeMode, ThemeMode.dark);
    expect(storage.themeMode, 'dark');

    await container.read(themeNotifierProvider.notifier).setThemeMode(ThemeMode.system);
    platformBrightness.value = Brightness.dark;
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.light_mode_outlined), findsOneWidget);
    expect(find.text('切换浅色模式'), findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(container.read(themeNotifierProvider).themeMode, ThemeMode.light);
    expect(storage.themeMode, 'light');
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpAuthenticatedRail(
  WidgetTester tester, {
  ValueNotifier<MediaQueryData>? mediaQuery,
}) async {
  final navigationShell = _MockNavigationShell();
  final storage = _FakeMainNavStorage()..isExpanded = true;
  when(() => navigationShell.currentIndex).thenReturn(0);

  final rail = Scaffold(body: MainNavRail(navigationShell: navigationShell));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localStorageServiceProvider.overrideWith((ref) => storage),
        authNotifierProvider.overrideWith(_AuthenticatedAuthNotifier.new),
        accountManagerNotifierProvider.overrideWith(
          _FakeAccountManagerNotifier.new,
        ),
        queueExecutionNotifierProvider.overrideWith(
          _FakeQueueExecutionNotifier.new,
        ),
        replicationQueueNotifierProvider.overrideWith(
          _FakeReplicationQueueNotifier.new,
        ),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: mediaQuery == null
            ? null
            : (context, child) => ValueListenableBuilder<MediaQueryData>(
                valueListenable: mediaQuery,
                builder: (context, data, _) =>
                    MediaQuery(data: data, child: child!),
              ),
        home: rail,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openAddAccountForm(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('main-nav-account-menu-button')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('添加账号'));
  await tester.pumpAndSettle();
}

double _railWidth(WidgetTester tester) =>
    tester.getSize(find.byKey(const Key('main-nav-rail'))).width;

double _railContentWidth(WidgetTester tester) =>
    tester.getSize(find.byKey(const Key('main-nav-rail-content'))).width;

FadeTransition _labelFade(WidgetTester tester, String label) {
  final fade = find.ancestor(
    of: find.text(label),
    matching: find.byType(FadeTransition),
  );
  return tester.widget<FadeTransition>(fade.first);
}

double _labelOpacity(WidgetTester tester, String label) =>
    _labelFade(tester, label).opacity.value;
