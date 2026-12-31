import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_generation_api_service.dart';
import 'package:nai_launcher/data/models/image/image_stream_chunk.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/image_save_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';

import '../../../helpers/image_generation_test_environment.dart';
import '../../../helpers/memory_local_storage.dart';

void main() {
  setUpImageGenerationTestEnvironment();

  group('一次点击', () {
    late MockNAIImageGenerationApiService api;
    late ProviderContainer container;
    late int requests;

    setUp(() async {
      api = MockNAIImageGenerationApiService();
      requests = 0;
      container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(MemoryLocalStorage()),
          authNotifierProvider.overrideWith(AuthenticatedAuthNotifier.new),
          naiImageGenerationApiServiceProvider.overrideWithValue(api),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(notificationSettingsNotifierProvider.notifier)
          .setSoundEnabled(false);
      await container
          .read(imageSaveSettingsNotifierProvider.notifier)
          .setAutoSave(false);
    });

    void answerStream(Stream<ImageStreamChunk> Function() answer) {
      when(
        () => api.generateImageStream(
          any(),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((_) {
        requests++;
        return answer();
      });
    }

    void answerWithoutStream(
      Future<(List<Uint8List>, Map<int, String>)> Function() answer,
    ) {
      when(
        () => api.generateImage(
          any(),
          onProgress: any(named: 'onProgress'),
          focusedInpaintEnabled: any(named: 'focusedInpaintEnabled'),
          minimumContextMegaPixels: any(named: 'minimumContextMegaPixels'),
          focusedSelectionRect: any(named: 'focusedSelectionRect'),
        ),
      ).thenAnswer((_) {
        requests++;
        return answer();
      });
    }

    Future<GenerationOutcome> generate({int nSamples = 1}) {
      container
          .read(generationParamsNotifierProvider.notifier)
          .updateNSamples(nSamples);
      return container
          .read(imageGenerationNotifierProvider.notifier)
          .generate(
            container
                .read(generationParamsNotifierProvider)
                .copyWith(prompt: 'one click', width: 512, height: 768),
          );
    }

    void answerWithAnImage() => answerStream(
      () => Stream.value(ImageStreamChunk.complete(_png(512, 768))),
    );

    test('默认只发一个请求，进度也按一张算，设定的张数原样留着', () async {
      answerWithAnImage();
      final totals = <int>{};
      container.listen(
        imageGenerationNotifierProvider.select((state) => state.totalImages),
        (_, total) => totals.add(total),
      );

      expect(await generate(nSamples: 3), isA<GenerationRunCompleted>());

      expect(requests, 1);
      expect(totals, contains(1));
      expect(totals, isNot(contains(3)));
      expect(
        container.read(imageGenerationNotifierProvider).currentImages,
        hasLength(1),
      );
      expect(container.read(generationParamsNotifierProvider).nSamples, 3);
    });

    test('允许自动连续生成后按设定的张数逐个请求', () async {
      await container
          .read(generationAutoContinueAllowedProvider.notifier)
          .set(true);
      answerWithAnImage();

      expect(await generate(nSamples: 3), isA<GenerationRunCompleted>());

      expect(requests, 3);
      expect(
        container.read(imageGenerationNotifierProvider).currentImages,
        hasLength(3),
      );
    });

    test('批次跑到一半关掉，手上这张收尾后就停', () async {
      final allowed = container.read(
        generationAutoContinueAllowedProvider.notifier,
      );
      await allowed.set(true);
      answerStream(() async* {
        if (requests == 2) await allowed.set(false);
        yield ImageStreamChunk.complete(_png(512, 768));
      });

      expect(await generate(nSamples: 5), isA<GenerationRunCompleted>());

      expect(requests, 2);
      expect(
        container.read(imageGenerationNotifierProvider).currentImages,
        hasLength(2),
      );
    });

    test('默认失败一次就结束，不自动重发', () async {
      await container
          .read(generationStreamPreviewSettingsProvider.notifier)
          .set(false);
      answerWithoutStream(() async => throw Exception('API_ERROR_500'));

      expect(await generate(), isA<GenerationRunFailed>());

      expect(requests, 1);
    });

    test('服务端不支持流式时仍改用非流式发完这一张', () async {
      answerStream(
        () => Stream.value(
          ImageStreamChunk.error('Streaming is not allowed for this group'),
        ),
      );
      answerWithoutStream(() async => ([_png(512, 768)], <int, String>{}));

      expect(await generate(), isA<GenerationRunCompleted>());

      expect(requests, 2);
    });
  });

  group('允许自动连续生成', () {
    ProviderContainer launch(LocalStorageService storage) {
      final container = ProviderContainer(
        overrides: [localStorageServiceProvider.overrideWithValue(storage)],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('默认关闭，打开后重启仍是打开', () async {
      final storage = MemoryLocalStorage();
      final first = launch(storage);
      expect(first.read(generationAutoContinueAllowedProvider), isFalse);

      await first
          .read(generationAutoContinueAllowedProvider.notifier)
          .set(true);

      expect(
        launch(storage).read(generationAutoContinueAllowedProvider),
        isTrue,
      );
    });

    test('没存上时退回原来的值并报告失败', () async {
      final container = launch(_ReadOnlyStorage());

      await expectLater(
        container
            .read(generationAutoContinueAllowedProvider.notifier)
            .set(true),
        throwsStateError,
      );

      expect(container.read(generationAutoContinueAllowedProvider), isFalse);
    });

    test('切换后张数立即跟着变，不用重新设定', () async {
      final container = launch(MemoryLocalStorage());
      container
          .read(generationParamsNotifierProvider.notifier)
          .updateNSamples(4);
      final counts = <int>[];
      container.listen(
        generationRequestCountProvider,
        (_, next) => counts.add(next),
        fireImmediately: true,
      );
      final allowed = container.read(
        generationAutoContinueAllowedProvider.notifier,
      );

      await allowed.set(true);
      await container.pump();
      await allowed.set(false);
      await container.pump();

      expect(counts, [1, 4, 1]);
    });
  });
}

Uint8List _png(int width, int height) =>
    Uint8List.fromList(img.encodePng(img.Image(width: width, height: height)));

class _ReadOnlyStorage extends MemoryLocalStorage {
  @override
  Future<void> setSetting<T>(String key, T value) async =>
      throw StateError('read-only');
}
