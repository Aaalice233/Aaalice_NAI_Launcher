import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/agent/agent.dart';
import '../../../core/agent/context_usage.dart';
import '../../../core/agent/audit/jsonl_audit_sink.dart';
import '../../../core/agent/harness/compaction/compaction.dart';
import '../../../core/agent/harness/harness_types.dart';
import '../../../core/agent/harness/harness_messages.dart';
import '../../../core/agent/harness/session/session_jsonl.dart';
import '../../../core/agent/harness/session/session.dart';
import '../../../core/agent/harness/session/session_types.dart'
    as session_types;
import '../../../core/agent/harness/skills.dart';
import '../../../core/agent/resources/agent_chat_resource_draft_store.dart';
import '../../../core/agent/resources/agent_chat_resource_reference.dart';
import '../../../core/agent/skill_catalog.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/services/android_foreground_task_service.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/locale_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../data/models/agent/agent_settings.dart';
import '../../../data/models/interaction/user_question.dart';
import '../../../data/models/inpaint/inpaint_draft.dart';
import '../../agent_settings/providers/agent_settings_provider.dart';
import '../models/agent_chat_compaction_outcome.dart';
import '../models/agent_chat_slash_syntax.dart';
import '../../../data/models/prompt_assistant/prompt_assistant_models.dart';
import '../../prompt_assistant/models/agent_protocol.dart';
import '../../prompt_assistant/providers/prompt_assistant_config_provider.dart';
import '../../prompt_assistant/providers/web_access_provider.dart';
import '../../prompt_assistant/services/prompt_assistant_service.dart';
import '../../providers/fixed_tags_provider.dart';
import '../../providers/precise_ref_library_provider.dart';
import '../../providers/share_image_settings_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../providers/tag_library_page_provider.dart';
import '../../providers/vibe_library_provider.dart';
import '../../router/app_router_config.dart';
import '../services/agent_api_client.dart';
import '../services/agent_chat_auto_retry.dart';
import '../services/agent_chat_draft_controller.dart';
import '../services/agent_chat_event_controller.dart';
import '../services/agent_chat_session_controller.dart';
import '../../prompt_assistant/models/assistant_model_capability.dart';
import '../services/agent_stream_bridge.dart';
import '../services/agent_system_prompt.dart';
import '../services/agent_prepared_anlas_estimator.dart';
import '../services/agent_prepared_file_targets.dart';
import '../services/agent_resource_resolver.dart';
import '../services/agent_workspace_directory.dart';
import '../services/generation_preparation_runtime.dart';
import '../services/image_upscale_toolbox.dart';
import '../services/manual_inpaint_toolbox.dart';
import '../services/queue_toolbox.dart';
import '../services/agent_tool_permission_controller.dart';
import '../services/agent_tool_registry_builder.dart';
import '../services/agent_user_question_controller.dart';
import 'agent_chat_state.dart';

export 'agent_chat_state.dart';
export '../services/agent_api_client.dart';

typedef AgentWireCompletion =
    Stream<AgentWireEvent> Function(AgentChatRequest request);

final agentChatNotifierProvider =
    NotifierProvider<AgentChatNotifier, AgentChatState>(() {
      return AgentChatNotifier(initializeImmediately: false);
    });

/// 聊天 agent 编排层：
/// - 底层 Agent loop（core/agent）驱动多轮对话与工具执行；
/// - 会话经 [Session]/[JsonlSessionRepo] 持久化为 JSONL 树；
/// - 上下文压缩经 [prepareCompaction]/[compact]（自动阈值 + 手动触发）；
/// - skills 经目录发现加载，并以 XML 清单注入系统提示词。
class AgentChatNotifier extends Notifier<AgentChatState> {
  AgentChatNotifier({
    List<HarnessSkill>? presetSkills,
    Directory? supportDir,
    Directory? workspaceDir,
    JsonlSessionRepo? sessionRepo,
    AgentWireCompletion? completeRequest,
    RetryPolicy retryPolicy = agentChatRetryPolicy,
    Map<String, String>? skillEnvironment,
    Future<Directory?> Function()? imageProjectDirectoryResolver,
    bool initializeImmediately = true,
  }) : _providedSupportDir = supportDir,
       _providedWorkspaceDir = workspaceDir,
       _providedSessionRepo = sessionRepo,
       _completeRequest = completeRequest,
       _retryPolicy = retryPolicy,
       _skillEnvironment = skillEnvironment,
       _imageProjectDirectoryResolver = imageProjectDirectoryResolver,
       _presetSkills = presetSkills,
       _initializeImmediately = initializeImmediately;

  final Directory? _providedSupportDir;
  final Directory? _providedWorkspaceDir;
  final JsonlSessionRepo? _providedSessionRepo;
  final AgentWireCompletion? _completeRequest;
  final RetryPolicy _retryPolicy;
  final Map<String, String>? _skillEnvironment;
  final Future<Directory?> Function()? _imageProjectDirectoryResolver;
  final List<HarnessSkill>? _presetSkills;
  final bool _initializeImmediately;
  late Directory _supportDir;
  late Directory _workspaceDir;
  late AgentChatDraftController _draftController;
  bool _draftControllerInitialized = false;
  late AgentChatEventController _eventController;
  late final AgentChatAutoRetry _autoRetry = AgentChatAutoRetry(
    onRetryStart: _handleRetryStart,
    onRetryEnd: _handleRetryEnd,
    omitFailedAttempt: _omitFailedAttempt,
    policy: _retryPolicy,
  );
  AbortController? _manualCompaction;
  AgentChatSessionController? _sessionControllerValue;
  AgentToolPermissionController? _permissionController;
  AgentUserQuestionController? _questionController;
  late AgentToolRegistryBuilder _toolRegistryBuilder;
  late ManualInpaintToolbox _manualInpaintToolbox;
  late final ImageUpscaleToolbox _imageUpscaleToolbox = ImageUpscaleToolbox(
    ref,
  );
  late AgentApiClient _client;
  final Map<String, HarnessSkill> _skills = {};
  final List<SkillDiagnostic> _skillDiagnostics = [];
  final GenerationPreparationRuntime _generationPreparationRuntime =
      GenerationPreparationRuntime();
  final QueueControlRuntime _queueControlRuntime = QueueControlRuntime();
  Future<void>? _initializing;
  bool _usesPresetSkills = false;
  bool _runtimeReady = false;
  Future<void> _settingsRefresh = Future<void>.value();
  Future<void> _sendDispatch = Future<void>.value();
  bool _settingsApplyPending = false;
  bool _preparingRun = false;
  AgentPermissionMode? _activePermissionMode;
  AgentSettings? _activeAgentSettings;
  (ProviderConfig, String, String?)? _routeCache;
  (ProviderConfig, String, String?)? _activeRoute;
  ThinkingLevel? _activeThinkingLevel;
  final _pendingThinking = <Session, Future<void>>{};

  LocalStorageService get _local => ref.read(localStorageServiceProvider);
  AgentChatSessionController get _sessionController => _sessionControllerValue!;
  Future<void> get whenInitialized => ensureInitialized();

