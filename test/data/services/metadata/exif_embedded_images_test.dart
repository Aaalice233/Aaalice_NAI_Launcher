import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/services/metadata/exif_embedded_images.dart';

import '../../../helpers/embedded_thumbnail_exif.dart';
import '../../../helpers/exif_orientation_fixture.dart';

void main() {
  for (final endian in [Endian.little, Endian.big]) {
    for (final asStrips in [false, true]) {
      test('drops $endian thumbnails (strips: $asStrips) and maker notes', () {
        final tiff = exifWithEmbeddedImages(endian: endian, asStrips: asStrips);
        final snapshot = Uint8List.fromList(tiff);

        final erased = ExifEmbeddedImages.erasedFrom(tiff);

        expect(containsPartOf(erased, thumbnailMarker), isFalse);
        expect(containsPartOf(erased, makerNoteMarker), isFalse);
        expect(containsPartOf(erased, exifCameraMake.codeUnits), isTrue);
        expect(containsPartOf(erased, exifUserComment.codeUnits), isTrue);
        expect(readImageIfd(erased).make, exifCameraMake);
        expect(erased, hasLength(tiff.length));
        expect(tiff, snapshot, reason: 'input is not mutated');
      });
    }
  }

  test('exif without embedded images is returned as is', () {
    final tiff = jpegExifPayload(orientedCameraJpeg(orientation: 6));

    expect(ExifEmbeddedImages.erasedFrom(tiff), same(tiff));
  });

  test('damaged directory links neither loop nor reach the header', () {
    final tiff = exifWithEmbeddedImages();
    final view = ByteData.sublistView(tiff);
    const thumbnailDirectory = 8 + 30 + 30;

    // 缩略图目录的后继指回自己，图像位置写成 0
    view
      ..setUint32(thumbnailDirectory + 26, thumbnailDirectory, Endian.little)
      ..setUint32(thumbnailDirectory + 10, 0, Endian.little);
    expect(readImageIfd(ExifEmbeddedImages.erasedFrom(tiff)).make, isNotNull);

    for (var length = 0; length < tiff.length; length++) {
      ExifEmbeddedImages.erasedFrom(Uint8List.sublistView(tiff, 0, length));
    }
  });

  test('a link into the header ends the chain', () {
    final tiff = Uint8List(600)..setAll(0, exifWithEmbeddedImages());
    // 偏移 2 处的文件头字节读作 42 个条目，这样一个目录的后继又指回偏移 2
    ByteData.sublistView(tiff)
      ..setUint32(8 + 2 + 2 * 12, 2, Endian.little)
      ..setUint32(2 + 2 + 42 * 12, 2, Endian.little);

    final erased = ExifEmbeddedImages.erasedFrom(tiff);

    expect(readImageIfd(erased).make, exifCameraMake);
  });
}
