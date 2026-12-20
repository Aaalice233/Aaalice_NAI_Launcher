import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/agent_protocol.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/agent_reasoning_model_rule.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/assistant_model_capability.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/pi_model_profiles.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/pi_reasoning_model_catalog.dart';
import 'package:nai_launcher/data/models/prompt_assistant/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/reasoning_payload.dart';

ProviderProtocol protocolFor(AgentReasoningApi api) => switch (api) {
  AgentReasoningApi.openAiResponses => ProviderProtocol.openaiResponses,
  AgentReasoningApi.anthropicAdaptive ||
  AgentReasoningApi.anthropicBudget => ProviderProtocol.anthropicMessages,
  AgentReasoningApi.geminiBudget ||
  AgentReasoningApi.geminiLevel => ProviderProtocol.geminiGenerateContent,
  _ => ProviderProtocol.openaiChatCompletions,
};

void main() {
  for (final provider in piReasoningModelCatalog.entries) {
    test(
      '${provider.key}: every selectable catalog level reaches a native control',
      () {
        for (final model in provider.value.entries) {
          final metadata = AssistantModelCatalog.resolveProvider(
            provider: ProviderConfig(
              id: provider.key,
              name: provider.key,
              baseUrl: 'https://example.invalid',
              protocol: protocolFor(model.value.api),
            ),
            model: model.key,
          );
          expect(metadata.reasoning, isTrue, reason: model.key);
          final controls = <Object>{};
          final modelDefault = metadata.resolveReasoningRequest(null)!;
          expect(
            chatReasoningPayload(modelDefault),
            isEmpty,
            reason: model.key,
          );
          expect(geminiThinkingConfig(modelDefault), isNull, reason: model.key);
          expect(
            responsesReasoningEffort(modelDefault, null),
            isNull,
            reason: model.key,
          );
          expect(anthropicReasoningPayload(reasoning: modelDefault).keys, [
            'max_tokens',
          ], reason: model.key);
          for (final level in metadata.selectableThinkingLevels) {
            final request = metadata.resolveReasoningRequest(level.name)!;
            final enabled = request.enabled!;
            final reason = '${provider.key}/${model.key}/${level.name}';
            final control = (
              request.enabled,
              request.effort,
              request.budgetTokens,
            );
            expect(
              controls.add(control),
              isTrue,
              reason: '$reason repeats a visible control',
            );
            expect(request.enabled, level != ThinkingLevel.off, reason: reason);
            switch (request.api) {
              case AgentReasoningApi.deepSeek:
              case AgentReasoningApi.qwen:
                final payload = chatReasoningPayload(request);
                expect(payload, isNotEmpty, reason: reason);
                if (enabled && model.value.supportsReasoningEffort) {
                  expect(
                    payload['reasoning_effort'],
                    model.value.mappedLevel(level),
                    reason: reason,
                  );
                } else {
                  expect(
                    payload.containsKey('reasoning_effort'),
                    isFalse,
                    reason: reason,
                  );
                }
              case AgentReasoningApi.openAiCompletions:
              case AgentReasoningApi.mistralEffort:
                final payload = chatReasoningPayload(request);
                if (enabled) {
                  expect(
                    payload['reasoning_effort'],
                    isNotEmpty,
                    reason: reason,
                  );
                }
              case AgentReasoningApi.openRouter:
                final payload = chatReasoningPayload(request);
                if (enabled) {
                  expect(
                    (payload['reasoning'] as Map)['effort'],
                    isNotEmpty,
                    reason: reason,
                  );
                }
              case AgentReasoningApi.mistralPromptMode:
                expect(
                  chatReasoningPayload(request),
                  enabled ? {'prompt_mode': 'reasoning'} : {},
                  reason: reason,
                );
              case AgentReasoningApi.openAiResponses:
                if (enabled) {
                  expect(
                    responsesReasoningEffort(request, null),
                    isNotEmpty,
                    reason: reason,
                  );
                }
              case AgentReasoningApi.anthropicAdaptive:
              case AgentReasoningApi.anthropicBudget:
                final payload = anthropicReasoningPayload(
                  reasoning: request,
                  modelMaxOutputTokens: metadata.maxOutputTokens,
                );
                if (enabled) {
                  expect(payload, contains('thinking'), reason: reason);
                  if (request.api == AgentReasoningApi.anthropicBudget) {
                    final budget =
                        (payload['thinking'] as Map)['budget_tokens'] as int;
                    expect(budget, greaterThanOrEqualTo(1024), reason: reason);
                    expect(
                      payload['max_tokens'] as int,
                      greaterThan(budget),
                      reason: reason,
                    );
                  } else {
                    expect(
                      (payload['output_config'] as Map)['effort'],
                      isNotEmpty,
                      reason: reason,
                    );
                  }
                }
              case AgentReasoningApi.geminiBudget:
                final payload = geminiThinkingConfig(request)!;
                expect(payload['thinkingBudget'], isA<int>(), reason: reason);
                if (enabled) {
                  expect(payload['thinkingBudget'], isNot(0), reason: reason);
                }
              case AgentReasoningApi.geminiLevel:
                final payload = geminiThinkingConfig(request);
                if (enabled) {
                  expect(payload?['thinkingLevel'], isNotEmpty, reason: reason);
                }
            }
          }
        }
      },
    );
  }

  test(
    'Gemini Pro cannot disable thinking, latest aliases use level controls',
    () {
      final provider = ProviderPreset.gemini.createConfig();
      final pro = AssistantModelCatalog.resolveProvider(
        provider: provider,
        model: 'gemini-2.5-pro',
      );
      expect(pro.selectableThinkingLevels, isNot(contains(ThinkingLevel.off)));
      expect(geminiThinkingConfig(pro.resolveReasoningRequest(null)), isNull);
      for (final alias in ['gemini-flash-latest', 'gemini-flash-lite-latest']) {
        final metadata = AssistantModelCatalog.resolveProvider(
          provider: provider,
          model: alias,
        );
        expect(metadata.reasoningRule?.api, AgentReasoningApi.geminiLevel);
        expect(
          geminiThinkingConfig(metadata.resolveReasoningRequest('high')),
          containsPair('thinkingLevel', 'HIGH'),
        );
      }
    },
  );

  test('Gemini 3.1 Pro maps medium natively and clamps off to LOW', () {
    final metadata = AssistantModelCatalog.resolveProvider(
      provider: ProviderPreset.gemini.createConfig(),
      model: 'gemini-3.1-pro-preview',
    );
    expect(metadata.selectableThinkingLevels, [
      ThinkingLevel.low,
      ThinkingLevel.medium,
      ThinkingLevel.high,
    ]);
    expect(
      geminiThinkingConfig(metadata.resolveReasoningRequest('medium')),
      containsPair('thinkingLevel', 'MEDIUM'),
    );
    expect(
      geminiThinkingConfig(metadata.resolveReasoningRequest('off')),
      containsPair('thinkingLevel', 'LOW'),
    );
  });

  group('DeepSeek V4.1 Flash', () {
    final official = AssistantModelCatalog.resolveProvider(
      provider: ProviderPreset.deepseek.createConfig(),
      model: 'deepseek-flash',
    );

    test('is recognised with reasoning-content replay', () {
      expect(official.selectableThinkingLevels, [
        ThinkingLevel.off,
        ThinkingLevel.low,
        ThinkingLevel.high,
        ThinkingLevel.max,
      ]);
      expect(official.reasoningRule?.requiresReasoningContent, isTrue);
      expect(official.contextWindow, 1000000);
    });

    for (final legacy in [
      'deepseek-v4-flash',
      'deepseek-v4-flash-vision-exp',
    ]) {
      for (final provider in [
        ProviderPreset.deepseek.createConfig(),
        const ProviderConfig(
          id: 'custom-deepseek',
          name: 'Custom',
          baseUrl: 'https://api.deepseek.com',
          protocol: ProviderProtocol.openaiChatCompletions,
          preset: ProviderPreset.openaiCompatibleChat,
        ),
      ]) {
        test('retired $legacy on ${provider.id} reuses the Flash rule', () {
          final metadata = AssistantModelCatalog.resolveProvider(
            provider: provider,
            model: legacy,
          );
          expect(metadata.reasoningRule, same(official.reasoningRule));
        });
      }
    }
  });

  group('display labels', () {
    final deepseek = ProviderPreset.deepseek.createConfig();
    ModelConfig model(String name, {String? displayName}) => ModelConfig(
      providerId: deepseek.id,
      name: name,
      displayName: displayName ?? name,
      forTask: AssistantTaskType.chat,
    );

    test('use the Pi catalog name for official IDs', () {
      expect(
        AssistantModelCatalog.displayLabel(
          provider: deepseek,
          model: model('deepseek-flash'),
        ),
        'DeepSeek V4.1 Flash',
      );
    });

    test('keep a custom name over the catalog name', () {
      expect(
        AssistantModelCatalog.displayLabel(
          provider: deepseek,
          model: model('deepseek-flash', displayName: 'Daily driver'),
        ),
        'Daily driver',
      );
    });

    test('fall back to the model ID when the catalog has no entry', () {
      expect(
        AssistantModelCatalog.displayLabel(
          provider: deepseek,
          model: model('deepseek-v4-flash'),
        ),
        'deepseek-v4-flash',
      );
    });

    test('resolve a relay that passes official IDs through', () {
      expect(
        AssistantModelCatalog.catalogDisplayName(
          provider: const ProviderConfig(
            id: 'relay',
            name: 'Relay',
            baseUrl: 'https://relay.example.test/v1',
            protocol: ProviderProtocol.openaiChatCompletions,
          ),
          model: 'DeepSeek-Flash',
        ),
        'DeepSeek V4.1 Flash',
      );
    });

    test('keep official names that only differ from the ID by case', () {
      final openai = ProviderPreset.openaiResponses.createConfig();
      String? name(String id) =>
          AssistantModelCatalog.catalogDisplayName(provider: openai, model: id);

      expect(name('gpt-4o'), 'GPT-4o');
      expect(name('o3'), 'o3');
      expect(
        AssistantModelCatalog.catalogProfile(
          provider: openai,
          model: 'O3',
        )?.imageInput,
        isTrue,
      );
    });

    test('expose image input from the catalog profile', () {
      PiModelProfile? profile(String id) =>
          AssistantModelCatalog.catalogProfile(provider: deepseek, model: id);

      expect(profile('deepseek-flash')?.imageInput, isTrue);
      expect(profile('deepseek-v4-pro')?.imageInput, isFalse);
      expect(profile('deepseek-v4-flash'), isNull);
    });
  });

  group('independent pre-deduplication catalog snapshot', () {
    // Captured independently from the un-deduplicated @earendil-works/pi-ai
    // 1.6.0 catalog (542 entries across 18 providers) before generator
    // deduplication, covering every (provider, modelId) key and every
    // effective AgentReasoningModelRule field including explicit null levelMap
    // entries.
    const expectedProviderSnapshots = <String, ({int count, String sha256})>{
      'openai': (
        count: 36,
        sha256:
            '79217d42b1e87c2a1a127b02ca67df56b709b38cf881fce67712afe6f9beac94',
      ),
      'anthropic': (
        count: 18,
        sha256:
            '4265868bb2dc7f35d200e42dcd3c145aa12c0f1b5afe94be27c5559ce16b1105',
      ),
      'google': (
        count: 26,
        sha256:
            'aed3851031dc5f58ff9b86c6418d6036be0a5e37bc9c0cef7e7944e50e98534f',
      ),
      'deepseek': (
        count: 2,
        sha256:
            '8ab541cbf3d1dc71d33fb417995e2c690f5138b926273f219d0a60caa7a931a0',
      ),
      'openrouter': (
        count: 342,
        sha256:
            '385f482552d341e2f8799dc4aa568fb7409c2e4f990546aa4221315180e8c14c',
      ),
      'xai': (
        count: 4,
        sha256:
            '92640dea495e5f335d480103dc8c486a7e875b4b3e29f8c6e962d8d0b13c3e49',
      ),
      'mistral': (
        count: 15,
        sha256:
            'b567091bc855275ac793bc20eaec6c1bea0c25943e9443344b1e8ffd9d6ec64a',
      ),
      'groq': (
        count: 5,
        sha256:
            'aca7f64b9857ed7baad9adb670c6d3a5b580ea39e92ab64cdebae0188138ba6e',
      ),
      'cerebras': (
        count: 2,
        sha256:
            '6892b2597131a8ca26aaf27683bd072d633d915dfa5c9ac575780da07e6e4b87',
      ),
      'minimax': (
        count: 4,
        sha256:
            '250fad585ea2c8322121b04bbd62de8a110064a5a86c5146204fc26fd7628516',
      ),
      'minimax-cn': (
        count: 4,
        sha256:
            '250fad585ea2c8322121b04bbd62de8a110064a5a86c5146204fc26fd7628516',
      ),
      'kimi-coding': (
        count: 6,
        sha256:
            'e93e5b2ecb5c45c17e2e971dc92e2b5fd592a459ea1afa1a726fb5ce5fa421d9',
      ),
      'moonshotai': (
        count: 6,
        sha256:
            'a0e80524fdbf7e9dc5d49a1172f3f507777451c8e44cfd66ea7b23be64f694da',
      ),
      'moonshotai-cn': (
        count: 6,
        sha256:
            'a0e80524fdbf7e9dc5d49a1172f3f507777451c8e44cfd66ea7b23be64f694da',
      ),
      'qwen-token-plan': (
        count: 20,
        sha256:
            '733a26b45bc7c13121bd65654af33eeee22cd49ee879a9f0adaac8f39cde2f9e',
      ),
      'qwen-token-plan-cn': (
        count: 20,
        sha256:
            '733a26b45bc7c13121bd65654af33eeee22cd49ee879a9f0adaac8f39cde2f9e',
      ),
      'qwen-token-plan-individual': (
        count: 13,
        sha256:
            'ef398a5638ef5edf9b3ea8494c7b1b7f0a26c0dd717452e43ab19a416cf1edf1',
      ),
      'qwen-token-plan-individual-cn': (
        count: 13,
        sha256:
            'ef398a5638ef5edf9b3ea8494c7b1b7f0a26c0dd717452e43ab19a416cf1edf1',
      ),
    };
    const expectedFullCatalogSha256 =
        'b7f313307c31c9ce14ea929f5622398e2e109bb8e5f07b3491352ca7d6811210';

    Map<String, Object?> serializeRule(AgentReasoningModelRule rule) => {
      'api': rule.api.name,
      'levels': [for (final level in rule.levels) level.name],
      'levelMap': {
        for (final entry in rule.levelMap.entries) entry.key.name: entry.value,
      },
      'supportsReasoningEffort': rule.supportsReasoningEffort,
      'requiresReasoningContent': rule.requiresReasoningContent,
      'allowEmptySignature': rule.allowEmptySignature,
      'alwaysIncludeEncryptedReasoning': rule.alwaysIncludeEncryptedReasoning,
      'thinkingBudgets': {
        for (final entry in rule.thinkingBudgets.entries)
          entry.key.name: entry.value,
      },
      'disabledEffort': rule.disabledEffort,
      'contextWindow': rule.contextWindow,
      'maxOutputTokens': rule.maxOutputTokens,
      'explicitlyDisabled': [
        for (final level in ThinkingLevel.values)
          if (rule.explicitlyDisables(level)) level.name,
      ],
      'mappedLevels': {
        for (final level in ThinkingLevel.values)
          level.name: rule.mappedLevel(level),
      },
    };

    test(
      'matches pre-dedup catalog bit-for-bit across all 542 entries and fields',
      () {
        expect(
          piReasoningModelCatalog.keys.toList(),
          expectedProviderSnapshots.keys.toList(),
        );

        var totalEntries = 0;
        final fullMap = <String, Map<String, Object?>>{};
        for (final providerEntry in piReasoningModelCatalog.entries) {
          final providerMap = <String, Object?>{
            for (final modelEntry in providerEntry.value.entries)
              modelEntry.key: serializeRule(modelEntry.value),
          };
          totalEntries += providerMap.length;
          fullMap[providerEntry.key] = providerMap;

          final expected = expectedProviderSnapshots[providerEntry.key]!;
          expect(
            providerMap.length,
            expected.count,
            reason: '${providerEntry.key} model count',
          );
          expect(
            sha256.convert(utf8.encode(jsonEncode(providerMap))).toString(),
            expected.sha256,
            reason: '${providerEntry.key} effective rule snapshot',
          );
        }

        expect(totalEntries, 542);
        expect(
          sha256.convert(utf8.encode(jsonEncode(fullMap))).toString(),
          expectedFullCatalogSha256,
        );
      },
    );

    test(
      'preserves constructor defaults, non-defaults, and explicit null levelMap entries',
      () {
        final wrappedOpenRouter =
            piReasoningModelCatalog['openrouter']!['nvidia/nemotron-3-nano-omni-30b-a3b-reasoning:free']!;
        expect(wrappedOpenRouter.api, AgentReasoningApi.openRouter);
        expect(wrappedOpenRouter.supportsReasoningEffort, isTrue);
        expect(wrappedOpenRouter.levelMap, isEmpty);
        expect(wrappedOpenRouter.contextWindow, 256000);
        expect(wrappedOpenRouter.maxOutputTokens, 65536);

        final explicitNullMap =
            piReasoningModelCatalog['openrouter']!['nvidia/nemotron-3-super-120b-a12b']!;
        expect(explicitNullMap.levelMap[ThinkingLevel.off], 'none');
        for (final disabled in const [
          ThinkingLevel.minimal,
          ThinkingLevel.high,
          ThinkingLevel.xhigh,
          ThinkingLevel.max,
        ]) {
          expect(explicitNullMap.levelMap.containsKey(disabled), isTrue);
          expect(explicitNullMap.levelMap[disabled], isNull);
          expect(explicitNullMap.explicitlyDisables(disabled), isTrue);
        }

        final xaiGrok = piReasoningModelCatalog['xai']!['grok-4.3']!;
        expect(xaiGrok.supportsReasoningEffort, isFalse);
        expect(xaiGrok.alwaysIncludeEncryptedReasoning, isTrue);
        expect(xaiGrok.explicitlyDisables(ThinkingLevel.minimal), isTrue);
        expect(xaiGrok.explicitlyDisables(ThinkingLevel.max), isTrue);

        final geminiPro = piReasoningModelCatalog['google']!['gemini-2.5-pro']!;
        expect(geminiPro.supportsReasoningEffort, isFalse);
        expect(geminiPro.thinkingBudgets, const {
          ThinkingLevel.minimal: 128,
          ThinkingLevel.low: 2048,
          ThinkingLevel.medium: 8192,
          ThinkingLevel.high: 32768,
        });

        final gemini31 =
            piReasoningModelCatalog['google']!['gemini-3.1-pro-preview']!;
        expect(gemini31.supportsReasoningEffort, isFalse);
        expect(gemini31.disabledEffort, 'LOW');
        expect(gemini31.explicitlyDisables(ThinkingLevel.off), isTrue);
      },
    );
  });
}