  @override
  AgentChatState build() {
    ref.listen<WebAccessConfigState>(webAccessConfigProvider, (_, _) {
      unawaited(_refreshWebAccessTools());
    });
    ref.listen<PromptAssistantConfigState>(promptAssistantConfigProvider, (
      previous,
      next,
    ) {
      _refreshRoute();
    });
    ref.listen<AgentSettingsState>(agentSettingsProvider, (_, _) {
      _queueSettingsRefresh();
    });
    for (final provider in <ProviderListenable<Object?>>[
      fixedTagsNotifierProvider,
      tagLibraryPageNotifierProvider,
      vibeLibraryNotifierProvider,
      preciseRefLibraryNotifierProvider,
    ]) {
      ref.listen(provider, (_, _) {
        unawaited(refreshPendingResourceAvailability());
      });
    }
    ref.onDispose(() {
      _manualCompaction?.abort();
      _autoRetry.requestAbort();
      _sessionControllerValue?.agent?.abort();
      _questionController?.cancel();
      _permissionController?.dispose();
      _sessionControllerValue?.agent?.clearAllQueues();
    });
    if (_initializeImmediately) {
      unawaited(ensureInitialized());
    }
    return const AgentChatState();
  }

  Future<void> ensureInitialized() =>
      _initializing ??= _init(presetSkills: _presetSkills);

  Future<void> _init({List<HarnessSkill>? presetSkills}) async {
    final providedSupportDir = _providedSupportDir;
    if (providedSupportDir != null) {
      _supportDir = providedSupportDir;
    } else {
      try {
        _supportDir = await getApplicationSupportDirectory();
      } catch (e) {
        AppLogger.w('agent chat init failed: $e', 'AgentChat');
        _supportDir = Directory.systemTemp;
      }
      if (!ref.mounted) return;
    }
    final sessionRepository =
        _providedSessionRepo ?? JsonlSessionRepo(_supportDir);
    final resourceDraftStore = AgentChatResourceDraftStore(
      File(
        '${_supportDir.path}${Platform.pathSeparator}agent'
        '${Platform.pathSeparator}resource-drafts-v1.json',
      ),
    );
    final auditSink = JsonlAgentAuditSink(
      File(
        '${_supportDir.path}${Platform.pathSeparator}agent'
        '${Platform.pathSeparator}audit-v1.jsonl',
      ),
    );
    _workspaceDir = await resolveAgentWorkspaceDirectory(
      _supportDir,
      preferred: _providedWorkspaceDir,
      imageProjectDirectory: _resolveCurrentImageProjectDirectory,
    );
    if (!ref.mounted) return;
    _manualInpaintToolbox = ManualInpaintToolbox(
      ref,
      supportDirectory: _supportDir,
      workspaceDir: _workspaceDir.path,
      navigator: () =>
          ref.read(appRouterProvider).routerDelegate.navigatorKey.currentState,
      activeSessionId: () => state.activeSessionId,
      onDraftChanged: _recordManualInpaintDraftUpdate,
    );
    AgentResourceResolver createResourceResolver() => AgentResourceResolver(
      ref,
      loadInpaintDraftImage: _manualInpaintToolbox.loadDraftImage,
    );
    _draftController = AgentChatDraftController(
      resourceStore: resourceDraftStore,
      localStorage: _local,
      readState: () => state,
      writeState: (next) => state = next,
      createResourceResolver: createResourceResolver,
      isMounted: () => ref.mounted,
    );
    _draftControllerInitialized = true;
    _permissionController = AgentToolPermissionController(
      auditSink: auditSink,
      estimateAnlas: _estimatePreparedAnlas,
      describeFileTargets: _describePreparedFileTargets,
      chargeConfirmThreshold: () =>
          ref.read(shareImageSettingsProvider).effectiveHighAnlasCostThreshold,
      onApprovalChanged: (request) {
        if (!ref.mounted) return;
        final boundRequest = request?.bind(
          turnId: _sessionControllerValue?.activeTurnId,
          itemId: 'call:${request.toolCallId}',
        );
        state = request == null
            ? state.copyWith(
                clearApprovalRequest: true,
                workPhase: AgentChatWorkPhase.usingTools,
              )
            : state.copyWith(
                approvalRequest: boundRequest,
                workPhase: AgentChatWorkPhase.awaitingApproval,
              );
      },
      isMounted: () => ref.mounted,
    );
    _questionController = AgentUserQuestionController(
      onChanged: (request) {
        if (!ref.mounted) return;
        state = state.copyWith(
          questionRequest: request,
          clearQuestionRequest: request == null,
        );
      },
    );
    _toolRegistryBuilder = AgentToolRegistryBuilder(
      questionController: _questionController!,
      ref: ref,
      workspaceDir: _workspaceDir.path,
      skills: _skills,
      skillDiagnostics: _skillDiagnostics,
      reloadSkills: reloadSkills,
      generationRuntime: _generationPreparationRuntime,
      queueRuntime: _queueControlRuntime,
      manualInpaintToolbox: _manualInpaintToolbox,
      imageUpscaleToolbox: _imageUpscaleToolbox,
      messages: () =>
          _sessionControllerValue?.agent?.state.messages ?? const [],
      activeSessionId: () => state.activeSessionId,
      isMounted: () => ref.mounted,
    );
    _sessionControllerValue = AgentChatSessionController(
      repository: sessionRepository,
      localStorage: _local,
      draftController: _draftController,
      workspaceDir: _workspaceDir.path,
      buildAgent: _buildAgent,
      buildSystemPrompt: _buildSystemPrompt,
      reasoningFormatIdFor: (model) {
        if (!ref.mounted) return null;
        final providers = ref.read(promptAssistantConfigProvider).providers;
        return providers
            .where((p) => p.id == model.provider)
            .firstOrNull
            ?.modelReasoningFormatIds[model.id];
      },
      readState: () => state,
      writeState: (next) => state = next,
      isMounted: () => ref.mounted,
    );
    _eventController = AgentChatEventController(
      sessionController: _sessionController,
      permissionController: _permissionController!,
      autoRetry: _autoRetry,
      readState: () => state,
      writeState: (next) => state = next,
      isMounted: () => ref.mounted,
    );

    _usesPresetSkills = presetSkills != null;
    if (presetSkills != null) {
      for (final skill in presetSkills) {
        _skills[skill.name] = skill;
      }
    } else {
      await _loadSkillsFromDisk();
      if (!ref.mounted) return;
    }

    _client = AgentApiClient(
      ref.read(promptAssistantDioProvider),
      reasoningRejectionHint: () => lookupAppLocalizations(
        ref.read(localeNotifierProvider),
      ).promptAssistant_reasoningRejectedHint,
    );
    _runtimeReady = true;
    _refreshRoute();
    await _sessionController.restoreLastSession();
    if (!ref.mounted) return;
    _refreshRoute();
    state = state.copyWith(
      initialized: true,
      skills: _skills.values.toList(growable: false),
    );
  }

  Future<Agent> _buildAgent() async {
    final permissionMode = ref
        .read(agentSettingsProvider)
        .settings
        .chat
        .permissionMode;
    final fullAccess = permissionMode.grantsFullAccess;
    final capability = _modelCapability(_routeCache);
    final agent = Agent(
      AgentOptions(
        streamFn: _streamFn,
        initialSystemPrompt: await _buildSystemPrompt(),
        initialModel: capability.model,
        // 提示词工具（含 read_skill）+ 只读文件工具 + 生成/反推/队列工具
        // + 标签检索工具。
        initialTools: _buildTools(fullAccess: fullAccess),
        convertToLlm: (messages) async => harnessConvertToLlm(messages),
        transformContext: (messages, signal) async =>
            (await _compactContext(messages, signal)).messages,
        beforeToolCall: _beforeToolCall,
        toolExecution: ToolExecutionMode.sequential,
      ),
    );
    agent.subscribe(_handleEvent);
    return agent;
  }

  Future<BeforeToolCallResult?> _beforeToolCall(
    BeforeToolCallContext context,
    AbortSignal? signal,
  ) => _permissionController!.beforeToolCall(context, signal);

