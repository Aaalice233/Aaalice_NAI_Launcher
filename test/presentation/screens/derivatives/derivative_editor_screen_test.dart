import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';
import 'package:nai_launcher/core/watermark/watermark_logo_service.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_canvas.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_filmstrip.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_panel.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_screen.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_state.dart';

import '../../../helpers/derivative_editor_fixture.dart';
import '../../../helpers/derivative_editor_harness.dart';
import '../../../helpers/labeled_rows_expectations.dart';
import '../../../helpers/reachability_expectations.dart';

void main() {
  final l10n = DerivativeEditorHarness.l10n;
  const region = MosaicRegion(
    id: 'region',
    left: .25,
    top: .25,
    width: .5,
    height: .5,
    shape: MosaicShape.roundedRectangle,
  );

  // 逐段跳转而不是拖动：拖动起点落在多行输入框上时列表不会跟着滚
  Future<void> scrollPanelTo(WidgetTester tester, Finder target) async {
    await scrollUntilBuilt(
      tester,
      target,
      DerivativeEditorHarness.panelScrollable,
    );
    await revealOnScreen(tester, target);
  }

  /// 打开水印页并换一张还没设为默认的 Logo。
  Future<DerivativeEditorHarness> openWithPickedLogo(
    WidgetTester tester, {
    int images = 1,
  }) async {
    final harness = DerivativeEditorHarness(logoService: _PickedLogo());
    await harness.open(
      tester,
      images: images,
      tool: DerivativeEditorTool.watermark,
      state: derivativeEditorState(
        images: images,
        addsWatermark: true,
        watermark: const WatermarkSettings(
          logoStyle: WatermarkLogoStyle(enabled: true),
        ),
      ),
    );
    DerivativeEditorHarness.sessionOf(
      tester,
    ).selectLayer(WatermarkEditableLayer.logo);
    await tester.pump();
    await scrollPanelTo(tester, find.text(l10n.watermark_chooseLogo));
    await tester.tap(find.text(l10n.watermark_chooseLogo));
    await DerivativeEditorHarness.settle(tester);
    return harness;
  }

  group('layout', () {
    for (final width in [320.0, 600.0, 840.0, 1180.0, 1600.0]) {
      for (final scale in [1.0, 3.0]) {
        testWidgets('both tools stay usable at $width with ${scale}x text', (
          tester,
        ) async {
          final harness = DerivativeEditorHarness();
          await harness.open(
            tester,
            size: Size(width, 900),
            textScale: scale,
            state: derivativeEditorState(
              images: 2,
              addsWatermark: true,
              regions: const [region],
              selectedRegionId: 'region',
            ),
            images: 2,
          );
          expect(find.byType(DerivativeEditorCanvas), findsOneWidget);
          expect(find.byType(DerivativeEditorFilmstrip), findsOneWidget);
          expect(
            DerivativeEditorHarness.saveButton.hitTestable(),
            findsOneWidget,
          );
          for (final label in [
            l10n.mosaic_fullImage,
            l10n.derivative_applyRegionsToAll,
            l10n.mosaic_duplicate,
            l10n.mosaic_invertMask,
            l10n.derivative_preserveMetadata,
            l10n.mosaic_keyboardHint,
          ]) {
            await scrollPanelTo(tester, find.text(label));
            expectReachable(
              tester,
              find.text(label),
              reason: label,
              minExtent: 14,
            );
          }

          await DerivativeEditorHarness.selectTool(
            tester,
            DerivativeEditorTool.watermark,
          );
          for (final label in [
            l10n.derivative_skipWatermark,
            l10n.watermark_color,
            l10n.watermark_autoPlacement,
            l10n.watermark_zOrder,
            l10n.derivative_preserveMetadata,
            l10n.watermark_dragHint,
          ]) {
            await scrollPanelTo(tester, find.text(label));
            expectReachable(
              tester,
              find.text(label),
              reason: label,
              minExtent: 14,
            );
          }
          expect(tester.takeException(), isNull);
        });
      }
    }

    for (final inset in [0.0, 200.0]) {
      testWidgets('short landscape with keyboard inset $inset keeps actions', (
        tester,
      ) async {
        await DerivativeEditorHarness().open(
          tester,
          size: const Size(760, 420),
          keyboardInset: inset,
        );
        expect(find.byType(DerivativeEditorCanvas), findsOneWidget);
        expect(
          DerivativeEditorHarness.saveButton.hitTestable(),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('resizing across the breakpoint keeps text and focus', (
      tester,
    ) async {
      final harness = DerivativeEditorHarness();
      await harness.open(
        tester,
        state: derivativeEditorState(addsWatermark: true),
        tool: DerivativeEditorTool.watermark,
      );
      await tester.enterText(find.byType(TextField), 'Rabia');
      await tester.pump();
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText),
      );
      expect(editable.widget.focusNode.hasFocus, isTrue);

      tester.view.physicalSize = const Size(700, 900);
      await tester.pumpAndSettle();

      expect(
        tester.state<EditableTextState>(find.byType(EditableText)),
        same(editable),
      );
      expect(editable.widget.focusNode.hasFocus, isTrue);
      expect(find.text('Rabia'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  for (final locale in const ['en', 'ja']) {
    for (final width in [320.0, 1180.0]) {
      for (final scale in labeledRowTextScales) {
        final scenario = '$locale ${width.toInt()} ${scale}x';
        testWidgets('$scenario sliders keep labels whole and reachable', (
          tester,
        ) async {
          final strings = lookupAppLocalizations(Locale(locale));
          await DerivativeEditorHarness().open(
            tester,
            size: Size(width, 900),
            textScale: scale,
            locale: Locale(locale),
            state: derivativeEditorState(
              addsWatermark: true,
              regions: const [region],
              selectedRegionId: 'region',
            ),
          );
          Future<void> expectSliders(List<String> labels) async {
            for (final label in labels) {
              await scrollPanelTo(tester, labeledRowText(label));
              await expectLabeledSliderRows(
                tester,
                labels: [label],
                labelsSingleLine: locale != 'en',
                reason: scenario,
              );
            }
          }

          await expectSliders([
            strings.mosaic_positionX,
            strings.mosaic_height,
            strings.mosaic_opacity,
            strings.mosaic_cornerRadius,
          ]);
          await DerivativeEditorHarness.selectTool(
            tester,
            DerivativeEditorTool.watermark,
            strings: strings,
          );
          await expectSliders([
            strings.watermark_opacity,
            strings.watermark_letterSpacing,
            strings.watermark_stroke,
            strings.watermark_shadow,
            strings.watermark_size,
            strings.watermark_margin,
          ]);
          expect(tester.takeException(), isNull, reason: scenario);
        });
      }
    }
  }

  testWidgets('one copy carries the redaction and the watermark together', (
    tester,
  ) async {
    final harness = DerivativeEditorHarness();
    await harness.open(tester);
    expect(find.text(l10n.derivative_sharedStyleHint), findsNothing);
    await tester.dragFrom(
      tester.getCenter(find.byType(DerivativeEditorCanvas)),
      const Offset(120, 90),
    );
    await tester.pump();
    await DerivativeEditorHarness.selectTool(
      tester,
      DerivativeEditorTool.watermark,
    );
    expect(find.text(l10n.watermark_content), findsNothing);
    await tester.tap(find.text(l10n.derivative_addWatermark));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Rabia');
    await tester.pump();

    await tester.tap(DerivativeEditorHarness.saveButton);
    await DerivativeEditorHarness.settle(tester);

    final request = harness.requests.single;
    expect(request.mosaic?.regions, hasLength(1));
    expect(request.watermark?.settings.textStyle.text, 'Rabia');
    expect(request.preserveMetadata, isFalse);
    expect(harness.saver.writes.single, endsWith('_redacted_watermarked.png'));
    final (_, original, kinds) = harness.saver.registrations.single;
    expect(original, 'originals/source_0.png');
    expect(kinds, DerivativeKind.values.toSet());
    expect(find.text(l10n.derivative_saved), findsOneWidget);
  });

  testWidgets('saving explains what is missing instead of failing', (
    tester,
  ) async {
    final harness = DerivativeEditorHarness();
    await harness.open(
      tester,
      state: derivativeEditorState(
        watermark: const WatermarkSettings(
          textStyle: WatermarkTextStyle(text: ' '),
        ),
      ),
    );
    Future<void> expectBlocked(String message) async {
      await tester.tap(DerivativeEditorHarness.saveButton);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(message), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    }

    await expectBlocked(l10n.derivative_nothingToSave);
    final session = DerivativeEditorHarness.sessionOf(tester)
      ..setAddsWatermark(true);
    await expectBlocked(l10n.watermark_noLayer);
    session.editWatermark(
      (settings) =>
          settings.copyWith(logoStyle: const WatermarkLogoStyle(enabled: true)),
    );
    await expectBlocked(l10n.watermark_logoMissing);
    expect(harness.requests, isEmpty);
  });

  testWidgets('an unfinished watermark never blocks the redaction', (
    tester,
  ) async {
    final harness = DerivativeEditorHarness();
    await harness.open(
      tester,
      state: derivativeEditorState(
        addsWatermark: true,
        watermark: const WatermarkSettings(
          logoStyle: WatermarkLogoStyle(enabled: true),
        ),
        regions: const [region],
      ),
    );
    await tester.tap(DerivativeEditorHarness.saveButton);
    await tester.pumpAndSettle();
    expect(find.text(l10n.watermark_logoMissing), findsOneWidget);
    await tester.tap(find.text(l10n.common_cancel));
    await tester.pumpAndSettle();
    expect(harness.requests, isEmpty);
    final session = DerivativeEditorHarness.sessionOf(tester);
    expect(session.state.addsWatermark, isTrue);

    await tester.tap(DerivativeEditorHarness.saveButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.derivative_saveRedactionOnly));
    await DerivativeEditorHarness.settle(tester);
    final request = harness.requests.single;
    expect(request.mosaic?.regions, hasLength(1));
    expect(request.watermark, isNull);
    expect(find.text(l10n.derivative_saved), findsOneWidget);
  });

  testWidgets('unreadable sources offer another image', (tester) async {
    final harness = DerivativeEditorHarness();
    var picks = 0;
    await harness.open(
      tester,
      sources: [_unreadable],
      onChooseSource: () async {
        picks++;
        return DerivativeEditorHarness.source(7);
      },
    );
    expect(find.text(l10n.derivative_sourceLoadFailed), findsOneWidget);
    expect(
      tester.widget<FilledButton>(DerivativeEditorHarness.saveButton).enabled,
      isFalse,
    );

    await tester.tap(find.text(l10n.derivative_chooseOriginal));
    await DerivativeEditorHarness.settle(tester);
    expect(picks, 1);
    expect(find.byType(DerivativeEditorCanvas), findsOneWidget);
    expect(
      tester.widget<FilledButton>(DerivativeEditorHarness.saveButton).enabled,
      isTrue,
    );
  });

  group('batch', () {
    testWidgets('edits each image and hands every task over', (tester) async {
      final harness = DerivativeEditorHarness();
      await harness.open(
        tester,
        images: 3,
        state: derivativeEditorState(
          images: 3,
          addsWatermark: true,
          regions: const [region],
        ),
      );
      expect(find.textContaining('source_0.png'), findsOneWidget);
      expect(find.text(l10n.derivative_saveCopies(3)), findsOneWidget);

      final strip = find.byType(DerivativeEditorFilmstrip);
      final items = find.descendant(of: strip, matching: find.byType(InkWell));
      expect(items, findsNWidgets(3));
      await tester.tap(items.at(1));
      await DerivativeEditorHarness.settle(tester);
      expect(find.textContaining('source_1.png'), findsOneWidget);
      final session = DerivativeEditorHarness.sessionOf(tester);
      expect(session.state.imageIndex, 1);
      session.setSkipsWatermark(true);
      await tester.pump();
      expect(find.text(l10n.derivative_saveCopies(2)), findsOneWidget);

      await tester.tap(DerivativeEditorHarness.saveButton);
      await tester.pumpAndSettle();
      expect(find.text(l10n.derivative_unredactedTitle(2)), findsOneWidget);
      expect(
        find.text(
          '${l10n.derivative_unredactedWatermarked(1)}\n'
          '${l10n.derivative_unredactedSkipped(1)}',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text(l10n.common_cancel));
      await tester.pumpAndSettle();
      expect(harness.submitted, isEmpty);
      expect(find.byType(DerivativeEditorScreen), findsOneWidget);

      await tester.tap(DerivativeEditorHarness.saveButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.derivative_saveAnyway));
      await tester.pumpAndSettle();

      expect(find.byType(DerivativeEditorScreen), findsNothing);
      final tasks = harness.submitted.single;
      expect(
        [for (final task in tasks) task.source.fileName],
        ['source_0.png', 'source_2.png'],
      );
      expect(tasks.first.mosaic?.regions, hasLength(1));
      expect(tasks.first.watermark, isNotNull);
      expect(tasks.last.mosaic, isNull);
      expect(tasks.last.watermark, isNotNull);
      expect(harness.requests, isEmpty);
    });

    testWidgets('each copy covers what its own image shows', (tester) async {
      final harness = DerivativeEditorHarness();
      await harness.open(
        tester,
        images: 2,
        state: derivativeEditorState(images: 2, regions: const [region]),
      );
      final session = DerivativeEditorHarness.sessionOf(tester)..showImage(1);
      await DerivativeEditorHarness.settle(tester);
      await scrollPanelTo(tester, find.text(l10n.mosaic_invertMask));
      await tester.tap(find.text(l10n.mosaic_invertMask));
      await tester.pump();
      session.addDrawnRegion(const Rect.fromLTWH(0.1, 0.1, 0.4, 0.4));
      await tester.pump();

      await tester.tap(DerivativeEditorHarness.saveButton);
      await tester.pumpAndSettle();
      expect(
        [
          for (final task in harness.submitted.single)
            task.mosaic!.settings.invertMask,
        ],
        [false, true],
      );
      expect(
        _storedMosaic(harness).invertMask,
        isFalse,
        reason: '保存时停在哪张不该决定以后的默认值',
      );
    });

    testWidgets('the image strip counts only regions that take effect', (
      tester,
    ) async {
      await DerivativeEditorHarness().open(
        tester,
        images: 2,
        state: derivativeEditorState(
          images: 2,
          regions: const [region],
          selectedRegionId: 'region',
        ),
      );
      final count = find.descendant(
        of: find.byType(DerivativeEditorFilmstrip),
        matching: find.text('1'),
      );
      expect(count, findsOneWidget);
      final session = DerivativeEditorHarness.sessionOf(tester);
      session.updateRegion(
        session.state.selectedRegion!.copyWith(enabled: false),
      );
      await tester.pump();
      expect(count, findsNothing);
    });

    testWidgets('regions spread to every image only once there are some', (
      tester,
    ) async {
      final harness = DerivativeEditorHarness();
      await harness.open(tester, images: 2);
      final apply = find.widgetWithText(
        OutlinedButton,
        l10n.derivative_applyRegionsToAll,
      );
      await scrollPanelTo(tester, apply);
      expect(tester.widget<OutlinedButton>(apply).enabled, isFalse);

      DerivativeEditorHarness.sessionOf(tester).addCenteredRegion();
      await tester.pump();
      expect(tester.widget<OutlinedButton>(apply).enabled, isTrue);
    });

    testWidgets('both tools say that styles are shared', (tester) async {
      await DerivativeEditorHarness().open(tester, images: 2);
      for (final tool in DerivativeEditorTool.values) {
        await DerivativeEditorHarness.selectTool(tester, tool);
        await scrollPanelTo(tester, find.text(l10n.derivative_sharedStyleHint));
      }
    });

    testWidgets('a skipped image is not waiting for an analysis', (
      tester,
    ) async {
      await DerivativeEditorHarness().open(
        tester,
        images: 2,
        tool: DerivativeEditorTool.watermark,
        state: derivativeEditorState(
          images: 2,
          addsWatermark: true,
          watermark: const WatermarkSettings(autoPlacement: true),
        ),
      );
      DerivativeEditorHarness.sessionOf(tester).setSkipsWatermark(true);
      await tester.pump();
      await scrollPanelTo(tester, find.text(l10n.watermark_autoPlacement));
      expect(find.text(l10n.watermark_autoAnalyzing), findsNothing);
    });

    for (final slow in [false, true]) {
      testWidgets('another image ${slow ? 'read slowly ' : ''}never brings the '
          'keyboard back', (tester) async {
        final reading = Completer<void>();
        if (!slow) reading.complete();
        final harness = DerivativeEditorHarness();
        await harness.open(
          tester,
          sources: [
            DerivativeEditorHarness.source(0),
            DerivativeEditorHarness.sourceReading(() async {
              await reading.future;
              return derivativeSourcePng();
            }),
          ],
          tool: DerivativeEditorTool.watermark,
          state: derivativeEditorState(images: 2, addsWatermark: true),
        );
        final canvas = find.byType(DerivativeEditorCanvas);
        await tester.enterText(find.byType(TextField), 'Rabia');
        await tester.tap(canvas);
        await tester.pumpAndSettle();
        expect(tester.testTextInput.isVisible, isFalse);

        DerivativeEditorHarness.sessionOf(tester).showImage(1);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(canvas, slow ? findsNothing : findsOneWidget);
        expect(tester.testTextInput.isVisible, isFalse);

        if (slow) reading.complete();
        await DerivativeEditorHarness.settle(tester);
        expect(tester.testTextInput.isVisible, isFalse);
        expect(
          tester
              .widget<DerivativeEditorCanvas>(canvas)
              .focusNode
              .hasPrimaryFocus,
          isTrue,
          reason: '方向键与翻页键还要能用',
        );
      });
    }

    testWidgets('the image strip keeps its place while the keyboard is up', (
      tester,
    ) async {
      final harness = DerivativeEditorHarness();
      await harness.open(tester, images: 20, size: const Size(400, 760));
      DerivativeEditorHarness.sessionOf(tester).showImage(15);
      await DerivativeEditorHarness.settle(tester);
      final strip = find.byType(DerivativeEditorFilmstrip);
      ScrollPosition position() => tester
          .state<ScrollableState>(
            find.descendant(
              of: find.byType(DerivativeEditorFilmstrip, skipOffstage: false),
              matching: find.byType(Scrollable, skipOffstage: false),
            ),
          )
          .position;
      final offset = position().pixels;
      expect(offset, greaterThan(0));

      // 键盘弹出时，外层把编辑器压矮
      tester.view
        ..physicalSize = const Size(400, 340)
        ..viewInsets = const FakeViewPadding(bottom: 1);
      await tester.pumpAndSettle();
      expect(strip, findsNothing);
      tester.view
        ..physicalSize = const Size(400, 760)
        ..viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(strip, findsOneWidget);
      expect(position().pixels, offset);
    });

    testWidgets('a logo picked for this batch counts as an edit', (
      tester,
    ) async {
      final harness = await openWithPickedLogo(tester, images: 2);
      expect(DerivativeEditorHarness.sessionOf(tester).canUndo, isFalse);

      final close = find.widgetWithIcon(IconButton, Icons.close);
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.text(l10n.editor_confirmExitTitle), findsOneWidget);
      await tester.tap(find.text(l10n.common_cancel));
      await tester.pumpAndSettle();

      await tester.tap(find.text(l10n.derivative_saveDefaults));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(harness.closed, isTrue, reason: '已设为默认的 Logo 不再是未保存的修改');
    });

    testWidgets('leaving with edits asks first', (tester) async {
      final harness = DerivativeEditorHarness();
      final close = find.widgetWithIcon(IconButton, Icons.close);
      final asks = find.text(l10n.editor_confirmExitTitle);
      await harness.open(tester, images: 2);
      DerivativeEditorHarness.sessionOf(tester).setSkipsWatermark(true);
      await tester.pump();

      for (final leave in [
        () => tester.tap(close),
        tester.binding.handlePopRoute,
      ]) {
        await leave();
        await tester.pumpAndSettle();
        expect(asks, findsOneWidget);
        await tester.tap(find.text(l10n.common_cancel));
        await tester.pumpAndSettle();
        expect(find.byType(DerivativeEditorScreen), findsOneWidget);
      }

      await tester.tap(close);
      await tester.pumpAndSettle();
      await tester.tap(find.text(l10n.editor_exit));
      await tester.pumpAndSettle();
      expect(harness.closed, isTrue);
      expect(harness.submitted, isEmpty);
    });

    testWidgets('leaving asks nothing without edits to several images', (
      tester,
    ) async {
      for (final (images, edits) in [(2, false), (1, true)]) {
        final harness = DerivativeEditorHarness();
        await harness.open(tester, images: images);
        if (edits) {
          DerivativeEditorHarness.sessionOf(tester).setSkipsWatermark(true);
          await tester.pump();
        }
        await tester.tap(find.widgetWithIcon(IconButton, Icons.close));
        await tester.pumpAndSettle();
        expect(harness.closed, isTrue, reason: '$images images');
      }
    });

    testWidgets('redacting every image needs no extra confirmation', (
      tester,
    ) async {
      final harness = DerivativeEditorHarness();
      await harness.open(
        tester,
        images: 2,
        state: derivativeEditorState(images: 2, regions: const [region]),
      );
      await scrollPanelTo(tester, find.text(l10n.derivative_applyRegionsToAll));
      await tester.tap(find.text(l10n.derivative_applyRegionsToAll));
      await tester.pump();
      await tester.tap(DerivativeEditorHarness.saveButton);
      await tester.pumpAndSettle();

      expect(harness.submitted.single, hasLength(2));
      expect(harness.closed, isTrue);
    });
  });

  group('defaults', () {
    testWidgets('editing the defaults stores both styles', (tester) async {
      final harness = DerivativeEditorHarness();
      await harness.open(
        tester,
        defaultsOnly: true,
        state: derivativeEditorState(
          addsWatermark: true,
          regions: const [region],
        ),
      );
      expect(find.text(l10n.derivative_defaultsTitle), findsOneWidget);
      expect(DerivativeEditorHarness.saveButton, findsNothing);
      final session = DerivativeEditorHarness.sessionOf(tester);
      session.editMosaic((settings) => settings.copyWith(opacity: 0.5));
      session.editWatermark(
        (settings) => settings.copyWith(autoPlacement: true),
      );
      session.setPreservesMetadata(true);
      await tester.pump();

      await tester.tap(find.text(l10n.derivative_saveDefaults));
      await tester.pumpAndSettle();

      final mosaic = _storedMosaic(harness);
      final watermark = _storedWatermark(harness);
      expect(mosaic.opacity, 0.5);
      expect(mosaic.preserveMetadata, isTrue);
      expect(watermark.autoPlacement, isTrue);
      expect(watermark.preserveMetadata, isTrue);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('while editing an image only the current style is stored', (
      tester,
    ) async {
      final harness = DerivativeEditorHarness();
      await harness.open(tester, state: derivativeEditorState());
      final session = DerivativeEditorHarness.sessionOf(tester);
      session.editMosaic((settings) => settings.copyWith(opacity: 0.5));
      session.editWatermark(
        (settings) => settings.copyWith(autoPlacement: true),
      );
      await tester.pump();

      await tester.tap(find.text(l10n.derivative_saveDefaults));
      await tester.pumpAndSettle();

      expect(_storedMosaic(harness).opacity, 0.5);
      expect(_storedWatermark(harness).autoPlacement, isFalse);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });

    testWidgets('closing the editor mid-write still stores everything', (
      tester,
    ) async {
      final harness = await openWithPickedLogo(tester);
      final session = DerivativeEditorHarness.sessionOf(tester);
      session.editWatermark(
        (settings) => settings.copyWith(autoPlacement: true),
      );
      session.setPreservesMetadata(true);
      await tester.pump();

      final writing = harness.storage.writeGate = Completer<void>();
      await tester.tap(find.text(l10n.derivative_saveDefaults));
      await tester.pump();
      await tester.tap(find.widgetWithIcon(IconButton, Icons.close));
      await tester.pumpAndSettle();
      expect(harness.closed, isTrue);
      writing.complete();
      await tester.pumpAndSettle();

      expect(_storedWatermark(harness).autoPlacement, isTrue);
      expect(_storedWatermark(harness).preserveMetadata, isTrue);
      expect(
        harness.storage.values[StorageKeys.watermarkLogoPathV1],
        'picked.png',
      );
      expect((harness.logoService as _PickedLogo).deleted, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('orientation layouts preview the ratio being edited', (
      tester,
    ) async {
      await DerivativeEditorHarness().open(
        tester,
        defaultsOnly: true,
        tool: DerivativeEditorTool.watermark,
        state: derivativeEditorState(
          addsWatermark: true,
          watermark: const WatermarkSettings(
            rememberLayoutsByOrientation: true,
          ),
        ),
      );
      double aspect() => tester
          .widget<DerivativeEditorCanvas>(find.byType(DerivativeEditorCanvas))
          .aspectRatio;
      expect(aspect(), 16 / 9);
      expect(find.text(l10n.watermark_ratioOriginal), findsNothing);

      await scrollPanelTo(tester, find.text(l10n.watermark_ratioPortrait));
      await tester.tap(find.text(l10n.watermark_ratioPortrait));
      await tester.pumpAndSettle();
      expect(aspect(), 9 / 16);

      final session = DerivativeEditorHarness.sessionOf(tester);
      final panel = tester.widget<DerivativeEditorPanel>(
        find.byType(DerivativeEditorPanel),
      );
      session.editPlacement(
        panel.layoutKind,
        (placement) => placement.copyWith(sizeRatio: 0.2),
      );
      final settings = session.state.watermark;
      expect(settings.portraitLayout.textPlacement.sizeRatio, 0.2);
      expect(settings.landscapeLayout.textPlacement.sizeRatio, 0.1);
    });
  });
}

final _unreadable = DerivativeEditorHarness.sourceReading(
  () async => throw StateError('gone'),
);

/// 选什么都给出同一张 Logo。
class _PickedLogo extends WatermarkLogoService {
  final deleted = <String>[];

  @override
  Future<String?> pickAndImport({String? dialogTitle}) async => 'picked.png';

  @override
  Future<Uint8List> readValidated(String path) async => derivativeSourcePng();

  @override
  Future<void> deleteManaged(String path) async => deleted.add(path);
}

MosaicSettings _storedMosaic(DerivativeEditorHarness harness) =>
    MosaicSettings.decode(
      harness.storage.getSetting<String>(StorageKeys.mosaicConfigV1),
    ).settings;

WatermarkSettings _storedWatermark(DerivativeEditorHarness harness) =>
    WatermarkSettings.decode(
      harness.storage.getSetting<String>(StorageKeys.watermarkConfigV1),
    ).settings;
