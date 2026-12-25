import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/derivatives/derivative_copy_renderer.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';
import 'package:nai_launcher/core/derivatives/derivative_render.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_usage_snapshot.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/data/services/fixed_tag/fixed_tag_usage_record_store.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';

import '../../helpers/content_hash.dart';
import '../../helpers/embedded_thumbnail_exif.dart';
import '../../helpers/exif_orientation_fixture.dart';
import '../../helpers/novelai_exif_fixture.dart';
import '../../helpers/novelai_jpeg_layout_fixture.dart';
import '../../helpers/novelai_webp_layout_fixture.dart';
import '../../helpers/stealth_png_fixture.dart';

const _full = MosaicRegion(
  id: 'full',
  left: 0,
  top: 0,
  width: 1,
  height: 1,
  shape: MosaicShape.roundedRectangle,
);
const _solid = MosaicSettings(effect: MosaicEffect.solid);
const _fullRedaction = DerivativeMosaicLayer(
  settings: _solid,
  regions: [_full],
);
const _textWatermark = DerivativeWatermarkLayer(
  settings: WatermarkSettings(textStyle: WatermarkTextStyle(text: 'Aaalice')),
);

/// 每个用例都要在三种图层组合下成立。
const _layerSets =
    <
      ({
        String name,
        DerivativeMosaicLayer? mosaic,
        DerivativeWatermarkLayer? watermark,
      })
    >[
      (name: 'redaction', mosaic: _fullRedaction, watermark: null),
      (name: 'watermark', mosaic: null, watermark: _textWatermark),
      (name: 'both', mosaic: _fullRedaction, watermark: _textWatermark),
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('redaction layer', () {
    for (final effect in [MosaicEffect.pixelate, MosaicEffect.blur]) {
      test('$effect changes the region and preserves the outside', () async {
        final original = img.Image(width: 80, height: 60);
        for (final pixel in original) {
          pixel.setRgb(
            pixel.x * 3,
            pixel.y * 4,
            (pixel.x + pixel.y).isEven ? 255 : 0,
          );
        }
        final result = await DerivativeCopyRenderer.render(
          DerivativeRenderRequest(
            sourceBytes: _encode(original),
            preserveMetadata: false,
            mosaic: DerivativeMosaicLayer(
              settings: MosaicSettings(effect: effect, cornerRadiusRatio: 0),
              regions: [
                _full.copyWith(left: 0.25, top: 0.25, width: 0.5, height: 0.5),
              ],
            ),
          ),
        );

        final output = img.decodePng(result.bytes)!;
        expect((output.width, output.height), (80, 60));
        expect(output.getPixel(0, 0).b, original.getPixel(0, 0).b);
        expect(
          _changedPixels(original, output, const (25, 20, 55, 40)),
          greaterThan(100),
        );
      });
    }

    // 透明底上的小图案处理后会散开变淡；直接叠上去会从下面透出清晰的原图
    for (final (effect, opacity, maxAlpha) in [
      (MosaicEffect.pixelate, 1.0, 40),
      (MosaicEffect.blur, 1.0, 40),
      (MosaicEffect.pixelate, 0.5, 150),
      (MosaicEffect.blur, 0.5, 150),
    ]) {
      test('$effect at $opacity hides details on transparency', () async {
        final source = img.fillRect(
          img.Image(width: 256, height: 256, numChannels: 4),
          x1: 120,
          y1: 120,
          x2: 127,
          y2: 127,
          color: img.ColorRgba8(200, 10, 10, 255),
        );
        final result = await DerivativeCopyRenderer.render(
          DerivativeRenderRequest(
            sourceBytes: _encode(source),
            preserveMetadata: false,
            mosaic: DerivativeMosaicLayer(
              settings: MosaicSettings(
                effect: effect,
                opacity: opacity,
                pixelSizeRatio: 0.1,
                blurSigmaRatio: 0.05,
              ),
              regions: [
                _full.copyWith(left: 0.25, top: 0.25, width: 0.5, height: 0.5),
              ],
            ),
          ),
        );

        final output = img.decodePng(result.bytes)!;
        expect(output.getPixel(123, 123).a, lessThan(maxAlpha));
        expect(output.getPixel(10, 10).a, 0);
      });
    }

    test('full-image redaction covers all four corners', () async {
      final source = _plainSource();
      final snapshot = Uint8List.fromList(source);
      final result = await DerivativeCopyRenderer.render(
        DerivativeRenderRequest(
          sourceBytes: source,
          sourceFileName: 'source.jpg',
          preserveMetadata: false,
          mosaic: DerivativeMosaicLayer(
            settings: _solid.copyWith(cornerRadiusRatio: 0.5),
            regions: const [_full],
          ),
        ),
      );

      final output = img.decodePng(result.bytes)!;
      expect((output.width, output.height), (80, 60));
      expect(result.fileName, 'source_redacted.png');
      expect(result.kinds, {DerivativeKind.mosaic});
      expect(source, orderedEquals(snapshot));
      for (final pixel in output) {
        expect(
          [pixel.r, pixel.g, pixel.b],
          [0, 0, 0],
          reason: 'unredacted pixel at ${pixel.x},${pixel.y}',
        );
        // The shared metadata sanitizer clears the alpha channel's stealth LSB.
        expect(pixel.a, greaterThanOrEqualTo(254));
      }
    });
  });

  group('watermark layer', () {
    test('text and transparent logo keep the original pixel size', () async {
      final source = _solidSource(160, 100, (32, 48, 64));
      final snapshot = Uint8List.fromList(source);
      final result = await DerivativeCopyRenderer.render(
        DerivativeRenderRequest(
          sourceBytes: source,
          sourceFileName: 'sample.webp',
          preserveMetadata: false,
          watermark: DerivativeWatermarkLayer(
            settings: const WatermarkSettings(
              textStyle: WatermarkTextStyle(text: 'Aaalice'),
              logoStyle: WatermarkLogoStyle(enabled: true, opacity: 0.7),
            ),
            logoBytes: await _logoPng(),
          ),
        ),
      );

      expect((result.width, result.height), (160, 100));
      expect(result.fileName, 'sample_watermarked.png');
      expect(result.kinds, {DerivativeKind.watermark});
      expect(source, orderedEquals(snapshot));
      final output = img.decodePng(result.bytes)!;
      expect((output.width, output.height), (160, 100));
      expect(
        _changedPixels(img.decodePng(source)!, output, const (0, 0, 160, 100)),
        greaterThan(20),
      );
    });

    test('auto placement is decided at full resolution', () async {
      final source = _busyBottomSource();
      final output = img.decodePng(
        (await DerivativeCopyRenderer.render(
          DerivativeRenderRequest(
            sourceBytes: _encode(source),
            preserveMetadata: false,
            watermark: _autoWatermark,
          ),
        )).bytes,
      )!;

      expect(
        _changedPixels(source, output, const (160, 0, 320, 120)),
        greaterThan(0),
      );
      expect(_changedPixels(source, output, const (0, 120, 320, 240)), 0);
    });
  });

  group('both layers', () {
    test('the watermark stays readable on top of the redaction', () async {
      final result = await DerivativeCopyRenderer.render(
        DerivativeRenderRequest(
          sourceBytes: _solidSource(160, 100, (200, 30, 30)),
          sourceFileName: 'sample.png',
          preserveMetadata: false,
          mosaic: _fullRedaction,
          watermark: _textWatermark,
        ),
      );

      final output = img.decodePng(result.bytes)!;
      var redacted = 0;
      var watermarked = 0;
      for (final pixel in output) {
        // 源图的红色一处都不能漏出来
        expect(
          pixel.r - pixel.g,
          lessThan(40),
          reason: 'source colour leaked at ${pixel.x},${pixel.y}',
        );
        if (pixel.r > 120) {
          watermarked++;
        } else if (pixel.r == 0) {
          redacted++;
        }
      }
      expect(redacted, greaterThan(8000));
      expect(watermarked, greaterThan(20));
      expect(result.fileName, 'sample_redacted_watermarked.png');
      expect(result.kinds, DerivativeKind.values.toSet());
    });

    test('auto placement judges the picture after redaction', () async {
      final source = _busyBottomSource();
      final result = await DerivativeCopyRenderer.render(
        DerivativeRenderRequest(
          sourceBytes: _encode(source),
          preserveMetadata: false,
          mosaic: DerivativeMosaicLayer(
            settings: _solid.copyWith(cornerRadiusRatio: 0),
            regions: [_full.copyWith(top: 0.5, height: 0.5)],
          ),
          watermark: _autoWatermark,
        ),
      );

      // 底部的杂乱细节被盖掉后，水印应留在用户设定的右下角
      final output = img.decodePng(result.bytes)!;
      expect(_changedPixels(source, output, const (0, 0, 320, 119)), 0);
      var visible = 0;
      for (var y = 122; y < 240; y++) {
        for (var x = 160; x < 320; x++) {
          if (output.getPixel(x, y).r > 100) visible++;
        }
      }
      expect(visible, greaterThan(20));
    });
  });

  group('file names on an existing copy', () {
    for (final (name, sourceKinds, expected) in [
      (
        'poster_redacted.png',
        <DerivativeKind>{},
        'poster_redacted_watermarked.png',
      ),
      (
        'renamed.png',
        {DerivativeKind.mosaic},
        'renamed_redacted_watermarked.png',
      ),
    ]) {
      test('$name keeps the treatment it already carries', () async {
        final result = await DerivativeCopyRenderer.render(
          DerivativeRenderRequest(
            sourceBytes: _plainSource(),
            sourceFileName: name,
            sourceKinds: sourceKinds,
            preserveMetadata: false,
            watermark: _textWatermark,
          ),
        );

        expect(result.fileName, expected);
        expect(result.kinds, DerivativeKind.values.toSet());
      });
    }
  });

  group('metadata', () {
    for (final layers in _layerSets) {
      test('${layers.name}: private metadata is stripped by default', () async {
        final source = _withText(_plainSource(), {
          'Comment': '{"prompt":"private prompt","seed":42}',
          'Software': 'NovelAI',
        });
        for (final preserve in [false, true]) {
          final result = await DerivativeCopyRenderer.render(
            DerivativeRenderRequest(
              sourceBytes: source,
              preserveMetadata: preserve,
              mosaic: layers.mosaic,
              watermark: layers.watermark,
            ),
          );

          final text = UnifiedMetadataParser.extractPngTextData(result.bytes);
          if (preserve) {
            expect(text['Comment'], contains('private prompt'));
            expect(text['Software'], 'NovelAI');
          } else {
            expect(text, isEmpty);
          }
          expect(result.metadataPreserved, preserve);
        }
      });

      test('${layers.name}: a damaged comment fails the export', () async {
        await expectLater(
          DerivativeCopyRenderer.render(
            DerivativeRenderRequest(
              sourceBytes: _withText(_plainSource(), {'Comment': '{"prompt":'}),
              preserveMetadata: true,
              mosaic: layers.mosaic,
              watermark: layers.watermark,
            ),
          ),
          throwsA(
            isA<DerivativeRenderException>().having(
              (error) => error.message,
              'message',
              startsWith(
                'The source metadata is damaged or cannot be parsed: ',
              ),
            ),
          ),
        );
      });
    }

    test('stealth-only metadata is preserved as text on request', () async {
      final result = await DerivativeCopyRenderer.render(
        DerivativeRenderRequest(
          sourceBytes: await stealthOnlyNovelAiPng('stealth prompt'),
          preserveMetadata: true,
          mosaic: _fullRedaction,
        ),
      );

      final text = UnifiedMetadataParser.extractPngTextData(result.bytes);
      expect(text['Comment'], contains('stealth prompt'));
      expect(result.metadataPreserved, isTrue);
    });

    test('envelope sources keep the generation JSON as the Comment', () async {
      final sources = {
        'jpeg exif': (
          bytes: novelAiLayoutJpeg(
            exifTiffs: [
              novelAiExif(
                userComment: asciiUserComment(
                  novelAiEnvelopeJson(prompt: 'envelope prompt', seed: 21),
                ),
              ),
            ],
          ),
          prompt: 'envelope prompt',
        ),
        'webp stealth': (
          bytes: novelAiLayoutWebp(),
          prompt: novelAiStealthPrompt,
        ),
      };

      for (final MapEntry(key: name, value: source) in sources.entries) {
        final result = await DerivativeCopyRenderer.render(
          DerivativeRenderRequest(
            sourceBytes: source.bytes,
            preserveMetadata: true,
            mosaic: _fullRedaction,
            watermark: _textWatermark,
          ),
        );

        final text = UnifiedMetadataParser.extractPngTextData(result.bytes);
        final comment = jsonDecode(text['Comment']!) as Map<String, dynamic>;
        expect(comment['prompt'], source.prompt, reason: name);
        expect(comment, isNot(contains('Comment')), reason: name);
        expect(text['Source'], novelAiV45FullSource, reason: name);
        expect(
          UnifiedMetadataParser.parseFromImage(result.bytes).metadata?.prompt,
          source.prompt,
          reason: name,
        );
      }
    });

    test('ordinary images gain no fabricated generation metadata', () async {
      final result = await DerivativeCopyRenderer.render(
        DerivativeRenderRequest(
          sourceBytes: _plainSource(),
          preserveMetadata: true,
          watermark: _textWatermark,
        ),
      );

      expect(UnifiedMetadataParser.extractPngTextData(result.bytes), isEmpty);
      expect(result.metadataPreserved, isFalse);
    });

    test('copied camera exif matches the upright output pixels', () async {
      final result = await DerivativeCopyRenderer.render(
        DerivativeRenderRequest(
          sourceBytes: orientedCameraJpeg(
            width: 60,
            height: 40,
            orientation: 6,
          ),
          preserveMetadata: true,
          mosaic: _fullRedaction,
          watermark: _textWatermark,
        ),
      );

      final output = img.decodePng(result.bytes)!;
      expect((output.width, output.height), (40, 60));
      final ifd = readImageIfd(pngExifPayload(result.bytes)!);
      expect(ifd.orientation, 1);
      expect(ifd.make, 'Aaalice Camera');
    });

    test('kept exif never carries a preview of the unredacted image', () async {
      final result = await DerivativeCopyRenderer.render(
        DerivativeRenderRequest(
          sourceBytes: withJpegExif(
            Uint8List.fromList(img.encodeJpg(img.Image(width: 60, height: 40))),
            exifWithEmbeddedImages(),
          ),
          preserveMetadata: true,
          mosaic: _fullRedaction,
        ),
      );

      expect(containsPartOf(result.bytes, thumbnailMarker), isFalse);
      expect(containsPartOf(result.bytes, makerNoteMarker), isFalse);
      final exif = pngExifPayload(result.bytes)!;
      expect(readImageIfd(exif).make, exifCameraMake);
    });

    test('copies inherit the source image fixed-tag record', () async {
      final directory = await Directory.systemTemp.createTemp(
        'derivative-fixed-tag-',
      );
      Hive.init(directory.path);
      addTearDown(() async {
        await Hive.close();
        await directory.delete(recursive: true);
      });
      final store = FixedTagUsageRecordStore();
      await store.initialize();
      final source = _plainSource();
      await store.record(
        contentHash: contentHashOf(source),
        snapshot: const FixedTagUsageSnapshot(
          entries: [
            FixedTagUsageEntry(
              fixedTagId: 'fixed-a',
              name: 'A',
              content: 'masterpiece',
              weight: 1,
              renderedContent: 'masterpiece',
              position: FixedTagPosition.prefix,
              promptType: FixedTagPromptType.positive,
              order: 0,
            ),
          ],
        ),
      );

      final result = await DerivativeCopyRenderer.render(
        DerivativeRenderRequest(
          sourceBytes: source,
          preserveMetadata: false,
          mosaic: _fullRedaction,
        ),
      );
      await store.copyForDerivative(
        sourceBytes: source,
        outputBytes: result.bytes,
      );

      final outputHash = contentHashOf(result.bytes);
      expect(outputHash, isNot(contentHashOf(source)));
      expect(store.lookup(outputHash)?.entries.single.fixedTagId, 'fixed-a');

      final truncated = result.bytes.sublist(0, result.bytes.length - 1);
      await store.copyForDerivative(
        sourceBytes: _encode(img.Image(width: 4, height: 4)),
        outputBytes: truncated,
      );
      expect(store.lookup(contentHashOf(truncated)), isNull);
    });
  });

  group('rejected requests', () {
    for (final (name, mosaic, watermark, message) in [
      ('no layer', null, null, 'Add a redaction region or a watermark'),
      (
        'disabled regions',
        DerivativeMosaicLayer(
          settings: _solid,
          regions: [_full.copyWith(enabled: false)],
        ),
        null,
        'Add at least one enabled redaction region',
      ),
      (
        'disabled regions under a watermark',
        const DerivativeMosaicLayer(settings: _solid, regions: []),
        _textWatermark,
        'Add at least one enabled redaction region',
      ),
      (
        'watermark without a visible layer',
        null,
        const DerivativeWatermarkLayer(
          settings: WatermarkSettings(
            textStyle: WatermarkTextStyle(enabled: false),
          ),
        ),
        'Enable at least one watermark layer',
      ),
      (
        'missing logo',
        null,
        const DerivativeWatermarkLayer(
          settings: WatermarkSettings(
            logoStyle: WatermarkLogoStyle(enabled: true),
          ),
        ),
        'The selected logo is missing',
      ),
    ]) {
      test(name, () async {
        await expectLater(
          DerivativeCopyRenderer.render(
            DerivativeRenderRequest(
              sourceBytes: _plainSource(),
              preserveMetadata: false,
              mosaic: mosaic,
              watermark: watermark,
            ),
          ),
          throwsA(
            isA<DerivativeRenderException>().having(
              (error) => error.message,
              'message',
              startsWith(message),
            ),
          ),
        );
      });
    }

    test('undecodable sources report one typed error', () async {
      await expectLater(
        DerivativeCopyRenderer.render(
          DerivativeRenderRequest(
            sourceBytes: Uint8List.fromList([1, 2, 3]),
            preserveMetadata: false,
            watermark: _textWatermark,
          ),
        ),
        throwsA(isA<DerivativeRenderException>()),
      );
    });

    test('animated sources are refused', () async {
      final frames = img.Image(width: 8, height: 8, numChannels: 4)
        ..addFrame(img.Image(width: 8, height: 8, numChannels: 4));
      await expectLater(
        DerivativeCopyRenderer.render(
          DerivativeRenderRequest(
            sourceBytes: Uint8List.fromList(img.encodeGif(frames)),
            preserveMetadata: false,
            watermark: _textWatermark,
          ),
        ),
        throwsA(
          isA<DerivativeRenderException>().having(
            (error) => error.message,
            'message',
            contains('static source image'),
          ),
        ),
      );
    });
  });

  group('cancellation', () {
    test('is explicit before decoding starts', () async {
      await expectLater(
        DerivativeCopyRenderer.render(
          DerivativeRenderRequest(
            sourceBytes: Uint8List.fromList([1, 2, 3]),
            preserveMetadata: false,
            watermark: _textWatermark,
          ),
          cancellationToken: DerivativeRenderCancellationToken()..cancel(),
        ),
        throwsA(isA<DerivativeRenderCancelledException>()),
      );
    });

    test('during rendering completes with a typed error', () async {
      final token = DerivativeRenderCancellationToken();
      final rendering = DerivativeCopyRenderer.render(
        DerivativeRenderRequest(
          sourceBytes: _solidSource(1200, 800, (51, 68, 85)),
          preserveMetadata: false,
          mosaic: _fullRedaction,
          watermark: _textWatermark,
        ),
        cancellationToken: token,
      );

      token.cancel();

      await expectLater(
        rendering,
        throwsA(isA<DerivativeRenderCancelledException>()),
      );
    });
  });
}