  bool resolveToolApproval(String toolCallId, bool approved) =>
      _permissionController?.resolveApproval(toolCallId, approved) ?? false;

  Future<void> setPermissionMode(AgentPermissionMode mode) async {
    if (!canManageAgentChatSessions(state)) {
      return;
    }
    await ref.read(agentSettingsProvider.notifier).setPermissionMode(mode);
    await _settingsRefresh;
  }

  List<AgentTool> _buildTools({required bool fullAccess}) {
    final permissionMode =
        _activePermissionMode ??
        ref.read(agentSettingsProvider).settings.chat.permissionMode;
    final registry = _toolRegistryBuilder.build(
      fullAccess: fullAccess,
      permissionMode: permissionMode,
    );
    _permissionController!.configure(registry);
    return registry.tools;
  }

  Future<void> _refreshWebAccessTools() async {
    if (_runActive) {
      _queueSettingsRefresh();
      return;
    }
    final agent = _sessionControllerValue?.agent;
    if (agent == null) return;
    final mode = ref.read(agentSettingsProvider).settings.chat.permissionMode;
    agent.state.tools = _buildTools(fullAccess: mode.grantsFullAccess);
    agent.setSystemPrompt(await _buildSystemPrompt());
  }

  Future<void> _loadSkillsFromDisk({
    Map<String, bool>? skillEnabledOverrides,
  }) async {
    try {
      final loaded = await _scanCurrentSkills(
        skillEnabledOverrides: skillEnabledOverrides,
      );
      if (!ref.mounted) return;
      _skills.clear();
      _skillDiagnostics
        ..clear()
        ..addAll([for (final item in loaded.diagnostics) item.diagnostic]);
      _skills.addAll(loaded.enabledSkillMap());
    } catch (e) {
      AppLogger.w('agent skills load failed: $e', 'AgentChat');
    }
  }

  Future<SkillCatalogSnapshot> _scanCurrentSkills({
    Map<String, bool>? skillEnabledOverrides,
  }) async {
    final resolvedOverrides =
        skillEnabledOverrides ??
        ref.read(agentSettingsProvider).settings.skillEnabledOverrides;
    Directory? skillWorkspace = _providedWorkspaceDir;
    if (_providedWorkspaceDir == null) {
      try {
        skillWorkspace = await _resolveCurrentImageProjectDirectory();
      } catch (error) {
        AppLogger.w(
          'resolve current image project for Skills failed: $error',
          'AgentChat',
        );
      }
    }
    return const SkillCatalogService().scan(
      roots: SkillCatalogService.roots(
        workspaceDirectory: skillWorkspace,
        supportDirectory: _supportDir,
        environment: _skillEnvironment,
      ),
      skillEnabledOverrides: resolvedOverrides,
    );
  }

  Future<Directory?> _resolveCurrentImageProjectDirectory() {
    final resolver = _imageProjectDirectoryResolver;
    return resolver != null
        ? resolver()
        : resolveCurrentImageProjectDirectory();
  }

  Future<int> reloadSkills() async {
    await ensureInitialized();
    if (!_usesPresetSkills) {
      await _loadSkillsFromDisk(
        skillEnabledOverrides: _activeAgentSettings?.skillEnabledOverrides,
      );
    }
    if (!ref.mounted) return _skills.length;
    state = state.copyWith(skills: _skills.values.toList(growable: false));
    final agent = _sessionController.agent;
    if (agent != null) {
      final mode = ref.read(agentSettingsProvider).settings.chat.permissionMode;
      agent.state.tools = _buildTools(fullAccess: mode.grantsFullAccess);
      agent.setSystemPrompt(
        await _buildSystemPrompt(settingsOverride: _activeAgentSettings),
      );
    }
    return _skills.length;
  }

  Future<void> _applyAgentSettings() async {
    if (!ref.mounted) return;
    _settingsApplyPending = true;
    if (!_runtimeReady || _runActive) return;
    if (!_usesPresetSkills) await _loadSkillsFromDisk();
    if (!ref.mounted) return;
    _refreshRoute();
    final agent = _sessionControllerValue?.agent;
    if (agent != null) {
      final mode = ref.read(agentSettingsProvider).settings.chat.permissionMode;
      agent.state.tools = _buildTools(fullAccess: mode.grantsFullAccess);
      agent.setSystemPrompt(await _buildSystemPrompt());
    }
    if (ref.mounted) {
      state = state.copyWith(skills: _skills.values.toList(growable: false));
    }
    _settingsApplyPending = false;
  }

  bool get _runActive =>
      _preparingRun || state.status == AgentChatRunStatus.running;

  void _queueSettingsRefresh() {
    if (!ref.mounted) return;
    _settingsApplyPending = true;
    _settingsRefresh = _settingsRefresh
        .catchError((Object error) {
          AppLogger.w('agent settings refresh failed: $error', 'AgentChat');
        })
        .then((_) async {
          if (!ref.mounted) return;
          await _applyAgentSettings();
        });
  }

  /// 代理 compaction：上下文超阈值时折叠旧消息为摘要消息
  /// （消息空间实现。
  /// [force] 为 true 时跳过 token 阈值检查，供用户手动压缩。
  Future<({List<AgentMessage> messages, AgentChatCompactionOutcome outcome})>
  _compactContext(
    List<AgentMessage> messages,
    AbortSignal? signal, {
    bool force = false,
  }) async {
    ({List<AgentMessage> messages, AgentChatCompactionOutcome outcome}) skip(
      AgentChatCompactionSkipReason reason,
    ) => (messages: messages, outcome: AgentChatCompactionSkipped(reason));

    try {
      final route = _activeRoute ?? _routeCache ?? _resolveRoute();
      final session = _sessionController.session;
      if (route == null || session == null) {
        return skip(AgentChatCompactionSkipReason.unavailable);
      }
      final contextWindow = _modelCapability(route).model.contextWindow;
      if (contextWindow <= 0) {
        return skip(AgentChatCompactionSkipReason.unavailable);
      }
      const settings = defaultCompactionSettings;
      // 自动压缩不值得为极短会话去查询整条分支；手动触发由下面的真实谓词判定。
      if (!force && messages.length <= 8) {
        return skip(AgentChatCompactionSkipReason.nothingToCompact);
      }
      final estimate = estimateContextTokens(messages);
      if (!force && !shouldCompact(estimate.tokens, contextWindow, settings)) {
        return skip(AgentChatCompactionSkipReason.nothingToCompact);
      }

      state = state.copyWith(compacting: true);
      final entries = await session.findEntriesOnBranch(
        const session_types.EntryQuery(
          order: session_types.EntryOrder.oldestFirst,
        ),
      );
      final prep = prepareCompaction(entries, settings);
      final preparation = prep.valueOrNull;
      // prepareCompaction 对「全部历史都在保留窗口内」仍返回一份空 preparation，
      // 而 compact 会拿空列表去请求摘要并用结果覆盖上下文，必须在此挡掉。
      if (preparation == null || !_hasSummarizableHistory(preparation)) {
        state = state.copyWith(compacting: false);
        return skip(AgentChatCompactionSkipReason.nothingToCompact);
      }
      final compaction = compact(
        preparation,
        _completeSimple,
        Model(
          id: route.$2,
          name: route.$2,
          api: route.$1.protocol.name,
          provider: route.$1.id,
          contextWindow: contextWindow,
        ),
        signal: signal,
      );
      final result = await compaction.onError<CompactionError>(
        (error, _) => err(error),
      );
      final compactResult = result.valueOrNull;
      // 摘要已返回也不写入：停止后不能再改动会话。
      if (signal?.aborted == true) {
        state = state.copyWith(compacting: false);
        return (
          messages: messages,
          outcome: const AgentChatCompactionCancelled(),
        );
      }
      if (compactResult == null) {
        state = state.copyWith(compacting: false);
        final error = result.errorOrNull;
        return (
          messages: messages,
          outcome: AgentChatCompactionFailed(
            error == null ? '' : error.message,
          ),
        );
      }

      final compressed = await _sessionController.recordCompaction(
        session,
        compactResult,
        summarizedEntries: entries.length,
      );
      messages
        ..clear()
        ..addAll(compressed);
      return (
        messages: messages,
        outcome: _publishCompaction(compressed, compactResult, contextWindow),
      );
    } catch (e) {
      AppLogger.w('agent compaction skipped: $e', 'AgentChat');
      state = state.copyWith(compacting: false);
      return (messages: messages, outcome: AgentChatCompactionFailed('$e'));
    }
  }

