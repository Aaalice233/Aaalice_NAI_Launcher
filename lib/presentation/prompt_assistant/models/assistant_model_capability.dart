import '../../../core/agent/agent_types.dart';
import 'agent_protocol.dart';
import '../../../data/models/prompt_assistant/prompt_assistant_models.dart';
import 'agent_reasoning_model_rule.dart';
import 'pi_model_profiles.dart';
import 'pi_reasoning_model_catalog.dart';
import '../services/provider_adapters/reasoning_payload.dart';

const _thinkingOrder = <ThinkingLevel>[
  ThinkingLevel.off,
  ThinkingLevel.minimal,
  ThinkingLevel.low,
  ThinkingLevel.medium,
  ThinkingLevel.high,
  ThinkingLevel.xhigh,
  ThinkingLevel.max,
];

enum AssistantModelCatalogMatch {
  reasoning,
  nonReasoning,
  incompatibleProtocol,
  unknown,
}

class AssistantModelMetadata {
  const AssistantModelMetadata({
    required this.contextWindow,
    required this.maxOutputTokens,
    required this.thinkingLevels,
    this.reasoningRule,
    this.catalogMatch = AssistantModelCatalogMatch.reasoning,
    this.configurableFormats = const [],
  });

  static const unknown = AssistantModelMetadata(
    contextWindow: 0,
    maxOutputTokens: 0,
    thinkingLevels: <ThinkingLevel>[],
    catalogMatch: AssistantModelCatalogMatch.unknown,
  );

  final int contextWindow;
  final int maxOutputTokens;
  final List<ThinkingLevel> thinkingLevels;
  final AgentReasoningModelRule? reasoningRule;
  final AssistantModelCatalogMatch catalogMatch;
  final List<ModelReasoningFormat> configurableFormats;

  bool get configurable => configurableFormats.isNotEmpty;

  ModelReasoningFormat? get quickFormat =>
      configurableFormats.length == 1 && reasoningRule == null
      ? configurableFormats.single
      : null;

  List<ThinkingLevel> get offeredThinkingLevels => quickFormat != null
      ? _customEfforts
      : [
          for (final level in selectableThinkingLevels)
            if (level != ThinkingLevel.off || _sendsExplicitOff) level,
        ];

  List<ThinkingLevel?> get chatThinkingLevels => [
    if (configurable || reasoning) null,
    ...offeredThinkingLevels,
  ];

  bool get _sendsExplicitOff {
    final off = resolveReasoningRequest(ThinkingLevel.off.name);
    if (off == null) return false;
    return switch (off.api) {
      AgentReasoningApi.openAiResponses =>
        responsesReasoningEffort(off, null) != null,
      AgentReasoningApi.anthropicBudget ||
      AgentReasoningApi.anthropicAdaptive => anthropicReasoningPayload(
        reasoning: off,
      ).containsKey('thinking'),
      AgentReasoningApi.geminiBudget ||
      AgentReasoningApi.geminiLevel => geminiThinkingConfig(off) != null,
      _ => chatReasoningPayload(off).isNotEmpty,
    };
  }

  ThinkingLevel? visibleChatLevel(ThinkingLevel? selected) {
    if (selected == null || !thinkingLevels.contains(selected)) return null;
    final visible = visibleLevel(selected);
    return chatThinkingLevels.contains(visible) ? visible : null;
  }

  ThinkingLevel visibleLevel(ThinkingLevel level) {
    if (level == ThinkingLevel.off || !thinkingLevels.contains(level)) {
      return ThinkingLevel.off;
    }
    final choices = selectableThinkingLevels;
    if (choices.contains(level)) return level;
    final control = _controlFor(level);
    return choices.where((item) => _controlFor(item) == control).firstOrNull ??
        ThinkingLevel.off;
  }

  bool get reasoning => thinkingLevels.isNotEmpty;

