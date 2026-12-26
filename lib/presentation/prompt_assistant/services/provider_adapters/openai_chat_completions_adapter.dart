import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../../core/agent/agent_types.dart';
import '../../models/agent_protocol.dart';
import '../../../../data/models/prompt_assistant/prompt_assistant_models.dart';
import 'agent_wire_helpers.dart';
import 'prompt_assistant_adapter.dart';
import 'reasoning_payload.dart';
import 'reasoning_rejection.dart';

class OpenAiChatCompletionsAdapter extends PromptAssistantProviderAdapter {
  const OpenAiChatCompletionsAdapter({this.ollamaTagsFallback = false});

  final bool ollamaTagsFallback;

  @override
  Future<List<String>> fetchModels({
    required Dio dio,
    required ProviderConfig provider,
    required String? apiKey,
  }) async {
    if (provider.preset == ProviderPreset.pollinations ||
        provider.type == ProviderType.pollinations) {
      return const ['openai-large'];
    }

    final headers = <String, dynamic>{...provider.attributionHeaders};
    if (apiKey != null && apiKey.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${apiKey.trim()}';
    }

    final endpoints = <String>[
      _resolveModelsEndpoint(provider),
      if (ollamaTagsFallback ||
          provider.protocol == ProviderProtocol.ollamaChatCompletions)
        _resolveOllamaTagsEndpoint(provider),
    ];

    DioException? lastError;
    for (final endpoint in endpoints.toSet()) {
      try {
        final response = await dio.get<dynamic>(
          endpoint,
          options: Options(
            headers: headers,
            sendTimeout: const Duration(seconds: 20),
            receiveTimeout: const Duration(seconds: 30),
          ),
        );
        final names = extractModelNames(response.data);
        if (names.isNotEmpty) {
          return names;
        }
      } on DioException catch (e) {
        lastError = e;
      }
    }

    if (lastError != null) {
      throw lastError;
    }
    return provider.preset?.defaultModelNames ?? const [];
  }

  @override
  Future<String> complete({
    required Dio dio,
    required PromptAssistantRequest request,
    required CancelToken cancelToken,
  }) async {
    final endpoint = _resolveEndpoint(request.provider);
    final payload = <String, dynamic>{
      'model': request.model,
      'stream': false,
      'messages': _buildMessages(request),
      if (request.responseFormat == PromptAssistantResponseFormat.jsonObject)
        'response_format': {'type': 'json_object'},
      _maxTokensField(
        request.provider,
        reasoningApi: request.reasoningRequest?.api,
      ): ?request.maxOutputTokens,
      ...chatReasoningPayload(
        request.reasoningRequest,
        maxTokensCeiling: request.maxOutputTokens,
      ),
    };

    final response = await _postWithFallback(
      dio: dio,
      request: request,
      endpoint: endpoint,
      payload: payload,
      cancelToken: cancelToken,
    );
    return _extractResponseContent(checkedProviderResponse(response));
  }