  AgentChatCompactionDone _publishCompaction(
    List<AgentMessage> compressed,
    CompactResult result,
    int contextWindow,
  ) {
    if (result.usage != null) {
      _sessionController.totalUsage =
          _sessionController.totalUsage + result.usage!;
    }
    final contextUsage = resolveAgentContextUsage(
      compressed,
      contextWindow: contextWindow,
    );
    state = state.copyWith(
      compacting: false,
      messages: List.of(compressed),
      totalUsage: _sessionController.totalUsage,
      lastRequestUsage: result.usage,
      clearLastRequestUsage: result.usage == null,
      contextUsage: contextUsage,
    );
    return AgentChatCompactionDone(
      tokensBefore: result.tokensBefore,
      tokensAfter: contextUsage.tokens ?? result.tokensBefore,
    );
  }

  RetryCallbacks _compactionRetryCallbacks(String Function() displayError) =>
      RetryCallbacks(
        onRetryScheduled: (attempt, maxAttempts, delayMs, _) {
          if (!ref.mounted) return;
          state = state.copyWith(
            retryStatus: AgentChatRetryStatus(
              attempt: attempt,
              maxAttempts: maxAttempts,
              errorMessage: displayError(),
              resumesAtMs: DateTime.now().millisecondsSinceEpoch + delayMs,
            ),
          );
        },
        onRetryAttemptStart: () {
          if (ref.mounted) state = state.copyWith(clearRetryStatus: true);
        },
        onRetryFinished: (success, attempt, finalError) {
          if (ref.mounted) state = state.copyWith(clearRetryStatus: true);
        },
      );

  /// compaction 是否真有历史要折叠。
  bool _hasSummarizableHistory(CompactionPreparation preparation) =>
      preparation.messagesToSummarize.isNotEmpty ||
      (preparation.isSplitTurn && preparation.turnPrefixMessages.isNotEmpty);

  /// completeSimple：经 StreamFn 收敛的一次性调用。
  Future<AssistantMessage> _completeSimple(
    Model model,
    Context context, [
    SimpleStreamOptions? options,
  ]) async {
    // 摘要重试沿用 Harness 策略，退避和最终失败仍显示完整的错误提示。
    late AssistantMessage displayMessage;
    final message = await retryAssistantCall(
      () async {
        displayMessage = await completeSimpleViaStreamFn(
          _streamFn,
          model,
          context,
          options,
        );
        if (isReasoningRejection(displayMessage)) {
          throw CompactionError(
            CompactionErrorCode.summarizationFailed,
            'Summarization failed: ${displayMessage.errorMessage}',
          );
        }
        return agentMessageForRetry(displayMessage);
      },
      _autoRetry.policy,
      options?.signal,
      _compactionRetryCallbacks(() => displayMessage.errorMessage!),
    );
    return message.stopReason == StopReason.error ? displayMessage : message;
  }

  /// StreamFn：解析路由 → 线请求 → 适配器流 → 桥接。
  AssistantMessageEventStream _streamFn(
    Model model,
    Context context, [
    SimpleStreamOptions? options,
  ]) {
    // Pi passes the aborted run signal into the next response boundary after
    // an interrupted tool. Do not create a fresh transport request for it.
    if (options?.signal case final AbortSignal signal when signal.aborted) {
      return _errorStream('aborted', stopReason: StopReason.aborted);
    }
    try {
      final route = _activeRoute ?? _routeCache;
      if (route == null) {
        return _errorStream('No LLM provider configured for chat.');
      }
      final capability = _modelCapability(route);
      final selected = _activeRoute == null
          ? state.thinkingLevel
          : _activeThinkingLevel;
      final reasoning = capability.resolveReasoningRequest(
        options?.reasoning ??
            (selected == ThinkingLevel.off ? ThinkingLevel.off.name : null),
      );
      final request = AgentChatRequest(
        sessionId: 'agent_chat',
        provider: route.$1,
        model: route.$2,
        systemPrompt: context.systemPrompt,
        messages: List.unmodifiable(context.messages),
        tools: [
          for (final tool in context.tools ?? const <Tool>[])
            Tool(
              name: tool.name,
              description: tool.description,
              parameters: Map.unmodifiable(
                Map<String, dynamic>.from(tool.parameters),
              ),
            ),
        ],
        apiKey: route.$3,
        maxOutputTokens: _clampMaxOutputTokens(
          capability,
          context.messages,
          options?.maxTokens,
        ),
        modelMaxOutputTokens: capability.metadata.maxOutputTokens,
        reasoning: reasoning?.enabled == true ? options?.reasoning : null,
        reasoningRequest: reasoning,
      );
      final wireEvents =
          _completeRequest?.call(request) ?? _client.complete(request);
      final signal = options?.signal;
      if (signal is AbortSignal) {
        signal.addListener((_) => _client.cancel('agent_chat'));
      }
      return agentWireEventStream(
        wireEvents,
        provider: request.provider.id,
        model: request.model,
      );
    } catch (e) {
      return _errorStream(e.toString());
    }
  }

  static int? _clampMaxOutputTokens(
    AgentChatModelCapability capability,
    List<Message> messages,
    int? requested,
  ) {
    final modelMax = capability.metadata.maxOutputTokens;
    if (requested == null && modelMax <= 0) return null;

    var result = requested ?? modelMax;
    if (modelMax > 0 && result > modelMax) result = modelMax;

    final contextWindow = capability.metadata.contextWindow;
    if (contextWindow > 0) {
      // Mirrors Pi 1.6.0 simple-options.ts clampMaxTokensToContext (#10497).
      const contextSafetyTokens = 4096;
      const contextSafetyRatio = 0.15;
      const minOutputWithRatioMargin = 32768;
      final input = estimateContextTokens(messages).tokens;
      final ratioMargin = (input * contextSafetyRatio).ceil();
      final margin = ratioMargin > contextSafetyTokens
          ? ratioMargin
          : contextSafetyTokens;
      var room = contextWindow - input - margin;
      if (room < minOutputWithRatioMargin) {
        final fixedRoom = contextWindow - input - contextSafetyTokens;
        room = fixedRoom < minOutputWithRatioMargin
            ? fixedRoom
            : minOutputWithRatioMargin;
      }
      final contextMax = room < 1 ? 1 : room;
      if (result > contextMax) result = contextMax;
    }
    return result < 1 ? 1 : result;
  }

  static AssistantMessageEventStream _errorStream(
    String message, {
    StopReason stopReason = StopReason.error,
  }) {
    final stream = EventStream<AssistantMessageEvent, AssistantMessage>();
    final failure = AssistantMessage(
      content: const [],
      stopReason: stopReason,
      errorMessage: message,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );
    scheduleMicrotask(() {
      stream.push(AmStart(partial: failure));
      stream.push(AmError(partial: failure, error: message));
      stream.end(failure);
    });
    return stream;
  }