  bool get thinkingIsToggle =>
      thinkingLevels.where((level) => level != ThinkingLevel.off).length > 1 &&
      selectableThinkingLevels
              .where((level) => level != ThinkingLevel.off)
              .length ==
          1;

  /// Keep the raw Pi levels for resolving old selections, but do not present
  /// several effort choices when the provider only receives an on/off switch.
  List<ThinkingLevel> get selectableThinkingLevels {
    final choices = <(bool, String?, int?), ThinkingLevel>{};
    for (final level in thinkingLevels) {
      final control = _controlFor(level);
      if (control == null) continue;
      if (!choices.containsKey(control) || level == ThinkingLevel.high) {
        choices[control] = level;
      }
    }
    return thinkingLevels.where(choices.values.contains).toList();
  }

  (bool, String?, int?)? _controlFor(ThinkingLevel level) {
    final request = resolveReasoningRequest(level.name);
    return request == null
        ? null
        : (request.enabled == true, request.effort, request.budgetTokens);
  }

  AgentReasoningRequest? resolveReasoningRequest(String? selectedLevel) {
    final rule = reasoningRule;
    if (rule == null || thinkingLevels.isEmpty) return null;
    if (configurable &&
        selectedLevel != null &&
        !thinkingLevels.any((level) => level.name == selectedLevel)) {
      return null;
    }

    if (selectedLevel == null ||
        (selectedLevel == ThinkingLevel.off.name &&
            !thinkingLevels.contains(ThinkingLevel.off))) {
      final explicitOff = selectedLevel != null;
      final geminiUsesHiddenMinimum =
          explicitOff &&
          rule.api == AgentReasoningApi.geminiLevel &&
          rule.disabledEffort != null;
      return AgentReasoningRequest(
        api: rule.api,
        enabled: explicitOff ? false : null,
        effort: geminiUsesHiddenMinimum ? rule.disabledEffort : null,
        sendWhenDisabled: geminiUsesHiddenMinimum,
        preserveReasoningContent: rule.requiresReasoningContent,
        allowEmptySignature: rule.allowEmptySignature,
        alwaysIncludeEncryptedReasoning: rule.alwaysIncludeEncryptedReasoning,
        requestReasoningReplay: !configurable,
        requiresToolCallId: rule.requiresToolCallId,
      );
    }

    var selected =
        ThinkingLevel.values.asNameMap()[selectedLevel] ?? ThinkingLevel.off;
    if (!thinkingLevels.contains(selected)) {
      selected = _nearestSupportedLevel(selected, thinkingLevels);
    }
    final enabled = selected != ThinkingLevel.off;
    final mapped = rule.mappedLevel(selected);

    return AgentReasoningRequest(
      api: rule.api,
      enabled: enabled,
      effort: _nativeEffort(rule, selected, mapped),
      budgetTokens: enabled ? _thinkingBudget(rule, selected) : 0,
      sendWhenDisabled:
          !rule.levelMap.containsKey(ThinkingLevel.off) ||
          rule.levelMap[ThinkingLevel.off] != null,
      preserveReasoningContent: rule.requiresReasoningContent,
      allowEmptySignature: rule.allowEmptySignature,
      alwaysIncludeEncryptedReasoning: rule.alwaysIncludeEncryptedReasoning,
      requestReasoningReplay: !configurable,
      thinkingTokenBudgetField: rule.thinkingTokenBudgetField,
      requiresToolCallId: rule.requiresToolCallId,
    );
  }

  static ThinkingLevel _nearestSupportedLevel(
    ThinkingLevel requested,
    List<ThinkingLevel> supported,
  ) {
    final index = _thinkingOrder.indexOf(requested);
    for (var i = index + 1; i < _thinkingOrder.length; i++) {
      if (supported.contains(_thinkingOrder[i])) return _thinkingOrder[i];
    }
    for (var i = index - 1; i >= 0; i--) {
      if (supported.contains(_thinkingOrder[i])) return _thinkingOrder[i];
    }
    return supported.first;
  }

