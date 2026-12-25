import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/derivatives/derivative_render.dart';
import 'package:nai_launcher/data/models/gallery/gallery_index_admission.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_canvas.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_screen.dart';

import '../../../helpers/derivative_editor_fixture.dart';
import '../../../helpers/derivative_editor_harness.dart';
import '../../../helpers/editor_exit.dart';
import '../../../helpers/pending_derivative_copy_saver.dart';

void main() {
  final l10n = DerivativeEditorHarness.l10n;
  const fileName = 'source_0_redacted.png';
  final redacted = derivativeEditorState(
    mosaic: const MosaicSettings(effect: MosaicEffect.solid, opacity: 0.6),
    regions: const [
      MosaicRegion(
        id: 'region',
        left: .25,
        top: .25,
        width: .5,
        height: .5,
        shape: MosaicShape.roundedRectangle,
      ),
    ],
    selectedRegionId: 'region',
  );
  final editor = find.byType(DerivativeEditorScreen);

  bool rememberedStyle(DerivativeEditorHarness harness) =>
      harness.storage.getSetting<String>(StorageKeys.mosaicConfigV1) != null;

  Future<void> closeSavedDialog(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, l10n.common_close));
    await tester.pumpAndSettle();
  }

  testWidgets('saving freezes the canvas and a failure hands it back', (
    tester,
  ) async {
    final harness = DerivativeEditorHarness();
    final rendering = Completer<DerivativeRenderedCopy>();
    await harness.open(
      tester,
      state: redacted,
      render: (_) => rendering.future,
    );
    bool absorbing() => tester
        .widget<AbsorbPointer>(
          find
              .ancestor(
                of: find.byType(DerivativeEditorCanvas),
                matching: find.byType(AbsorbPointer),
              )
              .first,
        )
        .absorbing;
    final session = DerivativeEditorHarness.sessionOf(tester);
    final regions = session.state.regions;

    await tester.tap(DerivativeEditorHarness.saveButton);
    await tester.pump();
    expect(absorbing(), isTrue);
    expect(find.text(l10n.derivative_saving), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(session.state.regions, same(regions));
    expect(harness.requests.single.mosaic?.regions, same(regions));

    rendering.completeError(const DerivativeRenderException('too large'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(absorbing(), isFalse);
    expect(find.textContaining('too large'), findsOneWidget);
    expect(rememberedStyle(harness), isFalse);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('stalled follow-up steps never hold the editor once written', (
    tester,
  ) async {
    final harness = DerivativeEditorHarness();
    await harness.open(tester, state: redacted);
    final output = harness.saver.outputPathFor(fileName);

    await tester.tap(DerivativeEditorHarness.saveButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text(l10n.derivative_saved), findsOneWidget);
    expect(harness.saver.writes, [output]);
    expect(harness.saver.admissions, [
      [output],
    ]);
    expect(harness.saver.indexing.isCompleted, isFalse);
    expect(rememberedStyle(harness), isTrue);

    await closeSavedDialog(tester);
    expect(editor, findsNothing);
    expect(harness.result, output);
    expect(tester.takeException(), isNull);
  });

  testWidgets('follow-up failures still surface after the editor closed', (
    tester,
  ) async {
    final harness = DerivativeEditorHarness();
    await harness.open(tester, state: redacted);
    await tester.tap(DerivativeEditorHarness.saveButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await closeSavedDialog(tester);
    expect(editor, findsNothing);

    harness.saver.indexing.complete(GalleryIndexAdmission.failed);
    harness.saver.publishing.completeError(StateError('media store'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text(l10n.derivative_galleryIndexFailed), findsOneWidget);
    expect(find.text(l10n.derivative_systemGalleryFailed), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('remembering the style keeps the defaults set before saving', (
    tester,
  ) async {
    final harness = DerivativeEditorHarness();
    harness.storage.values[StorageKeys.mosaicConfigV1] = const MosaicSettings(
      enabled: true,
    ).encode();
    await harness.open(tester, state: redacted);
    DerivativeEditorHarness.sessionOf(tester).setPreservesMetadata(true);
    await tester.pump();
    await tester.tap(find.text(l10n.derivative_saveDefaults));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await tester.tap(DerivativeEditorHarness.saveButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final stored = MosaicSettings.decode(
      harness.storage.getSetting<String>(StorageKeys.mosaicConfigV1),
    ).settings;
    expect(stored.opacity, 0.6);
    expect(stored.enabled, isTrue);
    expect(stored.preserveMetadata, isTrue);
    await closeSavedDialog(tester);
  });

  testWidgets('remembering the style never replaces unreadable settings', (
    tester,
  ) async {
    final harness = DerivativeEditorHarness();
    harness.storage.values[StorageKeys.mosaicConfigV1] = '{broken';
    await harness.open(tester, state: redacted);
    await tester.tap(DerivativeEditorHarness.saveButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(harness.saver.writes, hasLength(1));
    expect(harness.storage.values[StorageKeys.mosaicConfigV1], '{broken');
    await closeSavedDialog(tester);
  });

  testWidgets('a style the user does not want remembered is left alone', (
    tester,
  ) async {
    final harness = DerivativeEditorHarness();
    await harness.open(tester, state: redacted);
    DerivativeEditorHarness.sessionOf(
      tester,
    ).editMosaic((settings) => settings.copyWith(rememberLastStyle: false));
    await tester.pump();
    await tester.tap(DerivativeEditorHarness.saveButton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(harness.saver.writes, hasLength(1));
    expect(rememberedStyle(harness), isFalse);
    await closeSavedDialog(tester);
  });

  for (final exit in EditorExit.values) {
    testWidgets('${exit.name} during a stalled render leaves and writes '
        'nothing', (tester) async {
      final harness = DerivativeEditorHarness();
      final rendering = Completer<DerivativeRenderedCopy>();
      await harness.open(
        tester,
        state: redacted,
        render: (_) => rendering.future,
      );
      await tester.tap(DerivativeEditorHarness.saveButton);
      await tester.pump();

      await exit.perform(tester);
      await tester.pump();
      expect(harness.closed, isTrue);
      await settleWithin(tester, const Duration(seconds: 2));
      expect(editor, findsNothing);
      expect(harness.result, isNull);

      rendering.complete(
        DerivativeEditorHarness.copyFor(harness.requests.single),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(harness.saver.writes, isEmpty);
      expect(rememberedStyle(harness), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('${exit.name} once writing started leaves and still saves', (
      tester,
    ) async {
      final harness = DerivativeEditorHarness(
        saver: PendingDerivativeCopySaver(holdWrites: true),
      );
      await harness.open(tester, state: redacted);
      final output = harness.saver.outputPathFor(fileName);
      await tester.tap(DerivativeEditorHarness.saveButton);
      await tester.pump();
      expect(harness.saver.writeRequests, [output]);

      await exit.perform(tester);
      await tester.pump();
      expect(harness.closed, isTrue);
      await settleWithin(tester, const Duration(seconds: 2));
      expect(editor, findsNothing);
      expect(harness.result, isNull);

      harness.saver.writing.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(harness.saver.writes, [output]);
      expect(harness.saver.admissions, [
        [output],
      ]);
      expect(rememberedStyle(harness), isTrue);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('${l10n.derivative_saved}\n$fileName'), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
