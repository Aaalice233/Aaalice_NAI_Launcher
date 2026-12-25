import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';

void main() {
  const mosaic = DerivativeKind.mosaic;
  const watermark = DerivativeKind.watermark;

  test('every trailing suffix is recognized with or without a number', () {
    for (final (name, base, kinds) in [
      ('photo.png', 'photo', <DerivativeKind>{}),
      ('photo_redacted.png', 'photo', {mosaic}),
      ('photo_redacted-2.png', 'photo', {mosaic}),
      ('photo_WATERMARKED_3.PNG', 'photo', {watermark}),
      ('photo_redacted_watermarked.png', 'photo', {mosaic, watermark}),
      ('photo_redacted-2_watermarked-5.png', 'photo', {mosaic, watermark}),
      ('photo_watermarked_redacted.png', 'photo', {mosaic, watermark}),
      ('photo_redacted_final.png', 'photo_redacted_final', <DerivativeKind>{}),
      ('photo-2.png', 'photo-2', <DerivativeKind>{}),
    ]) {
      final parsed = DerivativeFileName.parse(name);
      expect(parsed.base, base, reason: name);
      expect(parsed.kinds, kinds, reason: name);
      for (final kind in DerivativeKind.values) {
        expect(kind.matchesFileName(name), kinds.contains(kind), reason: name);
      }
    }
  });

  test('output names merge the suffixes in drawing order', () {
    for (final (source, applied, expected) in [
      ('photo.webp', {mosaic}, 'photo_redacted.png'),
      ('photo.webp', {watermark}, 'photo_watermarked.png'),
      ('photo.webp', {watermark, mosaic}, 'photo_redacted_watermarked.png'),
      ('photo_redacted.png', {watermark}, 'photo_redacted_watermarked.png'),
      ('photo_watermarked.png', {mosaic}, 'photo_redacted_watermarked.png'),
      ('photo_redacted-2.png', {mosaic}, 'photo_redacted.png'),
      ('...png', {mosaic}, 'image_redacted.png'),
      ('_watermarked.png', {watermark}, 'image_watermarked.png'),
    ]) {
      expect(
        DerivativeFileName.forOutput(source, applied),
        expected,
        reason: source,
      );
    }
  });

  test('processing suffixes sit before the ones that identify a copy', () {
    for (final (source, expected) in [
      ('photo.jpg', 'photo_upscaled.png'),
      ('photo_upscaled.png', 'photo_upscaled.png'),
      ('photo_redacted.png', 'photo_upscaled_redacted.png'),
      (
        'photo_upscaled_redacted_watermarked.png',
        'photo_upscaled_redacted_watermarked.png',
      ),
    ]) {
      final name = DerivativeFileName.forOutput(
        source,
        const {},
        processing: '_upscaled',
      );
      expect(name, expected, reason: source);
      expect(
        DerivativeFileName.parse(name).kinds,
        DerivativeFileName.parse(source).kinds,
        reason: source,
      );
    }
  });

  test('long source names are shortened without losing a suffix', () {
    final name = DerivativeFileName.forOutput(
      '${'字' * 120}.png',
      DerivativeKind.values.toSet(),
    );

    expect(name, endsWith('_redacted_watermarked.png'));
    expect(DerivativeFileName.parse(name).kinds, {mosaic, watermark});
  });
}
