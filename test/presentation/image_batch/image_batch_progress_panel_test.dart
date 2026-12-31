import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/gallery/gallery_index_admission.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_job.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_notifier.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_operation.dart';
import 'package:nai_launcher/presentation/image_batch/widgets/image_batch_progress_panel.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_copy_saver.dart';
import 'package:nai_launcher/presentation/widgets/common/themed_confirm_dialog.dart';

import '../../helpers/derivative_editor_fixture.dart';
import '../../helpers/memory_local_storage.dart';
import '../../helpers/pending_derivative_copy_saver.dart';
import '../../helpers/scripted_batch_operation.dart';

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));
  late MemoryLocalStorage storage;
  late PendingDerivativeCopySaver saver;
  late ProviderContainer container;

  setUp(() {
    storage = MemoryLocalStorage();
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.windows,
    );
  });
  tearDown(() => PlatformCapabilities.debugOverride = null);

  ImageBatchNotifier notifier() => container.read(imageBatchProvider.notifier);
  ImageBatchJob? job() => container.read(imageBatchProvider);
  final panel = find.byType(ImageBatchProgressPanel);
  Finder button(String label) => find.ancestor(
    of: find.text(label),
    matching: find.bySubtype<ButtonStyleButton>(),
  );

  Future<void> pumpHost(
    WidgetTester tester, {
    Size size = const Size(1200, 900),
    double textScale = 1,
    List<GeneratedImage>? history,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // 在用例里创建，挂起的 Future 才归假时钟推进
    saver = PendingDerivativeCopySaver();
    container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(storage),
        derivativeCopySaverProvider.overrideWithValue(saver.saver),
        if (history != null)
          imageGenerationNotifierProvider.overrideWith(
            () => _RestoredGeneration(history),
          ),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(saver.releaseAll);
    await tester.pumpWidget(
      UncontrolledProviderScope(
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
                onPressed: () => ImageBatchProgressPanel.show(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 处理中的转圈一直在动，不能等界面静止。
  Future<void> settle(WidgetTester tester) async {
    for (var round = 0; round < 6; round++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openPanel(WidgetTester tester) async {
    await tester.tap(find.text('Open'));
    await settle(tester);
  }

  Future<ScriptedBatchOperation> open(
    WidgetTester tester,
    ScriptedBatchOperation operation, {
    Size size = const Size(1200, 900),
    double textScale = 1,
  }) async {
    await pumpHost(tester, size: size, textScale: textScale);
    notifier().start((_) => operation);
    await openPanel(tester);
    return operation;
  }

  testWidgets('without a batch nothing opens', (tester) async {
    await pumpHost(tester);
    await openPanel(tester);
    expect(panel, findsNothing);
  });

  testWidgets('progress follows the batch and closing keeps it running', (
    tester,
  ) async {
    final operation = await open(tester, ScriptedBatchOperation(3));
    expect(find.text(l10n.imageBatch_upscaleTitle), findsOneWidget);
    expect(find.text(l10n.imageBatch_progress(0, 3)), findsOneWidget);
    expect(find.text(l10n.imageBatch_statusRunning), findsOneWidget);
    expect(find.text(l10n.imageBatch_statusPending), findsNWidgets(2));
    expect(find.text(l10n.imageBatch_closeHint), findsOneWidget);

    operation.complete(0);
    await settle(tester);
    expect(find.text(l10n.imageBatch_progress(1, 3)), findsOneWidget);
    expect(find.text(l10n.imageBatch_statusSaved(200, 100)), findsOneWidget);
    expect(find.byTooltip(l10n.localGallery_showInFolder), findsOneWidget);

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(panel, findsNothing);
    expect(job()?.isActive, isTrue);
    operation.complete(1);
    await settle(tester);
    expect(operation.rendered, [0, 1, 2]);

    await openPanel(tester);
    expect(find.text(l10n.imageBatch_progress(2, 3)), findsOneWidget);
    operation.complete(2);
    await tester.pumpAndSettle();
    expect(find.text(l10n.imageBatch_progress(3, 3)), findsOneWidget);
    expect(button(l10n.imageBatch_stop), findsNothing);
    expect(find.text(l10n.imageBatch_output), findsOneWidget);

    // 看过结果再关掉，任务就此清掉
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(job(), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failures explain themselves and can be retried', (tester) async {
    final operation = await open(
      tester,
      ScriptedBatchOperation(2, addsToHistory: true),
    );
    operation.fail(0, 'graphics card is out of memory');
    await settle(tester);
    expect(find.text('graphics card is out of memory'), findsOneWidget);
    expect(find.text(l10n.imageBatch_failedCount(1)), findsOneWidget);
    expect(button(l10n.imageBatch_retryFailed(1)), findsNothing);

    operation.complete(1);
    await tester.pumpAndSettle();
    expect(find.text(l10n.imageBatch_outputWithHistory), findsOneWidget);
    await tester.tap(button(l10n.imageBatch_retryFailed(1)));
    await settle(tester);
    expect(operation.rendered, [0, 1, 0]);
    operation.complete(0);
    await tester.pumpAndSettle();
    expect(find.text(l10n.imageBatch_progress(2, 2)), findsOneWidget);
    expect(find.text(l10n.imageBatch_failedCount(1)), findsNothing);
  });

  testWidgets('stopping hands back the rest', (tester) async {
    final operation = await open(tester, ScriptedBatchOperation(3));
    await tester.tap(button(l10n.imageBatch_stop));
    await tester.pumpAndSettle();
    expect(find.text(l10n.imageBatch_remainingCount(3)), findsOneWidget);

    await tester.tap(button(l10n.imageBatch_continueRemaining(3)));
    await settle(tester);
    expect(operation.rendered, [0, 0]);
  });

  testWidgets('a paid request that is already out finishes first', (
    tester,
  ) async {
    final operation = await open(
      tester,
      ScriptedBatchOperation(2, canInterrupt: false),
    );
    await tester.tap(button(l10n.imageBatch_stop));
    await settle(tester);
    expect(find.text(l10n.imageBatch_stoppingAfterCurrent), findsOneWidget);
    expect(
      tester.widget<ButtonStyleButton>(button(l10n.imageBatch_stop)).onPressed,
      isNull,
    );
    operation.complete(0);
    await tester.pumpAndSettle();
    expect(find.text(l10n.imageBatch_progress(1, 2)), findsOneWidget);
    expect(find.text(l10n.imageBatch_remainingCount(1)), findsOneWidget);
  });

  testWidgets('a halted batch says why it stopped', (tester) async {
    const reason = 'NovelAI rejected the request (429)';
    final operation = await open(
      tester,
      ScriptedBatchOperation(2, canInterrupt: false, haltsOn: reason),
    );
    operation.fail(0, reason);
    await tester.pumpAndSettle();
    expect(find.text(reason), findsNWidgets(2));
    expect(button(l10n.imageBatch_continueRemaining(1)), findsOneWidget);
    expect(button(l10n.imageBatch_retryFailed(1)), findsOneWidget);
    expect(operation.rendered, [0]);
  });

  testWidgets('one image per click until continuous requests are allowed', (
    tester,
  ) async {
    final operation = await open(
      tester,
      ScriptedBatchOperation(3, automatic: false),
    );
    operation.complete(0);
    await tester.pumpAndSettle();
    expect(find.text(l10n.imageBatch_oneByOneNotice), findsOneWidget);
    await tester.tap(button(l10n.imageBatch_next));
    await settle(tester);
    expect(operation.rendered, [0, 1]);
    operation.complete(1);
    await tester.pumpAndSettle();
    expect(operation.rendered, [0, 1]);

    await tester.tap(find.text(l10n.imageBatch_allowContinuous));
    await tester.pumpAndSettle();
    expect(find.byType(ThemedConfirmDialog), findsOneWidget);
    await tester.tap(find.text(l10n.settings_autoContinueConfirmAction));
    operation.automatic = true;
    await tester.pumpAndSettle();
    expect(container.read(generationAutoContinueAllowedProvider), isTrue);
    expect(find.text(l10n.imageBatch_continuousNotice), findsOneWidget);
    expect(operation.rendered, [0, 1], reason: '打开开关本身不能发出请求');
    await tester.tap(button(l10n.imageBatch_continueRemaining(1)));
    await settle(tester);
    expect(operation.rendered, [0, 1, 2]);
  });

  testWidgets('a high cost is confirmed before the rest is sent', (
    tester,
  ) async {
    storage.values
      ..[StorageKeys.protectionMode] = true
      ..[StorageKeys.protectionWarnHighAnlasCost] = true
      ..[StorageKeys.protectionHighAnlasCostThreshold] = 6;
    const reason = 'offline';
    final operation = await open(
      tester,
      ScriptedBatchOperation(4, anlasCost: 3, haltsOn: reason),
    );
    operation.fail(0, reason);
    await tester.pumpAndSettle();

    await tester.tap(button(l10n.imageBatch_continueRemaining(3)));
    await tester.pumpAndSettle();
    expect(find.text(l10n.settings_highAnlasCostContent(9, 6)), findsOneWidget);
    await tester.tap(find.text(l10n.common_cancel));
    await tester.pumpAndSettle();
    expect(operation.rendered, [0]);

    // 只重试一张，没到阈值
    await tester.tap(button(l10n.imageBatch_retryFailed(1)));
    await settle(tester);
    expect(find.byType(ThemedConfirmDialog), findsNothing);
    expect(operation.rendered, [0, 0]);
    operation.complete(0);
    await tester.pumpAndSettle();

    await tester.tap(button(l10n.imageBatch_continueRemaining(3)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.settings_continueGeneration));
    await settle(tester);
    expect(operation.rendered, [0, 0, 1]);
  });

  testWidgets('an unfinished batch waits until it is given up', (tester) async {
    const reason = 'not signed in';
    final operation = await open(
      tester,
      ScriptedBatchOperation(3, haltsOn: reason),
    );
    operation.fail(0, reason);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(job()?.pendingCount, 2);

    await openPanel(tester);
    await tester.tap(button(l10n.imageBatch_retryFailed(1)));
    await settle(tester);
    expect(find.text(l10n.imageBatch_discardRest), findsNothing);
    operation.complete(0);
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10n.imageBatch_discardRest));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    expect(job(), isNull);
    expect(operation.rendered, [0, 0]);
  });

  testWidgets('saved files that missed the gallery index are mentioned', (
    tester,
  ) async {
    final operation = await open(tester, ScriptedBatchOperation(1));
    operation.complete(0);
    saver.indexing.complete(GalleryIndexAdmission.failed);
    saver.publishing.complete();
    await tester.pumpAndSettle();
    expect(find.text(l10n.derivative_galleryIndexFailed), findsOneWidget);
    expect(find.text(l10n.derivative_systemGalleryFailed), findsNothing);
  });

  testWidgets('problems show up while waiting for the next click', (
    tester,
  ) async {
    final operation = await open(
      tester,
      ScriptedBatchOperation(2, automatic: false),
    );
    saver.indexing.complete(GalleryIndexAdmission.failed);
    saver.publishing.complete();
    operation.complete(0);
    await tester.pumpAndSettle();
    expect(job()?.phase, ImageBatchPhase.awaitingUser);
    expect(find.text(l10n.imageBatch_oneByOneNotice), findsOneWidget);
    expect(find.text(l10n.derivative_galleryIndexFailed), findsOneWidget);
  });

  testWidgets('results the history had no room for are mentioned', (
    tester,
  ) async {
    await pumpHost(
      tester,
      history: [
        for (
          var index = 0;
          index < GenerationResultLifecycleService.historyLimit;
          index++
        )
          GeneratedImage(
            id: 'image$index',
            bytes: derivativeSourcePng(),
            width: 80,
            height: 60,
          ),
      ],
    );
    final operation = ScriptedBatchOperation(1, addsToHistory: true);
    notifier().start((_) => operation);
    await openPanel(tester);
    operation.complete(0);
    await tester.pumpAndSettle();

    expect(find.text(l10n.imageBatch_leftOutOfHistory(1)), findsOneWidget);
    expect(find.text(l10n.imageBatch_output), findsOneWidget);
    expect(find.text(l10n.imageBatch_outputWithHistory), findsNothing);
  });

  group('layout', () {
    for (final (size, textScale) in [
      (const Size(320, 568), 1.0),
      (const Size(320, 568), 3.0),
      (const Size(640, 340), 1.0),
      (const Size(640, 340), 3.0),
      (const Size(840, 700), 3.0),
      (const Size(1600, 900), 1.0),
    ]) {
      testWidgets('every state fits ${size.width}x${size.height} '
          'at ${textScale}x', (tester) async {
        const reason = 'The graphics card ran out of memory while upscaling';
        final operation = await open(
          tester,
          ScriptedBatchOperation(
            12,
            kind: ImageBatchKind.watermarkMosaic,
            haltsOn: reason,
          ),
          size: size,
          textScale: textScale,
        );
        Future<void> expectReachable(Finder finder) async {
          await tester.scrollUntilVisible(
            finder,
            120,
            scrollable: find
                .descendant(of: panel, matching: find.byType(Scrollable))
                .first,
          );
          await tester.pump();
          expect(finder.hitTestable(), findsOneWidget);
        }

        await expectReachable(button(l10n.imageBatch_stop));
        await expectReachable(find.text('image11.png'));
        operation.complete(0);
        await settle(tester);
        operation.fail(1, reason);
        await tester.pumpAndSettle();
        await tester.drag(
          find.descendant(of: panel, matching: find.byType(Scrollable)).first,
          const Offset(0, 5000),
        );
        await tester.pumpAndSettle();
        await expectReachable(button(l10n.imageBatch_continueRemaining(10)));
        await expectReachable(button(l10n.imageBatch_retryFailed(1)));
        await expectReachable(button(l10n.imageBatch_discardRest));
        expect(tester.takeException(), isNull);
      });
    }
  });
}

class _RestoredGeneration extends ImageGenerationNotifier {
  _RestoredGeneration(this._history);

  final List<GeneratedImage> _history;

  @override
  ImageGenerationState build() => ImageGenerationState(history: _history);

  @override
  Future<void> ensureGenerationHistoryRestored() async {}
}
