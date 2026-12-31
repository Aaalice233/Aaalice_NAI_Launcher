import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/models/image_generation_artifact.dart';
import 'package:nai_launcher/core/utils/inpaint_mask_utils.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';

import '../../helpers/corrupt_png.dart';
import '../../helpers/image_pixel_matchers.dart';
import '../../helpers/raw_png_fixture.dart';
import '../../helpers/shared_compute_gate.dart';

void main() {
  group('InpaintMaskUtils', () {
    test('normalizeMaskBytes should output an opaque black white mask', () {
      final source = img.Image(width: 2, height: 1);
      source.setPixelRgba(0, 0, 0, 0, 0, 255);
      source.setPixelRgba(1, 0, 80, 180, 255, 96);

      final result = InpaintMaskUtils.normalizeMaskBytes(
        Uint8List.fromList(img.encodePng(source)),
      );
      final decoded = img.decodeImage(result)!;

      expect(decoded.getPixel(0, 0).r.toInt(), equals(0));
      expect(decoded.getPixel(0, 0).g.toInt(), equals(0));
      expect(decoded.getPixel(0, 0).b.toInt(), equals(0));
      expect(decoded.getPixel(0, 0).a.toInt(), equals(255));

      expect(decoded.getPixel(1, 0).r.toInt(), equals(255));
      expect(decoded.getPixel(1, 0).g.toInt(), equals(255));
      expect(decoded.getPixel(1, 0).b.toInt(), equals(255));
      expect(decoded.getPixel(1, 0).a.toInt(), equals(255));
    });

    test(
      'maskToEditorOverlay should remove black background and keep mask visible',
      () {
        final source = img.Image(width: 2, height: 1);
        source.setPixelRgba(0, 0, 0, 0, 0, 255);
        source.setPixelRgba(1, 0, 255, 255, 255, 255);

        final result = InpaintMaskUtils.maskToEditorOverlay(
          Uint8List.fromList(img.encodePng(source)),
        );
        final decoded = img.decodeImage(result)!;

        expect(decoded.getPixel(0, 0).a.toInt(), equals(0));
        expect(decoded.getPixel(1, 0).a.toInt(), greaterThan(0));
      },
    );

    test('maskToEditorOverlayAsync should match sync overlay output', () async {
      final source = img.Image(width: 4, height: 4);
      img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
      source.setPixelRgba(2, 1, 255, 255, 255, 255);

      final bytes = Uint8List.fromList(img.encodePng(source));
      final syncResult = InpaintMaskUtils.maskToEditorOverlay(
        bytes,
        overlayAlpha: 160,
      );
      final asyncResult = await InpaintMaskUtils.maskToEditorOverlayAsync(
        bytes,
        overlayAlpha: 160,
      );

      expect(asyncResult, syncResult);
    });

    test('maskToEditorOverlayAsync waits for the shared compute gate', () async {
      final source = img.Image(width: 4, height: 4);
      source.setPixelRgba(1, 2, 255, 255, 255, 255);
      final bytes = Uint8List.fromList(img.encodePng(source));

      final overlay = await expectQueuedBehindSharedComputeGate(
        () => InpaintMaskUtils.maskToEditorOverlayAsync(bytes),
      );

      expect(overlay, InpaintMaskUtils.maskToEditorOverlay(bytes));
    });

    test('hasMaskedPixelsAsync should match the sync check', () async {
      final empty = img.Image(width: 4, height: 4);
      img.fill(empty, color: img.ColorRgba8(0, 0, 0, 255));
      final masked = img.Image.from(empty)
        ..setPixelRgba(2, 1, 255, 255, 255, 255);
      final inputs = [
        Uint8List.fromList(img.encodePng(empty)),
        Uint8List.fromList(img.encodePng(masked)),
        Uint8List.fromList([1, 2, 3, 4]),
      ];

      for (final bytes in inputs) {
        expect(
          await InpaintMaskUtils.hasMaskedPixelsAsync(bytes),
          InpaintMaskUtils.hasMaskedPixels(bytes),
        );
      }
      expect(await InpaintMaskUtils.hasMaskedPixelsAsync(inputs[1]), isTrue);
    });

    test('decodeBinaryMaskAsync should match the sync decode', () async {
      final source = img.Image(width: 5, height: 3);
      img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
      source.setPixelRgba(4, 2, 255, 255, 255, 255);
      final bytes = Uint8List.fromList(img.encodePng(source));

      final syncResult = InpaintMaskUtils.decodeBinaryMask(bytes)!;
      final asyncResult = (await InpaintMaskUtils.decodeBinaryMaskAsync(
        bytes,
      ))!;

      expect(asyncResult.width, syncResult.width);
      expect(asyncResult.height, syncResult.height);
      expect(asyncResult.mask, syncResult.mask);
      expect(
        await InpaintMaskUtils.decodeBinaryMaskAsync(
          Uint8List.fromList([1, 2, 3, 4]),
        ),
        isNull,
      );
    });

    test('decodeBinaryMaskWithCoverageAsync counts off the UI', () async {
      final source = img.Image(width: 6, height: 4);
      img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
      source
        ..setPixelRgba(0, 0, 255, 255, 255, 255)
        ..setPixelRgba(5, 3, 255, 255, 255, 255)
        ..setPixelRgba(2, 1, 255, 255, 255, 255);
      final bytes = Uint8List.fromList(img.encodePng(source));
      final syncResult = InpaintMaskUtils.decodeBinaryMask(bytes)!;

      final asyncResult = (await expectQueuedBehindSharedComputeGate(
        () => InpaintMaskUtils.decodeBinaryMaskWithCoverageAsync(bytes),
      ))!;

      expect(asyncResult.width, syncResult.width);
      expect(asyncResult.height, syncResult.height);
      expect(asyncResult.mask, syncResult.mask);
      expect(asyncResult.maskedPixels, 3);
      expect(InpaintMaskUtils.countMaskedPixels(syncResult.mask), 3);
      expect(
        await InpaintMaskUtils.decodeBinaryMaskWithCoverageAsync(
          Uint8List.fromList([1, 2, 3, 4]),
        ),
        isNull,
      );
    });

    test('encodeBinaryMaskAsync should match the sync encode', () async {
      final binaryMask = Uint8List.fromList([0, 1, 1, 0, 1, 0]);

      expect(
        await InpaintMaskUtils.encodeBinaryMaskAsync(binaryMask, 3, 2),
        InpaintMaskUtils.encodeBinaryMask(binaryMask, 3, 2),
      );
      await expectLater(
        InpaintMaskUtils.encodeBinaryMaskAsync(binaryMask, 4, 2),
        throwsArgumentError,
      );
    });

    test(
      'prepareInpaintMaskBytes should close pinholes and expand mask edges',
      () {
        final source = img.Image(width: 7, height: 7);
        for (var y = 2; y <= 4; y++) {
          for (var x = 2; x <= 4; x++) {
            source.setPixelRgba(x, y, 255, 255, 255, 255);
          }
        }
        source.setPixelRgba(3, 3, 0, 0, 0, 255);

        final result = InpaintMaskUtils.prepareInpaintMaskBytes(
          Uint8List.fromList(img.encodePng(source)),
          closingIterations: 1,
          expansionIterations: 1,
        );
        final decoded = img.decodeImage(result)!;

        expect(decoded.getPixel(3, 3).r.toInt(), equals(255));
        expect(decoded.getPixel(1, 3).r.toInt(), equals(255));
        expect(decoded.getPixel(0, 0).r.toInt(), equals(0));
      },
    );

    test(
      'prepareRequestMaskBytes should align v4 inpaint masks to the latent 8px grid',
      () {
        final source = img.Image(width: 16, height: 16);
        img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
        for (var y = 10; y <= 13; y++) {
          for (var x = 10; x <= 13; x++) {
            source.setPixelRgba(x, y, 255, 255, 255, 255);
          }
        }

        final result = InpaintMaskUtils.prepareRequestMaskBytes(
          Uint8List.fromList(img.encodePng(source)),
          alignToLatentGrid: true,
        );
        final decoded = img.decodeImage(result)!;

        expect(decoded.getPixel(8, 8).r.toInt(), equals(255));
        expect(decoded.getPixel(15, 15).r.toInt(), equals(255));
        expect(decoded.getPixel(7, 9).r.toInt(), equals(0));
        expect(decoded.getPixel(9, 7).r.toInt(), equals(0));
      },
    );

    test(
      'prepareNovelAiRequestMaskBytes should expand latent mask to the full HTTP payload',
      () {
        final source = img.Image(width: 16, height: 16, numChannels: 4);
        img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
        source.setPixelRgba(4, 4, 255, 255, 255, 255);
        source.setPixelRgba(12, 12, 255, 255, 255, 255);

        final result = InpaintMaskUtils.prepareNovelAiRequestMaskBytes(
          Uint8List.fromList(img.encodePng(source)),
          targetWidth: 16,
          targetHeight: 16,
        );
        final decoded = img.decodeImage(result)!;

        expect((decoded.width, decoded.height), equals((16, 16)));
        expect(decoded.getPixel(0, 0).r.toInt(), equals(255));
        expect(decoded.getPixel(7, 7).r.toInt(), equals(255));
        expect(decoded.getPixel(8, 0).r.toInt(), equals(0));
        expect(decoded.getPixel(0, 8).r.toInt(), equals(0));
        expect(decoded.getPixel(15, 15).r.toInt(), equals(255));
        expect(decoded.every((pixel) => pixel.a.toInt() == 255), isTrue);
      },
    );

    test(
      'prepareNovelAiInpaintMaskArtifacts normalizes coverage and uses strict alpha threshold',
      () {
        final source = img.Image(width: 8, height: 1, numChannels: 4);
        source.setPixelRgba(0, 0, 255, 255, 255, 255);
        source.setPixelRgba(1, 0, 155, 155, 155, 255);
        source.setPixelRgba(2, 0, 156, 156, 156, 255);
        source.setPixelRgba(3, 0, 255, 255, 255, 0);
        source.setPixelRgba(4, 0, 50, 200, 100, 200);
        source.setPixelRgba(5, 0, 0, 0, 0, 255);
        source.setPixelRgba(6, 0, 255, 255, 255, 156);
        source.setPixelRgba(7, 0, 255, 255, 255, 155);

        final artifacts = InpaintMaskUtils.prepareNovelAiInpaintMaskArtifacts(
          Uint8List.fromList(img.encodePng(source)),
          targetWidth: 64,
          targetHeight: 64,
          latentDilationIterations: 0,
          blurRadius: 0,
          blurIterations: 0,
        );
        final requestMask = img.decodeImage(artifacts.requestMaskBytes)!;
        final latentMask = img.decodeImage(artifacts.latentMaskBytes)!;

        expect((artifacts.latentWidth, artifacts.latentHeight), equals((8, 8)));
        expect((latentMask.width, latentMask.height), equals((8, 8)));
        expect((requestMask.width, requestMask.height), equals((64, 64)));
        expect([
          for (var x = 0; x < 8; x++) latentMask.getPixel(x, 0).a.toInt(),
        ], equals([255, 0, 255, 0, 255, 0, 255, 0]));
        expect([
          for (var x = 0; x < 8; x++) requestMask.getPixel(x * 8, 0).r.toInt(),
        ], equals([255, 0, 255, 0, 255, 0, 255, 0]));
        expect(requestMask.every((pixel) => pixel.a.toInt() == 255), isTrue);
      },
    );

    test('prepareNovelAiInpaintMaskArtifacts flags an empty latent mask', () {
      final thinLine = _opaqueMask(64, 64);
      for (var y = 0; y < 64; y++) {
        thinLine.setPixelRgba(10, y, 255, 255, 255, 255);
      }
      final block = _opaqueMask(64, 64);
      for (var y = 16; y < 48; y++) {
        for (var x = 16; x < 48; x++) {
          block.setPixelRgba(x, y, 255, 255, 255, 255);
        }
      }
      NovelAiInpaintMaskArtifacts prepare(Uint8List bytes) =>
          InpaintMaskUtils.prepareNovelAiInpaintMaskArtifacts(
            bytes,
            targetWidth: 64,
            targetHeight: 64,
          );

      final thin = prepare(Uint8List.fromList(img.encodePng(thinLine)));
      final solid = prepare(Uint8List.fromList(img.encodePng(block)));
      final undecodable = prepare(Uint8List.fromList([1, 2, 3]));

      expect(thin.isLatentMaskEmpty, isTrue);
      expect(
        img.decodeImage(thin.requestMaskBytes)!.every((p) => p.r.toInt() == 0),
        isTrue,
      );
      expect(solid.isLatentMaskEmpty, isFalse);
      expect(undecodable.isLatentMaskEmpty, isFalse);
      expect(undecodable.requestMaskBytes, orderedEquals([1, 2, 3]));
    });

    test(
      'fullyReplaceMaskedPixels fills the user mask and keeps the outer feather',
      () {
        // 扩图形状：右侧 128 列新区域，再向原图重叠 1 列。
        const width = 384;
        const height = 256;
        const seamX = 255;
        final mask = _opaqueMask(width, height);
        for (var y = 0; y < height; y++) {
          for (var x = seamX; x < width; x++) {
            mask.setPixelRgba(x, y, 255, 255, 255, 255);
          }
        }
        final bytes = Uint8List.fromList(img.encodePng(mask));
        final official = InpaintMaskUtils.prepareNovelAiInpaintMaskArtifacts(
          bytes,
          targetWidth: width,
          targetHeight: height,
        );
        final outpaint = InpaintMaskUtils.prepareNovelAiInpaintMaskArtifacts(
          bytes,
          targetWidth: width,
          targetHeight: height,
          fullyReplaceMaskedPixels: true,
        );
        final officialComposite = img.decodePng(official.compositeMaskBytes)!;
        final outpaintComposite = img.decodePng(outpaint.compositeMaskBytes)!;

        // 官网式模糊在接缝内侧取不满，透明底图上会留下半透明窄带。
        var officialMinInside = 255;
        var outpaintMinInside = 255;
        var featherMismatches = 0;
        var featheredOutside = 0;
        for (var y = 0; y < height; y++) {
          for (var x = 0; x < width; x++) {
            final officialAlpha = officialComposite.getPixel(x, y).a.toInt();
            final outpaintAlpha = outpaintComposite.getPixel(x, y).a.toInt();
            if (x >= seamX) {
              officialMinInside = math.min(officialMinInside, officialAlpha);
              outpaintMinInside = math.min(outpaintMinInside, outpaintAlpha);
            } else {
              if (outpaintAlpha != officialAlpha) featherMismatches++;
              if (officialAlpha > 0) featheredOutside++;
            }
          }
        }
        expect(officialMinInside, lessThan(255));
        expect(outpaintMinInside, 255);
        expect(featheredOutside, greaterThan(0));
        expect(featherMismatches, 0);
        expect(
          outpaint.requestMaskBytes,
          orderedEquals(official.requestMaskBytes),
        );
        expect(
          outpaint.latentMaskBytes,
          orderedEquals(official.latentMaskBytes),
        );
      },
    );

    test('fullyReplaceMaskedPixels covers strips the latent grid misses', () {
      // 254 宽的原图扩到 256：右侧 2 列空白不含任何 latent 采样点
      const width = 256;
      const height = 320;
      final mask = _opaqueMask(width, height);
      for (final pixel in mask) {
        if (pixel.x >= 253 || pixel.y >= 255) pixel.setRgb(255, 255, 255);
      }

      final artifacts = InpaintMaskUtils.prepareNovelAiInpaintMaskArtifacts(
        Uint8List.fromList(img.encodePng(mask)),
        targetWidth: width,
        targetHeight: height,
        fullyReplaceMaskedPixels: true,
      );
      final request = img.decodePng(artifacts.requestMaskBytes)!;
      final composite = img.decodePng(artifacts.compositeMaskBytes)!;

      expect(request.getPixel(255, 64).r.toInt(), 0);
      for (var y = 0; y < height; y++) {
        expect(composite.getPixel(255, y).a.toInt(), 255, reason: 'y=$y');
      }
    });

    test(
      'entry-normalized low-gray masks agree across both preparation branches',
      () {
        final lowGray = img.Image(width: 64, height: 64, numChannels: 1);
        for (var y = 16; y < 48; y++) {
          for (var x = 16; x < 48; x++) {
            lowGray.setPixelR(x, y, 39);
          }
        }
        final raw = Uint8List.fromList(img.encodePng(lowGray));
        final normalized = InpaintMaskUtils.normalizeMaskBytes(raw);
        bool isEmpty(Uint8List bytes, {int expansion = 0}) =>
            InpaintMaskUtils.prepareNovelAiInpaintMaskArtifacts(
              bytes,
              targetWidth: 64,
              targetHeight: 64,
              expansionIterations: expansion,
            ).isLatentMaskEmpty;

        expect(isEmpty(raw), isTrue);
        expect(isEmpty(raw, expansion: 1), isFalse);
        expect(isEmpty(normalized), isFalse);
        expect(isEmpty(normalized, expansion: 1), isFalse);
      },
    );

    test('EmptyInpaintMaskException is recognized through error strings', () {
      const error = EmptyInpaintMaskException();

      expect(EmptyInpaintMaskException.matches(error), isTrue);
      expect(EmptyInpaintMaskException.matches(error.toString()), isTrue);
      expect(
        EmptyInpaintMaskException.matches(Exception(error.encodedMessage)),
        isTrue,
      );
      expect(
        EmptyInpaintMaskException.matches(
          '${EmptyInpaintMaskException.errorCode}|8|persisted queue message',
        ),
        isTrue,
      );
      expect(EmptyInpaintMaskException.matches('API_ERROR_500|x'), isFalse);
      expect(EmptyInpaintMaskException.matches(null), isFalse);
    });

    test(
      'prepareNovelAiRequestMaskBytesAsync should match the sync request mask',
      () async {
        final mask = _buildParityMask(width: 256, height: 192);
        final maskBytes = Uint8List.fromList(img.encodePng(mask));

        final syncResult = InpaintMaskUtils.prepareNovelAiRequestMaskBytes(
          maskBytes,
          targetWidth: 256,
          targetHeight: 192,
          closingIterations: 1,
          expansionIterations: 1,
        );
        final asyncResult =
            await InpaintMaskUtils.prepareNovelAiRequestMaskBytesAsync(
              maskBytes,
              targetWidth: 256,
              targetHeight: 192,
              closingIterations: 1,
              expansionIterations: 1,
            );

        expect(asyncResult, equals(syncResult));
      },
    );

    test(
      'prepareNovelAiInpaintMaskArtifactsAsync matches all sync artifacts',
      () async {
        final maskBytes = Uint8List.fromList(
          img.encodePng(_buildParityMask(width: 256, height: 192)),
        );
        final syncResult = InpaintMaskUtils.prepareNovelAiInpaintMaskArtifacts(
          maskBytes,
          targetWidth: 256,
          targetHeight: 192,
          closingIterations: 1,
          expansionIterations: 1,
        );
        final asyncResult =
            await InpaintMaskUtils.prepareNovelAiInpaintMaskArtifactsAsync(
              maskBytes,
              targetWidth: 256,
              targetHeight: 192,
              closingIterations: 1,
              expansionIterations: 1,
            );

        expect(
          asyncResult.requestMaskBytes,
          equals(syncResult.requestMaskBytes),
        );
        expect(asyncResult.latentMaskBytes, equals(syncResult.latentMaskBytes));
        expect(
          asyncResult.compositeMaskBytes,
          equals(syncResult.compositeMaskBytes),
        );
        expect(asyncResult.requestWidth, syncResult.requestWidth);
        expect(asyncResult.requestHeight, syncResult.requestHeight);
        expect(asyncResult.latentWidth, syncResult.latentWidth);
        expect(asyncResult.latentHeight, syncResult.latentHeight);
        expect(asyncResult.isLatentMaskEmpty, syncResult.isLatentMaskEmpty);
      },
    );

    test(
      'prepareGeneratedImageCompositeMaskBytes should match NovelAI worker mask samples',
      () {
        final mask = _buildParityMask(width: 256, height: 192);

        final result = InpaintMaskUtils.prepareGeneratedImageCompositeMaskBytes(
          Uint8List.fromList(img.encodePng(mask)),
          targetWidth: 256,
          targetHeight: 192,
        );
        final decoded = img.decodeImage(result)!;

        expect(_rgbaAt(decoded, 0, 0), equals((r: 62, g: 62, b: 62, a: 62)));
        expect(
          _rgbaAt(decoded, 20, 80),
          equals((r: 254, g: 254, b: 254, a: 254)),
        );
        expect(
          _rgbaAt(decoded, 32, 48),
          equals((r: 249, g: 249, b: 249, a: 249)),
        );
        expect(
          _rgbaAt(decoded, 80, 80),
          equals((r: 255, g: 255, b: 255, a: 255)),
        );
        expect(
          _rgbaAt(decoded, 126, 92),
          equals((r: 255, g: 255, b: 255, a: 255)),
        );
        expect(
          _rgbaAt(decoded, 180, 70),
          equals((r: 236, g: 236, b: 236, a: 236)),
        );
        expect(_rgbaAt(decoded, 244, 180), equals((r: 0, g: 0, b: 0, a: 0)));
      },
    );

    test('fillClosedMaskRegions should fill enclosed transparent holes', () {
      final source = img.Image(width: 24, height: 24);
      img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
      img.drawRect(
        source,
        x1: 4,
        y1: 4,
        x2: 19,
        y2: 19,
        color: img.ColorRgba8(255, 255, 255, 255),
      );

      final result = InpaintMaskUtils.fillClosedMaskRegions(
        Uint8List.fromList(img.encodePng(source)),
      );
      final decoded = img.decodeImage(result)!;

      expect(decoded.getPixel(12, 12).r.toInt(), equals(255));
      expect(decoded.getPixel(2, 2).r.toInt(), equals(0));
    });

    test('fillClosedMaskRegions should keep open contours unfilled', () {
      final source = img.Image(width: 24, height: 24);
      img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
      img.drawRect(
        source,
        x1: 4,
        y1: 4,
        x2: 19,
        y2: 19,
        color: img.ColorRgba8(255, 255, 255, 255),
      );
      for (var y = 10; y <= 13; y++) {
        source.setPixelRgba(4, y, 0, 0, 0, 255);
      }

      final result = InpaintMaskUtils.fillClosedMaskRegions(
        Uint8List.fromList(img.encodePng(source)),
      );
      final decoded = img.decodeImage(result)!;

      expect(decoded.getPixel(12, 12).r.toInt(), equals(0));
    });

    test(
      'fillMaskRegionAtPoint should fill only the clicked closed region',
      () {
        final source = img.Image(width: 32, height: 24);
        img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
        img.drawRect(
          source,
          x1: 2,
          y1: 4,
          x2: 12,
          y2: 18,
          color: img.ColorRgba8(255, 255, 255, 255),
        );
        img.drawRect(
          source,
          x1: 18,
          y1: 4,
          x2: 28,
          y2: 18,
          color: img.ColorRgba8(255, 255, 255, 255),
        );

        final result = InpaintMaskUtils.fillMaskRegionAtPoint(
          Uint8List.fromList(img.encodePng(source)),
          x: 7,
          y: 11,
        );
        final decoded = img.decodeImage(result)!;

        expect(decoded.getPixel(7, 11).r.toInt(), equals(255));
        expect(decoded.getPixel(23, 11).r.toInt(), equals(0));
      },
    );

    test('fillMaskRegionAtPoint should keep open regions unchanged', () {
      final source = img.Image(width: 24, height: 24);
      img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
      img.drawRect(
        source,
        x1: 4,
        y1: 4,
        x2: 19,
        y2: 19,
        color: img.ColorRgba8(255, 255, 255, 255),
      );
      for (var y = 10; y <= 13; y++) {
        source.setPixelRgba(4, y, 0, 0, 0, 255);
      }

      final result = InpaintMaskUtils.fillMaskRegionAtPoint(
        Uint8List.fromList(img.encodePng(source)),
        x: 12,
        y: 12,
      );
      final decoded = img.decodeImage(result)!;

      expect(decoded.getPixel(12, 12).r.toInt(), equals(0));
    });

    test(
      'fillEditorMaskRegionAtPointAsync returns only the newly enclosed pixels, cropped to their bounds',
      () async {
        final source = img.Image(width: 32, height: 24);
        img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
        img.drawRect(
          source,
          x1: 2,
          y1: 4,
          x2: 12,
          y2: 18,
          color: img.ColorRgba8(255, 255, 255, 255),
        );
        img.drawRect(
          source,
          x1: 18,
          y1: 4,
          x2: 28,
          y2: 18,
          color: img.ColorRgba8(255, 255, 255, 255),
        );

        final originalBytes = Uint8List.fromList(img.encodePng(source));
        final filled = img.decodeImage(
          InpaintMaskUtils.fillMaskRegionAtPoint(originalBytes, x: 7, y: 11),
        )!;

        final result = await InpaintMaskUtils.fillEditorMaskRegionAtPointAsync(
          originalBytes,
          x: 7,
          y: 11,
          overlayAlpha: 160,
        );

        expect(result.status, MaskFillRegionStatus.filled);
        final patch = result.addedPatch!;
        final decoded = img.decodeImage(patch.bytes)!;
        // drawRect 画的是 1 像素轮廓，新增的只有轮廓内部
        expect(
          (patch.left, patch.top, decoded.width, decoded.height),
          (3, 5, 9, 13),
        );
        for (var y = 0; y < source.height; y++) {
          for (var x = 0; x < source.width; x++) {
            final added =
                filled.getPixel(x, y).r.toInt() == 255 &&
                source.getPixel(x, y).r.toInt() == 0;
            final px = x - patch.left;
            final py = y - patch.top;
            final inPatch =
                px >= 0 && py >= 0 && px < decoded.width && py < decoded.height;
            final alpha = inPatch ? decoded.getPixel(px, py).a.toInt() : 0;
            expect(alpha, added ? 160 : 0, reason: 'pixel ($x, $y)');
          }
        }
      },
    );

    test('encodeEditorOverlayPatch crops to the masked pixels', () {
      final mask = Uint8List(10 * 6);
      mask[1 * 10 + 7] = 1;
      mask[4 * 10 + 2] = 1;

      final patch = InpaintMaskUtils.encodeEditorOverlayPatch(
        mask,
        width: 10,
        height: 6,
      )!;

      final decoded = img.decodeImage(patch.bytes)!;
      expect(
        (patch.left, patch.top, decoded.width, decoded.height),
        (2, 1, 6, 4),
      );
      expect(decoded.getPixel(5, 0).a.toInt(), 140);
      expect(decoded.getPixel(0, 3).a.toInt(), 140);
      expect(decoded.getPixel(0, 0).a.toInt(), 0);
      expect(decoded.getPixel(5, 3).a.toInt(), 0);
    });

    test('encodeEditorOverlayPatch returns null for an empty mask', () {
      expect(
        InpaintMaskUtils.encodeEditorOverlayPatch(
          Uint8List(4 * 4),
          width: 4,
          height: 4,
        ),
        isNull,
      );
    });

    test(
      'fillEditorMaskRegionAtPointAsync should report open regions without producing overlay',
      () async {
        final source = img.Image(width: 24, height: 24);
        img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
        img.drawRect(
          source,
          x1: 4,
          y1: 4,
          x2: 19,
          y2: 19,
          color: img.ColorRgba8(255, 255, 255, 255),
        );
        for (var y = 10; y <= 13; y++) {
          source.setPixelRgba(4, y, 0, 0, 0, 255);
        }

        final result = await InpaintMaskUtils.fillEditorMaskRegionAtPointAsync(
          Uint8List.fromList(img.encodePng(source)),
          x: 12,
          y: 12,
        );

        expect(result.status, MaskFillRegionStatus.openRegion);
        expect(result.addedPatch, isNull);
      },
    );

    test(
      'fillEditorMaskRegionAtPointAsync waits for the shared compute gate',
      () async {
        final source = img.Image(width: 12, height: 12);
        img.fill(source, color: img.ColorRgba8(0, 0, 0, 255));
        img.drawRect(
          source,
          x1: 2,
          y1: 2,
          x2: 9,
          y2: 9,
          color: img.ColorRgba8(255, 255, 255, 255),
        );
        final bytes = Uint8List.fromList(img.encodePng(source));
        final expected = InpaintMaskUtils.fillEditorMaskRegionAtPoint(
          bytes,
          x: 5,
          y: 5,
        );

        final result = await expectQueuedBehindSharedComputeGate(
          () => InpaintMaskUtils.fillEditorMaskRegionAtPointAsync(
            bytes,
            x: 5,
            y: 5,
          ),
        );

        expect(result.status, MaskFillRegionStatus.filled);
        expect(result.status, expected.status);
        final patch = result.addedPatch!;
        final expectedPatch = expected.addedPatch!;
        expect(
          (patch.left, patch.top),
          (expectedPatch.left, expectedPatch.top),
        );
        expect(patch.bytes, expectedPatch.bytes);
      },
    );

    test('compositeGeneratedImage should preserve source outside mask', () {
      final source = img.Image(width: 4, height: 4);
      img.fill(source, color: img.ColorRgb8(10, 20, 30));

      final generated = img.Image(width: 4, height: 4);
      img.fill(generated, color: img.ColorRgb8(200, 210, 220));

      final mask = img.Image(width: 4, height: 4);
      img.fill(mask, color: img.ColorRgba8(0, 0, 0, 255));
      mask.setPixelRgba(1, 1, 255, 255, 255, 255);
      mask.setPixelRgba(2, 1, 255, 255, 255, 255);

      final result = InpaintMaskUtils.compositeGeneratedImage(
        sourceImage: Uint8List.fromList(img.encodePng(source)),
        maskImage: Uint8List.fromList(img.encodePng(mask)),
        generatedImage: Uint8List.fromList(img.encodePng(generated)),
      );
      final decoded = img.decodeImage(result)!;

      expect(decoded.getPixel(1, 1).r.toInt(), equals(200));
      expect(decoded.getPixel(2, 1).g.toInt(), equals(210));
      expect(decoded.getPixel(0, 0).r.toInt(), equals(10));
      expect(decoded.getPixel(0, 0).g.toInt(), equals(20));
      expect(decoded.getPixel(0, 0).b.toInt(), equals(30));
      expect(decoded.getPixel(3, 3).r.toInt(), equals(10));
    });

    test(
      'composeGeneratedImageArtifact patch reconstructs display without dark edges',
      () {
        final source = img.Image(width: 256, height: 256, numChannels: 4);
        img.fill(source, color: img.ColorRgba8(10, 20, 30, 255));
        final generated = img.Image(width: 256, height: 256, numChannels: 4);
        img.fill(generated, color: img.ColorRgba8(200, 210, 220, 255));
        final mask = img.Image(width: 256, height: 256, numChannels: 4);
        img.fill(mask, color: img.ColorRgba8(0, 0, 0, 255));
        img.fillRect(
          mask,
          x1: 112,
          y1: 112,
          x2: 143,
          y2: 143,
          color: img.ColorRgba8(255, 255, 255, 255),
        );
        final sourceBytes = Uint8List.fromList(img.encodePng(source));
        final generatedBytes = Uint8List.fromList(img.encodePng(generated));
        final artifacts = InpaintMaskUtils.prepareNovelAiInpaintMaskArtifacts(
          Uint8List.fromList(img.encodePng(mask)),
          targetWidth: 256,
          targetHeight: 256,
        );

        final result = InpaintMaskUtils.composeGeneratedImageArtifact(
          normalizedSourceImage: sourceBytes,
          compositeMaskImage: artifacts.compositeMaskBytes,
          generatedImage: generatedBytes,
        );
        final patch = img.decodeImage(result.transparentPatchBytes!)!;
        final display = img.decodeImage(result.displayImageBytes)!;
        final reconstructed = img.Image.from(source, noAnimation: true);
        img.compositeImage(reconstructed, patch, blend: img.BlendMode.alpha);

        img.Pixel? softPixel;
        for (final pixel in patch) {
          if (pixel.a.toInt() > 0 && pixel.a.toInt() < 255) {
            softPixel = pixel;
            break;
          }
        }
        expect(softPixel, isNotNull);
        expect(softPixel!.r.toInt(), equals(200));
        expect(softPixel.g.toInt(), equals(210));
        expect(softPixel.b.toInt(), equals(220));
        expect(patch.getPixel(0, 0).a.toInt(), equals(0));
        expect(patch.getPixel(128, 128).a.toInt(), equals(255));
        expectPixelsWithin(
          reconstructed,
          display,
          tolerance: inpaintQuantizationTolerance,
        );
      },
    );

    group('composeGeneratedImageArtifact display metadata', () {
      Uint8List withText(img.Image image, Map<String, String> text) =>
          UnifiedMetadataParser.embedTextChunks(
            Uint8List.fromList(img.encodePng(image)),
            text,
          );

      Map<String, String> naiText(String prompt, int seed) => {
        'Comment': jsonEncode({'prompt': prompt, 'seed': seed}),
        'Description': prompt,
        'Software': 'NovelAI',
        'Source': 'NovelAI Diffusion V4.5',
      };

      ImageGenerationArtifact compose({
        required Uint8List sourceBytes,
        required Uint8List generatedBytes,
      }) {
        final mask = img.Image(width: 8, height: 8, numChannels: 4);
        img.fill(mask, color: img.ColorRgba8(0, 0, 0, 0));
        img.fillRect(
          mask,
          x1: 2,
          y1: 2,
          x2: 5,
          y2: 5,
          color: img.ColorRgba8(255, 255, 255, 255),
        );
        return InpaintMaskUtils.composeGeneratedImageArtifact(
          normalizedSourceImage: sourceBytes,
          compositeMaskImage: Uint8List.fromList(img.encodePng(mask)),
          generatedImage: generatedBytes,
        );
      }

      final source = img.Image(width: 8, height: 8);
      img.fill(source, color: img.ColorRgb8(10, 20, 30));
      final generated = img.Image(width: 8, height: 8);
      img.fill(generated, color: img.ColorRgb8(200, 210, 220));

      test('replaces the source image metadata with the server result', () {
        final serverText = naiText('inpaint prompt', 4242);

        final result = compose(
          sourceBytes: withText(source, naiText('original prompt', 1)),
          generatedBytes: withText(generated, serverText),
        );

        expect(
          UnifiedMetadataParser.extractPngTextData(result.displayImageBytes),
          equals(serverText),
        );
        final display = img.decodeImage(result.displayImageBytes)!;
        expect(display.getPixel(0, 0).r.toInt(), equals(10));
        expect(display.getPixel(3, 3).r.toInt(), equals(200));
      });

      test('never passes the source image metadata off as the result', () {
        final result = compose(
          sourceBytes: withText(source, naiText('original prompt', 1)),
          generatedBytes: Uint8List.fromList(img.encodePng(generated)),
        );

        expect(
          UnifiedMetadataParser.extractPngTextData(result.displayImageBytes),
          isEmpty,
        );
      });
    });

    for (final layout in RawPngLayout.values) {
      test('composeGeneratedImageArtifact pastes onto ${layout.name}', () {
        final base = RawPngFixture(layout, width: 48, height: 8);
        // 左侧保留、中间半透明过渡、右侧整片替换
        final mask = img.Image(width: 48, height: 8, numChannels: 4);
        for (final pixel in mask) {
          final alpha = switch (pixel.x) {
            < 16 => 0,
            < 32 => 128,
            _ => 255,
          };
          pixel.setRgba(alpha, alpha, alpha, alpha);
        }
        final generated = img.Image(width: 48, height: 8)
          ..clear(img.ColorRgb8(200, 110, 40));

        final result = InpaintMaskUtils.composeGeneratedImageArtifact(
          normalizedSourceImage: base.encode(),
          compositeMaskImage: Uint8List.fromList(img.encodePng(mask)),
          generatedImage: Uint8List.fromList(img.encodePng(generated)),
        );

        final expected = img.Image(width: 48, height: 8, numChannels: 4);
        for (final pixel in expected) {
          final (r, g, b) = base.rgbAt(pixel.x, pixel.y);
          final weight = mask.getPixel(pixel.x, pixel.y).a / 255;
          int blend(int kept, int redrawn) =>
              (kept * (1 - weight) + redrawn * weight).round();
          pixel.setRgba(blend(r, 200), blend(g, 110), blend(b, 40), 255);
        }
        expectPixelsWithin(
          img.decodePng(result.displayImageBytes)!,
          expected,
          tolerance: inpaintQuantizationTolerance,
        );
      });
    }

    test('composeGeneratedImageArtifact keeps only the first source frame', () {
      img.Image frame(int level) =>
          img.Image(width: 8, height: 8, numChannels: 4)
            ..clear(img.ColorRgba8(level, level, level, 255));
      final animation = frame(40)..addFrame(frame(90));
      final mask = img.Image(width: 8, height: 8, numChannels: 4)
        ..setPixelRgba(4, 4, 255, 255, 255, 255);

      for (final (name, source) in [
        ('apng', img.encodePng(animation)),
        ('gif', img.encodeGif(animation)),
      ]) {
        expect(img.decodeImage(source)!.numFrames, 2, reason: name);

        final display = img.decodePng(
          InpaintMaskUtils.composeGeneratedImageArtifact(
            normalizedSourceImage: source,
            compositeMaskImage: Uint8List.fromList(img.encodePng(mask)),
            generatedImage: Uint8List.fromList(img.encodePng(frame(200))),
          ).displayImageBytes,
        )!;

        expect(display.numFrames, 1, reason: name);
        expect(display.getPixel(0, 0).r.toInt(), 40, reason: name);
        expect(display.getPixel(4, 4).r.toInt(), 200, reason: name);
      }
    });

    test('composeGeneratedImageArtifact names the input it cannot use', () {
      Uint8List png(int size) => Uint8List.fromList(
        img.encodePng(img.Image(width: size, height: size, numChannels: 4)),
      );
      final corrupt = corruptPngPixelData(png(8));
      final garbage = Uint8List.fromList(List<int>.filled(64, 7));

      for (final (source, mask, generated, reason) in [
        (garbage, png(8), png(8), 'source image is unreadable'),
        (png(8), corrupt, png(8), 'mask image is unreadable'),
        (png(8), png(8), corrupt, 'generated image is unreadable'),
        (png(8), png(4), png(8), 'mask is 4x4, expected 8x8'),
      ]) {
        expect(
          () => InpaintMaskUtils.composeGeneratedImageArtifact(
            normalizedSourceImage: source,
            compositeMaskImage: mask,
            generatedImage: generated,
          ),
          throwsA(
            isA<InpaintPasteBackException>().having(
              (error) => error.reason,
              'reason',
              reason,
            ),
          ),
        );
      }
    });

    test(
      'composeGeneratedImageArtifact replaces masked alpha with transparent result',
      () {
        final source = img.Image(width: 4, height: 4);
        img.fill(source, color: img.ColorRgb8(10, 20, 30));
        final generated = img.Image(width: 4, height: 4, numChannels: 4);
        img.fill(generated, color: img.ColorRgba8(200, 210, 220, 0));
        final mask = img.Image(width: 4, height: 4, numChannels: 4);
        img.fill(mask, color: img.ColorRgba8(0, 0, 0, 0));
        mask.setPixelRgba(1, 1, 255, 255, 255, 255);
        mask.setPixelRgba(2, 1, 128, 128, 128, 128);

        final result = InpaintMaskUtils.composeGeneratedImageArtifact(
          normalizedSourceImage: Uint8List.fromList(img.encodePng(source)),
          compositeMaskImage: Uint8List.fromList(img.encodePng(mask)),
          generatedImage: Uint8List.fromList(img.encodePng(generated)),
        );
        final display = img.decodeImage(result.displayImageBytes)!;

        expect(display.numChannels, equals(4));
        expect(display.getPixel(1, 1).a.toInt(), equals(0));
        final softPixel = display.getPixel(2, 1);
        expect(softPixel.a.toInt(), inInclusiveRange(126, 128));
        expect(softPixel.r.toInt(), equals(10));
        expect(softPixel.g.toInt(), equals(20));
        expect(softPixel.b.toInt(), equals(30));
        expect(display.getPixel(0, 0).a.toInt(), equals(255));
        expect(display.getPixel(0, 0).r.toInt(), equals(10));
        expect(display.getPixel(0, 0).g.toInt(), equals(20));
        expect(display.getPixel(0, 0).b.toInt(), equals(30));

        // over 合成永远擦不掉源像素，所以 patch 的消费方拿不到上面的清除效果。
        final patch = img.decodeImage(result.transparentPatchBytes!)!;
        final reconstructed = source.convert(numChannels: 4, noAnimation: true);
        img.compositeImage(reconstructed, patch, blend: img.BlendMode.alpha);
        expect(reconstructed.getPixel(1, 1).a.toInt(), equals(255));
        expect(reconstructed.getPixel(2, 1).a.toInt(), equals(255));
      },
    );

    test(
      'extractGeneratedPatch should make pixels outside mask transparent',
      () {
        final generated = img.Image(width: 4, height: 4);
        img.fill(generated, color: img.ColorRgba8(200, 210, 220, 255));

        final mask = img.Image(width: 4, height: 4);
        img.fill(mask, color: img.ColorRgba8(0, 0, 0, 255));
        mask.setPixelRgba(1, 1, 255, 255, 255, 255);

        final result = InpaintMaskUtils.extractGeneratedPatch(
          maskImage: Uint8List.fromList(img.encodePng(mask)),
          generatedImage: Uint8List.fromList(img.encodePng(generated)),
        );
        final decoded = img.decodeImage(result)!;

        expect(decoded.getPixel(1, 1).a.toInt(), equals(255));
        expect(decoded.getPixel(1, 1).r.toInt(), equals(200));
        expect(decoded.getPixel(0, 0).a.toInt(), equals(0));
        expect(decoded.getPixel(3, 3).a.toInt(), equals(0));
      },
    );
  });
}

