import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
// ignore: implementation_imports
import 'package:image/src/formats/_guard_decode.dart';
import 'package:nai_launcher/data/cloud_sync/tag_library_thumbnail_compressor.dart';

import '../../helpers/damaged_jpeg.dart';
import '../../helpers/grayscale_png_fixture.dart';
import '../../helpers/shared_compute_gate.dart';

void main() {
  const compressor = TagLibraryThumbnailCompressor();

  test('compresses behind the shared compute gate', () async {
    final source = img.Image(width: 1200, height: 800, numChannels: 4);
    img.fill(source, color: img.ColorRgba8(220, 80, 40, 120));
    final bytes = Uint8List.fromList(img.encodePng(source));

    final thumbnail = await expectQueuedBehindSharedComputeGate(
      () => compressor.compress(bytes),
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

  Uint8List fixture(String name) =>
      File('test/fixtures/tag_previews/$name.jpg').readAsBytesSync();
  final exported = fixture('exported');

  test('a preview from a backup is not compressed again', () async {
    final thumbnail = await compressor.compress(exported);

    expect(thumbnail.bytes, orderedEquals(exported));
  });

  test('a small gray JPEG is kept as it is', () async {
    final gray = fixture('gray');

    expect((await compressor.compress(gray)).bytes, orderedEquals(gray));
  });

  test('a damaged picture is no backup format and not passed on', () async {
    final damaged = damagedJpeg(exported);
    expect(
      () => img.decodeJpg(damaged),
      throwsA(isA<img.ImageException>()),
      reason: 'only its content is damaged',
    );

    expect(TagLibraryThumbnailCompressor.isBackupFormat(damaged), isFalse);
    await expectLater(
      compressor.compress(damaged),
      throwsA(isA<UndecodableThumbnailException>()),
    );
  });

  test('running out of memory is told from a damaged picture', () {
    bool ranOutOfMemory(Object error) {
      for (final fail in <img.Image? Function(Uint8List)>[
        (_) => throw error,
        (_) => guardDecode(() => throw error),
      ]) {
        try {
          TagLibraryThumbnailCompressor.decodeOriginal(exported, decode: fail);
        } on UndecodableThumbnailException catch (error) {
          if (!error.ranOutOfMemory) return false;
        }
      }
      return true;
    }

    expect(ranOutOfMemory(const OutOfMemoryError()), isTrue);
    expect(ranOutOfMemory(img.ImageException('Bad chunk')), isFalse);
  });

  test('the decoder is named after the installed version', () {
    // Pictures it could not decode are only tried again under another name.
    final lock = File('pubspec.lock').readAsStringSync();
    final version = RegExp(
      r'\n  image:\r?\n(?:    .*\r?\n)*?    version: "(.+)"',
    ).firstMatch(lock)!.group(1);

    expect(TagLibraryThumbnailCompressor.decoder, 'image $version');
  });

  group('a JPEG original is compressed if it', () {
    img.Image picture(int width, int height) {
      final random = Random(1);
      final picture = img.Image(width: width, height: height);
      for (final pixel in picture) {
        pixel.setRgb(random.nextInt(256), random.nextInt(256), 0);
      }
      return picture;
    }

    for (final (reason, original) in <(String, Uint8List Function())>[
      ('is larger than a preview', () => img.encodeJpg(picture(513, 20))),
      ('has more bytes', () => img.encodeJpg(picture(512, 512))),
      (
        'has to be turned',
        () => img.encodeJpg(picture(40, 20)..exif.imageIfd.orientation = 6),
      ),
      ('has four color channels', () => fixture('cmyk')),
      ('is progressive', () => fixture('progressive')),
      ('has 12 bits per channel', () => _withBitDepth(exported, 12)),
    ]) {
      test(reason, () async {
        final bytes = original();
        expect(TagLibraryThumbnailCompressor.isBackupFormat(bytes), isFalse);

        final thumbnail = await compressor.compress(bytes);

        expect(
          TagLibraryThumbnailCompressor.isBackupFormat(thumbnail.bytes),
          isTrue,
        );
      });
    }

    test('was cut off', () {
      for (final part in [
        exported.sublist(0, exported.length - 2),
        Uint8List.fromList(exported)..last = 0,
        exported.sublist(0, 300),
        exported.sublist(0, 3),
        Uint8List(0),
      ]) {
        expect(
          TagLibraryThumbnailCompressor.isBackupFormat(part),
          isFalse,
          reason: '${part.length} bytes',
        );
      }
    });
  });

  group('recognizes', () {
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

    test('what other devices compressed up to four more times', () {
      var backup = exported;
      for (var times = 1; times <= 4; times++) {
        backup = TagLibraryThumbnailCompressor.compressBytes(backup).bytes;

        expect(
          TagLibraryThumbnailCompressor.isRecompressedBytes(exported, backup),
          isTrue,
          reason: '$times times',
        );
      }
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

    test('nothing if a picture is damaged', () async {
      final damaged = damagedJpeg(exported);
      for (final (exported, backup) in [
        (exported, Uint8List(64)),
        (exported, damaged),
        (damaged, exported),
      ]) {
        expect(
          await compressor.isRecompressed(exported: exported, backup: backup),
          isFalse,
        );
      }
    });
  });

  test('rejects undecodable sources from the isolate', () async {
    await expectLater(
      compressor.compress(Uint8List(64)),
      throwsA(isA<FormatException>()),
    );
  });
}

Uint8List _withBitDepth(Uint8List jpeg, int bits) {
  final changed = Uint8List.fromList(jpeg);
  // The marker, the length of the segment and then the depth.
  changed[jpegMarker(jpeg, 0xC0) + 4] = bits;
  return changed;
}