  (ProviderConfig, String, String?)? _resolveRoute() {
    final config = ref.read(promptAssistantConfigProvider);
    final enabled = config.providers.where((p) => p.enabled).toList();
    if (enabled.isEmpty) {
      return null;
    }
    final modelReference = ref
        .read(agentSettingsProvider)
        .settings
        .chat
        .modelReference;
    if (!modelReference.isConfigured) return null;
    final provider = enabled
        .where((item) => item.id == modelReference.providerId)
        .firstOrNull;
    if (provider == null) return null;
    final models = config.modelsForProviderTask(
      providerId: provider.id,
      taskType: AssistantTaskType.chat,
    );
    final model = modelReference.model.trim();
    if (!models.any((item) => !item.isPlaceholder && item.name == model)) {
      return null;
    }
    return (provider, model, null);
  }

  String _routeLabel((ProviderConfig, String, String?) route) {
    final (provider, model, _) = route;
    final name =
        AssistantModelCatalog.catalogDisplayName(
          provider: provider,
          model: model,
        ) ??
        model;
    return '${provider.name} / $name';
  }

  AgentChatModelCapability _modelCapability(
    (ProviderConfig, String, String?)? route,
  ) {
    if (route == null) return AgentChatModelCapability.unavailable;
    return AgentChatModelCapability.resolve(
      route.$1,
      route.$2,
      contextWindowOverride: _contextWindowOverride(route),
    );
  }

  int? _contextWindowOverride((ProviderConfig, String, String?) route) => ref
      .read(agentSettingsProvider)
      .settings
      .chat
      .contextWindowOverrideFor(route.$1.id, route.$2);

  Future<String> _buildSystemPrompt({
    String? customInstructionsOverride,
    AgentSystemPromptMode? modeOverride,
    Iterable<HarnessSkill>? skillsOverride,
    AgentSettings? settingsOverride,
  }) async {
    // Provider state must be captured before the API-key await because the
    // owning container may be disposed while secure storage is responding.
    final agentSettings =
        settingsOverride ?? ref.read(agentSettingsProvider).settings;
    // 路由缓存 + API Key 解析（短期 token 每次运行刷新）。
    final route = _activeRoute ?? _routeCache ?? _resolveRoute();
    if (route != null) {
      final apiKey = await ref
          .read(promptAssistantConfigProvider.notifier)
          .getProviderApiKey(route.$1.id);
      final resolvedRoute = (route.$1, route.$2, apiKey);
      if (_activeRoute == route) {
        _activeRoute = resolvedRoute;
      } else if (_routeCache == route) {
        _routeCache = resolvedRoute;
      }
    }
    final skillBlock = formatSkillsForSystemPrompt(
      (skillsOverride ?? _skills.values).toList(growable: false),
    );
    return buildAgentSystemPrompt(
      workspacePath: _workspaceDir.path,
      webAccessEnabled: agentSettings.chat.webAccessEnabled,
      skillBlock: skillBlock,
      customInstructions: agentSettings.chat.behaviorInstructions(
        customPromptOverride: customInstructionsOverride,
        modeOverride: modeOverride,
      ),
      mode: modeOverride ?? agentSettings.chat.systemPromptMode,
    );
  }

  Future<String> buildSystemPromptPreview({
    String? customInstructions,
    AgentSystemPromptMode? mode,
  }) async {
    await ensureInitialized();
    await _settingsRefresh;
    final previewSkills = _usesPresetSkills
        ? _skills.values
        : (await _scanCurrentSkills()).enabledSkillMap().values;
    return _buildSystemPrompt(
      customInstructionsOverride: customInstructions,
      modeOverride: mode,
      skillsOverride: previewSkills,
    );
  }

  void _refreshRoute() {
    if (!ref.mounted) return;
    _routeCache = _resolveRoute();
    if (_routeCache == null) {
      final hasProvider = ref
          .read(promptAssistantConfigProvider)
          .providers
          .any((p) => p.enabled);
      state = state.copyWith(
        routeReady: false,
        routeLabel: '',
        routeError: hasProvider
            ? 'The chat task has no usable model. Pick a model in Settings.'
            : 'No LLM provider configured. Add one in Settings > '
                  'Integrations.',
        contextUsage: resolveAgentContextUsage(
          _sessionControllerValue?.agent?.state.messages ?? state.messages,
          contextWindow: null,
        ),
        availableThinkingLevels: const [],
      );
      return;
    }
    final capability = _modelCapability(_routeCache);
    final metadata = capability.metadata;
    final currentLevel = metadata.visibleChatLevel(
      _sessionControllerValue?.thinkingLevelFor(capability.model),
    );
    final agent = _sessionControllerValue?.agent;
    if (agent != null && _activeRoute == null) {
      agent.state.model = capability.model;
      agent.state.thinkingLevel = currentLevel ?? ThinkingLevel.off;
    }
    state = state.copyWith(
      routeReady: true,
      routeLabel: _routeLabel(_routeCache!),
      routeError: '',
      contextUsage: resolveAgentContextUsage(
        _sessionControllerValue?.agent?.state.messages ?? state.messages,
        contextWindow: capability.model.contextWindow,
      ),
      availableThinkingLevels: metadata.chatThinkingLevels,
      thinkingLevel: currentLevel,
      useModelDefault: currentLevel == null,
    );
  }

  Future<void> setThinkingLevel(ThinkingLevel? level) async {
    if (!canManageAgentChatSessions(state) ||
        !state.availableThinkingLevels.contains(level)) {
      return;
    }
    final session = _sessionControllerValue?.session;
    if (session == null) return;
    final route = _routeCache!;
    final capability = _modelCapability(route);
    final previous = _pendingThinking[session];
    final write = () async {
      await previous;
      if (!ref.mounted || !identical(_sessionController.session, session)) {
        return;
      }
      final format = capability.metadata.quickFormat;
      if ((format == null || level == null) &&
          _sessionController.thinkingLevelFor(capability.model) == level) {
        return;
      }
      var formatId = route.$1.modelReasoningFormatIds[route.$2];
      if (format != null && level != null) {
        formatId = await ref
            .read(promptAssistantConfigProvider.notifier)
            .setModelReasoningFormat(route.$1.id, route.$2, format);
        if (formatId == null) return;
      }
      await _sessionController.recordThinkingLevel(
        session,
        capability.model,
        level == null ? null : (level: level, formatId: formatId),
      );
      if (ref.mounted) _refreshRoute();
    }();
    _pendingThinking[session] = write;
    try {
      await write;
    } finally {
      if (identical(_pendingThinking[session], write)) {
        _pendingThinking.remove(session);
      }
    }
  }

  // -------------------------------------------------------------------------
  // 会话管理
  // -------------------------------------------------------------------------

  Future<int?> _estimatePreparedAnlas(
    String toolName,
    Map<String, dynamic> args,
  ) => estimatePreparedAnlas(
    toolName,
    args,
    generationRuntime: _generationPreparationRuntime,
    queueRuntime: _queueControlRuntime,
    manualInpaintToolbox: _manualInpaintToolbox,
    imageUpscaleToolbox: _imageUpscaleToolbox,
    freshBilling: () =>
        ref.read(subscriptionNotifierProvider.notifier).freshBillingView(),
  );

  List<String> _describePreparedFileTargets(
    String toolName,
    Map<String, dynamic> args,
  ) => preparedFileTargets(
    toolName,
    args,
    generationRuntime: _generationPreparationRuntime,
  );

