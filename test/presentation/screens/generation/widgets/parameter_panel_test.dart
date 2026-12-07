import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_params_notifier.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/generation_param_sections.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/parameter_panel.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/precise_reference_panel.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/reverse_prompt_panel.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/size_selector.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/vibe_transfer_content.dart';
import 'package:nai_launcher/presentation/widgets/character/inline_character_section.dart';
import 'package:nai_launcher/presentation/widgets/common/editable_double_field.dart';
import 'package:nai_launcher/presentation/widgets/common/themed_slider.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../../../helpers/fake_save_file_picker.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveTempDir;

  setUpAll(() async {
    hiveTempDir = await Directory.systemTemp.createTemp(
      'parameter_panel_test_',
    );
    Hive.init(hiveTempDir.path);
    // 内存后端：落盘写一旦从 widget test 的 FakeAsync 时钟发起就不会完成，会锁死 box
    await Hive.openBox(StorageKeys.settingsBox, bytes: Uint8List(0));
  });

  setUp(() {
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.windows,
    );
  });

  tearDown(() async {
    PlatformCapabilities.debugOverride = null;
    await Hive.box(StorageKeys.settingsBox).clear();
  });

  tearDownAll(() async {
    // 有界等待：box 被锁死时快速失败，不把整个测试分片拖到看门狗超时
    await Hive.close().timeout(const Duration(seconds: 10));
    if (await hiveTempDir.exists()) {
      await hiveTempDir.delete(recursive: true);
    }
  });

  group('resolveManualSizeFieldSyncText', () {
    test('keeps focused field text untouched while user is typing', () {
      final result = resolveManualSizeFieldSyncText(
        currentText: '83',
        targetValue: 8,
        hasFocus: true,
      );

      expect(result, isNull);
    });

    test('syncs unfocused field to latest widget value', () {
      final result = resolveManualSizeFieldSyncText(
        currentText: '832',
        targetValue: 1216,
        hasFocus: false,
      );

      expect(result, equals('1216'));
    });
  });

  group('resolveSeedFieldSyncText', () {
    test('keeps focused seed text untouched while user is typing', () {
      final result = resolveSeedFieldSyncText(
        currentText: '',
        seed: 123456,
        hasFocus: true,
      );

      expect(result, isNull);
    });

    test('syncs unfocused field to external seed value', () {
      final result = resolveSeedFieldSyncText(
        currentText: '',
        seed: 123456,
        hasFocus: false,
      );

      expect(result, equals('123456'));
    });

    test('syncs random seed state to empty field text', () {
      final result = resolveSeedFieldSyncText(
        currentText: '123456',
        seed: -1,
        hasFocus: false,
      );

      expect(result, equals(''));
    });
  });

  group('ParameterPanel', () {
    testWidgets('parameter sliders keep their discrete behavior', (
      tester,
    ) async {
      // 默认 800×600 窗口会把面板压到 600px，CFG 区落在惰性列表构建范围外
      await tester.binding.setSurfaceSize(const Size(960, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWith(
              (ref) => _TestLocalStorageService(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              _TestVibeLibraryStorageService(),
            ),
            kritaBridgeNotifierProvider.overrideWith(
              _TestKritaBridgeNotifier.new,
            ),
          ],
          child: const MaterialApp(
            locale: Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SizedBox(width: 960, height: 1200, child: ParameterPanel()),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      final cfgSliders = tester
          .widgetList<ThemedSlider>(find.byType(ThemedSlider))
          .where(
            (slider) =>
                slider.min == 1 && slider.max == 20 && slider.value == 5.0,
          )
          .toList();

      final stepsSliders = tester
          .widgetList<ThemedSlider>(find.byType(ThemedSlider))
          .where(
            (slider) =>
                slider.min == 1 && slider.max == 50 && slider.divisions == 49,
          )
          .toList();

      expect(cfgSliders, hasLength(1));
      expect(cfgSliders.single.divisions, equals(190));
      expect(stepsSliders, hasLength(1));
      expect(stepsSliders.single.divisions, equals(49));
    });

    testWidgets('步数与 CFG 滑块以不含数值的名称朗读，读数与标题一致', (tester) async {
      // 默认 800×600 窗口会把面板压到 600px，CFG 区落在惰性列表构建范围外
      await tester.binding.setSurfaceSize(const Size(960, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWith(
              (ref) => _TestLocalStorageService(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              _TestVibeLibraryStorageService(),
            ),
            kritaBridgeNotifierProvider.overrideWith(
              _TestKritaBridgeNotifier.new,
            ),
          ],
          child: const MaterialApp(
            locale: Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SizedBox(width: 960, height: 1200, child: ParameterPanel()),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));

      final steps = _sliderNode('步数');
      expect(steps.value, matches(RegExp(r'^\d+$')));
      expect(find.text('步数: ${steps.value}'), findsOneWidget);

      final cfg = _sliderNode('CFG 强度');
      expect(cfg.value, matches(RegExp(r'^\d+\.\d$')));
      expect(find.text('CFG 强度：${cfg.value}'), findsOneWidget);
    });

    testWidgets('高级选项在侧栏色面内使用独立 Material', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWith(
              (ref) => _TestLocalStorageService(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              _TestVibeLibraryStorageService(),
            ),
            kritaBridgeNotifierProvider.overrideWith(
              _TestKritaBridgeNotifier.new,
            ),
          ],
          child: const MaterialApp(
            locale: Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: DecoratedBox(
                decoration: BoxDecoration(color: Color(0xFF1A1A1A)),
                child: SizedBox(
                  width: 320,
                  height: 1200,
                  child: ParameterPanel(),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();
      final advancedOptions = find.byWidgetPredicate(
        (widget) =>
            widget is ExpansionTile &&
            widget.title is Text &&
            (widget.title as Text).data == '高级选项',
      );
      await tester.scrollUntilVisible(
        advancedOptions,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      final material = tester
          .element(advancedOptions)
          .findAncestorWidgetOfExactType<Material>();
      expect(material, isNotNull);
      expect(material!.type, MaterialType.transparency);

      await tester.tap(advancedOptions);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('高级选项只在当前模型有可显示的控件时出现', (tester) async {
      // 足够高的画布让惰性列表一次建出全部分节，「不存在」的断言才有意义
      await tester.binding.setSurfaceSize(const Size(960, 6000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWith(
              (ref) => _TestLocalStorageService(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              _TestVibeLibraryStorageService(),
            ),
            kritaBridgeNotifierProvider.overrideWith(
              _TestKritaBridgeNotifier.new,
            ),
          ],
          child: const MaterialApp(
            locale: Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SizedBox(width: 960, height: 6000, child: ParameterPanel()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(ParameterPanel)),
      );
      final notifier = container.read(
        generationParamsNotifierProvider.notifier,
      );
      final advancedOptions = find.byWidgetPredicate(
        (widget) =>
            widget is ExpansionTile &&
            widget.title is Text &&
            (widget.title as Text).data == '高级选项',
      );

      Future<void> expectAdvancedOptions({
        required String model,
        String sampler = 'k_euler_ancestral',
        required bool visible,
      }) async {
        notifier
          ..updateModel(model)
          ..updateSampler(sampler);
        await tester.pumpAndSettle();
        expect(
          advancedOptions,
          visible ? findsOneWidget : findsNothing,
          reason: '$model $sampler',
        );
      }

      await expectAdvancedOptions(
        model: 'nai-diffusion-4-5-full',
        visible: true,
      );
      await expectAdvancedOptions(model: 'nai-diffusion-furry', visible: false);
      await expectAdvancedOptions(model: 'nai-diffusion-3', visible: true);
      await expectAdvancedOptions(
        model: 'nai-diffusion-3',
        sampler: 'ddim',
        visible: false,
      );
      await expectAdvancedOptions(
        model: 'nai-diffusion-5-full-medium',
        visible: true,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('经典侧栏显示角色编辑，移动参数面板不重复挂载', (tester) async {
      Widget buildSubject({required bool showCharacterEditor}) {
        return ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWith(
              (ref) => _TestLocalStorageService(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              _TestVibeLibraryStorageService(),
            ),
            kritaBridgeNotifierProvider.overrideWith(
              _TestKritaBridgeNotifier.new,
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 1200,
                child: ParameterPanel(showCharacterEditor: showCharacterEditor),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(buildSubject(showCharacterEditor: true));
      await tester.pumpAndSettle();

      final parameterList = tester.widget<ListView>(
        find.byType(ListView).first,
      );
      final children =
          (parameterList.childrenDelegate as SliverChildListDelegate).children;
      final seedIndex = children.indexWhere((child) => child is SeedSection);
      final characterIndex = children.indexWhere(
        (child) => child is InlineCharacterSection,
      );
      final reversePromptIndex = children.indexWhere(
        (child) => child is ReversePromptPanel,
      );
      expect(seedIndex, lessThan(characterIndex));
      expect(characterIndex, lessThan(reversePromptIndex));

      await tester.scrollUntilVisible(
        find.byKey(const Key('character-secondary-menu')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('character-secondary-menu')), findsOneWidget);
      expect(
        find.byKey(const Key('character-secondary-menu')).hitTestable(),
        findsOneWidget,
      );
      expect(find.byKey(const Key('character-add-female')), findsOneWidget);
      expect(
        find.byKey(const Key('character-add-from-library')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(buildSubject(showCharacterEditor: false));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('character-secondary-menu')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('VibeTransferContent', () {
    testWidgets('exposes a local file drop region for add-from-file', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SizedBox(
                width: 720,
                child: VibeTransferContent(
                  vibes: const [],
                  normalizeVibeStrength: true,
                  showBackground: false,
                  onAddVibe: () {},
                  onAddLibraryVibe: (_) {},
                  onRemoveVibe: (_) {},
                  onUpdateStrength: (_, __) {},
                  onUpdateInfoExtracted: (_, __) {},
                  onUpdateEnabled: (_, __) {},
                  onClearAll: () {},
                  onImportDroppedResources: (_) async => 0,
                  recentEntries: const [],
                  isRecentCollapsed: false,
                  onToggleRecentCollapsed: () {},
                ),
              ),
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('Add from File'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Add from File'),
          matching: find.byType(DropRegion),
        ),
        findsWidgets,
      );
    });
  });

  group('PreciseReferencePanel', () {
    testWidgets(
      'V5 exposes outfit preference and keeps fidelity across model switches',
      (tester) async {
        final container = await _openPrecisePanel(tester);
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        final reference = find.byKey(
          const Key('precise-reference-prefer-outfit-0'),
        );
        ImageParams params() =>
            container.read(generationParamsNotifierProvider);

        expect(tester.widget<CheckboxListTile>(reference).value, isTrue);
        expect(find.text('Fidelity'), findsNothing);
        expect(find.byType(EditableDoubleField), findsOneWidget);
        final dropdown = tester.widget<DropdownButton<PreciseRefType>>(
          find.byType(DropdownButton<PreciseRefType>),
        );
        expect(
          dropdown.items!.map((item) => item.value),
          PreciseRefType.values,
        );

        await tester.tap(reference);
        await tester.pump();
        expect(params().preciseReferences.single.preferSameOutfit, isFalse);
        expect(tester.widget<Slider>(find.byType(Slider)).value, 0.5);
        tester.widget<Slider>(find.byType(Slider)).onChanged!(0.752);
        await tester.pump();
        expect(params().preciseReferences.single.strength, 3.0);
        for (final value in [-1.25, 6.8]) {
          await tester.ensureVisible(find.byType(TextField));
          await tester.enterText(find.byType(TextField), '$value');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          expect(params().preciseReferences.single.strength, value);
        }

        notifier.updateModel(ImageModels.animeDiffusionV45Full);
        await tester.pump();
        expect(reference, findsNothing);
        expect(find.byType(EditableDoubleField), findsNWidgets(2));
        expect(params().preciseReferences.single.fidelity, 0.65);
        notifier.updateModel(ImageModels.animeDiffusionV5Curated);
        await tester.pump();
        expect(tester.widget<CheckboxListTile>(reference).value, isFalse);
        expect(params().preciseReferences.single.strength, 6.8);
        expect(params().preciseReferences.single.fidelity, 0.65);
      },
    );

    testWidgets(
      'shows warnings based on the model actually used for inpainting',
      (tester) async {
        final container = await _openPrecisePanel(
          tester,
          type: PreciseRefType.costume,
        );
        final notifier = container.read(
          generationParamsNotifierProvider.notifier,
        );
        final l10n = AppLocalizations.of(
          tester.element(find.byType(PreciseReferencePanel)),
        )!;

        notifier.updateAction(ImageGenerationAction.infill);
        await tester.pump();
        expect(find.text(l10n.preciseRef_inpaintUnsupported), findsOneWidget);
        expect(find.text(l10n.preciseRef_outfitUnsupported), findsNothing);
        expect(find.text(l10n.preciseRef_costHint), findsNothing);

        notifier.updateModel(ImageModels.animeDiffusionV5Curated);
        await tester.pump();
        expect(find.text(l10n.preciseRef_inpaintUnsupported), findsNothing);
        expect(find.text(l10n.preciseRef_outfitUnsupported), findsOneWidget);
        for (var index = 0; index < 17; index++) {
          notifier.addPreciseReference(
            _validPngBytes(width: 4, height: 4),
            type: PreciseRefType.character,
          );
        }
        await tester.pump();
        expect(find.text(l10n.preciseRef_limitExceeded(16)), findsOneWidget);
        notifier.updatePreciseReference(17, enabled: false);
        await tester.pump();
        expect(find.text(l10n.preciseRef_limitExceeded(16)), findsNothing);
        expect(find.text(l10n.preciseRef_costHint), findsOneWidget);
      },
    );

    for (final width in [320.0, 600.0, 840.0, 1180.0, 1600.0]) {
      testWidgets('V5 controls remain reachable at $width with 3x text', (
        tester,
      ) async {
        await tester.binding.setSurfaceSize(Size(width, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await _openPrecisePanel(tester, textScale: 3);

        for (final finder in [
          find.byKey(const Key('precise-reference-enabled-switch-0')),
          find.byType(DropdownButton<PreciseRefType>),
          find.byKey(const Key('precise-reference-prefer-outfit-0')),
          find.byType(TextField),
          find.byType(Slider),
          find.byKey(const Key('precise-reference-save-to-library-0')),
          find.byKey(const Key('precise-reference-delete-0')),
          find.text('Add Reference'),
          find.byKey(const Key('precise-ref-panel-from-library')),
          find.byKey(const Key('precise-ref-panel-save-to-library')),
        ]) {
          expect(finder, findsOneWidget);
          await tester.ensureVisible(finder);
          await tester.pump();
          expect(
            finder.hitTestable(),
            findsOneWidget,
            reason: '$finder at $width',
          );
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
      'V5 retains edits through collapse and short landscape with keyboard insets',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 720));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewInsets);
        final container = await _openPrecisePanel(tester, textScale: 3);
        final title = find.text('Precise Reference');
        final field = find.byType(TextField);
        await tester.ensureVisible(field);
        await tester.enterText(field, '-2.75');

        await tester.binding.setSurfaceSize(const Size(600, 300));
        tester.view.padding = const FakeViewPadding(left: 20, right: 20);
        tester.view.viewInsets = const FakeViewPadding(bottom: 120);
        await tester.pump();
        expect(tester.widget<TextField>(field).controller!.text, '-2.75');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        tester.view.resetViewInsets();
        await tester.ensureVisible(title);
        await tester.tap(title);
        await tester.pumpAndSettle();
        expect(field, findsNothing);
        await tester.tap(title);
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(field).controller!.text, '-2.75');
        expect(
          container
              .read(generationParamsNotifierProvider)
              .preciseReferences
              .single
              .strength,
          -2.75,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('数值输入不限制参考强度和保真度', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWith(
              (ref) => _TestLocalStorageService(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              _TestVibeLibraryStorageService(),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(width: 720, child: PreciseReferencePanel()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(PreciseReferencePanel)),
      );
      container
          .read(generationParamsNotifierProvider.notifier)
          .addPreciseReference(
            _validPngBytes(width: 4, height: 4),
            type: PreciseRefType.character,
            strength: 3.5,
            fidelity: -2.25,
            isNormalizedPng: true,
          );
      await tester.pump();

      await tester.tap(find.text('Precise Reference'));
      await tester.pumpAndSettle();

      final fields = tester
          .widgetList<EditableDoubleField>(find.byType(EditableDoubleField))
          .toList();
      final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();

      expect(fields, hasLength(2));
      expect(fields[0].value, 3.5);
      expect(fields[0].min, isNull);
      expect(fields[0].max, isNull);
      expect(fields[1].value, -2.25);
      expect(fields[1].min, isNull);
      expect(fields[1].max, isNull);
      expect(sliders, hasLength(2));
      expect(sliders[0].value, 1.0);
      expect(sliders[1].value, 0.0);
      expect(sliders[0].divisions, 20);
      expect(sliders[1].divisions, 20);
      final typeDropdown = tester.widget<DropdownButton<PreciseRefType>>(
        find.byType(DropdownButton<PreciseRefType>),
      );
      expect(
        typeDropdown.items!.map((item) => item.value),
        PreciseRefType.selectable(outfit: false),
      );

      await tester.enterText(find.byType(TextField).at(0), '4.25');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(
        container
            .read(generationParamsNotifierProvider)
            .preciseReferences
            .single
            .strength,
        4.25,
      );
      container
          .read(generationParamsNotifierProvider.notifier)
          .updatePreciseReferenceType(0, PreciseRefType.costume);
      await tester.pump();
      final retained = tester.widget<DropdownButton<PreciseRefType>>(
        find.byType(DropdownButton<PreciseRefType>),
      );
      expect(
        retained.items!.map((item) => item.value),
        contains(PreciseRefType.costume),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('imports every image selected for precise reference', (
      tester,
    ) async {
      final filePicker = _FakeFilePicker(
        FilePickerResult([
          PlatformFile(
            name: 'first.png',
            size: 1,
            bytes: _validPngBytes(width: 4, height: 4),
          ),
          PlatformFile(
            name: 'second.png',
            size: 1,
            bytes: _validPngBytes(width: 5, height: 3),
          ),
        ]),
      );
      useFakeFilePicker(filePicker);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWith(
              (ref) => _TestLocalStorageService(),
            ),
            vibeLibraryStorageServiceProvider.overrideWithValue(
              _TestVibeLibraryStorageService(),
            ),
            naiImageEnhancementApiServiceProvider.overrideWithValue(
              _FakeEnhancementApiService(),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: SingleChildScrollView(
                child: SizedBox(width: 720, child: PreciseReferencePanel()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Precise Reference'));
      await tester.pumpAndSettle();
      expect(find.byType(DropRegion), findsOneWidget);
      await tester.tap(find.text('Add Reference'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Character'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(PreciseReferencePanel)),
      );
      final references = container
          .read(generationParamsNotifierProvider)
          .preciseReferences;

      expect(filePicker.lastType, FileType.image);
      expect(filePicker.lastAllowMultiple, isTrue);
      expect(references, hasLength(2));
    });
  });
}

Future<ProviderContainer> _openPrecisePanel(
  WidgetTester tester, {
  double textScale = 1,
  PreciseRefType type = PreciseRefType.characterAndStyle,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localStorageServiceProvider.overrideWithValue(
          _TestLocalStorageService(),
        ),
        vibeLibraryStorageServiceProvider.overrideWithValue(
          _TestVibeLibraryStorageService(),
        ),
      ],
      child: MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(child: PreciseReferencePanel()),
          ),
        ),
      ),
    ),
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(PreciseReferencePanel)),
  );
  final notifier = container.read(generationParamsNotifierProvider.notifier);
  await notifier.restoreGenerationState();
  notifier.updateModel(ImageModels.animeDiffusionV5Full);
  notifier.addPreciseReference(
    _validPngBytes(width: 4, height: 4),
    type: type,
    fidelity: 0.65,
  );
  await tester.pump();
  await tester.tap(find.text('Precise Reference'));
  await tester.pumpAndSettle();
  return container;
}

Uint8List _validPngBytes({required int width, required int height}) =>
    Uint8List.fromList(img.encodePng(img.Image(width: width, height: height)));

class _FakeFilePicker extends FilePickerPlatform {
  _FakeFilePicker(this.result);

  final FilePickerResult? result;
  FileType? lastType;
  bool? lastAllowMultiple;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async {
    lastType = type;
    lastAllowMultiple = allowMultiple;
    return result;
  }
}

class _TestLocalStorageService extends LocalStorageService {
  final Map<String, Object?> _settings = {};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    final value = _settings[key];
    return value is T ? value : defaultValue;
  }

  @override
  Future<void> setSetting<T>(String key, T value) async {
    _settings[key] = value;
  }

  @override
  String getLastPrompt() => '';

  @override
  String getLastNegativePrompt() => '';

  @override
  String getDefaultModel() => 'nai-diffusion-4-5-full';

  @override
  String getDefaultSampler() => 'k_euler_ancestral';

  @override
  int getDefaultSteps() => 28;

  @override
  double getDefaultScale() => 5.0;

  @override
  int getDefaultWidth() => 832;

  @override
  int getDefaultHeight() => 1216;

  @override
  bool getLastSmea() => false;

  @override
  bool getLastSmeaDyn() => false;

  @override
  double getLastCfgRescale() => 0.0;

  @override
  String getLastNoiseSchedule() => 'native';

  @override
  bool getLastVarietyPlus() => false;

  @override
  bool getSeedLocked() => false;

  @override
  int? getLockedSeedValue() => null;
}

class _TestVibeLibraryStorageService extends VibeLibraryStorageService {
  @override
  Future<String?> loadGenerationStateJson() async => null;

  @override
  Future<List<VibeLibraryEntry>> getRecentDisplayEntries({
    int limit = 20,
  }) async {
    return const [];
  }

  @override
  Future<void> saveGenerationStateUtf8Json(Uint8List stateJson) async {}
}

class _FakeEnhancementApiService extends NAIImageEnhancementApiService {
  _FakeEnhancementApiService() : super(Dio());
}

class _TestKritaBridgeNotifier extends KritaBridgeNotifier {
  @override
  Future<void> disable({bool persist = true}) async {}

  @override
  Future<void> close() async {}
}

SemanticsNode _sliderNode(String label) {
  final slider = find.semantics.byPredicate(
    (node) => node.flagsCollection.isSlider && node.label == label,
  );
  expect(slider, findsOne, reason: label);
  return slider.evaluate().single;
}
