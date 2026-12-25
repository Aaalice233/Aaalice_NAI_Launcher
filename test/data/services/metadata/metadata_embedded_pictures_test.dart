import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/services/metadata/image_metadata_container_codec.dart';

import '../../../helpers/embedded_thumbnail_exif.dart';
import '../../../helpers/exif_orientation_fixture.dart';

const _xmpKeyword = 'XML:com.adobe.xmp';
const _plainXmp = '<x:xmpmeta><dc:creator>Rabia</dc:creator></x:xmpmeta>';
const _xmpWithThumbnail =
    '<x:xmpmeta xmlns:xmpGImg="http://ns.adobe.com/xap/1.0/g/img/">'
    '<xmpGImg:image>/9j/4AAQSkZJRg</xmpGImg:image></x:xmpmeta>';

void main() {
  final plain = Uint8List.fromList(
    img.encodePng(img.Image(width: 4, height: 4)),
  );

  Map<String, String> textCopiedFrom(Uint8List source) =>
      ImageMetadataContainerCodec.extractPngTextData(
        ImageMetadataContainerCodec.copySupportedMetadata(
          source: source,
          targetPng: plain,
        ),
      );

  test('text chunks holding a picture of the source stay behind', () {
    final source = ImageMetadataContainerCodec.embedTextChunks(plain, {
      'Raw profile type exif': '\nexif\n      18\n457869660000ffd8ffe0',
      'Raw profile type 8bim': '\n8bim\n      18\n3842494d040c',
      _xmpKeyword: _xmpWithThumbnail,
      'Comment': '{"prompt":"red fox"}',
    });

    expect(textCopiedFrom(source), {'Comment': '{"prompt":"red fox"}'});
  });

  test('XMP without a picture is still copied', () {
    final source = ImageMetadataContainerCodec.embedTextChunks(plain, {
      _xmpKeyword: _plainXmp,
    });

    expect(textCopiedFrom(source), {_xmpKeyword: _plainXmp});
  });

  test('compressed XMP is read before deciding', () {
    List<int> compressed(List<int> text) => [
      ...latin1.encode(_xmpKeyword),
      0,
      1,
      0,
      0,
      0,
      ...text,
    ];
    final zlib = ZLibCodec();
    for (final (text, copied) in [
      (zlib.encode(utf8.encode(_plainXmp)), {_xmpKeyword: _plainXmp}),
      (zlib.encode(utf8.encode(_xmpWithThumbnail)), <String, String>{}),
      (const [1, 2, 3], <String, String>{}),
    ]) {
      final source = withPngChunk(plain, 'iTXt', compressed(text));
      expect(textCopiedFrom(source), copied);
    }
  });

  test('exif of every container loses its thumbnail', () {
    final tiff = exifWithEmbeddedImages();
    final jpeg = Uint8List.fromList(
      img.encodeJpg(img.Image(width: 4, height: 4)),
    );
    for (final source in [withPngExif(plain, tiff), withJpegExif(jpeg, tiff)]) {
      final result = ImageMetadataContainerCodec.copySupportedMetadata(
        source: source,
        targetPng: plain,
      );
      expect(containsPartOf(result, thumbnailMarker), isFalse);
      expect(readImageIfd(pngExifPayload(result)!).make, exifCameraMake);
    }
  });
}
