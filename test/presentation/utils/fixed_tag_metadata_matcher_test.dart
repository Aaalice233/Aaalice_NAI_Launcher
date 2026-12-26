import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/presentation/utils/fixed_tag_metadata_matcher.dart';

void main() {
  test(
    'matches legacy positive and negative prompts against the current library',
    () {
      final positivePrefix = FixedTagEntry.create(
        name: 'private',
        content: 'private prefix, artist name',
      );
      final positiveSuffix = FixedTagEntry.create(
        name: 'style',
        content: 'cinematic lighting',
        position: FixedTagPosition.suffix,
      );
      final negativePrefix = FixedTagEntry.create(
        name: 'negative',
        content: 'bad hands',
      );

      final result = matchMetadataFixedTags(
        metadata: const NaiImageMetadata(
          prompt:
              '{private prefix}, 1.2::artist name::, 1girl, cinematic lighting',
          negativePrompt: 'bad hands, lowres',
        ),
        positiveEntries: [positivePrefix, positiveSuffix],
        negativeEntries: [negativePrefix],
      );

      expect(
        result.fixedPrefixTags,
        equals(['{private prefix}, 1.2::artist name::']),
      );
      expect(result.fixedSuffixTags, equals(['cinematic lighting']));
      expect(result.fixedNegativePrefixTags, equals(['bad hands']));
      expect(result.fixedNegativeSuffixTags, isEmpty);
    },
  );

  test('quality tags at the tail do not hide an inferred fixed suffix', () {
    final suffix = FixedTagEntry.create(
      name: 'style',
      content: 'artist:foo',
      position: FixedTagPosition.suffix,
    );

    final result = matchMetadataFixedTags(
      metadata: const NaiImageMetadata(
        prompt: '1girl, artist:foo, very aesthetic, masterpiece',
        qualityTags: ['very aesthetic', 'masterpiece'],
      ),
      positiveEntries: [suffix],
      negativeEntries: const [],
    );

    expect(result.fixedSuffixTags, equals(['artist:foo']));
    expect(result.mainPrompt, '1girl');
  });

  test(
    'transparent background marker does not hide an inferred fixed suffix',
    () {
      final suffix = FixedTagEntry.create(
        name: 'style',
        content: 'artist:foo',
        position: FixedTagPosition.suffix,
      );

      final result = matchMetadataFixedTags(
        metadata: const NaiImageMetadata(
          prompt: '1girl, artist:foo, transparent background',
          transparentBackground: true,
        ),
        positiveEntries: [suffix],
        negativeEntries: const [],
      );

      expect(result.fixedSuffixTags, equals(['artist:foo']));
    },
  );

  test('an empty quality tag list still lets the marker be skipped', () {
    final suffix = FixedTagEntry.create(
      name: 'style',
      content: 'artist:foo',
      position: FixedTagPosition.suffix,
    );

    final result = matchMetadataFixedTags(
      metadata: const NaiImageMetadata(
        prompt: '1girl, artist:foo, transparent background',
        qualityTags: [],
        transparentBackground: true,
      ),
      positiveEntries: [suffix],
      negativeEntries: const [],
    );

    expect(result.fixedSuffixTags, equals(['artist:foo']));
  });

  test('a tail that is not a quality tag still blocks the suffix', () {
    final suffix = FixedTagEntry.create(
      name: 'style',
      content: 'artist:foo',
      position: FixedTagPosition.suffix,
    );

    final result = matchMetadataFixedTags(
      metadata: const NaiImageMetadata(
        prompt: '1girl, artist:foo, outdoors',
        qualityTags: ['very aesthetic'],
      ),
      positiveEntries: [suffix],
      negativeEntries: const [],
    );

    expect(result.fixedSuffixTags, isEmpty);
  });

  test('separates a weighted multi-tag entry from presets and user text', () {
    const model = ImageModels.animeDiffusionV45Full;
    final heavy = UcPresets.getPresetContent(model, UcPresetType.heavy);
    final style = FixedTagEntry.create(
      name: 'style',
      content: 'watercolor, soft lighting',
      weight: 1.05,
      position: FixedTagPosition.suffix,
    );
    final hands = FixedTagEntry.create(
      name: 'hands',
      content: 'bad hands, extra fingers',
      weight: 0.9,
      promptType: FixedTagPromptType.negative,
    );

    final result = matchMetadataFixedTags(
      metadata: NaiImageMetadata(
        prompt:
            '1girl, {watercolor, soft lighting}, transparent background, '
            'very aesthetic, masterpiece',
        qualityTags: const ['very aesthetic', 'masterpiece'],
        transparentBackground: true,
        negativePrompt: '$heavy, [[bad hands, extra fingers]], watermark',
        model: model,
        ucPreset: UcPresets.heavyApiValue,
      ),
      positiveEntries: [style],
      negativeEntries: [hands],
    );

    expect(result.fixedSuffixTags, ['{watercolor, soft lighting}']);
    expect(result.mainPrompt, '1girl');
    expect(
      result.promptWithoutFixedTags,
      '1girl, transparent background, very aesthetic, masterpiece',
    );
    expect(result.fixedNegativePrefixTags, ['[[bad hands, extra fingers]]']);
    expect(result.mainNegativePrompt, 'watermark');
  });

  test('matches a weighted comma group as one complete fixed fragment', () {
    const fragment = '{{{masterpiece, best_quality, year_2024}}}';
    final result = matchMetadataFixedTags(
      metadata: const NaiImageMetadata(prompt: '$fragment, 1girl, $fragment'),
      positiveEntries: [
        FixedTagEntry.create(name: 'prefix', content: fragment),
        FixedTagEntry.create(
          name: 'suffix',
          content: fragment,
          position: FixedTagPosition.suffix,
        ),
      ],
      negativeEntries: const [],
    );

    expect(result.fixedPrefixTags, [fragment]);
    expect(result.fixedSuffixTags, [fragment]);
  });

  test('ignores a numeric weight around several tags', () {
    const fragments = [
      '1.3::watercolor, rain::',
      '1.3::watercolor, rain ::',
      '{1.3::watercolor, rain::}',
      '1.3::{watercolor, rain}::',
      '1.3::{watercolor,\nrain}::',
      '0.8::1.3::watercolor, rain::',
    ];
    for (final fragment in fragments) {
      for (final content in ['watercolor, rain', '{watercolor, rain}']) {
        final result = matchMetadataFixedTags(
          metadata: NaiImageMetadata(prompt: '$fragment, 1girl'),
          positiveEntries: [
            FixedTagEntry.create(name: 'style', content: content),
          ],
          negativeEntries: const [],
        );
        final reason = '$content in $fragment';

        expect(result.fixedPrefixTags, [fragment], reason: reason);
        expect(result.mainPrompt, '1girl', reason: reason);
      }
    }
  });

  test('takes an entry only once when its tags repeat', () {
    final result = matchMetadataFixedTags(
      metadata: const NaiImageMetadata(
        prompt: 'watercolor, {watercolor}, 1girl',
      ),
      positiveEntries: [
        FixedTagEntry.create(name: 'style', content: 'watercolor'),
      ],
      negativeEntries: const [],
    );

    expect(result.fixedPrefixTags, ['watercolor']);
    expect(result.mainPrompt, '{watercolor}, 1girl');
  });

  test('survives arbitrarily deep weights from a foreign image', () {
    const depth = 20000;
    for (final (opening, closing) in [('{', '}'), ('1.2::', '::')]) {
      final fragment = '${opening * depth}watercolor, rain${closing * depth}';
      final result = matchMetadataFixedTags(
        metadata: NaiImageMetadata(prompt: '$fragment, 1girl'),
        positiveEntries: [
          FixedTagEntry.create(name: 'style', content: 'watercolor, rain'),
        ],
        negativeEntries: const [],
      );

      expect(result.fixedPrefixTags, [fragment], reason: opening);
    }
  });

  test('explicit recorded fields prevent additional inference', () {
    final libraryEntry = FixedTagEntry.create(
      name: 'new',
      content: 'new library value',
    );

    final result = matchMetadataFixedTags(
      metadata: const NaiImageMetadata(
        prompt: 'recorded value, new library value, 1girl',
        fixedPrefixTags: ['recorded value'],
      ),
      positiveEntries: [libraryEntry],
      negativeEntries: const [],
    );

    expect(result.fixedPrefixTags, equals(['recorded value']));
  });

  test('a record without fixed tags prevents inference', () {
    const metadata = NaiImageMetadata(
      prompt: 'watercolor, 1girl',
      hasRecordedFixedTagFields: true,
    );

    expect(
      matchMetadataFixedTags(
        metadata: metadata,
        positiveEntries: [
          FixedTagEntry.create(name: 'style', content: 'watercolor'),
        ],
        negativeEntries: const [],
      ),
      metadata,
    );
  });

  test('does not infer fixed tags from the middle of a negative prompt', () {
    final prefix = FixedTagEntry.create(
      name: 'prefix',
      content: 'lowres',
      promptType: FixedTagPromptType.negative,
    );
    final suffix = FixedTagEntry.create(
      name: 'suffix',
      content: 'bad quality',
      position: FixedTagPosition.suffix,
      promptType: FixedTagPromptType.negative,
    );

    final result = matchMetadataFixedTags(
      metadata: const NaiImageMetadata(
        negativePrompt: 'nsfw, lowres, bad quality, watermark',
      ),
      positiveEntries: const [],
      negativeEntries: [prefix, suffix],
    );

    expect(result.fixedNegativePrefixTags, isEmpty);
    expect(result.fixedNegativeSuffixTags, isEmpty);
  });

  test('infers the negative prefix right after the UC preset', () {
    const model = ImageModels.animeDiffusionV45Full;
    final heavy = UcPresets.getPresetContent(model, UcPresetType.heavy);
    final prefix = FixedTagEntry.create(
      name: 'prefix',
      content: 'bad hands',
      promptType: FixedTagPromptType.negative,
    );

    final result = matchMetadataFixedTags(
      metadata: NaiImageMetadata(
        negativePrompt: '$heavy, bad hands, watermark',
        model: model,
        ucPreset: UcPresets.heavyApiValue,
      ),
      positiveEntries: const [],
      negativeEntries: [prefix],
    );

    expect(result.fixedNegativePrefixTags, ['bad hands']);
    expect(result.mainNegativePrompt, 'watermark');
  });

  test('highlights fixed tags after the leading UC preset tags', () {
    expect(
      fixedPromptTagIndexes(
        promptTags: const ['lowres', 'bad hands', 'watermark', 'bad hands'],
        prefixEntries: const ['bad hands'],
        suffixEntries: const ['bad hands'],
        leadingTagCount: 1,
      ),
      {1, 3},
    );
    expect(
      fixedPromptTagIndexes(
        promptTags: const ['lowres', 'bad hands'],
        prefixEntries: const [],
        suffixEntries: const ['lowres, bad hands'],
        leadingTagCount: 1,
      ),
      isEmpty,
    );
  });

  test('highlights every tag of a numeric weight that spans several', () {
    expect(
      fixedPromptTagIndexes(
        promptTags: const ['1.3::fog', 'mist::', '1girl', '1.2::rain', 'sun::'],
        prefixEntries: const ['1.3::fog, mist::'],
        suffixEntries: const ['1.2::rain, sun::'],
      ),
      {0, 1, 3, 4},
    );
  });

  test('marks only boundary occurrences of duplicate fixed tags', () {
    expect(
      fixedPromptTagIndexes(
        promptTags: const ['lowres', 'nsfw', 'lowres'],
        prefixEntries: const ['lowres'],
        suffixEntries: const [],
      ),
      {0},
    );
    expect(
      fixedPromptTagIndexes(
        promptTags: const ['lowres', 'nsfw', 'lowres'],
        prefixEntries: const [],
        suffixEntries: const ['lowres'],
      ),
      {2},
    );
  });
}
