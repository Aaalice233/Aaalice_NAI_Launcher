import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/derivatives/derivative_source_decoder.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_session.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_preview_images.dart';

import '../../../helpers/derivative_editor_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final bytes = derivativeSourcePng();
  const pixelate = MosaicSettings(pixelSizeRatio: 0.05);
  const autoWatermark = WatermarkSettings(autoPlacement: true);

  DerivativePreviewImages create({DerivativePreviewDecoder? decode}) {
    final images = DerivativePreviewImages(
      decode: decode ?? DerivativeSourceDecoder.decodePreview,
    );
    addTearDown(images.dispose);
    return images;
  }

  Future<void> settle(
    DerivativePreviewImages images,
    bool Function() ready,
  ) async {
    if (ready()) return;
    final done = Completer<void>();
    void check() {
      if (ready() && !done.isCompleted) done.complete();
    }

    images.addListener(check);
    await done.future.timeout(const Duration(seconds: 10));
    images.removeListener(check);
  }

  test('loads the preview and the processed picture', () async {
    final images = create();
    expect(images.isLoading, isTrue);

    await images.load(
      () async => bytes,
      derivativeEditorState(mosaic: pixelate),
    );
    await settle(images, () => images.processed != null);

    expect(images.bytes, bytes);
    expect((images.source!.width, images.source!.height), (80, 60));
    expect(images.processed!.width, lessThan(80));
    expect(images.isReady, isTrue);
    expect(images.analysis, isNull);
  });

  test('a late decode never replaces the image shown after it', () async {
    final first = Completer<ui.Image>();
    var calls = 0;
    final images = create(
      decode: (bytes, {requireStatic = false}) => calls++ == 0
          ? first.future
          : Future.value(derivativePreviewImage(width: 30, height: 20)),
    );
    final state = derivativeEditorState();
    final stale = images.load(() async => bytes, state);
    await pumpEventQueue();
    await images.load(() async => bytes, state);

    final late = derivativePreviewImage();
    first.complete(late);
    await stale;

    expect(images.source!.width, 30);
    expect(late.debugDisposed, isTrue);
  });

  test('unreadable sources report the failure and can be retried', () async {
    final images = create();
    var attempts = 0;
    Future<Uint8List> read() async {
      if (attempts++ == 0) throw StateError('gone');
      return bytes;
    }

    await images.load(read, derivativeEditorState());
    expect(images.loadError, isA<StateError>());
    expect(images.isReady, isFalse);

    await images.load(read, derivativeEditorState());
    expect(images.loadError, isNull);
    expect(images.isReady, isTrue);
  });

  test('style changes during processing end on the newest style', () async {
    final images = create();
    final session = DerivativeEditorSession(
      derivativeEditorState(mosaic: pixelate),
    );
    addTearDown(session.dispose);
    await images.load(() async => bytes, session.state);
    for (final ratio in [0.06, 0.1, 0.2]) {
      session.editMosaic((s) => s.copyWith(pixelSizeRatio: ratio));
      images.sync(session.state);
    }
    await settle(images, () => !images.isProcessing);

    // 60 像素短边 × 0.2 = 12 像素一格
    expect(images.processed!.width, (80 / 12).round());
  });

  test('analysis follows the redaction under the watermark', () async {
    final images = create();
    final session = DerivativeEditorSession(
      derivativeEditorState(watermark: autoWatermark, addsWatermark: true),
    );
    addTearDown(session.dispose);
    await images.load(() async => bytes, session.state);
    await settle(images, () => images.analysis != null);
    const area = ui.Rect.fromLTRB(0, 0, 1, 1);
    final before = images.analysis!.regionStats(area).meanLightness!;

    session.addFullImageRegion();
    images.sync(session.state);
    final previous = images.analysis;
    await settle(images, () => images.analysis != previous);

    expect(before, greaterThan(30));
    expect(images.analysis!.regionStats(area).meanLightness, lessThan(5));
  });

  test('analysis is skipped until the watermark needs it', () async {
    final images = create();
    final session = DerivativeEditorSession(
      derivativeEditorState(watermark: autoWatermark),
    );
    addTearDown(session.dispose);
    await images.load(() async => bytes, session.state);
    await settle(images, () => !images.isProcessing);
    expect(images.analysis, isNull);

    session.setAddsWatermark(true);
    images.sync(session.state);
    await settle(images, () => images.analysis != null);
    expect(images.analysisFailed, isFalse);
  });

  test('closing while work is pending releases every picture', () async {
    final images = DerivativePreviewImages(
      decode: DerivativeSourceDecoder.decodePreview,
    );
    await images.load(
      () async => bytes,
      derivativeEditorState(
        mosaic: pixelate,
        watermark: autoWatermark,
        addsWatermark: true,
      ),
    );
    final source = images.source!;

    images.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(source.debugDisposed, isTrue);
  });
}
