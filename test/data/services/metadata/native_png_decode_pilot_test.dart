import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/services/metadata/image_metadata_container_codec.dart';
import 'package:nai_launcher/data/services/metadata/image_metadata_parser_service.dart';
import 'package:nai_png_codec/nai_png_codec.dart';

import '../../../helpers/stealth_png_fixture.dart';

void main() {
  tearDown(() {
    debugDisableNativePngDecode = false;
  });

  group('nai_png_codec native RGBA8 decode parity vs package:image', () {
    test('matches straight RGBA8 pixel-for-pixel across all alpha values', () {
      final image = img.Image(width: 23, height: 17, numChannels: 4);
      const alphaSamples = [0, 1, 2, 63, 127, 128, 254, 255];
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          image.setPixelRgba(
            x,
            y,
            (x * 11 + y * 5) & 0xFF,
            (x * 7 + y * 13) & 0xFF,
            (x * 3 + y * 17) & 0xFF,
            alphaSamples[(x + y) % alphaSamples.length],
          );
        }
      }
      final bytes = Uint8List.fromList(img.encodePng(image));
      _expectPixelExactMatch(bytes, label: 'straight RGBA8');
    });

    test('matches opaque RGB, grayscale, and grayscale+alpha pixel-for-pixel', () {
      for (final (label, channels) in [
        ('opaque grayscale', 1),
        ('grayscale+alpha', 2),
        ('opaque RGB', 3),
      ]) {
        final image = img.Image(width: 19, height: 13, numChannels: channels);
        for (var y = 0; y < image.height; y++) {
          for (var x = 0; x < image.width; x++) {
            final r = (x * 13 + y * 7) & 0xFF;
            final g = (x * 5 + y * 19) & 0xFF;
            final b = (x * 17 + y * 3) & 0xFF;
            final a = (x * 23 + y * 11) & 0xFF;
            if (channels == 1) {
              image.setPixelR(x, y, r);
            } else if (channels == 2) {
              image.setPixelRgba(x, y, r, a, 0, a);
            } else {
              image.setPixelRgb(x, y, r, g, b);
            }
          }
        }
        final bytes = Uint8List.fromList(img.encodePng(image));
        _expectPixelExactMatch(bytes, label: label);
      }
    });

    test('matches grayscale + tRNS pixel-for-pixel', () {
      final image = img.Image(width: 19, height: 13, numChannels: 1);
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          final gray = (x + y) % 5 == 0 ? 42 : ((x * 11 + y * 9) % 250);
          image.setPixelR(x, y, gray);
        }
      }
      final base = Uint8List.fromList(img.encodePng(image));
      final withTrns = _insertChunkBeforeIdat(
        base,
        'tRNS',
        Uint8List.fromList([0x00, 42]),
      );

      final decoded = _expectPixelExactMatch(withTrns, label: 'grayscale+tRNS');
      // Verify the transparent key gray=42 actually decoded to alpha 0, others 255.
      expect(decoded.bytes[3], 0);
      expect(decoded.bytes[4 + 3], 255);
    });

    test('matches RGB + tRNS pixel-for-pixel', () {
      final image = img.Image(width: 19, height: 13, numChannels: 3);
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          if ((x + y) % 4 == 0) {
            image.setPixelRgb(x, y, 12, 34, 56);
          } else {
            image.setPixelRgb(
              x,
              y,
              (x * 13 + 1) & 0xFF,
              (y * 17 + 2) & 0xFF,
              (x * 5 + y * 7 + 3) & 0xFF,
            );
          }
        }
      }
      final base = Uint8List.fromList(img.encodePng(image));
      final withTrns = _insertChunkBeforeIdat(
        base,
        'tRNS',
        Uint8List.fromList([0, 12, 0, 34, 0, 56]),
      );

      final decoded = _expectPixelExactMatch(withTrns, label: 'RGB+tRNS');
      expect(decoded.bytes.sublist(0, 4), [12, 34, 56, 0]);
      expect(decoded.bytes[4 + 3], 255);
    });

    test('matches palette + tRNS pixel-for-pixel including implicit opaque entries', () {
      final palette = img.PaletteUint8(6, 3)
        ..setRgb(0, 255, 0, 0)
        ..setRgb(1, 0, 255, 0)
        ..setRgb(2, 0, 0, 255)
        ..setRgb(3, 255, 255, 0)
        ..setRgb(4, 0, 255, 255)
        ..setRgb(5, 255, 0, 255);
      final image = img.Image(
        width: 18,
        height: 12,
        numChannels: 3,
        palette: palette,
      );
      for (var y = 0; y < image.height; y++) {
        for (var x = 0; x < image.width; x++) {
          image.setPixelIndex(x, y, (x + y * 3) % 6);
        }
      }
      final base = Uint8List.fromList(img.encodePng(image));
      // Supply 4 alpha entries for a 6-color palette; indices 4 and 5 default to 255.
      final withTrns = _insertChunkBeforeIdat(
        base,
        'tRNS',
        Uint8List.fromList([0, 1, 128, 254]),
      );

      final decoded = _expectPixelExactMatch(withTrns, label: 'palette+tRNS');
      expect(decoded.bytes.sublist(0, 4), [255, 0, 0, 0]);
      expect(decoded.bytes.sublist(4, 8), [0, 255, 0, 1]);
      expect(decoded.bytes.sublist(8, 12), [0, 0, 255, 128]);
      expect(decoded.bytes.sublist(12, 16), [255, 255, 0, 254]);
      expect(decoded.bytes.sublist(16, 20), [0, 255, 255, 255]);
      expect(decoded.bytes.sublist(20, 24), [255, 0, 255, 255]);
    });

    test('declines 16-bit PNG cleanly so caller falls back to package:image', () {
      final image16 = img.Image(
        width: 6,
        height: 4,
        numChannels: 4,
        format: img.Format.uint16,
      );
      for (var y = 0; y < 4; y++) {
        for (var x = 0; x < 6; x++) {
          image16.setPixelRgba(x, y, 30000 + x, 40000 + y, 50000, 65535);
        }
      }
      final bytes16 = Uint8List.fromList(img.encodePng(image16));

      expect(tryDecodePngRgba(bytes16), isNull);

      var fallbackCalled = false;
      final viaFallback = tryDecodePngRgba(
        bytes16,
        fallback: (input) {
          fallbackCalled = true;
          final dartDecoded = img.decodePng(input)!;
          return DecodedPngRgba(
            width: dartDecoded.width,
            height: dartDecoded.height,
            bytes: dartDecoded.convert(numChannels: 4).getBytes(
              order: img.ChannelOrder.rgba,
            ),
          );
        },
      );
      expect(fallbackCalled, isTrue);
      expect(viaFallback, isNotNull);
      expect(viaFallback!.width, 6);
      expect(viaFallback.height, 4);
    });

    test('declines APNG (acTL chunk) cleanly instead of flattening animation', () {
      final first = img.Image(width: 4, height: 4, numChannels: 4)
        ..frameDuration = 100
        ..loopCount = 0;
      first.clear(img.ColorRgba8(10, 20, 30, 255));
      final second = img.Image(width: 4, height: 4, numChannels: 4)
        ..frameDuration = 100;
      second.clear(img.ColorRgba8(40, 50, 60, 255));
      first.addFrame(second);
      final apngBytes = Uint8List.fromList(img.encodePng(first));

      expect(tryDecodePngRgba(apngBytes), isNull);

      var fallbackCalled = false;
      decodePngRgbaWith<void>(
        apngBytes,
        onDecoded: (_, _, _) => fail('APNG must not decode via still libspng'),
        onFallback: () => fallbackCalled = true,
      );
      expect(fallbackCalled, isTrue);
    });

    test('rejects malformed, truncated, and over-limit PNG inputs explicitly', () {
      final valid = Uint8List.fromList(
        img.encodePng(img.Image(width: 8, height: 8, numChannels: 4)),
      );
      final missingIend = Uint8List.sublistView(valid, 0, valid.length - 12);
      final truncatedMid = Uint8List.sublistView(valid, 0, valid.length ~/ 2);
      final badCrc = Uint8List.fromList(valid);
      // Flip a bit in the IDAT CRC (4 bytes before IEND).
      badCrc[badCrc.length - 13] ^= 0x01;

      final malformedCases = <String, Uint8List>{
        'empty': Uint8List(0),
        'non-png': Uint8List.fromList(const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
        'truncated header': Uint8List.sublistView(valid, 0, 12),
        'truncated mid-IDAT': truncatedMid,
        'missing IEND': missingIend,
        'bad IDAT CRC': badCrc,
      };

      for (final entry in malformedCases.entries) {
        expect(
          () => tryDecodePngRgba(entry.value),
          throwsFormatException,
          reason: entry.key,
        );
      }

      // Header-only 4097x4096 PNG must be rejected by maxPixels before pixel allocation.
      final oversizedHeader = _headerOnlyPng(4097, 4096);
      expect(
        () => tryDecodePngRgba(oversizedHeader, maxPixels: 4096 * 4096),
        throwsFormatException,
      );
    });

    test('falls back cleanly when native library is unavailable (CLI VM)', () {
      final valid = Uint8List.fromList(
        img.encodePng(img.Image(width: 4, height: 4, numChannels: 4)),
      );
      debugDisableNativePngDecode = true;

      var fallbackCalled = false;
      final res = tryDecodePngRgba(
        valid,
        fallback: (input) {
          fallbackCalled = true;
          final d = img.decodePng(input)!;
          return DecodedPngRgba(
            width: d.width,
            height: d.height,
            bytes: d.getBytes(order: img.ChannelOrder.rgba),
          );
        },
      );
      expect(fallbackCalled, isTrue);
      expect(res, isNotNull);
      expect(res!.width, 4);
      expect(res.height, 4);
    });
  });

  group('ImageMetadataParserService single-consumer libspng stealth pilot', () {
    late ImageMetadataParserService parser;

    setUp(() {
      parser = ImageMetadataParserService();
    });

    test('matches pure-Dart stealth extraction on RGBA8 PNG', () async {
      final stealthBytes = await stealthOnlyNovelAiPng(
        '1girl, native_libspng_stealth_parity',
      );

      final nativeResult = parser.parseFromPng(stealthBytes);
      expect(nativeResult.success, isTrue, reason: nativeResult.errorMessage);
      expect(nativeResult.sourceFormat, 'NovelAI stealth_pngcomp');
      expect(
        nativeResult.metadata?.prompt,
        '1girl, native_libspng_stealth_parity',
      );

      debugDisableNativePngDecode = true;
      final fallbackResult = parser.parseFromPng(stealthBytes);
      expect(fallbackResult.success, isTrue);
      expect(fallbackResult.sourceFormat, nativeResult.sourceFormat);
      expect(fallbackResult.metadata?.prompt, nativeResult.metadata?.prompt);
      expect(fallbackResult.rawData, nativeResult.rawData);
    });

    test('extracts stealth metadata from palette + tRNS PNG via native SPNG_DECODE_TRNS', () {
      final paletteStealth = _buildPaletteTrnsStealthPng(
        jsonEncode({
          'prompt': '1girl, palette_trns_stealth_ok',
          'uc': 'lowres',
          'steps': 28,
          'seed': 4242,
          'scale': 5.0,
        }),
      );

      // Verify both native libspng and pure-Dart fallback extract the exact same metadata.
      final nativeResult = parser.parseFromPng(paletteStealth);
      expect(nativeResult.success, isTrue, reason: nativeResult.errorMessage);
      expect(nativeResult.sourceFormat, 'NovelAI stealth_pngcomp');
      expect(nativeResult.metadata?.prompt, '1girl, palette_trns_stealth_ok');
      expect(nativeResult.metadata?.seed, 4242);

      final dartText = ImageMetadataContainerCodec.extractStealthMetadataText(
        paletteStealth,
      );
      expect(nativeResult.rawData, dartText);
    });

    test('falls back cleanly for 16-bit stealth PNG and APNG stealth frame 0', () {
      final payload = jsonEncode({
        'prompt': '1girl, fallback_16bit_stealth',
        'uc': '',
        'steps': 20,
        'seed': 1616,
        'scale': 5.0,
      });

      final png16 = _build16BitStealthPng(payload);
      final res16 = parser.parseFromPng(png16);
      expect(res16.success, isTrue, reason: res16.errorMessage);
      expect(res16.metadata?.prompt, '1girl, fallback_16bit_stealth');

      final apng = _buildApngStealth(
        jsonEncode({
          'prompt': '1girl, fallback_apng_stealth',
          'uc': '',
          'steps': 20,
          'seed': 2424,
          'scale': 5.0,
        }),
      );
      final resApng = parser.parseFromPng(apng);
      expect(resApng.success, isTrue, reason: resApng.errorMessage);
      expect(resApng.metadata?.prompt, '1girl, fallback_apng_stealth');
    });

    test('handles plain RGBA8 PNG without stealth metadata cleanly and never invokes fallback', () {
      final plain = img.Image(width: 32, height: 32, numChannels: 4);
      plain.clear(img.ColorRgba8(100, 150, 200, 254));
      final bytes = Uint8List.fromList(img.encodePng(plain));

      var fallbackCalled = false;
      final decodedText = decodePngRgbaWith<String?>(
        bytes,
        onDecoded: (_, _, _) => null,
        onFallback: () {
          fallbackCalled = true;
          return null;
        },
      );
      expect(decodedText, isNull);
      expect(fallbackCalled, isFalse);

      final parsed = parser.parseFromPng(bytes);
      expect(parsed.success, isFalse);
    });

    test('handles malformed and truncated PNGs without throwing', () {
      final valid = Uint8List.fromList(
        img.encodePng(img.Image(width: 8, height: 8, numChannels: 4)),
      );
      final truncated = Uint8List.sublistView(valid, 0, valid.length - 12);
      final parsed = parser.parseStealthFromImageBytes(truncated);
      expect(parsed.success, isFalse);
    });
  });
}

