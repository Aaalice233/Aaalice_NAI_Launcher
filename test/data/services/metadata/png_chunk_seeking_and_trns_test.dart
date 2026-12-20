import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/services/metadata/image_metadata_container_codec.dart';
import 'package:nai_launcher/data/services/metadata/image_metadata_parser_service.dart';
import 'package:nai_launcher/data/services/metadata/isolate_metadata_service.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/novelai_exif_fixture.dart';
import '../../../helpers/stealth_png_fixture.dart';

Uint8List _encodeHighEntropyPng({
  required int width,
  required int height,
  required int numChannels,
  int seed = 2026,
}) {
  final rng = math.Random(seed);
  final image = img.Image(width: width, height: height, numChannels: numChannels);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final v = rng.nextInt(1 << 24);
      final r = (v >> 16) & 0xFF;
      final g = (v >> 8) & 0xFF;
      final b = v & 0xFF;
      if (numChannels == 4) {
        image.setPixelRgba(x, y, r, g, b, 255);
      } else if (numChannels == 3) {
        image.setPixelRgb(x, y, r, g, b);
      } else {
        image.setPixelR(x, y, r);
      }
    }
  }
  return Uint8List.fromList(img.encodePng(image, level: 1));
}

Uint8List _insertChunkBeforeIend(
  Uint8List originalPng,
  String type,
  Uint8List data,
) {
  final iendOffset = originalPng.length - 12;
  final typeBytes = ascii.encode(type);
  final lenBytes = ByteData(4)..setUint32(0, data.length, Endian.big);
  final crcInput = Uint8List(4 + data.length)
    ..setRange(0, 4, typeBytes)
    ..setRange(4, 4 + data.length, data);
  final crcBytes = ByteData(4)..setUint32(0, _crc32(crcInput), Endian.big);

  final out = BytesBuilder(copy: false)
    ..add(originalPng.sublist(0, iendOffset))
    ..add(lenBytes.buffer.asUint8List())
    ..add(typeBytes)
    ..add(data)
    ..add(crcBytes.buffer.asUint8List())
    ..add(originalPng.sublist(iendOffset));
  return out.toBytes();
}

