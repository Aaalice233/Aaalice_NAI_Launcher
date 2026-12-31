import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../data/models/mosaic/mosaic_settings.dart';
import '../../data/models/watermark/watermark_settings.dart';
import '../mosaic/mosaic_scene.dart';
import '../utils/image_share_sanitizer.dart';
import '../watermark/watermark_scene.dart';
import '../watermark/watermark_source_analysis.dart';
import '../watermark/watermark_tone.dart';
import 'derivative_kind.dart';
import 'derivative_metadata_transfer.dart';
import 'derivative_render.dart';
import 'derivative_source_decoder.dart';

class DerivativeMosaicLayer {
  const DerivativeMosaicLayer({required this.settings, required this.regions});

  final MosaicSettings settings;
  final List<MosaicRegion> regions;
}

class DerivativeWatermarkLayer {
  const DerivativeWatermarkLayer({required this.settings, this.logoBytes});

  final WatermarkSettings settings;
  final Uint8List? logoBytes;
}

class DerivativeRenderRequest {
  const DerivativeRenderRequest({
    required this.sourceBytes,
    required this.preserveMetadata,
    this.mosaic,
    this.watermark,
    this.sourceFileName = 'image.png',
    this.sourceKinds = const {},
  });

  final Uint8List sourceBytes;
  final bool preserveMetadata;
  final DerivativeMosaicLayer? mosaic;
  final DerivativeWatermarkLayer? watermark;
  final String sourceFileName;

  /// 来源自身就是副本时已带的处理；文件名可能被改过，不能只靠后缀判断。
  final Set<DerivativeKind> sourceKinds;
}

typedef DerivativeRenderOperation =
    Future<DerivativeRenderedCopy> Function(
      DerivativeRenderRequest request, {
      DerivativeRenderCancellationToken? cancellationToken,
    });

/// 打码与水印共用的原尺寸渲染：解码一次、按序叠加、编码一次。
class DerivativeCopyRenderer {
  const DerivativeCopyRenderer._();