DecodedPngRgba _expectPixelExactMatch(
  Uint8List pngBytes, {
  required String label,
}) {
  final nativeDecoded = tryDecodePngRgba(pngBytes);
  expect(nativeDecoded, isNotNull, reason: '$label should decode natively');

  final dartImage = img.decodePng(pngBytes);
  expect(dartImage, isNotNull, reason: '$label should decode via package:image');

  final width = dartImage!.width;
  final height = dartImage.height;
  expect(nativeDecoded!.width, width, reason: '$label width');
  expect(nativeDecoded.height, height, reason: '$label height');
  expect(nativeDecoded.bytes.length, width * height * 4, reason: '$label length');

  final dartRgba = dartImage.convert(numChannels: 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final p = dartRgba.getPixel(x, y);
      final offset = (y * width + x) * 4;
      expect(
        nativeDecoded.bytes.sublist(offset, offset + 4),
        [p.r.toInt(), p.g.toInt(), p.b.toInt(), p.a.toInt()],
        reason: '$label pixel mismatch at ($x, $y)',
      );
    }
  }
  return nativeDecoded;
}

Uint8List _insertChunkBeforeIdat(
  Uint8List originalPng,
  String type,
  Uint8List data,
) {
  final view = ByteData.sublistView(originalPng);
  var offset = 8;
  while (offset + 8 <= originalPng.length) {
    final len = view.getUint32(offset);
    final chunkType = ascii.decode(originalPng.sublist(offset + 4, offset + 8));
    if (chunkType == 'IDAT') break;
    offset += 12 + len;
  }
  final typeBytes = ascii.encode(type);
  final lenBytes = ByteData(4)..setUint32(0, data.length, Endian.big);
  final crcInput = Uint8List(4 + data.length)
    ..setRange(0, 4, typeBytes)
    ..setRange(4, 4 + data.length, data);
  final crcBytes = ByteData(4)..setUint32(0, _crc32(crcInput), Endian.big);
  return Uint8List.fromList([
    ...originalPng.sublist(0, offset),
    ...lenBytes.buffer.asUint8List(),
    ...typeBytes,
    ...data,
    ...crcBytes.buffer.asUint8List(),
    ...originalPng.sublist(offset),
  ]);
}

