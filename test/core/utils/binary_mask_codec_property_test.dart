import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/utils/inpaint_mask/binary_mask.dart';
import 'package:nai_launcher/core/utils/inpaint_mask/binary_mask_codec.dart';

import '../../helpers/pbt/pbt.dart';

BinaryMask _genMask(Random rng, int size) {
  final maxDim = 2 + (size ~/ 4).clamp(1, 30);
  final width = 1 + rng.nextInt(maxDim);
  final height = 1 + rng.nextInt(maxDim);
  final mode = rng.nextInt(5);
  final pixels = Uint8List(width * height);
  if (mode == 0) {
    // All zeros (empty mask)
  } else if (mode == 1) {
    pixels.fillRange(0, pixels.length, 1);
  } else if (mode == 2) {
    // Sparse mask (single or few pixels)
    final count = 1 + rng.nextInt(min(4, pixels.length));
    for (var i = 0; i < count; i++) {
      pixels[rng.nextInt(pixels.length)] = 1;
    }
  } else if (mode == 3) {
    // Checkerboard / boundary edges
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        pixels[y * width + x] = (x + y) & 1;
      }
    }
  } else {
    for (var i = 0; i < pixels.length; i++) {
      pixels[i] = rng.nextBool() ? 1 : 0;
    }
  }
  return BinaryMask(pixels: pixels, width: width, height: height);
}

Iterable<BinaryMask> _shrinkMask(BinaryMask mask) sync* {
  if (mask.width > 1) {
    final newW = max(1, mask.width ~/ 2);
    final pixels = Uint8List(newW * mask.height);
    for (var y = 0; y < mask.height; y++) {
      pixels.setRange(
        y * newW,
        (y + 1) * newW,
        mask.pixels,
        y * mask.width,
      );
    }
    yield BinaryMask(pixels: pixels, width: newW, height: mask.height);
  }
  if (mask.height > 1) {
    final newH = max(1, mask.height ~/ 2);
    yield BinaryMask(
      pixels: Uint8List.fromList(mask.pixels.sublist(0, mask.width * newH)),
      width: mask.width,
      height: newH,
    );
  }
}

typedef _PlacementCase = ({
  BinaryMask mask,
  int canvasWidth,
  int canvasHeight,
  int left,
  int top,
});

/// Exact 78-byte witness from `PBT_SEED=20261208 PBT_RUNS=250 PBT_TRIAL=137`:
/// valid 2x2 PNG with byte 15 mutated (`IHDR` -> `IHDh`), causing `PngDecoder`
/// to skip the header chunk and emit an `Image(0, 0)` buffer.
final Uint8List _missingIhdrZeroDimPngWitness = Uint8List.fromList(const [
  137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 104,
  0, 0, 0, 2, 0, 0, 0, 2, 8, 6, 0, 0, 0, 114, 182, 13,
  36, 0, 0, 0, 21, 73, 68, 65, 84, 120, 1, 99, 249, 15, 4, 140,
  140, 140, 12, 44, 32, 2, 200, 102, 0, 0, 71, 112, 7, 8, 58, 166,
  73, 150, 0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130,
]);

