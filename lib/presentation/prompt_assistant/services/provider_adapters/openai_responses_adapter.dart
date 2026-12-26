import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../../core/agent/agent_types.dart';
import '../../models/agent_protocol.dart';
import '../../../../data/models/prompt_assistant/prompt_assistant_models.dart';
import 'agent_wire_helpers.dart';
import 'openai_chat_completions_adapter.dart';
import 'prompt_assistant_adapter.dart';
import 'reasoning_payload.dart';
import 'reasoning_rejection.dart';

class OpenAiResponsesAdapter extends PromptAssistantProviderAdapter {
  const OpenAiResponsesAdapter();

  @override
  Future<List<String>> fetchModels({
    required Dio dio,
    required ProviderConfig provider,
    required String? apiKey,
  }) {
    return const OpenAiChatCompletionsAdapter().fetchModels(
      dio: dio,
      provider: provider,
      apiKey: apiKey,
    );
  }

  @override
  Future<String> complete({
    required Dio dio,
    required PromptAssistantRequest request,
    required CancelToken cancelToken,
  }) async {
    final headers = <String, dynamic>{
      ...request.provider.attributionHeaders,
      'Content-Type': 'application/json',
    };
    if (request.apiKey != null && request.apiKey!.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${request.apiKey!.trim()}';
    }

    final response = await dio.post<dynamic>(
      _resolveEndpoint(request.provider),
      data: {
        'model': request.model,
        'stream': false,
        'instructions': request.systemPrompt,
        if (responsesReasoningEffort(request.reasoningRequest, null)
            case final effort?)
          'reasoning': {'effort': effort},
        'max_output_tokens': ?request.maxOutputTokens,
        if (request.responseFormat == PromptAssistantResponseFormat.jsonObject)
          'text': {
            'format': {'type': 'json_object'},
          },
        'input': [
          {'role': 'user', 'content': _inputParts(request.userParts)},
        ],
      },
      options: Options(
        headers: headers,
        sendTimeout: const Duration(seconds: 30),
        receiveTimeout: request.responseTimeout,
      ),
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
    final pending = <AgentWireEvent>[];
    var stopReason = StopReason.stop;
    Usage? usage;
    var sawError = false;
    var sawTerminalEvent = false;
    final emittedToolCalls = <String>{};
    final reasoningIdsByOutput = <int, String>{};
    final reasoningItems = <String, Map<String, dynamic>>{};
    final reasoningTextSeen = <String>{};
    String? activeReasoningId;
    final payload = _buildAgentPayload(request);

    final parser = AgentSseParser(
      onEvent: (event, data) {
        final json = parseSseJson(data);
        if (json == null) {
          return;
        }
        switch (event) {
          case 'response.output_text.delta':
            final delta = json['delta'];
            if (delta is String && delta.isNotEmpty) {
              pending.add(AgentWireTextDelta(delta));
            }
          case 'response.output_item.added':
            final item = json['item'];
            final outputIndex = (json['output_index'] as num?)?.toInt();
            if (item is Map<String, dynamic> &&
                item['type'] == 'reasoning' &&
                outputIndex != null &&
                item['id'] is String) {
              reasoningIdsByOutput[outputIndex] = item['id'] as String;
              activeReasoningId = item['id'] as String;
            }
          case 'response.reasoning_summary_text.delta':
          case 'response.reasoning_text.delta':
            final delta = json['delta'];
            final outputIndex = (json['output_index'] as num?)?.toInt();
            final itemId =
                json['item_id'] as String? ??
                (outputIndex == null
                    ? activeReasoningId
                    : reasoningIdsByOutput[outputIndex] ??
                          'reasoning-output-$outputIndex');
            if (delta is String && delta.isNotEmpty) {
              if (itemId != null) reasoningTextSeen.add(itemId);
              pending.add(AgentWireThinkingDelta(delta, itemId: itemId));
            }
          case 'response.output_item.done':
            final item = json['item'];
            if (item is Map<String, dynamic> && item['type'] == 'reasoning') {
              final itemId = item['id'] as String? ?? '';
              final outputIndex = (json['output_index'] as num?)?.toInt();
              if (outputIndex != null && itemId.isNotEmpty) {
                reasoningIdsByOutput[outputIndex] = itemId;
              }
              if (itemId.isNotEmpty) activeReasoningId = itemId;
              final summaryText = _responseReasoningText(item['summary']);
              final contentText = _responseReasoningText(item['content']);
              final completeText = summaryText.isNotEmpty
                  ? summaryText
                  : contentText;
              if (!reasoningTextSeen.contains(itemId)) {
                pending.add(
                  AgentWireThinkingDelta(completeText, itemId: itemId),
                );
                reasoningTextSeen.add(itemId);
              }
              reasoningItems[itemId] = Map<String, dynamic>.from(item);
              pending.add(
                AgentWireThinkingSignature(
                  jsonEncode(item),
                  itemId: itemId,
                  replace: true,
                ),
              );
            } else if (item is Map<String, dynamic> &&
                item['type'] == 'function_call') {
              final callId = item['call_id'] as String? ?? '';
              if (emittedToolCalls.add(callId)) {
                pending.add(
                  AgentWireToolCallDone(
                    id: callId,
                    name: item['name'] as String? ?? '',
                    arguments: parseToolArguments(item['arguments'] as String?),
                  ),
                );
                stopReason = StopReason.toolUse;
              }
            }
          case 'response.completed':
            sawTerminalEvent = true;
            final response = json['response'];
            if (response is Map<String, dynamic>) {
              final output = response['output'];
              if (output is List) {
                for (final rawItem in output) {
                  if (rawItem is! Map<String, dynamic> ||
                      rawItem['type'] != 'reasoning' ||
                      rawItem['id'] is! String) {
                    continue;
                  }
                  final itemId = rawItem['id'] as String;
                  final stored = reasoningItems[itemId];
                  final merged = <String, dynamic>{
                    ...?stored,
                    ...rawItem,
                  };
                  if (!reasoningTextSeen.contains(itemId)) {
                    final summaryText = _responseReasoningText(
                      merged['summary'],
                    );
                    final contentText = _responseReasoningText(
                      merged['content'],
                    );
                    pending.add(
                      AgentWireThinkingDelta(
                        summaryText.isNotEmpty ? summaryText : contentText,
                        itemId: itemId,
                      ),
                    );
                    reasoningTextSeen.add(itemId);
                  }
                  reasoningItems[itemId] = merged;
                  pending.add(
                    AgentWireThinkingSignature(
                      jsonEncode(merged),
                      itemId: itemId,
                      replace: true,
                    ),
                  );
                }
              }
              final usageRaw = response['usage'];
              if (usageRaw is Map<String, dynamic>) {
                final rawInput =
                    (usageRaw['input_tokens'] as num?)?.toInt() ?? 0;
                final inputDetails = usageRaw['input_tokens_details'];
                final cacheRead =
                    ((inputDetails is Map<String, dynamic>
                                ? inputDetails['cached_tokens']
                                : null)
                            as num?)
                        ?.toInt() ??
                    0;
                final input = rawInput - cacheRead;
                final output =
                    (usageRaw['output_tokens'] as num?)?.toInt() ?? 0;
                usage = Usage(
                  input: input < 0 ? 0 : input,
                  output: output,
                  cacheRead: cacheRead,
                  totalTokens:
                      (usageRaw['total_tokens'] as num?)?.toInt() ??
                      (rawInput + output),
                );
              }
            }
          case 'response.incomplete':
            sawTerminalEvent = true;
            stopReason = StopReason.length;
          case 'response.failed':
          case 'error':
            sawTerminalEvent = true;
            sawError = true;
            final response = json['response'];
            final body =
                response is Map &&
                    providerErrorDetail(response['error']) != null
                ? response
                : json;
            pending.add(
              agentWireErrorFrom(ProviderResponseError(body, payload), request),
            );
          default:
            break;
        }
      },
    );

    try {
      final stream = agentStreamPost(
        dio,
        endpoint: _resolveEndpoint(request.provider),
        payload: payload,
        headers: _agentHeaders(
          request.apiKey,
          provider: request.provider,
          sessionId: request.sessionId,
        ),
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
    if (!sawTerminalEvent) {
      yield const AgentWireError(
        'OpenAI Responses stream ended before a terminal response event.',
      );
      return;
    }
    yield AgentWireFinish(stopReason: stopReason, usage: usage);
  }

  Map<String, dynamic> _buildAgentPayload(AgentChatRequest request) {
    final input = <Map<String, dynamic>>[];
    for (final message in request.messages) {
      if (message is UserMessage) {
        final images = inlineImagesOf(message);
        input.add({
          'type': 'message',
          'role': 'user',
          'content': [
            if (message.text.trim().isNotEmpty)
              {'type': 'input_text', 'text': message.text},
            for (final image in images)
              {
                'type': 'input_image',
                'image_url':
                    'data:${image.mimeType};base64,${base64Encode(image.bytes)}',
                'detail': 'auto',
              },
          ],
        });
      } else if (message is AssistantMessage) {
        for (final block in message.content) {
          switch (block) {
            case AssistantThinkingContent()
                when message.provider == request.provider.id &&
                    message.model == request.model &&
                    block.signature?.isNotEmpty == true:
              final item = _decodeReasoningItem(block.signature!);
              if (item != null) input.add(item);
            case AssistantTextContent() when block.text.isNotEmpty:
              input.add({
                'type': 'message',
                'role': 'assistant',
                'content': [
                  {'type': 'output_text', 'text': block.text},
                ],
              });
            case ToolCallContent():
              input.add({
                'type': 'function_call',
                'call_id': block.id,
                'name': block.name,
                // OpenAI 返回的调用带 status "completed"，回放时保持一致，
                // 否则历史前缀对不上，GPT-6.2 起会丢掉其后的推理
                // （对齐 Pi 1.10.0 #12367）。失败的消息不会回放，所以恒为 completed。
                'status': 'completed',
                'arguments': jsonEncode(block.arguments),
              });
            default:
              break;
          }
        }
      } else if (message is ToolResultMessage) {
        final images = toolResultImagesOf(message);
        // Pi keeps multimodal output on the call itself. A synthetic user
        // turn here can split the outputs of a parallel tool-call batch.
        input.add({
          'type': 'function_call_output',
          'call_id': message.toolCallId,
          'output': images.isEmpty
              ? message.text
              : [
                  if (message.text.isNotEmpty)
                    {'type': 'input_text', 'text': message.text},
                  for (final image in images)
                    if (_openAiImageUrl(image) case final url?)
                      {
                        'type': 'input_image',
                        'image_url': url,
                        'detail': 'auto',
                      },
                ],
        });
      }
    }

    final reasoning = request.reasoningRequest;
    final effort = responsesReasoningEffort(reasoning, request.reasoning);
    return {
      'model': request.model,
      'stream': true,
      'store': false,
      if (request.effectiveMaxOutputTokens case final maxTokens?)
        'max_output_tokens': maxTokens < 16 ? 16 : maxTokens,
      if (effort != null)
        'reasoning': {
          'effort': effort,
          if (reasoning?.requestReasoningReplay != false) 'summary': 'auto',
        },
      if (reasoning?.api == AgentReasoningApi.openAiResponses &&
          reasoning!.requestReasoningReplay &&
          (reasoning.enabled == true ||
              reasoning.alwaysIncludeEncryptedReasoning))
        'include': ['reasoning.encrypted_content'],
      if (request.systemPrompt.trim().isNotEmpty)
        'instructions': request.systemPrompt.trim(),
      'input': input,
      if (request.tools.isNotEmpty)
        'tools': [
          for (final tool in request.tools)
            {
              'type': 'function',
              'name': tool.name,
              'description': tool.description,
              'parameters': tool.parameters,
              // Without `strict`, Responses treats the tool as strict and
              // forces the model to fill every optional parameter.
              'strict': false,
            },
        ],
    };
  }

  Map<String, dynamic>? _decodeReasoningItem(String signature) {
    try {
      final value = jsonDecode(signature);
      if (value is! Map<String, dynamic> || value['type'] != 'reasoning') {
        return null;
      }
      final encrypted = value['encrypted_content'];
      if ((encrypted is String && encrypted.trim().isNotEmpty) ||
          _responseReasoningText(value['content']).trim().isNotEmpty) {
        return value;
      }
      return null;
    } on FormatException {
      return null;
    }
  }

  static String _responseReasoningText(dynamic value) {
    if (value is! List) return '';
    return value
        .whereType<Map<String, dynamic>>()
        .map((item) => item['text'])
        .whereType<String>()
        .join('\n\n');
  }

  String? _openAiImageUrl(ImageContent image) {
    if (image.source.url case final url?) return url;
    final data = image.source.base64Data;
    final mimeType = image.source.mimeType;
    if (data == null || mimeType == null) return null;
    return 'data:$mimeType;base64,$data';
  }

  Map<String, dynamic> _agentHeaders(
    String? apiKey, {
    required ProviderConfig provider,
    required String sessionId,
  }) {
    final trimmedSession = sessionId.trim();
    final baseUrl = provider.baseUrl.toLowerCase();
    final isOpenRouter =
        provider.preset == ProviderPreset.openRouter ||
        baseUrl.contains('openrouter.ai');
    final isOpenAi =
        provider.preset == ProviderPreset.openaiResponses ||
        baseUrl.contains('api.openai.com');
    return {
      ...provider.attributionHeaders,
      'Content-Type': 'application/json',
      if (apiKey != null && apiKey.trim().isNotEmpty)
        'Authorization': 'Bearer ${apiKey.trim()}',
      if (trimmedSession.isNotEmpty && isOpenRouter)
        'x-session-id': trimmedSession,
      if (trimmedSession.isNotEmpty && isOpenAi) 'session-id': trimmedSession,
    };
  }

  List<Map<String, dynamic>> _inputParts(
    List<PromptAssistantContentPart> parts,
  ) {
    return [
      for (final part in parts)
        if (part is PromptAssistantTextPart)
          {'type': 'input_text', 'text': part.text}
        else if (part is PromptAssistantImagePart)
          {
            'type': 'input_image',
            'image_url': imageDataUri(part),
            'detail': 'auto',
          },
    ];
  }

  String _resolveEndpoint(ProviderConfig provider) {
    final base = normalizedBaseUrl(provider.baseUrl);
    if (base.endsWith('/responses')) {
      return base;
    }
    if (base.endsWith('/v1')) {
      return '$base/responses';
    }
    return '$base/v1/responses';
  }

  String _extractResponseContent(dynamic raw) {
    if (raw is Map<String, dynamic>) {
      final outputText = contentToText(raw['output_text']);
      if (outputText.isNotEmpty) return outputText;

      final output = raw['output'];
      if (output is List) {
        final parts = <String>[];
        for (final item in output) {
          if (item is Map<String, dynamic> && item['type'] == 'message') {
            final content = item['content'];
            if (content is List) {
              for (final part in content) {
                parts.add(contentToText(part));
              }
            } else {
              parts.add(contentToText(content));
            }
          }
        }
        final joined = parts.where((e) => e.isNotEmpty).join();
        if (joined.isNotEmpty) return joined;
      }
    }
    return contentToText(raw);
  }
}