int _crc32(Uint8List bytes) {
  var crc = 0xFFFFFFFF;
  for (final b in bytes) {
    crc ^= b;
    for (var i = 0; i < 8; i++) {
      if ((crc & 1) != 0) {
        crc = (crc >>> 1) ^ 0xEDB88320;
      } else {
        crc >>>= 1;
      }
    }
  }
  return (~crc) & 0xFFFFFFFF;
}

Uint8List _headerOnlyPng(int width, int height) {
  final ihdr = ByteData(13)
    ..setUint32(0, width)
    ..setUint32(4, height)
    ..setUint8(8, 8)
    ..setUint8(9, 6);
  Uint8List makeChunk(String type, Uint8List data) {
    final typeBytes = ascii.encode(type);
    final crcInput = Uint8List(4 + data.length)
      ..setRange(0, 4, typeBytes)
      ..setRange(4, 4 + data.length, data);
    return Uint8List.fromList([
      ...(ByteData(4)..setUint32(0, data.length)).buffer.asUint8List(),
      ...typeBytes,
      ...data,
      ...(ByteData(4)..setUint32(0, _crc32(crcInput))).buffer.asUint8List(),
    ]);
  }

  return Uint8List.fromList([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
    ...makeChunk('IHDR', ihdr.buffer.asUint8List()),
    ...makeChunk('IEND', Uint8List(0)),
  ]);
}

