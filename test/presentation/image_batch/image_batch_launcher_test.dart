import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/derivatives/derivative_kind.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/image_batch/derivative_batch_operation.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_actions.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_job.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_notifier.dart';
import 'package:nai_launcher/presentation/image_batch/upscale_batch_operation.dart';
import 'package:nai_launcher/presentation/image_batch/widgets/image_batch_enhance_form.dart';
import 'package:nai_launcher/presentation/image_batch/widgets/image_batch_progress_panel.dart';
import 'package:nai_launcher/presentation/image_batch/widgets/image_batch_upscale_form.dart';
import 'package:nai_launcher/presentation/providers/generation/image_upscale_coordinator.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_copy_saver.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_screen.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_source.dart';
import 'package:nai_launcher/presentation/widgets/common/image_card_action.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/memory_local_storage.dart';
import '../../helpers/pending_derivative_copy_saver.dart';
import '../../helpers/scripted_batch_operation.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  late MemoryLocalStorage storage;
  late ProviderContainer container;
  late PendingDerivativeCopySaver saver;
  late List<ImageCardAction> actions;
  late ValueNotifier<bool> entryVisible;
  late int startedCalls;

  setUp(() {
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.windows,
    );
    storage = MemoryLocalStorage();
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => PlatformCapabilities.debugOverride = null);

  void enableDerivativeTools() =>
      storage.values[StorageKeys.watermarkConfigV1] = const WatermarkSettings(
        enabled: true,
      ).encode();

  Future<void> pumpHost(
    WidgetTester tester, {
    int count = 2,
    List<DerivativeSource>? images,
  }) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    startedCalls = 0;
    entryVisible = ValueNotifier(true);
    addTearDown(entryVisible.dispose);
    saver = PendingDerivativeCopySaver();
    container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(storage),
        derivativeCopySaverProvider.overrideWithValue(saver.saver),
        imageUpscaleCoordinatorProvider.overrideWith(_StalledCoordinator.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(saver.releaseAll);
    container
        .read(imageWorkflowControllerProvider.notifier)
        .updateUpscaleBackend(UpscaleBackend.novelai);
    final sources = images ?? ScriptedBatchOperation.sourcesOf(count);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: entryVisible,
              builder: (_, visible, entry) =>
                  visible ? entry! : const SizedBox.shrink(),
              child: Consumer(
                builder: (context, ref, _) {
                  actions = imageBatchActions(
                    context: context,
                    ref: ref,
                    resolveSources: () async => sources,
                    addsToHistory: true,
                    onStarted: () => startedCalls++,
                  );
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 任务进行中有一直在动的转圈，不能等界面静止；编辑器解码走真实引擎。
  Future<void> settle(WidgetTester tester) async {
    for (var round = 0; round < 8; round++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> invoke(WidgetTester tester, ImageCardActionId id) async {
    unawaited(
      Future<void>.value(
        actions.singleWhere((action) => action.id == id).invoke(),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settle(tester);
  }

  ImageBatchJob? job() => container.read(imageBatchProvider);
  final progress = find.byType(ImageBatchProgressPanel);

  testWidgets('offered actions follow the platform and the enabled tools', (
    tester,
  ) async {
    await pumpHost(tester);
    expect(
      [for (final action in actions) action.id],
      [ImageCardActionId.upscale, ImageCardActionId.dlssEnhance],
    );
    expect(actions.every((action) => action.supportsBatch), isTrue);
    expect(actions.every((action) => action.id.isImageProcessing), isTrue);

    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.android,
    );
    storage.values[StorageKeys.mosaicConfigV1] = const MosaicSettings(
      enabled: true,
    ).encode();
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpHost(tester);
    expect(
      [for (final action in actions) action.id],
      [ImageCardActionId.upscale, ImageCardActionId.watermarkMosaic],
    );
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a confirmed upscale starts and shows its progress', (
    tester,
  ) async {
    await pumpHost(tester);
    await invoke(tester, ImageCardActionId.upscale);
    expect(find.byType(ImageBatchUpscaleForm), findsOneWidget);
    expect(job(), isNull);
    expect(find.text(l10n.imageBatch_outputWithHistory), findsOneWidget);

    await tap(tester, find.text(l10n.imageBatch_startFirst));
    expect(find.byType(ImageBatchUpscaleForm), findsNothing);
    expect(progress, findsOneWidget);
    expect(startedCalls, 1);
    expect(job()?.operation, isA<UpscaleBatchOperation>());
    expect(job()?.operation.addsToHistory, isTrue);
    expect(job()?.items, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  for (final (id, confirm) in [
    (ImageCardActionId.upscale, l10n.imageBatch_startFirst),
    (ImageCardActionId.watermarkMosaic, l10n.derivative_saveCopies(2)),
  ]) {
    testWidgets('a confirmed ${id.name} starts even if its entry is gone', (
      tester,
    ) async {
      storage.values[StorageKeys.watermarkConfigV1] = const WatermarkSettings(
        enabled: true,
      ).encode();
      await pumpHost(tester);
      await invoke(tester, id);
      // 缩放窗口或转屏时，发起处的面板会整个换掉
      entryVisible.value = false;
      await settle(tester);

      await tap(tester, find.text(confirm));
      expect(job()?.items, hasLength(2));
      expect(progress, findsOneWidget);
      expect(startedCalls, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('leaving the form starts nothing', (tester) async {
    await pumpHost(tester);
    await invoke(tester, ImageCardActionId.upscale);
    await tap(tester, find.text(l10n.common_cancel));
    expect(job(), isNull);
    expect(progress, findsNothing);
    expect(startedCalls, 0);
  });

  testWidgets('a running batch is shown instead of a second form', (
    tester,
  ) async {
    await pumpHost(tester);
    final running = ScriptedBatchOperation(2);
    container.read(imageBatchProvider.notifier).start((_) => running);
    for (final id in [
      ImageCardActionId.upscale,
      ImageCardActionId.dlssEnhance,
    ]) {
      await invoke(tester, id);
      expect(progress, findsOneWidget);
      expect(find.byType(ImageBatchUpscaleForm), findsNothing);
      expect(find.byType(ImageBatchEnhanceForm), findsNothing);
      expect(find.text(l10n.imageBatch_alreadyRunning), findsWidgets);
      await tester.binding.handlePopRoute();
      await settle(tester);
    }
    expect(job()?.operation, same(running));
    expect(startedCalls, 0);
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
  });

  testWidgets('unsaved results come back up before another batch', (
    tester,
  ) async {
    await pumpHost(tester);
    saver.writeError = const FileSystemException('disk full');
    final unsaved = ScriptedBatchOperation(1);
    container.read(imageBatchProvider.notifier).start((_) => unsaved);
    await settle(tester);
    unsaved.complete(0);
    await settle(tester);

    await invoke(tester, ImageCardActionId.upscale);
    expect(progress, findsOneWidget);
    expect(find.byType(ImageBatchUpscaleForm), findsNothing);
    expect(find.text(l10n.imageBatch_unsavedResults), findsOneWidget);
    expect(job()?.operation, same(unsaved));

    await tap(tester, find.text(l10n.imageBatch_discardRest));
    await invoke(tester, ImageCardActionId.upscale);
    expect(find.byType(ImageBatchUpscaleForm), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
  });

  testWidgets('RTX enhancement waits for a verified environment', (
    tester,
  ) async {
    await pumpHost(tester);
    await invoke(tester, ImageCardActionId.dlssEnhance);
    expect(find.byType(ImageBatchEnhanceForm), findsOneWidget);
    final start = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, l10n.imageBatch_start(2)),
    );
    expect(start.onPressed, isNull);
    expect(find.text(l10n.localGallery_openSettings), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the editor hands every image over once saved', (tester) async {
    enableDerivativeTools();
    await pumpHost(tester, count: 3);
    await invoke(tester, ImageCardActionId.watermarkMosaic);
    expect(find.byType(DerivativeEditorScreen), findsOneWidget);
    expect(job(), isNull);

    await tap(tester, find.text(l10n.derivative_saveCopies(3)));
    expect(find.byType(DerivativeEditorScreen), findsNothing);
    expect(progress, findsOneWidget);
    expect(startedCalls, 1);
    final operation = job()?.operation as DerivativeBatchOperation;
    expect(operation.tasks, hasLength(3));
    expect(operation.tasks.every((task) => task.watermark != null), isTrue);
    expect(operation.addsToHistory, isFalse);
    container.read(imageBatchProvider.notifier).stop();
    await settle(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a single image is edited on its own, even during a batch', (
    tester,
  ) async {
    enableDerivativeTools();
    await pumpHost(tester, count: 1);
    container
        .read(imageBatchProvider.notifier)
        .start((_) => ScriptedBatchOperation(2));
    final editor = find.byType(DerivativeEditorScreen);
    // 编辑器以副本路径关闭表示已保存
    for (final (saved, calls) in [(null, 0), ('photo_redacted.png', 1)]) {
      await invoke(tester, ImageCardActionId.watermarkMosaic);
      expect(editor, findsOneWidget);
      Navigator.of(tester.element(editor)).pop(saved);
      await settle(tester);
      expect(editor, findsNothing);
      expect(startedCalls, calls);
    }
    expect(progress, findsNothing);
    container.read(imageBatchProvider.notifier).stop();
    await settle(tester);
  });

  testWidgets('a single processed copy asks where to continue', (tester) async {
    enableDerivativeTools();
    final source = ScriptedBatchOperation.sourcesOf(1).single;
    await pumpHost(
      tester,
      images: [
        DerivativeSource(
          fileName: 'photo_redacted.png',
          readBytes: source.readBytes,
          thumbnail: source.thumbnail,
          kinds: const {DerivativeKind.mosaic},
        ),
      ],
    );
    await invoke(tester, ImageCardActionId.watermarkMosaic);
    expect(find.text(l10n.derivative_copyTitle), findsOneWidget);
    expect(find.byType(DerivativeEditorScreen), findsNothing);
    await tap(tester, find.text(l10n.common_cancel));
    expect(startedCalls, 0);
  });

  testWidgets('the end is announced only while the progress is closed', (
    tester,
  ) async {
    await pumpHost(tester);
    await invoke(tester, ImageCardActionId.upscale);
    await tap(tester, find.text(l10n.imageBatch_startFirst));
    final coordinator =
        container.read(imageUpscaleCoordinatorProvider) as _StalledCoordinator;
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(progress, findsNothing);

    coordinator.reject();
    await settle(tester);
    expect(job()?.isActive, isFalse);
    expect(
      find.text(
        l10n.imageBatch_pausedToast(l10n.imageBatch_upscaleTitle, 0, 2),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}

final class _StalledCoordinator extends ImageUpscaleCoordinator {
  _StalledCoordinator(super.ref);

  final _running = Completer<ImageUpscaleResult>();

  void reject() => _running.complete(
    const ImageUpscaleRejected(
      ImageUpscaleFailure.requestFailed,
      detail: 'offline',
    ),
  );

  @override
  Future<ImageUpscaleResult> execute(
    ImageUpscaleRequest request, {
    required ImageUpscaleAdopter adopt,
  }) => _running.future;
}