  static String? _nativeEffort(
    AgentReasoningModelRule rule,
    ThinkingLevel level,
    String mapped,
  ) {
    if (level == ThinkingLevel.off) {
      if (rule.levelMap.containsKey(level)) return rule.levelMap[level];
      return switch (rule.api) {
        AgentReasoningApi.openAiResponses ||
        AgentReasoningApi.openRouter => 'none',
        _ => null,
      };
    }
    return switch (rule.api) {
      AgentReasoningApi.deepSeek ||
      AgentReasoningApi.qwen => rule.supportsReasoningEffort ? mapped : null,
      AgentReasoningApi.anthropicAdaptive => switch (level) {
        ThinkingLevel.minimal || ThinkingLevel.low => 'low',
        ThinkingLevel.medium => 'medium',
        ThinkingLevel.high => 'high',
        ThinkingLevel.xhigh || ThinkingLevel.max => mapped,
        ThinkingLevel.off => null,
      },
      AgentReasoningApi.mistralPromptMode => null,
      AgentReasoningApi.mistralEffort => mapped,
      AgentReasoningApi.anthropicBudget ||
      AgentReasoningApi.geminiBudget => null,
      _ => mapped,
    };
  }

  static int? _thinkingBudget(
    AgentReasoningModelRule rule,
    ThinkingLevel level,
  ) {
    // Pi getGoogleBudget：预算表止于 high，xhigh 用 high 的预算（对齐 Pi 1.10.0）。
    final budgetLevel =
        rule.api == AgentReasoningApi.geminiBudget &&
            level == ThinkingLevel.xhigh
        ? ThinkingLevel.high
        : level;
    if (rule.thinkingBudgets[budgetLevel] case final budget?) return budget;
    if (rule.api == AgentReasoningApi.geminiBudget) return -1;
    // Pi DEFAULT_THINKING_BUDGETS 与 clampReasoning：Anthropic 预算思考与
    // 带 thinkingTokenBudgetField 的 Chat Completions 模型共用。
    if (rule.api != AgentReasoningApi.anthropicBudget &&
        rule.thinkingTokenBudgetField == null) {
      return null;
    }
    return switch (level) {
      ThinkingLevel.minimal => 1024,
      ThinkingLevel.low => 2048,
      ThinkingLevel.medium => 8192,
      ThinkingLevel.high || ThinkingLevel.xhigh || ThinkingLevel.max => 16384,
      ThinkingLevel.off => 0,
    };
  }
}

const _customEfforts = [
  ThinkingLevel.low,
  ThinkingLevel.medium,
  ThinkingLevel.high,
];

class AssistantModelCatalog {
  const AssistantModelCatalog._();

  static const _legacyDeepSeekChat = AgentReasoningModelRule(
    api: AgentReasoningApi.deepSeek,
    levels: [ThinkingLevel.off, ThinkingLevel.high],
    supportsReasoningEffort: false,
    requiresReasoningContent: true,
    contextWindow: 128000,
    maxOutputTokens: 8192,
  );

  static const _legacyDeepSeekReasoner = AgentReasoningModelRule(
    api: AgentReasoningApi.deepSeek,
    levels: [ThinkingLevel.high],
    levelMap: {ThinkingLevel.off: null},
    supportsReasoningEffort: false,
    requiresReasoningContent: true,
    contextWindow: 128000,
    maxOutputTokens: 65536,
  );

  static AssistantModelMetadata resolve(ProviderPreset? preset, String model) {
    if (preset == null) return AssistantModelMetadata.unknown;
    return resolveProvider(
      provider: preset.createConfig(id: 'capability'),
      model: model,
    );
  }

