import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/agent_protocol.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/agent_reasoning_model_rule.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/assistant_model_capability.dart';
import 'package:nai_launcher/data/models/prompt_assistant/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/anthropic_messages_adapter.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/gemini_generate_content_adapter.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/openai_chat_completions_adapter.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/openai_responses_adapter.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/prompt_assistant_adapter.dart';

void main() {
  group('Pi provider-native reasoning request mapping', () {
    for (final (preset, model, adapter, highControls) in [
      (
        ProviderPreset.deepseek,
        'deepseek-chat',
        const OpenAiChatCompletionsAdapter(),
        {
          'thinking': {'type': 'enabled'},
        },
      ),
      (
        ProviderPreset.deepseek,
        'deepseek-reasoner',
        const OpenAiChatCompletionsAdapter(),
        {
          'thinking': {'type': 'enabled'},
        },
      ),
      (
        ProviderPreset.mistral,
        'magistral-medium-latest',
        const OpenAiChatCompletionsAdapter(),
        {'reasoning_effort': 'high'},
      ),
      (
        ProviderPreset.kimiCoding,
        'kimi-for-coding',
        const OpenAiChatCompletionsAdapter(),
        {'reasoning_effort': 'high'},
      ),
      (
        ProviderPreset.xai,
        'grok-4.6',
        const OpenAiResponsesAdapter(),
        {
          'reasoning': {'effort': 'high', 'summary': 'auto'},
        },
      ),
    ]) {
      test('$model replays tool history at model default and high', () async {
        final provider = preset.createConfig();
        final capability = AgentChatModelCapability.resolve(provider, model);
        for (final level in [null, 'high']) {
          final payload = await _capture(
            adapter,
            _request(
              provider.protocol,
              capability.resolveReasoningRequest(level)!,
              provider: provider,
              model: model,
              messages: [
                UserMessage.text('look it up'),
                AssistantMessage(
                  provider: provider.id,
                  model: model,
                  content: const [
                    AssistantThinkingContent('need lookup'),
                    ToolCallContent(
                      id: 'call_1',
                      name: 'lookup',
                      arguments: {},
                    ),
                  ],
                  stopReason: StopReason.toolUse,
                ),
                ToolResultMessage(
                  toolCallId: 'call_1',
                  toolName: 'lookup',
                  content: const [ToolResultTextContent('found')],
                ),
              ],
            ),
          );
          final assistant = (payload['messages'] as List?)
              ?.whereType<Map>()
              .firstWhere((m) => m['role'] == 'assistant');
          switch (preset) {
            case ProviderPreset.deepseek:
              expect(assistant?['reasoning_content'], 'need lookup');
            case ProviderPreset.mistral:
              expect(assistant?['content'], [
                {
                  'type': 'thinking',
                  'thinking': [
                    {'type': 'text', 'text': 'need lookup'},
                  ],
                },
              ]);
            case ProviderPreset.kimiCoding:
              expect(assistant?['reasoning_content'], 'need lookup');
            case ProviderPreset.xai:
              expect(payload['include'], ['reasoning.encrypted_content']);
            default:
              fail('Unexpected preset $preset');
          }
          final controls = {
            for (final field in [
              'reasoning',
              'reasoning_effort',
              'thinking',
              'prompt_mode',
              'output_config',
              'enable_thinking',
            ])
              if (payload.containsKey(field)) field: payload[field],
          };
          expect(controls, level == null ? {} : highControls);
        }
      });
    }
    test('provider payloads use the effective Pi model output limit', () async {
      final responses = await _capture(
        const OpenAiResponsesAdapter(),
        _request(
          ProviderProtocol.openaiResponses,
          const AgentReasoningRequest(
            api: AgentReasoningApi.openAiResponses,
            enabled: true,
            effort: 'high',
          ),
          maxOutputTokens: 1,
          modelMaxOutputTokens: 8,
        ),
      );
      final chat = await _capture(
        const OpenAiChatCompletionsAdapter(),
        _request(
          ProviderProtocol.openaiChatCompletions,
          const AgentReasoningRequest(
            api: AgentReasoningApi.openAiCompletions,
            enabled: true,
            effort: 'high',
          ),
          modelMaxOutputTokens: 7000,
        ),
      );
      final gemini = await _capture(
        const GeminiGenerateContentAdapter(),
        _request(
          ProviderProtocol.geminiGenerateContent,
          const AgentReasoningRequest(
            api: AgentReasoningApi.geminiLevel,
            enabled: true,
            effort: 'HIGH',
          ),
          modelMaxOutputTokens: 6000,
        ),
      );

      expect(responses['max_output_tokens'], 16);
      expect(chat['max_completion_tokens'], 7000);
      expect((gemini['generationConfig'] as Map)['maxOutputTokens'], 6000);
    });

    test(
      'OpenAI and xAI Responses use nested effort and replay metadata',
      () async {
        final payload = await _capture(
          const OpenAiResponsesAdapter(),
          _request(
            ProviderProtocol.openaiResponses,
            const AgentReasoningRequest(
              api: AgentReasoningApi.openAiResponses,
              enabled: true,
              effort: 'xhigh',
            ),
          ),
        );

        expect(payload['reasoning'], {'effort': 'xhigh', 'summary': 'auto'});
        expect(payload['include'], ['reasoning.encrypted_content']);
      },
    );

    test(
      'xAI keeps encrypted reasoning replay enabled while effort is off',
      () async {
        final payload = await _capture(
          const OpenAiResponsesAdapter(),
          _request(
            ProviderProtocol.openaiResponses,
            const AgentReasoningRequest(
              api: AgentReasoningApi.openAiResponses,
              enabled: false,
              alwaysIncludeEncryptedReasoning: true,
            ),
          ),
        );

        expect(payload['reasoning'], {'effort': 'none', 'summary': 'auto'});
        expect(payload['include'], ['reasoning.encrypted_content']);
      },
    );

    test(
      'OpenRouter uses reasoning.effort instead of reasoning_effort',
      () async {
        final payload = await _capture(
          const OpenAiChatCompletionsAdapter(),
          _request(
            ProviderProtocol.openaiChatCompletions,
            const AgentReasoningRequest(
              api: AgentReasoningApi.openRouter,
              enabled: true,
              effort: 'high',
            ),
          ),
        );

        expect(payload['reasoning'], {'effort': 'high'});
        expect(payload, isNot(contains('reasoning_effort')));
      },
    );

    test(
      'DeepSeek toggles thinking without inventing unsupported effort',
      () async {
        final payload = await _capture(
          const OpenAiChatCompletionsAdapter(),
          _request(
            ProviderProtocol.openaiChatCompletions,
            const AgentReasoningRequest(
              api: AgentReasoningApi.deepSeek,
              enabled: true,
            ),
          ),
        );

        expect(payload['thinking'], {'type': 'enabled'});
        expect(payload['max_tokens'], 128000);
        expect(payload, isNot(contains('max_completion_tokens')));
        expect(payload, isNot(contains('reasoning_effort')));
      },
    );

    test('Qwen sends enable_thinking and its mapped effort', () async {
      final payload = await _capture(
        const OpenAiChatCompletionsAdapter(),
        _request(
          ProviderProtocol.openaiChatCompletions,
          const AgentReasoningRequest(
            api: AgentReasoningApi.qwen,
            enabled: true,
            effort: 'max',
          ),
        ),
      );

      expect(payload['enable_thinking'], isTrue);
      expect(payload['reasoning_effort'], 'max');
      expect(payload['max_completion_tokens'], 128000);
    });

    test('Groq Cerebras and Kimi K3 use OpenAI-compatible effort', () async {
      final payload = await _capture(
        const OpenAiChatCompletionsAdapter(),
        _request(
          ProviderProtocol.openaiChatCompletions,
          const AgentReasoningRequest(
            api: AgentReasoningApi.openAiCompletions,
            enabled: true,
            effort: 'high',
          ),
        ),
      );

      expect(payload['reasoning_effort'], 'high');
      expect(payload, isNot(contains('thinking')));
    });

    test('Mistral separates prompt mode from effort models', () async {
      final promptMode = await _capture(
        const OpenAiChatCompletionsAdapter(),
        _request(
          ProviderProtocol.openaiChatCompletions,
          const AgentReasoningRequest(
            api: AgentReasoningApi.mistralPromptMode,
            enabled: true,
          ),
        ),
      );
      final effort = await _capture(
        const OpenAiChatCompletionsAdapter(),
        _request(
          ProviderProtocol.openaiChatCompletions,
          const AgentReasoningRequest(
            api: AgentReasoningApi.mistralEffort,
            enabled: true,
            effort: 'high',
          ),
        ),
      );

      expect(promptMode['prompt_mode'], 'reasoning');
      expect(promptMode, isNot(contains('reasoning_effort')));
      expect(effort['reasoning_effort'], 'high');
      expect(effort, isNot(contains('prompt_mode')));

      final replay = await _capture(
        const OpenAiChatCompletionsAdapter(),
        _request(
          ProviderProtocol.openaiChatCompletions,
          const AgentReasoningRequest(
            api: AgentReasoningApi.mistralPromptMode,
            enabled: true,
          ),
          messages: [
            AssistantMessage(
              content: const [
                AssistantThinkingContent('reason'),
                AssistantTextContent('answer'),
              ],
              stopReason: StopReason.stop,
            ),
          ],
        ),
      );
      final assistant = (replay['messages'] as List).last as Map;
      expect(assistant['content'], [
        {
          'type': 'thinking',
          'thinking': [
            {'type': 'text', 'text': 'reason'},
          ],
        },
        {'type': 'text', 'text': 'answer'},
      ]);
    });

    test(
      'Anthropic and MiniMax budget thinking uses Pi token budgets',
      () async {
        final payload = await _capture(
          const AnthropicMessagesAdapter(),
          _request(
            ProviderProtocol.anthropicMessages,
            const AgentReasoningRequest(
              api: AgentReasoningApi.anthropicBudget,
              enabled: true,
              budgetTokens: 8192,
            ),
            maxOutputTokens: 4096,
          ),
        );

        expect(payload['thinking'], {
          'type': 'enabled',
          'budget_tokens': 8192,
          'display': 'summarized',
        });
        expect(payload['max_tokens'], 12288);
      },
    );

    test(
      'adaptive Anthropic and Kimi coding use output_config effort',
      () async {
        final payload = await _capture(
          const AnthropicMessagesAdapter(),
          _request(
            ProviderProtocol.anthropicMessages,
            const AgentReasoningRequest(
              api: AgentReasoningApi.anthropicAdaptive,
              enabled: true,
              effort: 'xhigh',
            ),
          ),
        );

        expect(payload['thinking'], {
          'type': 'adaptive',
          'display': 'summarized',
        });
        expect(payload['output_config'], {'effort': 'xhigh'});
      },
    );

    test('Gemini 2.5 uses thinkingBudget', () async {
      final payload = await _capture(
        const GeminiGenerateContentAdapter(),
        _request(
          ProviderProtocol.geminiGenerateContent,
          const AgentReasoningRequest(
            api: AgentReasoningApi.geminiBudget,
            enabled: true,
            budgetTokens: 2048,
          ),
        ),
      );

      expect((payload['generationConfig'] as Map)['thinkingConfig'], {
        'includeThoughts': true,
        'thinkingBudget': 2048,
      });
    });

    test('explicit off null omits provider reasoning fields', () async {
      final responses = await _capture(
        const OpenAiResponsesAdapter(),
        _request(
          ProviderProtocol.openaiResponses,
          const AgentReasoningRequest(
            api: AgentReasoningApi.openAiResponses,
            enabled: false,
            sendWhenDisabled: false,
          ),
        ),
      );
      final openRouter = await _capture(
        const OpenAiChatCompletionsAdapter(),
        _request(
          ProviderProtocol.openaiChatCompletions,
          const AgentReasoningRequest(
            api: AgentReasoningApi.openRouter,
            enabled: false,
            sendWhenDisabled: false,
          ),
        ),
      );
      final deepSeek = await _capture(
        const OpenAiChatCompletionsAdapter(),
        _request(
          ProviderProtocol.openaiChatCompletions,
          const AgentReasoningRequest(
            api: AgentReasoningApi.deepSeek,
            enabled: false,
            sendWhenDisabled: false,
          ),
        ),
      );
      final anthropic = await _capture(
        const AnthropicMessagesAdapter(),
        _request(
          ProviderProtocol.anthropicMessages,
          const AgentReasoningRequest(
            api: AgentReasoningApi.anthropicAdaptive,
            enabled: false,
            sendWhenDisabled: false,
          ),
        ),
      );

      expect(responses, isNot(contains('reasoning')));
      expect(responses, isNot(contains('include')));
      expect(openRouter, isNot(contains('reasoning')));
      expect(deepSeek, isNot(contains('thinking')));
      expect(anthropic, isNot(contains('thinking')));
    });

    test('Gemini 3 disabled reasoning uses its hidden minimum', () async {
      final payload = await _capture(
        const GeminiGenerateContentAdapter(),
        _request(
          ProviderProtocol.geminiGenerateContent,
          const AgentReasoningRequest(
            api: AgentReasoningApi.geminiLevel,
            enabled: false,
            effort: 'LOW',
            sendWhenDisabled: true,
          ),
        ),
      );

      expect((payload['generationConfig'] as Map)['thinkingConfig'], {
        'thinkingLevel': 'LOW',
      });
    });

    test('Gemini 3 and Gemma 4 use thinkingLevel', () async {
      final payload = await _capture(
        const GeminiGenerateContentAdapter(),
        _request(
          ProviderProtocol.geminiGenerateContent,
          const AgentReasoningRequest(
            api: AgentReasoningApi.geminiLevel,
            enabled: true,
            effort: 'HIGH',
          ),
        ),
      );

      expect((payload['generationConfig'] as Map)['thinkingConfig'], {
        'includeThoughts': true,
        'thinkingLevel': 'HIGH',
      });
    });

    test('Mistral effort sends reasoning_effort=none for explicit off', () async {
      final provider = ProviderPreset.mistral.createConfig();
      final capability = AgentChatModelCapability.resolve(
        provider,
        'magistral-medium-latest',
      );
      final payload = await _capture(
        const OpenAiChatCompletionsAdapter(),
        _request(
          provider.protocol,
          capability.resolveReasoningRequest('off')!,
          provider: provider,
          model: 'magistral-medium-latest',
        ),
      );

      expect(payload['reasoning_effort'], 'none');
      expect(payload.containsKey('prompt_mode'), isFalse);
    });

    test('Qwen budget models cap thinking with thinking_budget', () async {
      // Pi 1.10.0 #13023: toggle-only qwen3.6/3.7 models cap reasoning with a
      // top-level budget that leaves 1024 tokens of max_tokens for the answer.
      final provider = ProviderPreset.qwenTokenPlan.createConfig();
      final metadata = AssistantModelCatalog.resolveProvider(
        provider: provider,
        model: 'qwen3.6-plus',
      );
      expect(metadata.selectableThinkingLevels, [
        ThinkingLevel.off,
        ThinkingLevel.minimal,
        ThinkingLevel.low,
        ThinkingLevel.medium,
        ThinkingLevel.high,
      ]);
      Future<Map<String, dynamic>> payloadFor(
        String level, {
        int? maxOutputTokens,
      }) => _capture(
        const OpenAiChatCompletionsAdapter(),
        _request(
          provider.protocol,
          metadata.resolveReasoningRequest(level)!,
          provider: provider,
          model: 'qwen3.6-plus',
          maxOutputTokens: maxOutputTokens,
          modelMaxOutputTokens: metadata.maxOutputTokens,
        ),
      );

      final medium = await payloadFor('medium');
      expect(medium['enable_thinking'], isTrue);
      expect(medium['thinking_budget'], 8192);
      expect(medium.containsKey('reasoning_effort'), isFalse);
      expect((await payloadFor('minimal'))['thinking_budget'], 1024);
      expect((await payloadFor('high'))['thinking_budget'], 16384);
      expect(
        (await payloadFor('high', maxOutputTokens: 4096))['thinking_budget'],
        3072,
      );
      expect(
        (await payloadFor('high', maxOutputTokens: 1024)).keys,
        isNot(contains('thinking_budget')),
      );
      final off = await payloadFor('off');
      expect(off['enable_thinking'], isFalse);
      expect(off.keys, isNot(contains('thinking_budget')));
    });

    test('Qwen toggle models can turn thinking off without a mapped effort', () async {
      // Pi 1.10.0 #12996: qwen3.8 no longer clamps off to low; qwen4-max maps
      // off to "none", which Pi never sends for the qwen thinking format.
      final provider = ProviderPreset.qwenTokenPlan.createConfig();
      for (final model in ['qwen3.8-max', 'qwen4-max']) {
        final metadata = AssistantModelCatalog.resolveProvider(
          provider: provider,
          model: model,
        );
        expect(metadata.thinkingLevels, contains(ThinkingLevel.off));
        final off = await _capture(
          const OpenAiChatCompletionsAdapter(),
          _request(
            provider.protocol,
            metadata.resolveReasoningRequest('off')!,
            provider: provider,
            model: model,
          ),
        );
        expect(off['enable_thinking'], isFalse, reason: model);
        expect(off.keys, isNot(contains('reasoning_effort')), reason: model);
      }
    });

    test('Gemini budget models use the high budget for xhigh', () {
      // Pi 1.10.0 getGoogleBudget: budgets stop at high.
      const metadata = AssistantModelMetadata(
        contextWindow: 1000000,
        maxOutputTokens: 65536,
        thinkingLevels: [ThinkingLevel.high, ThinkingLevel.xhigh],
        reasoningRule: AgentReasoningModelRule(
          api: AgentReasoningApi.geminiBudget,
          levels: [ThinkingLevel.high, ThinkingLevel.xhigh],
          levelMap: {ThinkingLevel.xhigh: 'xhigh'},
          thinkingBudgets: {ThinkingLevel.high: 24576},
          contextWindow: 1000000,
          maxOutputTokens: 65536,
        ),
      );
      expect(metadata.resolveReasoningRequest('xhigh')!.budgetTokens, 24576);
      expect(metadata.resolveReasoningRequest('high')!.budgetTokens, 24576);
    });
  });
}

