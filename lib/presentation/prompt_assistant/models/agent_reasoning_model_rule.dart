import '../../../core/agent/agent_types.dart';
import 'agent_protocol.dart';

/// Pi model-registry reasoning metadata distilled from the installed pi-ai
/// package. Missing map entries use the API's default level name; explicit null
/// entries disable that level.
class AgentReasoningModelRule {
  const AgentReasoningModelRule({
    required this.api,
    required this.levels,
    required this.contextWindow,
    required this.maxOutputTokens,
    this.levelMap = const {},
    this.supportsReasoningEffort = true,
    this.requiresReasoningContent = false,
    this.allowEmptySignature = false,
    this.alwaysIncludeEncryptedReasoning = false,
    this.thinkingBudgets = const {},
    this.disabledEffort,
    this.thinkingTokenBudgetField,
    this.requiresToolCallId,
  });

  final AgentReasoningApi api;
  final List<ThinkingLevel> levels;
  final Map<ThinkingLevel, String?> levelMap;
  final bool supportsReasoningEffort;
  final bool requiresReasoningContent;
  final bool allowEmptySignature;
  final bool alwaysIncludeEncryptedReasoning;
  final Map<ThinkingLevel, int> thinkingBudgets;
  final String? disabledEffort;
  final int contextWindow;
  final int maxOutputTokens;

  /// Chat Completions 顶层思考预算字段（Pi `compat.thinkingTokenBudgetField`，
  /// 例如 Qwen 的 `thinking_budget`），与 thinkingFormat 无关。
  final String? thinkingTokenBudgetField;

  /// Gemini 的函数调用与响应是否必须带调用 id（Pi `compat.requiresToolCallId`）；
  /// 为空时由适配器按模型名判断。
  final bool? requiresToolCallId;

  bool explicitlyDisables(ThinkingLevel level) =>
      levelMap.containsKey(level) && levelMap[level] == null;

  String mappedLevel(ThinkingLevel level) => levelMap[level] ?? level.name;

  AgentReasoningModelRule withApi(AgentReasoningApi value) =>
      AgentReasoningModelRule(
        api: value,
        levels: levels,
        contextWindow: contextWindow,
        maxOutputTokens: maxOutputTokens,
        levelMap: levelMap,
        supportsReasoningEffort: supportsReasoningEffort,
        requiresReasoningContent: requiresReasoningContent,
        allowEmptySignature: allowEmptySignature,
        alwaysIncludeEncryptedReasoning: alwaysIncludeEncryptedReasoning,
        thinkingBudgets: thinkingBudgets,
        disabledEffort: disabledEffort,
        thinkingTokenBudgetField: thinkingTokenBudgetField,
        requiresToolCallId: requiresToolCallId,
      );
}
