import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/nai_model_source_fingerprints.dart';

/// 官网前端 `92e9761-production` 构建里 Source → 模型的完整对照（46 项），
/// 2026-12-21 从官网前端代码独立取得，不是从 lib/ 抄来的；官网更新时按新构建重取。
const _officialFingerprints92e9761 = {
  'NovelAI Diffusion V5 81E2A1BD': ImageModels.animeDiffusionV5Full,
  'NovelAI Diffusion V5 657484A5': ImageModels.animeDiffusionV5Full,
  'NovelAI Diffusion V5 0ADF9AB7': ImageModels.animeDiffusionV5Full,
  'NovelAI Diffusion V5 AD5A716B': ImageModels.animeDiffusionV5Curated,
  'NovelAI Diffusion V5 DB276663': ImageModels.animeDiffusionV5Curated,
  'NovelAI Diffusion V5 93F4BD30': ImageModels.animeDiffusionV5FullMedium,
  'NovelAI Diffusion V5 70AB5786': ImageModels.animeDiffusionV5FullMedium,
  'DiffusionModelMetaName.NAIv4next 4BDE2A90':
      ImageModels.animeDiffusionV45Full,
  'NovelAI Diffusion V4.5 4BDE2A90': ImageModels.animeDiffusionV45Full,
  'NovelAI Diffusion V4.5 1229B44F': ImageModels.animeDiffusionV45Full,
  'NovelAI Diffusion V4.5 B9F340FD': ImageModels.animeDiffusionV45Full,
  'NovelAI Diffusion V4.5 F3D95188': ImageModels.animeDiffusionV45Full,
  'DiffusionModelMetaName.NAIv4next C02D4F98':
      ImageModels.animeDiffusionV45Curated,
  'NovelAI Diffusion V4.5 C02D4F98': ImageModels.animeDiffusionV45Curated,
  'NovelAI Diffusion V4.5 5AB81C7C': ImageModels.animeDiffusionV45Curated,
  'NovelAI Diffusion V4.5 B5A2A797': ImageModels.animeDiffusionV45Curated,
  'NovelAI Diffusion V4 5AB81C7C': ImageModels.animeDiffusionV45Curated,
  'NovelAI Diffusion V4 B5A2A797': ImageModels.animeDiffusionV45Curated,
  'NovelAI Diffusion V4 37442FCA': ImageModels.animeDiffusionV4Full,
  'NovelAI Diffusion V4 4F49EC75': ImageModels.animeDiffusionV4Full,
  'NovelAI Diffusion V4 CA4B7203': ImageModels.animeDiffusionV4Full,
  'NovelAI Diffusion V4 79F47848': ImageModels.animeDiffusionV4Full,
  'NovelAI Diffusion V4 F6302A9D': ImageModels.animeDiffusionV4Full,
  'NovelAI Diffusion V4 7ABFFA2A': ImageModels.animeDiffusionV4Curated,
  'NovelAI Diffusion V4 C1CCBA86': ImageModels.animeDiffusionV4Curated,
  'NovelAI Diffusion V4 770A9E12': ImageModels.animeDiffusionV4Curated,
  'Stable Diffusion 1D44365E': ImageModels.animeCurated,
  'Stable Diffusion F4D50568': ImageModels.animeCurated,
  'Stable Diffusion 81274D13': ImageModels.animeFull,
  'Stable Diffusion 3B3287AF': ImageModels.animeFull,
  'Stable Diffusion 4CC42576': ImageModels.furry,
  'Stable Diffusion 1D09C008': ImageModels.furry,
  'Stable Diffusion 1D09D794': ImageModels.furry,
  'Stable Diffusion F64BA557': ImageModels.furry,
  'Stable Diffusion 49BFAF6A': ImageModels.animeV2,
  'Stable Diffusion F1022D28': ImageModels.animeV2,
  'Stable Diffusion XL B0BDF6C1': ImageModels.animeDiffusionV3,
  'Stable Diffusion XL C1E1DE52': ImageModels.animeDiffusionV3,
  'Stable Diffusion XL 7BCCAA2C': ImageModels.animeDiffusionV3,
  'Stable Diffusion XL 1120E6A9': ImageModels.animeDiffusionV3,
  'Stable Diffusion XL 8BA2AF87': ImageModels.animeDiffusionV3,
  'Stable Diffusion XL 4BE8C60C': ImageModels.furryDiffusionV3,
  'Stable Diffusion XL C8704949': ImageModels.furryDiffusionV3,
  'Stable Diffusion XL 37C2B166': ImageModels.furryDiffusionV3,
  'Stable Diffusion XL F306816B': ImageModels.furryDiffusionV3,
  'Stable Diffusion XL 9CC2F394': ImageModels.furryDiffusionV3,
};