  static AssistantModelMetadata resolveProvider({
    required ProviderConfig provider,
    required String model,
  }) {
    final providerKey = _resolvePiProvider(provider, model);
    final providerRule = providerKey == null
        ? null
        : _lookupRule(providerKey, model);
    final knownToProvider =
        _profilesByProvider[providerKey]?.containsKey(
          model.trim().toLowerCase(),
        ) ??
        false;
    var rule = providerRule;

    // OpenAI exposes the same model efforts through both wire protocols.
    // Pi's catalog lists Responses; Chat Completions needs its own field shape.
    if (provider.protocol == ProviderProtocol.openaiChatCompletions &&
        (providerKey == 'openai' || (rule == null && !knownToProvider))) {
      final openAiRule = _lookupRule('openai', model);
      if (openAiRule?.api == AgentReasoningApi.openAiResponses) {
        rule = openAiRule!.withApi(AgentReasoningApi.openAiCompletions);
      }
    }

    if (rule == null && providerKey == 'deepseek') {
      rule = switch (model) {
        'deepseek-chat' => _legacyDeepSeekChat,
        'deepseek-reasoner' => _legacyDeepSeekReasoner,
        // 官方已下线这两个名字但仍接受请求，实际由 deepseek-flash 提供服务。
        'deepseek-v4-flash' || 'deepseek-v4-flash-vision-exp' => _lookupRule(
          'deepseek',
          'deepseek-flash',
        ),
        _ => null,
      };
    }

    if (rule != null) rule = _ruleForProtocol(provider.protocol, rule);
    if (rule != null && !_protocolSupports(provider.protocol, rule.api)) {
      rule = null;
    }
    if (rule != null) {
      return AssistantModelMetadata(
        contextWindow: rule.contextWindow,
        maxOutputTokens: rule.maxOutputTokens,
        thinkingLevels: rule.levels,
        reasoningRule: rule,
      );
    }

    if (provider.preset == ProviderPreset.openaiChat &&
        _gpt41Models.contains(model.trim().toLowerCase())) {
      return const AssistantModelMetadata(
        contextWindow: 1047576,
        maxOutputTokens: 32768,
        thinkingLevels: [],
        catalogMatch: AssistantModelCatalogMatch.nonReasoning,
      );
    }
    if (knownToProvider && providerRule == null) {
      return _nonReasoning;
    }
    final named = _resolveByModelName(provider.protocol, model);
    if (named.catalogMatch != AssistantModelCatalogMatch.unknown) return named;
    return _resolveCustom(provider, model);
  }

  static const _gpt41Models = {
    'gpt-4.1',
    'gpt-4.1-mini',
    'gpt-4.1-nano',
    'gpt-4.1-2025-04-14',
    'gpt-4.1-mini-2025-04-14',
    'gpt-4.1-nano-2025-04-14',
  };

  static const _nonReasoning = AssistantModelMetadata(
    contextWindow: 0,
    maxOutputTokens: 0,
    thinkingLevels: [],
    catalogMatch: AssistantModelCatalogMatch.nonReasoning,
  );

  static AssistantModelMetadata _resolveCustom(
    ProviderConfig provider,
    String model,
  ) {
    final id = model.trim();
    if (id.isEmpty || id == 'default-model') {
      return AssistantModelMetadata.unknown;
    }
    final formats = ModelReasoningFormat.forProtocol(provider.protocol);
    final format = provider.modelReasoningFormats[id];
    final custom = formats.contains(format) ? _customRule(format!) : null;
    return AssistantModelMetadata(
      catalogMatch: AssistantModelCatalogMatch.unknown,
      configurableFormats: formats,
      reasoningRule: custom,
      thinkingLevels: custom?.levels ?? const [],
      contextWindow: 0,
      maxOutputTokens: 0,
    );
  }

