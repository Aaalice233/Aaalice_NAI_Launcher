import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/adaptive/adaptive_presenter.dart';
import 'package:nai_launcher/presentation/image_batch/widgets/image_batch_upscale_form.dart';
import 'package:nai_launcher/presentation/providers/comfyui/comfyui_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_auto_continue_setting_provider.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/subscription_billing.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_source.dart';
import 'package:nai_launcher/presentation/widgets/common/themed_confirm_dialog.dart';

import '../../helpers/memory_local_storage.dart';

const _regularModel = '4x-UltraSharp.pth';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  // 首次引用时编码一次，后面的用例共用
  final small = _png(512, 512);
  final large = _png(1024, 1024);
  final huge = _png(2048, 1600);
  late _Form form;

  DerivativeSource source(String name, Uint8List bytes) =>
      DerivativeSource.memory(bytes: bytes, fileName: name);
  final unreadable = DerivativeSource(
    fileName: 'gone.png',
    readBytes: () async => throw StateError('gone'),
    thumbnail: MemoryImage(small),
  );

  Finder button(String label) => find.ancestor(
    of: find.text(label),
    matching: find.bySubtype<FilledButton>(),
  );
  bool enabled(WidgetTester tester, String label) =>
      tester.widget<FilledButton>(button(label)).onPressed != null;

  setUp(() => form = _Form());

  group('NovelAI', () {
    testWidgets('adds up the cost and leaves out what cannot be upscaled', (
      tester,
    ) async {
      await form.open(
        tester,
        sources: [
          source('small.png', small),
          source('large.png', large),
          source('huge.png', huge),
          unreadable,
        ],
      );
      expect(find.text(l10n.localGallery_imageCount(4)), findsOneWidget);
      expect(find.text(l10n.imageBatch_skippedSources(2)), findsOneWidget);
      final costText = tester.widget<Text>(find.textContaining('Anlas')).data;
      expect(find.text(l10n.imageBatch_oneByOneNotice), findsOneWidget);

      await form.tap(tester, button(l10n.imageBatch_startFirst));
      final plan = form.result!;
      expect(plan.settings.backend, UpscaleBackend.novelai);
      expect(
        [for (final source in plan.sources) source.fileName],
        ['small.png', 'large.png'],
      );
      expect(plan.anlasCosts, hasLength(2));
      expect(
        costText,
        l10n.imageBatch_cost(plan.anlasCosts[0] + plan.anlasCosts[1]),
      );
    });

    testWidgets('small images are free with Opus', (tester) async {
      await form.open(
        tester,
        sources: [source('small.png', small)],
        isOpus: true,
      );
      expect(find.text(l10n.imageBatch_costFree), findsOneWidget);
    });

    testWidgets('cannot start when nothing can be upscaled', (tester) async {
      await form.open(tester, sources: [source('huge.png', huge), unreadable]);
      expect(find.text(l10n.imageBatch_skippedSources(2)), findsOneWidget);
      expect(enabled(tester, l10n.imageBatch_startFirst), isFalse);
    });

    testWidgets('only a continuous batch asks about its whole cost', (
      tester,
    ) async {
      form.protectAbove(3);
      final sources = [
        for (var index = 0; index < 4; index++) source('$index.png', large),
      ];
      await form.open(tester, sources: sources);
      await form.tap(tester, button(l10n.imageBatch_startFirst));
      expect(find.byType(ThemedConfirmDialog), findsNothing);
      expect(form.result?.sources, hasLength(4));

      form = _Form()
        ..protectAbove(3)
        ..allowContinuous();
      await form.open(tester, sources: sources);
      expect(find.text(l10n.imageBatch_continuousNotice), findsOneWidget);
      await form.tap(tester, button(l10n.imageBatch_start(4)));
      expect(find.byType(ThemedConfirmDialog), findsOneWidget);
      await form.tap(tester, find.text(l10n.common_cancel).last);
      expect(form.result, isNull);
      await form.tap(tester, button(l10n.imageBatch_start(4)));
      await form.tap(tester, find.text(l10n.settings_continueGeneration));
      expect(form.result?.sources, hasLength(4));
    });

    testWidgets('continuous requests can be allowed in place', (tester) async {
      await form.open(tester, sources: [source('small.png', small)]);
      await form.tap(tester, find.text(l10n.imageBatch_allowContinuous));
      await form.tap(
        tester,
        find.text(l10n.settings_autoContinueConfirmAction),
      );
      expect(
        form.container.read(generationAutoContinueAllowedProvider),
        isTrue,
      );
      expect(button(l10n.imageBatch_start(1)), findsOneWidget);
    });
  });

  group('ComfyUI', () {
    testWidgets('has no cost and no per-click limit', (tester) async {
      await form.open(
        tester,
        backend: UpscaleBackend.comfyui,
        sources: [source('huge.png', huge), source('large.png', large)],
      );
      expect(find.textContaining('Anlas'), findsNothing);
      expect(find.text(l10n.imageBatch_oneByOneNotice), findsNothing);
      await form.tap(tester, button(l10n.imageBatch_start(2)));
      expect(form.result?.sources, hasLength(2));
      expect(form.result?.anlasCosts, isEmpty);
      expect(form.result?.settings.backend, UpscaleBackend.comfyui);
    });

    testWidgets('needs a connected server with a model', (tester) async {
      await form.open(
        tester,
        backend: UpscaleBackend.comfyui,
        models: const [],
        sources: [source('large.png', large)],
      );
      expect(enabled(tester, l10n.imageBatch_start(1)), isFalse);
      expect(find.text(l10n.img2img_noRegularUpscaleModels), findsOneWidget);

      form = _Form();
      await form.open(
        tester,
        backend: UpscaleBackend.comfyui,
        comfyEnabled: false,
        sources: [source('large.png', large)],
      );
      expect(enabled(tester, l10n.imageBatch_start(1)), isFalse);
      expect(find.text(l10n.img2img_comfyuiEnableHint), findsOneWidget);
    });

    testWidgets(
      'a remembered model only counts until the server lists its own',
      (tester) async {
        await form.open(
          tester,
          backend: UpscaleBackend.comfyui,
          module: ComfyUpscaleModule.seedvr2,
          models: const [],
          sources: [source('large.png', large)],
        );
        expect(enabled(tester, l10n.imageBatch_start(1)), isTrue);

        form = _Form();
        await form.open(
          tester,
          backend: UpscaleBackend.comfyui,
          module: ComfyUpscaleModule.seedvr2,
          models: const [_regularModel],
          modelsFetched: true,
          sources: [source('large.png', large)],
        );
        expect(enabled(tester, l10n.imageBatch_start(1)), isFalse);
        expect(find.text(l10n.img2img_noSeedvr2Models), findsOneWidget);

        await form.tap(tester, find.text(l10n.img2img_upscaleRegularModel));
        expect(enabled(tester, l10n.imageBatch_start(1)), isTrue);
      },
    );

    testWidgets('switching to NovelAI works out the cost on the spot', (
      tester,
    ) async {
      await form.open(
        tester,
        backend: UpscaleBackend.comfyui,
        sources: [source('large.png', large)],
      );
      await form.tap(tester, find.text('NovelAI'));
      expect(find.textContaining('Anlas'), findsOneWidget);
      expect(enabled(tester, l10n.imageBatch_startFirst), isTrue);
    });
  });

  for (final backend in UpscaleBackend.values) {
    for (final (size, textScale) in [
      (const Size(320, 568), 1.0),
      (const Size(320, 568), 3.0),
      (const Size(640, 340), 1.0),
      (const Size(840, 700), 3.0),
      (const Size(1600, 900), 1.0),
    ]) {
      testWidgets('${backend.name} fits ${size.width}x${size.height} '
          'at ${textScale}x', (tester) async {
        await form.open(
          tester,
          backend: backend,
          size: size,
          textScale: textScale,
          sources: [
            for (var index = 0; index < 30; index++)
              source('$index.png', small),
          ],
        );
        final start = backend == UpscaleBackend.novelai
            ? l10n.imageBatch_startFirst
            : l10n.imageBatch_start(30);
        expect(button(start).hitTestable(), findsOneWidget);
        for (final text in [
          l10n.localGallery_imageCount(30),
          'ComfyUI',
          if (backend == UpscaleBackend.novelai)
            l10n.imageBatch_allowContinuous
          else
            l10n.upscale_scale,
        ]) {
          await tester.scrollUntilVisible(
            find.text(text),
            120,
            scrollable: find
                .descendant(
                  of: find.byType(ImageBatchUpscaleForm),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await Scrollable.ensureVisible(
            tester.element(find.text(text)),
            alignment: 0.5,
          );
          await tester.pump();
          expect(find.text(text).hitTestable(), findsOneWidget, reason: text);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}

Uint8List _png(int width, int height) =>
    img.encodePng(img.Image(width: width, height: height), level: 1);

class _Form {
  final storage = MemoryLocalStorage();
  late ProviderContainer container;
  UpscaleBatchPlan? result;

  void protectAbove(int anlas) => storage.values
    ..[StorageKeys.protectionMode] = true
    ..[StorageKeys.protectionWarnHighAnlasCost] = true
    ..[StorageKeys.protectionHighAnlasCostThreshold] = anlas;

  void allowContinuous() =>
      storage.values[StorageKeys.generationAutoContinueAllowed] = true;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    required List<DerivativeSource> sources,
    UpscaleBackend backend = UpscaleBackend.novelai,
    bool comfyEnabled = true,
    bool isOpus = false,
    ComfyUpscaleModule module = ComfyUpscaleModule.regular,
    List<String> models = const [_regularModel],
    bool modelsFetched = false,
    Size size = const Size(1200, 900),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(storage),
        subscriptionBillingViewProvider.overrideWithValue(
          SubscriptionBillingView(isOpus: isOpus, opusQuotaExhausted: false),
        ),
        comfyUISettingsProvider.overrideWith(
          () => _StubComfySettings(enabled: comfyEnabled),
        ),
        comfyUISeedvr2ModelsProvider.overrideWith(
          () => _StubModels(models, hasFetchedFromServer: modelsFetched),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(imageWorkflowControllerProvider.notifier)
      ..updateUpscaleBackend(backend)
      ..updateComfyUpscaleModule(module);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        key: UniqueKey(),
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async =>
                    result = await AdaptivePresenter.showForm<UpscaleBatchPlan>(
                      context: context,
                      title: 'Batch',
                      dialogWidth: 640,
                      builder: (_, scrollController) => ImageBatchUpscaleForm(
                        sources: sources,
                        outputHint: 'Saved to the library',
                        scrollController: scrollController,
                      ),
                    ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
  }
}

final class _StubComfySettings extends ComfyUISettings {
  _StubComfySettings({required this.enabled});

  final bool enabled;

  @override
  ComfyUISettingsState build() => ComfyUISettingsState(enabled: enabled);
}

final class _StubModels extends ComfyUISeedvr2Models {
  _StubModels(this._models, {required this.hasFetchedFromServer});

  final List<String> _models;

  @override
  final bool hasFetchedFromServer;

  @override
  List<String> build() => _models;
}
