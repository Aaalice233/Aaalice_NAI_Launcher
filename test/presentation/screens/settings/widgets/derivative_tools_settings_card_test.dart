import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_screen.dart';
import 'package:nai_launcher/presentation/screens/settings/widgets/derivative_tools_settings_card.dart';

import '../../../../helpers/memory_local_storage.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  late MemoryLocalStorage storage;

  setUp(() => storage = MemoryLocalStorage());

  Future<void> pumpCard(
    WidgetTester tester, {
    Size size = const Size(900, 1200),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWithValue(storage)],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: DerivativeToolsSettingsCard()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  SwitchListTile toggle(WidgetTester tester, String title) =>
      tester.widget(find.widgetWithText(SwitchListTile, title));
  ListTile entry(WidgetTester tester, String title) =>
      tester.widget(find.widgetWithText(ListTile, title));
  Future<void> flip(WidgetTester tester, String title) async {
    final tile = find.widgetWithText(SwitchListTile, title);
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  WatermarkSettings savedWatermark() => WatermarkSettings.decode(
    storage.values[StorageKeys.watermarkConfigV1]! as String,
  ).settings;
  MosaicSettings savedMosaic() => MosaicSettings.decode(
    storage.values[StorageKeys.mosaicConfigV1]! as String,
  ).settings;

  testWidgets('one switch turns both tools on, watermarks stay opt-in', (
    tester,
  ) async {
    await pumpCard(tester);
    expect(toggle(tester, l10n.settings_derivativeEnable).value, isFalse);
    expect(
      toggle(tester, l10n.settings_derivativeAddWatermark).onChanged,
      isNull,
    );
    expect(entry(tester, l10n.settings_derivativePickImages).enabled, isFalse);

    await flip(tester, l10n.settings_derivativeEnable);
    expect(savedMosaic().enabled, isTrue);
    expect(savedWatermark().enabled, isFalse);
    expect(entry(tester, l10n.settings_derivativePickImages).enabled, isTrue);

    await flip(tester, l10n.settings_derivativeAddWatermark);
    expect(savedWatermark().enabled, isTrue);
    await flip(tester, l10n.derivative_preserveMetadata);
    expect(savedWatermark().preserveMetadata, isTrue);
    expect(savedMosaic().preserveMetadata, isTrue);
    await flip(tester, l10n.settings_watermarkLayoutByOrientation);
    expect(savedWatermark().rememberLayoutsByOrientation, isTrue);
    await flip(tester, l10n.settings_mosaicRememberStyle);
    expect(savedMosaic().rememberLastStyle, isFalse);
  });

  testWidgets('an unreadable configuration is only replaced on request', (
    tester,
  ) async {
    storage.values[StorageKeys.watermarkConfigV1] = '{broken';
    storage.values[StorageKeys.mosaicConfigV1] = const MosaicSettings(
      enabled: true,
      opacity: 0.3,
    ).encode();
    await pumpCard(tester);

    expect(find.text(l10n.settings_derivativeConfigCorrupted), findsOneWidget);
    expect(toggle(tester, l10n.settings_derivativeEnable).onChanged, isNull);
    expect(storage.values[StorageKeys.watermarkConfigV1], '{broken');

    await tester.tap(find.text(l10n.common_save));
    await tester.pumpAndSettle();
    expect(find.text(l10n.settings_derivativeConfigCorrupted), findsNothing);
    expect(toggle(tester, l10n.settings_derivativeEnable).onChanged, isNotNull);
    expect(savedWatermark().enabled, isFalse);
    expect(savedMosaic().opacity, 0.3);
  });

  testWidgets('leaving while confirming still repairs both configurations', (
    tester,
  ) async {
    storage.values[StorageKeys.watermarkConfigV1] = '{broken';
    storage.values[StorageKeys.mosaicConfigV1] = '{broken';
    await pumpCard(tester);
    final writing = storage.writeGate = Completer<void>();
    await tester.tap(find.text(l10n.common_save));
    unawaited(
      Navigator.of(
        tester.element(find.byType(DerivativeToolsSettingsCard)),
      ).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const SizedBox.shrink()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DerivativeToolsSettingsCard), findsNothing);

    writing.complete();
    await tester.pumpAndSettle();
    expect(savedWatermark().enabled, isFalse);
    expect(savedMosaic().enabled, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('default styles open in the editor even while disabled', (
    tester,
  ) async {
    storage.values[StorageKeys.mosaicConfigV1] = const MosaicSettings(
      effect: MosaicEffect.blur,
    ).encode();
    await pumpCard(tester);
    expect(
      find.text('${l10n.derivative_toolMosaic} · ${l10n.mosaic_effectBlur}'),
      findsOneWidget,
    );
    final defaults = find.text(l10n.settings_derivativeEditDefaults);
    await tester.ensureVisible(defaults);
    await tester.tap(defaults);
    // 示例图由引擎真实编码，要在 FakeAsync 之外推进
    for (var round = 0; round < 6; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }

    final editor = tester.widget<DerivativeEditorScreen>(
      find.byType(DerivativeEditorScreen),
    );
    expect(editor.defaultsOnly, isTrue);
    expect(editor.initialState.addsWatermark, isTrue);
    expect(editor.initialState.regions, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  for (final (width, textScale) in [
    (320.0, 1.0),
    (320.0, 3.0),
    (600.0, 1.0),
    (840.0, 3.0),
    (1600.0, 1.0),
  ]) {
    testWidgets('every setting stays reachable at $width and ${textScale}x', (
      tester,
    ) async {
      storage.values[StorageKeys.mosaicConfigV1] = '{broken';
      await pumpCard(tester, size: Size(width, 640), textScale: textScale);
      for (final text in [
        l10n.settings_derivativeConfigCorrupted,
        l10n.settings_derivativeEnable,
        l10n.settings_derivativeAddWatermark,
        l10n.derivative_preserveMetadata,
        l10n.settings_watermarkLayoutByOrientation,
        l10n.settings_mosaicRememberStyle,
        l10n.settings_derivativePickImages,
        l10n.settings_derivativeEditDefaults,
      ]) {
        // 大字号下长说明本身就高过视口，对齐到中间再看
        await Scrollable.ensureVisible(
          tester.element(find.text(text)),
          alignment: 0.5,
        );
        await tester.pump();
        expect(find.text(text).hitTestable(), findsOneWidget, reason: text);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