  Future<void> addPendingResource(AgentChatResourceReference reference) async {
    await ensureInitialized();
    await _draftController.addPendingResource(reference);
  }

  Future<void> removePendingResource(int index) {
    if (!_draftControllerInitialized) return Future<void>.value();
    return _draftController.removePendingResource(index);
  }

  Future<void> clearPendingResources() {
    if (!_draftControllerInitialized) return Future<void>.value();
    return _draftController.clearPendingResources();
  }

  void setComposerText(String value) {
    if (!_draftControllerInitialized) {
      if (value != state.composerText) {
        state = state.copyWith(composerText: value);
      }
      return;
    }
    _draftController.setComposerText(value);
  }

  Future<void> clearComposerText() {
    if (!_draftControllerInitialized) {
      state = state.copyWith(composerText: '');
      return Future<void>.value();
    }
    return _draftController.clearComposerText();
  }

  Future<void> refreshPendingResourceAvailability() {
    if (!_draftControllerInitialized) {
      if (ref.mounted && state.unavailableResourceKeys.isNotEmpty) {
        state = state.copyWith(unavailableResourceKeys: const {});
      }
      return Future<void>.value();
    }
    return _draftController.refreshPendingResourceAvailability();
  }

  Future<bool> validatePendingResourcesForSend() {
    if (!_draftControllerInitialized) return Future<bool>.value(true);
    return _draftController.validatePendingResourcesForSend();
  }

  Future<void> _recordManualInpaintDraftUpdate(
    String ownerSessionId,
    InpaintDraft draft,
  ) => _sessionController.recordManualInpaintDraftUpdate(ownerSessionId, draft);

  Future<ResolvedAgentResource?> resolveResourcePreview(
    AgentChatResourceReference reference,
  ) async {
    await ensureInitialized();
    return _draftController.resolveResourcePreview(reference);
  }

  Future<void> newSession() async {
    await ensureInitialized();
    await _pendingThinking[_sessionController.session];
    final route = _routeCache;
    final inheritedThinkingLevel = state.thinkingLevel;
    await _sessionController.newSession();
    _refreshRoute();
    final next = _routeCache;
    if (inheritedThinkingLevel == null ||
        route == null ||
        next == null ||
        route.$1.id != next.$1.id ||
        route.$2 != next.$2) {
      return;
    }
    final model = route.$2;
    final metadata = _modelCapability(next).metadata;
    if (next.$1.modelReasoningFormatIds[model] ==
            route.$1.modelReasoningFormatIds[model] &&
        metadata.visibleChatLevel(inheritedThinkingLevel) != null &&
        state.thinkingLevel != inheritedThinkingLevel) {
      await setThinkingLevel(inheritedThinkingLevel);
    }
  }

  Future<void> switchSession(String sessionId) async {
    await ensureInitialized();
    await _pendingThinking[_sessionController.session];
    await _sessionController.switchSession(sessionId);
    _refreshRoute();
  }

  /// 将主分支回退到最后一条用户消息之前，并返回该消息供输入框恢复。
  ///
  /// 原条目仍保留在会话树中，只移动 main lane 指针；后续发送会从回退点
  /// 建立新分支，与 `/rewind` 的语义一致。
  Future<UserMessage?> rewindLastUserMessage() async {
    await ensureInitialized();
    await _pendingThinking[_sessionController.session];
    final message = await _sessionController.rewindLastUserMessage();
    _refreshRoute();
    return message;
  }

  Future<void> loadEarlierHistory() async {
    await ensureInitialized();
    return _sessionController.loadEarlierHistory();
  }

  /// 删除指定会话；删除当前会话时自动切到最近剩余会话（无则新建）。
  Future<void> deleteSession(String sessionId) async {
    await ensureInitialized();
    await _sessionController.deleteSession(sessionId);
    _refreshRoute();
  }

  /// 重命名会话（持久化 name 记录，列表即时刷新）。
  Future<void> renameSession(String sessionId, String name) async {
    await ensureInitialized();
    return _sessionController.renameSession(sessionId, name);
  }

  /// 切换聊天模型：写入 chat 任务路由并持久化，随后刷新本地路由缓存。
  Future<void> selectChatModel(String providerId, String model) async {
    if (!canManageAgentChatSessions(state) ||
        providerId.isEmpty ||
        model.isEmpty) {
      return;
    }
    final config = ref.read(promptAssistantConfigProvider);
    if (!config.providers.any((p) => p.id == providerId && p.enabled)) {
      return;
    }
    await ref
        .read(agentSettingsProvider.notifier)
        .setModelReference(
          AgentModelReference(providerId: providerId, model: model),
        );
    await _settingsRefresh;
    _refreshRoute();
  }

  // -------------------------------------------------------------------------
  // 运行
  // -------------------------------------------------------------------------

  /// 发送一条用户消息；[images] 为可选的内联图片附件（base64）。
  Future<void> send(String text, {List<ImageContent>? images}) async {
    final trimmed = text.trim();
    final hasImages = images != null && images.isNotEmpty;
    if (trimmed.isEmpty && !hasImages) {
      return;
    }
    final message = _buildUserMessage(trimmed, hasImages ? images : null);
    await _sendMessage(message);
  }

  /// 发送已按输入位置排列的文本与图片内容块。
  Future<bool> sendContent(
    List<UserContent> content, {
    bool followUp = false,
    Future<void> Function()? onAccepted,
  }) async {
    final normalized = <UserContent>[
      for (final block in content)
        if (block is! UserTextContent || block.text.trim().isNotEmpty) block,
    ];
    if (normalized.isEmpty) {
      return false;
    }
    return _sendMessage(
      UserMessage(content: normalized),
      followUp: followUp,
      onAccepted: onAccepted,
    );
  }

  Future<bool> prepareEditedSend() async {
    if (state.sessionTransitioning || _runActive) return false;
    await ensureInitialized();
    if (state.sessionTransitioning || _runActive) return false;
    if (!await validatePendingResourcesForSend()) return false;
    await _settingsRefresh;
    if (_settingsApplyPending) await _applyAgentSettings();
    _refreshRoute();
    return state.routeReady && _sessionController.agent != null;
  }

  session_types.MessageEntry? get lastVisibleUserEntry =>
      _sessionController.lastVisibleUserEntry;

  Future<AgentChatRewindCheckpoint?> beginEditedMessageRewind(
    String entryId,
  ) => _beginLastMessageRewind(expectedEntryId: entryId);

  Future<AgentChatRewindCheckpoint?> _beginLastMessageRewind({
    String? expectedEntryId,
  }) async {
    await ensureInitialized();
    await _pendingThinking[_sessionController.session];
    final route = _routeCache;
    final level = state.thinkingLevel;
    final checkpoint = await _sessionController.beginRewindLastUserMessage(
      expectedEntryId: expectedEntryId,
      keepThinkingSelection: route == null
          ? null
          : (
              _modelCapability(route).model,
              level == null
                  ? null
                  : (
                      level: level,
                      formatId: route.$1.modelReasoningFormatIds[route.$2],
                    ),
            ),
    );
    _refreshRoute();
    return checkpoint;
  }

  Future<void> restoreEditedMessageRewind(
    AgentChatRewindCheckpoint checkpoint,
  ) async {
    await ensureInitialized();
    await _sessionController.restoreRewindCheckpoint(checkpoint);
    _refreshRoute();
  }

