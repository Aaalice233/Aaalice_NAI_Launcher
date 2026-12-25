import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_usage_snapshot.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/data/models/metadata/metadata_import_options.dart';
import 'package:nai_launcher/data/models/prompt/random_prompt_result.dart';
import 'package:nai_launcher/data/models/tag_library/tag_library_entry.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/l10n/app_localizations_en.dart';
import 'package:nai_launcher/presentation/providers/fixed_tags_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/prompt_config_provider.dart';
import 'package:nai_launcher/presentation/providers/tag_library_page_provider.dart';
import 'package:nai_launcher/presentation/utils/metadata_import_coordinator.dart';

import '../../../helpers/image_generation_test_environment.dart';

void main() {
  setUpImageGenerationTestEnvironment();

  late List<ImageParams> requests;

  setUp(() => requests = []);

  tearDown(() => Hive.box(StorageKeys.settingsBox).clear());

  Future<ProviderContainer> buildContainer({
    required List<TagLibraryEntry> library,
    required List<FixedTagEntry> fixedTags,
    List<Override> overrides = const [],
  }) async {
    final settings = Hive.box(StorageKeys.settingsBox);
    await settings.put(
      StorageKeys.tagLibraryEntriesData,
      jsonEncode([for (final entry in library) entry.toJson()]),
    );
    await settings.put(
      StorageKeys.fixedTagsData,
      jsonEncode([for (final entry in fixedTags) entry.toJson()]),
    );

    final api = MockNAIImageGenerationApiService();
    when(
      () => api.generateImageStream(
        any(),
        focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
        minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
        focusedSelectionRect: any(named: 'focusedSelectionRect'),
        focusedContextCrop: any(named: 'focusedContextCrop'),
        cancellationLease: any(named: 'cancellationLease'),
      ),
    ).thenAnswer((invocation) {
      requests.add(invocation.positionalArguments.first as ImageParams);
      return Stream.value(ImageStreamChunk.complete(_png(512, 768)));
    });

    final container = ProviderContainer(
      overrides: [
        authNotifierProvider.overrideWith(AuthenticatedAuthNotifier.new),
        naiImageGenerationApiServiceProvider.overrideWithValue(api),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(notificationSettingsNotifierProvider.notifier)
        .setSoundEnabled(false);
    return container;
  }

  ImageParams paramsOf(
    ProviderContainer container, {
    String prompt = '1girl',
    String negativePrompt = 'lowres',
    int nSamples = 1,
  }) => container
      .read(generationParamsNotifierProvider)
      .copyWith(
        prompt: prompt,
        negativePrompt: negativePrompt,
        width: 512,
        height: 768,
        nSamples: nSamples,
      );

  Future<FixedTagUsageSnapshot> generateAndCapture(
    ProviderContainer container,
  ) async {
    await container
        .read(imageGenerationNotifierProvider.notifier)
        .generate(paramsOf(container));
    return container
        .read(imageGenerationNotifierProvider)
        .displayImages
        .single
        .fixedTagUsageSnapshot!;
  }

  Future<List<FixedTagEntry>> importImage(
    ProviderContainer container, {
    required String prompt,
    FixedTagUsageSnapshot? snapshot,
  }) async {
    await MetadataImportCoordinator.apply(
      read: container.read,
      metadata: NaiImageMetadata(
        prompt: prompt,
      ).withFixedTagUsageData(snapshot?.toJson()),
      options: MetadataImportOptions.all(),
      l10n: AppLocalizationsEn(),
    );
    return container.read(fixedTagsNotifierProvider).entries;
  }

  test('固定词里的词库别名展开后才发给 NovelAI', () async {
    final container = await buildContainer(
      library: [
        _library('画风', 'watercolor, soft lighting'),
        _library('通用负面', 'bad hands, extra digits'),
      ],
      fixedTags: [
        _fixed('画风', '<画风>', weight: 1.05),
        _fixed(
          '通用负面',
          '<通用负面>',
          promptType: FixedTagPromptType.negative,
          position: FixedTagPosition.suffix,
          sortOrder: 1,
        ),
      ],
    );

    await container
        .read(imageGenerationNotifierProvider.notifier)
        .generate(paramsOf(container));

    expect(requests.single.prompt, '{watercolor, soft lighting}, 1girl');
    expect(requests.single.negativePrompt, 'lowres, bad hands, extra digits');
  });

  test('随机模式的后续批次同样展开固定词里的别名', () async {
    final container = await buildContainer(
      library: [_library('画风', 'watercolor')],
      fixedTags: [_fixed('画风', '<画风>')],
      overrides: [
        randomPromptModeProvider.overrideWith(_RandomModeOn.new),
        promptConfigNotifierProvider.overrideWith(_ScriptedPromptConfig.new),
      ],
    );
    await container
        .read(generationAutoContinueAllowedProvider.notifier)
        .set(true);

    await container
        .read(imageGenerationNotifierProvider.notifier)
        .generate(paramsOf(container, nSamples: 2));

    expect(requests.map((request) => request.prompt), [
      'watercolor, sunset',
      'watercolor, forest',
    ]);
  });

  test('别名指向带负面块的条目时只取正面部分，固定词自己写的负面块保留', () async {
    final container = await buildContainer(
      library: [_library('爱丽丝', '1girl, blonde hair, negative(red hair)')],
      fixedTags: [
        _fixed('爱丽丝', '<爱丽丝>', weight: 1.05),
        _fixed(
          '字面量',
          'negative(fixed literal)',
          position: FixedTagPosition.suffix,
          sortOrder: 1,
        ),
      ],
    );

    await container
        .read(imageGenerationNotifierProvider.notifier)
        .generate(paramsOf(container, prompt: 'smile'));

    expect(
      requests.single.prompt,
      '{1girl, blonde hair}, smile, negative(fixed literal)',
    );
  });

  test('成对的提示词标记与词库条目同名时原样发送', () async {
    const markup = '<style>\nflat color\n</style>';
    final container = await buildContainer(
      library: [_library('style', markup)],
      fixedTags: [_fixed('style', markup)],
    );

    await container
        .read(imageGenerationNotifierProvider.notifier)
        .generate(paramsOf(container));

    expect(requests.single.prompt, '$markup, 1girl');
  });

  for (final (recorded, weight) in [(true, 1.05), (false, 1.0)]) {
    test('导入带别名固定词的图片时沿用原条目（${recorded ? '有' : '无'}使用记录）', () async {
      final alias = _fixed('画风', '<画风>', weight: weight);
      final container = await buildContainer(
        library: [_library('画风', 'watercolor, soft lighting')],
        fixedTags: [alias],
      );
      final snapshot = await generateAndCapture(container);

      final fixedTags = await importImage(
        container,
        prompt: requests.single.prompt,
        snapshot: recorded ? snapshot : null,
      );

      expect(fixedTags.single.id, alias.id);
      expect(fixedTags.single.enabled, isTrue);
      expect(container.read(generationParamsNotifierProvider).prompt, '1girl');
    });

    test('导入别名没展开过的旧图时沿用原条目（${recorded ? '有' : '无'}使用记录）', () async {
      final alias = _fixed('画风', '<画风>', weight: weight);
      final container = await buildContainer(
        library: [_library('画风', 'watercolor, soft lighting')],
        fixedTags: [alias],
      );

      final fixedTags = await importImage(
        container,
        prompt: '${alias.weightedContent}, 1girl',
        snapshot: recorded ? FixedTagUsageSnapshot.capture([alias]) : null,
      );

      expect(fixedTags.single.id, alias.id);
      expect(fixedTags.single.enabled, isTrue);
      expect(container.read(generationParamsNotifierProvider).prompt, '1girl');
    });
  }

  test('生成后词库条目改了内容，导入时另建图像版本并停用原条目', () async {
    final alias = _fixed('画风', '<画风>');
    final container = await buildContainer(
      library: [_library('画风', 'watercolor')],
      fixedTags: [alias],
    );
    final snapshot = await generateAndCapture(container);
    await container
        .read(tagLibraryPageNotifierProvider.notifier)
        .updateEntry(_library('画风', 'impasto'));

    final fixedTags = await importImage(
      container,
      prompt: requests.single.prompt,
      snapshot: snapshot,
    );

    expect(fixedTags, hasLength(2));
    expect(fixedTags.first.id, alias.id);
    expect(fixedTags.first.enabled, isFalse);
    expect(fixedTags.last.importedFromFixedTagId, alias.id);
    expect(fixedTags.last.content, 'watercolor');
    expect(fixedTags.last.enabled, isTrue);
  });

  test('带停用片段的固定词按实际发出的文本记录，导入时沿用原条目', () async {
    final alias = _fixed('画风', '<画风>, /*disabled:flat color*/');
    final container = await buildContainer(
      library: [_library('画风', 'watercolor')],
      fixedTags: [alias],
    );
    final snapshot = await generateAndCapture(container);

    expect(requests.single.prompt, 'watercolor, 1girl');
    expect(snapshot.entries.single.renderedContent, 'watercolor');

    final fixedTags = await importImage(
      container,
      prompt: requests.single.prompt,
      snapshot: snapshot,
    );

    expect(fixedTags.single.id, alias.id);
    expect(fixedTags.single.enabled, isTrue);
    expect(container.read(generationParamsNotifierProvider).prompt, '1girl');
  });

  test('停用的固定词内容没写完时不拦住生成', () async {
    final container = await buildContainer(
      library: [_library('画风', 'watercolor')],
      fixedTags: [
        _fixed('画风', '<画风>'),
        _fixed('草稿', 'a, /*disabled:b', enabled: false, sortOrder: 1),
      ],
    );

    final snapshot = await generateAndCapture(container);

    expect(requests.single.prompt, 'watercolor, 1girl');
    expect(snapshot.entries.single.name, '画风');
  });

  test('固定词内容没写完时外部处理的结果图照常入库', () async {
    final container = await buildContainer(
      library: const [],
      fixedTags: [_fixed('草稿', 'a, /*disabled:b')],
    );

    final image = await container
        .read(imageGenerationNotifierProvider.notifier)
        .registerExternalImageEntry(_png(64, 64), params: paramsOf(container));

    expect(
      image?.fixedTagUsageSnapshot?.entries.single.content,
      'a, /*disabled:b',
    );
  });
}

TagLibraryEntry _library(String name, String content) => TagLibraryEntry(
  id: 'library-$name',
  name: name,
  content: content,
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

FixedTagEntry _fixed(
  String name,
  String content, {
  double weight = 1,
  FixedTagPosition position = FixedTagPosition.prefix,
  FixedTagPromptType promptType = FixedTagPromptType.positive,
  bool enabled = true,
  int sortOrder = 0,
}) => FixedTagEntry.create(
  name: name,
  content: content,
  weight: weight,
  position: position,
  enabled: enabled,
  promptType: promptType,
  sortOrder: sortOrder,
  sourceEntryId: 'library-$name',
);

class _RandomModeOn extends RandomPromptMode {
  @override
  bool build() => true;
}

class _ScriptedPromptConfig extends PromptConfigNotifier {
  final _prompts = ['sunset', 'forest'];

  @override
  Future<RandomPromptResult> generateRandomPrompt({
    required String model,
    int? seed,
  }) async => RandomPromptResult(mainPrompt: _prompts.removeAt(0));
}

Uint8List _png(int width, int height) =>
    Uint8List.fromList(img.encodePng(img.Image(width: width, height: height)));
