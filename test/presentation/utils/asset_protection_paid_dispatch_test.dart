import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/services/anlas_calculator.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/queue_state_storage.dart';
import 'package:nai_launcher/core/storage/replication_queue_blob_store_provider.dart';
import 'package:nai_launcher/core/storage/replication_queue_storage.dart';
import 'package:nai_launcher/data/models/director/director_tool_type.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/queue/replication_task.dart';
import 'package:nai_launcher/data/models/queue/replication_task_status.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/agent_chat/services/queue_toolbox.dart';
import 'package:nai_launcher/presentation/providers/character_prompt_provider.dart';
import 'package:nai_launcher/presentation/providers/comfyui/comfyui_provider.dart';
import 'package:nai_launcher/presentation/providers/director_tools_notifier.dart';
import 'package:nai_launcher/presentation/providers/generation/image_upscale_coordinator.dart';
import 'package:nai_launcher/presentation/providers/generation/image_workflow_controller.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/providers/krita/krita_bridge_notifier.dart';
import 'package:nai_launcher/presentation/providers/notification_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/queue_execution_provider.dart';
import 'package:nai_launcher/presentation/providers/replication_queue_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_billing.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/img2img_upscale_section.dart';
import 'package:nai_launcher/presentation/utils/asset_protection_guard.dart';
import 'package:nai_launcher/presentation/widgets/queue/execution_stats_panel.dart';

import '../../helpers/memory_queue_blob_store.dart';
import '../../helpers/queue_execution_harness.dart';

class _MemorySettingsStorage extends LocalStorageService {
  _MemorySettingsStorage([Map<String, Object?> initial = const {}])
    : _values = Map<String, Object?>.of(initial);

  final Map<String, Object?> _values;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    final value = _values[key];
    return value is T ? value : defaultValue;
  }

  @override
  Future<void> setSetting<T>(String key, T value) async {
    _values[key] = value;
  }

  @override
  int getImagesPerRequest() => 1;
}

class _SwitchableAuth extends AuthNotifier {
  _SwitchableAuth({String accountId = 'acc-1'}) : _initialAccountId = accountId;

  final String _initialAccountId;

  @override
  AuthState build() => AuthState(
    status: AuthStatus.authenticated,
    accountId: _initialAccountId,
  );

  void setAccountForTest(String nextAccountId) {
    state = state.copyWith(accountId: nextAccountId);
  }
}

class _SwitchableSubscription extends SubscriptionNotifier {
  _SwitchableSubscription(
    this._subscription, {
    this.freshBillingOverride,
  });

  UserSubscription _subscription;
  SubscriptionBillingView? freshBillingOverride;

  @override
  SubscriptionState build() => SubscriptionState.loaded(_subscription);

  void updateSubscription(UserSubscription next) {
    _subscription = next;
    state = SubscriptionState.loaded(next);
  }

  @override
  Future<SubscriptionBillingView> freshBillingView() async =>
      freshBillingOverride ?? super.freshBillingView();

  @override
  Future<bool> refreshBalance({
    SubscriptionRefreshPriority priority =
        SubscriptionRefreshPriority.userInitiated,
  }) async {
    state = SubscriptionState.loaded(_subscription);
    return true;
  }
}

class _RecordingQueueExecution extends QueueExecutionNotifier {
  int startCalls = 0;
  int resumeCalls = 0;

  @override
  QueueExecutionState build() => const QueueExecutionState();

  @override
  Future<QueueStartResult> startQueue() async {
    startCalls++;
    return QueueStartResult.started;
  }

  @override
  Future<void> resume() async {
    resumeCalls++;
  }
}

class _SeededQueue extends ReplicationQueueNotifier {
  _SeededQueue(this._tasks);
  final List<ReplicationTask> _tasks;

  @override
  ReplicationQueueState build() => ReplicationQueueState(tasks: _tasks);
}

class _FixedParamsNotifier extends QueueTestGenerationParamsNotifier {
  _FixedParamsNotifier(this._params);
  final ImageParams _params;

  @override
  ImageParams build() => _params;

  void setSourceImageForTest(Uint8List? next) {
    state = state.copyWith(sourceImage: next);
  }
}

class _FixedWorkflowController extends ImageWorkflowController {
  _FixedWorkflowController(this._workflow);
  final ImageWorkflowState _workflow;

  @override
  ImageWorkflowState build() => _workflow;
}

base class _RecordingUpscaleCoordinator extends ImageUpscaleCoordinator {
  _RecordingUpscaleCoordinator(super.ref, this.onRun);

  final VoidCallback onRun;

  @override
  Future<ImageUpscaleResult> runFromGenerationPage() async {
    onRun();
    return const ImageUpscaleSuccess(
      kind: ImageUpscaleKind.novelAi,
      width: 2048,
      height: 2048,
    );
  }
}

final _refProvider = Provider<Ref>((ref) => ref);

const _paidSubscription = UserSubscription(
  tier: 1,
  active: true,
  trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 500),
);

const _opusSubscription = UserSubscription(
  tier: 3,
  active: true,
  trainingStepsLeft: TrainingStepsInfo(fixedTrainingStepsLeft: 10000),
);

/// 保护模式开、阈值 1：任何正数估价都会弹确认，用于验证确认流程本身。
const _confirmAnyPaidCost = <String, Object?>{
  StorageKeys.protectionMode: true,
  StorageKeys.protectionHighAnlasCostThreshold: 1,
};

