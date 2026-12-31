import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/agent_protocol.dart';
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

  test('Gemini IDs without a version take levels and tool-call ids', () {
    // Pi 1.11 sets both in the catalog; the ID alone used to mean a budget.
    final provider = ProviderPreset.gemini.createConfig();
    for (final id in [
      'gemini-helium',
      'gemini-pro-latest',
      'gemini-robotics-er-2-preview',
      'gemini-flash-latest',
      'gemini-flash-lite-latest',
    ]) {
      final metadata = AssistantModelCatalog.resolveProvider(
        provider: provider,
        model: id,
      );
      for (final level in [null, 'off', 'high']) {
        expect(
          metadata.resolveReasoningRequest(level)?.requiresToolCallId,
          isTrue,
          reason: '$id/$level',
        );
      }
      expect(geminiThinkingConfig(metadata.resolveReasoningRequest('high')), {
        'includeThoughts': true,
        'thinkingLevel': 'HIGH',
      }, reason: id);
    }
    for (final id in ['gemini-2.5-flash', 'gemma-4-31b-it']) {
      expect(
        AssistantModelCatalog.resolveProvider(
          provider: provider,
          model: id,
        ).resolveReasoningRequest('high')?.requiresToolCallId,
        isFalse,
        reason: id,
      );
    }
  });

  test('Gemini Flash Latest no longer offers the minimal level', () {
    // Google rejects it; the alias used to copy the levels of an older model.
    final metadata = AssistantModelCatalog.resolveProvider(
      provider: ProviderPreset.gemini.createConfig(),
      model: 'gemini-flash-latest',
    );
    expect(metadata.selectableThinkingLevels, [
      ThinkingLevel.low,
      ThinkingLevel.medium,
      ThinkingLevel.high,
    ]);
    expect(
      geminiThinkingConfig(metadata.resolveReasoningRequest('off')),
      containsPair('thinkingLevel', 'LOW'),
    );
  });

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

    for (final legacy in ['deepseek-v4-flash', 'deepseek-v4-flash-vision-exp']) {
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
      expect(name('gpt-6.3-astra'), 'GPT-6.3 Astra');
      expect(
        AssistantModelCatalog.catalogProfile(
          provider: openai,
          model: 'GPT-4O',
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
}
