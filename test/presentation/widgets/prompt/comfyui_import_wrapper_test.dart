import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/models/metadata/metadata_import_options.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/widgets/prompt/comfyui_import_dialog.dart';
import 'package:nai_launcher/presentation/widgets/prompt/comfyui_import_wrapper.dart';

void main() {
  testWidgets('asks before importing NovelAI pipe chunks after paste', (
    tester,
  ) async {
    final controller = TextEditingController();
    String? importedBase;
    List<CharacterPrompt>? importedCharacters;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ComfyuiImportWrapper(
            controller: controller,
            onImport: (base, characters, _) {
              importedBase = base;
              importedCharacters = characters;
            },
            child: TextField(controller: controller),
          ),
        ),
      ),
    );

    controller.text =
        '2girls, outdoors, sunset | alice, blonde hair | bob, black hair';
    await tester.pumpAndSettle();

    expect(find.byType(ComfyuiImportDialog), findsOneWidget);
    expect(importedBase, isNull);
    expect(importedCharacters, isNull);
    expect(
      controller.text,
      '2girls, outdoors, sunset | alice, blonde hair | bob, black hair',
    );

    await tester.tap(find.byType(TextButton).first);
    await tester.pumpAndSettle();

    expect(importedBase, isNull);
    expect(importedCharacters, isNull);
  });

  testWidgets('imports a short pipe prompt pasted in one edit', (tester) async {
    final controller = TextEditingController();
    String? importedBase;
    List<CharacterPrompt>? importedCharacters;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ComfyuiImportWrapper(
            controller: controller,
            onImport: (base, characters, _) {
              importedBase = base;
              importedCharacters = characters;
            },
            child: TextField(controller: controller),
          ),
        ),
      ),
    );

    controller.text = 'a | b';
    await tester.pumpAndSettle();

    expect(find.byType(ComfyuiImportDialog), findsOneWidget);
    expect(importedBase, isNull);

    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(importedBase, 'a');
    expect(importedCharacters?.single.prompt, 'b');
    expect(importedCharacters?.single.negativePrompt, isEmpty);
  });

  testWidgets('imports pipe syntax when paste replaces the full selection', (
    tester,
  ) async {
    const oldText = 'scene | stale character';
    final controller = TextEditingController.fromValue(
      const TextEditingValue(
        text: oldText,
        selection: TextSelection(baseOffset: 0, extentOffset: oldText.length),
      ),
    );
    String? importedBase;
    List<CharacterPrompt>? importedCharacters;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ComfyuiImportWrapper(
            controller: controller,
            onImport: (base, characters, _) {
              importedBase = base;
              importedCharacters = characters;
            },
            child: TextField(controller: controller),
          ),
        ),
      ),
    );

    const pastedText = 'scene | replacement character';
    controller.value = const TextEditingValue(
      text: pastedText,
      selection: TextSelection.collapsed(offset: pastedText.length),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ComfyuiImportDialog), findsOneWidget);
    expect(importedBase, isNull);
    expect(controller.text, pastedText);

    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();

    expect(importedBase, 'scene');
    expect(importedCharacters?.single.prompt, 'replacement character');
    expect(controller.text, 'scene');
  });

  testWidgets('detects ComfyUI syntax when paste replaces the full selection', (
    tester,
  ) async {
    const oldText = 'an existing prompt with approximately the same length';
    final controller = TextEditingController.fromValue(
      const TextEditingValue(
        text: oldText,
        selection: TextSelection(baseOffset: 0, extentOffset: oldText.length),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ComfyuiImportWrapper(
            controller: controller,
            child: TextField(controller: controller),
          ),
        ),
      ),
    );

    const pastedText = 'scene COUPLE(0 1) 1girl, red hair';
    controller.value = const TextEditingValue(
      text: pastedText,
      selection: TextSelection.collapsed(offset: pastedText.length),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ComfyuiImportDialog), findsOneWidget);

    await tester.tap(find.byType(TextButton).first);
    await tester.pumpAndSettle();
  });

  testWidgets('import panel adapts from 320 to 1600 with 3x text', (
    tester,
  ) async {
    for (final width in [320.0, 600.0, 840.0, 1600.0]) {
      final height = width == 320 ? 568.0 : 900.0;
      final keyboardInset = width == 320 ? 220.0 : 0.0;
      await tester.binding.setSurfaceSize(Size(width, height));
      final controller = TextEditingController();
      String? importedBase;
      List<CharacterPrompt>? importedCharacters;
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(3),
              padding: const EdgeInsets.fromLTRB(12, 24, 12, 16),
              viewPadding: const EdgeInsets.fromLTRB(12, 24, 12, 16),
              viewInsets: EdgeInsets.only(bottom: keyboardInset),
            ),
            child: child!,
          ),
          home: Scaffold(
            body: ComfyuiImportWrapper(
              controller: controller,
              onImport: (base, characters, _) {
                importedBase = base;
                importedCharacters = characters;
              },
              child: TextField(controller: controller),
            ),
          ),
        ),
      );

      controller.text = 'scene | first character | second character';
      await tester.pumpAndSettle();

      expect(find.byType(ComfyuiImportDialog), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'width=$width');

      final import = find.byType(FilledButton);
      await tester.ensureVisible(import);
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('adaptive-bottom-sheet'));
      final visibleImport = tester
          .getRect(import)
          .intersect(tester.getRect(sheet));
      expect(visibleImport.height, greaterThan(0), reason: 'width=$width');
      await tester.tapAt(visibleImport.center);
      await tester.pumpAndSettle();

      expect(importedBase, 'scene');
      expect(importedCharacters, hasLength(2));
      expect(tester.takeException(), isNull, reason: 'import width=$width');
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets('typing a separator incrementally does not interrupt editing', (
    tester,
  ) async {
    final controller = TextEditingController();
    var importCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ComfyuiImportWrapper(
            controller: controller,
            onImport: (_, _, _) => importCount++,
            child: TextField(controller: controller),
          ),
        ),
      ),
    );

    for (final text in ['a', 'a ', 'a |', 'a | ', 'a | b']) {
      controller.text = text;
      await tester.pump();
    }

    expect(importCount, 0);
    expect(controller.text, 'a | b');
  });

  testWidgets('does not offer import for NovelAI random choice prompts', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ComfyuiImportWrapper(
            controller: controller,
            onImport: (_, _, _) {},
            child: TextField(controller: controller),
          ),
        ),
      ),
    );

    const pastedText =
        'The scene shows a girl in a red sweater and blue shorts '
        '||standing|sitting|waving|jumping|crouching down|saluting|'
        'staring into the distance|| on the beach.';
    controller.text = pastedText;
    await tester.pumpAndSettle();

    expect(find.byType(ComfyuiImportDialog), findsNothing);
    expect(controller.text, pastedText);
  });

  testWidgets('stays silent while disabled and resumes from the latest text', (
    tester,
  ) async {
    final controller = TextEditingController();
    final enabled = ValueNotifier(false);
    addTearDown(controller.dispose);
    addTearDown(enabled.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ValueListenableBuilder<bool>(
            valueListenable: enabled,
            builder: (context, value, child) => ComfyuiImportWrapper(
              controller: controller,
              enabled: value,
              onImport: (_, _, _) {},
              child: child!,
            ),
            child: TextField(controller: controller),
          ),
        ),
      ),
    );

    controller.text = 'scene | alice | bob';
    await tester.pumpAndSettle();
    expect(find.byType(ComfyuiImportDialog), findsNothing);

    enabled.value = true;
    await tester.pump();
    controller.text = 'scene | alice | bob, smile';
    await tester.pumpAndSettle();
    expect(find.byType(ComfyuiImportDialog), findsNothing);

    controller.text = 'scene | first character | second character';
    await tester.pumpAndSettle();
    expect(find.byType(ComfyuiImportDialog), findsOneWidget);

    await tester.tap(find.byType(TextButton).first);
    await tester.pumpAndSettle();
  });

  testWidgets('does not import normal text or incomplete pipe chunks', (
    tester,
  ) async {
    final controller = TextEditingController();
    var importCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ComfyuiImportWrapper(
            controller: controller,
            onImport: (_, _, _) => importCount++,
            child: TextField(controller: controller),
          ),
        ),
      ),
    );

    controller.text = 'a regular prompt that is longer than twenty characters';
    await tester.pump();
    controller.text = 'a regular prompt with an unfinished separator | ';
    await tester.pump();

    expect(importCount, 0);
  });
  group('character import mode', () {
    Future<(TextEditingController, List<CharacterImportMode>)> pumpWrapper(
      WidgetTester tester, {
      Size size = const Size(800, 600),
      double textScale = 1,
      CharacterImportMode initialMode = CharacterImportMode.replace,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final modes = <CharacterImportMode>[];
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: ComfyuiImportWrapper(
              controller: controller,
              initialCharacterImportMode: initialMode,
              onImport: (_, _, mode) => modes.add(mode),
              child: TextField(controller: controller),
            ),
          ),
        ),
      );
      controller.text = 'scene | first character | second character';
      await tester.pumpAndSettle();
      return (controller, modes);
    }

    AppLocalizations l10nOf(WidgetTester tester) =>
        AppLocalizations.of(tester.element(find.byType(ComfyuiImportDialog)))!;

    testWidgets('defaults to replacing existing characters', (tester) async {
      final (controller, modes) = await pumpWrapper(tester);
      final l10n = l10nOf(tester);

      expect(find.text(l10n.metadataImport_characterMode), findsOneWidget);
      expect(find.text(l10n.metadataImport_characterReplace), findsOneWidget);
      expect(find.text(l10n.metadataImport_characterAppend), findsOneWidget);

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      expect(modes, [CharacterImportMode.replace]);
      expect(controller.text, 'scene');
    });

    testWidgets('reports append when the user picks it', (tester) async {
      final (controller, modes) = await pumpWrapper(tester);
      final l10n = l10nOf(tester);

      await tester.tap(find.text(l10n.metadataImport_characterAppend));
      await tester.pump();
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      expect(modes, [CharacterImportMode.append]);
      expect(controller.text, 'scene');
    });

    testWidgets('opens with the remembered mode preselected', (tester) async {
      final (_, modes) = await pumpWrapper(
        tester,
        initialMode: CharacterImportMode.append,
      );

      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      expect(modes, [CharacterImportMode.append]);
    });

    for (final width in [320.0, 600.0, 840.0, 1180.0, 1600.0]) {
      for (final textScale in [1.0, 3.0]) {
        testWidgets(
          'keeps both modes reachable at $width wide, text scale $textScale',
          (tester) async {
            final (_, modes) = await pumpWrapper(
              tester,
              size: Size(width, 640),
              textScale: textScale,
            );
            final l10n = l10nOf(tester);
            final append = find.text(l10n.metadataImport_characterAppend);

            // 列表惰性构建，大字号下选项在首屏之外，先滚到它再操作。
            await tester.scrollUntilVisible(
              append,
              80,
              scrollable: find
                  .descendant(
                    of: find.byType(ComfyuiImportDialog),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            );
            await tester.pump();
            await tester.tap(append);
            await tester.pump();
            await tester.tap(find.byType(FilledButton));
            await tester.pumpAndSettle();

            expect(modes, [CharacterImportMode.append]);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('keyboard confirmation', () {
    Future<
      (
        TextEditingController,
        List<
          ({
            String base,
            List<CharacterPrompt> characters,
            CharacterImportMode mode,
          })
        >,
      )
    >
    pumpDialog(
      WidgetTester tester, {
      Size size = const Size(1280, 900),
      String pastedText = 'scene | first character | second character',
      CharacterImportMode initialMode = CharacterImportMode.replace,
    }) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final results =
          <
            ({
              String base,
              List<CharacterPrompt> characters,
              CharacterImportMode mode,
            })
          >[];

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ComfyuiImportWrapper(
              controller: controller,
              initialCharacterImportMode: initialMode,
              onImport: (base, characters, mode) {
                results.add((base: base, characters: characters, mode: mode));
              },
              child: TextField(controller: controller),
            ),
          ),
        ),
      );

      controller.text = pastedText;
      await tester.pumpAndSettle();
      expect(find.byType(ComfyuiImportDialog), findsOneWidget);
      return (controller, results);
    }

    AppLocalizations l10nOf(WidgetTester tester) =>
        AppLocalizations.of(tester.element(find.byType(ComfyuiImportDialog)))!;

    testWidgets(
      'Enter and NumpadEnter confirm on desktop dialog and compact bottom sheet',
      (tester) async {
        final cases = [
          (size: const Size(1280, 900), key: LogicalKeyboardKey.enter),
          (size: const Size(1280, 900), key: LogicalKeyboardKey.numpadEnter),
          (size: const Size(600, 800), key: LogicalKeyboardKey.enter),
          (size: const Size(600, 800), key: LogicalKeyboardKey.numpadEnter),
        ];

        for (final testCase in cases) {
          await tester.pumpWidget(const SizedBox.shrink());
          final (controller, results) = await pumpDialog(
            tester,
            size: testCase.size,
          );

          await tester.sendKeyEvent(testCase.key);
          await tester.pumpAndSettle();

          expect(
            find.byType(ComfyuiImportDialog),
            findsNothing,
            reason: 'size=${testCase.size} key=${testCase.key}',
          );
          expect(results, hasLength(1));
          expect(results.single.base, 'scene');
          expect(results.single.characters, hasLength(2));
          expect(controller.text, 'scene');
        }
      },
    );

    testWidgets(
      'Enter confirms with updated radio mode, checkbox state, and after list drag unfocus',
      (tester) async {
        final (_, results) = await pumpDialog(
          tester,
          pastedText:
              'scene COUPLE(0 0.5) 1girl, red hair COUPLE(0.5 1) 1boy, blue hair',
        );
        final l10n = l10nOf(tester);

        // Space on CheckboxListTile should only toggle position option, not submit.
        final checkboxFinder = find.byType(CheckboxListTile);
        expect(checkboxFinder, findsOneWidget);
        final checkboxFocus = Focus.of(
          tester.element(find.text(l10n.comfyImport_usePositionInfo)),
        );
        checkboxFocus.requestFocus();
        await tester.pump();
        expect(checkboxFocus.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.space);
        await tester.pump();
        expect(find.byType(ComfyuiImportDialog), findsOneWidget);
        expect(tester.widget<CheckboxListTile>(checkboxFinder).value, isFalse);

        // Focus RadioListTile, switch selection with arrow key, then drag ListView.
        final replaceRadioFocus = Focus.of(
          tester.element(find.text(l10n.metadataImport_characterReplace)),
        );
        replaceRadioFocus.requestFocus();
        await tester.pump();
        expect(replaceRadioFocus.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();

        await tester.drag(
          find.descendant(
            of: find.byType(ComfyuiImportDialog),
            matching: find.byType(ListView),
          ),
          const Offset(0, -40),
        );
        await tester.pump();

        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();

        expect(find.byType(ComfyuiImportDialog), findsNothing);
        expect(results, hasLength(1));
        expect(results.single.mode, CharacterImportMode.append);
        expect(
          results.single.characters.every(
            (c) => c.positionMode == CharacterPositionMode.aiChoice,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'respects cancel button, header close button, Escape, and ignores Ctrl+Enter',
      (tester) async {
        // 1. Ctrl+Enter should not trigger submission.
        final (_, ctrlResults) = await pumpDialog(tester);
        final l10n = l10nOf(tester);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
        await tester.pump();
        expect(find.byType(ComfyuiImportDialog), findsOneWidget);
        expect(ctrlResults, isEmpty);

        // 2. Enter while cancel button is focused should cancel without importing.
        final cancelFocus = Focus.of(
          tester.element(find.text(l10n.common_cancel)),
        );
        cancelFocus.requestFocus();
        await tester.pump();
        expect(cancelFocus.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(ComfyuiImportDialog), findsNothing);
        expect(ctrlResults, isEmpty);

        // 3. Enter while AdaptivePresenter header close button is focused should close without importing.
        await tester.pumpWidget(const SizedBox.shrink());
        final (_, headerCloseResults) = await pumpDialog(tester);
        final closeFocus = Focus.of(tester.element(find.byIcon(Icons.close)));
        closeFocus.requestFocus();
        await tester.pump();
        expect(closeFocus.hasPrimaryFocus, isTrue);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(find.byType(ComfyuiImportDialog), findsNothing);
        expect(headerCloseResults, isEmpty);

        // 4. Escape should cancel without importing.
        await tester.pumpWidget(const SizedBox.shrink());
        final (_, escapeResults) = await pumpDialog(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.byType(ComfyuiImportDialog), findsNothing);
        expect(escapeResults, isEmpty);
      },
    );
  });
}