Uint8List _textChunkPayload(String keyword, String text) {
  final keyBytes = latin1.encode(keyword);
  final valBytes = latin1.encode(text);
  final data = Uint8List(keyBytes.length + 1 + valBytes.length);
  data.setRange(0, keyBytes.length, keyBytes);
  data[keyBytes.length] = 0;
  data.setRange(keyBytes.length + 1, data.length, valBytes);
  return data;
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

Uint8List _buildPalettePngWithTrns() {
  final palette = img.PaletteUint8(2, 3)
    ..setRgb(0, 255, 0, 0)
    ..setRgb(1, 0, 255, 0);
  final image = img.Image(
    width: 64,
    height: 64,
    numChannels: 3,
    palette: palette,
  );
  for (var y = 0; y < 64; y++) {
    for (var x = 0; x < 64; x++) {
      image.setPixelIndex(x, y, (x + y) & 1);
    }
  }
  final basePng = Uint8List.fromList(img.encodePng(image));
  // Insert tRNS chunk right before IDAT so palette index 0 is transparent.
  final view = ByteData.sublistView(basePng);
  var offset = 8;
  while (offset + 8 <= basePng.length) {
    final len = view.getUint32(offset);
    final type = ascii.decode(basePng.sublist(offset + 4, offset + 8));
    if (type == 'IDAT') break;
    offset += 12 + len;
  }
  final trnsData = Uint8List.fromList([0, 255]);
  final typeBytes = ascii.encode('tRNS');
  final lenBytes = ByteData(4)..setUint32(0, trnsData.length, Endian.big);
  final crcInput = Uint8List(4 + trnsData.length)
    ..setRange(0, 4, typeBytes)
    ..setRange(4, 4 + trnsData.length, trnsData);
  final crcBytes = ByteData(4)..setUint32(0, _crc32(crcInput), Endian.big);
  return Uint8List.fromList([
    ...basePng.sublist(0, offset),
    ...lenBytes.buffer.asUint8List(),
    ...typeBytes,
    ...trnsData,
    ...crcBytes.buffer.asUint8List(),
    ...basePng.sublist(offset),
  ]);
}

void main() {
  late Directory tempDir;
  late ImageMetadataParserService parser;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('png_chunk_seek_');
    parser = ImageMetadataParserService();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'seeks over IDAT to read post-IDAT tEXt and eXIf chunks without loading pixels',
    () async {
      final largeRgba = _encodeHighEntropyPng(
        width: 400,
        height: 400,
        numChannels: 4,
      );
      expect(largeRgba.length, greaterThan(400 * 1024));

      final commentJson = jsonEncode({
        'prompt': '1girl, post_idat_seek_prompt',
        'uc': 'lowres',
        'steps': 28,
        'seed': 777,
        'scale': 5.5,
      });
      final postIdatTextPng = _insertChunkBeforeIend(
        largeRgba,
        'tEXt',
        _textChunkPayload('Comment', commentJson),
      );
      final textFile = File(p.join(tempDir.path, 'post_text.png'))
        ..writeAsBytesSync(postIdatTextPng, flush: true);

      final textResult = parser.parseFromFile(textFile.path);
      expect(textResult.success, isTrue, reason: textResult.errorMessage);
      expect(textResult.metadata?.prompt, '1girl, post_idat_seek_prompt');
      expect(textResult.bytesRead, isNotNull);
      expect(textResult.bytesRead!, lessThan(8 * 1024));
      expect(textResult.bytesRead!, lessThan(postIdatTextPng.length ~/ 50));

      final exifTiff = Uint8List.fromList(
        novelAiExif(
          userComment: asciiUserComment(
            novelAiEnvelopeJson(prompt: '1girl, post_idat_exif', seed: 888),
          ),
        ),
      );
      final postIdatExifPng = _insertChunkBeforeIend(
        largeRgba,
        'eXIf',
        exifTiff,
      );
      final exifFile = File(p.join(tempDir.path, 'post_exif.png'))
        ..writeAsBytesSync(postIdatExifPng, flush: true);

      final exifResult = parser.parseFromFile(exifFile.path);
      expect(exifResult.success, isTrue, reason: exifResult.errorMessage);
      expect(exifResult.metadata?.prompt, '1girl, post_idat_exif');
      expect(exifResult.bytesRead, isNotNull);
      expect(exifResult.bytesRead!, lessThan(8 * 1024));
    },
  );

  test(
    'preserves later-chunk precedence across pre-IDAT and post-IDAT tEXt chunks',
    () {
      final base = _encodeHighEntropyPng(
        width: 128,
        height: 128,
        numChannels: 3,
      );
      final withPre = ImageMetadataContainerCodec.embedTextChunkOnly(
        base,
        'Comment',
        jsonEncode({'prompt': 'pre_idat_value', 'seed': 1, 'steps': 20}),
      );
      final withBoth = _insertChunkBeforeIend(
        withPre,
        'tEXt',
        _textChunkPayload(
          'Comment',
          jsonEncode({'prompt': 'post_idat_wins', 'seed': 2, 'steps': 28}),
        ),
      );
      final file = File(p.join(tempDir.path, 'both.png'))
        ..writeAsBytesSync(withBoth, flush: true);

      final result = parser.parseFromFile(file.path);
      expect(result.success, isTrue);
      expect(result.metadata?.prompt, 'post_idat_wins');
      expect(result.metadata?.seed, 2);
    },
  );

  test(
    'skips IDAT and pixel decode for opaque RGB and grayscale PNGs without tRNS',
    () {
      final opaqueRgb = _encodeHighEntropyPng(
        width: 350,
        height: 350,
        numChannels: 3,
      );
      final opaqueGray = _encodeHighEntropyPng(
        width: 350,
        height: 350,
        numChannels: 1,
      );

      for (final entry in [('rgb.png', opaqueRgb), ('gray.png', opaqueGray)]) {
        final file = File(p.join(tempDir.path, entry.$1))
          ..writeAsBytesSync(entry.$2, flush: true);
        final res = parser.parseFromFile(file.path);
        expect(res.success, isFalse);
        expect(res.bytesRead, isNotNull);
        expect(res.bytesRead!, lessThan(4 * 1024), reason: entry.$1);
        expect(res.bytesRead!, lessThan(entry.$2.length ~/ 20), reason: entry.$1);
      }
    },
  );

  test(
    'never short-circuits stealth fallback when tRNS chunk is present on RGB/gray/palette PNG',
    () {
      final opaqueRgb = _encodeHighEntropyPng(
        width: 64,
        height: 64,
        numChannels: 3,
      );
      final opaqueGray = _encodeHighEntropyPng(
        width: 64,
        height: 64,
        numChannels: 1,
      );
      final rgbWithTrns = _insertChunkBeforeIend(
        opaqueRgb,
        'tRNS',
        Uint8List.fromList([0, 0, 0, 0, 0, 0]),
      );
      final grayWithTrns = _insertChunkBeforeIend(
        opaqueGray,
        'tRNS',
        Uint8List.fromList([0, 0]),
      );
      final paletteWithTrns = _buildPalettePngWithTrns();

      for (final (name, bytes) in [
        ('rgb_trns.png', rgbWithTrns),
        ('gray_trns.png', grayWithTrns),
        ('palette_trns.png', paletteWithTrns),
      ]) {
        // Must defer to pixel decode rather than short-circuiting on IHDR alone.
        expect(
          parser.parseFromPngWithoutPixelDecode(bytes),
          isNull,
          reason: '$name must not short-circuit on IHDR alone',
        );

        final file = File(p.join(tempDir.path, name))
          ..writeAsBytesSync(bytes, flush: true);
        final res = parser.parseFromFile(file.path);
        expect(res.success, isFalse);
        // Full file was read for stealth fallback because tRNS was present.
        expect(res.bytesRead, bytes.length, reason: name);
      }
    },
  );

  test(
    'preserves full stealth RGBA PNG decoding via parseFromFile and isolate worker',
    () async {
      final stealthBytes = await stealthOnlyNovelAiPng('stealth_fallback_ok');
      final stealthFile = File(p.join(tempDir.path, 'stealth.png'))
        ..writeAsBytesSync(stealthBytes, flush: true);

      final direct = parser.parseFromFile(stealthFile.path);
      expect(direct.success, isTrue, reason: direct.errorMessage);
      expect(direct.sourceFormat, 'NovelAI stealth_pngcomp');
      expect(direct.metadata?.prompt, 'stealth_fallback_ok');

      final isolateService = IsolateMetadataService.forTesting();
      addTearDown(isolateService.dispose);

      final isolateResult = await isolateService.parseMetadata(stealthFile.path);
      expect(isolateResult.success, isTrue, reason: isolateResult.error);
      expect(isolateResult.metadata?.prompt, 'stealth_fallback_ok');

      // Missing file must stay retryable infrastructure failure in worker.
      final missingResult = await isolateService.parseMetadata(
        p.join(tempDir.path, 'does_not_exist.png'),
      );
      expect(missingResult.success, isFalse);
      expect(missingResult.retryable, isTrue);
      expect(
        missingResult.failureKind,
        IsolateParseFailureKind.infrastructure,
      );
    },
  );
}