  static AgentReasoningModelRule _customRule(ModelReasoningFormat format) {
    return AgentReasoningModelRule(
      api: switch (format) {
        ModelReasoningFormat.chatEffort => AgentReasoningApi.openAiCompletions,
        ModelReasoningFormat.responsesEffort =>
          AgentReasoningApi.openAiResponses,
        ModelReasoningFormat.geminiLevel => AgentReasoningApi.geminiLevel,
        ModelReasoningFormat.geminiBudget => AgentReasoningApi.geminiBudget,
        ModelReasoningFormat.anthropicAdaptive =>
          AgentReasoningApi.anthropicAdaptive,
        ModelReasoningFormat.anthropicBudget =>
          AgentReasoningApi.anthropicBudget,
      },
      levels: _customEfforts,
      levelMap: format == ModelReasoningFormat.geminiLevel
          ? const {
              ThinkingLevel.low: 'LOW',
              ThinkingLevel.medium: 'MEDIUM',
              ThinkingLevel.high: 'HIGH',
            }
          : const {},
      // 未知 Anthropic 输出上限按 4096 处理，需为正文预留 1024。
      thinkingBudgets: format == ModelReasoningFormat.anthropicBudget
          ? const {
              ThinkingLevel.low: 1024,
              ThinkingLevel.medium: 2048,
              ThinkingLevel.high: 3072,
            }
          : const {},
      contextWindow: 0,
      maxOutputTokens: 0,
    );
  }

  /// 中转站与自建网关的 baseUrl 不在 host 白名单里，认不出服务商，但模型名
  /// 通常原样透传，按名跨服务商回退能救回窗口。
  ///
  /// 同名窗口不一致时取最小值：低估只会提前压缩，高估会撑爆上下文。
  static AssistantModelMetadata _resolveByModelName(
    ProviderProtocol protocol,
    String model,
  ) {
    final candidates = _rulesByModelName[model.trim().toLowerCase()];
    if (candidates == null) {
      return _profilesByModelName.containsKey(model.trim().toLowerCase())
          ? _nonReasoning
          : AssistantModelMetadata.unknown;
    }

    AgentReasoningModelRule? compatible;
    AgentReasoningModelRule? fallback;
    for (final candidate in candidates) {
      final rule = _ruleForProtocol(protocol, candidate);
      if (fallback == null || rule.contextWindow < fallback.contextWindow) {
        fallback = rule;
      }
      if (_protocolSupports(protocol, rule.api) &&
          (compatible == null ||
              rule.contextWindow < compatible.contextWindow)) {
        compatible = rule;
      }
    }
    if (compatible != null) {
      return AssistantModelMetadata(
        contextWindow: compatible.contextWindow,
        maxOutputTokens: compatible.maxOutputTokens,
        thinkingLevels: compatible.levels,
        reasoningRule: compatible,
      );
    }
    // 协议对不上就只借窗口和最大输出，不借推理配置——否则会按这个网关并不
    // 支持的 API 形状发请求。
    return AssistantModelMetadata(
      contextWindow: fallback!.contextWindow,
      maxOutputTokens: fallback.maxOutputTokens,
      thinkingLevels: const [],
      catalogMatch: AssistantModelCatalogMatch.incompatibleProtocol,
    );
  }

  /// 用户自定义名优先，其次 Pi 目录里的官方名，都没有时回退到模型 ID。
  static String displayLabel({
    required ProviderConfig provider,
    required ModelConfig model,
  }) {
    final id = model.name.trim();
    final custom = model.displayName.trim();
    if (custom.isNotEmpty && custom != id) return custom;
    return catalogDisplayName(provider: provider, model: id) ?? id;
  }

  static String? catalogDisplayName({
    required ProviderConfig provider,
    required String model,
  }) {
    return catalogProfile(provider: provider, model: model)?.name;
  }

  /// 已识别的服务商以自身目录为准：同名模型在别家可能是另一个版本。
  static PiModelProfile? catalogProfile({
    required ProviderConfig provider,
    required String model,
  }) {
    final normalized = model.trim().toLowerCase();
    final providerKey = _resolvePiProvider(provider, model);
    final profiles = providerKey == null
        ? null
        : _profilesByProvider[providerKey];
    if (profiles == null) return _profilesByModelName[normalized];
    return profiles[normalized];
  }