int _crc32(List<int> bytes) {
  var crc = 0xFFFFFFFF;
  for (final byte in bytes) {
    crc ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      crc = (crc & 1) != 0 ? (crc >>> 1) ^ 0xEDB88320 : crc >>> 1;
    }
  }
  return (crc ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// Patches IHDR width/height on a valid PNG and updates its IEEE CRC-32 so
/// `PngDecoder.startDecode` accepts the chunk header checksum and exercises
/// dimension validation directly.
Uint8List _pngWithIhdrDimensions(Uint8List basePng, int width, int height) {
  final copy = Uint8List.fromList(basePng);
  final view = ByteData.sublistView(copy);
  view.setUint32(16, width, Endian.big);
  view.setUint32(20, height, Endian.big);
  final crc = _crc32(copy.sublist(12, 29));
  view.setUint32(29, crc, Endian.big);
  return copy;
}

void main() {
  group('BinaryMaskCodec properties', () {
    test('encode/decode round-trips arbitrary binary masks losslessly', () {
      checkProperty<BinaryMask>(
        description: 'BinaryMaskCodec lossless PNG round-trip',
        pinnedExamples: [
          BinaryMask(pixels: Uint8List.fromList([0]), width: 1, height: 1),
          BinaryMask(pixels: Uint8List.fromList([1]), width: 1, height: 1),
          BinaryMask(pixels: Uint8List(17), width: 17, height: 1),
          BinaryMask(
            pixels: Uint8List.fromList(List.filled(17, 1)),
            width: 1,
            height: 17,
          ),
          BinaryMask(
            pixels: Uint8List.fromList([
              1, 0, 0, 1,
              0, 0, 0, 0,
              0, 0, 0, 0,
              1, 0, 0, 1,
            ]),
            width: 4,
            height: 4,
          ),
        ],
        generate: _genMask,
        shrink: _shrinkMask,
        formatValue: (m) =>
            'BinaryMask(${m.width}x${m.height}, set=${m.pixels.where((v) => v == 1).length})',
        runs: 80,
        property: (mask) {
          final opaque = BinaryMaskCodec.toOpaqueImage(mask);
          expect(opaque.width, equals(mask.width));
          expect(opaque.height, equals(mask.height));
          for (var y = 0; y < mask.height; y++) {
            for (var x = 0; x < mask.width; x++) {
              final pixel = opaque.getPixel(x, y);
              final expectedChannel = mask.pixels[mask.indexOf(x, y)] == 1
                  ? 255
                  : 0;
              expect(pixel.r.toInt(), equals(expectedChannel));
              expect(pixel.g.toInt(), equals(expectedChannel));
              expect(pixel.b.toInt(), equals(expectedChannel));
              expect(pixel.a.toInt(), equals(255));
            }
          }

          final encoded = BinaryMaskCodec.encode(mask);
          final decoded = BinaryMaskCodec.decode(encoded);
          expect(decoded, isNotNull);
          expect(decoded!.width, equals(mask.width));
          expect(decoded.height, equals(mask.height));
          expect(decoded.pixels, equals(mask.pixels));
          expect(decoded.pixels.every((v) => v == 0 || v == 1), isTrue);
        },
      );
    });

    test(
      'isMaskedPixel satisfies exact threshold, monotonicity, RGB symmetry, and fromImage idempotency',
      () {
        checkProperty<({int r, int g, int b, int a})>(
          description: 'BinaryMaskCodec.isMaskedPixel threshold and monotonicity',
          pinnedExamples: const [
            (r: 0, g: 0, b: 0, a: 0),
            (r: 255, g: 255, b: 255, a: BinaryMaskCodec.alphaThreshold),
            (r: 255, g: 255, b: 255, a: BinaryMaskCodec.alphaThreshold + 1),
            (r: BinaryMaskCodec.colorThreshold - 1, g: 0, b: 0, a: 255),
            (r: BinaryMaskCodec.colorThreshold, g: 0, b: 0, a: 255),
            (r: 0, g: BinaryMaskCodec.colorThreshold, b: 0, a: 255),
            (r: 0, g: 0, b: BinaryMaskCodec.colorThreshold, a: 255),
          ],
          generate: (rng, size) => (
            r: rng.nextInt(256),
            g: rng.nextInt(256),
            b: rng.nextInt(256),
            a: rng.nextInt(256),
          ),
          runs: 150,
          property: (rgba) {
            final image = img.Image(width: 2, height: 1, numChannels: 4);
            image.setPixelRgba(0, 0, rgba.r, rgba.g, rgba.b, rgba.a);
            // Permuted RGB channels in pixel (1, 0)
            image.setPixelRgba(1, 0, rgba.b, rgba.r, rgba.g, rgba.a);

            final expected =
                rgba.a > BinaryMaskCodec.alphaThreshold &&
                max(rgba.r, max(rgba.g, rgba.b)) >=
                    BinaryMaskCodec.colorThreshold;

            final p0 = image.getPixel(0, 0);
            final p1 = image.getPixel(1, 0);
            expect(BinaryMaskCodec.isMaskedPixel(p0), equals(expected));
            // RGB channel permutation invariance.
            expect(BinaryMaskCodec.isMaskedPixel(p1), equals(expected));

            // Monotonicity: raising alpha or color never turns true -> false.
            if (expected) {
              final brighter = img.Image(width: 1, height: 1, numChannels: 4)
                ..setPixelRgba(
                  0,
                  0,
                  min(255, rgba.r + 1),
                  min(255, rgba.g + 1),
                  min(255, rgba.b + 1),
                  min(255, rgba.a + 1),
                );
              expect(
                BinaryMaskCodec.isMaskedPixel(brighter.getPixel(0, 0)),
                isTrue,
              );
            }

            // Idempotency through fromImage -> encode -> decode.
            final mask = BinaryMaskCodec.fromImage(image);
            final redecoded = BinaryMaskCodec.decode(
              BinaryMaskCodec.encode(mask),
            );
            expect(redecoded, isNotNull);
            expect(redecoded!.pixels, equals(mask.pixels));
          },
        );
      },
    );

    test('BinaryMask.placedIn preserves geometry and conserves contained pixels', () {
      checkProperty<_PlacementCase>(
        description: 'BinaryMask.placedIn coordinate mapping and conservation',
        pinnedExamples: [
          (
            mask: BinaryMask(
              pixels: Uint8List.fromList([1, 1, 1, 1]),
              width: 2,
              height: 2,
            ),
            canvasWidth: 4,
            canvasHeight: 4,
            left: -1,
            top: -1,
          ),
          (
            mask: BinaryMask(
              pixels: Uint8List.fromList([1, 0, 0, 1]),
              width: 2,
              height: 2,
            ),
            canvasWidth: 4,
            canvasHeight: 4,
            left: 10,
            top: 10,
          ),
        ],
        generate: (rng, size) {
          final mask = _genMask(rng, min(size, 40));
          final cw = 1 + rng.nextInt(16);
          final ch = 1 + rng.nextInt(16);
          final left = rng.nextInt(cw + mask.width + 4) - mask.width - 2;
          final top = rng.nextInt(ch + mask.height + 4) - mask.height - 2;
          return (
            mask: mask,
            canvasWidth: cw,
            canvasHeight: ch,
            left: left,
            top: top,
          );
        },
        runs: 100,
        property: (c) {
          final placed = c.mask.placedIn(
            canvasWidth: c.canvasWidth,
            canvasHeight: c.canvasHeight,
            left: c.left,
            top: c.top,
          );
          expect(placed.width, equals(c.canvasWidth));
          expect(placed.height, equals(c.canvasHeight));

          var expectedSum = 0;
          var actualSum = 0;
          for (var cy = 0; cy < c.canvasHeight; cy++) {
            for (var cx = 0; cx < c.canvasWidth; cx++) {
              final sx = cx - c.left;
              final sy = cy - c.top;
              final inBounds =
                  sx >= 0 &&
                  sx < c.mask.width &&
                  sy >= 0 &&
                  sy < c.mask.height;
              final expectedPixel = inBounds
                  ? c.mask.pixels[c.mask.indexOf(sx, sy)]
                  : 0;
              final actualPixel = placed.pixels[placed.indexOf(cx, cy)];
              expect(actualPixel, equals(expectedPixel));
              expectedSum += expectedPixel;
              actualSum += actualPixel;
            }
          }
          expect(actualSum, equals(expectedSum));

          final fullyInside =
              c.left >= 0 &&
              c.top >= 0 &&
              c.left + c.mask.width <= c.canvasWidth &&
              c.top + c.mask.height <= c.canvasHeight;
          if (fullyInside) {
            final originalSum = c.mask.pixels.fold<int>(0, (a, b) => a + b);
            expect(actualSum, equals(originalSum));
          }
        },
      );

      expect(
        () => BinaryMask(pixels: Uint8List(4), width: 0, height: 2),
        throwsArgumentError,
      );
      expect(
        () => BinaryMask(pixels: Uint8List(4), width: 2, height: 0),
        throwsArgumentError,
      );
      expect(
        () => BinaryMask(pixels: Uint8List(3), width: 2, height: 2),
        throwsArgumentError,
      );
    });

    test('decode never crashes on malformed, truncated, or fuzzed byte payloads', () {
      final validPng = BinaryMaskCodec.encode(
        BinaryMask(
          pixels: Uint8List.fromList([1, 0, 0, 1]),
          width: 2,
          height: 2,
        ),
      );
      final corruptLengthPng = Uint8List.fromList(validPng);
      if (corruptLengthPng.length > 16) {
        corruptLengthPng[8] = 0xFF;
        corruptLengthPng[9] = 0xFF;
        corruptLengthPng[10] = 0xFF;
        corruptLengthPng[11] = 0xFF;
      }

      final zeroWidthPng = _pngWithIhdrDimensions(validPng, 0, 2);
      final zeroHeightPng = _pngWithIhdrDimensions(validPng, 2, 0);
      final zeroBothPng = _pngWithIhdrDimensions(validPng, 0, 0);
      final oversizedWidthPng = _pngWithIhdrDimensions(
        validPng,
        BinaryMaskCodec.maxDimension + 1,
        1,
      );
      final oversizedHeightPng = _pngWithIhdrDimensions(
        validPng,
        1,
        BinaryMaskCodec.maxDimension + 1,
      );
      final oversizedPixelCountPng = _pngWithIhdrDimensions(
        validPng,
        10000,
        10000,
      );
      final extremeBombPng = _pngWithIhdrDimensions(
        validPng,
        0x7FFFFFFF,
        0x7FFFFFFF,
      );
      final negativePnm = Uint8List.fromList('P5 -4 -4\n255\n'.codeUnits);
      final oversizedPnm = Uint8List.fromList('P5 20000 20000\n255\n'.codeUnits);

      checkProperty<Uint8List>(
        description: 'BinaryMaskCodec.decode crash-freedom on corrupt bytes',
        pinnedExamples: [
          Uint8List(0),
          Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
          Uint8List.fromList(validPng.sublist(0, validPng.length ~/ 2)),
          Uint8List.fromList(validPng.sublist(0, validPng.length - 1)),
          corruptLengthPng,
          Uint8List.fromList(List.filled(64, 0xFF)),
          _missingIhdrZeroDimPngWitness,
          zeroWidthPng,
          zeroHeightPng,
          zeroBothPng,
          oversizedWidthPng,
          oversizedHeightPng,
          oversizedPixelCountPng,
          extremeBombPng,
          negativePnm,
          oversizedPnm,
        ],
        generate: (rng, size) {
          final mode = rng.nextInt(4);
          if (mode == 0) {
            // Random truncation of valid PNG
            final cut = rng.nextInt(validPng.length);
            return Uint8List.fromList(validPng.sublist(0, cut));
          }
          if (mode == 1) {
            // Bit-flipped valid PNG
            final copy = Uint8List.fromList(validPng);
            final flips = 1 + rng.nextInt(6);
            for (var i = 0; i < flips; i++) {
              copy[rng.nextInt(copy.length)] = rng.nextInt(256);
            }
            return copy;
          }
          if (mode == 2) {
            // PNG magic header + random junk
            final len = 8 + rng.nextInt(96);
            final bytes = Uint8List(len);
            bytes.setRange(0, 8, const [
              0x89,
              0x50,
              0x4E,
              0x47,
              0x0D,
              0x0A,
              0x1A,
              0x0A,
            ]);
            for (var i = 8; i < len; i++) {
              bytes[i] = rng.nextInt(256);
            }
            return bytes;
          }
          final len = rng.nextInt(128);
          return Uint8List.fromList(
            List.generate(len, (_) => rng.nextInt(256)),
          );
        },
        formatValue: (bytes) =>
            'Uint8List(len=${bytes.length}, head=${bytes.take(12).toList()})',
        runs: 100,
        property: (bytes) {
          final decoded = BinaryMaskCodec.decode(bytes);
          if (decoded != null) {
            expect(decoded.width, greaterThan(0));
            expect(decoded.height, greaterThan(0));
            expect(decoded.pixels.length, equals(decoded.width * decoded.height));
            expect(decoded.pixels.every((v) => v == 0 || v == 1), isTrue);
          }
        },
      );
    });

    test(
      'decode returns null on missing-IHDR, zero-dimension, and oversized-dimension payloads',
      () {
        final validPng = BinaryMaskCodec.encode(
          BinaryMask(
            pixels: Uint8List.fromList([1, 0, 0, 1]),
            width: 2,
            height: 2,
          ),
        );
        // Self-check: IHDR CRC helper reproduces valid PNG verbatim.
        expect(_pngWithIhdrDimensions(validPng, 2, 2), equals(validPng));

        // Pinned 78-byte witness from PBT_SEED=20261208 PBT_RUNS=250 PBT_TRIAL=137.
        expect(_missingIhdrZeroDimPngWitness.length, equals(78));
        expect(BinaryMaskCodec.decode(_missingIhdrZeroDimPngWitness), isNull);

        // Zero-dimension PNG headers with valid IHDR CRC.
        expect(
          BinaryMaskCodec.decode(_pngWithIhdrDimensions(validPng, 0, 2)),
          isNull,
        );
        expect(
          BinaryMaskCodec.decode(_pngWithIhdrDimensions(validPng, 2, 0)),
          isNull,
        );
        expect(
          BinaryMaskCodec.decode(_pngWithIhdrDimensions(validPng, 0, 0)),
          isNull,
        );

        // Oversized-dimension and pixel-budget-exceeding PNG headers with valid IHDR CRC.
        expect(
          BinaryMaskCodec.decode(
            _pngWithIhdrDimensions(
              validPng,
              BinaryMaskCodec.maxDimension + 1,
              1,
            ),
          ),
          isNull,
        );
        expect(
          BinaryMaskCodec.decode(
            _pngWithIhdrDimensions(
              validPng,
              1,
              BinaryMaskCodec.maxDimension + 1,
            ),
          ),
          isNull,
        );
        expect(
          BinaryMaskCodec.decode(_pngWithIhdrDimensions(validPng, 10000, 10000)),
          isNull,
        );
        expect(
          BinaryMaskCodec.decode(
            _pngWithIhdrDimensions(validPng, 0x7FFFFFFF, 0x7FFFFFFF),
          ),
          isNull,
        );

        // Malformed non-PNG dimension headers.
        expect(
          BinaryMaskCodec.decode(Uint8List.fromList('P5 -4 -4\n255\n'.codeUnits)),
          isNull,
        );
        expect(
          BinaryMaskCodec.decode(
            Uint8List.fromList('P5 20000 20000\n255\n'.codeUnits),
          ),
          isNull,
        );

        // Direct fromImage guards against empty or zero-dimension images.
        expect(
          () => BinaryMaskCodec.fromImage(img.Image.empty()),
          throwsArgumentError,
        );
        expect(
          () => BinaryMaskCodec.fromImage(img.Image(width: 0, height: 0)),
          throwsArgumentError,
        );
      },
    );
  });
}