Future<Map<String, dynamic>> _capture(
  PromptAssistantProviderAdapter adapter,
  AgentChatRequest request,
) async {
  final capture = _CaptureAdapter();
  final dio = Dio()..httpClientAdapter = capture;
  try {
    await adapter
        .completeAgent(dio: dio, request: request, cancelToken: CancelToken())
        .toList();
    return capture.options!.data as Map<String, dynamic>;
  } finally {
    dio.close(force: true);
  }
}

AgentChatRequest _request(
  ProviderProtocol protocol,
  AgentReasoningRequest reasoningRequest, {
  ProviderConfig? provider,
  String model = 'model',
  int? maxOutputTokens,
  int modelMaxOutputTokens = 128000,
  List<Message>? messages,
}) => AgentChatRequest(
  sessionId: 'session',
  provider:
      provider ??
      ProviderConfig(
        id: 'provider',
        name: 'Provider',
        protocol: protocol,
        baseUrl: 'https://example.test',
      ),
  model: model,
  systemPrompt: 'system',
  messages: messages ?? [UserMessage.text('hello')],
  tools: const [],
  apiKey: null,
  maxOutputTokens: maxOutputTokens,
  modelMaxOutputTokens: modelMaxOutputTokens,
  reasoning: reasoningRequest.enabled == true ? 'high' : null,
  reasoningRequest: reasoningRequest,
);

class _CaptureAdapter implements HttpClientAdapter {
  RequestOptions? options;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    this.options = options;
    return ResponseBody.fromString(
      '',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/event-stream'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