Uint8List _png(int w, int h) =>
    Uint8List.fromList(img.encodePng(img.Image(width: w, height: h)));

void main() {
  group('OD-1 Paid-Dispatch Anlas Authorization Witnesses', () {
    testWidgets(
      'confirmHighAnlasCost always estimates but only prompts once the worst case reaches the threshold',
      (tester) async {
        for (final (label, protectionMode, threshold, known, cost, prompts) in [
          ('protectionMode off', false, 50, 80, 80, false),
          ('cost below threshold', true, 50, 49, 49, false),
          ('cost equals threshold', true, 50, 50, 50, true),
          ('unverified ceiling reaches threshold', true, 50, 20, 60, true),
        ]) {
          var estimatorCalls = 0;
          bool? result;
          final container = ProviderContainer(
            overrides: [
              localStorageServiceProvider.overrideWithValue(
                _MemorySettingsStorage({
                  StorageKeys.protectionMode: protectionMode,
                  StorageKeys.protectionHighAnlasCostThreshold: threshold,
                }),
              ),
              authNotifierProvider.overrideWith(_SwitchableAuth.new),
              subscriptionNotifierProvider.overrideWith(
                () => _SwitchableSubscription(_paidSubscription),
              ),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                locale: const Locale('en'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => FilledButton(
                      onPressed: () async {
                        result = await AssetProtectionGuard.confirmHighAnlasCost(
                          context: context,
                          ref: ref,
                          estimateCost: () async {
                            estimatorCalls++;
                            return (knownCost: known, confirmationCost: cost);
                          },
                        );
                      },
                      child: const Text('Trigger'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Trigger'));
          await tester.pumpAndSettle();

          expect(estimatorCalls, 1, reason: '$label must call estimator');
          if (!prompts) {
            expect(result, isTrue, reason: '$label must dispatch directly');
            expect(find.text('Cancel'), findsNothing);
            continue;
          }
          expect(
            result,
            isNull,
            reason: '$label must wait for explicit user confirmation',
          );
          expect(
            find.textContaining('$cost'),
            findsWidgets,
            reason: '$label must display estimated cost $cost Anlas',
          );

          // Cancel -> returns false.
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(result, isFalse, reason: '$label cancel must return false');
        }
      },
    );

    testWidgets(
      'confirmPaidDispatch below the threshold dispatches directly unless the caller opts out',
      (tester) async {
        for (final (label, confirmEvenWhenFree, applyThreshold, cost, prompts)
            in [
              ('default policy', false, true, 2, false),
              ('threshold opt-out, paid', false, false, 2, true),
              ('threshold opt-out, free', false, false, 0, false),
              ('confirm even when free', true, true, 0, true),
            ]) {
          PaidDispatchAuthorization? result;
          var settled = false;
          final container = ProviderContainer(
            overrides: [
              localStorageServiceProvider.overrideWithValue(
                _MemorySettingsStorage({
                  StorageKeys.protectionMode: true,
                  StorageKeys.protectionHighAnlasCostThreshold: 50,
                }),
              ),
              authNotifierProvider.overrideWith(_SwitchableAuth.new),
              subscriptionNotifierProvider.overrideWith(
                () => _SwitchableSubscription(_paidSubscription),
              ),
            ],
          );
          addTearDown(container.dispose);

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                locale: const Locale('en'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => FilledButton(
                      onPressed: () async {
                        result = await AssetProtectionGuard.confirmPaidDispatch(
                          context: context,
                          ref: ref,
                          operation: PaidOperationKind.vibeEncoding,
                          confirmEvenWhenFree: confirmEvenWhenFree,
                          applyHighCostThreshold: applyThreshold,
                          fingerprint: () => 'req',
                          estimate: (_) async =>
                              KnownPaidCostEstimate(knownCost: cost),
                        );
                        settled = true;
                      },
                      child: const Text('Trigger'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Trigger'));
          await tester.pumpAndSettle();

          if (!prompts) {
            expect(settled, isTrue, reason: '$label must not open a dialog');
            expect(result?.authorizedCostCeiling, cost, reason: label);
            continue;
          }
          expect(settled, isFalse, reason: '$label must wait for the dialog');
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(settled, isTrue, reason: label);
          expect(result, isNull, reason: '$label cancel must not authorize');
        }
      },
    );

    test(
      'DirectorToolsState never treats unknown dimensions as 0 Anlas for remote tools',
      () {
        const remoteMissingDims = DirectorToolsState(
          selectedTool: DirectorToolType.removeBackground,
          imageWidth: 0,
          imageHeight: 0,
        );
        expect(
          remoteMissingDims.estimatedAnlasCost(isOpus: false),
          isNot(0),
        );
        expect(
          remoteMissingDims.estimatedAnlasCost(isOpus: true),
          isNot(0),
        );

        // Local tool remains 0.
        const localTool = DirectorToolsState(
          selectedTool: DirectorToolType.pixelSnap,
          imageWidth: 0,
          imageHeight: 0,
        );
        expect(localTool.estimatedAnlasCost(isOpus: false), 0);
      },
    );

    testWidgets(
      'NovelAI cloud upscale prompts with estimated cost before dispatching',
      (tester) async {
        final source = _png(1024, 1024);
        var upscaleRunCalls = 0;
        const upscaleWorkflow = ImageWorkflowState(
          mode: ImageWorkflowMode.upscale,
          sourceWidth: 1024,
          sourceHeight: 1024,
          sourceImageWidth: 1024,
          sourceImageHeight: 1024,
          upscale: UpscaleWorkflowSettings(backend: UpscaleBackend.novelai),
        );
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              _MemorySettingsStorage(_confirmAnyPaidCost),
            ),
            authNotifierProvider.overrideWith(_SwitchableAuth.new),
            subscriptionNotifierProvider.overrideWith(
              () => _SwitchableSubscription(_paidSubscription),
            ),
            generationParamsNotifierProvider.overrideWith(
              () => _FixedParamsNotifier(
                ImageParams(
                  prompt: 'upscale me',
                  width: 1024,
                  height: 1024,
                  sourceImage: source,
                ),
              ),
            ),
            imageWorkflowControllerProvider.overrideWith(
              () => _FixedWorkflowController(upscaleWorkflow),
            ),
            imageUpscaleCoordinatorProvider.overrideWith(
              (ref) => _RecordingUpscaleCoordinator(
                ref,
                () => upscaleRunCalls++,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Img2ImgUpscaleSection(workflow: upscaleWorkflow),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final button = find.byType(FilledButton).first;
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();

        // Must NOT have dispatched before confirmation!
        expect(upscaleRunCalls, 0);
        final expectedCost = AnlasCalculator.calculateNovelAiUpscaleCost(
          inputWidth: 1024,
          inputHeight: 1024,
          scale: 2,
          isOpus: false,
        );
        expect(expectedCost, greaterThan(0));
        expect(find.textContaining('$expectedCost'), findsWidgets);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(upscaleRunCalls, 0);
      },
    );

    testWidgets(
      'ExecutionStatsPanel startQueue prompts with batch Anlas estimate before starting',
      (tester) async {
        final execution = _RecordingQueueExecution();
        final task = ReplicationTask.create(
          prompt: 'paid queued task',
          width: 1024,
          height: 1024,
          steps: 28,
        );
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              _MemorySettingsStorage(_confirmAnyPaidCost),
            ),
            authNotifierProvider.overrideWith(_SwitchableAuth.new),
            subscriptionNotifierProvider.overrideWith(
              () => _SwitchableSubscription(_paidSubscription),
            ),
            replicationQueueNotifierProvider.overrideWith(
              () => _SeededQueue([task]),
            ),
            replicationQueueBlobStoreProvider.overrideWithValue(
              memoryQueueBlobStore(),
            ),
            queueExecutionNotifierProvider.overrideWith(() => execution),
            generationParamsNotifierProvider.overrideWith(
              () => _FixedParamsNotifier(
                const ImageParams(prompt: 'base', width: 1024, height: 1024),
              ),
            ),
            imageWorkflowControllerProvider.overrideWith(
              () => _FixedWorkflowController(const ImageWorkflowState()),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(body: ExecutionStatsPanel()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final startButton = find.byType(FilledButton).first;
        await tester.tap(startButton);
        await tester.pumpAndSettle();

        expect(execution.startCalls, 0);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(execution.startCalls, 0);
      },
    );

    test(
      'QueueToolbox rejects execution if account, endpoint, or subscription billing changes after preparation',
      () async {
        final auth = _SwitchableAuth(accountId: 'account-A');
        final endpointService = NaiApiEndpointService();
        final execution = _RecordingQueueExecution();
        final task = ReplicationTask.create(
          prompt: 'agent queued task',
          width: 1024,
          height: 1024,
          steps: 28,
        );
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              _MemorySettingsStorage(),
            ),
            authNotifierProvider.overrideWith(() => auth),
            naiApiEndpointServiceProvider.overrideWithValue(endpointService),
            subscriptionNotifierProvider.overrideWith(
              () => _SwitchableSubscription(_opusSubscription),
            ),
            replicationQueueNotifierProvider.overrideWith(
              () => _SeededQueue([task]),
            ),
            replicationQueueBlobStoreProvider.overrideWithValue(
              memoryQueueBlobStore(),
            ),
            queueExecutionNotifierProvider.overrideWith(() => execution),
            generationParamsNotifierProvider.overrideWith(
              () => _FixedParamsNotifier(
                const ImageParams(prompt: 'base', width: 1024, height: 1024),
              ),
            ),
            imageWorkflowControllerProvider.overrideWith(
              () => _FixedWorkflowController(const ImageWorkflowState()),
            ),
          ],
        );
        addTearDown(container.dispose);
        final subscriptionSub = container.listen(
          subscriptionNotifierProvider,
          (_, __) {},
        );
        addTearDown(subscriptionSub.close);
        final subscription =
            container.read(subscriptionNotifierProvider.notifier)
                as _SwitchableSubscription;
        final toolbox = QueueToolbox(
          container.read(_refProvider),
          QueueControlRuntime(),
        );

        Future<Map<String, dynamic>> runTool(
          String name,
          Map<String, dynamic> params,
        ) async {
          final result = await toolbox
              .tools()
              .firstWhere((tool) => tool.name == name)
              .execute(name, params);
          return jsonDecode(
                result.content.whereType<ToolResultTextContent>().single.text,
              )
              as Map<String, dynamic>;
        }

        // 1. Account switch between prepare and start must fail with zero dispatch.
        final prep1 = await runTool('prepare_generation_queue_execution', {
          'action': 'start',
        });
        expect(prep1['ok'], isTrue);
        auth.setAccountForTest('account-B');
        final res1 = await runTool('start_generation_queue', {
          'queue_preparation_id': prep1['queue_preparation_id'],
          'confirmed': true,
        });
        expect(res1['ok'], isFalse);
        expect(execution.startCalls, 0);

        // 2. Endpoint switch between prepare and start must fail with zero dispatch.
        final prep2 = await runTool('prepare_generation_queue_execution', {
          'action': 'start',
        });
        expect(prep2['ok'], isTrue);
        endpointService.setCurrent(
          const NaiApiEndpointConfig(
            mainBaseUrl: 'https://custom.example.com',
            imageBaseUrl: 'https://custom-img.example.com',
          ),
        );
        final res2 = await runTool('start_generation_queue', {
          'queue_preparation_id': prep2['queue_preparation_id'],
          'confirmed': true,
        });
        expect(res2['ok'], isFalse);
        expect(execution.startCalls, 0);

        // 3. Billing tier change (Opus -> Paid) between prepare and start must fail with zero dispatch.
        endpointService.resetToOfficial();
        final prep3 = await runTool('prepare_generation_queue_execution', {
          'action': 'start',
        });
        expect(prep3['ok'], isTrue);
        subscription.updateSubscription(_paidSubscription);
        final res3 = await runTool('start_generation_queue', {
          'queue_preparation_id': prep3['queue_preparation_id'],
          'confirmed': true,
        });
        expect(res3['ok'], isFalse);
        expect(execution.startCalls, 0);
      },
    );

    test(
      'unknown or invalid estimates never degrade to 0 and Vibe helper distinguishes cached vs uncached',
      () {
        expect(
          KnownPaidCostEstimate.fromRaw(knownCost: null),
          isA<UnknownPaidCostEstimate>(),
        );
        expect(
          KnownPaidCostEstimate.fromRaw(knownCost: AnlasCalculator.invalidCost),
          isA<UnknownPaidCostEstimate>(),
        );
        expect(
          KnownPaidCostEstimate.fromRaw(knownCost: 0, confirmationCost: -1),
          isA<UnknownPaidCostEstimate>(),
        );

        final rawVibe = VibeReference(
          displayName: 'raw',
          vibeEncoding: '',
          rawImageData: Uint8List.fromList([1, 2, 3]),
          strength: 0.6,
          infoExtracted: 0.7,
          sourceType: VibeSourceType.rawImage,
        );
        final uncachedCost = estimateVibeEncodingPaidCost(
          model: 'nai-diffusion-4-5-full',
          vibes: [rawVibe],
          hasCachedEncoding: (_, {required model, required informationExtracted}) =>
              false,
        );
        expect(uncachedCost, const KnownPaidCostEstimate(knownCost: 2));

        final cachedCost = estimateVibeEncodingPaidCost(
          model: 'nai-diffusion-4-5-full',
          vibes: [rawVibe],
          hasCachedEncoding: (_, {required model, required informationExtracted}) =>
              true,
        );
        expect(cachedCost, const KnownPaidCostEstimate.free());
      },
    );

    testWidgets(
      'confirmPaidDispatch aborts dispatch if account, endpoint, subscription, or fingerprint mutates while dialog is open',
      (tester) async {
        for (final mutation in ['account', 'endpoint', 'billing', 'fingerprint']) {
          final endpointService = NaiApiEndpointService();
          var fingerprintValue = 'req-v1';
          PaidDispatchAuthorization? result;
          final container = ProviderContainer(
            overrides: [
              localStorageServiceProvider.overrideWithValue(
                _MemorySettingsStorage(_confirmAnyPaidCost),
              ),
              authNotifierProvider.overrideWith(_SwitchableAuth.new),
              naiApiEndpointServiceProvider.overrideWithValue(endpointService),
              subscriptionNotifierProvider.overrideWith(
                () => _SwitchableSubscription(_opusSubscription),
              ),
            ],
          );
          final subKeepAlive = container.listen(
            subscriptionNotifierProvider,
            (_, __) {},
          );

          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                locale: const Locale('en'),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                home: Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => FilledButton(
                      onPressed: () async {
                        result = await AssetProtectionGuard.confirmPaidDispatch(
                          context: context,
                          ref: ref,
                          operation: PaidOperationKind.generation,
                          fingerprint: () => fingerprintValue,
                          estimate: (_) async =>
                              const KnownPaidCostEstimate(knownCost: 25),
                        );
                      },
                      child: const Text('Run'),
                    ),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Run'));
          await tester.pumpAndSettle();
          expect(find.text('Continue Generation'), findsOneWidget);

          switch (mutation) {
            case 'account':
              (container.read(authNotifierProvider.notifier) as _SwitchableAuth)
                  .setAccountForTest('acc-2');
            case 'endpoint':
              endpointService.setCurrent(
                const NaiApiEndpointConfig(
                  mainBaseUrl: 'https://alt.example.com',
                  imageBaseUrl: 'https://alt-img.example.com',
                ),
              );
            case 'billing':
              (container.read(subscriptionNotifierProvider.notifier)
                      as _SwitchableSubscription)
                  .updateSubscription(_paidSubscription);
            case 'fingerprint':
              fingerprintValue = 'req-v2-edited';
          }

          await tester.tap(find.text('Continue Generation'));
          await tester.pumpAndSettle();
          expect(
            result,
            isNull,
            reason: 'mutating $mutation during confirmation must abort dispatch',
          );
          await tester.pumpWidget(const SizedBox.shrink());
          subKeepAlive.close();
          container.dispose();
          await tester.pump(Duration.zero);
        }
      },
    );

    testWidgets(
      'local ComfyUI upscale bypasses Anlas prompt while NovelAI cloud upscale requires confirmation',
      (tester) async {
        final source = _png(1024, 1024);
        var runCalls = 0;
        const localWorkflow = ImageWorkflowState(
          mode: ImageWorkflowMode.upscale,
          sourceWidth: 1024,
          sourceHeight: 1024,
          sourceImageWidth: 1024,
          sourceImageHeight: 1024,
          upscale: UpscaleWorkflowSettings(
            backend: UpscaleBackend.comfyui,
            comfyModule: ComfyUpscaleModule.rtx,
          ),
        );
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              _MemorySettingsStorage(),
            ),
            comfyUISettingsProvider.overrideWith(_EnabledComfyUISettings.new),
            authNotifierProvider.overrideWith(_SwitchableAuth.new),
            subscriptionNotifierProvider.overrideWith(
              () => _SwitchableSubscription(_paidSubscription),
            ),
            generationParamsNotifierProvider.overrideWith(
              () => _FixedParamsNotifier(
                ImageParams(
                  prompt: 'local comfy',
                  width: 1024,
                  height: 1024,
                  sourceImage: source,
                ),
              ),
            ),
            imageWorkflowControllerProvider.overrideWith(
              () => _FixedWorkflowController(localWorkflow),
            ),
            imageUpscaleCoordinatorProvider.overrideWith(
              (ref) => _RecordingUpscaleCoordinator(ref, () => runCalls++),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Img2ImgUpscaleSection(workflow: localWorkflow),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final button = find.byType(FilledButton).first;
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(runCalls, 1);
      },
    );

    testWidgets(
      'resuming an already in-flight paused run clears pause without soliciting a second approval',
      (tester) async {
        final runningTask = ReplicationTask.create(
          prompt: 'already in flight',
        ).copyWith(status: ReplicationTaskStatus.running);
        final execution = _PausedInFlightQueueExecution(runningTask.id);
        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              _MemorySettingsStorage(),
            ),
            authNotifierProvider.overrideWith(_SwitchableAuth.new),
            subscriptionNotifierProvider.overrideWith(
              () => _SwitchableSubscription(_paidSubscription),
            ),
            replicationQueueNotifierProvider.overrideWith(
              () => _SeededQueue([runningTask]),
            ),
            queueExecutionNotifierProvider.overrideWith(() => execution),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(body: ExecutionStatsPanel()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final resumeButton = find.byType(FilledButton).first;
        await tester.tap(resumeButton);
        await tester.pumpAndSettle();

        expect(execution.resumeCalls, 1);
        expect(find.text('Cancel'), findsNothing);
      },
    );

    test(
      'QueueExecutionNotifier enforces immutable batch authorization across account switch, task edit, chargeable retry, and ceiling exceedance',
      () {
        fakeAsync((async) {
          final auth = _SwitchableAuth(accountId: 'acc-1');
          final tasks = [
            ReplicationTask.create(prompt: 'first'),
            ReplicationTask.create(prompt: 'second'),
          ];
          final generation = ControlledImageGenerationNotifier();
          final container = ProviderContainer(
            overrides: [
              replicationQueueStorageProvider.overrideWithValue(
                MemoryReplicationQueueStorage(),
              ),
              queueStateStorageProvider.overrideWithValue(
                MemoryQueueStateStorage(),
              ),
              localStorageServiceProvider.overrideWithValue(
                ConfiguredLocalStorageService(
                  retryCount: 2,
                  retryIntervalSeconds: 1.0,
                ),
              ),
              notificationSettingsNotifierProvider.overrideWith(
                DisabledNotificationSettingsNotifier.new,
              ),
              authNotifierProvider.overrideWith(() => auth),
              subscriptionNotifierProvider.overrideWith(
                () => _SwitchableSubscription(_paidSubscription),
              ),
              replicationQueueNotifierProvider.overrideWith(
                () => TestReplicationQueueNotifier(tasks),
              ),
              replicationQueueBlobStoreProvider.overrideWithValue(
                memoryQueueBlobStore(),
              ),
              characterPromptNotifierProvider.overrideWith(
                () => TestCharacterPromptNotifier(const []),
              ),
              imageGenerationNotifierProvider.overrideWith(() => generation),
              kritaBridgeNotifierProvider.overrideWith(
                TestKritaBridgeNotifier.new,
              ),
              queueExecutionNotifierProvider.overrideWith(
                TestQueueExecutionNotifier.new,
              ),
              generationParamsNotifierProvider.overrideWith(
                () => _FixedParamsNotifier(
                  const ImageParams(
                    prompt: 'base',
                    width: 1024,
                    height: 1024,
                    steps: 28,
                    nSamples: 1,
                  ),
                ),
              ),
              imageWorkflowControllerProvider.overrideWith(
                () => _FixedWorkflowController(const ImageWorkflowState()),
              ),
            ],
          );
          final subKeepAlive = container.listen(
            subscriptionNotifierProvider,
            (_, __) {},
          );
          void flush() => async.flushMicrotasks();
          final execution =
              container.read(queueExecutionNotifierProvider.notifier)
                  as TestQueueExecutionNotifier;
          QueueExecutionState execState() =>
              container.read(queueExecutionNotifierProvider);
          try {
            final pageParams = container.read(generationParamsNotifierProvider);
            final pageFocused = container
                .read(imageWorkflowControllerProvider)
                .focusedSnapshot;
            final singleCost = AnlasCalculator.calculate(
              pageParams,
              batchCount: 1,
              batchSize: 1,
              isOpus: false,
            );
            expect(singleCost, greaterThan(0));

            QueueBatchAuthorization buildAuth({required int ceiling}) {
              final currentTasks = container
                  .read(replicationQueueNotifierProvider)
                  .tasks;
              return QueueBatchAuthorization(
                identity: PaidDispatchIdentity.capture(
                  container,
                  billing: const SubscriptionBillingView(
                    isOpus: false,
                    opusQuotaExhausted: false,
                  ),
                ),
                orderedTaskIds: [for (final t in currentTasks) t.id],
                taskFingerprintsById: {
                  for (final t in currentTasks)
                    t.id: QueueBatchAuthorization.fingerprintTaskContent(
                      t,
                      pageParams: pageParams,
                      pageBatchSize: 1,
                      pageFocused: pageFocused,
                    ),
                },
                estimatedTotalAnlas: ceiling,
                authorizedCostCeiling: ceiling,
              );
            }

            // 1. Chargeable retry must pause instead of spending a second time without fresh approval.
            execution.startAuthorizedQueue(buildAuth(ceiling: singleCost * 2));
            flush();
            expect(generation.startedPrompts, ['first']);

            generation.fail(0);
            generation.settle(0);
            flush();
            expect(execState().retryCount, 1);

            async.elapse(const Duration(seconds: 2));
            flush();
            expect(
              generation.startedPrompts,
              ['first'],
              reason:
                  'chargeable retry must not dispatch without fresh approval',
            );
            expect(execState().isPaused, isTrue);

            // 2. Account switch mid-batch blocks next task dispatch (0 unauthorized paid dispatches).
            execution.stopExecution();
            flush();
            execution.startAuthorizedQueue(buildAuth(ceiling: singleCost * 2));
            flush();
            expect(generation.startedPrompts, ['first', 'first']);

            auth.setAccountForTest('acc-2');
            generation.complete(1);
            generation.settle(1);
            flush();

            expect(
              generation.startedPrompts,
              ['first', 'first'],
              reason: 'account switch must prevent task 2 from dispatching',
            );
            expect(execState().isPaused, isTrue);
            expect(execution.activeBatchAuthorization, isNull);

            // 3. Ceiling exceedance blocks task 2 when remaining ceiling is 0.
            execution.stopExecution();
            flush();
            execution.startAuthorizedQueue(buildAuth(ceiling: 0));
            flush();
            expect(
              generation.startedPrompts,
              ['first', 'first'],
              reason: 'task exceeding authorized cost ceiling must be paused',
            );
            expect(execState().isPaused, isTrue);

            // 4. Editing a pending task invalidates the immutable batch authorization.
            execution.stopExecution();
            flush();
            final authBeforeEdit = buildAuth(ceiling: singleCost * 4);
            final currentTasks = container
                .read(replicationQueueNotifierProvider)
                .tasks;
            final edited = currentTasks.first.copyWith(prompt: 'first-edited');
            container
                .read(replicationQueueNotifierProvider.notifier)
                .updateTask(edited);
            flush();
            execution.startAuthorizedQueue(authBeforeEdit);
            flush();
            expect(
              generation.startedPrompts,
              ['first', 'first'],
              reason:
                  'editing task content must invalidate pre-approved batch authorization',
            );
            expect(execState().isPaused, isTrue);
          } finally {
            subKeepAlive.close();
            container.dispose();
          }
        });
      },
    );

    testWidgets(
      'cloud upscale aborts dispatch if sourceImage mutates while confirmation dialog is open',
      (tester) async {
        final pngA = _png(512, 512);
        final imgB = img.Image(width: 512, height: 512);
        imgB.setPixelRgba(0, 0, 255, 0, 0, 255);
        final pngB = Uint8List.fromList(img.encodePng(imgB));

        const workflow = ImageWorkflowState(
          mode: ImageWorkflowMode.upscale,
          sourceWidth: 512,
          sourceHeight: 512,
          sourceImageWidth: 512,
          sourceImageHeight: 512,
          upscale: UpscaleWorkflowSettings(backend: UpscaleBackend.novelai),
        );
        final paramsNotifier = _FixedParamsNotifier(
          ImageParams(sourceImage: pngA, width: 512, height: 512),
        );
        var upscaleCalls = 0;

        final container = ProviderContainer(
          overrides: [
            localStorageServiceProvider.overrideWithValue(
              _MemorySettingsStorage(_confirmAnyPaidCost),
            ),
            authNotifierProvider.overrideWith(_SwitchableAuth.new),
            subscriptionNotifierProvider.overrideWith(
              () => _SwitchableSubscription(_paidSubscription),
            ),
            generationParamsNotifierProvider.overrideWith(() => paramsNotifier),
            imageWorkflowControllerProvider.overrideWith(
              () => _FixedWorkflowController(workflow),
            ),
            imageUpscaleCoordinatorProvider.overrideWith(
              (ref) => _RecordingUpscaleCoordinator(ref, () => upscaleCalls++),
            ),
          ],
        );
        final subKeepAlive = container.listen(
          subscriptionNotifierProvider,
          (_, __) {},
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              locale: Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Img2ImgUpscaleSection(workflow: workflow),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byType(FilledButton).first);
        await tester.pumpAndSettle();
        expect(find.text('Confirm'), findsOneWidget);

        // Mutate live source image while confirmation dialog is open.
        paramsNotifier.setSourceImageForTest(pngB);
        await tester.pump();

        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();

        expect(
          upscaleCalls,
          0,
          reason:
              'mutating sourceImage while upscale dialog is open must abort dispatch',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        subKeepAlive.close();
        container.dispose();
        await tester.pump(Duration.zero);
      },
    );

    testWidgets(
      'Opus cached billing with unverified refresh confirms worst-case ceiling, dispatches cleanly, and still blocks real live billing drift (UI)',
      (tester) async {
        // 1. UI path: confirmQueueBatchDispatch -> startAuthorizedQueue.
        final uiTasks = [
          ReplicationTask.create(prompt: 'first'),
          ReplicationTask.create(prompt: 'second'),
        ];
        final uiSubscription = _SwitchableSubscription(
          _opusSubscription,
          freshBillingOverride: SubscriptionBillingView.unverified,
        );
        final uiGeneration = ControlledImageGenerationNotifier();
        final uiContainer = ProviderContainer(
          overrides: [
            replicationQueueStorageProvider.overrideWithValue(
              MemoryReplicationQueueStorage(),
            ),
            queueStateStorageProvider.overrideWithValue(
              MemoryQueueStateStorage(),
            ),
            localStorageServiceProvider.overrideWithValue(
              _MemorySettingsStorage(_confirmAnyPaidCost),
            ),
            notificationSettingsNotifierProvider.overrideWith(
              DisabledNotificationSettingsNotifier.new,
            ),
            authNotifierProvider.overrideWith(_SwitchableAuth.new),
            subscriptionNotifierProvider.overrideWith(() => uiSubscription),
            replicationQueueNotifierProvider.overrideWith(
              () => TestReplicationQueueNotifier(uiTasks),
            ),
            replicationQueueBlobStoreProvider.overrideWithValue(
              memoryQueueBlobStore(),
            ),
            characterPromptNotifierProvider.overrideWith(
              () => TestCharacterPromptNotifier(const []),
            ),
            imageGenerationNotifierProvider.overrideWith(() => uiGeneration),
            kritaBridgeNotifierProvider.overrideWith(
              TestKritaBridgeNotifier.new,
            ),
            queueExecutionNotifierProvider.overrideWith(
              TestQueueExecutionNotifier.new,
            ),
            generationParamsNotifierProvider.overrideWith(
              () => _FixedParamsNotifier(
                const ImageParams(
                  prompt: 'base',
                  width: 1024,
                  height: 1024,
                  steps: 28,
                  nSamples: 1,
                ),
              ),
            ),
            imageWorkflowControllerProvider.overrideWith(
              () => _FixedWorkflowController(const ImageWorkflowState()),
            ),
          ],
        );
        final uiSubKeepAlive = uiContainer.listen(
          subscriptionNotifierProvider,
          (_, __) {},
        );

        QueueBatchAuthorization? uiAuth;
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: uiContainer,
            child: MaterialApp(
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => FilledButton(
                    onPressed: () async {
                      uiAuth =
                          await AssetProtectionGuard.confirmQueueBatchDispatch(
                            context: context,
                            ref: ref,
                            tasks: uiTasks,
                            actionLabel: 'Start',
                          );
                    },
                    child: const Text('ConfirmBatch'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('ConfirmBatch'));
        await tester.pumpAndSettle();
        // Unverified refresh must prompt with worst-case non-Opus ceiling.
        expect(find.text('Start'), findsOneWidget);

        await tester.tap(find.text('Start'));
        await tester.pumpAndSettle();
        expect(uiAuth, isNotNull);
        expect(uiAuth!.authorizedCostCeiling, greaterThan(0));

        final uiExec =
            uiContainer.read(queueExecutionNotifierProvider.notifier)
                as TestQueueExecutionNotifier;
        final startResult = await uiExec.startAuthorizedQueue(uiAuth!);
        await tester.pump();
        expect(startResult, QueueStartResult.started);
        expect(
          uiGeneration.startedPrompts,
          ['first'],
          reason:
              'user-approved worst-case ceiling must not deadlock when live billing stays Opus',
        );

        // Real live billing drift (Opus -> Paid tier) before task 2 must block dispatch.
        uiSubscription.updateSubscription(_paidSubscription);
        uiGeneration.complete(0);
        uiGeneration.settle(0);
        await tester.pump();
        await tester.pump();

        expect(
          uiGeneration.startedPrompts,
          ['first'],
          reason: 'real live billing drift must block task 2 from dispatching',
        );
        expect(
          uiContainer.read(queueExecutionNotifierProvider).isPaused,
          isTrue,
        );

        await tester.pumpWidget(const SizedBox.shrink());
        uiSubKeepAlive.close();
        uiContainer.dispose();
        await tester.pump(Duration.zero);
      },
    );

    test(
      'Opus cached billing with unverified refresh confirms worst-case ceiling, dispatches cleanly, and still blocks real live billing drift (Agent)',
      () async {
        // 2. Agent QueueToolbox path under the same Opus live + unverified refresh condition.
        final agentTasks = [
          ReplicationTask.create(prompt: 'agent-first'),
          ReplicationTask.create(prompt: 'agent-second'),
        ];
        final agentSubscription = _SwitchableSubscription(
          _opusSubscription,
          freshBillingOverride: SubscriptionBillingView.unverified,
        );
        final agentGeneration = ControlledImageGenerationNotifier();
        final agentContainer = ProviderContainer(
          overrides: [
            replicationQueueStorageProvider.overrideWithValue(
              MemoryReplicationQueueStorage(),
            ),
            queueStateStorageProvider.overrideWithValue(
              MemoryQueueStateStorage(),
            ),
            localStorageServiceProvider.overrideWithValue(
              _MemorySettingsStorage(),
            ),
            notificationSettingsNotifierProvider.overrideWith(
              DisabledNotificationSettingsNotifier.new,
            ),
            authNotifierProvider.overrideWith(_SwitchableAuth.new),
            subscriptionNotifierProvider.overrideWith(() => agentSubscription),
            replicationQueueNotifierProvider.overrideWith(
              () => TestReplicationQueueNotifier(agentTasks),
            ),
            replicationQueueBlobStoreProvider.overrideWithValue(
              memoryQueueBlobStore(),
            ),
            characterPromptNotifierProvider.overrideWith(
              () => TestCharacterPromptNotifier(const []),
            ),
            imageGenerationNotifierProvider.overrideWith(() => agentGeneration),
            kritaBridgeNotifierProvider.overrideWith(
              TestKritaBridgeNotifier.new,
            ),
            queueExecutionNotifierProvider.overrideWith(
              TestQueueExecutionNotifier.new,
            ),
            generationParamsNotifierProvider.overrideWith(
              () => _FixedParamsNotifier(
                const ImageParams(
                  prompt: 'base',
                  width: 1024,
                  height: 1024,
                  steps: 28,
                  nSamples: 1,
                ),
              ),
            ),
            imageWorkflowControllerProvider.overrideWith(
              () => _FixedWorkflowController(const ImageWorkflowState()),
            ),
          ],
        );
        final agentSubKeepAlive = agentContainer.listen(
          subscriptionNotifierProvider,
          (_, __) {},
        );
        try {
          final toolbox = QueueToolbox(
            agentContainer.read(_refProvider),
            QueueControlRuntime(),
          );
          final prepare = toolbox.tools().firstWhere(
            (t) => t.name == 'prepare_generation_queue_execution',
          );
          final start = toolbox.tools().firstWhere(
            (t) => t.name == 'start_generation_queue',
          );
          final prepResult = await prepare.execute('p1', {'action': 'start'});
          final prepJson =
              jsonDecode(
                    prepResult.content
                        .whereType<ToolResultTextContent>()
                        .single
                        .text,
                  )
                  as Map<String, dynamic>;
          expect(prepJson['ok'], isTrue);
          expect(prepJson['estimated_anlas'], greaterThan(0));

          final startToolResult = await start.execute('s1', {
            'queue_preparation_id': prepJson['queue_preparation_id'],
            'confirmed': true,
          });
          final startJson =
              jsonDecode(
                    startToolResult.content
                        .whereType<ToolResultTextContent>()
                        .single
                        .text,
                  )
                  as Map<String, dynamic>;
          expect(startJson['ok'], isTrue);
          await agentGeneration.waitForStart(0);
          expect(
            agentGeneration.startedPrompts,
            ['agent-first'],
            reason:
                'Agent queue start must dispatch cleanly under Opus cached + unverified refresh',
          );

          // Real live billing drift before task 2 must pause queue.
          agentSubscription.updateSubscription(_paidSubscription);
          agentGeneration.complete(0);
          agentGeneration.settle(0);
          await waitForExecutionStatus(
            agentContainer,
            QueueExecutionStatus.paused,
          );
          expect(agentGeneration.startedPrompts, ['agent-first']);
          expect(
            agentContainer.read(queueExecutionNotifierProvider).isPaused,
            isTrue,
          );
        } finally {
          agentSubKeepAlive.close();
          agentContainer.dispose();
        }
      },
    );
  });
}

class _EnabledComfyUISettings extends ComfyUISettings {
  @override
  ComfyUISettingsState build() => const ComfyUISettingsState(enabled: true);
}

class _PausedInFlightQueueExecution extends QueueExecutionNotifier {
  _PausedInFlightQueueExecution(this._taskId);
  final String _taskId;
  int resumeCalls = 0;

  @override
  QueueExecutionState build() => QueueExecutionState(
    status: QueueExecutionStatus.paused,
    currentTaskId: _taskId,
    totalTasksInSession: 1,
  );

  @override
  Future<void> resume() async {
    resumeCalls++;
  }
}