List<int> _stealthBitPayloadBytes(String metadataJson) {
  final compressed = GZipCodec().encode(utf8.encode(metadataJson));
  final lenBytes = ByteData(4)..setInt32(0, compressed.length * 8);
  return [
    ...utf8.encode('stealth_pngcomp'),
    ...lenBytes.buffer.asUint8List(),
    ...compressed,
  ];
}

Uint8List _buildPaletteTrnsStealthPng(String metadataJson) {
  final dataToEmbed = _stealthBitPayloadBytes(metadataJson);
  final palette = img.PaletteUint8(2, 3)
    ..setRgb(0, 80, 90, 100)
    ..setRgb(1, 80, 90, 100);
  final image = img.Image(
    width: 64,
    height: 64,
    numChannels: 3,
    palette: palette,
  );
  var bitIndex = 0;
  for (var x = 0; x < image.width; x++) {
    for (var y = 0; y < image.height; y++) {
      final byteIndex = bitIndex ~/ 8;
      final bit = byteIndex < dataToEmbed.length
          ? (dataToEmbed[byteIndex] >> (7 - (bitIndex % 8))) & 1
          : 0;
      image.setPixelIndex(x, y, bit);
      bitIndex++;
    }
  }
  final base = Uint8List.fromList(img.encodePng(image));
  // Palette index 0 -> alpha 254 (LSB 0), palette index 1 -> alpha 255 (LSB 1).
  return _insertChunkBeforeIdat(base, 'tRNS', Uint8List.fromList([254, 255]));
}

