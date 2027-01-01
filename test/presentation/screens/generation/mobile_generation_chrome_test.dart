import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_cooldown_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/screens/generation/mobile_generation_chrome.dart';
import 'package:nai_launcher/presentation/screens/generation/mobile_generation_controller.dart';
import 'package:nai_launcher/presentation/screens/generation/mobile_generation_view_data.dart';
import 'package:nai_launcher/presentation/widgets/common/owned_scroll_controller.dart';

void main() {
  for (final (label, before, after) in const [
    ('取消变回生成', true, false),
    ('生成变成取消', false, true),
  ]) {
    testWidgets('手机端按住主按钮时$label，松手不触发任何操作', (tester) async {
      final controller = _ChromeController();
      await tester.pumpWidget(_subject(controller, generating: before));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(FilledButton)),
      );
      await tester.pump();

      await tester.pumpWidget(_subject(controller, generating: after));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(controller.actions, isEmpty);

      await tester.tap(find.byType(FilledButton));
      expect(controller.actions, [after ? 'cancel' : 'generate']);
    });
  }
}

Widget _subject(_ChromeController controller, {required bool generating}) =>
    ProviderScope(
      overrides: [
        subscriptionNotifierProvider.overrideWith(_FixedSubscription.new),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: MobileGenerationChrome(
          controller: controller,
          historyViewport: controller.historyViewport,
          body: const SizedBox.expand(),
          data: MobileGenerationViewData(
            batchStatus: (
              isGenerating: generating,
              isPreparing: false,
              currentImage: 0,
              totalImages: 0,
            ),
            cooldown: const GenerationCooldownState(),
            isPromptMaximized: false,
            isSelectionMode: false,
            isFixedTagsOverlayVisible: false,
            keyboardVisible: false,
            cancelAllowed: true,
            isGenerating: generating,
            isLauncherGenerating: generating,
            requiresLogin: false,
            showRandomTools: false,
            isUpscaleMode: true,
            randomModeEnabled: false,
            promptSummary: '',
            enabledCharacterCount: 0,
            qualityEnabled: false,
            negativePresetLabel: null,
            fixedTagCount: 0,
          ),
        ),
      ),
    );

class _ChromeController extends Mock implements MobileGenerationController {
  final List<String> actions = [];
  final historyViewport = OwnedViewportOffset();

  @override
  final scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  bool get agentFullScreen => false;

  @override
  Future<void> generate(BuildContext context) async => actions.add('generate');

  @override
  void cancelGeneration() => actions.add('cancel');
}

class _FixedSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() =>
      const SubscriptionState.loaded(UserSubscription(tier: 1, active: true));
}
