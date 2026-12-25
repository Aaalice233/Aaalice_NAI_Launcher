import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart'
    show Center, MaterialApp, Scaffold, Scrollable, ValueKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/harness/session/session_jsonl.dart';
import 'package:nai_launcher/core/agent/agent_types.dart' show ThinkingLevel;
import 'package:nai_launcher/core/agent/harness/harness_types.dart';
import 'package:nai_launcher/core/agent/harness/llm_helpers.dart';
import 'package:nai_launcher/core/agent/harness/session/session.dart';
import 'package:nai_launcher/core/agent/llm_types.dart';
import 'package:nai_launcher/core/agent/resources/agent_chat_resource_reference.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/services/android_foreground_task_service.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/data/models/agent/agent_settings.dart';
import 'package:nai_launcher/data/models/prompt_assistant/assistant_execution_settings.dart';
import 'package:nai_launcher/data/models/interaction/user_question.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import '../../../fixtures/user_questions.dart';
import 'package:nai_launcher/presentation/agent_chat/models/agent_chat_compaction_outcome.dart';
import 'package:nai_launcher/presentation/agent_chat/providers/agent_chat_notifier.dart';
import 'package:nai_launcher/presentation/agent_chat/widgets/agent_chat_model_picker.dart';
import 'package:nai_launcher/presentation/agent_settings/providers/agent_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/fixed_tags_provider.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/agent_protocol.dart';
import 'package:nai_launcher/data/models/prompt_assistant/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/providers/prompt_assistant_config_provider.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/agent_wire_helpers.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/reasoning_rejection.dart';

const _testSkill = HarnessSkill(
  name: 'test-skill',
  description: 'A skill used by the slash command tests',
  content: 'SKILL BODY',
  filePath: '/skills/test-skill/SKILL.md',
);

const _fastRetry = RetryPolicy(enabled: true, maxRetries: 3, baseDelayMs: 1);

const _droppedStream = AgentWireError(
  'LLM request failed: network error: provider=DeepSeek: HttpException: '
  'Connection closed while receiving data',
);

const _rejectedReasoning = AgentWireError(
  'HTTP 400: Unsupported reasoning_effort. Please retry your request.',
  rejectedReasoningField: 'reasoning_effort',
);