  Future<void> retryLastMessage() async {
    if (!await prepareEditedSend()) return;
    final checkpoint = await _beginLastMessageRewind();
    if (checkpoint == null || !ref.mounted) return;
    var accepted = false;
    final sent = await sendContent(
      checkpoint.message.content,
      onAccepted: () async => accepted = true,
    );
    if (!accepted && !sent && ref.mounted) {
      await restoreEditedMessageRewind(checkpoint);
    }
  }

  /// 开头 `/名称` 命中的已启用技能。解析放在发送这一刻，才能保证用的是与
  /// 当前工具注册表同一份 `_skills`；重试重发同一条文本时也会重新命中。
  HarnessSkill? _invokedSkill(UserMessage message) {
    final token = parseLeadingSlashToken(message.text);
    if (token == null) return null;
    // 键是技能目录名的原始大小写，菜单也原样插入，所以两边都折叠后再比。
    final wanted = token.name.toLowerCase();
    for (final entry in _skills.entries) {
      if (entry.key.toLowerCase() == wanted) return entry.value;
    }
    return null;
  }

  Future<bool> _sendMessage(
    UserMessage message, {
    bool followUp = false,
    Future<void> Function()? onAccepted,
  }) async {
    if (state.sessionTransitioning) {
      return false;
    }
    await ensureInitialized();
    var attachedResources = const <AgentChatResourceReference>[];
    return _dispatchPrompt(
      compose: () async {
        if (state.sessionTransitioning) return null;
        final dispatchSessionId = state.activeSessionId;
        if (!await validatePendingResourcesForSend()) return null;
        await _pendingThinking[_sessionController.session];
        if (state.sessionTransitioning ||
            state.activeSessionId != dispatchSessionId) {
          return null;
        }
        attachedResources = List.of(state.pendingResources);
        final invokedSkill = _invokedSkill(message);
        return attachedResources.isEmpty && invokedSkill == null
            ? message
            : _draftController.promptEnvelope(
                message,
                references: attachedResources,
                skill: invokedSkill,
              );
      },
      followUp: followUp,
      onAccepted: () async {
        await _draftController.consumePendingResources(attachedResources);
        await onAccepted?.call();
      },
    );
  }

  /// 逐条派发：前一条启动运行或进入排队后才轮到下一条。
  Future<bool> _dispatchPrompt({
    required Future<AgentMessage?> Function() compose,
    required bool followUp,
    required Future<void> Function() onAccepted,
  }) async {
    final previousDispatch = _sendDispatch;
    final dispatchDone = Completer<void>();
    _sendDispatch = dispatchDone.future;
    Future<void>? run;
    Agent? runAgent;
    var ownsRun = false;
    Future<void> Function()? releaseForeground;

    try {
      await previousDispatch;
      final promptMessage = await compose();
      if (promptMessage == null) return false;
      final agent = _sessionController.agent;
      if (agent == null) {
        state = state.copyWith(
          error: 'Agent chat is still initializing. Try again in a moment.',
        );
        return false;
      }
      if (_runActive || _manualCompaction != null) {
        await _queuePrompt(agent, promptMessage, followUp: followUp);
        await onAccepted();
        return true;
      }

      ownsRun = true;
      if (!await _beginRun()) return false;
      final agentSettings = ref.read(agentSettingsProvider).settings;
      final permissionMode = agentSettings.chat.permissionMode;
      _activeAgentSettings = agentSettings;
      _activePermissionMode = permissionMode;
      _activeRoute = _routeCache;
      _activeThinkingLevel = state.thinkingLevel;
      agent.state.model = _modelCapability(_activeRoute).model;
      agent.state.thinkingLevel = _activeThinkingLevel ?? ThinkingLevel.off;
      releaseForeground = await ref
          .read(androidForegroundTaskServiceProvider)
          .acquire();
      agent.state.tools = _buildTools(
        fullAccess: permissionMode.grantsFullAccess,
      );
      agent.setSystemPrompt(
        await _buildSystemPrompt(settingsOverride: agentSettings),
      );
      final launch = await _openRun(agent, promptMessage);
      run = launch();
      runAgent = agent;
      _preparingRun = false;
      await onAccepted();
    } catch (e, stackTrace) {
      _preparingRun = false;
      AppLogger.e('Agent dispatch failed', e, stackTrace, 'AgentChat');
      if (ownsRun && run == null) {
        _activePermissionMode = null;
        _activeAgentSettings = null;
        _activeRoute = null;
        state = state.copyWith(
          status: AgentChatRunStatus.idle,
          workPhase: AgentChatWorkPhase.idle,
        );
      }
      state = state.copyWith(error: e.toString());
      if (ownsRun && run == null && _settingsApplyPending) {
        _queueSettingsRefresh();
      }
    } finally {
      if (run == null) await _releaseForegroundTask(releaseForeground);
      if (!dispatchDone.isCompleted) dispatchDone.complete();
    }

    if (run == null || runAgent == null) return false;
    return _superviseRun(runAgent, run, releaseForeground);
  }

  /// 占住运行状态并应用积压的设置；没有可用模型时退回空闲。
  Future<bool> _beginRun() async {
    _preparingRun = true;
    _autoRetry.beginRun();
    state = state.copyWith(
      status: AgentChatRunStatus.running,
      error: '',
      activities: const [],
      clearStreamingMessage: true,
      workPhase: AgentChatWorkPhase.preparing,
    );
    await _settingsRefresh;
    if (_settingsApplyPending) await _applyAgentSettings();
    _refreshRoute();
    if (state.routeReady) return true;
    _preparingRun = false;
    state = state.copyWith(
      status: AgentChatRunStatus.idle,
      error: state.routeError.isNotEmpty
          ? state.routeError
          : 'No LLM provider configured. Open Settings to add one.',
      workPhase: AgentChatWorkPhase.idle,
    );
    return false;
  }

  /// 排队记录归属于运行中的 operation；手动压缩期间没有运行，只留在内存里。
  Future<void> _queuePrompt(
    Agent agent,
    AgentMessage promptMessage, {
    required bool followUp,
  }) async {
    if (!_runActive) {
      _holdPrompt(agent, promptMessage, followUp: followUp);
      return;
    }
    await _sessionController.acceptQueuedPrompt(
      promptMessage,
      followUp
          ? session_types.QueueKind.followUp
          : session_types.QueueKind.steer,
      enqueue: () => _holdPrompt(agent, promptMessage, followUp: followUp),
    );
  }

  void _holdPrompt(
    Agent agent,
    AgentMessage promptMessage, {
    required bool followUp,
  }) {
    if (followUp) {
      agent.followUp(promptMessage);
    } else {
      agent.steer(promptMessage);
    }
    state = state.copyWith(queuedMessages: _queuedMessages(agent));
  }

  /// 压缩期间收下的消息已经离开输入框，压缩无论成败都要接着发出。
  void _sendHeldPrompts(Agent agent) {
    final held = _queuedMessages(agent);
    agent.clearAllQueues();
    for (final queued in held) {
      unawaited(_sendHeldPrompt(agent, queued));
    }
  }

  Future<void> _sendHeldPrompt(Agent agent, AgentQueuedMessage held) async {
    final followUp = held.kind == AgentQueuedMessageKind.followUp;
    bool ownsSession() =>
        ref.mounted && identical(_sessionController.agent, agent);
    var accepted = false;
    await _dispatchPrompt(
      compose: () async =>
          ownsSession() && !state.sessionTransitioning ? held.message : null,
      followUp: followUp,
      onAccepted: () async => accepted = true,
    );
    // 没能发出就放回排队区，由用户编辑或重发。
    if (!accepted && ownsSession()) {
      _holdPrompt(agent, held.message, followUp: followUp);
    }
  }

