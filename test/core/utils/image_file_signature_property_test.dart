import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/utils/image_file_signature.dart';

import '../../helpers/pbt/pbt.dart';

const _pngMagic = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
const _jpegMagic = [0xFF, 0xD8, 0xFF];
const _gif87aMagic = [0x47, 0x49, 0x46, 0x38, 0x37, 0x61];
const _gif89aMagic = [0x47, 0x49, 0x46, 0x38, 0x39, 0x61];
const _bmpMagic = [0x42, 0x4D];
const _validExtensions = {'.png', '.jpg', '.webp', '.gif', '.bmp'};

Uint8List _webpHeader(List<int> riffSize, [List<int> tail = const []]) =>
    Uint8List.fromList([
      0x52, 0x49, 0x46, 0x46, // RIFF
      ...riffSize,
      0x57, 0x45, 0x42, 0x50, // WEBP
      ...tail,
    ]);

/// Independent specification of supported magic headers for differential checks.
String? _referenceDetect(Uint8List b) {
  bool hasPrefix(List<int> sig) {
    if (b.length < sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (b[i] != sig[i]) return false;
    }
    return true;
  }

  if (hasPrefix(_pngMagic)) return '.png';
  if (hasPrefix(_jpegMagic)) return '.jpg';
  if (b.length >= 12 &&
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    return '.webp';
  }
  if (hasPrefix(_gif87aMagic) || hasPrefix(_gif89aMagic)) return '.gif';
  if (hasPrefix(_bmpMagic)) return '.bmp';
  return null;
}

typedef _FormatSample = ({
  String expectedExt,
  Uint8List header,
  Uint8List tail,
});