({int r, int g, int b, int a}) _rgbaAt(img.Image image, int x, int y) {
  final pixel = image.getPixel(x, y);
  return (
    r: pixel.r.toInt(),
    g: pixel.g.toInt(),
    b: pixel.b.toInt(),
    a: pixel.a.toInt(),
  );
}

img.Image _opaqueMask(int width, int height) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(0, 0, 0, 255));
  return image;
}

img.Image _buildParityMask({required int width, required int height}) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final masked = _isParityMasked(x, y);
      final value = masked ? 255 : 0;
      image.setPixelRgba(x, y, value, value, value, 255);
    }
  }
  return image;
}

bool _isParityMasked(int x, int y) {
  final wobble =
      1 +
      0.13 * math.sin(y / 6.0) +
      0.08 * math.cos(x / 8.0) +
      0.05 * math.sin((x + y) / 9.0);
  final dx = (x - 126) / 48;
  final dy = (y - 92) / 31;
  final blob = dx * dx + dy * dy < wobble;
  final leftPatch = x >= 34 && x <= 76 && y >= 48 && y <= 86;
  final thinStroke =
      (x - y).abs() <= 2 && x >= 148 && x <= 206 && y >= 40 && y <= 98;
  final lowerPatch = x >= 92 && x <= 146 && y >= 132 && y <= 154;
  return blob || leftPatch || thinStroke || lowerPatch;
}
