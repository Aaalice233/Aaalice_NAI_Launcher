import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/data/models/character/character_prompt.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_usage_snapshot.dart';
import 'package:nai_launcher/data/models/metadata/metadata_import_options.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/l10n/app_localizations_en.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/fixed_tags_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_params_notifier.dart';
import 'package:nai_launcher/presentation/utils/metadata_import_coordinator.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory hiveTempDir;

  setUpAll(() async {
    hiveTempDir = await Directory.systemTemp.createTemp(
      'metadata_import_coordinator_test_',
    );
    Hive.init(hiveTempDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openLazyBox<dynamic>(StorageKeys.historyBox);
  });

  tearDown(() async {
    await Hive.box(StorageKeys.settingsBox).clear();
    await Hive.lazyBox<dynamic>(StorageKeys.historyBox).clear();
  });

  tearDownAll(() async {
    await Hive.close();
    if (await hiveTempDir.exists()) {
      await hiveTempDir.delete(recursive: true);
    }
  });

  test(
    'applies the same prompt, character, vibe, and precise data as drop',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final preciseBytes = Uint8List.fromList([1, 2, 3, 4]);
      final metadata = NaiImageMetadata(
        prompt: '1girl, sunset',
        characterPrompts: const ['1girl, blue hair'],
        characterNegativePrompts: const ['bad hands'],
        characterInfos: const [
          CharacterPromptInfo(
            prompt: '1girl, blue hair',
            negativePrompt: 'bad hands',
            centerX: 0.24,
            centerY: 0.73,
          ),
        ],
        characterUseCoords: true,
        vibeReferences: [
          VibeReference(
            displayName: 'Imported style',
            vibeEncoding: 'encoded-style',
            thumbnail: Uint8List.fromList([9, 8, 7]),
            sourceType: VibeSourceType.naiv4vibe,
          ),
        ],
        preciseReferenceImages: [base64Encode(preciseBytes)],
        preciseReferenceTypes: const ['character&style'],
        preciseReferenceStrengths: const [0.8],
        preciseReferenceFidelities: const [0.9],
      );
      const options = MetadataImportOptions(
        importNegativePrompt: false,
        importFixedTags: false,
        importQualityTags: false,
        selectedCharacterIndices: [0],
        selectedVibeIndices: [0],
        selectedPreciseReferenceIndices: [0],
      );

      final outcome = await MetadataImportCoordinator.apply(
        read: container.read,
        metadata: metadata,
        options: options,
        l10n: AppLocalizationsEn(),
      );

      final params = container.read(generationParamsNotifierProvider);
      final characters = container.read(characterPromptNotifierProvider);
      expect(outcome.appliedCount, 4);
      expect(params.prompt, '1girl, sunset');
      expect(params.vibeReferencesV4, hasLength(1));
      expect(params.vibeReferencesV4.single.vibeEncoding, 'encoded-style');
      expect(params.preciseReferences, hasLength(1));
      expect(params.preciseReferences.single.image, preciseBytes);
      expect(
        params.preciseReferences.single.type,
        PreciseRefType.characterAndStyle,
      );
      expect(params.preciseReferences.single.strength, 0.8);
      expect(params.preciseReferences.single.fidelity, 0.9);
      expect(characters.characters, hasLength(1));
      expect(characters.characters.single.prompt, '1girl, blue hair');
      expect(characters.characters.single.negativePrompt, 'bad hands');
      expect(characters.globalAiChoice, isFalse);
      expect(
        characters.characters.single.customPosition?.column,
        closeTo(0.24, 0.0001),
      );
      expect(
        characters.characters.single.customPosition?.row,
        closeTo(0.73, 0.0001),
      );
    },
  );

  test('metadata import preserves the precise outfit preference', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    const metadata = NaiImageMetadata(
      preciseReferenceImages: ['AQI='],
      preciseReferenceTypes: ['character_mainoutfit'],
    );
    await MetadataImportCoordinator.apply(
      read: container.read,
      metadata: metadata,
      options: const MetadataImportOptions(
        importPrompt: false,
        importNegativePrompt: false,
        importFixedTags: false,
        importQualityTags: false,
        importCharacterPrompts: false,
        importVibeReferences: false,
        selectedPreciseReferenceIndices: [0],
      ),
      l10n: AppLocalizationsEn(),
    );
    final reference = container
        .read(generationParamsNotifierProvider)
        .preciseReferences
        .single;
    expect(reference.type, PreciseRefType.character);
    expect(reference.preferSameOutfit, isTrue);
    await container
        .read(generationParamsNotifierProvider.notifier)
        .saveGenerationState();
  });

  test(
    'official centers are retained while use_coords false restores AI mode',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      const metadata = NaiImageMetadata(
        characterPrompts: ['1boy, black hair'],
        characterInfos: [
          CharacterPromptInfo(
            prompt: '1boy, black hair',
            centerX: 0.8,
            centerY: 0.2,
          ),
        ],
        characterUseCoords: false,
      );

      await MetadataImportCoordinator.apply(
        read: container.read,
        metadata: metadata,
        options: const MetadataImportOptions(
          importPrompt: false,
          importNegativePrompt: false,
          importFixedTags: false,
          importQualityTags: false,
          selectedCharacterIndices: [0],
        ),
        l10n: AppLocalizationsEn(),
      );

      final characters = container.read(characterPromptNotifierProvider);
      expect(characters.globalAiChoice, isTrue);
      expect(characters.characters.single.customPosition?.column, 0.8);
      expect(characters.characters.single.customPosition?.row, 0.2);
    },
  );

  group('character selection', () {
    const metadata = NaiImageMetadata(
      characterPrompts: ['girl A', 'girl B', 'girl C'],
      characterNegativePrompts: ['neg A', 'neg B', 'neg C'],
      characterInfos: [
        CharacterPromptInfo(
          prompt: 'girl A',
          negativePrompt: 'neg A',
          centerX: 0.1,
          centerY: 0.1,
        ),
        CharacterPromptInfo(
          prompt: 'girl B',
          negativePrompt: 'neg B',
          centerX: 0.5,
          centerY: 0.5,
        ),
        CharacterPromptInfo(
          prompt: 'girl C',
          negativePrompt: 'neg C',
          centerX: 0.9,
          centerY: 0.9,
        ),
      ],
      characterUseCoords: true,
    );

    MetadataImportOptions charactersOnly(List<int> indices) =>
        MetadataImportOptions(
          importPrompt: false,
          importNegativePrompt: false,
          importFixedTags: false,
          importQualityTags: false,
          selectedCharacterIndices: indices,
        );

    List<String> importedPrompts(ProviderContainer container) => container
        .read(characterPromptNotifierProvider)
        .characters
        .map((character) => character.prompt)
        .toList();

    test('imports only checked characters in their original order', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final outcome = await MetadataImportCoordinator.apply(
        read: container.read,
        metadata: metadata,
        options: charactersOnly(const [2, 0]),
        l10n: AppLocalizationsEn(),
      );

      final characters = container
          .read(characterPromptNotifierProvider)
          .characters;
      expect(outcome.appliedCount, 1);
      expect(importedPrompts(container), ['girl A', 'girl C']);
      expect(characters.map((character) => character.negativePrompt), [
        'neg A',
        'neg C',
      ]);
      expect(characters.map((character) => character.name), [
        'Character 1',
        'Character 2',
      ]);
      expect(characters.last.customPosition?.column, closeTo(0.9, 0.0001));
    });

    test('keeps current characters when none is checked', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(characterPromptNotifierProvider.notifier)
        ..clearAllCharacters()
        ..addCharacter(CharacterGender.female, prompt: 'existing');

      final outcome = await MetadataImportCoordinator.apply(
        read: container.read,
        metadata: metadata,
        options: charactersOnly(const []),
        l10n: AppLocalizationsEn(),
      );

      expect(outcome.appliedCount, 0);
      expect(importedPrompts(container), ['existing']);
    });

    test('legacy metadata without character details imports all', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await MetadataImportCoordinator.apply(
        read: container.read,
        metadata: const NaiImageMetadata(
          characterPrompts: ['girl A', 'girl B'],
        ),
        options: charactersOnly(const []),
        l10n: AppLocalizationsEn(),
      );

      expect(importedPrompts(container), ['girl A', 'girl B']);
    });
  });

  test('reimporting the same weighted comma fixed tag stays unique', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    const fragment = '{{{masterpiece, best_quality, year_2024}}}';
    const metadata = NaiImageMetadata(fixedPrefixTags: [fragment]);
    const options = MetadataImportOptions(
      importPrompt: false,
      importNegativePrompt: false,
      importFixedTags: true,
      importFixedPrefix: true,
      importFixedSuffix: false,
      importQualityTags: false,
      importCharacterPrompts: false,
      importVibeReferences: false,
      importPreciseReferences: false,
    );

    await MetadataImportCoordinator.apply(
      read: container.read,
      metadata: metadata,
      options: options,
      l10n: AppLocalizationsEn(),
    );
    await MetadataImportCoordinator.apply(
      read: container.read,
      metadata: metadata,
      options: options,
      l10n: AppLocalizationsEn(),
    );

    final fixedTags = container.read(fixedTagsNotifierProvider).entries;
    expect(fixedTags, hasLength(1));
    expect(fixedTags.single.content, fragment);
    expect(fixedTags.single.enabled, isTrue);
  });

  test('model import preserves the image guidance value', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(generationParamsNotifierProvider.notifier);
    notifier.updateModel(
      ImageModels.animeDiffusionV4Full,
      persist: false,
      followDefaults: false,
    );
    notifier.updateScale(5.5);

    const metadata = NaiImageMetadata(
      model: ImageModels.animeDiffusionV45Full,
      scale: 5.5,
    );
    const options = MetadataImportOptions(
      importPrompt: false,
      importNegativePrompt: false,
      importFixedTags: false,
      importQualityTags: false,
      importCharacterPrompts: false,
      importVibeReferences: false,
      importPreciseReferences: false,
      importScale: true,
      importModel: true,
    );

    final outcome = await MetadataImportCoordinator.apply(
      read: container.read,
      metadata: metadata,
      options: options,
      l10n: AppLocalizationsEn(),
    );

    final params = container.read(generationParamsNotifierProvider);
    expect(outcome.appliedCount, 2);
    expect(params.model, ImageModels.animeDiffusionV45Full);
    expect(params.scale, 5.5);
  });

  test(
    'model import keeps the previous model memory free of image values',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(
        generationParamsNotifierProvider.notifier,
      );
      notifier.updateModel(ImageModels.animeDiffusionV45Full);
      notifier
        ..updateSteps(30)
        ..updateScale(6.0)
        ..updateSampler(Samplers.kDpmpp2m);

      const metadata = NaiImageMetadata(
        model: ImageModels.animeDiffusionV5Full,
        steps: 28,
        scale: 4.0,
        sampler: Samplers.kEulerAncestral,
      );
      const options = MetadataImportOptions(
        importPrompt: false,
        importNegativePrompt: false,
        importFixedTags: false,
        importQualityTags: false,
        importCharacterPrompts: false,
        importVibeReferences: false,
        importPreciseReferences: false,
        importSteps: true,
        importScale: true,
        importSampler: true,
        importModel: true,
      );

      await MetadataImportCoordinator.apply(
        read: container.read,
        metadata: metadata,
        options: options,
        l10n: AppLocalizationsEn(),
      );
      var params = container.read(generationParamsNotifierProvider);
      expect(params.model, ImageModels.animeDiffusionV5Full);
      expect(params.steps, 28);
      expect(params.scale, 4.0);
      expect(params.sampler, Samplers.kEulerAncestral);

      notifier.updateModel(ImageModels.animeDiffusionV45Full);
      params = container.read(generationParamsNotifierProvider);
      expect(params.steps, 30);
      expect(params.scale, 6.0);
      expect(params.sampler, Samplers.kDpmpp2m);
    },
  );

  test(
    'a model-only import round trip persists restored sampling settings',
    () async {
      final first = ProviderContainer();
      try {
        final initial = first.read(generationParamsNotifierProvider);
        expect(initial.model, ImageModels.animeDiffusionV5Full);
        expect(initial.steps, 28);
        expect(initial.scale, 4.0);

        await MetadataImportCoordinator.apply(
          read: first.read,
          metadata: const NaiImageMetadata(
            model: ImageModels.animeDiffusionV45Full,
            steps: 23,
            scale: 5.0,
          ),
          options: const MetadataImportOptions(
            importPrompt: false,
            importNegativePrompt: false,
            importFixedTags: false,
            importQualityTags: false,
            importCharacterPrompts: false,
            importVibeReferences: false,
            importPreciseReferences: false,
            importModel: true,
          ),
          l10n: AppLocalizationsEn(),
        );
        final imported = first.read(generationParamsNotifierProvider);
        expect(imported.model, ImageModels.animeDiffusionV45Full);
        expect(imported.steps, 28);
        expect(imported.scale, 4.0);
        final settings = Hive.box(StorageKeys.settingsBox);
        expect(settings.containsKey(StorageKeys.defaultSteps), isFalse);
        expect(settings.containsKey(StorageKeys.defaultScale), isFalse);

        first.read(generationParamsNotifierProvider.notifier)
          ..updateModel(ImageModels.animeDiffusionV5Full)
          ..updateModel(ImageModels.animeDiffusionV45Full);
        final restored = first.read(generationParamsNotifierProvider);
        expect(restored.steps, 28);
        expect(restored.scale, 4.0);
      } finally {
        first.dispose();
      }

      await Hive.box(StorageKeys.settingsBox).close();
      final settings = await Hive.openBox(StorageKeys.settingsBox);
      final restarted = ProviderContainer();
      addTearDown(restarted.dispose);

      final params = restarted.read(generationParamsNotifierProvider);
      expect(params.model, ImageModels.animeDiffusionV45Full);
      expect(params.steps, 28);
      expect(params.scale, 4.0);
      expect(settings.get(StorageKeys.defaultSteps), params.steps);
      expect(settings.get(StorageKeys.defaultScale), params.scale);
      expect(settings.get(StorageKeys.lastCfgRescale), params.cfgRescale);
      expect(settings.get(StorageKeys.defaultSampler), params.sampler);
      expect(settings.get(StorageKeys.lastNoiseSchedule), params.noiseSchedule);
      expect(settings.get(StorageKeys.lastVarietyPlus), params.varietyPlus);
    },
  );

  test('structured fixed tags replace the enabled scope', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(fixedTagsNotifierProvider.notifier);
    final old = await notifier.addEntry(
      name: 'current',
      content: 'current tag',
    );
    final target = await notifier.addEntry(
      name: 'recorded',
      content: 'recorded tag',
      enabled: false,
    );
    final snapshot = FixedTagUsageSnapshot(
      entries: [FixedTagUsageEntry.fromFixedTag(target, order: 0)],
    );
    final metadata = NaiImageMetadata(
      prompt: 'recorded tag, subject',
      fixedPrefixTags: const ['recorded tag'],
      fixedTagUsageData: snapshot.toJson(),
    );

    await MetadataImportCoordinator.apply(
      read: container.read,
      metadata: metadata,
      options: const MetadataImportOptions(
        importNegativePrompt: false,
        importFixedSuffix: false,
        importQualityTags: false,
        importCharacterPrompts: false,
        importVibeReferences: false,
        importPreciseReferences: false,
      ),
      l10n: AppLocalizationsEn(),
    );

    final entries = container.read(fixedTagsNotifierProvider).entries;
    expect(entries.singleWhere((entry) => entry.id == old.id).enabled, isFalse);
    expect(
      entries.singleWhere((entry) => entry.id == target.id).enabled,
      isTrue,
    );
  });

  test('导入负向固定词时只把剩余内容写入负面提示词', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final fixedTags = container.read(fixedTagsNotifierProvider.notifier);
    final negativeFixed = await fixedTags.addEntry(
      name: 'negative fixed',
      content: 'lowres, bad anatomy',
      promptType: FixedTagPromptType.negative,
      enabled: false,
    );
    final snapshot = FixedTagUsageSnapshot(
      entries: [FixedTagUsageEntry.fromFixedTag(negativeFixed, order: 0)],
    );
    final metadata = NaiImageMetadata(
      prompt: '1girl, blue eyes',
      negativePrompt: 'lowres, bad anatomy, watermark',
      fixedNegativePrefixTags: const ['lowres, bad anatomy'],
      fixedTagUsageData: snapshot.toJson(),
    );

    await MetadataImportCoordinator.apply(
      read: container.read,
      metadata: metadata,
      options: const MetadataImportOptions(
        importFixedPrefix: false,
        importFixedSuffix: false,
        importFixedNegativeSuffix: false,
        importQualityTags: false,
        importCharacterPrompts: false,
        importVibeReferences: false,
        importPreciseReferences: false,
      ),
      l10n: AppLocalizationsEn(),
    );

    final params = container.read(generationParamsNotifierProvider);
    final restoredFixed = container
        .read(fixedTagsNotifierProvider)
        .entries
        .singleWhere((entry) => entry.id == negativeFixed.id);
    expect(params.prompt, '1girl, blue eyes');
    expect(params.negativePrompt, 'watermark');
    expect(restoredFixed.enabled, isTrue);
  });

  group('没有使用记录的图片含带权重的多标签固定词', () {
    Future<ProviderContainer> containerWithFixedTags() async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(fixedTagsNotifierProvider.notifier);
      await notifier.addEntry(
        name: '画风',
        content: 'watercolor, soft lighting',
        weight: 1.05,
      );
      await notifier.addEntry(
        name: '手部',
        content: 'bad hands, extra fingers',
        weight: 0.9,
        position: FixedTagPosition.suffix,
        promptType: FixedTagPromptType.negative,
      );
      return container;
    }

    NaiImageMetadata generatedWith(FixedTagsState fixedTags) =>
        NaiImageMetadata(
          prompt: fixedTags.applyToPrompt('1girl'),
          negativePrompt: fixedTags.applyToNegativePrompt('watermark'),
        );

    Future<void> importImage(
      ProviderContainer container,
      NaiImageMetadata metadata,
    ) => MetadataImportCoordinator.apply(
      read: container.read,
      metadata: metadata,
      options: MetadataImportOptions.all(),
      l10n: AppLocalizationsEn(),
    );

    test('导入后再次生图，提示词与原图一致', () async {
      final container = await containerWithFixedTags();
      final metadata = generatedWith(container.read(fixedTagsNotifierProvider));

      await importImage(container, metadata);

      final params = container.read(generationParamsNotifierProvider);
      final fixedTags = container.read(fixedTagsNotifierProvider);
      expect(params.prompt, '1girl');
      expect(params.negativePrompt, 'watermark');
      expect(fixedTags.applyToPrompt(params.prompt), metadata.prompt);
      expect(
        fixedTags.applyToNegativePrompt(params.negativePrompt),
        metadata.negativePrompt,
      );
    });

    test('生成后改过权重时启用原条目，不另建重复的固定词', () async {
      final container = await containerWithFixedTags();
      final notifier = container.read(fixedTagsNotifierProvider.notifier);
      final sent = container.read(fixedTagsNotifierProvider);
      final metadata = generatedWith(sent);
      final original = sent.entries.first;
      await notifier.updateEntry(original.update(weight: 1.2, enabled: false));

      await importImage(container, metadata);

      final entries = container.read(fixedTagsNotifierProvider).entries;
      expect(entries.map((entry) => entry.id), [
        for (final entry in sent.entries) entry.id,
      ]);
      expect(entries.first.weight, 1.2);
      expect(entries.first.enabled, isTrue);
    });
  });

  group('UC 预设在负向固定前缀之前', () {
    const model = ImageModels.animeDiffusionV45Full;
    final heavy = UcPresets.getPresetContent(model, UcPresetType.heavy);

    Future<({ProviderContainer container, NaiImageMetadata metadata})>
    serverWrittenImage() async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final negativeFixed = await container
          .read(fixedTagsNotifierProvider.notifier)
          .addEntry(
            name: 'negative fixed',
            content: 'lowres, bad anatomy',
            promptType: FixedTagPromptType.negative,
            enabled: false,
          );
      final snapshot = FixedTagUsageSnapshot(
        entries: [FixedTagUsageEntry.fromFixedTag(negativeFixed, order: 0)],
      );
      container.read(generationParamsNotifierProvider.notifier)
        ..updateNegativePrompt('previous negative')
        ..updateUcPreset(UcPresets.noneApiValue);
      final metadata = NaiImageMetadata.fromNaiComment({
        'Comment': jsonEncode({
          'prompt': '1girl, blue eyes',
          'uc': '$heavy, lowres, bad anatomy, watermark',
          'tag_hint_uc_preset': 2,
        }),
        'Source': 'NovelAI Diffusion V4.5 4BDE2A90',
      }).withFixedTagUsageData(snapshot.toJson());
      return (container: container, metadata: metadata);
    }

    test('负面框只留主负面，发送时与原图负面一致', () async {
      final image = await serverWrittenImage();

      await MetadataImportCoordinator.apply(
        read: image.container.read,
        metadata: image.metadata,
        options: MetadataImportOptions.all(),
        l10n: AppLocalizationsEn(),
      );

      final params = image.container.read(generationParamsNotifierProvider);
      final withFixedTags = image.container
          .read(fixedTagsNotifierProvider)
          .applyToNegativePrompt(params.negativePrompt);
      expect(params.negativePrompt, 'watermark');
      expect(params.ucPreset, UcPresets.heavyApiValue);
      expect(
        UcPresets.applyPresetWithNsfwCheck(
          withFixedTags,
          params.prompt,
          model,
          params.ucPreset,
        ),
        image.metadata.negativePrompt,
      );
    });

    test('不导入 UC 预设时保留预设文字，仍去掉固定词', () async {
      final image = await serverWrittenImage();

      await MetadataImportCoordinator.apply(
        read: image.container.read,
        metadata: image.metadata,
        options: MetadataImportOptions.all().copyWith(importUcPreset: false),
        l10n: AppLocalizationsEn(),
      );

      expect(
        image.container.read(generationParamsNotifierProvider).negativePrompt,
        '$heavy, watermark',
      );
    });
  });

  test('fixed-tag restoration changes only the four selected scopes', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(fixedTagsNotifierProvider.notifier);
    final positivePrefix = await notifier.addEntry(
      name: 'positive prefix',
      content: 'old positive prefix',
    );
    final positiveSuffix = await notifier.addEntry(
      name: 'positive suffix',
      content: 'old positive suffix',
      position: FixedTagPosition.suffix,
    );
    final negativePrefix = await notifier.addEntry(
      name: 'negative prefix',
      content: 'old negative prefix',
      promptType: FixedTagPromptType.negative,
    );
    final negativeSuffix = await notifier.addEntry(
      name: 'negative suffix',
      content: 'old negative suffix',
      position: FixedTagPosition.suffix,
      promptType: FixedTagPromptType.negative,
    );
    const snapshot = FixedTagUsageSnapshot(
      entries: [
        FixedTagUsageEntry(
          name: 'image prefix',
          content: 'image positive prefix',
          weight: 1,
          renderedContent: 'image positive prefix',
          position: FixedTagPosition.prefix,
          promptType: FixedTagPromptType.positive,
          order: 0,
        ),
      ],
    );

    await MetadataImportCoordinator.apply(
      read: container.read,
      metadata: NaiImageMetadata(
        prompt: 'image positive prefix, subject',
        fixedPrefixTags: const ['image positive prefix'],
        fixedTagUsageData: snapshot.toJson(),
      ),
      options: const MetadataImportOptions(
        importPrompt: false,
        importNegativePrompt: false,
        importFixedPrefix: true,
        importFixedSuffix: false,
        importFixedNegativePrefix: false,
        importFixedNegativeSuffix: true,
        importQualityTags: false,
        importCharacterPrompts: false,
        importVibeReferences: false,
        importPreciseReferences: false,
      ),
      l10n: AppLocalizationsEn(),
    );

    final entries = container.read(fixedTagsNotifierProvider).entries;
    bool enabled(String id) =>
        entries.singleWhere((entry) => entry.id == id).enabled;
    expect(enabled(positivePrefix.id), isFalse);
    expect(enabled(positiveSuffix.id), isTrue);
    expect(enabled(negativePrefix.id), isTrue);
    expect(enabled(negativeSuffix.id), isFalse);
    expect(
      entries
          .singleWhere((entry) => entry.content == 'image positive prefix')
          .enabled,
      isTrue,
    );
  });

  test('changed fixed tag id creates and reuses an image version', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(fixedTagsNotifierProvider.notifier);
    final current = await notifier.addEntry(name: 'A', content: 'best quality');
    final sameContentEntry = await notifier.addEntry(
      name: 'B',
      content: 'masterpiece',
      enabled: false,
    );
    final snapshot = FixedTagUsageSnapshot(
      entries: [
        FixedTagUsageEntry(
          fixedTagId: current.id,
          name: 'A',
          content: 'masterpiece',
          weight: 1,
          renderedContent: 'masterpiece',
          position: FixedTagPosition.prefix,
          promptType: FixedTagPromptType.positive,
          order: 0,
        ),
      ],
    );
    final metadata = NaiImageMetadata(
      prompt: 'masterpiece, subject',
      fixedPrefixTags: const ['masterpiece'],
      fixedTagUsageData: snapshot.toJson(),
    );
    const options = MetadataImportOptions(
      importNegativePrompt: false,
      importFixedSuffix: false,
      importQualityTags: false,
      importCharacterPrompts: false,
      importVibeReferences: false,
      importPreciseReferences: false,
    );

    for (var i = 0; i < 2; i++) {
      await MetadataImportCoordinator.apply(
        read: container.read,
        metadata: metadata,
        options: options,
        l10n: AppLocalizationsEn(),
      );
    }

    final entries = container.read(fixedTagsNotifierProvider).entries;
    expect(entries, hasLength(3));
    expect(
      entries.singleWhere((entry) => entry.id == current.id).content,
      'best quality',
    );
    final historical = entries.singleWhere(
      (entry) => entry.importedFromFixedTagId == current.id,
    );
    expect(historical.content, 'masterpiece');
    expect(historical.enabled, isTrue);
    expect(
      entries.singleWhere((entry) => entry.id == sameContentEntry.id).enabled,
      isFalse,
    );
  });

  test('unknown legacy prompt asks policy through options', () async {
    Future<bool> apply(UnknownFixedTagPolicy policy) async {
      await Hive.box(StorageKeys.settingsBox).clear();
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final entry = await container
          .read(fixedTagsNotifierProvider.notifier)
          .addEntry(name: 'current', content: 'current tag');
      await MetadataImportCoordinator.apply(
        read: container.read,
        metadata: const NaiImageMetadata(prompt: 'shared subject'),
        options: MetadataImportOptions(
          importNegativePrompt: false,
          importQualityTags: false,
          importCharacterPrompts: false,
          importVibeReferences: false,
          importPreciseReferences: false,
          unknownFixedTagPolicy: policy,
        ),
        l10n: AppLocalizationsEn(),
      );
      return container
          .read(fixedTagsNotifierProvider)
          .entries
          .singleWhere((candidate) => candidate.id == entry.id)
          .enabled;
    }

    expect(await apply(UnknownFixedTagPolicy.disableCurrent), isFalse);
    expect(await apply(UnknownFixedTagPolicy.keepCurrent), isTrue);
  });
}