void main() {
  group('official fingerprint table 92e9761-production', () {
    test('every official fingerprint maps to the same model', () {
      expect(_officialFingerprints92e9761, hasLength(46));
      for (final entry in _officialFingerprints92e9761.entries) {
        expect(
          NaiModelSourceFingerprints.modelOf(entry.key),
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('the launcher only adds the V4.5 Curated inpainting fingerprint', () {
      expect(
        NaiModelSourceFingerprints.knownSources.keys.toSet().difference(
          _officialFingerprints92e9761.keys.toSet(),
        ),
        {'NovelAI Diffusion V4.5 5BB76870'},
      );
    });
  });

  group('NaiModelSourceFingerprints.modelOf', () {
    test('maps the fingerprints the official parser lists', () {
      const expected = {
        'NovelAI Diffusion V5 657484A5': ImageModels.animeDiffusionV5Full,
        'NovelAI Diffusion V5 93F4BD30': ImageModels.animeDiffusionV5FullMedium,
        'NovelAI Diffusion V5 DB276663': ImageModels.animeDiffusionV5Curated,
        'NovelAI Diffusion V4.5 1229B44F': ImageModels.animeDiffusionV45Full,
        'NovelAI Diffusion V4.5 F3D95188': ImageModels.animeDiffusionV45Full,
        'DiffusionModelMetaName.NAIv4next 4BDE2A90':
            ImageModels.animeDiffusionV45Full,
        'NovelAI Diffusion V4.5 C02D4F98': ImageModels.animeDiffusionV45Curated,
        // 官网把这两个 V4 前缀的指纹归到 V4.5 Curated。
        'NovelAI Diffusion V4 5AB81C7C': ImageModels.animeDiffusionV45Curated,
        'NovelAI Diffusion V4 B5A2A797': ImageModels.animeDiffusionV45Curated,
        'NovelAI Diffusion V4 F6302A9D': ImageModels.animeDiffusionV4Full,
        'NovelAI Diffusion V4 770A9E12': ImageModels.animeDiffusionV4Curated,
        'Stable Diffusion XL C1E1DE52': ImageModels.animeDiffusionV3,
        'Stable Diffusion XL 9CC2F394': ImageModels.furryDiffusionV3,
        'Stable Diffusion F1022D28': ImageModels.animeV2,
        'Stable Diffusion 3B3287AF': ImageModels.animeFull,
        'Stable Diffusion F4D50568': ImageModels.animeCurated,
        'Stable Diffusion F64BA557': ImageModels.furry,
      };

      for (final entry in expected.entries) {
        expect(
          NaiModelSourceFingerprints.modelOf(entry.key),
          entry.value,
          reason: entry.key,
        );
      }
    });

    test(
      'maps the V5 fingerprints the server writes with precise references',
      () {
        // 不认识时会被家族默认归成 Curated，V5 Full 的精准参考图就显示成了 Curated
        expect(
          NaiModelSourceFingerprints.modelOf('NovelAI Diffusion V5 81E2A1BD'),
          ImageModels.animeDiffusionV5Full,
        );
        expect(
          NaiModelSourceFingerprints.modelOf('NovelAI Diffusion V5 AD5A716B'),
          ImageModels.animeDiffusionV5Curated,
        );
      },
    );

    test('maps the V4.5 Curated inpainting fingerprint the server writes', () {
      expect(
        NaiModelSourceFingerprints.modelOf('NovelAI Diffusion V4.5 5BB76870'),
        ImageModels.animeDiffusionV45Curated,
      );
    });

    test('ignores surrounding whitespace but not unknown fingerprints', () {
      expect(
        NaiModelSourceFingerprints.modelOf(' NovelAI Diffusion V4.5 4BDE2A90 '),
        ImageModels.animeDiffusionV45Full,
      );
      expect(
        NaiModelSourceFingerprints.modelOf('NovelAI Diffusion V4.5 00000000'),
        isNull,
      );
      expect(
        NaiModelSourceFingerprints.modelOf('NovelAI Diffusion V4.5'),
        isNull,
      );
    });
  });

  group('NaiModelSourceFingerprints.familyDefaultOf', () {
    test('falls back the way the official parser does', () {
      const expected = {
        'NovelAI Diffusion V5 00000000': ImageModels.animeDiffusionV5Curated,
        'NovelAI Diffusion V5': ImageModels.animeDiffusionV5Curated,
        'NovelAI Diffusion V4.5 00000000': ImageModels.animeDiffusionV45Curated,
        'NovelAI Diffusion V4.5': ImageModels.animeDiffusionV45Curated,
        'DiffusionModelMetaName.NAIv4next 00000000':
            ImageModels.animeDiffusionV4Curated,
        'NovelAI Diffusion V4 00000000': ImageModels.animeDiffusionV4Curated,
      };

      for (final entry in expected.entries) {
        expect(
          NaiModelSourceFingerprints.familyDefaultOf(entry.key),
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('has no default outside the V4 and V5 families', () {
      for (final source in [
        'Stable Diffusion XL 00000000',
        'Stable Diffusion 00000000',
        'NovelAI',
      ]) {
        expect(
          NaiModelSourceFingerprints.familyDefaultOf(source),
          isNull,
          reason: source,
        );
      }
    });
  });

  group('NaiModelSourceFingerprints.sourceOf', () {
    test(
      'writes a fingerprint for every model the launcher generates with',
      () {
        for (final model in ImageModels.supportedModels) {
          expect(
            NaiModelSourceFingerprints.sourceOf(model),
            isNotNull,
            reason: model,
          );
        }
      },
    );

    test('writes the fingerprints the server uses for V5 and V4.5', () {
      const expected = {
        ImageModels.animeDiffusionV5Full: 'NovelAI Diffusion V5 0ADF9AB7',
        ImageModels.animeDiffusionV5FullInpainting:
            'NovelAI Diffusion V5 657484A5',
        ImageModels.animeDiffusionV5FullMedium: 'NovelAI Diffusion V5 70AB5786',
        ImageModels.animeDiffusionV5FullMediumInpainting:
            'NovelAI Diffusion V5 93F4BD30',
        ImageModels.animeDiffusionV5Curated: 'NovelAI Diffusion V5 DB276663',
        ImageModels.animeDiffusionV45Full: 'NovelAI Diffusion V4.5 4BDE2A90',
        ImageModels.animeDiffusionV45FullInpainting:
            'NovelAI Diffusion V4.5 1229B44F',
        ImageModels.animeDiffusionV45Curated: 'NovelAI Diffusion V4.5 C02D4F98',
        ImageModels.animeDiffusionV45CuratedInpainting:
            'NovelAI Diffusion V4.5 5BB76870',
      };

      for (final entry in expected.entries) {
        expect(
          NaiModelSourceFingerprints.sourceOf(entry.key),
          entry.value,
          reason: entry.key,
        );
      }
    });

    test('every written fingerprint reads back as the same base model', () {
      const models = [
        ...ImageModels.supportedModels,
        ImageModels.animeDiffusionV5FullInpainting,
        ImageModels.animeDiffusionV5FullMediumInpainting,
        ImageModels.animeDiffusionV5CuratedInpainting,
        ImageModels.animeDiffusionV45FullInpainting,
        ImageModels.animeDiffusionV45CuratedInpainting,
        ImageModels.animeDiffusionV4FullInpainting,
        ImageModels.animeDiffusionV4CuratedInpainting,
        ImageModels.animeDiffusionV3Inpainting,
        ImageModels.furryDiffusionV3Inpainting,
        ImageModels.animeV2,
        ImageModels.animeFull,
        ImageModels.animeCurated,
      ];

      for (final model in models) {
        final source = NaiModelSourceFingerprints.sourceOf(model)!;
        expect(
          NaiModelSourceFingerprints.modelOf(source),
          ImageModels.resolveBaseModel(model),
          reason: '$model -> $source',
        );
      }
    });

    test('migrates the V5 staging key before choosing a fingerprint', () {
      expect(
        NaiModelSourceFingerprints.sourceOf(ImageModels.v5StagingKey),
        'NovelAI Diffusion V5 DB276663',
      );
    });
  });
}
