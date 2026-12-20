import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/shortcuts/default_shortcuts.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/preview_selection_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_maximize_provider.dart';
import 'package:nai_launcher/presentation/screens/generation/handlers/generation_shortcut_bindings.dart';

import '../../../helpers/memory_local_storage.dart';

void main() {
  late Directory hiveDirectory;

  setUpAll(() async {
    hiveDirectory = await Directory.systemTemp.createTemp('gen-shortcuts-');
    Hive.init(hiveDirectory.path);
    await Hive.openBox<dynamic>(StorageKeys.settingsBox, bytes: Uint8List(0));
  });

  tearDownAll(() async {
    await Hive.close().timeout(const Duration(seconds: 10));
    await hiveDirectory.delete(recursive: true);
  });

  testWidgets(
    'shared shortcut bindings expose all 8 actions and preserve layout-specific togglePromptMode',
    (tester) async {
      late Map<String, VoidCallback> desktopShortcuts;
      late Map<String, VoidCallback> webShortcuts;
      late WidgetRef capturedRef;
      final negativeMode = ValueNotifier<bool>(false);
      addTearDown(negativeMode.dispose);
      final storage = MemoryLocalStorage();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [localStorageServiceProvider.overrideWithValue(storage)],
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                desktopShortcuts = buildGenerationWorkspaceShortcuts(
                  context: context,
                  ref: ref,
                  onTogglePromptMode: () => ref
                      .read(promptMaximizeNotifierProvider.notifier)
                      .toggle(),
                );
                webShortcuts = buildGenerationWorkspaceShortcuts(
                  context: context,
                  ref: ref,
                  onTogglePromptMode: () =>
                      negativeMode.value = !negativeMode.value,
                );
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );

      const expectedIds = <String>{
        ShortcutIds.generateImage,
        ShortcutIds.cancelGeneration,
        ShortcutIds.addToQueue,
        ShortcutIds.randomPrompt,
        ShortcutIds.clearPrompt,
        ShortcutIds.togglePromptMode,
        ShortcutIds.openTagLibrary,
        ShortcutIds.upscaleImage,
      };
      expect(desktopShortcuts.keys.toSet(), expectedIds);
      expect(webShortcuts.keys.toSet(), expectedIds);

      // Desktop layout toggles prompt maximize without flipping negativeMode.
      expect(capturedRef.read(promptMaximizeNotifierProvider), isFalse);
      expect(negativeMode.value, isFalse);
      desktopShortcuts[ShortcutIds.togglePromptMode]!();
      expect(capturedRef.read(promptMaximizeNotifierProvider), isTrue);
      expect(negativeMode.value, isFalse);

      // Web-style layout flips negativeMode without changing prompt maximize.
      webShortcuts[ShortcutIds.togglePromptMode]!();
      expect(negativeMode.value, isTrue);
      expect(capturedRef.read(promptMaximizeNotifierProvider), isTrue);

      // Shared clearPrompt clears positive, negative, and character prompts.
      capturedRef
          .read(generationParamsNotifierProvider.notifier)
          .updatePrompt('1girl');
      capturedRef
          .read(generationParamsNotifierProvider.notifier)
          .updateNegativePrompt('bad');
      await tester.pump();
      desktopShortcuts[ShortcutIds.clearPrompt]!();
      await tester.pump();
      expect(capturedRef.read(generationParamsNotifierProvider).prompt, isEmpty);
      expect(
        capturedRef.read(generationParamsNotifierProvider).negativePrompt,
        isEmpty,
      );
      expect(
        capturedRef.read(characterPromptNotifierProvider).characters,
        isEmpty,
      );

      // Shared cancelGeneration clears preview selection when idle.
      capturedRef
          .read(generationPreviewSelectionProvider.notifier)
          .select('img-1');
      expect(capturedRef.read(generationPreviewSelectionProvider), 'img-1');
      webShortcuts[ShortcutIds.cancelGeneration]!();
      expect(capturedRef.read(generationPreviewSelectionProvider), isNull);
    },
  );
}
