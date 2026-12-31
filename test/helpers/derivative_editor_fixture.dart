import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_session.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_state.dart';

Uint8List derivativeSourcePng({int width = 80, int height = 60}) =>
    Uint8List.fromList(
      img.encodePng(
        img.Image(width: width, height: height)
          ..clear(img.ColorRgb8(200, 100, 50)),
      ),
    );

/// 直接栅格化的预览图，不经过解码，可在 FakeAsync 里使用。
ui.Image derivativePreviewImage({int width = 80, int height = 60}) {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawColor(const Color(0xFFC86432), BlendMode.src);
  final picture = recorder.endRecording();
  final image = picture.toImageSync(width, height);
  picture.dispose();
  return image;
}

DerivativeEditorState derivativeEditorState({
  int images = 1,
  MosaicSettings mosaic = const MosaicSettings(effect: MosaicEffect.solid),
  WatermarkSettings watermark = const WatermarkSettings(),
  bool addsWatermark = false,
  bool preservesMetadata = false,
  List<MosaicRegion> regions = const [],
  String? selectedRegionId,
}) => DerivativeEditorState(
  mosaic: mosaic,
  watermark: watermark,
  addsWatermark: addsWatermark,
  preservesMetadata: preservesMetadata,
  images: [
    for (var index = 0; index < images; index++)
      DerivativeImageEdits(
        regions: index == 0 ? regions : const [],
        invertsMask: mosaic.invertMask,
      ),
  ],
  selectedRegionId: selectedRegionId,
);

/// 会话变化时重建的最小宿主。
class DerivativeSessionHost extends StatelessWidget {
  const DerivativeSessionHost({
    super.key,
    required this.session,
    required this.builder,
    this.locale = const Locale('en'),
    this.textScale = 1,
  });

  final DerivativeEditorSession session;
  final WidgetBuilder builder;
  final Locale locale;
  final double textScale;

  @override
  Widget build(BuildContext context) => MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: child!,
    ),
    home: Scaffold(
      body: ListenableBuilder(
        listenable: session,
        builder: (context, _) => builder(context),
      ),
    ),
  );
}
