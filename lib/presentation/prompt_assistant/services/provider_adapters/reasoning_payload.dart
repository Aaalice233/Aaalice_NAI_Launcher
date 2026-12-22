import 'dart:math' as math;

import '../../models/agent_protocol.dart';

/// [maxTokensCeiling] 是请求的输出上限（`max_tokens`），思考预算要给回答
/// 留出 1024 token（Pi `clampThinkingBudgetToAnswerRoom`）。
Map<String, dynamic> chatReasoningPayload(
  AgentReasoningRequest? reasoning, {
  int? maxTokensCeiling,
}) {
  final enabled = reasoning?.enabled;
  if (reasoning == null || enabled == null) return const {};
  final payload = _chatReasoningFields(reasoning, enabled);
  final budgetField = reasoning.thinkingTokenBudgetField;
  final budget = reasoning.budgetTokens;
  if (!enabled || budgetField == null || budget == null) return payload;
  // 与 thinkingFormat 无关的顶层预算字段：思考与回答共用 max_tokens，不设上限
  // 时思考可能吃掉整个回答（对齐 Pi 1.10.0 #13023）。
  final clamped = maxTokensCeiling == null
      ? budget
      : math.min(budget, math.max(0, maxTokensCeiling - _minAnswerTokens));
  if (clamped <= 0) return payload;
  return {...payload, budgetField: clamped};
}

/// Pi `MIN_ANSWER_TOKENS`。
const _minAnswerTokens = 1024;

Map<String, dynamic> _chatReasoningFields(
  AgentReasoningRequest reasoning,
  bool enabled,
) {
  return switch (reasoning.api) {
    AgentReasoningApi.deepSeek => {
      if (enabled || reasoning.sendWhenDisabled)
        'thinking': {'type': enabled ? 'enabled' : 'disabled'},
      if (enabled)
        if (reasoning.effort case final effort?) 'reasoning_effort': effort,
    },
    // Pi 关闭思考时 reasoningEffort 为空，qwen 格式只在启用时发强度；
    // `off` 映射（如 qwen4-max 的 "none"）不会作为 reasoning_effort 发出。
    AgentReasoningApi.qwen => {
      'enable_thinking': enabled,
      if (enabled)
        if (reasoning.effort case final effort?) 'reasoning_effort': effort,
    },
    AgentReasoningApi.openRouter => {
      if (enabled || reasoning.sendWhenDisabled)
        'reasoning': {
          'effort': enabled ? reasoning.effort : reasoning.effort ?? 'none',
        },
    },
    AgentReasoningApi.openAiCompletions => {
      if (reasoning.effort case final effort?) 'reasoning_effort': effort,
    },
    AgentReasoningApi.mistralPromptMode => {
      if (enabled) 'prompt_mode': 'reasoning',
    },
    AgentReasoningApi.mistralEffort => {
      if (enabled)
        'reasoning_effort': reasoning.effort ?? 'high'
      else if (reasoning.sendWhenDisabled && reasoning.effort != null)
        'reasoning_effort': reasoning.effort,
    },
    _ => const {},
  };
}

Map<String, dynamic> anthropicReasoningPayload({
  AgentReasoningRequest? reasoning,
  String? legacyLevel,
  int? maxOutputTokens,
  int? modelMaxOutputTokens,
}) {
  final legacyThinkingBudget = switch (legacyLevel) {
    'minimal' => 1024,
    'low' => 2048,
    'medium' => 8192,
    'high' || 'xhigh' || 'max' => 16384,
    _ => null,
  };
  final thinkingBudget = reasoning?.api == AgentReasoningApi.anthropicBudget
      ? reasoning!.budgetTokens
      : legacyThinkingBudget;
  final adaptive = reasoning?.api == AgentReasoningApi.anthropicAdaptive;
  final enabled = reasoning?.enabled ?? thinkingBudget != null;
  final configuredModelMaxTokens = modelMaxOutputTokens;
  final modelMaxTokens =
      configuredModelMaxTokens != null && configuredModelMaxTokens > 0
      ? configuredModelMaxTokens
      : 4096;
  final totalTokens = enabled && thinkingBudget != null
      ? maxOutputTokens == null
            ? modelMaxTokens
            : math.min(maxOutputTokens + thinkingBudget, modelMaxTokens)
      : maxOutputTokens ?? modelMaxTokens;
  final clampedThinkingBudget = thinkingBudget == null
      ? null
      : math.min(thinkingBudget, math.max(0, totalTokens - 1024));
  return {
    'max_tokens': totalTokens,
    if (adaptive && enabled) ...{
      'thinking': {'type': 'adaptive', 'display': 'summarized'},
      if (reasoning?.effort case final effort?)
        'output_config': {'effort': effort},
    } else if (enabled && thinkingBudget != null)
      'thinking': {
        'type': 'enabled',
        'budget_tokens': clampedThinkingBudget == 0
            ? 1024
            : clampedThinkingBudget,
        'display': 'summarized',
      }
    else if (reasoning != null && !enabled && reasoning.sendWhenDisabled)
      'thinking': {'type': 'disabled'},
  };
}

Map<String, dynamic>? geminiThinkingConfig(AgentReasoningRequest? reasoning) {
  return switch (reasoning?.api) {
    AgentReasoningApi.geminiBudget =>
      reasoning!.enabled == true
          ? {'includeThoughts': true, 'thinkingBudget': reasoning.budgetTokens}
          : reasoning.sendWhenDisabled
          ? {'thinkingBudget': 0}
          : null,
    AgentReasoningApi.geminiLevel =>
      reasoning!.enabled == true
          ? {'includeThoughts': true, 'thinkingLevel': reasoning.effort}
          : reasoning.sendWhenDisabled
          ? {'thinkingLevel': reasoning.effort}
          : null,
    _ => null,
  };
}

String? responsesReasoningEffort(
  AgentReasoningRequest? reasoning,
  String? legacyLevel,
) {
  return reasoning?.api == AgentReasoningApi.openAiResponses
      ? reasoning!.enabled == true
            ? reasoning.effort
            : reasoning.sendWhenDisabled
            ? reasoning.effort ?? 'none'
            : null
      : legacyLevel;
}
