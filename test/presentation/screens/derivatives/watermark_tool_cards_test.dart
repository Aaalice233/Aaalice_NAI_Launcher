import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/watermark/watermark_scene.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_session.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_state.dart';
import 'package:nai_launcher/presentation/screens/derivatives/watermark_tool_cards.dart';

import '../../../helpers/adaptive_panel_expectations.dart';
import '../../../helpers/derivative_editor_fixture.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  Future<DerivativeEditorSession> pumpCards(
    WidgetTester tester, {
    WatermarkSettings watermark = const WatermarkSettings(),
    WatermarkEditableLayer layer = WatermarkEditableLayer.text,
    Size size = const Size(420, 900),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final session = DerivativeEditorSession(
      derivativeEditorState(watermark: watermark, addsWatermark: true),
      tool: DerivativeEditorTool.watermark,
    )..selectLayer(layer);
    addTearDown(session.dispose);
    await tester.pumpWidget(
      DerivativeSessionHost(
        session: session,
        textScale: textScale,
        builder: (context) => ListView(
          children: [
            WatermarkLayerCard(
              session: session,
              logoAvailable: false,
              onChooseLogo: () {},
            ),
            WatermarkPlacementCard(
              session: session,
              layoutKind: WatermarkLayoutKind.universal,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  Future<void> reveal(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the colour form fits a small phone with the keyboard open', (
    tester,
  ) async {
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
    final session = await pumpCards(
      tester,
      size: const Size(320, 568),
      textScale: 3,
    );
    await reveal(tester, l10n.watermark_color);
    await tester.tap(find.text(l10n.watermark_color));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 160);
    await tester.pumpAndSettle();

    final form = find.byKey(const ValueKey('derivative-color-form'));
    expect(form, findsOneWidget);
    expectPanelHeaderScrollsWithContent(tester);
    await tester.scrollUntilVisible(
      find.text(l10n.common_confirm),
      200,
      scrollable: find.descendant(
        of: form,
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        ),
      ),
    );
    expect(find.text(l10n.common_cancel), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(session.canUndo, isFalse);
  });

  testWidgets('the font list names every family it previews', (tester) async {
    await pumpCards(tester);
    await reveal(tester, l10n.watermark_font);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('LXGW ZhenKai GB'), findsWidgets);
    for (final family in ['Ma Shan Zheng', 'Great Vibes', 'Allura']) {
      expect(find.text(family), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('sliders speak their name and the displayed percentage', (
    tester,
  ) async {
    await pumpCards(tester);
    await reveal(tester, l10n.watermark_opacity);
    // 名称与读数只落在滑块自身节点；外包 Semantics 会多出一个读数不同的容器节点
    final named = find.semantics.byPredicate(
      (node) => node.label == l10n.watermark_opacity && node.value.isNotEmpty,
    );
    expect(named, findsOne);
    final node = named.evaluate().single;
    expect(node.flagsCollection.isSlider, isTrue);
    expect(node.value, '82%');
    expect(find.text('82%'), findsOneWidget);
  });

  testWidgets('auto placement covers both layers and keeps the anchor', (
    tester,
  ) async {
    final session = await pumpCards(tester, layer: WatermarkEditableLayer.logo);
    await reveal(tester, l10n.watermark_autoPlacement);
    await tester.tap(find.text(l10n.watermark_autoPlacement));
    await tester.pump();
    final watermark = session.state.watermark;
    expect(watermark.autoPlacement, isTrue);
    expect(
      watermark.universalLayout.textPlacement.anchor,
      WatermarkAnchor.bottomRight,
    );
  });

  testWidgets('auto grayscale takes over the text colour', (tester) async {
    final session = await pumpCards(tester);
    expect(find.text(l10n.watermark_toneContrast), findsNothing);
    await reveal(tester, l10n.watermark_autoTone);
    await tester.tap(find.text(l10n.watermark_autoTone));
    await tester.pump();
    final watermark = session.state.watermark;
    expect(watermark.textStyle.autoTone, isTrue);
    expect(watermark.logoStyle.autoTone, isFalse);

    await reveal(tester, l10n.watermark_color);
    final colorTile = tester.widget<ListTile>(
      find.ancestor(
        of: find.text(l10n.watermark_color),
        matching: find.byType(ListTile),
      ),
    );
    expect(colorTile.enabled, isFalse);
    expect(find.text(l10n.watermark_colorFromAutoTone), findsOneWidget);
    await reveal(tester, l10n.watermark_toneContrast);
    expect(find.text('70%'), findsOneWidget);
  });

  testWidgets('the logo has its own auto grayscale', (tester) async {
    final session = await pumpCards(tester, layer: WatermarkEditableLayer.logo);
    await reveal(tester, l10n.watermark_autoTone);
    await tester.tap(find.text(l10n.watermark_autoTone));
    await tester.pump();
    expect(session.state.watermark.logoStyle.autoTone, isTrue);
    expect(session.state.watermark.textStyle.autoTone, isFalse);
  });
}