  // 模型清单逐行查询，按小写 ID 预建索引避免每行线性扫描整个服务商目录。
  static final Map<String, Map<String, PiModelProfile>> _profilesByProvider = {
    for (final entry in piModelProfiles.entries)
      entry.key: {
        for (final model in entry.value.entries)
          model.key.toLowerCase(): model.value,
      },
  };

  /// 中转站透传官方模型名时按名回查；多个服务商同名时优先带官方名的条目。
  static final Map<String, PiModelProfile> _profilesByModelName = () {
    final index = <String, PiModelProfile>{};
    for (final profiles in piModelProfiles.values) {
      for (final entry in profiles.entries) {
        final key = entry.key.toLowerCase();
        final existing = index[key];
        if (existing == null ||
            (existing.name == null && entry.value.name != null)) {
          index[key] = entry.value;
        }
      }
    }
    return index;
  }();

  /// 目录按模型名反查索引；窗口为 0 的条目不参与，命中即可用。
  static final Map<String, List<AgentReasoningModelRule>> _rulesByModelName =
      () {
        final index = <String, List<AgentReasoningModelRule>>{};
        for (final models in piReasoningModelCatalog.values) {
          for (final entry in models.entries) {
            if (entry.value.contextWindow <= 0) continue;
            (index[entry.key.toLowerCase()] ??= []).add(entry.value);
          }
        }
        return index;
      }();

  static String? _resolvePiProvider(ProviderConfig provider, String model) {
    switch (provider.preset) {
      case ProviderPreset.openaiResponses:
        return 'openai';
      case ProviderPreset.anthropic:
        return 'anthropic';
      // Vertex 与 AI Studio 的 Gemini 模型共用同一份推理目录。
      case ProviderPreset.gemini:
      case ProviderPreset.googleVertex:
        return 'google';
      case ProviderPreset.deepseek:
        return 'deepseek';
      case ProviderPreset.openRouter:
        return 'openrouter';
      case ProviderPreset.xai:
        return 'xai';
      case ProviderPreset.mistral:
        return 'mistral';
      case ProviderPreset.groq:
        return 'groq';
      case ProviderPreset.cerebras:
        return 'cerebras';
      case ProviderPreset.minimax:
        return 'minimax';
      case ProviderPreset.minimaxCn:
        return 'minimax-cn';
      case ProviderPreset.kimiCoding:
        return 'kimi-coding';
      case ProviderPreset.moonshot:
        return 'moonshotai';
      case ProviderPreset.moonshotCn:
        return 'moonshotai-cn';
      case ProviderPreset.qwenTokenPlan:
        return 'qwen-token-plan';
      case ProviderPreset.qwenTokenPlanCn:
        return 'qwen-token-plan-cn';
      case ProviderPreset.qwenTokenPlanIndividual:
        return 'qwen-token-plan-individual';
      case ProviderPreset.qwenTokenPlanIndividualCn:
        return 'qwen-token-plan-individual-cn';
      case ProviderPreset.openaiCompatibleResponses:
        if (_lookupRule('openai', model) != null) return 'openai';
      default:
        break;
    }

    final id = provider.id.toLowerCase();
    if (piReasoningModelCatalog.containsKey(id)) return id;

    final uri = Uri.tryParse(provider.baseUrl);
    final host = uri?.host.toLowerCase() ?? '';
    final path = uri?.path.toLowerCase() ?? '';
    if (host == 'api.openai.com') return 'openai';
    if (host == 'api.anthropic.com') return 'anthropic';
    if (host == 'generativelanguage.googleapis.com') return 'google';
    if (host == 'api.deepseek.com') return 'deepseek';
    if (host == 'openrouter.ai') return 'openrouter';
    if (host == 'api.x.ai') return 'xai';
    if (host == 'api.mistral.ai') return 'mistral';
    if (host == 'api.groq.com') return 'groq';
    if (host == 'api.cerebras.ai') return 'cerebras';
    if (host == 'api.minimax.io') return 'minimax';
    if (host == 'api.minimaxi.com') return 'minimax-cn';
    if (host == 'api.kimi.com' && path.startsWith('/coding')) {
      return 'kimi-coding';
    }
    if (host == 'api.moonshot.ai') return 'moonshotai';
    if (host == 'api.moonshot.cn') return 'moonshotai-cn';
    if (host == 'token-plan.maas.qianwenaiapi.com' ||
        host == 'token-plan.cn-beijing.maas.aliyuncs.com') {
      return 'qwen-token-plan-cn';
    }
    if (host == 'token-plan.maas.qwencloudapi.com' ||
        host == 'token-plan.ap-southeast-1.maas.aliyuncs.com') {
      return 'qwen-token-plan';
    }
    return null;
  }

