import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/cloud_sync/tag_library_thumbnail_compressor.dart';

import '../../helpers/grayscale_png_fixture.dart';
import '../../helpers/shared_compute_gate.dart';

void main() {
  const compressor = TagLibraryThumbnailCompressor();

  test('compresses behind the shared compute gate', () async {
    final source = img.Image(width: 1200, height: 800, numChannels: 4);
    img.fill(source, color: img.ColorRgba8(220, 80, 40, 120));
    final bytes = Uint8List.fromList(img.encodePng(source));

    final thumbnail = await expectQueuedBehindSharedComputeGate(
      () => compressor.compress(Stream.value(bytes)),
    );

    final expected = TagLibraryThumbnailCompressor.compressBytes(bytes);
    expect(thumbnail.bytes, orderedEquals(expected.bytes));
    final decoded = img.decodeJpg(thumbnail.bytes)!;
    expect((decoded.width, decoded.height), (512, 341));
  });

  test('keeps single-channel grayscale gray in the jpeg thumbnail', () {
    final thumbnail = TagLibraryThumbnailCompressor.compressBytes(
      grayscalePng(width: 200, height: 100),
    );

    expectUniformGray(img.decodeJpg(thumbnail.bytes)!, 160);
  });

  test('flattens transparent gray-alpha onto the thumbnail background', () {
    final thumbnail = TagLibraryThumbnailCompressor.compressBytes(
      grayscalePng(width: 200, height: 100, alpha: 0),
    );

    expectUniformGray(img.decodeJpg(thumbnail.bytes)!, 32);
  });

  group('recognizes', () {
    final exported = File(
      'test/fixtures/tag_previews/exported.jpg',
    ).readAsBytesSync();

    Uint8List edited(void Function(img.Image picture) edit) {
      final picture = img.decodeJpg(exported)!;
      edit(picture);
      return TagLibraryThumbnailCompressor.compressBytes(
        img.encodePng(picture),
      ).bytes;
    }

    test('what app version 4.4.2 compressed twice more', () async {
      final backup = File(
        'test/fixtures/tag_previews/recompressed_twice_by_4_4_2.jpg',
      ).readAsBytesSync();

      expect(
        await compressor.isRecompressed(exported: exported, backup: backup),
        isTrue,
      );
    });

    test('no picture that was edited, down to its last pixels', () {
      final edits = {
        'tint': edited((picture) => img.colorOffset(picture, red: 5, blue: -5)),
        'corner': edited(
          (picture) => img.fillRect(
            picture,
            x1: picture.width - 8,
            y1: picture.height - 8,
            x2: picture.width - 1,
            y2: picture.height - 1,
            color: img.ColorRgb8(255, 0, 255),
          ),
        ),
        'size': TagLibraryThumbnailCompressor.compressBytes(
          img.encodePng(
            img.copyCrop(
              img.decodeJpg(exported)!,
              x: 0,
              y: 0,
              width: 127,
              height: 128,
            ),
          ),
        ).bytes,
      };

      for (final MapEntry(key: name, value: backup) in edits.entries) {
        expect(
          TagLibraryThumbnailCompressor.isRecompressedBytes(exported, backup),
          isFalse,
          reason: name,
        );
      }
    });

    test('pictures smaller than one block', () {
      Uint8List tiny(int red) {
        final picture = img.Image(width: 5, height: 3);
        img.fill(picture, color: img.ColorRgb8(red, 80, 40));
        return TagLibraryThumbnailCompressor.compressBytes(
          img.encodePng(picture),
        ).bytes;
      }

      bool matches(int red) =>
          TagLibraryThumbnailCompressor.isRecompressedBytes(
            tiny(120),
            tiny(red),
          );
      expect((matches(120), matches(200)), (true, false));
    });

    test('nothing in a damaged backup', () async {
      expect(
        await compressor.isRecompressed(
          exported: exported,
          backup: Uint8List(64),
        ),
        isFalse,
      );
    });
  });

  test('rejects undecodable sources from the isolate', () async {
    await expectLater(
      compressor.compress(Stream.value(Uint8List(64))),
      throwsA(isA<FormatException>()),
    );
  });
}
