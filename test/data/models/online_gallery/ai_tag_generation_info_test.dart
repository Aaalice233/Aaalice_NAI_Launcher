import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/nai_model_source_fingerprints.dart';
import 'package:nai_launcher/data/models/online_gallery/ai_tag_generation_info.dart';

AiTagGenerationInfo _info(
  String? model, {
  String? modelId,
  String? software = 'NovelAI',
}) => AiTagGenerationInfo(
  software: software,
  model: model,
  extra: {if (modelId != null) 'Model ID': modelId},
  prettyJson: '{}',
  rawJson: '{}',
);

void main() {
  group('AiTagGenerationInfo.modelBadgeLabel', () {
    const fullWithReference = 'NovelAI Diffusion V5 81E2A1BD';
    const curatedWithReference = 'NovelAI Diffusion V5 AD5A716B';

    test('Source 命中指纹时按指纹出变体，不看缺失或过期的 Model ID', () {
      const cases = {
        fullWithReference: 'NAI V5 Full',
        curatedWithReference: 'NAI V5 Curated',
      };
      for (final MapEntry(key: source, value: label) in cases.entries) {
        for (final modelId in [
          null,
          ImageModels.animeDiffusionV5Full,
          ImageModels.animeDiffusionV5Curated,
        ]) {
          expect(
            _info(source, modelId: modelId).modelBadgeLabel(),
            label,
            reason: '$source / $modelId',
          );
        }
      }
    });

    test('V5 Full Medium 与 Full 区分开', () {
      expect(
        _info('NovelAI Diffusion V5 70AB5786').modelBadgeLabel(),
        'NAI V5 Full Medium',
      );
      // 没有 Source、只有显示名与模型 ID 时同样区分
      expect(
        _info(
          'NAI Diffusion V5 (Full, Medium Effort)',
          modelId: ImageModels.animeDiffusionV5FullMedium,
        ).modelBadgeLabel(),
        'NAI V5 Full Medium',
      );
    });

    test('每个官网指纹在没有软件名时都按模型给出完整标签', () {
      const expectedLabels = {
        ImageModels.animeDiffusionV5Full: 'NAI V5 Full',
        ImageModels.animeDiffusionV5FullMedium: 'NAI V5 Full Medium',
        ImageModels.animeDiffusionV5Curated: 'NAI V5 Curated',
        ImageModels.animeDiffusionV45Full: 'NAI V4.5 Full',
        ImageModels.animeDiffusionV45Curated: 'NAI V4.5 Curated',
        ImageModels.animeDiffusionV4Full: 'NAI V4 Full',
        ImageModels.animeDiffusionV4Curated: 'NAI V4 Curated',
        ImageModels.animeDiffusionV3: 'NAI V3',
        ImageModels.furryDiffusionV3: 'NAI Furry V3',
        ImageModels.animeV2: 'NAI V2',
        ImageModels.animeFull: 'NAI V1 Full',
        ImageModels.animeCurated: 'NAI V1 Curated',
        ImageModels.furry: 'NAI Furry V1',
      };
      for (final MapEntry(key: source, value: model)
          in NaiModelSourceFingerprints.knownSources.entries) {
        final label = _info(source, software: null).modelBadgeLabel();

        expect(expectedLabels, contains(model), reason: '$source -> $model');
        expect(label, expectedLabels[model], reason: source);
        expect(label, isNot('NAI'), reason: source);
      }
    });

    test('SDXL 指纹认作 NAI V3，即使没有 NovelAI 字样', () {
      expect(
        _info('Stable Diffusion XL C1E1DE52', software: null).modelBadgeLabel(),
        'NAI V3',
      );
    });

    test('非 NovelAI 的模型字符串照旧', () {
      expect(
        _info(
          'ponyDiffusionV6XL',
          software: 'Stable Diffusion WebUI',
        ).modelBadgeLabel(),
        'Stable Diffusion WebUI',
      );
      expect(
        _info('Stable Diffusion XL custom merge', software: null)
            .modelBadgeLabel(),
        'SDXL',
      );
    });

    test('不改写原始 model 字段', () {
      final info = _info(
        fullWithReference,
        modelId: ImageModels.animeDiffusionV5Curated,
      );

      info.modelBadgeLabel();

      expect(info.model, fullWithReference);
      expect(info.extra['Model ID'], ImageModels.animeDiffusionV5Curated);
    });
  });

  group('AiTagGenerationInfo.fingerprintedModel', () {
    test('只认 Source 原文里的官网指纹', () {
      expect(
        _info('NovelAI Diffusion V5 81E2A1BD').fingerprintedModel,
        ImageModels.animeDiffusionV5Full,
      );
      expect(_info('NovelAI Diffusion V5 00000000').fingerprintedModel, isNull);
      expect(_info(ImageModels.animeDiffusionV5Full).fingerprintedModel, isNull);
      expect(_info(null).fingerprintedModel, isNull);
    });
  });
}
