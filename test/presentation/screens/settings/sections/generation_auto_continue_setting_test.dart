import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/screens/settings/sections/generation_settings_section.dart';

import '../../../../helpers/memory_local_storage.dart';

const _switchKey = Key('settings-generation-auto-continue');
const _limitKey = StorageKeys.protectionLimitGenerationInterval;
const _allowedKey = StorageKeys.generationAutoContinueAllowed;

void main() {
  late _Storage storage;

  setUp(() => storage = _Storage());

  Future<void> pumpSection(
    WidgetTester tester, {
    Size size = const Size(1000, 1600),
    double textScale = 1,
    Locale locale = const Locale('zh'),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWithValue(storage)],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: GenerationSettingsSection()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapSwitch(WidgetTester tester) async {
    final toggle = find.descendant(
      of: find.byKey(_switchKey),
      matching: find.byType(Switch),
    );
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
  }

  bool switchValue(WidgetTester tester) =>
      tester.widget<SwitchListTile>(find.byKey(_switchKey)).value;

  final option = find.byType(CheckboxListTile);

  group('打开自动连续生成', () {
    testWidgets('默认关闭，先说明封号风险，确认后连同限制生图频率一起打开', (tester) async {
      await pumpSection(tester);
      expect(switchValue(tester), isFalse);

      await tapSwitch(tester);
      expect(find.textContaining('账号可能因此被限制或封禁'), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(option).value, isTrue);
      expect(switchValue(tester), isFalse);
      expect(storage.values, isEmpty);

      await tester.tap(find.text('仍要打开'));
      await tester.pumpAndSettle();

      expect(switchValue(tester), isTrue);
      expect(storage.values[_allowedKey], isTrue);
      expect(storage.values[_limitKey], isTrue);
    });

    testWidgets('去掉勾选后不动生图频率', (tester) async {
      await pumpSection(tester);
      await tapSwitch(tester);

      await tester.tap(option);
      await tester.pumpAndSettle();
      await tester.tap(find.text('仍要打开'));
      await tester.pumpAndSettle();

      expect(storage.values[_allowedKey], isTrue);
      expect(storage.values, isNot(contains(_limitKey)));
    });

    testWidgets('取消后两个设置都保持原样', (tester) async {
      await pumpSection(tester);
      await tapSwitch(tester);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(switchValue(tester), isFalse);
      expect(storage.values, isEmpty);
    });

    testWidgets('已限制生图频率时照样警告，写明当前间隔且不再给勾选项', (tester) async {
      storage.values.addAll({
        _limitKey: true,
        StorageKeys.protectionGenerationIntervalSeconds: 12,
      });
      await pumpSection(tester);
      await tapSwitch(tester);

      expect(find.textContaining('账号可能因此被限制或封禁'), findsOneWidget);
      expect(find.textContaining('至少间隔 12 秒'), findsOneWidget);
      expect(option, findsNothing);

      await tester.tap(find.text('仍要打开'));
      await tester.pumpAndSettle();
      expect(storage.values[_allowedKey], isTrue);
    });

    testWidgets('限制生图频率没存上时不打开自动连续生成', (tester) async {
      storage.unwritableKeys.add(_limitKey);
      await pumpSection(tester);
      await tapSwitch(tester);

      await tester.tap(find.text('仍要打开'));
      await tester.pumpAndSettle();

      expect(find.textContaining('保存失败'), findsOneWidget);
      expect(switchValue(tester), isFalse);
      expect(storage.values, isEmpty);
    });

    testWidgets('自己没存上时开关退回关闭并提示', (tester) async {
      storage.unwritableKeys.add(_allowedKey);
      await pumpSection(tester);
      await tapSwitch(tester);

      await tester.tap(find.text('仍要打开'));
      await tester.pumpAndSettle();

      expect(find.textContaining('保存失败'), findsOneWidget);
      expect(switchValue(tester), isFalse);
    });
  });

  testWidgets('关闭不用确认，失败重试随之停用', (tester) async {
    storage.values[_allowedKey] = true;
    await pumpSection(tester);
    List<Slider> sliders() =>
        tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders(), hasLength(2));
    expect(sliders().every((slider) => slider.onChanged != null), isTrue);

    await tapSwitch(tester);

    expect(find.text('仍要打开'), findsNothing);
    expect(storage.values[_allowedKey], isFalse);
    expect(sliders().every((slider) => slider.onChanged == null), isTrue);
    expect(
      tester
          .widgetList<TextField>(
            find.ancestor(
              of: find.byType(EditableText),
              matching: find.byType(TextField),
            ),
          )
          .every((field) => field.enabled == false),
      isTrue,
    );
  });

  for (final locale in const ['zh', 'en', 'ja']) {
    for (final (size, textScale) in const [
      (Size(320, 568), 1.0),
      (Size(320, 568), 3.0),
      (Size(600, 960), 3.0),
      (Size(840, 420), 1.0),
      (Size(1180, 800), 3.0),
      (Size(1600, 900), 1.0),
    ]) {
      final scenario =
          '$locale ${size.width.toInt()}x${size.height.toInt()} ${textScale}x';
      testWidgets('$scenario 下警告完整，勾选与两个按钮都点得到', (tester) async {
        await pumpSection(
          tester,
          size: size,
          textScale: textScale,
          locale: Locale(locale),
        );
        await tapSwitch(tester);
        expect(tester.takeException(), isNull, reason: scenario);

        final l10n = lookupAppLocalizations(Locale(locale));
        for (final target in [
          option,
          find.text(l10n.common_cancel),
          find.text(l10n.settings_autoContinueConfirmAction),
        ]) {
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          expect(target.hitTestable(), findsOneWidget, reason: scenario);
        }
        await tester.tap(find.text(l10n.settings_autoContinueConfirmAction));
        await tester.pumpAndSettle();
        expect(storage.values[_allowedKey], isTrue, reason: scenario);
        expect(tester.takeException(), isNull, reason: scenario);
      });
    }
  }
}

class _Storage extends MemoryLocalStorage {
  final unwritableKeys = <String>{};

  @override
  Future<void> setSetting<T>(String key, T value) async {
    if (unwritableKeys.contains(key)) throw StateError('disk full');
    await super.setSetting(key, value);
  }
}
