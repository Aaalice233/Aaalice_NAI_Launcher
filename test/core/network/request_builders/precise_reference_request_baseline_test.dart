import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/network/js_compatible_json.dart';

import '../../../helpers/precise_reference_baseline.dart';

void main() {
  for (final infill in [false, true]) {
    test('V4.5 precise reference parameters baseline infill=$infill', () async {
      final result = await buildPreciseReferenceBaseline(infill: infill);
      final parameters = result.requestParameters;
      final images = parameters['director_reference_images'] as List;
      final hashes = images
          .map(
            (image) => sha256.convert(base64Decode(image as String)).toString(),
          )
          .toList();
      final hash = sha256
          .convert(utf8.encode(encodeJsCompatibleJson(parameters)))
          .toString();
      expect(
        hash,
        infill
            ? 'f2dc84bab511d4d32d93b3c249f8e07e65dd5c3bfa4f34d52a6e7fffac0e4b97'
            : '141fa7ee29a5f03fd11dda3ace8a212f7b38ebbdb2e77cc90aa6d931d66cae16',
      );
      expect(images, hasLength(2));
      expect(hashes, [
        'c4b5483c9c3517cf7c25fdcf54a94148f97fb83936c0a0e291410334a98dee30',
        '33525ef20e2687c4b4f550dd7131ab2f23f8cd475de3843589c7045faa273468',
      ]);
      expect(
        images.map((image) {
          final decoded = img.decodePng(base64Decode(image as String))!;
          return (decoded.width, decoded.height);
        }),
        [(1536, 1024), (1024, 1536)],
      );
      expect(parameters['director_reference_descriptions'], [
        {
          'caption': {'base_caption': 'character', 'char_captions': []},
          'legacy_uc': false,
        },
        {
          'caption': {'base_caption': 'style', 'char_captions': []},
          'legacy_uc': false,
        },
      ]);
      expect(parameters['director_reference_information_extracted'], [1, 1]);
      expect(parameters['director_reference_strength_values'], [0.6, 1.0]);
      expect(parameters['director_reference_secondary_strength_values'], [
        0.19999999999999996,
        0.65,
      ]);
      expect(parameters['normalize_reference_strength_multiple'], isTrue);
      expect(parameters.keys.toList(), [
        'params_version',
        'width',
        'height',
        'scale',
        'sampler',
        'steps',
        'seed',
        'n_samples',
        if (infill) ...['strength', 'noise'],
        'ucPresetId',
        'qualityPresetId',
        'autoSmea',
        'dynamic_thresholding',
        'controlnet_strength',
        'legacy',
        'add_original_image',
        'cfg_rescale',
        'noise_schedule',
        'legacy_v3_extend',
        'skip_cfg_above_sigma',
        'use_coords',
        'normalize_reference_strength_multiple',
        'inpaintImg2ImgStrength',
        'v4_prompt',
        'v4_negative_prompt',
        'legacy_uc',
        'characterPrompts',
        if (infill) ...['image', 'mask'],
        'tag_hint_qt',
        'tag_hint_uc_preset',
        if (infill) 'extra_noise_seed',
        'director_reference_images',
        'director_reference_descriptions',
        'director_reference_information_extracted',
        'director_reference_strength_values',
        'director_reference_secondary_strength_values',
        'negative_prompt',
        'deliberate_euler_ancestral_bug',
        'prefer_brownian',
        'image_format',
      ]);
    });
  }
}
