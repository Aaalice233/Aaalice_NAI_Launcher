import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/utils/focused_inpaint_utils.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/cost_estimate_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/queue_execution_provider.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/generation_controls/batch_settings_button.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/generation_controls/generation_controls.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/generation_controls/random_mode_toggle.dart';
import 'package:nai_launcher/presentation/widgets/anlas/anlas_balance_chip.dart';
import 'package:nai_launcher/presentation/widgets/anlas/opus_usage_chip.dart';
import 'package:nai_launcher/presentation/widgets/common/draggable_number_input.dart';
import 'package:nai_launcher/presentation/widgets/common/surface_ink_well.dart';
import 'package:nai_launcher/presentation/widgets/generation/auto_save_toggle_chip.dart';

import '../../../../../helpers/ink_expectations.dart';

void main() {
  testWidgets('compact controls keep the auto-save toggle visible', (
    tester,
  ) async {
    final storage = _MemoryLocalStorageService({
      StorageKeys.autoSaveImages: false,
      StorageKeys.showRandomPromptTools: true,
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: _footerOverrides(storage: storage),
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 180,
              child: GenerationControls(compact: true),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(AutoSaveToggleChip), findsOneWidget);
    expect(
      tester
          .widget<AutoSaveToggleChip>(find.byType(AutoSaveToggleChip))
          .compact,
      isTrue,
    );
    expect(find.text('自动保存'), findsOneWidget);
    expect(find.byIcon(Icons.playlist_add), findsNothing);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('生成')));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byIcon(Icons.playlist_add), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'compact footer uses one row when it fits and wraps only when necessary',
    (tester) async {
      final storage = _MemoryLocalStorageService({
        StorageKeys.autoSaveImages: false,
        StorageKeys.showRandomPromptTools: true,
      });

      for (final scenario in const [
        (width: 320.0, textScale: 1.0, singleLine: false),
        (width: 400.0, textScale: 1.0, singleLine: true),
        (width: 438.0, textScale: 1.0, singleLine: true),
        (width: 475.0, textScale: 1.0, singleLine: true),
        (width: 497.0, textScale: 1.0, singleLine: true),
        (width: 590.0, textScale: 1.0, singleLine: true),
        (width: 700.0, textScale: 1.0, singleLine: true),
        (width: 840.0, textScale: 1.0, singleLine: true),
        (width: 320.0, textScale: 3.0, singleLine: false),
        (width: 475.0, textScale: 3.0, singleLine: false),
        (width: 590.0, textScale: 3.0, singleLine: false),
        (width: 700.0, textScale: 3.0, singleLine: false),
        (width: 840.0, textScale: 3.0, singleLine: true),
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: _footerOverrides(storage: storage),
            child: MaterialApp(
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(scenario.textScale)),
                child: child!,
              ),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    key: const ValueKey('footer-test-bounds'),
                    width: scenario.width,
                    height: 600,
                    child: const GenerationControls(compact: true),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final footerRect = tester.getRect(
          find.byKey(const ValueKey('footer-test-bounds')),
        );
        final primaryRect = tester.getRect(
          find.byKey(const ValueKey('generation-footer-primary-action')),
        );
        final actionFinders = <Finder>[
          find.byType(AnlasBalanceChip),
          find.byType(RandomModeToggle),
          find.byType(AutoSaveToggleChip),
          find.byType(DraggableNumberInput),
          find.byType(BatchSettingsButton),
        ];
        final actionRects = actionFinders.map(tester.getRect).toList();
        final reason =
            'width=${scenario.width}, textScale=${scenario.textScale}';

        expect(find.byType(FittedBox), findsNothing);
        expect(find.byType(SingleChildScrollView), findsNothing);
        expect(find.text('生成'), findsOneWidget);
        expect(find.text('7,384'), findsOneWidget);
        expect(find.text('自动保存'), findsOneWidget);
        expect(primaryRect.height, greaterThanOrEqualTo(48));
        for (final rect in [primaryRect, ...actionRects]) {
          expect(
            footerRect.inflate(0.01).contains(rect.topLeft) &&
                footerRect.inflate(0.01).contains(rect.bottomRight),
            isTrue,
            reason: '$reason clipped $rect',
          );
        }

        if (scenario.singleLine) {
          for (final rect in actionRects) {
            expect(
              rect.center.dy,
              closeTo(primaryRect.center.dy, 0.01),
              reason: '$reason unexpectedly wrapped',
            );
          }
          final opusRect = tester.getRect(find.byType(OpusUsageChip));
          final anlasRect = tester.getRect(find.byType(AnlasBalanceChip));
          final batchRect = tester.getRect(find.byType(BatchSettingsButton));
          final countRect = tester.getRect(find.byType(DraggableNumberInput));
          final randomRect = tester.getRect(find.byType(RandomModeToggle));
          final autoSaveRect = tester.getRect(find.byType(AutoSaveToggleChip));
          expect(opusRect.left, closeTo(footerRect.left, 0.01), reason: reason);
          expect(
            opusRect.right,
            lessThanOrEqualTo(anlasRect.left),
            reason: reason,
          );
          expect(anlasRect.right, lessThan(primaryRect.left), reason: reason);
          expect(primaryRect.right, lessThan(batchRect.left), reason: reason);
          expect(
            batchRect.right,
            lessThanOrEqualTo(countRect.left),
            reason: reason,
          );
          expect(
            countRect.right,
            lessThanOrEqualTo(randomRect.left),
            reason: reason,
          );
          expect(
            randomRect.right,
            lessThanOrEqualTo(autoSaveRect.left),
            reason: reason,
          );
          expect(
            autoSaveRect.right,
            closeTo(footerRect.right, 0.01),
            reason: reason,
          );
          // 主按钮不再有固定下限，下限即自身内容宽度：标签必须完整落在按钮内。
          final labelRect = tester.getRect(find.text('生成'));
          expect(
            primaryRect.inflate(0.01).contains(labelRect.topLeft) &&
                primaryRect.inflate(0.01).contains(labelRect.bottomRight),
            isTrue,
            reason: '$reason 主按钮被压到放不下标签',
          );
        } else {
          expect(
            primaryRect.left,
            closeTo(footerRect.left, 0.01),
            reason: reason,
          );
          expect(
            primaryRect.right,
            closeTo(footerRect.right, 0.01),
            reason: reason,
          );
          for (final rect in actionRects) {
            expect(
              primaryRect.top,
              greaterThanOrEqualTo(rect.bottom + 7.9),
              reason: '$reason 主按钮换行后没有排在操作图标下方',
            );
          }
          if (scenario.textScale == 1 && scenario.width >= 438) {
            for (final rect in actionRects.skip(1)) {
              expect(
                rect.center.dy,
                closeTo(actionRects.first.center.dy, 0.01),
                reason: '$reason split footer actions across multiple rows',
              );
            }
          }
        }
        expect(tester.takeException(), isNull, reason: reason);
      }
    },
  );

  testWidgets('compact footer keeps its rows stable while generating', (
    tester,
  ) async {
    final storage = _MemoryLocalStorageService({
      StorageKeys.autoSaveImages: false,
      StorageKeys.showRandomPromptTools: true,
      StorageKeys.generationCancelAllowed: true,
    });
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        overrides: _footerOverrides(
          storage: storage,
          imageGeneration: _TestImageGenerationNotifier.new,
        ),
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const MaterialApp(
              locale: Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 475,
                    height: 180,
                    child: GenerationControls(compact: true),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();

    final layoutFinder = find.byKey(
      const ValueKey('generation-footer-adaptive-layout'),
    );
    final primaryFinder = find.byKey(
      const ValueKey('generation-footer-primary-action'),
    );
    final idleLayoutSize = tester.getSize(layoutFinder);
    final idlePrimaryRect = tester.getRect(primaryFinder);

    final generationNotifier =
        container.read(imageGenerationNotifierProvider.notifier)
            as _TestImageGenerationNotifier;
    generationNotifier.setGenerating(true);
    await tester.pumpAndSettle();

    expect(find.text('取消'), findsOneWidget);
    expect(tester.getSize(layoutFinder), idleLayoutSize);
    expect(tester.getRect(primaryFinder), idlePrimaryRect);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'large-text batch controls keep cancel and skip reachable at each width',
    (tester) async {
      addTearDown(() => tester.binding.setSurfaceSize(null));
      for (final width in [320.0, 475.0, 600.0, 840.0, 1180.0, 1600.0]) {
        final notifier = await _pumpLargeTextBatchControls(tester, width);
        notifier.setBatchGenerating();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'width=$width');
        final primary = tester.getRect(
          find.byKey(const ValueKey('generation-footer-primary-action')),
        );
        final bounds = tester.getRect(
          find.byKey(const ValueKey('generation-footer-adaptive-layout')),
        );
        expect(bounds.inflate(0.01).contains(primary.topLeft), isTrue);
        expect(bounds.inflate(0.01).contains(primary.bottomRight), isTrue);
        final skip = find.text('跳过当前批次 1/2');
        expect(skip.hitTestable(), findsOneWidget);
        expect(find.text('取消').hitTestable(), findsOneWidget);
        await tester.tap(skip);
        expect(notifier.skipCount, 1);
        await tester.tap(find.text('取消'));
        expect(notifier.cancelCount, 1);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'width=$width');
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
  testWidgets('preparing footer offers a cancel entry instead of a dead tap', (
    tester,
  ) async {
    final storage = _MemoryLocalStorageService({
      StorageKeys.autoSaveImages: false,
      StorageKeys.showRandomPromptTools: true,
      StorageKeys.generationCancelAllowed: true,
    });
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        overrides: _footerOverrides(
          storage: storage,
          imageGeneration: _TestImageGenerationNotifier.new,
        ),
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return const MaterialApp(
              locale: Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: 475,
                    height: 180,
                    child: GenerationControls(compact: true),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();

    expect(find.text('生成'), findsOneWidget);

    final notifier =
        container.read(imageGenerationNotifierProvider.notifier)
            as _TestImageGenerationNotifier;
    notifier.setPreparing();
    // 转圈是无限动画，只能定量 pump，不能 pumpAndSettle。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('取消'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.stop_circle_outlined), findsNothing);

    await tester.tap(find.text('取消'));
    await tester.pump();

    expect(notifier.cancelCount, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('batch settings desktop form follows its content height', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1000, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWith(
            (ref) => _MemoryLocalStorageService({}),
          ),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Center(child: BatchSettingsButton(showLabel: true)),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byType(BatchSettingsButton));
    await tester.pumpAndSettle();

    final surface = find.byKey(const ValueKey('adaptive-centered-form'));
    expect(surface, findsOneWidget);
    expect(tester.getSize(surface).height, lessThan(480));
    expect(tester.getRect(surface).center.dy, moreOrLessEquals(400));
    expect(tester.widget<ListView>(find.byType(ListView)).shrinkWrap, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('batch settings uses a scrollable compact form at worst width', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 480);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWith(
            (ref) => _MemoryLocalStorageService({}),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            container = ProviderScope.containerOf(context);
            return MaterialApp(
              locale: const Locale('zh'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(3)),
                child: child!,
              ),
              home: const Scaffold(
                body: Center(child: BatchSettingsButton(showLabel: true)),
              ),
            );
          },
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byType(BatchSettingsButton));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('adaptive-bottom-sheet')), findsOneWidget);
    expect(find.byType(ListView), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('4'));
    await tester.pump();
    expect(container.read(imagesPerRequestProvider), 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('批次选项的悬停与按压反馈画在选项底色之上', (tester) async {
    await _pumpBatchSettingsForm(tester);
    final option = _batchOption('3');
    final theme = Theme.of(tester.element(option));
    final resting = theme.colorScheme.surfaceContainerHighest;

    await hoverOver(tester, option);
    expectInkOnTop(tester, option, ink: theme.hoverColor, below: resting);

    final press = await pressAndHold(tester, option);
    expectInkOnTop(tester, option, ink: theme.highlightColor, below: resting);
    await press.up();
    await tester.pumpAndSettle();
  });

  testWidgets(
    '键盘聚焦到已选批次时焦点高亮不被主色底盖住',
    (tester) async {
      await _pumpBatchSettingsForm(tester);
      final option = _batchOption('1');
      final theme = Theme.of(tester.element(option));

      await tabUntilFocused(
        tester,
        find.descendant(of: option, matching: find.byType(InkWell)),
      );
      expectInkOnTop(
        tester,
        option,
        ink: theme.focusColor,
        below: theme.colorScheme.primary,
      );
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.windows,
      TargetPlatform.macOS,
    }),
  );

  testWidgets('signed-out generate button opens login directly', (
    tester,
  ) async {
    final storage = _MemoryLocalStorageService({
      StorageKeys.autoSaveImages: false,
      StorageKeys.showRandomPromptTools: false,
    });
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const Scaffold(
            body: SizedBox(
              width: 600,
              height: 180,
              child: GenerationControls(),
            ),
          ),
        ),
        GoRoute(
          path: '/login',
          name: 'login',
          builder: (context, state) =>
              const Scaffold(body: Text('LOGIN_SCREEN_OPENED')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: _footerOverrides(
          storage: storage,
          authStatus: AuthStatus.unauthenticated,
        ),
        child: MaterialApp.router(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('登录'), findsOneWidget);
    expect(find.text('生成'), findsNothing);
    expect(find.byIcon(Icons.login_rounded), findsOneWidget);

    await tester.tap(find.text('登录'));
    await tester.pumpAndSettle();

    expect(find.text('LOGIN_SCREEN_OPENED'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Opus 配额徽章出现时不把生成按钮挤到单独一行', (tester) async {
    final storage = _MemoryLocalStorageService({
      StorageKeys.autoSaveImages: false,
      StorageKeys.showRandomPromptTools: true,
    });

    for (final width in const [497.0, 520.0, 590.0]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: _footerOverrides(
            storage: storage,
            subscription: _opusSubscription,
          ),
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SizedBox(
                width: width,
                height: 240,
                child: const GenerationControls(compact: true),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final reason = 'width=$width';
      final primaryRect = tester.getRect(
        find.byKey(const ValueKey('generation-footer-primary-action')),
      );
      final opusRect = tester.getRect(find.byType(OpusUsageChip));
      final anlasRect = tester.getRect(find.byType(AnlasBalanceChip));

      expect(opusRect.width, greaterThan(0), reason: reason);
      expect(
        anlasRect.center.dy,
        closeTo(primaryRect.center.dy, 0.01),
        reason: '$reason 生成按钮被挤到单独一行',
      );
      expect(anlasRect.right, lessThan(primaryRect.left), reason: reason);
      expect(find.text('生成'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('官网式左栏宽度换行时生成按钮仍排在操作图标下方', (tester) async {
    final storage = _MemoryLocalStorageService({
      StorageKeys.autoSaveImages: false,
      StorageKeys.showRandomPromptTools: true,
    });

    // 官网式左栏可拖 320~560、默认 400；带 Opus 徽章时这一段放不下单行。
    for (final width in const [320.0, 360.0, 400.0]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: _footerOverrides(
            storage: storage,
            subscription: _opusSubscription,
          ),
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SizedBox(
                width: width,
                height: 240,
                child: const GenerationControls(compact: true),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final reason = 'width=$width';
      final primaryRect = tester.getRect(
        find.byKey(const ValueKey('generation-footer-primary-action')),
      );
      final actionRects = <Finder>[
        find.byType(OpusUsageChip),
        find.byType(AnlasBalanceChip),
        find.byType(RandomModeToggle),
        find.byType(AutoSaveToggleChip),
        find.byType(DraggableNumberInput),
        find.byType(BatchSettingsButton),
      ].map(tester.getRect).toList();

      for (final rect in actionRects) {
        expect(
          primaryRect.top,
          greaterThanOrEqualTo(rect.bottom),
          reason: '$reason 生成按钮排到了操作图标上方',
        );
      }
      expect(find.text('生成'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('额外用量追加显示后底栏在窄屏与大字号下仍完整可达', (tester) async {
    final storage = _MemoryLocalStorageService({
      StorageKeys.autoSaveImages: false,
      StorageKeys.showRandomPromptTools: true,
    });
    addTearDown(() => tester.binding.setSurfaceSize(null));

    for (final scenario in const [
      (width: 320.0, textScale: 1.0, compact: true),
      (width: 400.0, textScale: 1.0, compact: true),
      (width: 600.0, textScale: 1.0, compact: true),
      (width: 840.0, textScale: 1.0, compact: true),
      (width: 320.0, textScale: 3.0, compact: true),
      (width: 600.0, textScale: 3.0, compact: true),
      (width: 840.0, textScale: 3.0, compact: true),
      (width: 840.0, textScale: 1.0, compact: false),
      (width: 1180.0, textScale: 1.0, compact: false),
      (width: 1600.0, textScale: 1.0, compact: false),
      (width: 840.0, textScale: 3.0, compact: false),
      (width: 1180.0, textScale: 3.0, compact: false),
      (width: 1600.0, textScale: 3.0, compact: false),
    ]) {
      await tester.binding.setSurfaceSize(Size(scenario.width, 900));
      await tester.pumpWidget(
        ProviderScope(
          overrides: _footerOverrides(
            storage: storage,
            subscription: _opusExtraUsageSubscription,
          ),
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scenario.textScale)),
              child: child!,
            ),
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  key: const ValueKey('footer-test-bounds'),
                  width: scenario.width,
                  height: 600,
                  child: GenerationControls(compact: scenario.compact),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final reason =
          'width=${scenario.width}, textScale=${scenario.textScale}, '
          'compact=${scenario.compact}';
      final footerRect = tester
          .getRect(find.byKey(const ValueKey('footer-test-bounds')))
          .inflate(0.01);
      final primary = find.byKey(
        const ValueKey('generation-footer-primary-action'),
      );
      final actions = <Finder>[
        primary,
        find.byType(OpusUsageChip),
        find.byType(AnlasBalanceChip),
        find.byType(RandomModeToggle),
        find.byType(DraggableNumberInput),
        if (scenario.compact) ...[
          find.byType(AutoSaveToggleChip),
          find.byType(BatchSettingsButton),
        ],
      ];

      expect(find.text('45%'), findsOneWidget, reason: reason);
      expect(find.text('+200%').hitTestable(), findsOneWidget, reason: reason);
      expect(find.text('生成'), findsOneWidget, reason: reason);
      for (final action in actions) {
        final rect = tester.getRect(action);
        expect(
          footerRect.contains(rect.topLeft) &&
              footerRect.contains(rect.bottomRight),
          isTrue,
          reason: '$reason clipped $action at $rect',
        );
        expect(action.hitTestable(), findsOneWidget, reason: '$reason $action');
      }
      expect(tester.takeException(), isNull, reason: reason);
    }
  });
  for (final switchAccount in [false, true]) {
    testWidgets(
      switchAccount
          ? 'switching accounts while waiting for the mask abandons generation'
          : 'the billing dialog and submission use the request at click time',
      (tester) async {
        final mask = Uint8List.fromList([1]);
        final extent = Completer<FocusedInpaintMaskExtent>();
        final generation = _RecordingGeneration();
        final clicked = ImageParams(
          prompt: 'snapshot prompt',
          model: 'nai-diffusion-4-5-full',
          width: 1536,
          height: 1536,
          steps: 28,
          nSamples: 3,
          action: ImageGenerationAction.infill,
          inpaintStrength: 1,
          sourceImage: Uint8List.fromList([2]),
          maskImage: mask,
        );
        final container = await _pumpBillingControls(
          tester,
          clicked: clicked,
          generation: generation,
          overrides: [
            focusedMaskExtentByImageProvider(
              mask,
            ).overrideWith((ref) => extent.future),
          ],
        );
        await tester.tap(find.text('Generate'));
        await tester.pump();
        expect(generation.submitted, isEmpty);
        expect(find.text('Continue Generation'), findsNothing);

        if (switchAccount) {
          final auth =
              container.read(authNotifierProvider.notifier)
                  as _SwitchableBillingAuth;
          auth.switchToSecondAccount();
        } else {
          final params =
              container.read(generationParamsNotifierProvider.notifier)
                  as _BillingTestParams;
          params.setBatchCount(1);
          container.read(imagesPerRequestProvider.notifier).set(2);
          container.read(imageWorkflowControllerProvider.notifier)
            ..setMinimumContextMegaPixels(128)
            ..setFocusedInpaintEnabled(false);
        }
        extent.complete(
          const FocusedInpaintMaskExtent(
            maskWidth: 1536,
            maskHeight: 1536,
            bounds: FocusedInpaintCrop(x: 576, y: 576, width: 384, height: 384),
          ),
        );
        await tester.pumpAndSettle();
        if (switchAccount) {
          expect(find.text('Continue Generation'), findsNothing);
          expect(generation.submitted, isEmpty);
          return;
        }

        expect(
          find.textContaining('estimated to cost 60 Anlas'),
          findsOneWidget,
        );
        expect(generation.submitted, isEmpty);
        await tester.tap(find.text('Continue Generation'));
        await tester.pumpAndSettle();
        expect(generation.submitted.single.params, clicked);
        expect(generation.submitted.single.batchSize, 1);
        expect(generation.submitted.single.focus?.enabled, isTrue);
        expect(generation.submitted.single.focus?.minimumContextMegaPixels, 64);
      },
    );
  }

  const low = OpusUsageInfo(percent: 4.99);
  const overdrawn = OpusUsageInfo(isNegative: true);
  for (final (label, usage, steps, threshold, warning) in [
    ('worst case reaches threshold', low, 28, 30, 'costs up to 30 Anlas'),
    ('worst case below threshold', low, 28, 31, null),
    ('both estimates equal', low, 29, 30, 'estimated to cost 30 Anlas'),
    ('overdrawn quota', overdrawn, 28, 30, 'estimated to cost 30 Anlas'),
  ]) {
    testWidgets('generation confirmation when $label', (tester) async {
      final generation = _RecordingGeneration();
      await _pumpBillingControls(
        tester,
        clicked: ImageParams(prompt: 'quota warning', steps: steps),
        generation: generation,
        subscription: _opusSubscription.copyWith(usage: usage),
        threshold: threshold,
      );
      await tester.tap(find.text('Generate'));
      await tester.pumpAndSettle();

      final confirm = find.text('Continue Generation');
      if (warning != null) {
        expect(find.textContaining(warning), findsOneWidget);
        expect(
          find.textContaining('$threshold Anlas warning threshold'),
          findsOneWidget,
        );
        expect(generation.submitted, isEmpty);
        await tester.tap(confirm);
        await tester.pumpAndSettle();
      }
      expect(confirm, findsNothing);
      expect(generation.submitted, hasLength(1));
    });
  }

  testWidgets('declining the cost confirmation leaves generation available', (
    tester,
  ) async {
    final generation = _RecordingGeneration();
    await _pumpBillingControls(
      tester,
      clicked: const ImageParams(prompt: 'decline first', steps: 50),
      generation: generation,
      threshold: 1,
    );

    await tester.tap(find.text('Generate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel').last);
    await tester.pumpAndSettle();
    expect(generation.submitted, isEmpty);

    await tester.tap(find.text('Generate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue Generation'));
    await tester.pumpAndSettle();
    expect(generation.submitted, hasLength(1));
  });

  testWidgets(
    'repeated taps while awaiting mask extent ask for confirmation once',
    (tester) async {
      final mask = Uint8List.fromList([1]);
      final extent = Completer<FocusedInpaintMaskExtent>();
      final generation = _RecordingGeneration();
      final clicked = ImageParams(
        prompt: 'dedupe prompt',
        model: 'nai-diffusion-4-5-full',
        width: 1536,
        height: 1536,
        steps: 28,
        action: ImageGenerationAction.infill,
        inpaintStrength: 1,
        sourceImage: Uint8List.fromList([2]),
        maskImage: mask,
      );
      await _pumpBillingControls(
        tester,
        clicked: clicked,
        generation: generation,
        threshold: 1,
        overrides: [
          focusedMaskExtentByImageProvider(
            mask,
          ).overrideWith((ref) => extent.future),
        ],
      );

      await tester.tap(find.text('Generate'));
      await tester.pump();
      await tester.tap(find.text('Generate'));
      await tester.pump();

      extent.complete(
        const FocusedInpaintMaskExtent(
          maskWidth: 1536,
          maskHeight: 1536,
          bounds: FocusedInpaintCrop(x: 576, y: 576, width: 384, height: 384),
        ),
      );
      await tester.pumpAndSettle();

      final confirm = find.text('Continue Generation');
      expect(confirm, findsOneWidget);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(generation.submitted, hasLength(1));
    },
  );

  testWidgets(
    'another generation starting during mask await abandons stale submission',
    (tester) async {
      final mask = Uint8List.fromList([1]);
      final extent = Completer<FocusedInpaintMaskExtent>();
      final generation = _RecordingGeneration();
      final clicked = ImageParams(
        prompt: 'stale prompt',
        model: 'nai-diffusion-4-5-full',
        width: 1536,
        height: 1536,
        steps: 28,
        action: ImageGenerationAction.infill,
        inpaintStrength: 1,
        sourceImage: Uint8List.fromList([2]),
        maskImage: mask,
      );
      await _pumpBillingControls(
        tester,
        clicked: clicked,
        generation: generation,
        threshold: 500,
        overrides: [
          focusedMaskExtentByImageProvider(
            mask,
          ).overrideWith((ref) => extent.future),
        ],
      );

      await tester.tap(find.text('Generate'));
      await tester.pump();

      // 模拟等待确认期间另一路生成（如 MCP）先进入忙碌并完成。
      generation.markBusy(true);
      await tester.pump();
      generation.markBusy(false);
      await tester.pump();

      extent.complete(
        const FocusedInpaintMaskExtent(
          maskWidth: 1536,
          maskHeight: 1536,
          bounds: FocusedInpaintCrop(x: 576, y: 576, width: 384, height: 384),
        ),
      );
      await tester.pumpAndSettle();

      expect(generation.submitted, isEmpty);
    },
  );
}

Future<ProviderContainer> _pumpBillingControls(
  WidgetTester tester, {
  required ImageParams clicked,
  required _RecordingGeneration generation,
  UserSubscription subscription = _plainSubscription,
  int threshold = 50,
  List<Override> overrides = const [],
}) async {
  final container = ProviderContainer(
    overrides: [
      ..._footerOverrides(
        storage: _MemoryLocalStorageService({
          StorageKeys.protectionMode: true,
          StorageKeys.protectionHighAnlasCostThreshold: threshold,
          StorageKeys.generationAutoContinueAllowed: true,
        }),
        subscription: subscription,
        imageGeneration: () => generation,
        auth: _SwitchableBillingAuth.new,
      ),
      generationParamsNotifierProvider.overrideWith(
        () => _BillingTestParams(clicked),
      ),
      imageWorkflowControllerProvider.overrideWith(_BillingTestWorkflow.new),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        locale: Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: GenerationControls(compact: true)),
      ),
    ),
  );
  return container;
}

Future<void> _pumpBatchSettingsForm(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1000, 800);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localStorageServiceProvider.overrideWith(
          (ref) => _MemoryLocalStorageService({}),
        ),
      ],
      child: const MaterialApp(
        locale: Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(body: Center(child: BatchSettingsButton())),
      ),
    ),
  );
  await tester.pump();
  await tester.tap(find.byType(BatchSettingsButton));
  await tester.pumpAndSettle();
}

Finder _batchOption(String value) =>
    find.ancestor(of: find.text(value), matching: find.byType(SurfaceInkWell));

Future<_TestImageGenerationNotifier> _pumpLargeTextBatchControls(
  WidgetTester tester,
  double width,
) async {
  await tester.binding.setSurfaceSize(Size(width, 900));
  final storage = _MemoryLocalStorageService({
    StorageKeys.autoSaveImages: false,
    StorageKeys.showRandomPromptTools: true,
    StorageKeys.generationCancelAllowed: true,
  });
  final container = ProviderContainer(
    overrides: _footerOverrides(
      storage: storage,
      imageGeneration: _TestImageGenerationNotifier.new,
    ),
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(3)),
          child: child!,
        ),
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              height: 800,
              child: const GenerationControls(compact: true),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return container.read(imageGenerationNotifierProvider.notifier)
      as _TestImageGenerationNotifier;
}

class _FixedAuthNotifier extends AuthNotifier {
  _FixedAuthNotifier(this.status);

  final AuthStatus status;

  @override
  AuthState build() => AuthState(status: status);
}

class _SwitchableBillingAuth extends AuthNotifier {
  @override
  AuthState build() =>
      const AuthState(status: AuthStatus.authenticated, accountId: 'first');

  void switchToSecondAccount() => state = state.copyWith(accountId: 'second');
}

class _BillingTestParams extends GenerationParamsNotifier {
  _BillingTestParams(this.clicked);

  final ImageParams clicked;

  @override
  ImageParams build() => clicked;

  void setBatchCount(int count) => state = state.copyWith(nSamples: count);
}

class _BillingTestWorkflow extends ImageWorkflowController {
  @override
  ImageWorkflowState build() => const ImageWorkflowState(
    focusedInpaintEnabled: true,
    minimumContextMegaPixels: 64,
  );
}

class _RecordingGeneration extends ImageGenerationNotifier {
  final submitted =
      <
        ({ImageParams params, int? batchSize, GenerationFocusedSnapshot? focus})
      >[];

  @override
  ImageGenerationState build() => const ImageGenerationState();

  void markBusy(bool value) {
    state = ImageGenerationState(isSubmitting: value);
  }

  @override
  generate(
    ImageParams params, {
    int? batchSizeOverride,
    bool preserveCharacterSnapshot = false,
    GenerationFocusedSnapshot? focusedOverride,
    bool bypassRandomPrompt = false,
  }) {
    submitted.add((
      params: params,
      batchSize: batchSizeOverride,
      focus: focusedOverride,
    ));
    // 走生成器的忙碌保护，只记录提交参数。
    state = const ImageGenerationState(isSubmitting: true);
    final outcome = super.generate(params);
    state = const ImageGenerationState();
    return outcome;
  }
}

class _TestImageGenerationNotifier extends ImageGenerationNotifier {
  int cancelCount = 0;
  int skipCount = 0;

  void setBatchGenerating() {
    state = const ImageGenerationState(
      status: GenerationStatus.generating,
      currentImage: 1,
      totalImages: 2,
    );
  }

  @override
  void skipCurrentRequest() {
    skipCount++;
  }

  @override
  ImageGenerationState build() => const ImageGenerationState();

  void setGenerating(bool value) {
    state = ImageGenerationState(
      status: value ? GenerationStatus.generating : GenerationStatus.idle,
    );
  }

  void setPreparing() {
    state = const ImageGenerationState(isSubmitting: true);
  }

  @override
  void cancel() {
    cancelCount += 1;
    state = const ImageGenerationState();
  }
}

class _MemoryLocalStorageService extends LocalStorageService {
  _MemoryLocalStorageService(this.values);

  final Map<String, Object?> values;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    return values.containsKey(key) ? values[key] as T? : defaultValue;
  }

  @override
  Future<void> setSetting<T>(String key, T value) async {
    values[key] = value;
  }
}

class _TestKritaBridgeNotifier extends KritaBridgeNotifier {
  @override
  Future<void> close() async {}
}

class _TestReplicationQueueNotifier extends ReplicationQueueNotifier {
  @override
  ReplicationQueueState build() => const ReplicationQueueState();
}

class _TestQueueExecutionNotifier extends QueueExecutionNotifier {
  @override
  QueueExecutionState build() => const QueueExecutionState();
}

class _FixedSubscriptionNotifier extends SubscriptionNotifier {
  _FixedSubscriptionNotifier(this.subscription);

  final UserSubscription subscription;

  @override
  SubscriptionState build() => SubscriptionState.loaded(subscription);
}

const _plainSubscription = UserSubscription(
  tier: 1,
  active: true,
  trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 7384),
);

/// tier 3 且带配额，才会让 Opus 徽章真正占位（默认模型 V5 有配额上限）。
const _opusSubscription = UserSubscription(
  tier: 3,
  active: true,
  trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 7384),
  usage: OpusUsageInfo(percent: 67),
);

const _opusExtraUsageSubscription = UserSubscription(
  tier: 3,
  active: true,
  trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 7384),
  usage: OpusUsageInfo(percent: 45, purchasedPercent: 200),
);

List<Override> _footerOverrides({
  required LocalStorageService storage,
  AuthStatus authStatus = AuthStatus.authenticated,
  UserSubscription subscription = _plainSubscription,
  ImageGenerationNotifier Function()? imageGeneration,
  AuthNotifier Function()? auth,
}) => [
  authNotifierProvider.overrideWith(
    auth ?? () => _FixedAuthNotifier(authStatus),
  ),
  if (imageGeneration != null)
    imageGenerationNotifierProvider.overrideWith(imageGeneration),
  localStorageServiceProvider.overrideWith((ref) => storage),
  kritaBridgeNotifierProvider.overrideWith(_TestKritaBridgeNotifier.new),
  replicationQueueNotifierProvider.overrideWith(
    _TestReplicationQueueNotifier.new,
  ),
  queueExecutionNotifierProvider.overrideWith(_TestQueueExecutionNotifier.new),
  subscriptionNotifierProvider.overrideWith(
    () => _FixedSubscriptionNotifier(subscription),
  ),
  estimatedCostProvider.overrideWith((ref) => 0),
  isFreeGenerationProvider.overrideWith((ref) => true),
];
