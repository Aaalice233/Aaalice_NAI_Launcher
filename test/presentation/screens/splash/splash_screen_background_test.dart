import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/app_version.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/warmup_provider.dart';
import 'package:nai_launcher/presentation/screens/splash/splash_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../helpers/flutter_error_collector.dart';

class _IdleWarmupNotifier extends WarmupNotifier {
  @override
  WarmupState build() => WarmupState.initial();
}

Future<void> _pumpSplash(
  WidgetTester tester, {
  required Size size,
  required bool disableAnimations,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        warmupNotifierProvider.overrideWith(_IdleWarmupNotifier.new),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
          ),
          child: child!,
        ),
        home: const SplashScreen(),
      ),
    ),
  );
  await tester.pump();
}

/// 卸载启动画面，停掉呼吸动画和加载圈，避免用例结束时留下活动的 ticker。
Future<void> _unmountSplash(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
}

/// 没有抖动的 8 位输出上，铺满大面积的低对比渐变会显示成同心色带（#543），
/// 所以启动画面不允许任何覆盖半屏以上的渐变装饰。
void _expectNoScreenSizedGradient(WidgetTester tester, Size screen) {
  final gradientBoxes = tester.allRenderObjects
      .whereType<RenderDecoratedBox>()
      .where((box) {
        final decoration = box.decoration;
        return decoration is BoxDecoration && decoration.gradient != null;
      })
      .toList();
  // Logo 自身的渐变必须能被遍历到，确保下面的断言不是空集上的恒真判断。
  expect(gradientBoxes, isNotEmpty);

  final screenArea = screen.width * screen.height;
  final screenSized = gradientBoxes.where((box) {
    final size = box.size;
    return size.width * size.height >= screenArea / 2;
  }).toList();
  expect(
    screenSized,
    isEmpty,
    reason: 'splash must not paint a screen-sized gradient background',
  );
}

double _logoScale(WidgetTester tester) {
  final transform = tester.widget<Transform>(
    find
        .ancestor(
          of: find.byIcon(Icons.auto_awesome),
          matching: find.byType(Transform),
        )
        .first,
  );
  return transform.transform.storage[0];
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

  for (final size in const [Size(320, 640), Size(840, 600), Size(1600, 900)]) {
    testWidgets(
      'Splash uses a solid background without overflow at ${size.width.toInt()} width',
      (tester) async {
        final flutterErrors = FlutterErrorCollector.install(tester);
        addTearDown(flutterErrors.restoreAndAssertNoErrors);

        await _pumpSplash(tester, size: size, disableAnimations: false);

        // 走完一个呼吸来回，覆盖 Logo 最小和最大缩放两端。
        for (var i = 0; i < 4; i++) {
          _expectNoScreenSizedGradient(tester, size);
          flutterErrors.expectNoErrors(reason: 'breath frame $i');
          await tester.pump(const Duration(milliseconds: 500));
        }
        expect(find.text('NAI Launcher'), findsOneWidget);
        expect(find.text('0%'), findsOneWidget);

        await _unmountSplash(tester);
      },
    );
  }

  testWidgets('Splash logo keeps breathing when motion is enabled', (
    tester,
  ) async {
    await _pumpSplash(
      tester,
      size: const Size(1280, 800),
      disableAnimations: false,
    );

    final initialScale = _logoScale(tester);
    await tester.pump(const Duration(milliseconds: 1000));
    final laterScale = _logoScale(tester);

    expect(laterScale, isNot(closeTo(initialScale, 1e-6)));

    await _unmountSplash(tester);
  });

  testWidgets('Splash logo stays still when animations are disabled', (
    tester,
  ) async {
    await _pumpSplash(
      tester,
      size: const Size(1280, 800),
      disableAnimations: true,
    );

    final initialScale = _logoScale(tester);
    await tester.pump(const Duration(milliseconds: 1000));
    final laterScale = _logoScale(tester);

    expect(initialScale, closeTo(1.0, 1e-6));
    expect(laterScale, closeTo(initialScale, 1e-6));

    await _unmountSplash(tester);
  });
}