void main() {
  group('detectImageExtensionFromHeader properties', () {
    test('recognizes every supported magic header regardless of trailing payload', () {
      checkProperty<_FormatSample>(
        description: 'valid magic headers are suffix-invariant',
        pinnedExamples: [
          (
            expectedExt: '.png',
            header: Uint8List.fromList(_pngMagic),
            tail: Uint8List(0),
          ),
          (
            expectedExt: '.jpg',
            header: Uint8List.fromList(_jpegMagic),
            tail: Uint8List(0),
          ),
          (
            expectedExt: '.webp',
            header: _webpHeader(const [0, 0, 0, 0]),
            tail: Uint8List(0),
          ),
          (
            expectedExt: '.webp',
            header: _webpHeader(const [0xFF, 0xFF, 0xFF, 0xFF]),
            tail: Uint8List(0),
          ),
          (
            expectedExt: '.gif',
            header: Uint8List.fromList(_gif87aMagic),
            tail: Uint8List(0),
          ),
          (
            expectedExt: '.gif',
            header: Uint8List.fromList(_gif89aMagic),
            tail: Uint8List(0),
          ),
          (
            expectedExt: '.bmp',
            header: Uint8List.fromList(_bmpMagic),
            tail: Uint8List(0),
          ),
        ],
        generate: (rng, size) {
          final tail = Uint8List.fromList(
            List.generate(rng.nextInt(1 + size * 3), (_) => rng.nextInt(256)),
          );
          final format = rng.nextInt(6);
          return switch (format) {
            0 => (
              expectedExt: '.png',
              header: Uint8List.fromList(_pngMagic),
              tail: tail,
            ),
            1 => (
              expectedExt: '.jpg',
              header: Uint8List.fromList(_jpegMagic),
              tail: tail,
            ),
            2 => (
              expectedExt: '.webp',
              header: _webpHeader(
                List.generate(4, (_) => rng.nextInt(256)),
              ),
              tail: tail,
            ),
            3 => (
              expectedExt: '.gif',
              header: Uint8List.fromList(_gif87aMagic),
              tail: tail,
            ),
            4 => (
              expectedExt: '.gif',
              header: Uint8List.fromList(_gif89aMagic),
              tail: tail,
            ),
            _ => (
              expectedExt: '.bmp',
              header: Uint8List.fromList(_bmpMagic),
              tail: tail,
            ),
          };
        },
        runs: 150,
        property: (sample) {
          final combined = Uint8List(sample.header.length + sample.tail.length)
            ..setRange(0, sample.header.length, sample.header)
            ..setRange(
              sample.header.length,
              sample.header.length + sample.tail.length,
              sample.tail,
            );
          final snapshot = Uint8List.fromList(combined);
          expect(
            detectImageExtensionFromHeader(combined),
            equals(sample.expectedExt),
          );
          // Input buffer is never mutated.
          expect(combined, equals(snapshot));
        },
      );
    });

    test('every strict prefix truncation of every valid magic header returns null', () {
      final headers = <Uint8List>[
        Uint8List.fromList(_pngMagic),
        Uint8List.fromList(_jpegMagic),
        _webpHeader(const [0x12, 0x34, 0x56, 0x78]),
        Uint8List.fromList(_gif87aMagic),
        Uint8List.fromList(_gif89aMagic),
        Uint8List.fromList(_bmpMagic),
      ];
      for (final header in headers) {
        for (var cut = 0; cut < header.length; cut++) {
          final prefix = Uint8List.fromList(header.sublist(0, cut));
          expect(
            detectImageExtensionFromHeader(prefix),
            isNull,
            reason: 'strict prefix of len $cut from ${header.take(4)} must be null',
          );
        }
      }
    });

    test(
      'mutating any required magic byte rejects the format (and non-WEBP RIFF is rejected)',
      () {
        checkProperty<({Uint8List bytes, int mutateIndex, int newValue})>(
          description: 'single-byte magic mutation sensitivity',
          pinnedExamples: [
            // RIFF....WAVE must not be detected as .webp
            (
              bytes: Uint8List.fromList([
                0x52, 0x49, 0x46, 0x46,
                0x00, 0x00, 0x00, 0x00,
                0x57, 0x41, 0x56, 0x45,
              ]),
              mutateIndex: 9,
              newValue: 0x41,
            ),
            // GIF88a must not be detected as .gif
            (
              bytes: Uint8List.fromList(_gif87aMagic),
              mutateIndex: 4,
              newValue: 0x38,
            ),
          ],
          generate: (rng, size) {
            final format = rng.nextInt(5);
            final header = switch (format) {
              0 => Uint8List.fromList(_pngMagic),
              1 => Uint8List.fromList(_jpegMagic),
              2 => _webpHeader(List.generate(4, (_) => rng.nextInt(256))),
              3 => Uint8List.fromList(
                rng.nextBool() ? _gif87aMagic : _gif89aMagic,
              ),
              _ => Uint8List.fromList(_bmpMagic),
            };
            final requiredIndices = format == 2
                ? const [0, 1, 2, 3, 8, 9, 10, 11]
                : List<int>.generate(header.length, (i) => i);
            final idx = requiredIndices[rng.nextInt(requiredIndices.length)];
            var newVal = rng.nextInt(256);
            // Ensure mutation actually changes the required byte (and for GIF byte 4,
            // doesn't just flip between 0x37 and 0x39).
            while (newVal == header[idx] ||
                (format == 3 && idx == 4 && (newVal == 0x37 || newVal == 0x39))) {
              newVal = (newVal + 1) & 0xFF;
            }
            return (bytes: header, mutateIndex: idx, newValue: newVal);
          },
          runs: 150,
          property: (sample) {
            final mutated = Uint8List.fromList(sample.bytes);
            mutated[sample.mutateIndex] = sample.newValue;
            expect(
              detectImageExtensionFromHeader(mutated),
              equals(_referenceDetect(mutated)),
            );
          },
        );
      },
    );

    test('random and corrupt byte buffers never crash and always match codomain', () {
      checkProperty<Uint8List>(
        description: 'detectImageExtensionFromHeader crash-freedom and exactness',
        pinnedExamples: [
          Uint8List(0),
          Uint8List.fromList([0x00]),
          Uint8List.fromList([0xFF, 0xD8]),
          Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x38, 0x61]), // GIF88a
          Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x62]), // GIF89b
          Uint8List.fromList([
            0x52, 0x49, 0x46, 0x46,
            1, 2, 3, 4,
            0x41, 0x56, 0x49, 0x20, // AVI
          ]),
        ],
        generate: (rng, size) {
          final len = rng.nextInt(1 + size * 2);
          return Uint8List.fromList(
            List.generate(len, (_) => rng.nextInt(256)),
          );
        },
        formatValue: (b) => 'Uint8List(len=${b.length}, head=${b.take(12).toList()})',
        runs: 200,
        property: (bytes) {
          final result = detectImageExtensionFromHeader(bytes);
          if (result != null) {
            expect(_validExtensions, contains(result));
          }
          expect(result, equals(_referenceDetect(bytes)));
        },
      );
    });
  });
}