const _autoWatermark = DerivativeWatermarkLayer(
  settings: WatermarkSettings(
    autoPlacement: true,
    textStyle: WatermarkTextStyle(text: 'Aaalice', autoTone: true),
  ),
);

/// 上半平整、下半是高频棋盘格：自动选位会避开下半。
img.Image _busyBottomSource() {
  final source = img.Image(width: 320, height: 240);
  for (final pixel in source) {
    if (pixel.y < 120) {
      pixel.setRgb(40, 40, 40);
    } else {
      final value = (pixel.x ~/ 2 + pixel.y ~/ 2).isEven ? 0 : 255;
      pixel.setRgb(value, value, value);
    }
  }
  return source;
}

int _changedPixels(
  img.Image before,
  img.Image after,
  (int, int, int, int) bounds,
) {
  final (left, top, right, bottom) = bounds;
  var changed = 0;
  for (var y = top; y < bottom; y++) {
    for (var x = left; x < right; x++) {
      final a = before.getPixel(x, y);
      final b = after.getPixel(x, y);
      if (a.r != b.r || a.g != b.g || a.b != b.b) changed++;
    }
  }
  return changed;
}

Uint8List _encode(img.Image image) => Uint8List.fromList(img.encodePng(image));

Uint8List _plainSource() => _solidSource(80, 60, (210, 150, 90));

Uint8List _solidSource(int width, int height, (int, int, int) rgb) => _encode(
  img.Image(width: width, height: height, numChannels: 4)
    ..clear(img.ColorRgba8(rgb.$1, rgb.$2, rgb.$3, 255)),
);

Uint8List _withText(Uint8List png, Map<String, String> chunks) =>
    chunks.entries.fold(
      png,
      (bytes, chunk) => UnifiedMetadataParser.embedTextChunkOnly(
        bytes,
        chunk.key,
        chunk.value,
      ),
    );

Future<Uint8List> _logoPng() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawCircle(
    const ui.Offset(20, 20),
    18,
    ui.Paint()..color = const ui.Color(0x99FF3366),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(40, 40);
  picture.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