  @override
  Stream<AgentWireEvent> completeAgent({
    required Dio dio,
    required AgentChatRequest request,
    required CancelToken cancelToken,
  }) async* {
    if (request.provider.preset == ProviderPreset.pollinations ||
        request.provider.type == ProviderType.pollinations) {
      yield const AgentWireError(
        'Pollinations does not support tool calling. Switch the chat task '
        'routing to a provider with function calling support.',
      );
      return;
    }

    final isOllama =
        request.provider.protocol == ProviderProtocol.ollamaChatCompletions ||
        ollamaTagsFallback;
    if (isOllama) {
      yield* _completeAgentNonStream(
        dio: dio,
        request: request,
        cancelToken: cancelToken,
      );
      return;
    }

    final payload = _buildAgentPayload(request, stream: true);
    final headers = _agentHeaders(request.apiKey, request.provider);
    final toolBuffers = <int, _OpenAiToolBuffer>{};
    final toolOrder = <int>[];
    final emittedToolCallIds = <String>{};
    String? finishReason;
    // OpenRouter 的 native_finish_reason：上游服务商自己的结束原因。跨块保留，
    // 只重复 finish_reason 的尾块不会把它冲掉（对齐 Pi 1.10.0 #11931）。
    String? nativeFinishReason;
    String? nativeAtFinish;
    final isOpenRouter = _isOpenRouter(request.provider);
    var hasVisibleText = false;
    Usage? usage;
    var sawError = false;
    var sawDone = false;
    final pending = <AgentWireEvent>[];

    final parser = AgentSseParser(
      onEvent: (_, data) {
        if (data.trim() == '[DONE]') {
          sawDone = true;
          return;
        }
        final json = parseSseJson(data);
        if (json == null) {
          return;
        }
        if (ProviderResponseError.fromResponse(json, payload)
            case final error?) {
          sawError = true;
          pending.add(agentWireErrorFrom(error, request));
          return;
        }
        final usageRaw = json['usage'];
        if (usageRaw is Map<String, dynamic>) {
          usage = _parseOpenAiUsage(usageRaw);
        }
        final choices = json['choices'];
        if (choices is List && choices.isNotEmpty) {
          final first = choices.first;
          if (first is Map<String, dynamic>) {
            final delta = first['delta'];
            if (delta is Map<String, dynamic>) {
              final reasoning = _firstNonEmptyString([
                delta['reasoning_content'],
                delta['reasoning'],
                delta['reasoning_text'],
              ]);
              if (reasoning != null) {
                pending.add(AgentWireThinkingDelta(reasoning));
              }
              final content = delta['content'];
              if (content is String && content.isNotEmpty) {
                hasVisibleText |= content.trim().isNotEmpty;
                pending.add(AgentWireTextDelta(content));
              } else if (content is List) {
                for (final item in content) {
                  if (item is! Map<String, dynamic>) continue;
                  if (item['type'] == 'text' && item['text'] is String) {
                    final text = item['text'] as String;
                    hasVisibleText |= text.trim().isNotEmpty;
                    if (text.isNotEmpty) pending.add(AgentWireTextDelta(text));
                  } else if (item['type'] == 'thinking') {
                    final thinking = _mistralThinkingText(item['thinking']);
                    if (thinking.isNotEmpty) {
                      pending.add(AgentWireThinkingDelta(thinking));
                    }
                  }
                }
              }
              final calls = delta['tool_calls'];
              if (calls is List) {
                for (final call in calls) {
                  if (call is! Map) {
                    continue;
                  }
                  final index = (call['index'] as num?)?.toInt() ?? 0;
                  final buffer = toolBuffers.putIfAbsent(index, () {
                    toolOrder.add(index);
                    return _OpenAiToolBuffer();
                  });
                  final id = call['id'];
                  if (id is String && id.isNotEmpty) {
                    buffer.id = id;
                  }
                  final function = call['function'];
                  if (function is Map) {
                    final name = function['name'];
                    if (name is String && name.isNotEmpty) {
                      buffer.name = name;
                    }
                    final args = function['arguments'];
                    if (args is String) {
                      buffer.args.write(args);
                    }
                  }
                }
              }
            }
            if (isOpenRouter) {
              final native = first['native_finish_reason'];
              if (native is String && native.isNotEmpty) {
                nativeFinishReason = native;
              }
            }
            final fr = first['finish_reason'];
            if (fr is String && fr.isNotEmpty) {
              finishReason = fr;
              nativeAtFinish = nativeFinishReason;
            }
          }
        }
      },
    );

    try {
      final stream = agentStreamPost(
        dio,
        endpoint: _resolveEndpoint(request.provider),
        payload: payload,
        headers: headers,
        cancelToken: cancelToken,
      );
      await for (final chunk in stream) {
        parser.push(chunk);
        if (pending.isNotEmpty) {
          yield* Stream.fromIterable(List.of(pending));
          pending.clear();
        }
      }
      parser.close();
      if (pending.isNotEmpty) {
        yield* Stream.fromIterable(List.of(pending));
        pending.clear();
      }
    } on Object catch (error) {
      if (pending.isNotEmpty) {
        yield* Stream.fromIterable(List.of(pending));
      }
      yield agentWireErrorFrom(error, request);
      return;
    }

    if (sawError) {
      return;
    }

    if (!sawDone && finishReason == null) {
      yield const AgentWireError(
        'OpenAI-compatible stream ended without finish_reason.',
      );
      return;
    }

    var hasToolCall = false;
    final orderedIndexes = [...toolOrder]..sort();
    for (final index in orderedIndexes) {
      final buffer = toolBuffers[index]!;
      if (buffer.name.isEmpty) {
        continue;
      }
      // A repeated provider id is a relay replay; emitting it runs the tool twice.
      if (buffer.id.isNotEmpty && !emittedToolCallIds.add(buffer.id)) {
        continue;
      }
      hasToolCall = true;
      yield AgentWireToolCallDone(
        id: buffer.id,
        name: buffer.name,
        arguments: parseToolArguments(buffer.args.toString()),
      );
    }
    final stopReason = stopReasonFromName(finishReason);
    final failure = _finishFailure(
      finishReason: finishReason,
      stopReason: stopReason,
      nativeAtFinish: nativeAtFinish,
      nativeFinishReason: nativeFinishReason,
      hasVisibleOutput: hasVisibleText || hasToolCall,
    );
    if (failure != null) {
      yield AgentWireError(failure);
      return;
    }
    yield AgentWireFinish(stopReason: stopReason, usage: usage);
  }