  static Future<DerivativeRenderedCopy> render(
    DerivativeRenderRequest request, {
    DerivativeRenderCancellationToken? cancellationToken,
  }) async {
    final token = cancellationToken ?? DerivativeRenderCancellationToken();
    token.throwIfCancelled();
    _rejectEmptyLayers(request);
    try {
      final raster = await _rasterize(request, token);
      // 下一步要排 ComputeGate，已取消就不再占槽位
      token.throwIfCancelled();
      final sanitized =
          await ImageShareSanitizer.prepareForCopyOrDragInBackground(
            raster.png,
            fileName: 'derivative.png',
            stripMetadata: true,
          );
      token.throwIfCancelled();
      var bytes = sanitized.bytes;
      var metadataPreserved = false;
      if (request.preserveMetadata) {
        final transfer = await DerivativeMetadataTransfer.preserveInBackground(
          source: request.sourceBytes,
          targetPng: bytes,
        );
        bytes = transfer.bytes;
        metadataPreserved = transfer.preserved;
        token.throwIfCancelled();
      }
      final kinds = {
        ...DerivativeFileName.parse(request.sourceFileName).kinds,
        ...request.sourceKinds,
        if (request.mosaic != null) DerivativeKind.mosaic,
        if (request.watermark != null) DerivativeKind.watermark,
      };
      return DerivativeRenderedCopy(
        bytes: bytes,
        fileName: DerivativeFileName.forOutput(request.sourceFileName, kinds),
        kinds: kinds,
        width: raster.width,
        height: raster.height,
        metadataPreserved: metadataPreserved,
      );
    } on DerivativeRenderCancelledException {
      rethrow;
    } on DerivativeRenderException {
      rethrow;
    } on DerivativeMetadataException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DerivativeRenderException(error.message, error.cause),
        stackTrace,
      );
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DerivativeRenderException(
          'The image could not be decoded and rendered.',
          error,
        ),
        stackTrace,
      );
    }
  }

  static void _rejectEmptyLayers(DerivativeRenderRequest request) {
    final mosaic = request.mosaic;
    final watermark = request.watermark;
    if (mosaic == null && watermark == null) {
      throw const DerivativeRenderException(
        'Add a redaction region or a watermark before saving.',
      );
    }
    if (mosaic != null && !MosaicScene.covers(mosaic.regions)) {
      throw const DerivativeRenderException(
        'Add at least one enabled redaction region before saving.',
      );
    }
    if (watermark != null &&
        !watermark.settings.textStyle.enabled &&
        !watermark.settings.logoStyle.enabled) {
      throw const DerivativeRenderException(
        'Enable at least one watermark layer before saving.',
      );
    }
  }

  static Future<({Uint8List png, int width, int height})> _rasterize(
    DerivativeRenderRequest request,
    DerivativeRenderCancellationToken token,
  ) async {
    ui.Image? output;
    try {
      output = await _composite(request, token);
      token.throwIfCancelled();
      final data = await output.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw const DerivativeRenderException('PNG encoding failed.');
      }
      return (
        png: data.buffer.asUint8List(),
        width: output.width,
        height: output.height,
      );
    } finally {
      output?.dispose();
    }
  }

  static Future<ui.Image> _composite(
    DerivativeRenderRequest request,
    DerivativeRenderCancellationToken token,
  ) async {
    final mosaic = request.mosaic;
    final watermark = request.watermark;
    ui.Image? source;
    ui.Image? processed;
    ui.Image? logo;
    try {
      source = await DerivativeSourceDecoder.decodeFull(request.sourceBytes);
      token.throwIfCancelled();
      final canvasSize = ui.Size(
        source.width.toDouble(),
        source.height.toDouble(),
      );
      if (mosaic != null) {
        processed = await MosaicScene.buildProcessedImage(
          source,
          mosaic.settings,
        );
        token.throwIfCancelled();
      }
      var decision = WatermarkAutoDecision.none;
      if (watermark != null) {
        logo = await _decodeLogo(watermark);
        token.throwIfCancelled();
        decision = await _decideAutoAdjust(
          request,
          watermark,
          canvasSize: canvasSize,
          logo: logo,
        );
        token.throwIfCancelled();
      }

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)
        ..drawImage(source, ui.Offset.zero, ui.Paint());
      if (mosaic != null) {
        MosaicScene.paint(
          canvas: canvas,
          canvasSize: canvasSize,
          settings: mosaic.settings,
          regions: mosaic.regions,
          processed: processed,
        );
      }
      if (watermark != null) {
        WatermarkScene.paint(
          canvas: canvas,
          canvasSize: canvasSize,
          settings: watermark.settings,
          logo: logo,
          decision: decision,
        );
      }
      final picture = recorder.endRecording();
      try {
        return await picture.toImage(source.width, source.height);
      } finally {
        picture.dispose();
      }
    } finally {
      logo?.dispose();
      processed?.dispose();
      source?.dispose();
    }
  }

  static Future<ui.Image?> _decodeLogo(
    DerivativeWatermarkLayer watermark,
  ) async {
    if (!watermark.settings.logoStyle.enabled) return null;
    final bytes = watermark.logoBytes;
    if (bytes == null || bytes.isEmpty) {
      throw const DerivativeRenderException(
        'The selected logo is missing. Choose the logo again.',
      );
    }
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      if (codec.frameCount != 1) {
        throw const DerivativeRenderException(
          'Animated logos are not supported. Choose a static image.',
        );
      }
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  static Future<WatermarkAutoDecision> _decideAutoAdjust(
    DerivativeRenderRequest request,
    DerivativeWatermarkLayer watermark, {
    required ui.Size canvasSize,
    required ui.Image? logo,
  }) async {
    final settings = watermark.settings;
    if (!settings.usesSourceAnalysis) return WatermarkAutoDecision.none;
    final mosaic = request.mosaic;
    final analysis = await WatermarkSourceAnalysis.fromEncoded(
      request.sourceBytes,
      // 水印落在打码之上，选位与灰阶要看打码后的画面
      compose: mosaic == null
          ? null
          : (image) =>
                MosaicScene.flatten(image, mosaic.settings, mosaic.regions),
    );
    final logoBytes = watermark.logoBytes;
    final logoLuminance =
        settings.logoStyle.enabled &&
            settings.logoStyle.autoTone &&
            logoBytes != null
        ? await WatermarkLogoLuminance.fromEncoded(logoBytes)
        : null;
    return WatermarkScene.decide(
      canvasSize: canvasSize,
      settings: settings,
      analysis: analysis,
      logo: logo,
      logoLuminance: logoLuminance,
    );
  }
}
