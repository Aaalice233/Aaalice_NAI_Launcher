import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/models/director/director_tool_output.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/director_tools_notifier.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_billing.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/screens/director_tools/director_tools_screen.dart';

import '../../../helpers/recording_image_registrar.dart';

final _source = img.encodePng(img.Image(width: 16, height: 16));

void main() {
  late _PendingApi api;
  late _Billing billing;
  late RecordingImageRegistrar registrar;

  Future<void> openTools(WidgetTester tester) async {
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  // 假对象要在用例里创建，否则它们的 Future 不归 pump 推进
  Future<void> pumpApp(
    WidgetTester tester, {
    bool canSave = true,
    bool nestedNavigator = false,
  }) async {
    api = _PendingApi();
    billing = _Billing();
    registrar = RecordingImageRegistrar(canSave: canSave);
    final home = Builder(
      builder: (context) => TextButton(
        onPressed: () =>
            unawaited(DirectorToolsScreen.show(context, sourceImage: _source)),
        child: const Text('open'),
      ),
    );
    await tester.binding.setSurfaceSize(const Size(1400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(_Authenticated.new),
          naiImageEnhancementApiServiceProvider.overrideWithValue(api),
          subscriptionNotifierProvider.overrideWith(
            () => _Subscription(billing),
          ),
          imageGenerationNotifierProvider.overrideWith(() => registrar),
          directorToolsNotifierProvider.overrideWith(_Tools.new),
        ],
        child: MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: nestedNavigator
              ? Navigator(
                  onGenerateRoute: (_) =>
                      MaterialPageRoute<void>(builder: (_) => home),
                )
              : home,
        ),
      ),
    );
    await openTools(tester);
  }

  final runButton = find.widgetWithText(FilledButton, 'Run Remove Background');
  final confirmTitle = find.text('Confirm Anlas usage');

  bool canRun(WidgetTester tester) =>
      tester.widget<FilledButton>(runButton).onPressed != null;

  testWidgets('核实订阅期间连点两次，只弹一个确认框、只付费一次', (tester) async {
    await pumpApp(tester);
    // 同一帧内的第二下，按钮还没来得及重绘成禁用
    await tester.tap(runButton);
    await tester.tap(runButton);
    await tester.pump();
    expect(canRun(tester), isFalse);
    await tester.tap(runButton, warnIfMissed: false);
    await tester.pump();

    billing.result.complete(SubscriptionBillingView.unverified);
    await tester.pumpAndSettle();
    expect(confirmTitle, findsOneWidget);
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(confirmTitle, findsNothing);
    expect(api.requests, hasLength(1));
    expect(billing.checks, 1);

    api.requests.single.complete(
      DirectorToolOutput.single(Uint8List.fromList(_source)),
    );
    await tester.pumpAndSettle();
    expect(registrar.saved, hasLength(1));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('取消确认或核实失败后可以再次运行', (tester) async {
    await pumpApp(tester);
    await tester.tap(runButton);
    billing.result.complete(SubscriptionBillingView.unverified);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(canRun(tester), isTrue);
    expect(api.requests, isEmpty);

    await tester.tap(runButton);
    await tester.pumpAndSettle();
    expect(confirmTitle, findsOneWidget);
  });

  testWidgets('付费请求途中直接退出页面，结果仍然登记', (tester) async {
    await pumpApp(tester);
    billing.result.complete(SubscriptionBillingView.unverified);
    await tester.tap(runButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(api.requests, hasLength(1));

    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(DirectorToolsScreen), findsNothing);
    expect(registrar.saved, isEmpty);

    api.requests.single.complete(
      DirectorToolOutput.single(Uint8List.fromList(_source)),
    );
    await tester.pumpAndSettle();
    expect(registrar.saved, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  for (final (canSave, message) in [
    (true, 'Remove Background completed'),
    (false, 'Remove Background completed, but the result could not be saved'),
  ]) {
    testWidgets('同一张图重新打开后接着等，新页面提示“$message”', (tester) async {
      await pumpApp(tester, canSave: canSave);
      billing.result.complete(SubscriptionBillingView.unverified);
      await tester.tap(runButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      api.requests.single.complete(
        DirectorToolOutput.single(Uint8List.fromList(_source)),
      );
      await tester.pumpAndSettle();
      expect(registrar.saved, hasLength(1));
      expect(find.text(message), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();

      // 提示只属于那一次运行，再打开页面时不会重播
      await tester.pageBack();
      await tester.pumpAndSettle();
      await openTools(tester);
      expect(find.text(message), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('叠着两个页面时只提示一次，关掉上面那个也不补弹', (tester) async {
    await pumpApp(tester);
    unawaited(
      DirectorToolsScreen.show(
        tester.element(find.byType(DirectorToolsScreen)),
        sourceImage: _source,
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.byType(DirectorToolsScreen, skipOffstage: false),
      findsNWidgets(2),
    );
    billing.result.complete(SubscriptionBillingView.unverified);
    await tester.tap(runButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    api.requests.single.complete(
      DirectorToolOutput.single(Uint8List.fromList(_source)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Remove Background completed'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Remove Background completed'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(DirectorToolsScreen), findsOneWidget);
    expect(find.text('Remove Background completed'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('生成页分支和根导航各有一个页面时，也只提示一次', (tester) async {
    await pumpApp(tester, nestedNavigator: true);
    final root = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(DirectorToolsScreen.show(root.context, sourceImage: _source));
    await tester.pumpAndSettle();
    final pages = find.byType(DirectorToolsScreen, skipOffstage: false);
    expect(pages, findsNWidgets(2));
    expect(tester.elementList(pages).map(Navigator.of).toSet(), hasLength(2));

    billing.result.complete(SubscriptionBillingView.unverified);
    await tester.tap(runButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    api.requests.single.complete(
      DirectorToolOutput.single(Uint8List.fromList(_source)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Remove Background completed'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  for (final (name, cover) in <(String, void Function(BuildContext))>[
    (
      '对话框',
      (context) => unawaited(
        showDialog<void>(
          context: context,
          builder: (_) => const AlertDialog(content: Text('covering')),
        ),
      ),
    ),
    (
      '底部面板',
      (context) => unawaited(
        showModalBottomSheet<void>(
          context: context,
          builder: (_) => const Text('covering'),
        ),
      ),
    ),
  ]) {
    for (final (canSave, message) in [
      (true, 'Remove Background completed'),
      (false, 'Remove Background completed, but the result could not be saved'),
    ]) {
      testWidgets('页面被$name盖住时仍提示“$message”', (tester) async {
        await pumpApp(tester, canSave: canSave);
        billing.result.complete(SubscriptionBillingView.unverified);
        await tester.tap(runButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Confirm'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        cover(tester.element(find.byType(DirectorToolsScreen)));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('covering'), findsOneWidget);

        api.requests.single.complete(
          DirectorToolOutput.single(Uint8List.fromList(_source)),
        );
        await tester.pumpAndSettle();
        expect(find.text('covering'), findsOneWidget);
        expect(find.text(message), findsOneWidget);
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();
      });
    }
  }

  testWidgets('写盘期间再点运行，确认框盖着页面时仍提示保存失败', (tester) async {
    await pumpApp(tester, canSave: false);
    final writing = registrar.writing = Completer<void>();
    billing.result.complete(SubscriptionBillingView.unverified);
    await tester.tap(runButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    api.requests.single.complete(
      DirectorToolOutput.single(Uint8List.fromList(_source)),
    );
    await tester.pumpAndSettle();
    await tester.tap(runButton);
    await tester.pumpAndSettle();
    expect(confirmTitle, findsOneWidget);

    writing.complete();
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Remove Background completed, but the result could not be saved',
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });

  testWidgets('运行中关掉页面，结果照样存进图库；重新打开时不能再付费', (tester) async {
    await pumpApp(tester);
    billing.result.complete(SubscriptionBillingView.unverified);
    await tester.tap(runButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(api.requests, hasLength(1));

    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final running = find.widgetWithText(FilledButton, 'Processing...');
    expect(running, findsOneWidget);
    expect(tester.widget<FilledButton>(running).onPressed, isNull);

    await tester.pageBack();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    api.requests.single.complete(
      DirectorToolOutput.single(Uint8List.fromList(_source)),
    );
    await tester.pumpAndSettle();
    expect(registrar.saved, hasLength(1));
    expect(tester.takeException(), isNull);
  });
}

class _Tools extends DirectorToolsNotifier {
  // 测试里图片解码不会完成，尺寸直接给出
  @override
  Future<void> init(Uint8List sourceImage) {
    final resolved = super.init(sourceImage);
    state = state.copyWith(imageWidth: 16, imageHeight: 16);
    return resolved;
  }
}

class _Authenticated extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

class _Billing {
  final result = Completer<SubscriptionBillingView>();
  int checks = 0;
}

class _Subscription extends SubscriptionNotifier {
  _Subscription(this._billing);

  final _Billing _billing;

  @override
  SubscriptionState build() => const SubscriptionState.initial();

  @override
  Future<SubscriptionBillingView> freshBillingView() {
    _billing.checks++;
    return _billing.result.future;
  }

  @override
  void schedulePostBillingRefresh({
    Duration delay = SubscriptionNotifier.postBillingRefreshDelay,
  }) {}
}

class _PendingApi extends NAIImageEnhancementApiService {
  _PendingApi() : super(Dio());

  final requests = <Completer<DirectorToolOutput>>[];

  @override
  Future<DirectorToolOutput> removeBackground(Uint8List image) {
    final request = Completer<DirectorToolOutput>();
    requests.add(request);
    return request.future;
  }
}