  /// Pi `mapStopReason` 与 OpenRouter 结束原因处理（对齐 Pi 1.10.0）：
  /// `finish_reason: "error"` 写成 `Provider finish_reason: error` 以便重试
  /// 分类识别 (#12206)，并附上与之不同的 native_finish_reason (#11931)；
  /// OpenRouter 把 Gemini 的瞬时 `MALFORMED_RESPONSE` 报成没有可见输出的
  /// `stop` 时，改成可重试的空响应错误 (#12407)。
  static String? _finishFailure({
    required String? finishReason,
    required StopReason stopReason,
    required String? nativeAtFinish,
    required String? nativeFinishReason,
    required bool hasVisibleOutput,
  }) {
    if (stopReason == StopReason.error) {
      final native = nativeAtFinish != null && nativeAtFinish != finishReason
          ? ' (native_finish_reason: $nativeAtFinish)'
          : '';
      return 'Provider finish_reason: $finishReason$native';
    }
    if (stopReason == StopReason.stop &&
        !hasVisibleOutput &&
        nativeFinishReason?.toLowerCase() == 'malformed_response') {
      return 'OpenRouter returned an empty response '
          '(native_finish_reason: $nativeFinishReason)';
    }
    return null;
  }

  static bool _isOpenRouter(ProviderConfig provider) =>
      provider.preset == ProviderPreset.openRouter ||
      provider.baseUrl.toLowerCase().contains('openrouter.ai');

  Stream<AgentWireEvent> _completeAgentNonStream({
    required Dio dio,
    required AgentChatRequest request,
    required CancelToken cancelToken,
  }) async* {
    final payload = _buildAgentPayload(request, stream: false);
    final emittedToolCallIds = <String>{};
    try {
      final response = await dio.post<dynamic>(
        _resolveEndpoint(request.provider),
        data: payload,
        options: Options(
          headers: _agentHeaders(request.apiKey, request.provider),
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(minutes: 5),
        ),
        cancelToken: cancelToken,
      );
      final raw = checkedProviderResponse(response);
      if (raw is Map<String, dynamic>) {
        final choices = raw['choices'];
        if (choices is List && choices.isNotEmpty) {
          final first = choices.first;
          if (first is Map<String, dynamic>) {
            final message = first['message'];
            var text = '';
            if (message is Map<String, dynamic>) {
              text = contentToText(message['content']);
              final calls = message['tool_calls'];
              if (calls is List) {
                for (final call in calls) {
                  if (call is Map<String, dynamic>) {
                    final function = call['function'];
                    final name = function is Map<String, dynamic>
                        ? function['name'] as String? ?? ''
                        : '';
                    final rawArgs = function is Map<String, dynamic>
                        ? function['arguments'] as String?
                        : null;
                    final id = call['id'] as String? ?? '';
                    if (id.isEmpty || emittedToolCallIds.add(id)) {
                      yield AgentWireToolCallDone(
                        id: id,
                        name: name,
                        arguments: parseToolArguments(rawArgs),
                      );
                    }
                  }
                }
              }
            }
            if (text.isNotEmpty) {
              yield AgentWireTextDelta(text);
            }
            final usageRaw = raw['usage'];
            Usage? usage;
            if (usageRaw is Map<String, dynamic>) {
              usage = _parseOpenAiUsage(usageRaw);
            }
            yield AgentWireFinish(
              stopReason: stopReasonFromName(first['finish_reason'] as String?),
              usage: usage,
            );
            return;
          }
        }
      }
      yield const AgentWireError('LLM service returned an unexpected response');
    } on Object catch (error) {
      yield agentWireErrorFrom(error, request);
    }
  }

