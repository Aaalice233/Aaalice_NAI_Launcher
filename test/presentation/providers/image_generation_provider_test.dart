import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/utils/focused_inpaint_input_exception.dart';
import 'package:nai_launcher/core/utils/focused_inpaint_utils.dart';
import 'package:nai_launcher/core/utils/image_save_utils.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/gallery/gallery_index_admission.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/metadata/unified_metadata_parser.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_request_resolution.dart';
import 'package:nai_launcher/presentation/providers/generation/stream_preview_decode.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/local_gallery_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/services/generation_history_storage_service.dart';
import 'package:path/path.dart' as p;

import '../../helpers/controlled_preview_images.dart';
import '../../helpers/corrupt_png.dart';

class MockNAIImageGenerationApiService extends Mock
    implements NAIImageGenerationApiService {}

class _AuthenticatedAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

class _UnauthenticatedAuthNotifier extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}

ProviderContainer _createAuthenticatedContainer({
  List<Override> overrides = const [],
}) {
  return ProviderContainer(
    overrides: [
      authNotifierProvider.overrideWith(_AuthenticatedAuthNotifier.new),
      streamPreviewImageResolverProvider.overrideWithValue(
        resolvedPreviewImage,
      ),
      ...overrides,
    ],
  );
}

class FakeNAIImageEnhancementApiService extends Mock
    implements NAIImageEnhancementApiService {}

class TestSubscriptionNotifier extends SubscriptionNotifier {
  int refreshBalanceCallCount = 0;

  @override
  SubscriptionState build() {
    ref.keepAlive();
    return const SubscriptionState.loaded(
      UserSubscription(
        tier: 3,
        active: true,
        trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 10000),
      ),
    );
  }

  @override
  void schedulePostBillingRefresh({
    Duration delay = SubscriptionNotifier.postBillingRefreshDelay,
  }) {
    refreshBalanceCallCount += 1;
  }
}

class TestLocalGalleryNotifier extends LocalGalleryNotifier {
  @override
  LocalGalleryState build() => const LocalGalleryState(isInitialized: true);

  @override
  Future<GalleryIndexAdmission> addNewlySavedImages(
    List<String> filePaths,
  ) async => GalleryIndexAdmission.added;
}

