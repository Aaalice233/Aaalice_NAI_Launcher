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

class _FakeWarmupNotifier extends WarmupNotifier {
  _FakeWarmupNotifier(this._initialState);

  final WarmupState _initialState;

  @override
  WarmupState build() => _initialState;

  void emit(WarmupState next) => state = next;
}

const _subTaskState = WarmupState(
  progress: WarmupProgress(progress: 0.25, currentTask: 'splash-test-task'),
  subTaskMessage: 'splash-test-subtask',
);

Future<void> _pumpSplash(
  WidgetTester tester, {
  required Size size,
  required bool disableAnimations,
  ThemeData? theme,
  WarmupState? warmupState,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  // 用例中途失败时框架不会替我们卸载组件树；这里保证呼吸动画和加载圈的
  // ticker 一定随组件一起释放。
  addTearDown(() => tester.pumpWidget(const SizedBox.shrink()));

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        warmupNotifierProvider.overrideWith(
          () => _FakeWarmupNotifier(warmupState ?? WarmupState.initial()),
        ),
      ],
      child: MaterialApp(
        // 与生产环境的启动画面一致（app_bootstrap.dart 的 _buildSplash）。
        debugShowCheckedModeBanner: false,
        theme: theme ?? ThemeData.dark(),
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

/// 呼吸控制器单程 2000ms、往复播放。按 500ms 步进依次检查 0～4000ms 的
/// 每一帧（共 9 帧），覆盖缩放最小、最大（2000ms）两端和完整回程。
Future<void> _forEachBreathFrame(
  WidgetTester tester,
  void Function(int elapsedMs) check,
) async {
  for (var elapsedMs = 0; elapsedMs <= 4000; elapsedMs += 500) {
    if (elapsedMs > 0) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    check(elapsedMs);
  }
}

Gradient? _gradientOf(Decoration decoration) {
  return switch (decoration) {
    BoxDecoration(:final gradient) => gradient,
    ShapeDecoration(:final gradient) => gradient,
    _ => null,
  };
}

/// 启动画面子树里的全部渲染对象（去重），不含 MaterialApp 外层的调试角标等。
Set<RenderObject> _splashRenderObjects(WidgetTester tester) {
  final result = <RenderObject>{};
  void visit(RenderObject object) {
    result.add(object);
    object.visitChildren(visit);
  }

  visit(tester.renderObject(find.byType(SplashScreen)));
  return result;
}

/// 没有抖动的 8 位输出上，大面积的低对比渐变会显示成同心色带（#543），
/// 所以启动画面里能画渐变或自绘图形的渲染对象都不允许覆盖半屏以上。
/// 每一类都先确认能遍历到画面里合法的小尺寸实例（Logo 渐变、标题
/// ShaderMask、加载圈 CustomPaint），保证断言不是在空集上恒真。
void _expectNoScreenSizedPaint(WidgetTester tester, Size screen) {
  final renderObjects = _splashRenderObjects(tester);
  final gradientBoxes = renderObjects
      .whereType<RenderDecoratedBox>()
      .where((box) => _gradientOf(box.decoration) != null)
      .toList();
  final shaderMasks = renderObjects.whereType<RenderShaderMask>().toList();
  final customPaints = renderObjects
      .whereType<RenderCustomPaint>()
      // 桌面平台的 Scrollbar 会给整个滚动区域挂一层只画前景的 CustomPaint，
      // 它只沿边缘画细滚动条，不属于大面积绘制。
      .where(
        (box) =>
            box.painter != null || box.foregroundPainter is! ScrollbarPainter,
      )
      .toList();

  expect(gradientBoxes, isNotEmpty, reason: 'logo gradient should be found');
  expect(shaderMasks, isNotEmpty, reason: 'title ShaderMask should be found');
  expect(
    customPaints,
    isNotEmpty,
    reason: 'loading indicator CustomPaint should be found',
  );

  final screenArea = screen.width * screen.height;
  List<RenderBox> screenSized(List<RenderBox> boxes) => boxes
      .where((box) => box.size.width * box.size.height >= screenArea / 2)
      .toList();

  expect(
    screenSized(gradientBoxes),
    isEmpty,
    reason: 'splash must not paint a screen-sized gradient background',
  );
  expect(
    screenSized(shaderMasks),
    isEmpty,
    reason: 'splash must not apply a screen-sized ShaderMask',
  );
  expect(
    screenSized(customPaints),
    isEmpty,
    reason: 'splash must not custom-paint a screen-sized layer',
  );
}

void _expectSolidSurfaceBackground(WidgetTester tester, ThemeData theme) {
  final scaffold = tester.widget<Scaffold>(
    find.descendant(
      of: find.byType(SplashScreen),
      matching: find.byType(Scaffold),
    ),
  );
  expect(scaffold.backgroundColor, theme.colorScheme.surface);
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

  const layoutSizes = [
    Size(320, 640),
    Size(600, 900),
    Size(840, 600),
    Size(1180, 820),
    Size(1600, 900),
    // 短横屏手机。
    Size(844, 390),
  ];

  for (final size in layoutSizes) {
    testWidgets(
      'Splash uses a solid background without overflow at '
      '${size.width.toInt()}x${size.height.toInt()}',
      (tester) async {
        final flutterErrors = FlutterErrorCollector.install(tester);
        addTearDown(flutterErrors.restoreAndAssertNoErrors);
        final theme = ThemeData.dark();

        await _pumpSplash(
          tester,
          size: size,
          disableAnimations: false,
          theme: theme,
        );

        _expectSolidSurfaceBackground(tester, theme);
        await _forEachBreathFrame(tester, (elapsedMs) {
          _expectNoScreenSizedPaint(tester, size);
          flutterErrors.expectNoErrors(reason: 'breath frame at ${elapsedMs}ms');
        });
        expect(find.text('NAI Launcher'), findsOneWidget);
        expect(find.text('0%'), findsOneWidget);
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.windows,
      }),
    );
  }

  testWidgets('Splash background follows the light theme surface', (
    tester,
  ) async {
    final flutterErrors = FlutterErrorCollector.install(tester);
    addTearDown(flutterErrors.restoreAndAssertNoErrors);
    const size = Size(1180, 820);
    final theme = ThemeData.light();

    await _pumpSplash(
      tester,
      size: size,
      disableAnimations: false,
      theme: theme,
    );

    _expectSolidSurfaceBackground(tester, theme);
    await _forEachBreathFrame(tester, (elapsedMs) {
      _expectNoScreenSizedPaint(tester, size);
      flutterErrors.expectNoErrors(reason: 'breath frame at ${elapsedMs}ms');
    });
  });

  testWidgets('Splash logo keeps breathing when motion is enabled', (
    tester,
  ) async {
    await _pumpSplash(
      tester,
      size: const Size(1280, 800),
      disableAnimations: false,
    );

    final scales = <double>[];
    await _forEachBreathFrame(tester, (_) => scales.add(_logoScale(tester)));

    expect(scales.toSet(), hasLength(greaterThan(1)));
    final spread =
        scales.reduce((a, b) => a > b ? a : b) -
        scales.reduce((a, b) => a < b ? a : b);
    expect(spread, greaterThan(0.05));
  });

  testWidgets('Splash is completely still when animations are disabled', (
    tester,
  ) async {
    await _pumpSplash(
      tester,
      size: const Size(1280, 800),
      disableAnimations: true,
      warmupState: _subTaskState,
    );
    expect(find.text('splash-test-subtask'), findsOneWidget);

    final scales = <double>[];
    final indicatorValues = <double?>[];
    await _forEachBreathFrame(tester, (elapsedMs) {
      scales.add(_logoScale(tester));
      indicatorValues.add(
        tester
            .widget<CircularProgressIndicator>(
              find.byType(CircularProgressIndicator),
            )
            .value,
      );
      expect(
        tester.binding.hasScheduledFrame,
        isFalse,
        reason: 'no frame should be scheduled at ${elapsedMs}ms',
      );
    });

    expect(scales, everyElement(closeTo(1.0, 1e-6)));
    expect(indicatorValues.first, isNotNull);
    expect(indicatorValues, everyElement(indicatorValues.first));
  });

  testWidgets(
    'Splash progress updates jump to the final state when animations are disabled',
    (tester) async {
      await _pumpSplash(
        tester,
        size: const Size(1280, 800),
        disableAnimations: true,
        warmupState: _subTaskState,
      );

      final notifier =
          ProviderScope.containerOf(
                tester.element(find.byType(SplashScreen)),
              ).read(warmupNotifierProvider.notifier)
              as _FakeWarmupNotifier;
      notifier.emit(
        const WarmupState(
          progress: WarmupProgress(
            progress: 0.75,
            currentTask: 'splash-test-next-task',
          ),
          subTaskMessage: 'splash-test-subtask',
        ),
      );
      await tester.pump();

      // 任务文字直接切换，不留淡出中的旧行。
      expect(find.text('splash-test-task'), findsNothing);
      expect(find.text('splash-test-next-task'), findsOneWidget);

      // 进度条直接到达终值，不做补间。
      final fill = find.byType(AnimatedContainer);
      final track = tester.renderObject<RenderBox>(
        find.ancestor(of: fill, matching: find.byType(LayoutBuilder)).first,
      );
      expect(
        tester.getSize(fill).width,
        closeTo(track.constraints.maxWidth * 0.75, 0.01),
      );
      expect(tester.binding.hasScheduledFrame, isFalse);
    },
  );
}