  Map<String, dynamic> _buildAgentPayload(
    AgentChatRequest request, {
    required bool stream,
  }) {
    return {
      'model': request.model,
      if (stream) 'stream': true,
      if (stream) 'stream_options': {'include_usage': true},
      'messages': _buildAgentMessages(request),
      _maxTokensField(
        request.provider,
        reasoningApi: request.reasoningRequest?.api,
      ): ?request.effectiveMaxOutputTokens,
      ..._reasoningPayload(request),
      if (request.tools.isNotEmpty) ...{
        'tools': [
          for (final tool in request.tools)
            {
              'type': 'function',
              'function': {
                'name': tool.name,
                'description': tool.description,
                'parameters': tool.parameters,
              },
            },
        ],
        'tool_choice': 'auto',
      },
    };
  }

  Map<String, dynamic> _reasoningPayload(AgentChatRequest request) {
    final reasoning = request.reasoningRequest;
    if (reasoning == null) {
      if (request.provider.preset == ProviderPreset.deepseek &&
          request.reasoning != null) {
        return {
          'thinking': {'type': 'enabled'},
        };
      }
      return const {};
    }

    return chatReasoningPayload(
      reasoning,
      maxTokensCeiling: request.effectiveMaxOutputTokens,
    );
  }

  List<Map<String, dynamic>> _buildAgentMessages(AgentChatRequest request) {
    final requiresReasoningContent =
        request.reasoningRequest?.preserveReasoningContent == true;
    return [
      if (request.systemPrompt.trim().isNotEmpty)
        {'role': 'system', 'content': request.systemPrompt.trim()},
      for (final message in request.messages)
        ..._mapAgentMessage(
          message,
          requestProviderId: request.provider.id,
          requestModel: request.model,
          allowImageInput: request.provider.allowImageInput,
          preserveReasoning:
              requiresReasoningContent ||
              (request.reasoningRequest == null &&
                  request.provider.preset == ProviderPreset.deepseek &&
                  request.reasoning != null),
          requiresReasoningContent: requiresReasoningContent,
          useMistralContent:
              request.reasoningRequest?.api ==
                  AgentReasoningApi.mistralPromptMode ||
              request.reasoningRequest?.api == AgentReasoningApi.mistralEffort,
        ),
    ];
  }

