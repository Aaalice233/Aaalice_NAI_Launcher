import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/agent_types.dart';
import 'package:nai_launcher/core/agent/harness/llm_helpers.dart';
import 'package:nai_launcher/presentation/prompt_assistant/models/agent_protocol.dart';
import 'package:nai_launcher/data/models/prompt_assistant/prompt_assistant_models.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/anthropic_messages_adapter.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/gemini_generate_content_adapter.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/openai_chat_completions_adapter.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/openai_responses_adapter.dart';
import 'package:nai_launcher/presentation/prompt_assistant/services/provider_adapters/prompt_assistant_adapter.dart';

bool _isRetryable(AgentWireError error) => isRetryableAssistantError(
  AssistantMessage(
    content: const [],
    stopReason: StopReason.error,
    errorMessage: error.message,
  ),
);

void main() {
  test('streaming HTTP errors preserve the provider response body', () async {
    final dio = Dio()
      ..httpClientAdapter = _ErrorAdapter(
        '{"error":{"message":"Thinking level LOW is not supported"}}',
      );
    addTearDown(dio.close);

    final events = await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.geminiGenerateContent),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(
      events.whereType<AgentWireError>().single.message,
      contains('Thinking level LOW is not supported'),
    );
  });

  test(
    'OpenAI chat stream does not emit finish after an error event',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _SseAdapter(
          'data: {"error":{"message":"upstream failed"}}\n\n'
          'data: [DONE]\n\n',
        );
      addTearDown(dio.close);

      final events = await const OpenAiChatCompletionsAdapter()
          .completeAgent(
            dio: dio,
            request: _request(ProviderProtocol.openaiChatCompletions),
            cancelToken: CancelToken(),
          )
          .toList();

      expect(events.whereType<AgentWireError>(), hasLength(1));
      expect(events.whereType<AgentWireFinish>(), isEmpty);
    },
  );

  test('Mistral typed content emits thinking and visible text', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'data: {"choices":[{"delta":{"content":['
        '{"type":"thinking","thinking":[{"type":"text","text":"reason"}]},'
        '{"type":"text","text":"answer"}'
        ']},"finish_reason":"stop"}]}\n\n'
        'data: [DONE]\n\n',
      );
    addTearDown(dio.close);

    final events = await const OpenAiChatCompletionsAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.openaiChatCompletions),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(events.whereType<AgentWireThinkingDelta>().single.delta, 'reason');
    expect(events.whereType<AgentWireTextDelta>().single.delta, 'answer');
    expect(events.whereType<AgentWireFinish>(), hasLength(1));
  });

  test('OpenAI chat rejects a truncated stream', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'data: {"choices":[{"delta":{"content":"partial"}}]}\n\n',
      );
    addTearDown(dio.close);

    final events = await const OpenAiChatCompletionsAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.openaiChatCompletions),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(events.whereType<AgentWireError>(), hasLength(1));
    expect(events.whereType<AgentWireFinish>(), isEmpty);
    expect(_isRetryable(events.whereType<AgentWireError>().single), isTrue);
  });

  test('DeepSeek replays reasoning content before tool results', () async {
    final capture = _CaptureAdapter();
    final dio = Dio()..httpClientAdapter = capture;
    addTearDown(dio.close);

    await const OpenAiChatCompletionsAdapter()
        .completeAgent(
          dio: dio,
          request: AgentChatRequest(
            sessionId: 'session',
            provider: const ProviderConfig(
              id: 'deepseek',
              name: 'DeepSeek',
              protocol: ProviderProtocol.openaiChatCompletions,
              preset: ProviderPreset.deepseek,
              baseUrl: 'https://example.test',
            ),
            model: 'deepseek-v4-pro',
            systemPrompt: 'system',
            messages: [
              UserMessage.text('show recent images'),
              AssistantMessage(
                content: const [
                  AssistantThinkingContent('I should inspect the gallery.'),
                  ToolCallContent(
                    id: 'call-1',
                    name: 'list_recent_images',
                    arguments: {},
                  ),
                ],
                stopReason: StopReason.toolUse,
              ),
              ToolResultMessage(
                toolCallId: 'call-1',
                toolName: 'list_recent_images',
                content: const [ToolResultTextContent('image.png')],
                isError: false,
              ),
            ],
            tools: const [],
            apiKey: null,
            reasoning: 'high',
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    final messages =
        (capture.options!.data as Map<String, dynamic>)['messages'] as List;
    final assistant = messages.cast<Map>().firstWhere(
      (message) => message['role'] == 'assistant',
    );
    expect(assistant['reasoning_content'], 'I should inspect the gallery.');
    expect((messages.last as Map)['tool_call_id'], 'call-1');
    final payload = capture.options!.data as Map<String, dynamic>;
    expect(payload['model'], 'deepseek-v4-pro');
    expect(payload['thinking'], {'type': 'enabled'});
  });

  test('DeepSeek Agent uses the official chat completions endpoint', () async {
    final capture = _CaptureAdapter();
    final dio = Dio()..httpClientAdapter = capture;
    addTearDown(dio.close);
    final base = _request(ProviderProtocol.openaiChatCompletions);

    await const OpenAiChatCompletionsAdapter()
        .completeAgent(
          dio: dio,
          request: AgentChatRequest(
            sessionId: base.sessionId,
            provider: const ProviderConfig(
              id: 'deepseek',
              name: 'DeepSeek',
              protocol: ProviderProtocol.openaiChatCompletions,
              preset: ProviderPreset.deepseek,
              baseUrl: 'https://api.deepseek.com',
            ),
            model: 'deepseek-v4-flash',
            systemPrompt: base.systemPrompt,
            messages: base.messages,
            tools: base.tools,
            apiKey: null,
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(
      capture.options!.uri.toString(),
      'https://api.deepseek.com/chat/completions',
    );
    final payload = capture.options!.data as Map<String, dynamic>;
    expect(payload['model'], 'deepseek-v4-flash');
    expect(payload, isNot(contains('thinking')));
    expect(payload, isNot(contains('reasoning_effort')));
  });

  test(
    'DeepSeek tool replay keeps tool pairing without image_url payloads',
    () async {
      final capture = _CaptureAdapter();
      final dio = Dio()..httpClientAdapter = capture;
      addTearDown(dio.close);

      await const OpenAiChatCompletionsAdapter()
          .completeAgent(
            dio: dio,
            request: AgentChatRequest(
              sessionId: 'session',
              provider: ProviderPreset.deepseek.createConfig(id: 'deepseek'),
              model: 'deepseek-v4-flash',
              systemPrompt: 'system',
              messages: [
                UserMessage(
                  content: [
                    const UserTextContent('show recent images'),
                    const UserImageContent(
                      ImageContent(
                        source: ImageSource.base64(
                          mimeType: 'image/png',
                          base64Data: 'AA==',
                        ),
                      ),
                    ),
                  ],
                ),
                AssistantMessage(
                  content: const [
                    ToolCallContent(
                      id: 'recent-1',
                      name: 'get_recent_images',
                      arguments: {'limit': 1},
                    ),
                  ],
                  stopReason: StopReason.toolUse,
                ),
                ToolResultMessage(
                  toolCallId: 'recent-1',
                  toolName: 'get_recent_images',
                  content: [
                    const ToolResultTextContent(
                      '{"files":["recent.png"],"count":1}',
                    ),
                    const ToolResultImageContent(
                      ImageContent(
                        source: ImageSource.base64(
                          mimeType: 'image/png',
                          base64Data: 'AA==',
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              tools: const [],
              apiKey: null,
            ),
            cancelToken: CancelToken(),
          )
          .toList();

      final payload = capture.options!.data as Map<String, dynamic>;
      final messages = (payload['messages'] as List).cast<Map>();
      expect(payload.toString(), isNot(contains('image_url')));
      expect(
        messages.where((message) => message['role'] == 'user'),
        hasLength(1),
      );
      expect(
        messages.firstWhere((message) => message['role'] == 'user')['content'],
        'show recent images',
      );
      final tool = messages.firstWhere((message) => message['role'] == 'tool');
      expect(tool['tool_call_id'], 'recent-1');
      expect(tool['content'], contains('recent.png'));
    },
  );

  test('image-capable OpenAI replay keeps image_url content', () async {
    final capture = _CaptureAdapter();
    final dio = Dio()..httpClientAdapter = capture;
    addTearDown(dio.close);

    await const OpenAiChatCompletionsAdapter()
        .completeAgent(
          dio: dio,
          request: AgentChatRequest(
            sessionId: 'session',
            provider: ProviderPreset.openaiChat.createConfig(id: 'openai'),
            model: 'gpt-4.1-mini',
            systemPrompt: 'system',
            messages: [
              UserMessage(
                content: const [
                  UserTextContent('inspect this'),
                  UserImageContent(
                    ImageContent(
                      source: ImageSource.base64(
                        mimeType: 'image/png',
                        base64Data: 'AA==',
                      ),
                    ),
                  ),
                ],
              ),
              AssistantMessage(
                content: const [
                  ToolCallContent(
                    id: 'preview-1',
                    name: 'preview_generated_image',
                    arguments: {},
                  ),
                ],
                stopReason: StopReason.toolUse,
              ),
              ToolResultMessage(
                toolCallId: 'preview-1',
                toolName: 'preview_generated_image',
                content: const [
                  ToolResultTextContent('preview ready'),
                  ToolResultImageContent(
                    ImageContent(
                      source: ImageSource.base64(
                        mimeType: 'image/png',
                        base64Data: 'AA==',
                      ),
                    ),
                  ),
                ],
              ),
            ],
            tools: const [],
            apiKey: null,
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    final payload = capture.options!.data as Map<String, dynamic>;
    final messages = (payload['messages'] as List).cast<Map>();
    final imageMessages = messages
        .where((message) => message['role'] == 'user')
        .where(
          (message) => (message['content'] as List).cast<Map>().any(
            (part) => part['type'] == 'image_url',
          ),
        );
    expect(imageMessages, hasLength(2));
    expect(messages.firstWhere((message) => message['role'] == 'tool'), {
      'role': 'tool',
      'tool_call_id': 'preview-1',
      'content': 'preview ready',
    });
  });

  test('Gemini emits each SSE delta before the response completes', () async {
    final adapter = _ControlledSseAdapter(
      first:
          'data: {"candidates":[{"content":{"parts":[{"text":"first"}]}}]}\n\n',
      second:
          'data: {"candidates":[{"content":{"parts":[{"text":"second"}]},"finishReason":"STOP"}]}\n\n',
    );
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);
    final iterator = StreamIterator(
      const GeminiGenerateContentAdapter().completeAgent(
        dio: dio,
        request: _request(ProviderProtocol.geminiGenerateContent),
        cancelToken: CancelToken(),
      ),
    );
    addTearDown(iterator.cancel);

    expect(await iterator.moveNext(), isTrue);
    expect(iterator.current, isA<AgentWireTextDelta>());
    expect((iterator.current as AgentWireTextDelta).delta, 'first');
    expect(adapter.released, isFalse);

    adapter.release();
    final remaining = <AgentWireEvent>[];
    while (await iterator.moveNext()) {
      remaining.add(iterator.current);
    }
    expect(remaining.whereType<AgentWireTextDelta>().single.delta, 'second');
    expect(remaining.whereType<AgentWireFinish>(), hasLength(1));
  });

  test('Gemini reports malformed SSE JSON as an error', () async {
    final dio = Dio()..httpClientAdapter = _SseAdapter('data: {not-json}\n\n');
    addTearDown(dio.close);

    final events = await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.geminiGenerateContent),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(events.whereType<AgentWireError>(), hasLength(1));
    expect(events.whereType<AgentWireFinish>(), isEmpty);
    expect(
      events.whereType<AgentWireError>().single.message,
      contains('invalid JSON'),
    );
  });

  test('Gemini rejects a truncated stream', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'data: {"candidates":[{"content":{"parts":[{"text":"partial"}]}}]}\n\n',
      );
    addTearDown(dio.close);

    final events = await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.geminiGenerateContent),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(events.whereType<AgentWireError>(), hasLength(1));
    expect(events.whereType<AgentWireFinish>(), isEmpty);
    expect(_isRetryable(events.whereType<AgentWireError>().single), isTrue);
  });

  test('Gemini maps cached and thinking tokens like Pi', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'data: {"candidates":[{"content":{"parts":[{"text":"done"}]},'
        '"finishReason":"STOP"}],"usageMetadata":{'
        '"promptTokenCount":20,"cachedContentTokenCount":5,'
        '"candidatesTokenCount":3,"thoughtsTokenCount":7,'
        '"totalTokenCount":30}}\n\n',
      );
    addTearDown(dio.close);

    final events = await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.geminiGenerateContent),
          cancelToken: CancelToken(),
        )
        .toList();
    final usage = events.whereType<AgentWireFinish>().single.usage!;

    expect(usage.input, 15);
    expect(usage.cacheRead, 5);
    expect(usage.output, 10);
    expect(usage.totalTokens, 30);
  });

  test('Gemini sends full JSON Schema for numeric tool enums', () async {
    final capture = _CaptureAdapter();
    final dio = Dio(BaseOptions(receiveTimeout: const Duration(minutes: 2)))
      ..httpClientAdapter = capture;
    addTearDown(dio.close);

    await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: _request(
            ProviderProtocol.geminiGenerateContent,
            tools: const [
              Tool(
                name: 'set_numeric_value',
                description: 'Set a numeric value',
                parameters: {
                  'type': 'object',
                  'properties': {
                    'value': {
                      'type': 'integer',
                      'enum': [0, 1, 2],
                    },
                  },
                },
              ),
            ],
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(
      capture.options!.uri.path,
      endsWith('/models/model:streamGenerateContent'),
    );
    expect(capture.options!.uri.queryParameters['alt'], 'sse');
    expect(capture.options!.receiveTimeout, Duration.zero);
    final payload = capture.options!.data as Map<String, dynamic>;
    expect(payload, contains('systemInstruction'));
    expect(payload, isNot(contains('system_instruction')));
    final declaration =
        (((payload['tools'] as List).single as Map)['functionDeclarations']
                    as List)
                .single
            as Map;
    expect(declaration, isNot(contains('parameters')));
    expect(
      ((declaration['parametersJsonSchema'] as Map)['properties']
          as Map)['value'],
      {
        'type': 'integer',
        'enum': [0, 1, 2],
      },
    );
  });

  test(
    'Gemini 3 preserves provider tool call IDs and replaces duplicates',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _SseAdapter(
          'data: {"candidates":[{"content":{"parts":['
          '{"functionCall":{"id":"server-call","name":"read","args":{}}},'
          '{"functionCall":{"id":"server-call","name":"write","args":{}}}'
          ']},"finishReason":"STOP"}]}\n\n',
        );
      addTearDown(dio.close);

      final events = await const GeminiGenerateContentAdapter()
          .completeAgent(
            dio: dio,
            request: _request(
              ProviderProtocol.geminiGenerateContent,
              model: 'gemini-3.7-flash',
            ),
            cancelToken: CancelToken(),
          )
          .toList();

      final calls = events.whereType<AgentWireToolCallDone>().toList();
      expect(calls.first.id, 'server-call');
      expect(calls.last.id, isNot('server-call'));
    },
  );

  test('Gemini 3 replays paired tool IDs and Pi result envelopes', () async {
    final capture = _CaptureAdapter();
    final dio = Dio()..httpClientAdapter = capture;
    addTearDown(dio.close);
    final base = _request(
      ProviderProtocol.geminiGenerateContent,
      model: 'gemini-3.7-flash',
    );
    final longId = 'call invalid ${List.filled(80, 'x').join()}';

    await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: AgentChatRequest(
            sessionId: base.sessionId,
            provider: base.provider,
            model: base.model,
            systemPrompt: base.systemPrompt,
            messages: [
              AssistantMessage(
                content: [
                  ToolCallContent(
                    id: longId,
                    name: 'read',
                    arguments: const {},
                  ),
                ],
                stopReason: StopReason.toolUse,
                provider: base.provider.id,
                model: base.model,
              ),
              ToolResultMessage(
                toolCallId: longId,
                toolName: 'read',
                content: const [ToolResultTextContent('done')],
                isError: false,
              ),
              ToolResultMessage(
                toolCallId: 'failed-call',
                toolName: 'write',
                content: const [ToolResultTextContent('denied')],
                isError: true,
              ),
            ],
            tools: const [],
            apiKey: null,
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    final contents =
        (capture.options!.data as Map<String, dynamic>)['contents'] as List;
    final functionCall =
        ((contents.first as Map)['parts'] as List).single as Map;
    final responses = ((contents.last as Map)['parts'] as List).cast<Map>();
    final normalizedId =
        ((functionCall['functionCall'] as Map)['id'] as String);
    expect(normalizedId, hasLength(64));
    expect(normalizedId, matches(RegExp(r'^[a-zA-Z0-9_-]+$')));
    expect((responses.first['functionResponse'] as Map), {
      'name': 'read',
      'response': {'output': 'done'},
      'id': normalizedId,
    });
    expect((responses.last['functionResponse'] as Map), {
      'name': 'write',
      'response': {'error': 'denied'},
      'id': 'failed-call',
    });
  });

  test('Gemini 2.5 sends tool images in a separate user turn', () async {
    final capture = _CaptureAdapter();
    final dio = Dio()..httpClientAdapter = capture;
    addTearDown(dio.close);
    const names = ['read', 'preview', 'size'];
    const image = ToolResultImageContent(
      ImageContent(
        source: ImageSource.base64(mimeType: 'image/png', base64Data: 'AA=='),
      ),
    );

    await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: AgentChatRequest(
            sessionId: 'session',
            provider: ProviderPreset.gemini.createConfig(),
            model: 'gemini-2.5-flash',
            systemPrompt: '',
            messages: [
              UserMessage.text('inspect the image'),
              AssistantMessage(
                content: [
                  for (final name in names)
                    ToolCallContent(id: name, name: name, arguments: const {}),
                ],
                stopReason: StopReason.toolUse,
              ),
              for (final name in names)
                ToolResultMessage(
                  toolCallId: name,
                  toolName: name,
                  content: name == 'preview'
                      ? const [image]
                      : [ToolResultTextContent(name)],
                ),
            ],
            tools: const [],
            apiKey: null,
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    final contents = (capture.options!.data as Map)['contents'] as List;
    Map<String, dynamic> response(String name, String output) => {
      'functionResponse': {
        'name': name,
        'response': {'output': output},
      },
    };
    expect(contents.skip(2).toList(), [
      {
        'role': 'user',
        'parts': [
          response('read', 'read'),
          response('preview', '(see attached image)'),
        ],
      },
      {
        'role': 'user',
        'parts': [
          {'text': 'Tool result image:'},
          {
            'inlineData': {'mimeType': 'image/png', 'data': 'AA=='},
          },
        ],
      },
      {
        'role': 'user',
        'parts': [response('size', 'size')],
      },
    ]);
  });

  // Vertex 的 Gemini 3.6+ 对 functionResponse 后跟 text 的 turn 返回 400。
  test('Gemini keeps user text out of the function response turn', () async {
    final capture = _CaptureAdapter();
    final dio = Dio()..httpClientAdapter = capture;
    addTearDown(dio.close);
    final base = _request(
      ProviderProtocol.geminiGenerateContent,
      model: 'gemini-4-carbon',
    );

    await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: AgentChatRequest(
            sessionId: base.sessionId,
            provider: base.provider,
            model: base.model,
            systemPrompt: base.systemPrompt,
            messages: [
              UserMessage.text('rewrite the prompt'),
              AssistantMessage(
                content: const [
                  ToolCallContent(id: 'a', name: 'read', arguments: {}),
                  ToolCallContent(id: 'b', name: 'size', arguments: {}),
                ],
                stopReason: StopReason.toolUse,
                provider: base.provider.id,
                model: base.model,
              ),
              ToolResultMessage(
                toolCallId: 'a',
                toolName: 'read',
                content: const [ToolResultTextContent('prompt')],
              ),
              ToolResultMessage(
                toolCallId: 'b',
                toolName: 'size',
                content: const [ToolResultTextContent('832x1216')],
              ),
              UserMessage.text('shorter'),
              UserMessage.text('continue'),
            ],
            tools: const [],
            apiKey: null,
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    final contents = (capture.options!.data as Map)['contents'] as List;
    expect(contents.skip(2).toList(), [
      {
        'role': 'user',
        'parts': [
          {
            'functionResponse': {
              'name': 'read',
              'response': {'output': 'prompt'},
              'id': 'a',
            },
          },
          {
            'functionResponse': {
              'name': 'size',
              'response': {'output': '832x1216'},
              'id': 'b',
            },
          },
        ],
      },
      {
        'role': 'user',
        'parts': [
          {'text': 'shorter'},
          {'text': 'continue'},
        ],
      },
    ]);
  });

  test('Gemini preserves truncation when the final frame calls a tool', () async {
    for (final (reason, expected) in [
      ('MAX_TOKENS', StopReason.length),
      ('CONTINUATION', StopReason.length),
      ('STOP', StopReason.toolUse),
    ]) {
      final dio = Dio()
        ..httpClientAdapter = _SseAdapter(
          'data: {"candidates":[{"content":{"parts":['
          '{"functionCall":{"name":"read","args":{}}}'
          ']},"finishReason":"$reason"}]}\n\n',
        );
      addTearDown(dio.close);
      final events = await const GeminiGenerateContentAdapter()
          .completeAgent(
            dio: dio,
            request: _request(ProviderProtocol.geminiGenerateContent),
            cancelToken: CancelToken(),
          )
          .toList();

      expect(events.whereType<AgentWireToolCallDone>().single.name, 'read');
      expect(
        events.whereType<AgentWireFinish>().single.stopReason,
        expected,
        reason: reason,
      );
    }
  });

  test('Gemini function call finishes the turn with toolUse', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'data: {"candidates":[{"content":{"parts":['
        '{"functionCall":{"name":"read","args":{"path":"a.txt"}}}'
        ']}}]}\n\n'
        'data: {"candidates":[{"finishReason":"STOP"}]}\n\n',
      );
    addTearDown(dio.close);

    final events = await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.geminiGenerateContent),
          cancelToken: CancelToken(),
        )
        .toList();

    final call = events.whereType<AgentWireToolCallDone>().single;
    expect(call.name, 'read');
    expect(call.arguments, {'path': 'a.txt'});
    expect(
      events.whereType<AgentWireFinish>().single.stopReason,
      StopReason.toolUse,
    );
  });

  test('OpenAI Responses sends the selected reasoning effort', () async {
    final adapter = _SseAdapter(
      'data: {"type":"response.completed","response":{"usage":{}}}\n\n',
    );
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);

    await const OpenAiResponsesAdapter()
        .completeAgent(
          dio: dio,
          request: _request(
            ProviderProtocol.openaiResponses,
            reasoning: 'medium',
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    expect((adapter.requestData as Map)['reasoning'], {
      'effort': 'medium',
      'summary': 'auto',
    });
  });

  test('OpenAI Responses declares every tool as non-strict', () async {
    final capture = _CaptureAdapter();
    final dio = Dio()..httpClientAdapter = capture;
    addTearDown(dio.close);

    await const OpenAiResponsesAdapter()
        .completeAgent(
          dio: dio,
          request: _request(
            ProviderProtocol.openaiResponses,
            tools: const [
              Tool(
                name: 'update_character',
                description: 'Update a character',
                parameters: {
                  'type': 'object',
                  'properties': {
                    'position_x': {'type': 'number'},
                  },
                },
              ),
              Tool(
                name: 'exact_tool',
                description: 'Structured tool definition',
                parameters: {
                  'type': 'object',
                  'properties': <String, dynamic>{},
                },
              ),
            ],
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    final payload = capture.options!.data as Map<String, dynamic>;
    final tools = (payload['tools'] as List).cast<Map<String, dynamic>>();
    expect(tools, hasLength(2));
    for (final tool in tools) {
      expect(tool['strict'], isFalse, reason: tool['name'] as String);
    }
    expect((tools.first['parameters'] as Map)['required'], isNull);
  });

  test('OpenAI Responses rejects a truncated stream', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'data: {"type":"response.output_text.delta","delta":"partial"}\n\n',
      );
    addTearDown(dio.close);

    final events = await const OpenAiResponsesAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.openaiResponses),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(events.whereType<AgentWireError>(), hasLength(1));
    expect(events.whereType<AgentWireFinish>(), isEmpty);
    expect(_isRetryable(events.whereType<AgentWireError>().single), isTrue);
  });

  test(
    'OpenAI Responses preserves text and function-call item order',
    () async {
      final adapter = _SseAdapter(
        'data: {"type":"response.completed","response":{"usage":{}}}\n\n',
      );
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final base = _request(ProviderProtocol.openaiResponses);

      await const OpenAiResponsesAdapter()
          .completeAgent(
            dio: dio,
            request: AgentChatRequest(
              sessionId: base.sessionId,
              provider: base.provider,
              model: base.model,
              systemPrompt: base.systemPrompt,
              messages: [
                AssistantMessage(
                  content: const [
                    AssistantTextContent('before'),
                    ToolCallContent(id: 'call-1', name: 'read', arguments: {}),
                    AssistantTextContent('after'),
                  ],
                  stopReason: StopReason.toolUse,
                ),
              ],
              tools: const [],
              apiKey: null,
            ),
            cancelToken: CancelToken(),
          )
          .toList();

      final input = (adapter.requestData as Map)['input'] as List;
      expect(input.map((item) => (item as Map)['type']), [
        'message',
        'function_call',
        'message',
      ]);
    },
  );

  test('Anthropic stream preserves its thinking signature', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'event: content_block_delta\n'
        'data: {"index":0,"delta":{"type":"thinking_delta","thinking":"reason"}}\n\n'
        'event: content_block_delta\n'
        'data: {"index":0,"delta":{"type":"signature_delta","signature":"signed-reason"}}\n\n'
        'event: message_delta\n'
        'data: {"delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":1}}\n\n'
        'event: message_stop\n'
        'data: {}\n\n',
      );
    addTearDown(dio.close);

    final events = await const AnthropicMessagesAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.anthropicMessages),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(events.whereType<AgentWireThinkingDelta>().single.delta, 'reason');
    expect(
      events.whereType<AgentWireThinkingSignature>().single.signature,
      'signed-reason',
    );
    expect(events.whereType<AgentWireFinish>(), hasLength(1));
  });

  test('Anthropic rejects a stream without message_stop', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'event: content_block_delta\n'
        'data: {"index":0,"delta":{"type":"text_delta","text":"partial"}}\n\n'
        'event: message_delta\n'
        'data: {"delta":{"stop_reason":"end_turn"}}\n\n',
      );
    addTearDown(dio.close);

    final events = await const AnthropicMessagesAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.anthropicMessages),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(events.whereType<AgentWireError>(), hasLength(1));
    expect(events.whereType<AgentWireFinish>(), isEmpty);
    expect(_isRetryable(events.whereType<AgentWireError>().single), isTrue);
  });

  test('OpenAI Responses persists encrypted reasoning and replays it', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'event: response.output_item.added\n'
        'data: {"output_index":0,"item":{"type":"reasoning","id":"rs_1"}}\n\n'
        'event: response.reasoning_summary_text.delta\n'
        'data: {"output_index":0,"delta":"summary"}\n\n'
        'event: response.output_item.done\n'
        'data: {"output_index":0,"item":{"type":"reasoning","id":"rs_1","summary":[{"type":"summary_text","text":"summary"}]}}\n\n'
        'event: response.completed\n'
        'data: {"response":{"output":[{"type":"reasoning","id":"rs_1","encrypted_content":"secret"}],"usage":{"input_tokens":1,"output_tokens":2,"total_tokens":3}}}\n\n',
      );
    addTearDown(dio.close);

    final events = await const OpenAiResponsesAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.openaiResponses),
          cancelToken: CancelToken(),
        )
        .toList();
    final signature = events
        .whereType<AgentWireThinkingSignature>()
        .last
        .signature;
    expect(signature, contains('"encrypted_content":"secret"'));

    final capture = _CaptureAdapter();
    final replayDio = Dio()..httpClientAdapter = capture;
    addTearDown(replayDio.close);
    final base = _request(ProviderProtocol.openaiResponses);
    await const OpenAiResponsesAdapter()
        .completeAgent(
          dio: replayDio,
          request: AgentChatRequest(
            sessionId: base.sessionId,
            provider: base.provider,
            model: base.model,
            systemPrompt: base.systemPrompt,
            messages: [
              AssistantMessage(
                content: [
                  AssistantThinkingContent('summary', signature: signature),
                ],
                stopReason: StopReason.stop,
                provider: base.provider.id,
                model: base.model,
              ),
            ],
            tools: const [],
            apiKey: null,
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    final input =
        (capture.options!.data as Map<String, dynamic>)['input'] as List;
    expect(
      input.cast<Map<String, dynamic>>().singleWhere(
        (item) => item['type'] == 'reasoning',
      )['encrypted_content'],
      'secret',
    );
  });

  test(
    'OpenAI Responses keeps item_id on interleaved reasoning deltas',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _SseAdapter(
          'event: response.reasoning_summary_text.delta\n'
          'data: {"item_id":"reason-1","delta":"first"}\n\n'
          'event: response.reasoning_summary_text.delta\n'
          'data: {"item_id":"reason-2","delta":"second"}\n\n'
          'event: response.completed\n'
          'data: {"response":{"usage":{}}}\n\n',
        );
      addTearDown(dio.close);

      final events = await const OpenAiResponsesAdapter()
          .completeAgent(
            dio: dio,
            request: _request(ProviderProtocol.openaiResponses),
            cancelToken: CancelToken(),
          )
          .toList();

      expect(
        events.whereType<AgentWireThinkingDelta>().map((event) => event.itemId),
        ['reason-1', 'reason-2'],
      );
    },
  );

  test('Gemini persists and replays signatures on text and tool parts', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'data: {"candidates":[{"content":{"parts":['
        '{"text":"answer","thoughtSignature":"text-sig"},'
        '{"functionCall":{"name":"tool","args":{"x":1}},"thoughtSignature":"tool-sig"}'
        ']},"finishReason":"STOP"}]}\n\n',
      );
    addTearDown(dio.close);

    final events = await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.geminiGenerateContent),
          cancelToken: CancelToken(),
        )
        .toList();
    expect(
      events.whereType<AgentWireTextSignature>().single.signature,
      'text-sig',
    );
    expect(
      events.whereType<AgentWireToolCallDone>().single.thoughtSignature,
      'tool-sig',
    );

    final capture = _CaptureAdapter();
    final replayDio = Dio()..httpClientAdapter = capture;
    addTearDown(replayDio.close);
    final base = _request(ProviderProtocol.geminiGenerateContent);
    await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: replayDio,
          request: AgentChatRequest(
            sessionId: base.sessionId,
            provider: base.provider,
            model: base.model,
            systemPrompt: base.systemPrompt,
            messages: [
              AssistantMessage(
                content: const [
                  AssistantTextContent('answer', signature: 'text-sig'),
                  AssistantThinkingContent('thought', signature: 'think-sig'),
                  ToolCallContent(
                    id: 'call-1',
                    name: 'tool',
                    arguments: {'x': 1},
                    thoughtSignature: 'tool-sig',
                  ),
                ],
                stopReason: StopReason.toolUse,
                provider: base.provider.id,
                model: base.model,
              ),
            ],
            tools: const [],
            apiKey: null,
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    final contents =
        (capture.options!.data as Map<String, dynamic>)['contents'] as List;
    final parts = ((contents.single as Map)['parts'] as List).cast<Map>();
    expect(parts[0]['thoughtSignature'], 'text-sig');
    expect(parts[1]['thoughtSignature'], 'think-sig');
    expect(parts[2]['thoughtSignature'], 'tool-sig');
  });

  test('Gemini preserves a signature-only part', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'data: {"candidates":[{"content":{"parts":['
        '{"thoughtSignature":"proof-only"}'
        ']},"finishReason":"STOP"}]}\n\n',
      );
    addTearDown(dio.close);

    final events = await const GeminiGenerateContentAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.geminiGenerateContent),
          cancelToken: CancelToken(),
        )
        .toList();

    expect(
      events.whereType<AgentWireTextSignature>().single.signature,
      'proof-only',
    );
  });

  test('every Agent protocol sends the exact final system prompt', () async {
    final cases = <(ProviderProtocol, PromptAssistantProviderAdapter)>[
      (
        ProviderProtocol.openaiChatCompletions,
        const OpenAiChatCompletionsAdapter(),
      ),
      (ProviderProtocol.openaiResponses, const OpenAiResponsesAdapter()),
      (ProviderProtocol.anthropicMessages, const AnthropicMessagesAdapter()),
      (
        ProviderProtocol.geminiGenerateContent,
        const GeminiGenerateContentAdapter(),
      ),
      (
        ProviderProtocol.ollamaChatCompletions,
        const OpenAiChatCompletionsAdapter(ollamaTagsFallback: true),
      ),
    ];

    for (final (protocol, adapter) in cases) {
      final capture = _CaptureAdapter();
      final dio = Dio()..httpClientAdapter = capture;
      addTearDown(dio.close);

      await adapter
          .completeAgent(
            dio: dio,
            request: _request(
              protocol,
              systemPrompt: 'EXACT_OVERRIDE',
              includeTool: true,
            ),
            cancelToken: CancelToken(),
          )
          .toList();

      final payload = capture.options!.data as Map<String, dynamic>;
      final outboundPrompt = switch (protocol) {
        ProviderProtocol.openaiChatCompletions ||
        ProviderProtocol.ollamaChatCompletions =>
          ((payload['messages'] as List).first as Map)['content'],
        ProviderProtocol.openaiResponses => payload['instructions'],
        ProviderProtocol.anthropicMessages => payload['system'],
        ProviderProtocol.geminiGenerateContent =>
          ((((payload['systemInstruction'] as Map)['parts'] as List).single
              as Map)['text']),
      };
      expect(outboundPrompt, 'EXACT_OVERRIDE', reason: protocol.name);
      expect(payload.toString(), isNot(contains('BUILT_IN')));
      expect(payload.toString(), contains('exact_tool'), reason: protocol.name);
    }
  });

  test('Anthropic drops a replayed tool_use batch at the same index', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        _anthropicToolUseStream(const [
          (0, 'toolu_A', 'get_prompt_state'),
          (1, 'toolu_B', 'read_skill'),
          (0, 'toolu_A', 'get_prompt_state'),
          (1, 'toolu_B', 'read_skill'),
        ]),
      );
    addTearDown(dio.close);

    final events = await const AnthropicMessagesAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.anthropicMessages),
          cancelToken: CancelToken(),
        )
        .toList();

    final calls = events.whereType<AgentWireToolCallDone>().toList();
    expect(calls.map((call) => call.id), ['toolu_A', 'toolu_B']);
  });

  test('Anthropic drops a replay that lands on fresh indexes', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        _anthropicToolUseStream(const [
          (0, 'toolu_A', 'get_prompt_state'),
          (1, 'toolu_B', 'read_skill'),
          (2, 'toolu_A', 'get_prompt_state'),
          (3, 'toolu_B', 'read_skill'),
        ]),
      );
    addTearDown(dio.close);

    final events = await const AnthropicMessagesAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.anthropicMessages),
          cancelToken: CancelToken(),
        )
        .toList();

    final calls = events.whereType<AgentWireToolCallDone>().toList();
    expect(calls.map((call) => call.id), ['toolu_A', 'toolu_B']);
  });

  test('Anthropic keeps two distinct ids for the same tool', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        _anthropicToolUseStream(const [
          (0, 'toolu_A', 'search_tags'),
          (1, 'toolu_B', 'search_tags'),
        ]),
      );
    addTearDown(dio.close);

    final events = await const AnthropicMessagesAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.anthropicMessages),
          cancelToken: CancelToken(),
        )
        .toList();

    final calls = events.whereType<AgentWireToolCallDone>().toList();
    expect(calls.map((call) => call.id), ['toolu_A', 'toolu_B']);
  });

  test('OpenAI chat drops a tool call whose id was already sent', () async {
    final dio = Dio()
      ..httpClientAdapter = _SseAdapter(
        'data: {"choices":[{"delta":{"tool_calls":['
        '{"index":0,"id":"call_A","function":'
        '{"name":"read","arguments":"{}"}},'
        '{"index":1,"id":"call_B","function":'
        '{"name":"write","arguments":"{}"}},'
        '{"index":2,"id":"call_A","function":'
        '{"name":"read","arguments":"{}"}}'
        ']}}]}\n\n'
        'data: {"choices":[{"delta":{},"finish_reason":"tool_calls"}]}\n\n'
        'data: [DONE]\n\n',
      );
    addTearDown(dio.close);

    final events = await const OpenAiChatCompletionsAdapter()
        .completeAgent(
          dio: dio,
          request: _request(ProviderProtocol.openaiChatCompletions),
          cancelToken: CancelToken(),
        )
        .toList();

    final calls = events.whereType<AgentWireToolCallDone>().toList();
    expect(calls.map((call) => call.id), ['call_A', 'call_B']);
  });

  test(
    'OpenAI chat emits thinking before text, parses cache usage, and handles reasoning_text',
    () async {
      final dio = Dio()
        ..httpClientAdapter = _SseAdapter(
          'data: {"choices":[{"delta":{"content":"answer","reasoning_text":"thought"}}]}\n\n'
          'data: {"choices":[{"delta":{},"finish_reason":"stop"}],"usage":'
          '{"prompt_tokens":100,"completion_tokens":20,"total_tokens":120,'
          '"prompt_tokens_details":{"cached_tokens":40,"cache_write_tokens":10}}}\n\n'
          'data: [DONE]\n\n',
        );
      addTearDown(dio.close);

      final events = await const OpenAiChatCompletionsAdapter()
          .completeAgent(
            dio: dio,
            request: _request(ProviderProtocol.openaiChatCompletions),
            cancelToken: CancelToken(),
          )
          .toList();

      final thinkingIndex = events.indexWhere((e) => e is AgentWireThinkingDelta);
      final textIndex = events.indexWhere((e) => e is AgentWireTextDelta);
      expect(thinkingIndex, greaterThanOrEqualTo(0));
      expect(textIndex, greaterThan(thinkingIndex));
      expect((events[thinkingIndex] as AgentWireThinkingDelta).delta, 'thought');
      expect((events[textIndex] as AgentWireTextDelta).delta, 'answer');

      final usage = events.whereType<AgentWireFinish>().single.usage!;
      expect(usage.input, 50);
      expect(usage.cacheRead, 40);
      expect(usage.cacheWrite, 10);
      expect(usage.output, 20);
      expect(usage.totalTokens, 120);
    },
  );

  test(
    'OpenAI chat drops cross-model thinking, uses max_tokens for Kimi Coding, and guards empty tool output',
    () async {
      final capture = _CaptureAdapter();
      final dio = Dio()..httpClientAdapter = capture;
      addTearDown(dio.close);

      final kimi = ProviderPreset.kimiCoding.createConfig();
      await const OpenAiChatCompletionsAdapter()
          .completeAgent(
            dio: dio,
            request: AgentChatRequest(
              sessionId: 'session',
              provider: kimi,
              model: 'kimi-for-coding',
              systemPrompt: 'sys',
              messages: [
                UserMessage.text('go'),
                AssistantMessage(
                  provider: 'anthropic',
                  model: 'claude-opus-5-5',
                  content: const [
                    AssistantThinkingContent('foreign thought'),
                    ToolCallContent(id: 'c1', name: 'noop', arguments: {}),
                  ],
                  stopReason: StopReason.toolUse,
                ),
                ToolResultMessage(
                  toolCallId: 'c1',
                  toolName: 'noop',
                  content: const [ToolResultTextContent('   ')],
                ),
              ],
              tools: const [],
              apiKey: 'k',
              modelMaxOutputTokens: 4096,
              reasoningRequest: const AgentReasoningRequest(
                api: AgentReasoningApi.openAiCompletions,
                enabled: true,
                effort: 'high',
                preserveReasoningContent: true,
              ),
            ),
            cancelToken: CancelToken(),
          )
          .toList();

      final payload = capture.options!.data as Map<String, dynamic>;
      expect(payload['max_tokens'], 4096);
      expect(payload, isNot(contains('max_completion_tokens')));
      final messages = (payload['messages'] as List).cast<Map>();
      final assistant = messages.firstWhere((m) => m['role'] == 'assistant');
      expect(assistant['reasoning_content'], '');
      final tool = messages.firstWhere((m) => m['role'] == 'tool');
      expect(tool['content'], '(no tool output)');
    },
  );

  test(
    'Gemini rewrites const to enum, drops cross-model thinking, and maps CONTINUATION to length',
    () async {
      final sse = _SseAdapter(
        'data: {"candidates":[{"content":{"parts":[{"text":"partial"}]},'
        '"finishReason":"CONTINUATION"}]}\n\n',
      );
      final dio = Dio()..httpClientAdapter = sse;
      addTearDown(dio.close);

      final events = await const GeminiGenerateContentAdapter()
          .completeAgent(
            dio: dio,
            request: AgentChatRequest(
              sessionId: 'session',
              provider: ProviderPreset.gemini.createConfig(),
              model: 'gemini-4-argon',
              systemPrompt: 'sys',
              messages: [
                UserMessage.text('go'),
                AssistantMessage(
                  provider: 'openai',
                  model: 'gpt-6.2-sol',
                  content: const [
                    AssistantThinkingContent('foreign thought'),
                    AssistantTextContent('visible'),
                  ],
                  stopReason: StopReason.stop,
                ),
              ],
              tools: const [
                Tool(
                  name: 'tagged',
                  description: 'uses const',
                  parameters: {
                    'type': 'object',
                    'properties': {
                      'kind': {'const': 'fixed'},
                    },
                  },
                ),
              ],
              apiKey: 'k',
            ),
            cancelToken: CancelToken(),
          )
          .toList();

      expect(
        events.whereType<AgentWireFinish>().single.stopReason,
        StopReason.length,
      );
      final sent = sse.requestData as Map<String, dynamic>;
      final contents = (sent['contents'] as List).cast<Map>();
      final modelParts = (contents[1]['parts'] as List).cast<Map>();
      expect(modelParts, [
        {'text': 'visible'},
      ]);
      final decl = (((sent['tools'] as List).single as Map)['functionDeclarations']
              as List)
          .single as Map;
      final kindSchema =
          ((decl['parametersJsonSchema'] as Map)['properties'] as Map)['kind']
              as Map;
      expect(kindSchema, {'enum': ['fixed']});
    },
  );

  test('OpenAI Responses sends session-id header and parses cached input tokens', () async {
    final capture = _SseAdapter(
      'event: response.completed\n'
      'data: {"response":{"usage":{"input_tokens":100,"output_tokens":15,'
      '"total_tokens":115,"input_tokens_details":{"cached_tokens":30}}}}\n\n',
    );
    final dio = Dio()..httpClientAdapter = capture;
    addTearDown(dio.close);

    final events = await const OpenAiResponsesAdapter()
        .completeAgent(
          dio: dio,
          request: AgentChatRequest(
            sessionId: 'sess-123',
            provider: ProviderPreset.openaiResponses.createConfig(),
            model: 'gpt-6.2-sol',
            systemPrompt: 'sys',
            messages: [UserMessage.text('hi')],
            tools: const [],
            apiKey: 'sk-test',
          ),
          cancelToken: CancelToken(),
        )
        .toList();

    final usage = events.whereType<AgentWireFinish>().single.usage!;
    expect(usage.input, 70);
    expect(usage.cacheRead, 30);
    expect(usage.output, 15);
    expect(capture.requestHeaders?['session-id'], 'sess-123');
  });

  group('Pi 1.10 adapter alignment', () {
    bool retryable(String? text) => isRetryableAssistantError(
      AssistantMessage(
        content: const [],
        stopReason: StopReason.error,
        errorMessage: text,
      ),
    );

    Future<List<AgentWireEvent>> chat(
      String body, {
      ProviderConfig? provider,
    }) async {
      final dio = Dio()..httpClientAdapter = _SseAdapter(body);
      addTearDown(dio.close);
      final base = _request(ProviderProtocol.openaiChatCompletions);
      return const OpenAiChatCompletionsAdapter()
          .completeAgent(
            dio: dio,
            request: AgentChatRequest(
              sessionId: base.sessionId,
              provider: provider ?? base.provider,
              model: base.model,
              systemPrompt: base.systemPrompt,
              messages: base.messages,
              tools: const [],
              apiKey: null,
            ),
            cancelToken: CancelToken(),
          )
          .toList();
    }

    String chunk(Map<String, dynamic> choice) =>
        'data: ${jsonEncode({
          'choices': [choice],
        })}\n\n';

    final openRouter = ProviderPreset.openRouter.createConfig();

    test('Anthropic api_error events keep their raw data for retry', () async {
      // #12206: Anthropic's internal error arrives as an event once streaming
      // started; only its raw data names the retryable error type.
      const data =
          '{"type":"error","error":{"type":"api_error","message":"Unable to '
          'complete this request right now. Please try again."}}';
      final dio = Dio()
        ..httpClientAdapter = _SseAdapter('event: error\ndata: $data\n\n');
      addTearDown(dio.close);

      final events = await const AnthropicMessagesAdapter()
          .completeAgent(
            dio: dio,
            request: _request(ProviderProtocol.anthropicMessages),
            cancelToken: CancelToken(),
          )
          .toList();

      final error = events.whereType<AgentWireError>().single;
      expect(error.message, contains('Unable to complete this request'));
      expect(error.retryMessage, data);
      expect(retryable(error.retryMessage), isTrue);
      expect(events.whereType<AgentWireFinish>(), isEmpty);
    });

    test('Anthropic invalid_request_error events stay non-retryable', () async {
      const data =
          '{"type":"error","error":{"type":"invalid_request_error","message":'
          '"messages: at least one message is required"}}';
      final dio = Dio()
        ..httpClientAdapter = _SseAdapter('event: error\ndata: $data\n\n');
      addTearDown(dio.close);

      final events = await const AnthropicMessagesAdapter()
          .completeAgent(
            dio: dio,
            request: _request(ProviderProtocol.anthropicMessages),
            cancelToken: CancelToken(),
          )
          .toList();

      expect(
        retryable(events.whereType<AgentWireError>().single.retryMessage),
        isFalse,
      );
    });

    test('OpenAI chat retries a stream that ends with finish_reason error', () async {
      final events = await chat(
        '${chunk({'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'error'})}'
        'data: [DONE]\n\n',
      );

      final error = events.whereType<AgentWireError>().single;
      expect(error.message, 'Provider finish_reason: error');
      expect(retryable(error.message), isTrue);
      expect(events.whereType<AgentWireFinish>(), isEmpty);
    });

    test('OpenRouter error stops name the native finish reason', () async {
      final events = await chat(
        '${chunk({'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'error', 'native_finish_reason': 'MALFORMED_FUNCTION_CALL'})}'
        'data: [DONE]\n\n',
        provider: openRouter,
      );

      final error = events.whereType<AgentWireError>().single;
      expect(
        error.message,
        'Provider finish_reason: error '
        '(native_finish_reason: MALFORMED_FUNCTION_CALL)',
      );
      expect(retryable(error.message), isTrue);
    });

    test('OpenRouter retries a reasoning-only MALFORMED_RESPONSE stop', () async {
      // #12407: OpenRouter reports Gemini's transient failure as a clean stop.
      final events = await chat(
        '${chunk({'index': 0, 'delta': {'reasoning': 'Let me think.'}, 'finish_reason': null})}'
        '${chunk({'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'stop', 'native_finish_reason': 'MALFORMED_RESPONSE'})}'
        'data: [DONE]\n\n',
        provider: openRouter,
      );

      final error = events.whereType<AgentWireError>().single;
      expect(
        error.message,
        'OpenRouter returned an empty response '
        '(native_finish_reason: MALFORMED_RESPONSE)',
      );
      expect(retryable(error.message), isTrue);
      expect(events.whereType<AgentWireFinish>(), isEmpty);
    });

    test('OpenRouter matches MALFORMED_RESPONSE on whitespace-only stops', () async {
      final events = await chat(
        '${chunk({'index': 0, 'delta': {'content': '  '}, 'finish_reason': null})}'
        '${chunk({'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'stop', 'native_finish_reason': 'malformed_response'})}'
        'data: [DONE]\n\n',
        provider: openRouter,
      );

      expect(events.whereType<AgentWireError>(), hasLength(1));
    });

    test('a MALFORMED_RESPONSE stop with text, or off OpenRouter, still finishes', () async {
      for (final (body, provider) in [
        (
          '${chunk({'index': 0, 'delta': {'content': 'Done.'}, 'finish_reason': null})}'
              '${chunk({'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'stop', 'native_finish_reason': 'MALFORMED_RESPONSE'})}',
          openRouter,
        ),
        (
          chunk({'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'stop', 'native_finish_reason': 'MALFORMED_RESPONSE'}),
          null,
        ),
        (
          chunk({'index': 0, 'delta': <String, dynamic>{}, 'finish_reason': 'stop', 'native_finish_reason': 'COMPLETE'}),
          openRouter,
        ),
      ]) {
        final events = await chat('${body}data: [DONE]\n\n', provider: provider);
        expect(events.whereType<AgentWireError>(), isEmpty);
        expect(
          events.whereType<AgentWireFinish>().single.stopReason,
          StopReason.stop,
        );
      }
    });

    test('OpenAI Responses replays tool calls with status completed', () async {
      // #12367: OpenAI returns calls as completed; a replay without the status
      // no longer matches the history prefix.
      final adapter = _SseAdapter(
        'data: {"type":"response.completed","response":{"usage":{}}}\n\n',
      );
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final base = _request(ProviderProtocol.openaiResponses);

      await const OpenAiResponsesAdapter()
          .completeAgent(
            dio: dio,
            request: AgentChatRequest(
              sessionId: base.sessionId,
              provider: base.provider,
              model: base.model,
              systemPrompt: base.systemPrompt,
              messages: [
                AssistantMessage(
                  content: const [
                    ToolCallContent(
                      id: 'call-1',
                      name: 'read',
                      arguments: {'path': 'a.txt'},
                    ),
                  ],
                  stopReason: StopReason.toolUse,
                ),
                ToolResultMessage(
                  toolCallId: 'call-1',
                  toolName: 'read',
                  content: const [ToolResultTextContent('done')],
                  isError: false,
                ),
              ],
              tools: const [],
              apiKey: null,
            ),
            cancelToken: CancelToken(),
          )
          .toList();

      final input = (adapter.requestData as Map)['input'] as List;
      expect(input.first, {
        'type': 'function_call',
        'call_id': 'call-1',
        'name': 'read',
        'status': 'completed',
        'arguments': '{"path":"a.txt"}',
      });
    });

    test('Gemini 3+ IDs with a vendor prefix get tool-call ids', () async {
      // #12321: the version is read anywhere in the ID, not only at its start.
      Future<Map> functionCallFor(String model) async {
        final capture = _CaptureAdapter();
        final dio = Dio()..httpClientAdapter = capture;
        addTearDown(dio.close);
        final base = _request(
          ProviderProtocol.geminiGenerateContent,
          model: model,
        );
        await const GeminiGenerateContentAdapter()
            .completeAgent(
              dio: dio,
              request: AgentChatRequest(
                sessionId: base.sessionId,
                provider: base.provider,
                model: base.model,
                systemPrompt: base.systemPrompt,
                messages: [
                  AssistantMessage(
                    content: const [
                      ToolCallContent(id: 'call-1', name: 'read', arguments: {}),
                    ],
                    stopReason: StopReason.toolUse,
                  ),
                ],
                tools: const [],
                apiKey: null,
              ),
              cancelToken: CancelToken(),
            )
            .toList();
        final contents =
            (capture.options!.data as Map<String, dynamic>)['contents'] as List;
        final part = ((contents.single as Map)['parts'] as List).single as Map;
        return part['functionCall'] as Map;
      }

      expect((await functionCallFor('vendor-gemini-4-argon'))['id'], 'call-1');
      expect((await functionCallFor('vendor-gemini-2.5-flash')), {
        'name': 'read',
        'args': <String, dynamic>{},
      });
    });

    test('Gemini reports a blocked prompt instead of a truncated stream', () async {
      // #12330: a block is deterministic and must not be retried.
      Future<AgentWireError> errorFor(String body) async {
        final dio = Dio()..httpClientAdapter = _SseAdapter(body);
        addTearDown(dio.close);
        final events = await const GeminiGenerateContentAdapter()
            .completeAgent(
              dio: dio,
              request: _request(ProviderProtocol.geminiGenerateContent),
              cancelToken: CancelToken(),
            )
            .toList();
        return events.whereType<AgentWireError>().single;
      }

      final blocked = await errorFor(
        'data: ${jsonEncode({
          'promptFeedback': {
            'blockReason': 'PROHIBITED_CONTENT',
            'blockReasonMessage': 'Blocked by policy',
            'safetyRatings': [
              {'category': 'HARM_CATEGORY_SEXUALLY_EXPLICIT', 'probability': 'HIGH'},
            ],
          },
        })}\n\n',
      );
      expect(
        blocked.message,
        'Google prompt blocked: PROHIBITED_CONTENT. Blocked by policy. '
        'Safety rating: HARM_CATEGORY_SEXUALLY_EXPLICIT (HIGH)',
      );
      expect(retryable(blocked.message), isFalse);

      final empty = await errorFor('');
      expect(
        empty.message,
        'Google stream ended without a finish reason after receiving 0 chunks',
      );
      expect(retryable(empty.message), isTrue);

      final truncated = await errorFor(
        'data: {"candidates":[{"content":{"parts":[{"text":"partial"}]}}]}\n\n',
      );
      expect(
        truncated.message,
        'Google stream ended without a finish reason after receiving 1 chunk',
      );
    });
  });

  group('Pi 1.11 adapter alignment', () {
    test('Anthropic schema_enforcement_failed is a retryable error', () async {
      // The partial reply is unusable; it used to finish as a normal stop.
      final dio = Dio()
        ..httpClientAdapter = _SseAdapter(
          'event: content_block_delta\n'
          'data: {"index":0,"delta":{"type":"text_delta","text":"half"}}\n\n'
          'event: message_delta\n'
          'data: {"delta":{"stop_reason":"schema_enforcement_failed"}}\n\n'
          'event: message_stop\ndata: {}\n\n',
        );
      addTearDown(dio.close);

      final events = await const AnthropicMessagesAdapter()
          .completeAgent(
            dio: dio,
            request: _request(ProviderProtocol.anthropicMessages),
            cancelToken: CancelToken(),
          )
          .toList();

      final error = events.whereType<AgentWireError>().single;
      expect(
        error.message,
        "Claude's output did not match a strict schema "
        '(schema_enforcement_failed); the request can be sent again',
      );
      expect(
        isRetryableAssistantError(
          AssistantMessage(
            content: const [],
            stopReason: StopReason.error,
            errorMessage: error.message,
          ),
        ),
        isTrue,
      );
      expect(events.whereType<AgentWireFinish>(), isEmpty);
    });

    test('the catalog decides Gemini tool-call ids over the model ID', () async {
      Future<List<Object?>> toolIdsFor(String model, {bool? flag}) async {
        final capture = _CaptureAdapter();
        final dio = Dio()..httpClientAdapter = capture;
        addTearDown(dio.close);
        final base = _request(
          ProviderProtocol.geminiGenerateContent,
          model: model,
        );
        await const GeminiGenerateContentAdapter()
            .completeAgent(
              dio: dio,
              request: AgentChatRequest(
                sessionId: base.sessionId,
                provider: base.provider,
                model: base.model,
                systemPrompt: base.systemPrompt,
                messages: [
                  AssistantMessage(
                    content: const [
                      ToolCallContent(id: 'call-1', name: 'read', arguments: {}),
                    ],
                    stopReason: StopReason.toolUse,
                  ),
                  ToolResultMessage(
                    toolCallId: 'call-1',
                    toolName: 'read',
                    content: const [ToolResultTextContent('done')],
                  ),
                ],
                tools: const [],
                apiKey: null,
                reasoningRequest: AgentReasoningRequest(
                  api: AgentReasoningApi.geminiLevel,
                  enabled: null,
                  requiresToolCallId: flag,
                ),
              ),
              cancelToken: CancelToken(),
            )
            .toList();
        final contents =
            (capture.options!.data as Map<String, dynamic>)['contents'] as List;
        final parts = [
          for (final turn in contents) ...(turn as Map)['parts'] as List,
        ].cast<Map>();
        return [
          (parts[0]['functionCall'] as Map)['id'],
          (parts[1]['functionResponse'] as Map)['id'],
        ];
      }

      // gemini-helium names no version, so only the catalog knows it is Gemini 3+.
      expect(await toolIdsFor('gemini-helium'), [null, null]);
      expect(await toolIdsFor('gemini-helium', flag: true), [
        'call-1',
        'call-1',
      ]);
      expect(await toolIdsFor('gemini-4-argon'), ['call-1', 'call-1']);
      expect(await toolIdsFor('gemini-4-argon', flag: false), [null, null]);
    });
  });

  test('only TrustedRouter requests carry the app title', () async {
    Future<Map<String, dynamic>> headersFor(
      ProviderConfig provider,
      PromptAssistantProviderAdapter adapter,
    ) async {
      final capture = _CaptureAdapter();
      final dio = Dio()..httpClientAdapter = capture;
      addTearDown(dio.close);
      final base = _request(provider.protocol);
      await adapter
          .completeAgent(
            dio: dio,
            request: AgentChatRequest(
              sessionId: base.sessionId,
              provider: provider,
              model: base.model,
              systemPrompt: base.systemPrompt,
              messages: base.messages,
              tools: const [],
              apiKey: 'key',
            ),
            cancelToken: CancelToken(),
          )
          .toList();
      return capture.options!.headers;
    }

    final trustedRouter = ProviderPreset.trustedRouter.createConfig();
    final chat = await headersFor(
      trustedRouter,
      const OpenAiChatCompletionsAdapter(),
    );
    final responses = await headersFor(
      trustedRouter.copyWith(protocol: ProviderProtocol.openaiResponses),
      const OpenAiResponsesAdapter(),
    );
    final openRouter = await headersFor(
      ProviderPreset.openRouter.createConfig(),
      const OpenAiChatCompletionsAdapter(),
    );

    expect(chat['X-Title'], 'NAI Launcher');
    expect(chat['Authorization'], 'Bearer key');
    expect(responses['X-Title'], 'NAI Launcher');
    expect(openRouter, isNot(contains('X-Title')));
  });

  test('TrustedRouter model list is read from its models endpoint', () async {
    final adapter = _SseAdapter(
      jsonEncode({
        'data': [
          {
            'id': 'moonshotai/kimi-k2.7-code',
            'name': 'MoonshotAI: Kimi K2.7 Code',
            'context_length': 262144,
            'architecture': {
              'input_modalities': ['text', 'image'],
              'output_modalities': ['text'],
            },
          },
          {
            'id': 'anthropic/claude-sonnet-5.5',
            'name': 'Anthropic: Claude Sonnet 5.5',
          },
        ],
      }),
      contentType: 'application/json',
    );
    final dio = Dio()..httpClientAdapter = adapter;
    addTearDown(dio.close);

    final models = await const OpenAiChatCompletionsAdapter().fetchModels(
      dio: dio,
      provider: ProviderPreset.trustedRouter.createConfig(),
      apiKey: 'key',
    );

    expect(
      models,
      unorderedEquals([
        'moonshotai/kimi-k2.7-code',
        'anthropic/claude-sonnet-5.5',
      ]),
    );
    expect(
      adapter.requestUri.toString(),
      'https://api.trustedrouter.com/v1/models',
    );
    expect(adapter.requestHeaders?['X-Title'], 'NAI Launcher');
  });
}