void main() {
  late Directory hiveTempDir;
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    registerFallbackValue(const ImageParams());
    registerFallbackValue(Uint8List(0));
    hiveTempDir = await Directory.systemTemp.createTemp('nai_launcher_hive_');
    Hive.init(hiveTempDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    await Hive.openLazyBox<dynamic>(StorageKeys.historyBox);
    await Hive.openBox(StorageKeys.statisticsCacheBox);
  });

  tearDownAll(() async {
    await Hive.close();
    if (!await hiveTempDir.exists()) return;

    const attempts = 50;
    for (var attempt = 1; attempt <= attempts; attempt++) {
      try {
        await hiveTempDir.delete(recursive: true);
        return;
      } on FileSystemException {
        if (attempt == attempts) {
          // Windows 可能在关闭后仍持有句柄；hosted runner 用完即弃，交给系统回收
          if (Platform.isWindows) return;
          rethrow;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
  });

  group('ImageGenerationNotifier', () {
    late ProviderContainer container;

    setUp(() {
      container = _createAuthenticatedContainer(
        overrides: [
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );
    });

    tearDown(() async {
      container.dispose();
      await Hive.box(StorageKeys.settingsBox).clear();
    });

    test(
      'GeneratedImage should prefer encoded dimensions over request hints',
      () {
        final image = GeneratedImage.create(
          _validImageBytes(width: 640, height: 960),
          width: 1792,
          height: 896,
        );

        expect(image.width, equals(640));
        expect(image.height, equals(960));
      },
    );

    test('image comparison source accepts enhance grid rounding', () {
      final sourceBytes = _validImageBytes(width: 832, height: 1216);
      final source = ImageComparisonSource.fromBytes(sourceBytes);

      expect(source, isNotNull);
      expect(source!.bytes, orderedEquals(sourceBytes));
      expect(source.bytes, isNot(same(sourceBytes)));

      final compatible = GeneratedImage.create(
        _validImageBytes(width: 1280, height: 1792),
        width: 1280,
        height: 1792,
        comparisonSource: source,
      );
      final incompatible = GeneratedImage.create(
        _validImageBytes(width: 1280, height: 2048),
        width: 1280,
        height: 2048,
        comparisonSource: source,
      );

      expect(compatible.canCompareWithSource, isTrue);
      expect(incompatible.canCompareWithSource, isFalse);
      expect(
        compatible.copyWithFilePath('C:/tmp/result.png').comparisonSource,
        same(source),
      );
    });

    test('failed stream snapshot images should be read-only', () {
      const metadata = NaiImageMetadata(
        prompt: '1girl',
        negativePrompt: 'bad anatomy',
        width: 512,
        height: 768,
      );
      final image = GeneratedImage.create(
        _validImageBytes(width: 512, height: 768),
        width: 512,
        height: 768,
        kind: GeneratedImageKind.failedStreamSnapshot,
        metadata: metadata,
      );

      expect(image.kind, GeneratedImageKind.failedStreamSnapshot);
      expect(image.metadata, same(metadata));
      expect(image.isFailedStreamSnapshot, isTrue);
      expect(image.canSave, isFalse);
      expect(image.canFavorite, isFalse);
      expect(image.canUseAsGenerationInput, isFalse);
      expect(image.canBulkSelect, isFalse);
      expect(image.canDrag, isFalse);

      final savedCopy = image.copyWithFilePath('C:/tmp/should-not-happen.png');
      expect(savedCopy.kind, GeneratedImageKind.failedStreamSnapshot);
      expect(savedCopy.metadata, same(metadata));
      expect(savedCopy.canSave, isFalse);
    });

    test(
      'logged-out generation publishes the login prompt before side effects',
      () async {
        final unauthenticatedContainer = ProviderContainer(
          overrides: [
            authNotifierProvider.overrideWith(_UnauthenticatedAuthNotifier.new),
          ],
        );
        addTearDown(unauthenticatedContainer.dispose);
        final params = unauthenticatedContainer.read(
          generationParamsNotifierProvider,
        );

        await unauthenticatedContainer
            .read(imageGenerationNotifierProvider.notifier)
            .generate(params);

        final request = unauthenticatedContainer.read(
          authPromptRequestProvider,
        );
        expect(request?.reason, AuthPromptReason.imageGeneration);
        expect(
          unauthenticatedContainer
              .read(imageGenerationNotifierProvider)
              .isGenerating,
          isFalse,
        );
      },
    );

    test(
      'ordinary inpaint and a focus fallback reject the illegal whole size before transport',
      () async {
        final api = MockNAIImageGenerationApiService();
        final local = _createAuthenticatedContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
          ],
        );
        addTearDown(local.dispose);
        final params = ImageParams(
          width: 1664,
          height: 2432,
          action: ImageGenerationAction.infill,
          sourceImage: _validImageBytes(width: 384, height: 256),
          maskImage: _validMaskBytes(width: 320, height: 256),
        );
        for (final enabled in [false, true]) {
          await local
              .read(imageGenerationNotifierProvider.notifier)
              .generate(
                params,
                focusedOverride: GenerationFocusedSnapshot(
                  enabled: enabled,
                  minimumContextMegaPixels: 96,
                ),
              );
          expect(
            local.read(imageGenerationNotifierProvider).errorMessage,
            'GENERATION_ERROR_INVALID_RESOLUTION|1664|2432|1472|2112',
          );
        }
        verifyZeroInteractions(api);
      },
    );

    test(
      'invalid frames and an overlong focused request never reach transport',
      () async {
        final api = MockNAIImageGenerationApiService();
        final local = _createAuthenticatedContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
          ],
        );
        addTearDown(local.dispose);
        final source = _validImageBytes(width: 512, height: 256);
        final mask = _validMaskBytes(width: 512, height: 256);
        for (final (frame, expected) in [
          (
            const Rect.fromLTWH(-1, 0, 256, 256),
            equals(FocusedInpaintInputException.invalidCropCode),
          ),
          (
            const Rect.fromLTWH(0, 0, 64, 64),
            equals(FocusedInpaintInputException.invalidCropCode),
          ),
          (
            const Rect.fromLTWH(0, 100, 512, 16),
            startsWith('GENERATION_ERROR_INVALID_RESOLUTION|5760|128|'),
          ),
        ]) {
          local
              .read(imageWorkflowControllerProvider.notifier)
              .applyInpaintEditorResult(
                sourceImage: source,
                sourceWidth: 512,
                sourceHeight: 256,
                maskImage: mask,
                sourceIsOutpaint: false,
                focusedInpaintEnabled: true,
                minimumContextMegaPixels: 96,
                focusedSelectionRect: null,
                focusedContextCrop: frame,
              );
          await local
              .read(imageGenerationNotifierProvider.notifier)
              .generate(local.read(generationParamsNotifierProvider));
          expect(
            local.read(imageGenerationNotifierProvider).errorMessage,
            expected,
          );
        }
        verifyZeroInteractions(api);
      },
    );

    test('unreadable focused images fail locally before transport', () async {
      final api = MockNAIImageGenerationApiService();
      final local = _createAuthenticatedContainer(
        overrides: [
          naiImageGenerationApiServiceProvider.overrideWithValue(api),
        ],
      );
      addTearDown(local.dispose);
      final source = _validImageBytes(width: 128, height: 128);
      final mask = _validMaskBytes(width: 128, height: 128);
      for (final (sourceInput, maskInput) in [
        (corruptPngPixelData(source), mask),
        (source, corruptPngPixelData(mask)),
        (Uint8List.fromList([0]), mask),
      ]) {
        await local
            .read(imageGenerationNotifierProvider.notifier)
            .generate(
              ImageParams(
                width: 128,
                height: 128,
                action: ImageGenerationAction.infill,
                sourceImage: sourceInput,
                maskImage: maskInput,
              ),
              focusedOverride: const GenerationFocusedSnapshot(
                enabled: true,
                minimumContextMegaPixels: 96,
              ),
            );
        final state = local.read(imageGenerationNotifierProvider);
        expect(state.status, GenerationStatus.error);
        expect(
          state.errorMessage,
          FocusedInpaintInputException.decodeFailedCode,
        );
      }
      verifyZeroInteractions(api);
    });

    test(
      'a cancelled preflight cannot overwrite a newer input error',
      () async {
        final started = Completer<void>();
        final previous = Completer<FocusedInpaintGeometry?>();
        final api = MockNAIImageGenerationApiService();
        final local = _createAuthenticatedContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(api),
            focusedRequestGeometryProvider.overrideWith((ref, input) {
              started.complete();
              return previous.future;
            }),
          ],
        );
        addTearDown(local.dispose);
        final generation = local.read(imageGenerationNotifierProvider.notifier);
        final pending = generation.generate(
          ImageParams(
            width: 128,
            height: 128,
            action: ImageGenerationAction.infill,
            sourceImage: _validImageBytes(width: 128, height: 128),
            maskImage: _validMaskBytes(width: 128, height: 128),
          ),
          focusedOverride: const GenerationFocusedSnapshot(
            enabled: true,
            minimumContextMegaPixels: 96,
          ),
        );
        await started.future;
        generation.cancel();
        await generation.generate(const ImageParams(width: 1080, height: 1920));
        previous.completeError(
          const FocusedInpaintInputException.decodeFailed(
            FocusedInpaintInput.source,
          ),
        );
        await pending;
        expect(
          local.read(imageGenerationNotifierProvider).errorMessage,
          'GENERATION_ERROR_INVALID_RESOLUTION|1080|1920|1088|1920',
        );
        verifyZeroInteractions(api);
      },
    );

    test('rejects non-64-grid resolution before sending a request', () async {
      container.read(subscriptionNotifierProvider);
      final params = container
          .read(generationParamsNotifierProvider)
          .copyWith(width: 1080, height: 1920);

      await container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(params);

      final state = container.read(imageGenerationNotifierProvider);
      expect(state.status, GenerationStatus.error);
      expect(
        state.errorMessage,
        'GENERATION_ERROR_INVALID_RESOLUTION|1080|1920|1088|1920',
      );
      final subscriptionNotifier =
          container.read(subscriptionNotifierProvider.notifier)
              as TestSubscriptionNotifier;
      expect(subscriptionNotifier.refreshBalanceCallCount, 1);
    });

    test(
      'publishes an explicit random-mode error for unknown models',
      () async {
        container.read(subscriptionNotifierProvider);
        container.read(randomPromptModeProvider.notifier).set(true);
        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(model: 'future-unknown-model', prompt: 'fixture prompt');

        await container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(params);

        final state = container.read(imageGenerationNotifierProvider);
        expect(state.status, GenerationStatus.error);
        expect(
          state.errorMessage,
          'GENERATION_ERROR_UNSUPPORTED_RANDOM_MODEL|future-unknown-model',
        );
      },
    );

    test(
      'externally supplied prompts bypass random mode while page runs keep it',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        ImageParams? capturedParams;
        when(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer((invocation) async {
          capturedParams = invocation.positionalArguments.first as ImageParams;
          return ([_validImageBytes(width: 512, height: 768)], <int, String>{});
        });
        when(
          () => mockApiService.generateImageStream(
            any(),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer((_) => const Stream.empty());
        container.dispose();
        container = _createAuthenticatedContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        container.read(subscriptionNotifierProvider);
        container.read(randomPromptModeProvider.notifier).set(true);
        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(
              model: 'future-unknown-model',
              prompt: 'agent prompt',
              width: 512,
              height: 768,
            );

        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );

        await notifier.generate(params);
        expect(
          container.read(imageGenerationNotifierProvider).errorMessage,
          'GENERATION_ERROR_UNSUPPORTED_RANDOM_MODEL|future-unknown-model',
        );
        expect(capturedParams, isNull);

        await notifier.generate(
          params,
          preserveCharacterSnapshot: true,
          bypassRandomPrompt: true,
        );
        final state = container.read(imageGenerationNotifierProvider);
        expect(state.status, GenerationStatus.completed);
        expect(capturedParams?.prompt, 'agent prompt');
        expect(container.read(randomPromptModeProvider), isTrue);
      },
    );

    test(
      'generate applies positive and negative fixed tags before request',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        ImageParams? capturedParams;

        when(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer((invocation) async {
          capturedParams = invocation.positionalArguments.first as ImageParams;
          return ([_validImageBytes(width: 512, height: 768)], <int, String>{});
        });
        when(
          () => mockApiService.generateImageStream(
            any(),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer((_) => const Stream.empty());

        final fixedEntries = [
          FixedTagEntry.create(
            name: 'positive-prefix',
            content: 'masterpiece',
            position: FixedTagPosition.prefix,
            sortOrder: 0,
          ),
          FixedTagEntry.create(
            name: 'positive-suffix',
            content: 'cinematic lighting',
            position: FixedTagPosition.suffix,
            sortOrder: 1,
          ),
          FixedTagEntry.create(
            name: 'negative-prefix',
            content: 'bad anatomy',
            position: FixedTagPosition.prefix,
            promptType: FixedTagPromptType.negative,
            sortOrder: 2,
          ),
          FixedTagEntry.create(
            name: 'negative-suffix',
            content: 'text',
            position: FixedTagPosition.suffix,
            promptType: FixedTagPromptType.negative,
            sortOrder: 3,
          ),
        ];
        await Hive.box(StorageKeys.settingsBox).put(
          StorageKeys.fixedTagsData,
          jsonEncode(fixedEntries.map((entry) => entry.toJson()).toList()),
        );

        container.dispose();
        container = _createAuthenticatedContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        container.read(subscriptionNotifierProvider);

        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(prompt: '1girl', negativePrompt: 'bad hands');
        await container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(params);

        expect(capturedParams, isNotNull);
        expect(
          capturedParams!.prompt,
          equals('masterpiece, 1girl, cinematic lighting'),
        );
        expect(
          capturedParams!.negativePrompt,
          equals('bad anatomy, bad hands, text'),
        );
        final subscriptionNotifier =
            container.read(subscriptionNotifierProvider.notifier)
                as TestSubscriptionNotifier;
        expect(subscriptionNotifier.refreshBalanceCallCount, 1);
      },
    );

    test(
      'imagesPerRequest sends multi-sample requests without comparison sources',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        final firstImage = _validImageBytes(width: 512, height: 768);
        final secondImage = _validImageBytes(width: 512, height: 768);
        final thirdImage = _validImageBytes(width: 512, height: 768);
        final requestSampleCounts = <int>[];

        when(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer((_) async => fail('non-stream fallback was not expected'));
        when(
          () => mockApiService.generateImageCancellable(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer(
          (_) async => fail('cancellable fallback was not expected'),
        );
        when(
          () => mockApiService.generateImageStream(
            any(),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer((invocation) {
          final params = invocation.positionalArguments.first as ImageParams;
          requestSampleCounts.add(params.nSamples);
          return Stream<ImageStreamChunk>.fromIterable([
            ImageStreamChunk.complete(firstImage, sampleIndex: 0),
            ImageStreamChunk.complete(secondImage, sampleIndex: 1),
            ImageStreamChunk.complete(thirdImage, sampleIndex: 2),
          ]);
        });

        container.dispose();
        container = _createAuthenticatedContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);
        container.read(imagesPerRequestProvider.notifier).set(3);
        await container
            .read(generationAutoContinueAllowedProvider.notifier)
            .set(true);
        container.read(subscriptionNotifierProvider);

        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(
              prompt: 'multi sample',
              width: 512,
              height: 768,
              nSamples: 2,
            );

        await container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(params);

        final state = container.read(imageGenerationNotifierProvider);
        expect(requestSampleCounts, equals([3, 3]));
        expect(state.status, GenerationStatus.completed);
        expect(state.currentImages, hasLength(6));
        expect(state.displayImages, hasLength(6));
        expect(
          state.currentImages.every((image) => image.comparisonSource == null),
          isTrue,
        );
        final subscriptionNotifier =
            container.read(subscriptionNotifierProvider.notifier)
                as TestSubscriptionNotifier;
        expect(subscriptionNotifier.refreshBalanceCallCount, 1);
      },
    );

    test('img2img batch results share one comparison source', () async {
      final mockApiService = MockNAIImageGenerationApiService();
      final source = _validImageBytes(width: 640, height: 960);
      final firstImage = _validImageBytes(width: 640, height: 960);
      final secondImage = _validImageBytes(width: 640, height: 960);

      when(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((_) async => fail('img2img batch should use stream'));
      when(
        () => mockApiService.generateImageCancellable(
          any(),
          onProgress: any(named: 'onProgress'),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((_) async => fail('img2img batch should use stream'));
      when(
        () => mockApiService.generateImageStream(
          any(),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer(
        (_) => Stream<ImageStreamChunk>.fromIterable([
          ImageStreamChunk.complete(firstImage, sampleIndex: 0),
          ImageStreamChunk.complete(secondImage, sampleIndex: 1),
        ]),
      );

      container.dispose();
      container = _createAuthenticatedContainer(
        overrides: [
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );
      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setAutoSave(false);
      container.read(imagesPerRequestProvider.notifier).set(2);
      container
          .read(imageWorkflowControllerProvider.notifier)
          .replaceSourceImage(source);

      final params = container.read(generationParamsNotifierProvider);
      expect(params.action, ImageGenerationAction.img2img);
      await container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(params.copyWith(nSamples: 1));

      final images = container
          .read(imageGenerationNotifierProvider)
          .currentImages;
      expect(images, hasLength(2));
      expect(images.first.comparisonSource, isNotNull);
      expect(images.last.comparisonSource, same(images.first.comparisonSource));
      expect(images.first.comparisonSource!.bytes, orderedEquals(source));
      expect(images.every((image) => image.canCompareWithSource), isTrue);
    });

    test(
      'registerExternalImage should prepend external result to history',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);

        await notifier.registerExternalImage(
          _validImageBytes(width: 640, height: 960),
          params: params,
        );

        final state = container.read(imageGenerationNotifierProvider);

        expect(state.history, hasLength(1));
        expect(state.history.first.width, equals(640));
        expect(state.history.first.height, equals(960));
        expect(state.currentImages, isEmpty);
        expect(state.displayImages, isEmpty);
      },
    );

    test('an external result leaves the shown error in place', () async {
      final notifier = container.read(imageGenerationNotifierProvider.notifier);
      final params = container.read(generationParamsNotifierProvider);
      await notifier.generate(params.copyWith(width: 1080, height: 1920));
      final error = container
          .read(imageGenerationNotifierProvider)
          .errorMessage;
      expect(error, isNotNull);

      final image = await notifier.registerExternalImageEntry(
        _validImageBytes(width: 64, height: 64),
        params: params,
        filePath: 'gallery/result.png',
      );

      final state = container.read(imageGenerationNotifierProvider);
      expect(state.history.single, same(image));
      expect(image?.filePath, 'gallery/result.png');
      expect(state.errorMessage, error);
    });

    test(
      'registerExternalImage should attach comparison source to transforms',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final source = _validImageBytes(width: 640, height: 960);

        await notifier.registerExternalImage(
          _validImageBytes(width: 1280, height: 1920),
          params: params,
          comparisonSourceImage: source,
        );

        final image = container
            .read(imageGenerationNotifierProvider)
            .history
            .single;
        expect(image.comparisonSource, isNotNull);
        expect(image.comparisonSource!.bytes, orderedEquals(source));
        expect(image.comparisonSource!.bytes, isNot(same(source)));
        expect(
          () => image.comparisonSource!.bytes[0] = 0,
          throwsA(isA<UnsupportedError>()),
        );
        expect(image.canCompareWithSource, isTrue);
      },
    );

    test(
      'consecutive external transforms reuse the same comparison source',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final source = _validImageBytes(width: 64, height: 96, colorValue: 1);
        final result = _validImageBytes(width: 128, height: 192);

        await notifier.registerExternalImage(
          result,
          params: params,
          comparisonSourceImage: source,
        );
        await notifier.registerExternalImage(
          result,
          params: params,
          comparisonSourceImage: Uint8List.fromList(source),
        );

        final history = container.read(imageGenerationNotifierProvider).history;
        expect(history, hasLength(2));
        expect(
          history.first.comparisonSource,
          same(history.last.comparisonSource),
        );
      },
    );

    test('different sources are never reused across transforms', () async {
      final notifier = container.read(imageGenerationNotifierProvider.notifier);
      final params = container.read(generationParamsNotifierProvider);
      final result = _validImageBytes(width: 128, height: 192);

      await notifier.registerExternalImage(
        result,
        params: params,
        comparisonSourceImage: _validImageBytes(
          width: 64,
          height: 96,
          colorValue: 1,
        ),
      );
      await notifier.registerExternalImage(
        result,
        params: params,
        comparisonSourceImage: _validImageBytes(
          width: 64,
          height: 96,
          colorValue: 2,
        ),
      );

      final history = container.read(imageGenerationNotifierProvider).history;
      expect(history, hasLength(2));
      expect(
        history.first.comparisonSource,
        isNot(same(history.last.comparisonSource)),
      );
    });

    test(
      'evicted and cleared histories do not retain comparison sources',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final result = _validImageBytes(width: 128, height: 192);
        final originalSourceBytes = _validImageBytes(
          width: 64,
          height: 96,
          colorValue: 1,
        );

        await notifier.registerExternalImage(
          result,
          params: params,
          comparisonSourceImage: originalSourceBytes,
          embedNaiMetadata: false,
        );
        final evictedSource = container
            .read(imageGenerationNotifierProvider)
            .history
            .single
            .comparisonSource;

        for (
          var index = 0;
          index < GenerationResultLifecycleService.historyLimit;
          index++
        ) {
          await notifier.registerExternalImage(
            result,
            params: params,
            comparisonSourceImage: _validImageBytes(
              width: 64,
              height: 96,
              colorValue: index + 2,
            ),
            embedNaiMetadata: false,
          );
        }

        expect(
          container.read(imageGenerationNotifierProvider).history,
          hasLength(GenerationResultLifecycleService.historyLimit),
        );
        await notifier.registerExternalImage(
          result,
          params: params,
          comparisonSourceImage: originalSourceBytes,
          embedNaiMetadata: false,
        );
        final sourceAfterEviction = container
            .read(imageGenerationNotifierProvider)
            .history
            .first
            .comparisonSource;
        expect(sourceAfterEviction, isNot(same(evictedSource)));

        notifier.clearHistory();
        final clearedState = container.read(imageGenerationNotifierProvider);
        expect(clearedState.currentImages, isEmpty);
        expect(clearedState.history, isEmpty);
        expect(clearedState.displayImages, isEmpty);

        await notifier.registerExternalImage(
          result,
          params: params,
          comparisonSourceImage: originalSourceBytes,
          embedNaiMetadata: false,
        );
        final sourceAfterClear = container
            .read(imageGenerationNotifierProvider)
            .history
            .single
            .comparisonSource;
        expect(sourceAfterClear, isNot(same(sourceAfterEviction)));
        await notifier.flushGenerationHistory();
      },
    );

    test(
      'clearHistory removes unreadable and queued records before new saves',
      () async {
        final box = Hive.lazyBox<dynamic>(StorageKeys.historyBox);
        const orderKey = 'generation_history_v1_order';
        const recordPrefix = 'generation_history_v1_record_';
        final bytes = _validImageBytes(width: 64, height: 64);
        final raw = {'bytes': bytes, 'width': 64, 'height': 64};
        await box.putAll({
          orderKey: ['kept', 'unreadable'],
          '${recordPrefix}kept': raw,
          '${recordPrefix}unreadable': {...raw, 'kind': 42},
        });

        final storage = GenerationHistoryStorageService();
        final historyContainer = _createAuthenticatedContainer(
          overrides: [
            generationHistoryStorageServiceProvider.overrideWithValue(storage),
            localGalleryNotifierProvider.overrideWith(
              TestLocalGalleryNotifier.new,
            ),
          ],
        );
        addTearDown(() async {
          historyContainer.dispose();
          await storage.flush();
          await box.clear();
        });
        final notifier = historyContainer.read(
          imageGenerationNotifierProvider.notifier,
        );
        await notifier.ensureGenerationHistoryRestored();
        expect(
          historyContainer
              .read(imageGenerationNotifierProvider)
              .history
              .single
              .id,
          'kept',
        );

        final earlierSave = storage.persistImages(
          changedImages: [
            GeneratedImage(id: 'queued', bytes: bytes, width: 64, height: 64),
          ],
          order: const ['queued', 'kept'],
        );
        notifier.clearHistory();
        await earlierSave;
        await notifier.flushGenerationHistory();
        expect(box.keys.toSet(), {orderKey});
        expect(await box.get(orderKey), isEmpty);

        await notifier.registerExternalImage(
          bytes,
          params: const ImageParams(),
          embedNaiMetadata: false,
        );
        await notifier.flushGenerationHistory();
        final newImage = historyContainer
            .read(imageGenerationNotifierProvider)
            .history
            .single;
        expect(await box.get(orderKey), [newImage.id]);
        expect(box.keys.toSet(), {orderKey, '$recordPrefix${newImage.id}'});
      },
    );

    test(
      'registerExternalImage should save image locally when requested',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final tempDir = await Directory.systemTemp.createTemp(
          'nai_launcher_director_',
        );
        addTearDown(() => tempDir.delete(recursive: true));

        await notifier.registerExternalImage(
          _validImageBytes(width: 512, height: 768),
          params: params,
          saveToLocal: true,
          saveDirectoryPath: tempDir.path,
          syncToGalleryIndex: false,
        );

        final savedImage = container
            .read(imageGenerationNotifierProvider)
            .history
            .first;
        expect(savedImage.filePath, isNotNull);
        expect(File(savedImage.filePath!).existsSync(), isTrue);
      },
    );

    test(
      'registerExternalImage with a shared createdAt names sibling outputs identically except the suffix',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final tempDir = await Directory.systemTemp.createTemp(
          'nai_launcher_director_siblings_',
        );
        addTearDown(() => tempDir.delete(recursive: true));
        final createdAt = DateTime(2026, 1, 2, 3, 4, 5);
        const suffixes = <String>['_blend', '_generated', '_masked'];

        final savedPaths = <String>[];
        for (final suffix in suffixes) {
          final savedPath = await notifier.registerExternalImage(
            _validImageBytes(width: 512, height: 768),
            params: params,
            saveToLocal: true,
            saveDirectoryPath: tempDir.path,
            syncToGalleryIndex: false,
            fileNameSuffix: suffix,
            createdAt: createdAt,
          );
          savedPaths.add(savedPath!);
        }

        final history = container
            .read(imageGenerationNotifierProvider)
            .history
            .take(suffixes.length);
        expect(history.map((image) => image.createdAt).toSet(), {createdAt});
        expect(
          {for (final image in history) image.filePath: image.fileNameSuffix},
          {
            for (final (index, path) in savedPaths.indexed)
              path: suffixes[index],
          },
        );
        final stems = savedPaths.map(p.basenameWithoutExtension).toList();
        final sharedStems = <String>{
          for (final (index, stem) in stems.indexed)
            stem.substring(0, stem.length - suffixes[index].length),
        };
        for (final (index, stem) in stems.indexed) {
          expect(stem, endsWith(suffixes[index]));
        }
        expect(sharedStems, hasLength(1));
        expect(sharedStems.single, startsWith('03-04-05'));
        expect(savedPaths.map(p.dirname).toSet(), hasLength(1));
      },
    );

    test(
      'registerExternalImage should preserve original bytes when metadata embedding is disabled',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final comfyPrompt = jsonEncode({
          '1': {
            'class_type': 'LoadImage',
            'inputs': {'image': 'launcher_input.png'},
          },
          '2': {
            'class_type': 'SaveImage',
            'inputs': {'filename_prefix': 'SeedVR2'},
          },
        });
        final originalBytes = UnifiedMetadataParser.embedTextChunkOnly(
          _validImageBytes(width: 512, height: 768),
          'prompt',
          comfyPrompt,
        );
        final tempDir = await Directory.systemTemp.createTemp(
          'nai_launcher_seedvr2_raw_',
        );
        addTearDown(() => tempDir.delete(recursive: true));

        await notifier.registerExternalImage(
          originalBytes,
          params: params,
          saveToLocal: true,
          saveDirectoryPath: tempDir.path,
          syncToGalleryIndex: false,
          embedNaiMetadata: false,
        );

        final savedImage = container
            .read(imageGenerationNotifierProvider)
            .history
            .first;
        final savedBytes = await File(savedImage.filePath!).readAsBytes();

        expect(savedImage.preserveOriginalBytesOnSave, isTrue);
        expect(savedImage.bytes, orderedEquals(originalBytes));
        expect(savedBytes, orderedEquals(originalBytes));
        final textData = UnifiedMetadataParser.extractPngTextData(savedBytes);
        expect(textData['prompt'], comfyPrompt);
        expect(textData, isNot(contains('Comment')));
      },
    );

    test(
      'registerExternalImage should prepend external result to current display',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final existing = GeneratedImage.create(
          _validImageBytes(width: 640, height: 960),
          width: 640,
          height: 960,
        );

        notifier.state = notifier.state.copyWith(
          currentImages: [existing],
          history: [existing],
          displayImages: [existing],
        );

        await notifier.registerExternalImage(
          _validImageBytes(width: 1280, height: 1920),
          params: params,
          width: 1280,
          height: 1920,
          addToDisplay: true,
        );

        final state = container.read(imageGenerationNotifierProvider);

        expect(state.currentImages, hasLength(2));
        expect(state.currentImages.first.width, equals(1280));
        expect(state.currentImages.first.height, equals(1920));
        expect(state.currentImages[1].id, equals(existing.id));
        expect(state.history.first.id, equals(state.currentImages.first.id));
        expect(
          state.displayImages.first.id,
          equals(state.currentImages.first.id),
        );
        expect(state.displayWidth, equals(1280));
        expect(state.displayHeight, equals(1920));
      },
    );

    test(
      'registerExternalImage should replace current display for upscale results',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container.read(generationParamsNotifierProvider);
        final existing = GeneratedImage.create(
          _validImageBytes(width: 640, height: 960),
          width: 640,
          height: 960,
        );

        notifier.state = notifier.state.copyWith(
          currentImages: [existing],
          history: [existing],
          displayImages: [existing],
        );

        await notifier.registerExternalImage(
          _validImageBytes(width: 1280, height: 1920),
          params: params,
          width: 1280,
          height: 1920,
          replaceCurrentDisplay: true,
        );

        final state = container.read(imageGenerationNotifierProvider);

        expect(state.currentImages, hasLength(1));
        expect(state.displayImages, hasLength(1));
        expect(state.currentImages.single.width, equals(1280));
        expect(state.currentImages.single.height, equals(1920));
        expect(
          state.displayImages.single.id,
          equals(state.currentImages.single.id),
        );
        expect(state.history, hasLength(2));
        expect(state.history.first.id, equals(state.currentImages.single.id));
        expect(state.history.last.id, equals(existing.id));
        expect(state.displayWidth, equals(1280));
        expect(state.displayHeight, equals(1920));
      },
    );

    test(
      'registerExternalImage should rewrite embedded metadata resolution',
      () async {
        final notifier = container.read(
          imageGenerationNotifierProvider.notifier,
        );
        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(
              prompt: 'source prompt',
              negativePrompt: 'source negative',
              width: 640,
              height: 960,
              seed: 123456,
              qualityToggle: false,
              ucPreset: 3,
            );
        final upscaledBytes = await _buildImageWithEmbeddedMetadata(
          imageWidth: 1280,
          imageHeight: 1920,
          metadataWidth: 640,
          metadataHeight: 960,
          prompt: 'source prompt',
          negativePrompt: 'source negative',
          seed: 123456,
          qualityToggle: false,
          ucPreset: 3,
        );

        await notifier.registerExternalImage(
          upscaledBytes,
          params: params,
          width: 1280,
          height: 1920,
        );

        final storedBytes = container
            .read(imageGenerationNotifierProvider)
            .history
            .first
            .bytes;
        final parsed = UnifiedMetadataParser.parseFromPng(storedBytes);

        expect(parsed.success, isTrue);
        expect(parsed.metadata?.width, equals(1280));
        expect(parsed.metadata?.height, equals(1920));
        expect(parsed.metadata?.prompt, equals('source prompt'));
      },
    );

    test('generate should保留重绘会话状态并使用流式 focused inpaint', () async {
      final mockApiService = MockNAIImageGenerationApiService();
      final originalSource = _validImageBytes(width: 640, height: 960);
      final originalMask = _validMaskBytes(width: 640, height: 960);
      // API 服务贴回后的结果自带服务端元数据，尺寸已校正为整图。
      final composedResult = await _buildImageWithEmbeddedMetadata(
        imageWidth: 640,
        imageHeight: 960,
        metadataWidth: 640,
        metadataHeight: 960,
        prompt: 'focused server prompt',
        negativePrompt: 'focused server negative',
        seed: 9876,
      );
      when(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((_) async => fail('focused inpaint should use stream'));
      when(
        () => mockApiService.generateImageStream(
          any(),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer(
        (_) => Stream<ImageStreamChunk>.fromIterable([
          ImageStreamChunk.complete(composedResult),
        ]),
      );

      container.dispose();
      container = _createAuthenticatedContainer(
        overrides: [
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          localGalleryNotifierProvider.overrideWith(
            TestLocalGalleryNotifier.new,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );

      final workflowNotifier = container.read(
        imageWorkflowControllerProvider.notifier,
      );
      final notifier = container.read(imageGenerationNotifierProvider.notifier);
      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);
      final tempDir = await Directory.systemTemp.createTemp(
        'nai_launcher_focus_output_',
      );
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setCustomPath(tempDir.path);
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setAutoSave(true);

      workflowNotifier.replaceSourceImage(originalSource);
      workflowNotifier.enterInpaintMode();
      workflowNotifier.onMaskChanged(originalMask);
      workflowNotifier.setFocusedInpaintEnabled(true);
      workflowNotifier.setMinimumContextMegaPixels(120);
      workflowNotifier.setFocusedSelectionRect(
        const Rect.fromLTWH(120, 140, 280, 320),
      );

      final params = container
          .read(generationParamsNotifierProvider)
          .copyWith(width: 1664, height: 2432);
      await notifier.generate(params);

      final updatedParams = container.read(generationParamsNotifierProvider);
      final workflow = container.read(imageWorkflowControllerProvider);
      final generationState = container.read(imageGenerationNotifierProvider);

      expect(updatedParams.maskImage, equals(originalMask));
      expect(updatedParams.sourceImage, equals(originalSource));
      expect(workflow.mode, ImageWorkflowMode.inpaint);
      expect(generationState.history.single.width, equals(640));
      expect(generationState.history.single.height, equals(960));
      expect(generationState.displayWidth, equals(640));
      expect(generationState.displayHeight, equals(960));
      expect(generationState.history.single.filePath, isNotNull);
      final savedResult = UnifiedMetadataParser.parseFromPng(
        await File(generationState.history.single.filePath!).readAsBytes(),
      );
      expect(savedResult.success, isTrue);
      expect(savedResult.metadata?.prompt, equals('focused server prompt'));
      expect(savedResult.metadata?.seed, equals(9876));
      expect(savedResult.metadata?.width, equals(640));
      expect(savedResult.metadata?.height, equals(960));

      verify(
        () => mockApiService.generateImageStream(
          any(),
          focusedInpaintEnabled: true,
          minimumContextMegaPixels: 120,
          focusedSelectionRect: const Rect.fromLTWH(120, 140, 280, 320),
        ),
      ).called(1);
      verifyNever(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      );
    });

    test(
      'focused inpaint batch should use stream and share comparison source',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        final originalSource = _validImageBytes(width: 640, height: 960);
        final originalMask = _validMaskBytes(width: 640, height: 960);
        final requestSampleCounts = <int>[];

        when(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer(
          (_) async => fail('focused inpaint batch should use stream'),
        );
        when(
          () => mockApiService.generateImageCancellable(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer(
          (_) async => fail('focused inpaint batch should not use fallback'),
        );
        when(
          () => mockApiService.generateImageStream(
            any(),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer((invocation) {
          final params = invocation.positionalArguments.first as ImageParams;
          requestSampleCounts.add(params.nSamples);
          return Stream<ImageStreamChunk>.fromIterable([
            ImageStreamChunk.complete(
              _validImageBytes(width: 640, height: 960),
              sampleIndex: 0,
            ),
            ImageStreamChunk.complete(
              _validImageBytes(width: 640, height: 960),
              sampleIndex: 1,
            ),
          ]);
        });

        container.dispose();
        container = _createAuthenticatedContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );

        final workflowNotifier = container.read(
          imageWorkflowControllerProvider.notifier,
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);
        await container
            .read(imageSaveSettingsNotifierProvider.notifier)
            .setAutoSave(false);
        container.read(imagesPerRequestProvider.notifier).set(2);

        workflowNotifier.replaceSourceImage(originalSource);
        workflowNotifier.enterInpaintMode();
        workflowNotifier.onMaskChanged(originalMask);
        workflowNotifier.setFocusedInpaintEnabled(true);
        workflowNotifier.setMinimumContextMegaPixels(96);
        workflowNotifier.setFocusedSelectionRect(
          const Rect.fromLTWH(100, 120, 240, 280),
        );

        final params = container.read(generationParamsNotifierProvider);
        await container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(params.copyWith(nSamples: 1));

        final state = container.read(imageGenerationNotifierProvider);
        expect(requestSampleCounts, equals([2]));
        expect(state.status, GenerationStatus.completed);
        expect(state.currentImages, hasLength(2));
        final comparisonSources = state.currentImages
            .map((image) => image.comparisonSource)
            .toList();
        expect(comparisonSources, everyElement(isNotNull));
        expect(comparisonSources.last, same(comparisonSources.first));
        expect(comparisonSources.first!.bytes, orderedEquals(originalSource));
        expect(
          state.currentImages.every((image) => image.canCompareWithSource),
          isTrue,
        );

        verify(
          () => mockApiService.generateImageStream(
            any(),
            focusedInpaintEnabled: true,
            minimumContextMegaPixels: 96,
            focusedSelectionRect: const Rect.fromLTWH(100, 120, 240, 280),
          ),
        ).called(1);
        verifyNever(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        );
        verifyNever(
          () => mockApiService.generateImageCancellable(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        );
      },
    );

    test(
      'focused stream preview placement should clear after final image',
      () async {
        final mockApiService = MockNAIImageGenerationApiService();
        final controller = StreamController<ImageStreamChunk>();
        addTearDown(() async {
          if (!controller.isClosed) {
            await controller.close();
          }
        });

        when(
          () => mockApiService.generateImage(
            any(),
            onProgress: any(named: 'onProgress'),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer((_) async => fail('focused preview should use stream'));
        when(
          () => mockApiService.generateImageStream(
            any(),
            focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
            minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
            focusedSelectionRect: any(named: 'focusedSelectionRect'),
          ),
        ).thenAnswer((_) => controller.stream);

        container.dispose();
        container = _createAuthenticatedContainer(
          overrides: [
            naiImageGenerationApiServiceProvider.overrideWithValue(
              mockApiService,
            ),
            subscriptionNotifierProvider.overrideWith(
              TestSubscriptionNotifier.new,
            ),
          ],
        );
        await container
            .read(notificationSettingsNotifierProvider.notifier)
            .setSoundEnabled(false);

        final source = _validImageBytes(width: 640, height: 960);
        final preview = _validImageBytes(width: 320, height: 320);
        final finalImage = _validImageBytes(width: 640, height: 960);
        final placement = FocusedStreamPreviewPlacement(
          sourceImage: source,
          xPercent: 0.25,
          yPercent: 0.125,
          widthPercent: 0.5,
          heightPercent: 0.375,
        );
        final params = container
            .read(generationParamsNotifierProvider)
            .copyWith(width: 640, height: 960, nSamples: 1);

        final generationFuture = container
            .read(imageGenerationNotifierProvider.notifier)
            .generate(params);
        await Future<void>.delayed(Duration.zero);
        controller.add(
          ImageStreamChunk.progress(
            progress: 0.4,
            previewImage: preview,
            focusedPreviewPlacement: placement,
          ),
        );
        await Future<void>.delayed(Duration.zero);

        final streamingState = container.read(imageGenerationNotifierProvider);
        expect(streamingState.streamPreview, orderedEquals(preview));
        expect(streamingState.focusedPreviewPlacement, same(placement));

        controller.add(ImageStreamChunk.complete(finalImage));
        await controller.close();
        await generationFuture;

        final completedState = container.read(imageGenerationNotifierProvider);
        expect(completedState.status, GenerationStatus.completed);
        expect(completedState.focusedPreviewPlacement, isNull);
        expect(completedState.streamPreviewSlots, isEmpty);
      },
    );

    test('最终图交付后把最后一帧转交给完成卡片并持续保留', () async {
      final mockApiService = MockNAIImageGenerationApiService();
      final controller = StreamController<ImageStreamChunk>();
      addTearDown(() async {
        if (!controller.isClosed) {
          await controller.close();
        }
      });

      when(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((_) async => fail('stream delivered the final image'));
      when(
        () => mockApiService.generateImageStream(
          any(),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((_) => controller.stream);

      container.dispose();
      container = _createAuthenticatedContainer(
        overrides: [
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );
      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);

      final source = _validImageBytes(width: 640, height: 960);
      final preview = _validImageBytes(width: 320, height: 320);
      final finalImage = _validImageBytes(width: 640, height: 960);
      final placement = FocusedStreamPreviewPlacement(
        sourceImage: source,
        maskImage: _validImageBytes(width: 320, height: 320),
        xPercent: 0.25,
        yPercent: 0.125,
        widthPercent: 0.5,
        heightPercent: 0.375,
      );
      final params = container
          .read(generationParamsNotifierProvider)
          .copyWith(width: 640, height: 960, nSamples: 1);

      final generationFuture = container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(params);
      await Future<void>.delayed(Duration.zero);
      controller.add(
        ImageStreamChunk.progress(
          progress: 0.4,
          previewImage: preview,
          focusedPreviewPlacement: placement,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      final streamedSlot = container
          .read(imageGenerationNotifierProvider)
          .streamPreviewSlots
          .single;
      expect(streamedSlot.previewBytes, orderedEquals(preview));
      expect(streamedSlot.focusedPreviewPlacement, same(placement));

      controller.add(ImageStreamChunk.complete(finalImage));
      await Future<void>.delayed(Duration.zero);

      final finalizingState = container.read(imageGenerationNotifierProvider);
      final finalizedSlot = finalizingState.streamPreviewSlots.single;
      expect(finalizedSlot.progress, 1);
      expect(finalizedSlot.previewBytes, same(streamedSlot.previewBytes));
      expect(finalizedSlot.focusedPreviewPlacement, same(placement));
      expect(finalizingState.streamPreview, same(streamedSlot.previewBytes));

      await controller.close();
      await generationFuture;

      final completedState = container.read(imageGenerationNotifierProvider);
      final image = completedState.currentImages.single;
      final frame = completedState.completionPreviews[image.id];
      expect(frame, isNotNull);
      expect(frame!.bytes, same(streamedSlot.previewBytes));
      expect(frame.placement, same(placement));

      // 主预览区与历史面板共享同一条目，画完首帧的那张卡片不得把它删掉。
      container
          .read(imageGenerationNotifierProvider.notifier)
          .updateDisplayImages(completedState.currentImages);
      expect(
        container.read(imageGenerationNotifierProvider).completionPreviews,
        containsPair(image.id, same(frame)),
      );
    });

    test('新一轮生成开始就丢掉上一轮的完成预览', () async {
      final mockApiService = MockNAIImageGenerationApiService();
      final controller = StreamController<ImageStreamChunk>();
      addTearDown(() async {
        if (!controller.isClosed) {
          await controller.close();
        }
      });

      when(
        () => mockApiService.generateImageStream(
          any(),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((_) => controller.stream);
      when(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer(
        (_) async => (
          [_validImageBytes(width: 640, height: 960)],
          const <int, String>{},
        ),
      );

      container.dispose();
      container = _createAuthenticatedContainer(
        overrides: [
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );
      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);

      final notifier = container.read(imageGenerationNotifierProvider.notifier);
      final stale = GeneratedImage.create(
        _validImageBytes(width: 640, height: 960),
        width: 640,
        height: 960,
      );
      notifier.state = notifier.state.copyWith(
        history: [stale],
        completionPreviews: {
          stale.id: StreamPreviewFrame(
            bytes: _validImageBytes(width: 320, height: 320),
          ),
        },
      );

      final params = container
          .read(generationParamsNotifierProvider)
          .copyWith(width: 640, height: 960, nSamples: 1);
      final generationFuture = notifier.generate(params);
      for (var attempt = 0; attempt < 20; attempt++) {
        if (container.read(imageGenerationNotifierProvider).status ==
            GenerationStatus.generating) {
          break;
        }
        await Future<void>.delayed(Duration.zero);
      }

      final generatingState = container.read(imageGenerationNotifierProvider);
      expect(generatingState.status, GenerationStatus.generating);
      expect(generatingState.completionPreviews, isEmpty);

      await controller.close();
      await generationFuture;

      expect(
        container.read(imageGenerationNotifierProvider).completionPreviews,
        isEmpty,
      );
    });

    test('generate 会在请求前自动编码待编码 Vibe 并回写当前状态', () async {
      final mockApiService = MockNAIImageGenerationApiService();
      final mockEnhancementApiService = FakeNAIImageEnhancementApiService();
      ImageParams? capturedParams;

      when(
        () => mockEnhancementApiService.encodeVibe(
          any(),
          model: any(named: 'model'),
          informationExtracted: any(named: 'informationExtracted'),
        ),
      ).thenAnswer((invocation) async {
        final model = invocation.namedArguments[#model] as String;
        final info = invocation.namedArguments[#informationExtracted] as double;
        return '$model|$info|encoded';
      });

      when(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((invocation) async {
        capturedParams = invocation.positionalArguments.first as ImageParams;
        return ([_validImageBytes(width: 512, height: 768)], <int, String>{});
      });
      when(
        () => mockApiService.generateImageStream(
          any(),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((_) => const Stream.empty());

      container.dispose();
      container = _createAuthenticatedContainer(
        overrides: [
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          naiImageEnhancementApiServiceProvider.overrideWithValue(
            mockEnhancementApiService,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );

      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);

      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );
      paramsNotifier.updateModel(
        ImageModels.animeDiffusionV4Full,
        persist: false,
      );
      final rawImage = _validImageBytes(width: 256, height: 256);
      paramsNotifier.addVibeReference(
        VibeReference(
          displayName: 'Pending Vibe',
          vibeEncoding: '',
          rawImageData: rawImage,
          thumbnail: rawImage,
          strength: 0.6,
          infoExtracted: 0.3,
          sourceType: VibeSourceType.rawImage,
        ),
      );

      final params = container.read(generationParamsNotifierProvider);
      await container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(params);

      expect(capturedParams, isNotNull);
      expect(
        capturedParams!.vibeReferencesV4.single.vibeEncoding,
        '${params.model}|0.3|encoded',
      );
      expect(
        container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4
            .single
            .vibeEncoding,
        '${params.model}|0.3|encoded',
      );
      verify(
        () => mockEnhancementApiService.encodeVibe(
          any(),
          model: params.model,
          informationExtracted: 0.3,
        ),
      ).called(1);
    });

    test('已编码 Vibe 修改信息提取后，generate 会按新值自动重新编码', () async {
      final mockApiService = MockNAIImageGenerationApiService();
      final mockEnhancementApiService = FakeNAIImageEnhancementApiService();
      ImageParams? capturedParams;

      when(
        () => mockEnhancementApiService.encodeVibe(
          any(),
          model: any(named: 'model'),
          informationExtracted: any(named: 'informationExtracted'),
        ),
      ).thenAnswer((invocation) async {
        final model = invocation.namedArguments[#model] as String;
        final info = invocation.namedArguments[#informationExtracted] as double;
        return '$model|$info|reencoded';
      });

      when(
        () => mockApiService.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((invocation) async {
        capturedParams = invocation.positionalArguments.first as ImageParams;
        return ([_validImageBytes(width: 512, height: 768)], <int, String>{});
      });
      when(
        () => mockApiService.generateImageStream(
          any(),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((_) => const Stream.empty());

      container.dispose();
      container = _createAuthenticatedContainer(
        overrides: [
          naiImageGenerationApiServiceProvider.overrideWithValue(
            mockApiService,
          ),
          naiImageEnhancementApiServiceProvider.overrideWithValue(
            mockEnhancementApiService,
          ),
          subscriptionNotifierProvider.overrideWith(
            TestSubscriptionNotifier.new,
          ),
        ],
      );

      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);

      final paramsNotifier = container.read(
        generationParamsNotifierProvider.notifier,
      );
      paramsNotifier.updateModel(
        ImageModels.animeDiffusionV4Full,
        persist: false,
      );
      final rawImage = _validImageBytes(width: 256, height: 256);
      paramsNotifier.addVibeReference(
        VibeReference(
          displayName: 'Imported Encoded Vibe',
          vibeEncoding: 'original-encoding',
          rawImageData: rawImage,
          thumbnail: rawImage,
          strength: 0.6,
          infoExtracted: 0.3,
          sourceType: VibeSourceType.naiv4vibe,
        ),
      );
      paramsNotifier.updateVibeReference(0, infoExtracted: 0.8);

      final params = container.read(generationParamsNotifierProvider);
      expect(params.vibeReferencesV4.single.vibeEncoding, isEmpty);

      await container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(params);

      expect(capturedParams, isNotNull);
      expect(
        capturedParams!.vibeReferencesV4.single.vibeEncoding,
        '${params.model}|0.8|reencoded',
      );
      expect(
        container
            .read(generationParamsNotifierProvider)
            .vibeReferencesV4
            .single
            .vibeEncoding,
        '${params.model}|0.8|reencoded',
      );
      verify(
        () => mockEnhancementApiService.encodeVibe(
          any(),
          model: params.model,
          informationExtracted: 0.8,
        ),
      ).called(1);
    });
  });
}

Uint8List _validImageBytes({
  required int width,
  required int height,
  int? colorValue,
}) {
  final image = img.Image(width: width, height: height);
  if (colorValue != null) {
    img.fill(
      image,
      color: img.ColorRgb8(
        colorValue % 256,
        (colorValue * 3) % 256,
        (colorValue * 7) % 256,
      ),
    );
  }
  return Uint8List.fromList(img.encodePng(image));
}

Uint8List _validMaskBytes({required int width, required int height}) {
  final mask = img.Image(width: width, height: height);
  img.fill(mask, color: img.ColorRgb8(0, 0, 0));
  const patchSize = 80;
  final right = math.min(width, 200 + patchSize);
  final bottom = math.min(height, 100 + patchSize);
  final left = math.max(0, right - patchSize);
  final top = math.max(0, bottom - patchSize);
  for (var y = top; y < bottom; y++) {
    for (var x = left; x < right; x++) {
      mask.setPixelRgb(x, y, 255, 255, 255);
    }
  }
  return Uint8List.fromList(img.encodePng(mask));
}

Future<Uint8List> _buildImageWithEmbeddedMetadata({
  required int imageWidth,
  required int imageHeight,
  required int metadataWidth,
  required int metadataHeight,
  required String prompt,
  required String negativePrompt,
  required int seed,
  bool qualityToggle = false,
  int ucPreset = 3,
}) async {
  final params = ImageParams(
    prompt: prompt,
    negativePrompt: negativePrompt,
    width: metadataWidth,
    height: metadataHeight,
    seed: seed,
    qualityToggle: qualityToggle,
    ucPreset: ucPreset,
  );

  return ImageSaveUtils.rebuildImageBytesWithMetadata(
    imageBytes: _validImageBytes(width: imageWidth, height: imageHeight),
    params: params,
    actualSeed: seed,
  );
}