  List<Map<String, dynamic>> _mapAgentMessage(
    Message message, {
    required String requestProviderId,
    required String requestModel,
    required bool allowImageInput,
    required bool preserveReasoning,
    required bool requiresReasoningContent,
    required bool useMistralContent,
  }) {
    if (message is UserMessage) {
      final images = allowImageInput ? inlineImagesOf(message) : const [];
      final text = message.text;
      if (images.isEmpty) {
        return [
          {'role': 'user', 'content': text},
        ];
      }
      return [
        {
          'role': 'user',
          'content': [
            if (text.trim().isNotEmpty) {'type': 'text', 'text': text},
            for (final image in images)
              {
                'type': 'image_url',
                'image_url': {
                  'url':
                      'data:${image.mimeType};base64,'
                      '${base64Encode(image.bytes)}',
                },
              },
          ],
        },
      ];
    }
    if (message is AssistantMessage) {
      final isDifferentModel =
          (message.provider != null || message.model != null) &&
          (message.provider != requestProviderId ||
              message.model != requestModel);
      final reasoning = isDifferentModel
          ? ''
          : message.content
                .whereType<AssistantThinkingContent>()
                .map((content) => content.thinking)
                .join();
      return [
        {
          'role': 'assistant',
          if (useMistralContent)
            'content': [
              for (final block in message.content)
                switch (block) {
                  AssistantTextContent() when block.text.isNotEmpty => {
                    'type': 'text',
                    'text': block.text,
                  },
                  AssistantThinkingContent()
                      when !isDifferentModel && block.thinking.isNotEmpty =>
                    {
                      'type': 'thinking',
                      'thinking': [
                        {'type': 'text', 'text': block.thinking},
                      ],
                    },
                  _ => null,
                },
            ].whereType<Map<String, dynamic>>().toList()
          else if (message.text.isNotEmpty)
            'content': message.text,
          if (!useMistralContent && preserveReasoning && reasoning.isNotEmpty)
            'reasoning_content': reasoning
          else if (!useMistralContent && requiresReasoningContent)
            'reasoning_content': '',
          if (message.toolCalls.isNotEmpty)
            'tool_calls': [
              for (final call in message.toolCalls)
                {
                  'id': call.id,
                  'type': 'function',
                  'function': {
                    'name': call.name,
                    'arguments': jsonEncode(call.arguments),
                  },
                },
            ],
        },
      ];
    }
    if (message is ToolResultMessage) {
      final images = allowImageInput ? toolResultImagesOf(message) : const [];
      final hasText = message.text.trim().isNotEmpty;
      final toolResultText = hasText
          ? message.text
          : (images.isNotEmpty ? '(see attached image)' : '(no tool output)');
      return [
        {
          'role': 'tool',
          'tool_call_id': message.toolCallId,
          'content': toolResultText,
        },
        if (images.isNotEmpty)
          {
            'role': 'user',
            'content': [
              {
                'type': 'text',
                'text': 'Visual output returned by ${message.toolName}.',
              },
              for (final image in images)
                if (_openAiImageUrl(image) case final url?)
                  {
                    'type': 'image_url',
                    'image_url': {'url': url},
                  },
            ],
          },
      ];
    }
    return const [];
  }

  static String? _firstNonEmptyString(List<dynamic> candidates) {
    for (final candidate in candidates) {
      if (candidate is String && candidate.isNotEmpty) {
        return candidate;
      }
    }
    return null;
  }

  static Usage _parseOpenAiUsage(Map<String, dynamic> usageRaw) {
    final promptTokens = (usageRaw['prompt_tokens'] as num?)?.toInt() ?? 0;
    final promptDetails = usageRaw['prompt_tokens_details'];
    final cacheRead =
        ((promptDetails is Map<String, dynamic>
                    ? promptDetails['cached_tokens']
                    : null)
                as num?)
            ?.toInt() ??
        (usageRaw['prompt_cache_hit_tokens'] as num?)?.toInt() ??
        (usageRaw['cached_tokens'] as num?)?.toInt() ??
        0;
    final cacheWrite =
        ((promptDetails is Map<String, dynamic>
                    ? promptDetails['cache_write_tokens']
                    : null)
                as num?)
            ?.toInt() ??
        0;
    final rawInput = promptTokens - cacheRead - cacheWrite;
    final input = rawInput < 0 ? 0 : rawInput;
    final output = (usageRaw['completion_tokens'] as num?)?.toInt() ?? 0;
    final computedTotal = input + output + cacheRead + cacheWrite;
    final reportedTotal = (usageRaw['total_tokens'] as num?)?.toInt() ?? 0;
    return Usage(
      input: input,
      output: output,
      cacheRead: cacheRead,
      cacheWrite: cacheWrite,
      totalTokens: computedTotal > 0 ? computedTotal : reportedTotal,
    );
  }

  static String _mistralThinkingText(dynamic value) {
    if (value is! List) return '';
    return value
        .whereType<Map<String, dynamic>>()
        .map((part) => part['text'])
        .whereType<String>()
        .join();
  }

  String? _openAiImageUrl(ImageContent image) {
    if (image.source.url case final url?) return url;
    final data = image.source.base64Data;
    final mimeType = image.source.mimeType;
    if (data == null || mimeType == null) return null;
    return 'data:$mimeType;base64,$data';
  }

  Map<String, dynamic> _agentHeaders(String? apiKey, ProviderConfig provider) {
    return {
      ...provider.attributionHeaders,
      'Content-Type': 'application/json',
      if (apiKey != null && apiKey.trim().isNotEmpty)
        'Authorization': 'Bearer ${apiKey.trim()}',
    };
  }