const _mixedCaseSkill = HarnessSkill(
  name: 'Mixed-Case',
  description: 'A skill whose directory name carries capitals',
  content: 'MIXED BODY',
  filePath: '/skills/Mixed-Case/SKILL.md',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('session controls lock while running, compacting or transitioning', () {
    expect(canManageAgentChatSessions(const AgentChatState()), isTrue);
    expect(
      canManageAgentChatSessions(
        const AgentChatState(status: AgentChatRunStatus.running),
      ),
      isFalse,
    );
    expect(
      canManageAgentChatSessions(
        const AgentChatState(sessionTransitioning: true),
      ),
      isFalse,
    );
    expect(
      canManageAgentChatSessions(const AgentChatState(compacting: true)),
      isFalse,
    );
  });

  test('session usage includes responses and compaction calls', () {
    final usage = calculateAgentChatSessionUsage([
      MessageEntry(
        id: 'message',
        message: _assistant(const Usage(input: 10, output: 4, totalTokens: 14)),
      ),
      CompactionEntry(
        id: 'compaction',
        summary: 'summary',
        retainedTail: const [],
        tokensBefore: 100,
        usage: const Usage(input: 8, output: 2, totalTokens: 10),
      ),
      BranchSummaryEntry(
        id: 'branch-summary',
        fromId: 'message',
        summary: 'summary',
        usage: const Usage(input: 3, output: 1, totalTokens: 4),
      ),
    ]);

    expect(usage.input, 21);
    expect(usage.output, 7);
    expect(usage.totalTokens, 28);
  });

  test('old notifier import still exposes AgentApiClient', () {
    AgentApiClient? client;
    expect(client, isNull);
  });

  test('draft APIs remain safe during async initialization', () async {
    final root = await Directory.systemTemp.createTemp(
      'agent_chat_initializing_draft_',
    );
    addTearDown(() => root.delete(recursive: true));
    final provider = NotifierProvider<AgentChatNotifier, AgentChatState>(() {
      return AgentChatNotifier(
        supportDir: root,
        workspaceDir: root,
        presetSkills: const [],
      );
    });
    final container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(_MemoryLocalStorage()),
        agentSettingsProvider.overrideWith(
          () => AgentSettingsNotifier(
            supportDirectory: root,
            workspaceDirectory: root,
            environment: const {},
          ),
        ),
        secureStorageServiceProvider.overrideWithValue(_MemorySecureStorage()),
      ],
    );
    addTearDown(container.dispose);

    final notifier = container.read(provider.notifier);
    expect(() => notifier.setComposerText('draft'), returnsNormally);
    expect(container.read(provider).composerText, 'draft');
    await expectLater(notifier.removePendingResource(0), completes);
    await expectLater(notifier.clearPendingResources(), completes);
    await expectLater(notifier.refreshPendingResourceAvailability(), completes);
    expect(await notifier.validatePendingResourcesForSend(), isTrue);
    await expectLater(notifier.clearComposerText(), completes);
    expect(container.read(provider).composerText, isEmpty);

    await _waitForInitialized(container, provider);
  });

  test('loads workspace skills and ignores the legacy app directory', () async {
    final root = await Directory.systemTemp.createTemp(
      'agent_chat_skill_sources_',
    );
    addTearDown(() => root.delete(recursive: true));
    final supportDir = Directory(
      '${root.path}${Platform.pathSeparator}support',
    );
    final workspaceDir = Directory(
      '${root.path}${Platform.pathSeparator}workspace',
    );
    final workspaceSkillDir = Directory(
      '${workspaceDir.path}${Platform.pathSeparator}.pi'
      '${Platform.pathSeparator}skills${Platform.pathSeparator}workspace-only',
    );
    final legacyAppSkillDir = Directory(
      '${supportDir.path}${Platform.pathSeparator}agent'
      '${Platform.pathSeparator}skills${Platform.pathSeparator}app-only',
    );
    final piUserSkillDir = Directory(
      '${supportDir.path}${Platform.pathSeparator}pi-user'
      '${Platform.pathSeparator}skills${Platform.pathSeparator}user-only',
    );
    await workspaceSkillDir.create(recursive: true);
    await legacyAppSkillDir.create(recursive: true);
    await piUserSkillDir.create(recursive: true);
    await File(
      '${workspaceSkillDir.path}${Platform.pathSeparator}SKILL.md',
    ).writeAsString('''---
name: workspace-only
description: Loaded from the image workspace.
---
Workspace instructions.
''');
    await File(
      '${legacyAppSkillDir.path}${Platform.pathSeparator}SKILL.md',
    ).writeAsString('''---
name: app-only
description: Must not load from the legacy app directory.
---
Legacy instructions.
''');
    await File(
      '${piUserSkillDir.path}${Platform.pathSeparator}SKILL.md',
    ).writeAsString('''---
name: user-only
description: Available globally but disabled by default.
---
User instructions.
''');

    final storage = _MemoryLocalStorage();
    final provider = NotifierProvider<AgentChatNotifier, AgentChatState>(() {
      return AgentChatNotifier(
        supportDir: supportDir,
        workspaceDir: workspaceDir,
        skillEnvironment: const {},
      );
    });
    final container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(storage),
        agentSettingsProvider.overrideWith(
          () => AgentSettingsNotifier(
            supportDirectory: supportDir,
            workspaceDirectory: workspaceDir,
            environment: const {},
          ),
        ),
        secureStorageServiceProvider.overrideWithValue(_MemorySecureStorage()),
      ],
    );
    addTearDown(container.dispose);
    container.read(provider);
    await _waitForInitialized(container, provider);

    final names = container.read(provider).skills.map((skill) => skill.name);
    expect(names, contains('workspace-only'));
    expect(names, isNot(contains('user-only')));
    expect(names, isNot(contains('app-only')));

    await container
        .read(agentSettingsProvider.notifier)
        .setSkillEnabled('user-only', true);
    await _waitForSkill(container, provider, 'user-only');
    expect(
      container.read(provider).skills.map((skill) => skill.name),
      contains('user-only'),
    );
  });

  test(
    'replaces injected Skills when the current image project changes',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'agent_chat_project_switch_',
      );
      addTearDown(() => root.delete(recursive: true));
      final supportDir = Directory('${root.path}/support');
      final projectA = Directory('${root.path}/project-a');
      final projectB = Directory('${root.path}/project-b');
      await _writeProjectSkill(projectA, 'project-a-skill');
      await _writeProjectSkill(projectB, 'project-b-skill');
      var currentProject = projectA;
      final storage = _MemoryLocalStorage();
      final provider = NotifierProvider<AgentChatNotifier, AgentChatState>(() {
        return AgentChatNotifier(
          supportDir: supportDir,
          skillEnvironment: const {},
          imageProjectDirectoryResolver: () => Future.value(currentProject),
        );
      });
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          agentSettingsProvider.overrideWith(
            () => AgentSettingsNotifier(
              supportDirectory: supportDir,
              environment: const {},
              workspaceDirectoryResolver: () => Future.value(currentProject),
            ),
          ),
          secureStorageServiceProvider.overrideWithValue(
            _MemorySecureStorage(),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(provider);
      await _waitForInitialized(container, provider);
      await _waitForSkill(container, provider, 'project-a-skill');

      currentProject = projectB;
      await container
          .read(agentSettingsProvider.notifier)
          .handleImageProjectChanged();
      await _waitForSkill(container, provider, 'project-b-skill');

      final names = container.read(provider).skills.map((skill) => skill.name);
      expect(names, contains('project-b-skill'));
      expect(names, isNot(contains('project-a-skill')));
    },
  );

  group('AgentChatNotifier sessions', () {
    late Directory tempDir;
    late _MemoryLocalStorage storage;
    late ProviderContainer container;
    final provider = agentChatNotifierProvider;
    late JsonlSessionRepo sessionRepo;
    late List<AgentChatRequest> requests;
    late AgentWireCompletion wireCompletion;
    late List<String> foregroundCalls;
    const foregroundChannel = MethodChannel('test/agent-foreground');

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'agent_chat_notifier_test_',
      );
      storage = _MemoryLocalStorage();
      sessionRepo = JsonlSessionRepo(tempDir);
      requests = [];
      foregroundCalls = [];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(foregroundChannel, (call) async {
            foregroundCalls.add(call.method);
            return null;
          });
      wireCompletion = (request) {
        requests.add(request);
        return Stream<AgentWireEvent>.fromIterable(const [
          AgentWireTextDelta('done'),
          AgentWireFinish(stopReason: StopReason.stop),
        ]);
      };
      container = ProviderContainer(
        overrides: [
          provider.overrideWith(
            () => AgentChatNotifier(
              supportDir: tempDir,
              workspaceDir: tempDir,
              presetSkills: const [_testSkill, _mixedCaseSkill],
              sessionRepo: sessionRepo,
              completeRequest: (request) => wireCompletion(request),
              retryPolicy: _fastRetry,
            ),
          ),
          androidForegroundTaskServiceProvider.overrideWithValue(
            AndroidForegroundTaskService(
              supported: true,
              channel: foregroundChannel,
              requestNotificationPermission: () async {},
            ),
          ),
          localStorageServiceProvider.overrideWithValue(storage),
          agentSettingsProvider.overrideWith(
            () => AgentSettingsNotifier(
              supportDirectory: tempDir,
              workspaceDirectory: tempDir,
              environment: const {},
            ),
          ),
          secureStorageServiceProvider.overrideWithValue(
            _MemorySecureStorage(),
          ),
        ],
      );
      container.read(provider);
      await _waitForInitialized(container, provider);
    });

    tearDown(() async {
      container.dispose();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(foregroundChannel, null);
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    for (final resolution in ['submit', 'abort', 'dispose']) {
      test(
        'registered question tool settles correctly on $resolution',
        () async {
          final config = container.read(promptAssistantConfigProvider.notifier);
          await config.upsertProvider(ProviderPreset.deepseek.createConfig());
          await config.upsertModel(
            const ModelConfig(
              providerId: 'deepseek',
              name: 'deepseek-chat',
              displayName: 'DeepSeek Chat',
              forTask: AssistantTaskType.chat,
            ),
          );
          await container
              .read(agentSettingsProvider.notifier)
              .setModelReference(
                const AgentModelReference(
                  providerId: 'deepseek',
                  model: 'deepseek-chat',
                ),
              );
          var calls = 0;
          wireCompletion = (request) async* {
            requests.add(request);
            calls++;
            if (calls == 1) {
              yield AgentWireToolCallDone(
                id: 'ask-directions',
                name: 'ask_user_question',
                arguments: {
                  'questions': [questionJson('appearance')],
                },
              );
              yield const AgentWireFinish(stopReason: StopReason.toolUse);
            } else {
              yield const AgentWireTextDelta('采用经典造型');
              yield const AgentWireFinish(stopReason: StopReason.stop);
            }
          };
          final questionReady = Completer<void>();
          final subscription = container.listen(provider, (_, next) {
            if (next.questionRequest != null && !questionReady.isCompleted) {
              questionReady.complete();
            }
          });
          addTearDown(subscription.close);
          final notifier = container.read(provider.notifier);
          final run = notifier.send('帮我选择角色造型');
          await questionReady.future.timeout(const Duration(seconds: 5));
          expect(calls, 1);
          expect(container.read(provider).approvalRequest, isNull);
          if (resolution == 'abort') {
            await notifier.abort();
            await run;
            expect(calls, 1);
            expect(container.read(provider).questionRequest, isNull);
            return;
          }
          if (resolution == 'dispose') {
            subscription.close();
            container.invalidate(provider);
            await run;
            expect(calls, 1);
            return;
          }

          expect(
            notifier.resolveUserQuestions('stale', [
              const UserQuestionAnswer.option('classic'),
            ]),
            isFalse,
          );
          expect(
            notifier.resolveUserQuestions('ask-directions', [
              const UserQuestionAnswer.option('classic'),
            ]),
            isTrue,
          );
          await run;
          expect(calls, 2);
          expect(container.read(provider).questionRequest, isNull);
          expect(container.read(provider).status, AgentChatRunStatus.idle);
        },
      );
    }

    for (final outcome in ['success', 'error', 'cancelled', 'start_failure']) {
      test(
        'Agent holds foreground execution until response settles: $outcome',
        () async {
          final config = container.read(promptAssistantConfigProvider.notifier);
          await config.upsertProvider(ProviderPreset.deepseek.createConfig());
          await config.upsertModel(
            const ModelConfig(
              providerId: 'deepseek',
              name: 'deepseek-chat',
              displayName: 'DeepSeek Chat',
              forTask: AssistantTaskType.chat,
            ),
          );
          await container
              .read(agentSettingsProvider.notifier)
              .setModelReference(
                const AgentModelReference(
                  providerId: 'deepseek',
                  model: 'deepseek-chat',
                ),
              );
          if (outcome == 'start_failure') {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(foregroundChannel, (call) async {
                  foregroundCalls.add(call.method);
                  throw PlatformException(code: 'foreground_start_failed');
                });
            await container.read(provider.notifier).send('start task');
            expect(foregroundCalls, ['start']);
            expect(requests, isEmpty);
            expect(
              container.read(provider).error,
              contains('foreground_start_failed'),
            );
            expect(container.read(provider).status, AgentChatRunStatus.idle);
            return;
          }
          final entered = Completer<void>();
          final response = Completer<void>();
          wireCompletion = (request) async* {
            expect(foregroundCalls, ['start']);
            entered.complete();
            await response.future;
            if (outcome == 'error') throw StateError('test network failure');
            yield const AgentWireTextDelta('background response');
            yield const AgentWireFinish(stopReason: StopReason.stop);
          };
          final send = container
              .read(provider.notifier)
              .send('continue in background');
          await entered.future;
          expect(foregroundCalls, ['start']);
          final cancellation = outcome == 'cancelled'
              ? container.read(provider.notifier).abort()
              : null;
          response.complete();
          await cancellation;
          await send;
          expect(foregroundCalls, ['start', 'stop']);
          final messages = container
              .read(provider)
              .messages
              .whereType<AssistantMessage>();
          if (outcome == 'error') {
            expect(
              container.read(provider).error,
              contains('test network failure'),
            );
          } else if (outcome == 'success') {
            expect(
              messages.last.content
                  .whereType<AssistantTextContent>()
                  .single
                  .text,
              'background response',
            );
          }
          expect(container.read(provider).status, AgentChatRunStatus.idle);
        },
      );
    }

    test('配置新增服务商后立即刷新聊天路由', () async {
      final configNotifier = container.read(
        promptAssistantConfigProvider.notifier,
      );
      for (final item in [
        ...container.read(promptAssistantConfigProvider).providers,
      ]) {
        await configNotifier.upsertProvider(item.copyWith(enabled: false));
      }
      expect(container.read(provider).routeReady, isFalse);

      await configNotifier.upsertProvider(
        ProviderPreset.deepseek.createConfig(),
      );
      await configNotifier.upsertModel(
        const ModelConfig(
          providerId: 'deepseek',
          name: 'deepseek-chat',
          displayName: 'DeepSeek Chat',
          forTask: AssistantTaskType.chat,
        ),
      );
      await container
          .read(agentSettingsProvider.notifier)
          .setModelReference(
            const AgentModelReference(
              providerId: 'deepseek',
              model: 'deepseek-chat',
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final state = container.read(provider);
      expect(state.routeReady, isTrue);
      expect(state.routeLabel, contains('DeepSeek'));
    });

    test(
      'resolves the selected Pi reasoning contract before dispatch',
      () async {
        final configNotifier = container.read(
          promptAssistantConfigProvider.notifier,
        );
        await configNotifier.upsertProvider(
          ProviderPreset.deepseek.createConfig(),
        );
        await configNotifier.upsertModel(
          const ModelConfig(
            providerId: 'deepseek',
            name: 'deepseek-v4-pro',
            displayName: 'DeepSeek V4 Pro',
            forTask: AssistantTaskType.chat,
          ),
        );
        await container
            .read(agentSettingsProvider.notifier)
            .setModelReference(
              const AgentModelReference(
                providerId: 'deepseek',
                model: 'deepseek-v4-pro',
              ),
            );
        await Future<void>.delayed(const Duration(milliseconds: 10));

        final notifier = container.read(provider.notifier);
        await notifier.setThinkingLevel(ThinkingLevel.high);
        await notifier.send('reason');

        expect(requests, hasLength(1));
        expect(requests.single.reasoning, 'high');
        expect(
          requests.single.reasoningRequest?.api,
          AgentReasoningApi.deepSeek,
        );
        expect(requests.single.reasoningRequest?.enabled, isTrue);
        expect(requests.single.reasoningRequest?.effort, 'high');
        expect(requests.single.maxOutputTokens, 384000);
        expect(requests.single.modelMaxOutputTokens, 384000);
        expect(
          requests.single.reasoningRequest?.preserveReasoningContent,
          isTrue,
        );
      },
    );

    test(
      'custom reasoning follows a session choice on its exact provider and model',
      () async {
        final config = container.read(promptAssistantConfigProvider.notifier);
        const id = 'gemini-carbon';
        for (final name in ['first', 'second']) {
          await config.upsertProvider(
            ProviderPreset.openaiCompatibleChat.createConfig(id: name),
          );
          await config.addProviderModels(name, [
            id,
          ], source: ModelSource.manual);
        }
        final chat = container.read(provider.notifier);
        await chat.selectChatModel('first', id);
        final original = container.read(provider).activeSessionId;
        expect(container.read(provider).availableThinkingLevels, [
          null,
          ThinkingLevel.low,
          ThinkingLevel.medium,
          ThinkingLevel.high,
        ]);
        await chat.send('default');
        await chat.setThinkingLevel(ThinkingLevel.high);
        await chat.send('selected');
        await chat.selectChatModel('second', id);
        expect(container.read(provider).thinkingLevel, isNull);
        await chat.send('other provider');
        await chat.setThinkingLevel(ThinkingLevel.low);
        await chat.send('other choice');
        await chat.newSession();
        await chat.switchSession(original);
        await chat.send('restored on other provider');
        await chat.selectChatModel('first', id);
        await chat.send('restored on first provider');
        await chat.setThinkingLevel(null);
        await chat.send('back to default');
        expect(requests.map((request) => request.reasoningRequest?.effort), [
          null,
          'high',
          null,
          'low',
          'low',
          'high',
          null,
        ]);
      },
    );

    group('configured chat menu', () {
      setUp(() async {
        const id = 'gemini-carbon';
        final config = container.read(promptAssistantConfigProvider.notifier);
        await config.upsertProvider(
          ProviderPreset.openaiCompatibleChat.createConfig(id: 'relay'),
        );
        await config.addProviderModels('relay', [
          id,
        ], source: ModelSource.manual);
        final chat = container.read(provider.notifier);
        await chat.selectChatModel('relay', id);
      });

      test('resetting the format allows the same chat effort again', () async {
        final chat = container.read(provider.notifier);
        final config = container.read(promptAssistantConfigProvider.notifier);
        await chat.setThinkingLevel(ThinkingLevel.high);
        await config.setModelReasoningFormat('relay', 'gemini-carbon', null);
        expect(container.read(provider).thinkingLevel, isNull);
        await chat.setThinkingLevel(ThinkingLevel.high);
        expect(container.read(provider).thinkingLevel, ThinkingLevel.high);
        await chat.send('reselected');
        expect(requests.single.reasoningRequest?.effort, 'high');
      });

      test(
        'a legacy custom selection belongs to its original declaration',
        () async {
          const model = 'gemini-carbon';
          final current = container.read(promptAssistantConfigProvider);
          final legacyConfig = current.copyWith(
            providers: [
              for (final p in current.providers)
                if (p.id == 'relay')
                  p.copyWith(
                    modelReasoningFormats: {
                      model: ModelReasoningFormat.chatEffort,
                    },
                  )
                else
                  p,
            ],
          );
          await storage.setSetting(
            StorageKeys.promptAssistantConfigJson,
            legacyConfig.encode(),
          );
          container.invalidate(promptAssistantConfigProvider);
          final config = container.read(promptAssistantConfigProvider.notifier);
          final legacy = await sessionRepo.create(
            const SessionCreateOptions(id: 'legacy-custom'),
          );
          await legacy.appendEntry(
            ModelChangeEntry(
              id: legacy.idGenerator(),
              provider: 'relay',
              modelId: model,
            ),
            'main',
          );
          await legacy.appendEntry(
            ThinkingLevelEntry(id: legacy.idGenerator(), thinkingLevel: 'high'),
            'main',
          );
          final chat = container.read(provider.notifier);
          await chat.switchSession('legacy-custom');
          expect(container.read(provider).thinkingLevel, ThinkingLevel.high);
          await config.setModelReasoningFormat('relay', model, null);
          await config.setTaskThinkingLevel(
            AssistantTaskType.translate,
            'relay',
            model,
            AssistantThinkingLevel.low,
          );
          expect(container.read(provider).thinkingLevel, isNull);
          await chat.setThinkingLevel(ThinkingLevel.high);
          await chat.send('selected again');
          expect(requests.single.reasoningRequest?.effort, 'high');
        },
      );

      test(
        'a task declaration cannot restore chat effort from session history',
        () async {
          final chat = container.read(provider.notifier);
          final config = container.read(promptAssistantConfigProvider.notifier);
          const model = 'gemini-carbon';
          await chat.setThinkingLevel(ThinkingLevel.high);
          await chat.send('old selection');
          final original = container.read(provider).activeSessionId;
          await chat.newSession();
          await config.setModelReasoningFormat('relay', model, null);
          await config.setTaskThinkingLevel(
            AssistantTaskType.translate,
            'relay',
            model,
            AssistantThinkingLevel.low,
          );
          expect(container.read(provider).thinkingLevel, isNull);
          await chat.switchSession(original);
          expect(container.read(provider).thinkingLevel, isNull);
          await chat.retryLastMessage();
          expect(requests.last.reasoningRequest?.effort, isNull);
          expect((await chat.rewindLastUserMessage())?.text, 'old selection');
          await config.addProviderModels('relay', [
            'another-model',
          ], source: ModelSource.manual);
          await chat.selectChatModel('relay', 'another-model');
          await chat.selectChatModel('relay', model);
          expect(container.read(provider).thinkingLevel, isNull);
          await chat.send('still default');
          await chat.newSession();
          expect(container.read(provider).thinkingLevel, isNull);
          expect(requests.map((r) => r.reasoningRequest?.effort), [
            'high',
            null,
            null,
          ]);
        },
      );

      test(
        'first send waits for the selected effort while provider storage is paused',
        () async {
          final chat = container.read(provider.notifier);
          final writing = Completer<void>();
          final release = Completer<void>();
          storage.beforeConfigWrite = () {
            writing.complete();
            return release.future;
          };
          final selected = chat.setThinkingLevel(ThinkingLevel.high);
          await writing.future;
          final sent = chat.send('hello');
          await Future<void>.delayed(Duration.zero);
          final statusWhileBlocked = container.read(provider).status;
          release.complete();
          await Future.wait([selected, sent]);
          expect(statusWhileBlocked, AgentChatRunStatus.idle);
          expect(container.read(provider).thinkingLevel, ThinkingLevel.high);
          expect(requests.single.model, 'gemini-carbon');
          expect(requests.single.reasoningRequest?.effort, 'high');
        },
      );

      testWidgets(
        'selecting a level in the combined menu reaches the next request',
        (tester) async {
          final chat = container.read(provider.notifier);
          final state = container.read(provider);
          late Future<void> dispatch;
          await tester.pumpWidget(
            MaterialApp(
              builder: (_, child) => UncontrolledProviderScope(
                container: container,
                child: child!,
              ),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                body: Center(
                  child: AgentChatConfigurationControl(
                    config: container.read(promptAssistantConfigProvider),
                    agentSettings: container.read(agentSettingsProvider),
                    routeLabel: state.routeLabel,
                    routeError: state.routeError,
                    enabled: true,
                    thinkingLevel: state.thinkingLevel,
                    availableThinkingLevels: state.availableThinkingLevels,
                    onModelSelected: chat.selectChatModel,
                    onThinkingSelected: (level) =>
                        dispatch = tester.runAsync(() async {
                          await chat.setThinkingLevel(level);
                          await chat.send('hello');
                        }),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(
            find.byKey(const ValueKey('agent-chat-model-selector')),
          );
          await tester.pumpAndSettle();
          final high = find.byKey(
            const ValueKey('agent-chat-thinking-option-high'),
          );
          await tester.scrollUntilVisible(
            high,
            100,
            scrollable: find
                .descendant(
                  of: find.byKey(
                    const ValueKey('agent-chat-configuration-options'),
                  ),
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          await Scrollable.ensureVisible(tester.element(high), alignment: 0.5);
          expect(high.hitTestable(), findsOneWidget);
          await tester.tap(high);
          await tester.pump();
          await dispatch;
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(container.read(provider).thinkingLevel, ThinkingLevel.high);
          expect(requests.single.model, 'gemini-carbon');
          expect(requests.single.reasoningRequest?.effort, 'high');
        },
      );

      test(
        'retry after a reasoning error preserves model default on the new branch',
        () async {
          final chat = container.read(provider.notifier);
          wireCompletion = (request) {
            requests.add(request);
            return Stream.fromIterable(
              requests.length == 1
                  ? const [_rejectedReasoning, _droppedStream]
                  : const [
                      AgentWireTextDelta('ok'),
                      AgentWireFinish(stopReason: StopReason.stop),
                    ],
            );
          };
          await chat.setThinkingLevel(ThinkingLevel.high);
          await chat.send('same prompt');
          expect(
            container.read(provider).error,
            contains('Unsupported reasoning_effort'),
          );
          await chat.setThinkingLevel(null);
          final config = container.read(promptAssistantConfigProvider.notifier);
          final relay = container
              .read(promptAssistantConfigProvider)
              .providers
              .firstWhere((p) => p.id == 'relay');
          await config.upsertProvider(relay.copyWith(enabled: false));
          await chat.retryLastMessage();
          expect(requests, hasLength(1));
          expect(
            container
                .read(provider)
                .messages
                .whereType<UserMessage>()
                .last
                .text,
            'same prompt',
          );
          await config.upsertProvider(relay);
          await chat.retryLastMessage();
          final original = container.read(provider).activeSessionId;
          await chat.newSession();
          await chat.switchSession(original);
          await chat.send('follow up');
          expect(requests.map((r) => r.reasoningRequest?.effort), [
            'high',
            null,
            null,
          ]);
          expect(
            requests[1].messages.whereType<UserMessage>().last.text,
            'same prompt',
          );
          expect(container.read(provider).thinkingLevel, isNull);
        },
      );
    });

    test(
      'legacy thinking entries belong only to the provider and model that replied',
      () async {
        final config = container.read(promptAssistantConfigProvider.notifier);
        const model = 'gpt-5.2';
        for (final id in ['relay-a', 'relay-b']) {
          await config.upsertProvider(
            ProviderPreset.openaiCompatibleResponses.createConfig(id: id),
          );
          await config.addProviderModels(id, [
            model,
          ], source: ModelSource.manual);
        }
        final legacy = await sessionRepo.create(
          const SessionCreateOptions(id: 'legacy-reasoning'),
        );
        await legacy.appendEntry(
          ThinkingLevelEntry(id: legacy.idGenerator(), thinkingLevel: 'high'),
          'main',
        );
        await legacy.appendMessage(UserMessage.text('old question'));
        await legacy.appendMessage(
          AssistantMessage(
            content: const [AssistantTextContent('old answer')],
            stopReason: StopReason.stop,
            provider: 'relay-a',
            model: model,
          ),
        );
        final chat = container.read(provider.notifier);
        await chat.selectChatModel('relay-a', model);
        await chat.switchSession('legacy-reasoning');
        await chat.send('restored');
        await chat.selectChatModel('relay-b', model);
        await chat.send('other provider');
        await chat.selectChatModel('relay-a', model);
        await chat.send('back');
        expect(
          requests.map((r) => (r.provider.id, r.reasoningRequest?.effort)),
          [('relay-a', 'high'), ('relay-b', null), ('relay-a', 'high')],
        );
      },
    );

    test(
      'the current model gets the final legacy thinking level without a reply',
      () async {
        final config = container.read(promptAssistantConfigProvider.notifier);
        final relay = ProviderPreset.openaiCompatibleResponses.createConfig();
        const firstModel = 'gpt-5.1';
        const currentModel = 'gpt-5.2';
        await config.upsertProvider(relay);
        await config.addProviderModels(relay.id, [
          firstModel,
          currentModel,
        ], source: ModelSource.manual);
        final legacy = await sessionRepo.create(
          const SessionCreateOptions(id: 'legacy-pending-thinking'),
        );
        await legacy.appendMessage(UserMessage.text('old question'));
        await legacy.appendMessage(
          AssistantMessage(
            content: const [AssistantTextContent('old answer')],
            stopReason: StopReason.stop,
            provider: relay.id,
            model: firstModel,
          ),
        );
        await legacy.appendEntry(
          ThinkingLevelEntry(id: legacy.idGenerator(), thinkingLevel: 'high'),
          'main',
        );

        final chat = container.read(provider.notifier);
        await chat.selectChatModel(relay.id, currentModel);
        await chat.switchSession('legacy-pending-thinking');
        expect(container.read(provider).thinkingLevel, ThinkingLevel.high);
        await chat.selectChatModel(relay.id, firstModel);
        expect(container.read(provider).thinkingLevel, isNull);
      },
    );

    test(
      'known Responses model persists explicit off separately from model default',
      () async {
        final config = container.read(promptAssistantConfigProvider.notifier);
        const model = 'gpt-5.2';
        await config.upsertProvider(
          ProviderPreset.openaiCompatibleResponses.createConfig(id: 'relay'),
        );
        await config.addProviderModels('relay', [
          model,
        ], source: ModelSource.manual);
        final chat = container.read(provider.notifier);
        await chat.selectChatModel('relay', model);
        expect(
          container.read(provider).availableThinkingLevels,
          containsAll([null, ThinkingLevel.off]),
        );
        await chat.setThinkingLevel(ThinkingLevel.off);
        final original = container.read(provider).activeSessionId;
        await chat.newSession();
        await chat.switchSession(original);
        expect(container.read(provider).thinkingLevel, ThinkingLevel.off);
        await chat.send('explicit off');
        await chat.setThinkingLevel(null);
        await chat.send('default');
        expect(requests.first.reasoningRequest?.enabled, isFalse);
        expect(requests.last.reasoningRequest!.enabled, isNull);
        expect(requests.last.reasoningRequest!.effort, isNull);
      },
    );

    test(
      'model default retains the DeepSeek replay protocol in chat requests',
      () async {
        final config = container.read(promptAssistantConfigProvider.notifier);
        final relay = ProviderPreset.deepseek.createConfig();
        const model = 'deepseek-reasoner';
        await config.upsertProvider(relay);
        await config.addProviderModels(relay.id, [
          model,
        ], source: ModelSource.manual);
        final chat = container.read(provider.notifier);
        await chat.selectChatModel(relay.id, model);
        await chat.send('model default');
        final request = requests.single;
        expect(request.reasoning, isNull);
        expect(request.reasoningRequest!.enabled, isNull);
        expect(request.reasoningRequest!.preserveReasoningContent, isTrue);
      },
    );

    test('temporary route loss preserves the session thinking level', () async {
      final configNotifier = container.read(
        promptAssistantConfigProvider.notifier,
      );
      await configNotifier.upsertProvider(
        ProviderPreset.deepseek.createConfig(),
      );
      await configNotifier.upsertModel(
        const ModelConfig(
          providerId: 'deepseek',
          name: 'deepseek-v4-pro',
          displayName: 'DeepSeek V4 Pro',
          forTask: AssistantTaskType.chat,
        ),
      );
      await container
          .read(agentSettingsProvider.notifier)
          .setModelReference(
            const AgentModelReference(
              providerId: 'deepseek',
              model: 'deepseek-v4-pro',
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final notifier = container.read(provider.notifier);
      await notifier.setThinkingLevel(ThinkingLevel.high);
      final deepSeek = container
          .read(promptAssistantConfigProvider)
          .providers
          .firstWhere((item) => item.id == 'deepseek');

      await configNotifier.upsertProvider(deepSeek.copyWith(enabled: false));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(provider).routeReady, isFalse);
      expect(container.read(provider).thinkingLevel, ThinkingLevel.high);

      await configNotifier.upsertProvider(deepSeek.copyWith(enabled: true));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(container.read(provider).routeReady, isTrue);
      expect(container.read(provider).thinkingLevel, ThinkingLevel.high);

      await notifier.send('still reason');
      expect(requests.single.reasoning, 'high');
    });

    test(
      'switching models refreshes supported thinking levels and corrects state',
      () async {
        final configNotifier = container.read(
          promptAssistantConfigProvider.notifier,
        );
        await configNotifier.upsertProvider(
          ProviderPreset.deepseek.createConfig(),
        );
        await configNotifier.upsertModel(
          const ModelConfig(
            providerId: 'deepseek',
            name: 'deepseek-v4-pro',
            displayName: 'DeepSeek V4 Pro',
            forTask: AssistantTaskType.chat,
          ),
        );
        await configNotifier.upsertProvider(
          ProviderPreset.gemini.createConfig(),
        );
        await configNotifier.upsertModel(
          const ModelConfig(
            providerId: 'gemini',
            name: 'gemini-1.5-pro',
            displayName: 'Gemini 1.5 Pro',
            forTask: AssistantTaskType.chat,
          ),
        );
        await container
            .read(agentSettingsProvider.notifier)
            .setModelReference(
              const AgentModelReference(
                providerId: 'deepseek',
                model: 'deepseek-v4-pro',
              ),
            );
        await Future<void>.delayed(const Duration(milliseconds: 10));

        final notifier = container.read(provider.notifier);
        await notifier.setThinkingLevel(ThinkingLevel.high);
        expect(container.read(provider).thinkingLevel, ThinkingLevel.high);

        await notifier.selectChatModel('gemini', 'gemini-1.5-pro');

        final state = container.read(provider);
        expect(state.routeReady, isTrue);
        expect(state.availableThinkingLevels, [null]);
        expect(state.thinkingLevel, isNull);
        expect(
          container.read(agentSettingsProvider).settings.chat.modelReference,
          const AgentModelReference(
            providerId: 'gemini',
            model: 'gemini-1.5-pro',
          ),
        );
      },
    );

    test(
      'new sessions inherit and persist the current thinking level',
      () async {
        final configNotifier = container.read(
          promptAssistantConfigProvider.notifier,
        );
        await configNotifier.upsertProvider(
          ProviderPreset.deepseek.createConfig(),
        );
        await configNotifier.upsertModel(
          const ModelConfig(
            providerId: 'deepseek',
            name: 'deepseek-v4-pro',
            displayName: 'DeepSeek V4 Pro',
            forTask: AssistantTaskType.chat,
          ),
        );
        await container
            .read(agentSettingsProvider.notifier)
            .setModelReference(
              const AgentModelReference(
                providerId: 'deepseek',
                model: 'deepseek-v4-pro',
              ),
            );
        await Future<void>.delayed(const Duration(milliseconds: 10));

        final notifier = container.read(provider.notifier);
        await notifier.setThinkingLevel(ThinkingLevel.high);
        final previousSessionId = container.read(provider).activeSessionId;

        await notifier.newSession();

        final nextState = container.read(provider);
        expect(nextState.activeSessionId, isNot(previousSessionId));
        expect(nextState.thinkingLevel, ThinkingLevel.high);
        final metadata = (await sessionRepo.list()).firstWhere(
          (item) => item.id == nextState.activeSessionId,
        );
        final session = await sessionRepo.open(metadata);
        final entries = await session.findEntriesOnBranch(
          const EntryQuery(order: EntryOrder.oldestFirst),
        );
        expect(
          entries.whereType<ThinkingLevelEntry>().last.thinkingLevel,
          'high',
        );
      },
    );

    test('resumes a suspended operation instead of starting another', () async {
      final configNotifier = container.read(
        promptAssistantConfigProvider.notifier,
      );
      await configNotifier.upsertProvider(
        ProviderPreset.deepseek.createConfig(),
      );
      await configNotifier.upsertModel(
        const ModelConfig(
          providerId: 'deepseek',
          name: 'deepseek-chat',
          displayName: 'DeepSeek Chat',
          forTask: AssistantTaskType.chat,
        ),
      );
      await container
          .read(agentSettingsProvider.notifier)
          .setModelReference(
            const AgentModelReference(
              providerId: 'deepseek',
              model: 'deepseek-chat',
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final notifier = container.read(provider.notifier);
      final suspendedSessionId = container.read(provider).activeSessionId;
      await notifier.newSession();
      final metadata = (await sessionRepo.list()).firstWhere(
        (item) => item.id == suspendedSessionId,
      );
      final suspendedSession = await sessionRepo.open(metadata);
      const suspendedRunId = 'suspended-run';
      await suspendedSession.appendRecord(
        OperationStartedRecord(
          id: suspendedRunId,
          lane: 'main',
          sourceLeafId: null,
          intent: const RunIntent(kind: RunIntentKind.run),
        ),
      );
      await suspendedSession.appendMessage(UserMessage.text('original task'));
      await suspendedSession.appendMessage(
        AssistantMessage(
          content: const [AssistantTextContent('partial answer')],
          stopReason: StopReason.stop,
        ),
      );

      await notifier.switchSession(suspendedSessionId);
      expect(container.read(provider).turns.single.status.name, 'interrupted');

      await notifier.send('continue the task');

      expect(container.read(provider).error, isEmpty);
      expect(requests, hasLength(1));
      expect(
        requests.single.messages.whereType<UserMessage>().map(
          (message) => message.text,
        ),
        ['original task', 'continue the task'],
      );
      final reopened = await sessionRepo.open(metadata);
      expect(await reopened.findOpenOperations('main'), isEmpty);
      expect(
        (await reopened.findRecords()).whereType<OperationStartedRecord>(),
        hasLength(1),
      );
    });

    test('publishes provider text deltas before the stream finishes', () async {
      await _selectChatModel(container);
      final stream = StreamController<AgentWireEvent>();
      wireCompletion = (request) {
        requests.add(request);
        return stream.stream;
      };
      final notifier = container.read(provider.notifier);
      final send = notifier.send('stream this');
      await _waitForCondition(
        () => requests.isNotEmpty,
        'Agent run did not reach the provider',
      );

      stream.add(const AgentWireTextDelta('first'));
      await _waitForCondition(
        () => container.read(provider).streamingMessage?.text == 'first',
        'First provider delta was not published',
      );
      expect(container.read(provider).workPhase, AgentChatWorkPhase.responding);

      stream
        ..add(const AgentWireTextDelta(' second'))
        ..add(const AgentWireFinish(stopReason: StopReason.stop));
      await stream.close();
      await send;

      expect(container.read(provider).streamingMessage, isNull);
      expect(
        container
            .read(provider)
            .messages
            .whereType<AssistantMessage>()
            .last
            .text,
        'first second',
      );
    });

    group('auto retry', () {
      test(
        'a stream timeout retries when the provider is named Billing',
        () async {
          final config = container.read(promptAssistantConfigProvider.notifier);
          final relay = ProviderPreset.openaiCompatibleChat
              .createConfig()
              .copyWith(name: 'Billing');
          const model = 'gpt-5.2';
          await config.upsertProvider(relay);
          await config.addProviderModels(relay.id, [
            model,
          ], source: ModelSource.manual);
          final chat = container.read(provider.notifier);
          await chat.selectChatModel(relay.id, model);
          wireCompletion = (request) async* {
            requests.add(request);
            if (requests.length == 1) {
              yield agentWireErrorFrom(
                ProviderResponseError('Upstream timeout', null),
                request,
              );
            } else {
              yield const AgentWireTextDelta('Recovered');
              yield const AgentWireFinish(stopReason: StopReason.stop);
            }
          };
          final retryErrors = <String>[];
          final subscription = container.listen(provider, (_, next) {
            if (next.retryStatus case final status?) {
              retryErrors.add(status.errorMessage);
            }
          });
          addTearDown(subscription.close);

          await chat.send('Test');

          expect(requests, hasLength(2));
          expect(retryErrors, contains(contains('provider=Billing')));
          expect(
            container
                .read(provider)
                .messages
                .whereType<AssistantMessage>()
                .last
                .text,
            'Recovered',
          );
        },
      );

      test('transient failure continues the same operation', () async {
        await _selectChatModel(container);
        wireCompletion = (request) async* {
          requests.add(request);
          if (requests.length == 1) {
            yield const AgentWireTextDelta('half an ans');
            yield _droppedStream;
          } else {
            yield AgentWireTextDelta(
              requests.length == 2 ? 'Recovered' : 'Next answer',
            );
            yield const AgentWireFinish(stopReason: StopReason.stop);
          }
        };
        final phases = <AgentChatWorkPhase>[];
        final retryStatuses = <AgentChatRetryStatus>[];
        final errors = <String>[];
        final subscription = container.listen(provider, (_, next) {
          phases.add(next.workPhase);
          if (next.retryStatus case final status?) retryStatuses.add(status);
          if (next.error.isNotEmpty) errors.add(next.error);
        });
        addTearDown(subscription.close);
        final notifier = container.read(provider.notifier);

        await notifier.send('Test');

        expect(requests, hasLength(2));
        expect(requests[1].messages, hasLength(requests[0].messages.length));
        expect(requests[1].messages.whereType<AssistantMessage>(), isEmpty);
        expect(retryStatuses.first.attempt, 1);
        expect(retryStatuses.first.maxAttempts, 3);
        expect(phases, contains(AgentChatWorkPhase.retrying));
        expect(errors, isEmpty);
        final state = container.read(provider);
        expect(state.retryStatus, isNull);
        expect(state.status, AgentChatRunStatus.idle);
        expect(
          state.messages.whereType<AssistantMessage>().map((m) => m.text),
          ['half an ans', 'Recovered'],
        );
        final records = await _sessionRecords(
          sessionRepo,
          state.activeSessionId,
        );
        expect(records.whereType<OperationStartedRecord>(), hasLength(1));
        expect(
          records.whereType<OperationFinishedRecord>().single.outcome,
          OperationOutcomeKind.completed,
        );

        await notifier.send('Next');
        final replayed = requests[2].messages.whereType<AssistantMessage>().map(
          (m) => m.text,
        );
        expect(replayed, ['Recovered']);
      });

      test('exhausted retries surface the final error and count', () async {
        await _selectChatModel(container);
        wireCompletion = (request) {
          requests.add(request);
          return Stream<AgentWireEvent>.value(
            const AgentWireError(
              'LLM request failed: HTTP 503: provider=DeepSeek: overloaded',
            ),
          );
        };

        await container.read(provider.notifier).send('Test');

        expect(requests, hasLength(4));
        final state = container.read(provider);
        expect(state.error, contains('HTTP 503'));
        expect(state.errorRetryAttempts, 3);
        expect(state.retryStatus, isNull);
        expect(state.status, AgentChatRunStatus.idle);
        final records = await _sessionRecords(
          sessionRepo,
          state.activeSessionId,
        );
        expect(records.whereType<OperationStartedRecord>(), hasLength(1));
        final finished = records.whereType<OperationFinishedRecord>().single;
        expect(finished.outcome, OperationOutcomeKind.failed);
        expect(finished.error?.message, contains('HTTP 503'));
      });

      test('deterministic failure is reported without retrying', () async {
        await _selectChatModel(container);
        wireCompletion = (request) {
          requests.add(request);
          return Stream<AgentWireEvent>.value(
            const AgentWireError(
              'LLM request failed: HTTP 401: provider=DeepSeek: bad key',
            ),
          );
        };

        await container.read(provider.notifier).send('Test');

        expect(requests, hasLength(1));
        final state = container.read(provider);
        expect(state.error, contains('HTTP 401'));
        expect(state.errorRetryAttempts, 0);
      });

      test('stopping during backoff cancels the retry cleanly', () async {
        await _selectChatModel(container);
        wireCompletion = (request) {
          requests.add(request);
          return Stream<AgentWireEvent>.value(_droppedStream);
        };
        final notifier = container.read(provider.notifier);
        Future<void>? stopping;
        final subscription = container.listen(provider, (_, next) {
          if (next.retryStatus != null && stopping == null) {
            stopping = Future<void>.microtask(notifier.abort);
          }
        });
        addTearDown(subscription.close);

        await notifier.send('Test');
        await stopping;

        expect(requests, hasLength(1));
        final state = container.read(provider);
        expect(state.error, isEmpty);
        expect(state.retryStatus, isNull);
        expect(state.status, AgentChatRunStatus.idle);
        expect(state.workPhase, AgentChatWorkPhase.idle);
        final records = await _sessionRecords(
          sessionRepo,
          state.activeSessionId,
        );
        expect(records.whereType<OperationStartedRecord>(), hasLength(1));
        expect(
          records.whereType<OperationFinishedRecord>().single.outcome,
          OperationOutcomeKind.aborted,
        );

        wireCompletion = (request) {
          requests.add(request);
          return Stream<AgentWireEvent>.fromIterable(const [
            AgentWireTextDelta('fresh'),
            AgentWireFinish(stopReason: StopReason.stop),
          ]);
        };
        await notifier.send('Again');
        expect(requests, hasLength(2));
      });

      test('a retried tool loop finishes before the send settles', () async {
        await _selectChatModel(container);
        wireCompletion = (request) async* {
          requests.add(request);
          switch (requests.length) {
            case 1:
              yield _droppedStream;
            case 2:
              yield const AgentWireTextDelta('Looking that up now.');
              yield const AgentWireToolCallDone(
                id: 'call_1',
                name: 'read_skill',
                arguments: {'name': 'test-skill'},
              );
              yield const AgentWireFinish(stopReason: StopReason.toolUse);
            default:
              yield AgentWireTextDelta('Answer ${requests.length}.');
              yield const AgentWireFinish(stopReason: StopReason.stop);
          }
        };
        final notifier = container.read(provider.notifier);

        await notifier.send('Test');

        expect(requests, hasLength(3));
        expect(
          requests[2].messages.whereType<ToolResultMessage>().single.toolCallId,
          'call_1',
        );
        final state = container.read(provider);
        expect(state.status, AgentChatRunStatus.idle);
        expect(state.error, isEmpty);
        await notifier.send('Follow-up');
        expect(requests, hasLength(4));
      });
    });

    test('persists steering and follow-up input before delivery', () async {
      final configNotifier = container.read(
        promptAssistantConfigProvider.notifier,
      );
      await configNotifier.upsertProvider(
        ProviderPreset.deepseek.createConfig(),
      );
      await configNotifier.upsertModel(
        const ModelConfig(
          providerId: 'deepseek',
          name: 'deepseek-chat',
          displayName: 'DeepSeek Chat',
          forTask: AssistantTaskType.chat,
        ),
      );
      await container
          .read(agentSettingsProvider.notifier)
          .setModelReference(
            const AgentModelReference(
              providerId: 'deepseek',
              model: 'deepseek-chat',
            ),
          );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final stream = StreamController<AgentWireEvent>();
      wireCompletion = (request) {
        requests.add(request);
        if (requests.length == 1) return stream.stream;
        return Stream<AgentWireEvent>.value(
          const AgentWireFinish(stopReason: StopReason.stop),
        );
      };
      final notifier = container.read(provider.notifier);
      final firstSend = notifier.send('start');
      await _waitForCondition(
        () => requests.isNotEmpty,
        'Agent run did not reach the provider',
      );

      await notifier.send('steer now');
      expect(
        await notifier.sendContent(const [
          UserTextContent('follow later'),
        ], followUp: true),
        isTrue,
      );

      final activeSessionId = container.read(provider).activeSessionId;
      final metadata = (await sessionRepo.list()).firstWhere(
        (item) => item.id == activeSessionId,
      );
      final activeSession = await sessionRepo.open(metadata);
      final queueRecords = (await activeSession.findRecords(
        const RecordQuery(
          type: 'queue_enqueued',
          order: EntryOrder.oldestFirst,
        ),
      )).whereType<QueueEnqueuedRecord>().toList();
      expect(queueRecords.map((record) => record.queue), [
        QueueKind.steer,
        QueueKind.followUp,
      ]);
      expect(await activeSession.getEntry(queueRecords[0].target.id), isNull);
      expect(await activeSession.getEntry(queueRecords[1].target.id), isNull);

      stream.add(const AgentWireFinish(stopReason: StopReason.stop));
      await stream.close();
      await firstSend;

      expect(requests, hasLength(3));
      final completedSession = await sessionRepo.open(metadata);
      final completedRecords = await completedSession.findRecords();
      expect(
        completedRecords.whereType<OperationStartedRecord>(),
        hasLength(1),
      );
      expect(
        completedRecords.whereType<OperationFinishedRecord>(),
        hasLength(1),
      );
      expect(
        (await completedSession.getEntry(queueRecords[0].target.id))?.id,
        queueRecords[0].target.id,
      );
      expect(
        (await completedSession.getEntry(queueRecords[1].target.id))?.id,
        queueRecords[1].target.id,
      );
    });

    test(
      'override preserves custom body and runtime context across sessions',
      () async {
        final configNotifier = container.read(
          promptAssistantConfigProvider.notifier,
        );
        await configNotifier.upsertProvider(
          ProviderPreset.deepseek.createConfig(),
        );
        await configNotifier.upsertModel(
          const ModelConfig(
            providerId: 'deepseek',
            name: 'deepseek-chat',
            displayName: 'DeepSeek Chat',
            forTask: AssistantTaskType.chat,
          ),
        );
        await container
            .read(agentSettingsProvider.notifier)
            .setModelReference(
              const AgentModelReference(
                providerId: 'deepseek',
                model: 'deepseek-chat',
              ),
            );
        await container
            .read(agentSettingsProvider.notifier)
            .saveCustomSystemPrompt(
              mode: AgentSystemPromptMode.override,
              value: 'EXACT_OVERRIDE',
            );

        final notifier = container.read(provider.notifier);
        final firstSessionId = container.read(provider).activeSessionId;
        await notifier.send('first');
        await notifier.newSession();
        await notifier.send('new session');
        await notifier.switchSession(firstSessionId);
        await notifier.send('restored session');

        expect(requests, hasLength(3));
        for (final request in requests) {
          expect(
            request.systemPrompt,
            startsWith('EXACT_OVERRIDE\n\n<aaalice_runtime_context>'),
          );
          expect(request.systemPrompt, contains(tempDir.path));
          expect(request.systemPrompt, contains('Web access is disabled.'));
          expect(
            request.systemPrompt,
            isNot(contains('You are the AI agent inside Aaalice')),
          );
          expect(request.systemPrompt, isNot(contains('<skills>')));
          expect(request.tools, isNotEmpty);
        }
      },
    );

    test(
      'restores usage per session and clears it for a new session',
      () async {
        final notifier = container.read(provider.notifier);
        final repo = JsonlSessionRepo(tempDir);
        final firstId = container.read(provider).activeSessionId;
        final firstMetadata = (await repo.list()).single;
        final firstSession = await repo.open(firstMetadata);
        await firstSession.appendMessage(
          _assistant(const Usage(input: 12, output: 5, totalTokens: 17)),
        );

        await notifier.newSession();
        final secondId = container.read(provider).activeSessionId;
        expect(secondId, isNot(firstId));
        expect(container.read(provider).totalUsage?.totalTokens, 0);

        await notifier.switchSession(firstId);
        expect(container.read(provider).totalUsage?.totalTokens, 17);

        await notifier.switchSession(secondId);
        expect(container.read(provider).totalUsage?.totalTokens, 0);
      },
    );

    test('restores legacy read image paths when switching sessions', () async {
      final notifier = container.read(provider.notifier);
      final repo = JsonlSessionRepo(tempDir);
      final firstId = container.read(provider).activeSessionId;
      final firstMetadata = (await repo.list()).single;
      final firstSession = await repo.open(firstMetadata);
      final image = File(
        '${tempDir.path}${Platform.pathSeparator}legacy-result.png',
      );
      await image.writeAsBytes(const [0x89, 0x50, 0x4e, 0x47]);
      await firstSession.appendMessage(
        AssistantMessage(
          content: const [
            ToolCallContent(
              id: 'legacy-read',
              name: 'read',
              arguments: {'path': 'legacy-result.png'},
            ),
          ],
          stopReason: StopReason.toolUse,
        ),
      );
      await firstSession.appendMessage(
        ToolResultMessage(
          toolCallId: 'legacy-read',
          toolName: 'read',
          content: const [ToolResultTextContent('Read image file [image/png]')],
        ),
      );

      await notifier.newSession();
      await notifier.switchSession(firstId);

      final result = container
          .read(provider)
          .messages
          .whereType<ToolResultMessage>()
          .single;
      expect(result.details, {
        'files': [image.path],
      });
    });

    test(
      'edited resend forks before the old user message in main context',
      () async {
        final notifier = container.read(provider.notifier);
        final repo = JsonlSessionRepo(tempDir);
        final firstId = container.read(provider).activeSessionId;
        final firstMetadata = (await repo.list()).single;
        final firstSession = await repo.open(firstMetadata);
        await firstSession.appendMessage(UserMessage.text('first request'));
        await firstSession.appendMessage(_assistant(const Usage()));
        await firstSession.appendMessage(UserMessage.text('second request'));
        await firstSession.appendMessage(_assistant(const Usage()));

        await notifier.newSession();
        await notifier.switchSession(firstId);
        expect(container.read(provider).messages, hasLength(4));

        final rewound = await notifier.rewindLastUserMessage();

        expect(rewound?.text, 'second request');
        expect(
          container.read(provider).messages.map((message) => message.role),
          ['user', 'assistant'],
        );
        expect(container.read(provider).sessionTransitioning, isFalse);

        final reopenedRepo = JsonlSessionRepo(tempDir);
        final reopenedMetadata = (await reopenedRepo.list()).firstWhere(
          (metadata) => metadata.id == firstId,
        );
        final reopened = await reopenedRepo.open(reopenedMetadata);
        await reopened.appendMessage(UserMessage.text('corrected request'));
        final mainBranch = await reopened.findEntriesOnBranch();
        final allEntries = await reopened.findEntries();
        final mainContextMessages = mainBranch
            .whereType<MessageEntry>()
            .map((entry) => entry.message)
            .toList(growable: false);
        expect(
          mainContextMessages.whereType<UserMessage>().map(
            (message) => message.text,
          ),
          ['corrected request', 'first request'],
        );
        expect(
          mainContextMessages.whereType<UserMessage>().map(
            (message) => message.text,
          ),
          isNot(contains('second request')),
        );
        expect(mainBranch.whereType<MessageEntry>(), hasLength(3));
        expect(allEntries.whereType<MessageEntry>(), hasLength(5));
      },
    );

    test('failed edited send can restore the original main lane', () async {
      final notifier = container.read(provider.notifier);
      final repo = JsonlSessionRepo(tempDir);
      final sessionId = container.read(provider).activeSessionId;
      final metadata = (await repo.list()).single;
      final session = await repo.open(metadata);
      await session.appendMessage(UserMessage.text('keep this request'));
      await session.appendMessage(_assistant(const Usage()));

      await notifier.newSession();
      await notifier.switchSession(sessionId);
      final checkpoint = await notifier.beginEditedMessageRewind(
        notifier.lastVisibleUserEntry!.id,
      );
      expect(checkpoint, isNotNull);
      final rewind = checkpoint!;
      expect(rewind.resources, isEmpty);
      expect(container.read(provider).messages, isEmpty);

      await notifier.restoreEditedMessageRewind(rewind);

      expect(container.read(provider).messages.map((message) => message.role), [
        'user',
        'assistant',
      ]);
      final reopened = await JsonlSessionRepo(tempDir).open(metadata);
      expect(reopened.findEntriesOnBranch(), completion(hasLength(2)));
    });

    test('a leading skill command injects the skill instructions', () async {
      final notifier = container.read(provider.notifier);
      await _selectChatModel(container);

      await notifier.send('/test-skill draw a cat');

      // The skill body leads and the typed text closes the message, so the
      // model reads the instructions before the request.
      final sent = requests.single.messages.whereType<UserMessage>().single;
      expect(sent.text, contains('<skill name="test-skill"'));
      expect(sent.text, contains('SKILL BODY'));
      expect(sent.text, endsWith('/test-skill draw a cat'));
    });

    test('a bare skill command still carries the instructions', () async {
      final notifier = container.read(provider.notifier);
      await _selectChatModel(container);

      await notifier.send('/test-skill');

      final sent = requests.single.messages.whereType<UserMessage>().single;
      expect(sent.text, contains('SKILL BODY'));
      expect(sent.text, endsWith('/test-skill'));
    });

    test('a skill command ignores the case of the directory name', () async {
      final notifier = container.read(provider.notifier);
      await _selectChatModel(container);

      await notifier.send('/mixed-case draw a cat');

      final sent = requests.single.messages.whereType<UserMessage>().single;
      expect(sent.text, contains('<skill name="Mixed-Case"'));
      expect(sent.text, contains('MIXED BODY'));
    });

    test('an unknown command is sent as plain text', () async {
      final notifier = container.read(provider.notifier);
      await _selectChatModel(container);

      await notifier.send('/not-a-skill hello');

      final sent = requests.single.messages.whereType<UserMessage>().single;
      expect(sent.text, '/not-a-skill hello');
      expect(sent.text, isNot(contains('SKILL BODY')));
    });

    test(
      'manual compaction reports that a short session has nothing to fold',
      () async {
        final notifier = container.read(provider.notifier);
        await _selectChatModel(container);
        await notifier.send('draw a cat');
        requests.clear();

        final outcome = await notifier.compactNow();

        expect(outcome, isA<AgentChatCompactionSkipped>());
        expect(
          (outcome as AgentChatCompactionSkipped).reason,
          AgentChatCompactionSkipReason.nothingToCompact,
        );
        // The whole point of the guard: summarizing an empty history would burn a
        // request and then overwrite the context with the result.
        expect(requests, isEmpty);
        expect(container.read(provider).compacting, isFalse);
      },
    );

    Future<void> seedCompactableSession(AgentChatNotifier notifier) async {
      await _selectChatModel(container);
      final longReply = List.filled(20000, 'word').join(' ');
      wireCompletion = (request) {
        requests.add(request);
        return Stream<AgentWireEvent>.fromIterable([
          AgentWireTextDelta(longReply),
          const AgentWireFinish(stopReason: StopReason.stop),
        ]);
      };
      await notifier.send('first');
      await notifier.send('second');
      requests.clear();
    }

    test('stopping a manual compaction during backoff ends it', () async {
      final notifier = container.read(provider.notifier);
      await seedCompactableSession(notifier);
      wireCompletion = (request) {
        requests.add(request);
        return Stream<AgentWireEvent>.value(_rejectedReasoning);
      };

      final rejection = await notifier.compactNow();
      expect(
        rejection,
        isA<AgentChatCompactionFailed>().having(
          (outcome) => outcome.message,
          'message',
          contains(_rejectedReasoning.message),
        ),
      );
      expect(requests, hasLength(1));
      requests.clear();

      final config = container.read(promptAssistantConfigProvider.notifier);
      await config.upsertProvider(
        ProviderPreset.deepseek.createConfig().copyWith(name: 'Billing'),
      );
      wireCompletion = (request) {
        requests.add(request);
        return Stream<AgentWireEvent>.value(
          agentWireErrorFrom(
            ProviderResponseError('Upstream timeout', null),
            request,
          ),
        );
      };
      Future<void>? stopping;
      String? retryError;
      final subscription = container.listen(provider, (_, next) {
        if (next.retryStatus case final status? when stopping == null) {
          retryError = status.errorMessage;
          stopping = Future<void>.microtask(notifier.abort);
        }
      });
      addTearDown(subscription.close);

      final outcome = await notifier.compactNow();
      await stopping;

      expect(stopping, isNotNull);
      expect(retryError, contains('provider=Billing'));
      expect(requests, hasLength(1));
      expect(outcome, isA<AgentChatCompactionCancelled>());
      final state = container.read(provider);
      expect(state.compacting, isFalse);
      expect(state.retryStatus, isNull);
      expect(state.error, isEmpty);
      expect(state.workPhase, AgentChatWorkPhase.idle);
    });

    test('a summary that returns after stopping is not written', () async {
      final notifier = container.read(provider.notifier);
      await seedCompactableSession(notifier);
      final contextBefore = container.read(provider).messages;
      Future<void>? stopping;
      wireCompletion = (request) {
        requests.add(request);
        stopping ??= notifier.abort();
        return Stream<AgentWireEvent>.fromIterable(const [
          AgentWireTextDelta('summary'),
          AgentWireFinish(stopReason: StopReason.stop),
        ]);
      };

      final outcome = await notifier.compactNow();
      await stopping;

      expect(requests, isNotEmpty);
      expect(outcome, isA<AgentChatCompactionCancelled>());
      final state = container.read(provider);
      expect(state.messages, contextBefore);
      final metadata = (await sessionRepo.list()).firstWhere(
        (item) => item.id == state.activeSessionId,
      );
      final entries = await (await sessionRepo.open(
        metadata,
      )).findEntriesOnBranch();
      expect(entries.whereType<CompactionEntry>(), isEmpty);
    });

    test('a manual compaction holds its session until it is written', () async {
      final notifier = container.read(provider.notifier);
      await seedCompactableSession(notifier);
      final sessionId = container.read(provider).activeSessionId;
      final summary = Completer<void>();
      wireCompletion = (request) async* {
        requests.add(request);
        await summary.future;
        yield const AgentWireTextDelta('summary');
        yield const AgentWireFinish(stopReason: StopReason.stop);
      };

      final sessionFile = File(
        '${tempDir.path}${Platform.pathSeparator}agent_chat'
        '${Platform.pathSeparator}sessions'
        '${Platform.pathSeparator}$sessionId.jsonl',
      );
      final writtenWhenReleased = <bool>[];
      final subscription = container.listen(provider, (previous, next) {
        if (previous!.compacting && !next.compacting) {
          writtenWhenReleased.add(
            sessionFile.readAsStringSync().contains('"compaction"'),
          );
        }
      });
      addTearDown(subscription.close);

      final compaction = notifier.compactNow();
      await notifier.newSession();
      expect(container.read(provider).activeSessionId, sessionId);
      await notifier.switchSession(sessionId);
      final repeated = await notifier.compactNow();
      expect(
        repeated,
        isA<AgentChatCompactionSkipped>().having(
          (outcome) => outcome.reason,
          'reason',
          AgentChatCompactionSkipReason.busy,
        ),
      );
      summary.complete();
      expect(await compaction, isA<AgentChatCompactionDone>());
      expect(writtenWhenReleased, [true]);
      expect(canManageAgentChatSessions(container.read(provider)), isTrue);

      await notifier.send('after the summary');

      final reopened = await sessionRepo.open(
        (await sessionRepo.list()).firstWhere((item) => item.id == sessionId),
      );
      final branch = await reopened.findEntriesOnBranch(
        const EntryQuery(order: EntryOrder.oldestFirst),
      );
      expect(branch.whereType<CompactionEntry>(), hasLength(1));
      expect(
        branch
            .whereType<MessageEntry>()
            .map((entry) => entry.message)
            .whereType<UserMessage>()
            .map((message) => message.text),
        ['first', 'second', 'after the summary'],
      );
    });

    group('a prompt sent during a manual compaction', () {
      late AgentChatNotifier notifier;
      late Completer<void> summary;
      late Completer<void> reply;
      late Future<AgentChatCompactionOutcome> compaction;

      // Only chat requests carry tools; the others are summaries.
      setUp(() async {
        notifier = container.read(provider.notifier);
        await seedCompactableSession(notifier);
        summary = Completer<void>();
        reply = Completer<void>()..complete();
        wireCompletion = (request) async* {
          requests.add(request);
          await (request.tools.isEmpty ? summary : reply).future;
          yield const AgentWireTextDelta('reply');
          yield const AgentWireFinish(stopReason: StopReason.stop);
        };
        compaction = notifier.compactNow();
      });

      List<List<String>> chatPrompts() => [
        for (final request in requests)
          if (request.tools.isNotEmpty)
            [
              for (final message in request.messages.whereType<UserMessage>())
                message.text,
            ],
      ];

      List<String> queuedTexts() => [
        for (final queued in container.read(provider).queuedMessages)
          queued.text,
      ];

      Future<void> answered(String prompt) => _waitForCondition(
        () =>
            chatPrompts().any((texts) => texts.last.endsWith(prompt)) &&
            container.read(provider).status == AgentChatRunStatus.idle,
        'The prompt "$prompt" was not answered',
      );

      Future<Session> reopenSession() async {
        final sessionId = container.read(provider).activeSessionId;
        return sessionRepo.open(
          (await sessionRepo.list()).firstWhere((item) => item.id == sessionId),
        );
      }

      Future<List<String>> storedPrompts() async => [
        for (final entry in await (await reopenSession()).findEntriesOnBranch(
          const EntryQuery(type: 'message', order: EntryOrder.oldestFirst),
        ))
          if ((entry as MessageEntry).message case final UserMessage message)
            message.text,
      ];

      test('is queued and remembered after the summary', () async {
        var accepted = false;
        final sent = await notifier.sendContent(const [
          UserTextContent('while compacting'),
        ], onAccepted: () async => accepted = true);
        expect(sent, isTrue);
        expect(accepted, isTrue);
        expect(queuedTexts(), ['while compacting']);
        expect(chatPrompts(), isEmpty);

        summary.complete();
        expect(await compaction, isA<AgentChatCompactionDone>());
        await answered('while compacting');
        expect(queuedTexts(), isEmpty);
        expect(chatPrompts().single, isNot(contains('first')));
        expect(chatPrompts().single.last, 'while compacting');

        await notifier.send('afterwards');
        expect(
          chatPrompts().last,
          containsAllInOrder(['while compacting', 'afterwards']),
        );
        expect(await storedPrompts(), [
          'first',
          'second',
          'while compacting',
          'afterwards',
        ]);
      });

      test('keeps its place among several', () async {
        await notifier.send('one');
        await notifier.send('two');
        await notifier.sendContent(const [
          UserTextContent('later'),
        ], followUp: true);
        expect(queuedTexts(), ['one', 'two', 'later']);

        summary.complete();
        await compaction;
        await answered('later');

        expect(await storedPrompts(), [
          'first',
          'second',
          'one',
          'two',
          'later',
        ]);
        final queued = (await (await reopenSession()).findRecords(
          const RecordQuery(
            type: 'queue_enqueued',
            order: EntryOrder.oldestFirst,
          ),
        )).cast<QueueEnqueuedRecord>();
        expect(queued.map((record) => record.queue), [
          QueueKind.steer,
          QueueKind.followUp,
        ]);
      });

      test('leaves the queue once the model has it', () async {
        await notifier.send('one');
        await notifier.send('two');
        reply = Completer<void>();
        summary.complete();
        await compaction;
        await _waitForCondition(
          () => chatPrompts().isNotEmpty,
          'The held prompts were not sent',
        );
        await pumpEventQueue();
        expect(
          [...chatPrompts().single.skip(1), ...queuedTexts()],
          ['one', 'two'],
        );

        reply.complete();
        await answered('two');
      });

      test('takes its attachments out of the composer', () async {
        final tag = await container
            .read(fixedTagsNotifierProvider.notifier)
            .addEntry(name: 'tag', content: 'masterpiece');
        await notifier.addPendingResource(
          AgentChatResourceReference(
            kind: AgentChatResourceKind.fixedTag,
            source: 'fixed_tags',
            resourceId: tag.id,
          ),
        );

        await notifier.send('with a tag');
        expect(container.read(provider).pendingResources, isEmpty);

        summary.complete();
        await compaction;
        await answered('with a tag');
        expect(
          chatPrompts().single.last,
          allOf(contains(tag.id), endsWith('with a tag')),
        );
      });

      test('can be withdrawn', () async {
        await notifier.send('withdrawn');
        final withdrawn = await notifier.removeQueuedMessage(
          container.read(provider).queuedMessages.single,
        );
        expect((withdrawn! as UserMessage).text, 'withdrawn');
        expect(queuedTexts(), isEmpty);

        summary.complete();
        await compaction;
        await pumpEventQueue();
        expect(chatPrompts(), isEmpty);
        expect(await storedPrompts(), ['first', 'second']);
      });

      test('goes out with the full history once stopped', () async {
        await notifier.send('sent anyway');
        await notifier.abort();
        summary.complete();

        expect(await compaction, isA<AgentChatCompactionCancelled>());
        await answered('sent anyway');
        expect(chatPrompts().single, ['first', 'second', 'sent anyway']);
      });

      test('stays queued when no run can start', () async {
        await notifier.send('kept 1');
        await notifier.send('kept 2');
        final config = container.read(promptAssistantConfigProvider.notifier);
        await config.upsertProvider(
          ProviderPreset.deepseek.createConfig().copyWith(enabled: false),
        );
        summary.complete();
        await compaction;
        await _waitForCondition(
          () => container.read(provider).error.isNotEmpty,
          'The failed start was not reported',
        );
        await pumpEventQueue();

        expect(chatPrompts(), isEmpty);
        expect(queuedTexts(), ['kept 1', 'kept 2']);
        expect(container.read(provider).status, AgentChatRunStatus.idle);

        await _selectChatModel(container);
        await notifier.send('next');
        expect(queuedTexts(), isEmpty);
        expect(chatPrompts().last, containsAll(['next', 'kept 1', 'kept 2']));
        expect(await storedPrompts(), [
          'first',
          'second',
          'next',
          'kept 1',
          'kept 2',
        ]);
      });
    });

    test('a manual context window unlocks an unplaceable model', () async {
      final notifier = container.read(provider.notifier);
      final configNotifier = container.read(
        promptAssistantConfigProvider.notifier,
      );
      await configNotifier.upsertProvider(
        const ProviderConfig(
          id: 'relay',
          name: 'Relay station',
          protocol: ProviderProtocol.openaiChatCompletions,
          baseUrl: 'https://api.my-relay.test/v1',
        ),
      );
      await configNotifier.upsertModel(
        const ModelConfig(
          providerId: 'relay',
          name: 'private-v9',
          displayName: 'Private v9',
          forTask: AssistantTaskType.chat,
        ),
      );
      final settings = container.read(agentSettingsProvider.notifier);
      await settings.setModelReference(
        const AgentModelReference(providerId: 'relay', model: 'private-v9'),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // Neither the host nor the model name is in the catalog, so nothing can
      // infer a window and compaction has to refuse.
      expect(container.read(provider).contextUsage.available, isFalse);
      final refused = await notifier.compactNow();
      expect(
        (refused as AgentChatCompactionSkipped).reason,
        AgentChatCompactionSkipReason.unavailable,
      );

      await settings.setContextWindowOverride(
        providerId: 'relay',
        model: 'private-v9',
        window: 64000,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final usage = container.read(provider).contextUsage;
      expect(usage.contextWindow, 64000);
      expect(usage.available, isTrue);
    });

    test('serializes concurrent session creation', () async {
      final notifier = container.read(provider.notifier);
      final before = container.read(provider).sessions.length;

      await Future.wait([notifier.newSession(), notifier.newSession()]);

      expect(container.read(provider).sessions.length, before + 1);
      expect(container.read(provider).sessionTransitioning, isFalse);
    });

    test('deleting the active session creates a valid replacement', () async {
      final notifier = container.read(provider.notifier);
      final deletedId = container.read(provider).activeSessionId;

      await notifier.deleteSession(deletedId);

      final state = container.read(provider);
      expect(state.activeSessionId, isNot(deletedId));
      final repo = JsonlSessionRepo(tempDir);
      final metadata = (await repo.list()).single;
      expect(metadata.id, state.activeSessionId);
      final file = File(
        '${tempDir.path}${Platform.pathSeparator}agent_chat'
        '${Platform.pathSeparator}sessions${Platform.pathSeparator}'
        '${metadata.id}.jsonl',
      );
      expect(await file.readAsLines(), isNotEmpty);
      expect((await file.readAsLines()).first, contains('"op":"header"'));
    });
  });
}

Future<void> _selectChatModel(ProviderContainer container) async {
  final configNotifier = container.read(promptAssistantConfigProvider.notifier);
  await configNotifier.upsertProvider(ProviderPreset.deepseek.createConfig());
  await configNotifier.upsertModel(
    const ModelConfig(
      providerId: 'deepseek',
      name: 'deepseek-chat',
      displayName: 'DeepSeek Chat',
      forTask: AssistantTaskType.chat,
    ),
  );
  await container
      .read(agentSettingsProvider.notifier)
      .setModelReference(
        const AgentModelReference(
          providerId: 'deepseek',
          model: 'deepseek-chat',
        ),
      );
  await Future<void>.delayed(const Duration(milliseconds: 10));
}

Future<List<LaneRecord>> _sessionRecords(
  JsonlSessionRepo repo,
  String sessionId,
) async {
  final metadata = (await repo.list()).firstWhere(
    (item) => item.id == sessionId,
  );
  return (await repo.open(metadata)).findRecords();
}

Future<void> _writeProjectSkill(Directory project, String name) async {
  final skillDirectory = Directory(
    '${project.path}${Platform.pathSeparator}.pi'
    '${Platform.pathSeparator}skills${Platform.pathSeparator}$name',
  );
  await skillDirectory.create(recursive: true);
  await File(
    '${skillDirectory.path}${Platform.pathSeparator}SKILL.md',
  ).writeAsString('''---
name: $name
description: $name description
---
$name instructions.
''');
}

class _MemorySecureStorage extends SecureStorageService {
  @override
  Future<String?> getAgentWebAccessExaApiKey() async => null;
}

AssistantMessage _assistant(Usage usage) {
  return AssistantMessage(
    content: const [AssistantTextContent('done')],
    stopReason: StopReason.stop,
    usage: usage,
    provider: 'test',
    model: 'test',
  );
}

// Chat can report initialized while agent settings are still loading, and
// settings reject every write until their own load finishes.
Future<void> _waitForInitialized(
  ProviderContainer container,
  NotifierProvider<AgentChatNotifier, AgentChatState> provider,
) async {
  await _waitForProviderState<AgentChatState>(
    container,
    provider,
    (state) => state.initialized,
    'AgentChatNotifier did not initialize',
  );
  await _waitForProviderState<AgentSettingsState>(
    container,
    agentSettingsProvider,
    (state) => state.initialized,
    'AgentSettingsNotifier did not initialize',
  );
  expect(container.read(agentSettingsProvider).error, isEmpty);
}

Future<void> _waitForProviderState<T>(
  ProviderContainer container,
  ProviderListenable<T> provider,
  bool Function(T state) isReady,
  String failureMessage,
) async {
  final ready = Completer<void>();
  final subscription = container.listen<T>(provider, (_, next) {
    if (isReady(next) && !ready.isCompleted) ready.complete();
  }, fireImmediately: true);
  try {
    await ready.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => fail(failureMessage),
    );
  } finally {
    subscription.close();
  }
}

Future<void> _waitForCondition(
  bool Function() condition,
  String failureMessage,
) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail(failureMessage);
}

Future<void> _waitForSkill(
  ProviderContainer container,
  NotifierProvider<AgentChatNotifier, AgentChatState> provider,
  String name,
) => _waitForProviderState<AgentChatState>(
  container,
  provider,
  (state) => state.skills.any((skill) => skill.name == name),
  'AgentChatNotifier did not inject enabled Skill $name',
);

class _MemoryLocalStorage extends LocalStorageService {
  final Map<String, Object?> _values = {};
  Future<void> Function()? beforeConfigWrite;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) {
    final value = _values[key];
    return value == null ? defaultValue : value as T;
  }

  @override
  Future<void> setSetting<T>(String key, T value) async {
    if (key == StorageKeys.promptAssistantConfigJson) {
      await beforeConfigWrite?.call();
    }
    _values[key] = value;
  }
}