  static AgentReasoningModelRule? _lookupRule(String provider, String model) {
    final normalized = model.trim().toLowerCase();
    for (final entry in piReasoningModelCatalog[provider]!.entries) {
      if (entry.key.toLowerCase() == normalized) return entry.value;
    }
    return null;
  }

  // Compatible Responses gateways consume nested effort, not the native
  // Chat Completions toggle fields. Keep the catalog's supported levels and
  // explicit off restrictions while adapting only the wire representation.
  static AgentReasoningModelRule _ruleForProtocol(
    ProviderProtocol protocol,
    AgentReasoningModelRule rule,
  ) {
    if (protocol == ProviderProtocol.openaiResponses &&
        (rule.api == AgentReasoningApi.deepSeek ||
            rule.api == AgentReasoningApi.qwen ||
            rule.api == AgentReasoningApi.openRouter ||
            rule.api == AgentReasoningApi.openAiCompletions)) {
      return rule.withApi(AgentReasoningApi.openAiResponses);
    }
    return rule;
  }

  static bool _protocolSupports(
    ProviderProtocol protocol,
    AgentReasoningApi api,
  ) => switch (api) {
    AgentReasoningApi.openAiResponses =>
      protocol == ProviderProtocol.openaiResponses,
    AgentReasoningApi.anthropicBudget || AgentReasoningApi.anthropicAdaptive =>
      protocol == ProviderProtocol.anthropicMessages,
    AgentReasoningApi.geminiBudget || AgentReasoningApi.geminiLevel =>
      protocol == ProviderProtocol.geminiGenerateContent,
    _ =>
      protocol == ProviderProtocol.openaiChatCompletions ||
          protocol == ProviderProtocol.ollamaChatCompletions,
  };
}

class AgentChatModelCapability {
  const AgentChatModelCapability({required this.model, required this.metadata});

  final Model model;
  final AssistantModelMetadata metadata;

  static const unavailable = AgentChatModelCapability(
    model: Model(id: '', name: '', api: '', provider: ''),
    metadata: AssistantModelMetadata.unknown,
  );

  AgentReasoningRequest? resolveReasoningRequest(String? selectedLevel) =>
      metadata.resolveReasoningRequest(selectedLevel);

  /// [contextWindowOverride] 是用户手填值，优先于目录推断；目录认不出的模型
  /// 只能靠它拿到窗口。
  static AgentChatModelCapability resolve(
    ProviderConfig provider,
    String modelId, {
    int? contextWindowOverride,
  }) {
    final metadata = AssistantModelCatalog.resolveProvider(
      provider: provider,
      model: modelId,
    );
    return AgentChatModelCapability(
      model: Model(
        id: modelId,
        name: modelId,
        api: provider.protocol.name,
        provider: provider.id,
        baseUrl: provider.baseUrl,
        contextWindow: contextWindowOverride ?? metadata.contextWindow,
        maxTokens: metadata.maxOutputTokens,
        reasoning: metadata.reasoning,
      ),
      metadata: metadata,
    );
  }
}