  /// 把提示写进会话，返回启动循环的方式；中断过的运行接着原来的 operation。
  Future<Future<void> Function()> _openRun(
    Agent agent,
    AgentMessage promptMessage,
  ) async {
    if (!_sessionController.hasSuspendedRun) {
      _sessionController.prepareRunPrompt(promptMessage);
      await _sessionController.startTurn();
      return () => agent.prompt(promptMessage);
    }
    final recovery = await _sessionController.restoreSuspendedRun();
    agent.state.messages.addAll(
      recovery.transcriptEntries.map((entry) => entry.message),
    );
    await _sessionController.acceptQueuedPrompt(
      promptMessage,
      session_types.QueueKind.steer,
      enqueue: () {},
    );
    if (agent.state.messages.isEmpty) {
      for (final queued in recovery.followUpMessages) {
        agent.followUp(queued.message);
      }
      return () => agent.prompt([
        ...recovery.steeringMessages.map((queued) => queued.message),
        promptMessage,
      ]);
    }
    for (final queued in recovery.steeringMessages) {
      agent.steer(queued.message);
    }
    for (final queued in recovery.followUpMessages) {
      agent.followUp(queued.message);
    }
    agent.steer(promptMessage);
    return agent.continueRun;
  }

  Future<bool> _superviseRun(
    Agent runAgent,
    Future<void> run,
    Future<void> Function()? releaseForeground,
  ) async {
    var succeeded = true;
    Object? runError;
    try {
      await run;
      while (await _autoRetry.takeRetry()) {
        await runAgent.continueRun();
      }
    } catch (e, stackTrace) {
      succeeded = false;
      runError = e;
      AppLogger.e('Agent run failed', e, stackTrace, 'AgentChat');
      state = state.copyWith(error: e.toString());
    } finally {
      _autoRetry.endRun();
      if (!await _settleDeferredRun(runError)) succeeded = false;
      if (!await _releaseForegroundTask(releaseForeground)) succeeded = false;
      _activePermissionMode = null;
      _activeAgentSettings = null;
      _activeRoute = null;
      if (ref.mounted) {
        state = state.copyWith(
          status: AgentChatRunStatus.idle,
          clearStreamingMessage: true,
          clearRetryStatus: true,
          queuedMessages: _queuedMessages(runAgent),
          workPhase: AgentChatWorkPhase.idle,
        );
      }
      if (_settingsApplyPending) _queueSettingsRefresh();
    }
    return succeeded;
  }

  /// 失败后已推迟结算、却没有续跑成功的 operation：没有异常即是重试被取消。
  Future<bool> _settleDeferredRun(Object? runError) async {
    try {
      await _eventController.settleDeferredRun(
        outcome: runError == null
            ? session_types.OperationOutcomeKind.aborted
            : session_types.OperationOutcomeKind.failed,
        error: runError?.toString(),
      );
      return true;
    } catch (error, stackTrace) {
      AppLogger.e(
        'Agent deferred run settlement failed',
        error,
        stackTrace,
        'AgentChat',
      );
      if (ref.mounted) state = state.copyWith(error: error.toString());
      return false;
    }
  }

  void _handleRetryStart(AgentChatRetryStatus status) {
    if (!ref.mounted) return;
    state = state.copyWith(
      workPhase: AgentChatWorkPhase.retrying,
      retryStatus: status,
      clearStreamingMessage: true,
    );
  }

  void _handleRetryEnd() {
    if (!ref.mounted) return;
    state = state.copyWith(clearRetryStatus: true);
  }

  /// 失败回合留在会话历史里，但不能留在续跑的上下文中：continueRun 不能从
  /// 末尾的助手消息续跑。
  void _omitFailedAttempt(AssistantMessage failed) {
    final agent = _sessionControllerValue?.agent;
    if (agent == null) return;
    agent.state.messages = [
      for (final message in agent.state.messages)
        if (!identical(message, failed)) message,
    ];
  }

  Future<bool> _releaseForegroundTask(Future<void> Function()? release) async {
    try {
      await release?.call();
      return true;
    } catch (error, stackTrace) {
      AppLogger.e(
        'Agent foreground cleanup failed',
        error,
        stackTrace,
        'AgentChat',
      );
      if (ref.mounted) state = state.copyWith(error: error.toString());
      return false;
    }
  }

  List<AgentQueuedMessage> _queuedMessages(Agent agent) => [
    for (final entry in agent.steeringQueue)
      AgentQueuedMessage(
        kind: AgentQueuedMessageKind.steering,
        id: entry.id,
        message: entry.message,
      ),
    for (final entry in agent.followUpQueue)
      AgentQueuedMessage(
        kind: AgentQueuedMessageKind.followUp,
        id: entry.id,
        message: entry.message,
      ),
  ];

  Future<AgentMessage?> removeQueuedMessage(AgentQueuedMessage queued) async {
    final agent = _sessionController.agent;
    if (agent == null) return null;
    await _sessionController.cancelQueuedPrompt(queued.message);
    final message = switch (queued.kind) {
      AgentQueuedMessageKind.steering => agent.removeSteeringById(queued.id),
      AgentQueuedMessageKind.followUp => agent.removeFollowUpById(queued.id),
    };
    state = state.copyWith(queuedMessages: _queuedMessages(agent));
    return message;
  }

  Future<void> clearQueuedMessages() async {
    final agent = _sessionController.agent;
    if (agent == null) return;
    for (final queued in _queuedMessages(agent)) {
      await _sessionController.cancelQueuedPrompt(queued.message);
    }
    agent.clearAllQueues();
    state = state.copyWith(queuedMessages: const []);
  }

  /// 组装用户消息：文本在前，图片附件随后（与 agent.prompt 的
  /// 字符串+images 归一化结果一致）。
  UserMessage _buildUserMessage(String text, List<ImageContent>? images) {
    final content = <UserContent>[
      if (text.isNotEmpty) UserTextContent(text),
      if (images != null)
        for (final image in images) UserImageContent(image),
    ];
    return UserMessage(content: content);
  }

  /// 关闭错误提示条。
  void dismissError() {
    state = state.copyWith(error: '');
  }

  Future<void> abort() async {
    _manualCompaction?.abort();
    final agent = _sessionController.agent;
    if (agent == null) {
      return;
    }
    // 手动压缩不改运行状态，停止它时没有运行收尾来把阶段复位。
    if (state.status == AgentChatRunStatus.running) {
      state = state.copyWith(workPhase: AgentChatWorkPhase.stopping);
    }
    _autoRetry.requestAbort();
    agent.abort();
    _permissionController?.cancelApproval();
    _questionController?.cancel();
    _client.cancel('agent_chat');
    await agent.waitForIdle();
  }

  /// 手动 compaction。
  Future<AgentChatCompactionOutcome> compactNow() async {
    final agent = _sessionController.agent;
    if (agent == null || !canManageAgentChatSessions(state)) {
      return const AgentChatCompactionSkipped(
        AgentChatCompactionSkipReason.busy,
      );
    }
    final controller = AbortController();
    _manualCompaction = controller;
    try {
      final result = await _compactContext(
        List.of(agent.state.messages),
        controller.signal,
        force: true,
      );
      return result.outcome;
    } finally {
      _manualCompaction = null;
      if (ref.mounted) _sendHeldPrompts(agent);
    }
  }

  Future<void> _handleEvent(AgentEvent event, AbortSignal signal) =>
      _eventController.handle(event, signal);

  bool resolveUserQuestions(
    String toolCallId,
    List<UserQuestionAnswer>? answers,
  ) => _questionController?.resolve(toolCallId, answers) ?? false;
}