Uint8List _build16BitStealthPng(String metadataJson) {
  final dataToEmbed = _stealthBitPayloadBytes(metadataJson);
  final image = img.Image(
    width: 64,
    height: 64,
    numChannels: 4,
    format: img.Format.uint16,
  );
  var bitIndex = 0;
  for (var x = 0; x < image.width; x++) {
    for (var y = 0; y < image.height; y++) {
      final byteIndex = bitIndex ~/ 8;
      final bit = byteIndex < dataToEmbed.length
          ? (dataToEmbed[byteIndex] >> (7 - (bitIndex % 8))) & 1
          : 0;
      image.setPixelRgba(x, y, 20000, 30000, 40000, 65534 | bit);
      bitIndex++;
    }
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _buildApngStealth(String metadataJson) {
  final dataToEmbed = _stealthBitPayloadBytes(metadataJson);
  final first = img.Image(width: 64, height: 64, numChannels: 4)
    ..frameDuration = 100
    ..loopCount = 0;
  var bitIndex = 0;
  for (var x = 0; x < first.width; x++) {
    for (var y = 0; y < first.height; y++) {
      final byteIndex = bitIndex ~/ 8;
      final bit = byteIndex < dataToEmbed.length
          ? (dataToEmbed[byteIndex] >> (7 - (bitIndex % 8))) & 1
          : 0;
      first.setPixelRgba(x, y, 10, 20, 30, 254 | bit);
      bitIndex++;
    }
  }
  final second = img.Image(width: 64, height: 64, numChannels: 4)
    ..frameDuration = 100;
  second.clear(img.ColorRgba8(40, 50, 60, 254));
  first.addFrame(second);
  return Uint8List.fromList(img.encodePng(first));
}
