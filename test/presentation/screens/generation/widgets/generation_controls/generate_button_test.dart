import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/cost_estimate_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_cooldown_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_generation_selectors.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/generation_controls/generate_button.dart';
import 'package:nai_launcher/presentation/widgets/common/anlas_cost_badge.dart';

const GenerationButtonViewData _idleBatchStatus = (
  isGenerating: false,
  isPreparing: false,
  currentImage: 0,
  totalImages: 0,
);

const GenerationButtonViewData _generatingBatchStatus = (
  isGenerating: true,
  isPreparing: false,
  currentImage: 2,
  totalImages: 4,
);

void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('zh'));
  });

  Future<void> pumpButton(
    WidgetTester tester, {
    required bool isGenerating,
    required bool showCancel,
    bool cancelAllowed = true,
    GenerationCooldownState cooldown = const GenerationCooldownState(),
    GenerationButtonViewData batchStatus = _idleBatchStatus,
    VoidCallback? onGenerate,
    VoidCallback? onCancel,
    VoidCallback? onSkipCurrent,
    bool showCost = true,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // Free generation hides the cost badge and avoids unrelated providers.
          isFreeGenerationProvider.overrideWith((ref) => true),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Center(
              child: GenerateButtonWithCost(
                isGenerating: isGenerating,
                showCancel: showCancel,
                cancelAllowed: cancelAllowed,
                batchStatus: batchStatus,
                cooldown: cooldown,
                onGenerate: onGenerate ?? () {},
                onCancel: onCancel ?? () {},
                onSkipCurrent: onSkipCurrent ?? () {},
                showCost: showCost,
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('idle: shows generate label and triggers onGenerate on tap', (
    tester,
  ) async {
    var generateCalled = false;
    var cancelCalled = false;
    await pumpButton(
      tester,
      isGenerating: false,
      showCancel: false,
      onGenerate: () => generateCalled = true,
      onCancel: () => cancelCalled = true,
    );

    expect(find.text(l10n.generation_generate), findsOneWidget);
    expect(find.byIcon(Icons.auto_awesome), findsOneWidget);
    expect(find.byIcon(Icons.stop_circle_outlined), findsNothing);

    await tester.tap(find.byType(FilledButton));
    expect(generateCalled, isTrue);
    expect(cancelCalled, isFalse);
  });

  testWidgets('generating: keeps filled style and triggers onCancel on tap', (
    tester,
  ) async {
    var generateCalled = false;
    var cancelCalled = false;
    await pumpButton(
      tester,
      isGenerating: true,
      showCancel: true,
      onGenerate: () => generateCalled = true,
      onCancel: () => cancelCalled = true,
    );

    expect(find.text(l10n.common_cancel), findsOneWidget);
    expect(find.byIcon(Icons.stop_circle_outlined), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);

    await tester.tap(find.byType(FilledButton));
    expect(cancelCalled, isTrue);
    expect(generateCalled, isFalse);
  });

  testWidgets('idle and cancel states keep the same button size', (
    tester,
  ) async {
    await pumpButton(tester, isGenerating: false, showCancel: false);
    final idleSize = tester.getSize(find.byType(FilledButton));

    await pumpButton(tester, isGenerating: true, showCancel: true);
    await tester.pumpAndSettle();
    final cancelSize = tester.getSize(find.byType(FilledButton));

    expect(cancelSize, idleSize);
  });

  testWidgets('cooldown: shows countdown and disables generation', (
    tester,
  ) async {
    var generateCalled = false;
    await pumpButton(
      tester,
      isGenerating: false,
      showCancel: false,
      cooldown: const GenerationCooldownState(remainingSeconds: 8),
      onGenerate: () => generateCalled = true,
    );

    expect(find.text(l10n.generation_cooldownRemaining(8)), findsOneWidget);
    expect(find.byIcon(Icons.hourglass_bottom_outlined), findsOneWidget);

    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    await tester.tap(find.byType(FilledButton));
    expect(generateCalled, isFalse);
  });

  testWidgets('held by the interval: cancel says how long the wait is', (
    tester,
  ) async {
    var cancelCalled = false;
    await pumpButton(
      tester,
      isGenerating: true,
      showCancel: true,
      cooldown: const GenerationCooldownState(
        remainingSeconds: 8,
        isHoldingRequest: true,
      ),
      onCancel: () => cancelCalled = true,
    );

    expect(find.text(l10n.generation_cancelWaiting(8)), findsOneWidget);

    await tester.tap(find.byType(FilledButton));
    expect(cancelCalled, isTrue);
  });

  testWidgets(
    'generating multiple images: shows skip-current progress and cancel',
    (tester) async {
      await pumpButton(
        tester,
        isGenerating: true,
        showCancel: true,
        batchStatus: _generatingBatchStatus,
      );

      expect(
        find.text('${l10n.generation_skipCurrentBatch} 2/4'),
        findsOneWidget,
      );
      expect(find.text(l10n.common_cancel), findsOneWidget);
      expect(find.byIcon(Icons.skip_next), findsOneWidget);
      expect(find.byIcon(Icons.stop_circle_outlined), findsOneWidget);
    },
  );

  testWidgets(
    'generating multiple images: skip button triggers onSkipCurrent',
    (tester) async {
      var skipCalled = false;
      var cancelCalled = false;
      await pumpButton(
        tester,
        isGenerating: true,
        showCancel: true,
        batchStatus: _generatingBatchStatus,
        onSkipCurrent: () => skipCalled = true,
        onCancel: () => cancelCalled = true,
      );

      await tester.tap(
        find.widgetWithText(
          OutlinedButton,
          '${l10n.generation_skipCurrentBatch} 2/4',
        ),
      );

      expect(skipCalled, isTrue);
      expect(cancelCalled, isFalse);
    },
  );

  testWidgets(
    'generating without cancel (bridge busy): keeps generating label',
    (tester) async {
      await pumpButton(tester, isGenerating: true, showCancel: false);

      expect(find.text(l10n.generation_generating), findsOneWidget);
      expect(find.byIcon(Icons.stop_circle_outlined), findsNothing);
    },
  );

  testWidgets('generating without cancel does not trigger onCancel on tap', (
    tester,
  ) async {
    var generateCalled = false;
    var cancelCalled = false;
    await pumpButton(
      tester,
      isGenerating: true,
      showCancel: false,
      onGenerate: () => generateCalled = true,
      onCancel: () => cancelCalled = true,
    );

    await tester.tap(find.byType(FilledButton));

    expect(generateCalled, isFalse);
    expect(cancelCalled, isFalse);
  });

  group('cancelling turned off', () {
    testWidgets('generating shows a disabled spinner with no cancel entry', (
      tester,
    ) async {
      var cancelCalled = false;
      await pumpButton(
        tester,
        isGenerating: true,
        showCancel: true,
        cancelAllowed: false,
        onCancel: () => cancelCalled = true,
      );

      expect(find.text(l10n.common_cancel).hitTestable(), findsNothing);
      expect(find.text(l10n.generation_generating), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );

      await tester.tap(find.byType(FilledButton), warnIfMissed: false);
      expect(cancelCalled, isFalse);
    });

    testWidgets('preparing offers no cancel entry either', (tester) async {
      var cancelCalled = false;
      var generateCalled = false;
      await pumpButton(
        tester,
        isGenerating: false,
        showCancel: false,
        cancelAllowed: false,
        batchStatus: (
          isGenerating: false,
          isPreparing: true,
          currentImage: 0,
          totalImages: 0,
        ),
        onCancel: () => cancelCalled = true,
        onGenerate: () => generateCalled = true,
      );

      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.tap(find.byType(FilledButton), warnIfMissed: false);
      expect(cancelCalled, isFalse);
      expect(generateCalled, isFalse);
    });

    testWidgets('a batch can still skip the current image', (tester) async {
      var skipCalled = false;
      await pumpButton(
        tester,
        isGenerating: true,
        showCancel: true,
        cancelAllowed: false,
        batchStatus: _generatingBatchStatus,
        onSkipCurrent: () => skipCalled = true,
      );

      await tester.tap(find.byType(OutlinedButton));
      expect(skipCalled, isTrue);
    });
  });

  testWidgets('upscale mode owner can hide the regular generate cost badge', (
    tester,
  ) async {
    await pumpButton(
      tester,
      isGenerating: false,
      showCancel: false,
      showCost: false,
    );

    expect(find.byType(AnlasCostBadge), findsNothing);
  });

  testWidgets(
    'pointer down on cancel before transitioning to idle does not trigger '
    'onGenerate',
    (tester) async {
      var generateCalled = false;
      var cancelCalled = false;
      await pumpButton(
        tester,
        isGenerating: true,
        showCancel: true,
        onGenerate: () => generateCalled = true,
        onCancel: () => cancelCalled = true,
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(FilledButton)),
      );
      await tester.pump();

      await pumpButton(
        tester,
        isGenerating: false,
        showCancel: false,
        onGenerate: () => generateCalled = true,
        onCancel: () => cancelCalled = true,
      );
      await tester.pump();

      await gesture.up();
      await tester.pump();

      expect(generateCalled, isFalse);
      expect(cancelCalled, isFalse);
    },
  );
}