/// Builds an Anthropic tool_use stream, terminated by message_stop.
String _anthropicToolUseStream(List<(int, String, String)> blocks) {
  return [
    for (final (index, id, name) in blocks)
      'event: content_block_start\n'
          'data: {"index":$index,"content_block":'
          '{"type":"tool_use","id":"$id","name":"$name"}}\n\n'
          'event: content_block_stop\n'
          'data: {"index":$index}\n\n',
    'event: message_stop\ndata: {}\n\n',
  ].join();
}

AgentChatRequest _request(
  ProviderProtocol protocol, {
  String? reasoning,
  String systemPrompt = 'system',
  String model = 'model',
  bool includeTool = false,
  List<Tool>? tools,
}) {
  return AgentChatRequest(
    sessionId: 'session',
    provider: ProviderConfig(
      id: 'provider',
      name: 'Provider',
      protocol: protocol,
      baseUrl: 'https://example.test',
    ),
    model: model,
    systemPrompt: systemPrompt,
    messages: [UserMessage.text('hello')],
    tools:
        tools ??
        (includeTool
            ? const [
                Tool(
                  name: 'exact_tool',
                  description: 'Structured tool definition',
                  parameters: {
                    'type': 'object',
                    'properties': <String, dynamic>{},
                  },
                ),
              ]
            : const []),
    apiKey: null,
    reasoning: reasoning,
  );
}

class _SseAdapter implements HttpClientAdapter {
  _SseAdapter(this.body, {this.contentType = 'text/event-stream'});

  final String body;
  final String contentType;
  Uri? requestUri;
  Object? requestData;
  Map<String, dynamic>? requestHeaders;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestData = options.data;
    requestHeaders = Map<String, dynamic>.from(options.headers);
    requestUri = options.uri;
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [contentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _ControlledSseAdapter implements HttpClientAdapter {
  _ControlledSseAdapter({required this.first, required this.second});

  final String first;
  final String second;
  final Completer<void> _release = Completer<void>();

  bool get released => _release.isCompleted;

  void release() => _release.complete();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final stream = () async* {
      yield Uint8List.fromList(utf8.encode(first));
      await _release.future;
      yield Uint8List.fromList(utf8.encode(second));
    }();
    return ResponseBody(
      stream,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/event-stream'],
      },
    );
  }

  @override
  void close({bool force = false}) {
    if (!_release.isCompleted) _release.complete();
  }
}

class _ErrorAdapter implements HttpClientAdapter {
  _ErrorAdapter(this.body);

  final String body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      body,
      400,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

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