  Future<Response<dynamic>> _postWithFallback({
    required Dio dio,
    required PromptAssistantRequest request,
    required String endpoint,
    required Map<String, dynamic> payload,
    required CancelToken cancelToken,
  }) async {
    final headers = <String, dynamic>{
      ...request.provider.attributionHeaders,
      'Content-Type': 'application/json',
    };
    if (request.apiKey != null && request.apiKey!.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${request.apiKey!.trim()}';
    }

    try {
      return await dio.post<dynamic>(
        endpoint,
        data: payload,
        options: Options(
          headers: headers,
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: request.responseTimeout,
        ),
        cancelToken: cancelToken,
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      final explicit = request.reasoningRequest?.enabled != null;
      final shouldRetryDeepSeek =
          request.provider.preset == ProviderPreset.deepseek &&
          endpoint.endsWith('/v1/chat/completions') &&
          (status == 400 || status == 404) &&
          (!explicit || _isEndpointError(e.response?.data, status));
      if (status == 400 && explicit && rejectedReasoningField(e) != null) {
        rethrow;
      }
      if (shouldRetryDeepSeek) {
        return dio.post<dynamic>(
          endpoint.replaceFirst('/v1/chat/completions', '/chat/completions'),
          data: payload,
          options: Options(
            headers: headers,
            sendTimeout: const Duration(seconds: 30),
            receiveTimeout: request.responseTimeout,
          ),
          cancelToken: cancelToken,
        );
      }
      if (status == 400) {
        return dio.post<dynamic>(
          endpoint,
          data: {
            'model': payload['model'],
            'stream': false,
            'messages': payload['messages'],
            if (explicit) ...chatReasoningPayload(request.reasoningRequest),
          },
          options: Options(
            headers: headers,
            sendTimeout: const Duration(seconds: 30),
            receiveTimeout: request.responseTimeout,
          ),
          cancelToken: cancelToken,
        );
      }
      rethrow;
    }
  }

  bool _isEndpointError(Object? body, int? status) {
    final error = body is Map ? body['error'] ?? body : body;
    if (error is Map &&
        const {
          'invalid_url',
          'invalid_path',
          'unknown_endpoint',
          'endpoint_not_found',
          'route_not_found',
        }.contains(error['code'])) {
      return true;
    }
    final message = providerErrorDetail(body)?.trim() ?? '';
    if (status == 404) {
      if (body == null || (body is String && message.isEmpty)) return true;
      if (body is String &&
          RegExp(
            r'^(?:<!doctype\s+html\b|<html\b)',
            caseSensitive: false,
          ).hasMatch(message)) {
        return !RegExp(
          r'\b(?:unknown|invalid|unsupported|unrecognized|missing)\s+(?:model|field|parameter|argument)\b'
          r'|\b(?:model|field|parameter|argument)\b[^<\n]*\b(?:not found|does not exist|not supported|is invalid)\b',
          caseSensitive: false,
        ).hasMatch(message);
      }
    }
    if (status == 404 &&
        RegExp(
          r'^(?:404 )?(?:page )?not found$',
          caseSensitive: false,
        ).hasMatch(message)) {
      return true;
    }
    return RegExp(
      r'\b(?:unknown|invalid|unsupported|unrecognized|incorrect)\s+(?:(?:request|api)\s+)?(?:url|path|endpoint|route)\b'
      r'|\b(?:url|path|endpoint|route)\b[^\n]{0,80}\b(?:not found|does not exist)\b'
      r'|cannot post /v1/chat/completions\b',
      caseSensitive: false,
    ).hasMatch(message);
  }

  List<Map<String, dynamic>> _buildMessages(PromptAssistantRequest request) {
    return [
      if (request.systemPrompt.trim().isNotEmpty)
        {'role': 'system', 'content': request.systemPrompt.trim()},
      {'role': 'user', 'content': _buildUserContent(request.userParts)},
    ];
  }

  Object _buildUserContent(List<PromptAssistantContentPart> parts) {
    final hasImage = parts.any((part) => part is PromptAssistantImagePart);
    if (!hasImage) {
      return parts.map(_partText).where((e) => e.isNotEmpty).join('\n');
    }

    return [
      for (final part in parts)
        if (part is PromptAssistantTextPart)
          {'type': 'text', 'text': part.text}
        else if (part is PromptAssistantImagePart)
          {
            'type': 'image_url',
            'image_url': {'url': imageDataUri(part)},
          },
    ];
  }

  String _partText(PromptAssistantContentPart part) {
    if (part is PromptAssistantTextPart) {
      return part.text;
    }
    return '';
  }

  String _maxTokensField(
    ProviderConfig provider, {
    AgentReasoningApi? reasoningApi,
  }) {
    final id = provider.id.toLowerCase();
    final baseUrl = provider.baseUrl.toLowerCase();
    final usesLegacyField =
        reasoningApi == AgentReasoningApi.deepSeek ||
        reasoningApi == AgentReasoningApi.mistralPromptMode ||
        reasoningApi == AgentReasoningApi.mistralEffort ||
        provider.preset == ProviderPreset.mistral ||
        id == 'mistral' ||
        baseUrl.contains('api.mistral.ai') ||
        id == 'deepseek' ||
        baseUrl.contains('deepseek.com') ||
        provider.preset == ProviderPreset.kimiCoding ||
        id == 'kimi-coding' ||
        baseUrl.contains('api.kimi.com/coding') ||
        id == 'moonshotai' ||
        id == 'moonshotai-cn' ||
        baseUrl.contains('api.moonshot.') ||
        baseUrl.contains('chutes.ai') ||
        id == 'together' ||
        baseUrl.contains('api.together.ai') ||
        baseUrl.contains('api.together.xyz') ||
        id == 'cloudflare-ai-gateway' ||
        baseUrl.contains('gateway.ai.cloudflare.com') ||
        id == 'nvidia' ||
        baseUrl.contains('integrate.api.nvidia.com') ||
        id == 'ant-ling' ||
        baseUrl.contains('api.ant-ling.com') ||
        id == 'zai' ||
        id == 'zai-coding-cn' ||
        baseUrl.contains('api.z.ai') ||
        baseUrl.contains('open.bigmodel.cn');
    return usesLegacyField ? 'max_tokens' : 'max_completion_tokens';
  }

  String _resolveEndpoint(ProviderConfig provider) {
    if (provider.preset == ProviderPreset.pollinations ||
        provider.type == ProviderType.pollinations) {
      return 'https://gen.pollinations.ai/v1/chat/completions';
    }

    final base = normalizedBaseUrl(provider.baseUrl);
    if (base.endsWith('/chat/completions')) {
      return base;
    }
    if (provider.preset == ProviderPreset.deepseek &&
        base == 'https://api.deepseek.com') {
      return '$base/chat/completions';
    }
    if (base.endsWith('/v1')) {
      return '$base/chat/completions';
    }
    return '$base/v1/chat/completions';
  }

  String _resolveModelsEndpoint(ProviderConfig provider) {
    final base = normalizedBaseUrl(provider.baseUrl);
    if (base.endsWith('/models')) {
      return base;
    }
    if (base.endsWith('/v1')) {
      return '$base/models';
    }
    return '$base/v1/models';
  }

  String _resolveOllamaTagsEndpoint(ProviderConfig provider) {
    final base = normalizedBaseUrl(provider.baseUrl);
    if (base.endsWith('/v1')) {
      return '${base.substring(0, base.length - 3)}/api/tags';
    }
    return '$base/api/tags';
  }

  String _extractResponseContent(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      final choices = raw['choices'];
      if (choices is List && choices.isNotEmpty) {
        final first = choices.first;
        if (first is Map<String, dynamic>) {
          final delta = first['delta'];
          if (delta is Map<String, dynamic>) {
            return contentToText(delta['content']);
          }
          final message = first['message'];
          if (message is Map<String, dynamic>) {
            return contentToText(message['content']);
          }
          return contentToText(first['text']);
        }
      }
      final outputText = contentToText(raw['output_text']);
      if (outputText.isNotEmpty) return outputText;
      final message = raw['message'];
      if (message is Map<String, dynamic>) {
        return contentToText(message['content']);
      }
      final text = contentToText(raw['text']);
      if (text.isNotEmpty) return text;
      final response = contentToText(raw['response']);
      if (response.isNotEmpty) return response;
    }
    return contentToText(raw);
  }
}

class _OpenAiToolBuffer {
  String id = '';
  String name = '';
  final StringBuffer args = StringBuffer();
}
