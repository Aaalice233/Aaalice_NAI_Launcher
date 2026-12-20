import 'dart:convert';

import '../../../agent_types.dart';
import '../../harness_messages.dart';

/// Codec for message payloads nested in session entries and records.
abstract final class SessionJsonlCodec {
  static Map<String, dynamic> encode(AgentMessage message) {
    if (message is UserMessage) {
      return {
        'role': 'user',
        'text': message.text,
        'images': [
          for (final image in message.images)
            {
              if (image.source.url case final url?) 'url': url,
              if (image.source.mimeType case final mimeType?)
                'mimeType': mimeType,
              if (image.source.base64Data case final base64?)
                'base64': base64,
            },
        ],
        'timestamp': message.timestamp,
      };
    }
    if (message is AssistantMessage) {
      return {
        'role': 'assistant',
        'content': [
          for (final block in message.content)
            switch (block) {
              AssistantTextContent() => {
                'type': 'text',
                'text': block.text,
                if (block.signature != null) 'signature': block.signature,
              },
              AssistantThinkingContent() => {
                'type': 'thinking',
                'thinking': block.thinking,
                if (block.signature != null) 'signature': block.signature,
              },
              ToolCallContent() => {
                'type': 'toolCall',
                'id': block.id,
                'name': block.name,
                'arguments': block.arguments,
                if (block.thoughtSignature != null)
                  'thoughtSignature': block.thoughtSignature,
              },
            },
        ],
        // Retain legacy fields so older clients can still open new sessions.
        'text': message.text,
        'thinking': [
          for (final block in message.content)
            if (block is AssistantThinkingContent) block.thinking,
        ],
        'toolCalls': [
          for (final call in message.toolCalls)
            {
              'id': call.id,
              'name': call.name,
              'arguments': call.arguments,
              if (call.thoughtSignature != null)
                'thoughtSignature': call.thoughtSignature,
            },
        ],
        'stopReason': message.stopReason.name,
        'errorMessage': message.errorMessage,
        'usage': message.usage?.toJson(),
        'provider': message.provider,
        'model': message.model,
        if (message.thinkingLevel != null)
          'thinkingLevel': message.thinkingLevel,
        'timestamp': message.timestamp,
      };
    }
    if (message is ToolResultMessage) {
      final details = _jsonCompatibleValue(message.details);
      return {
        'role': 'toolResult',
        'toolCallId': message.toolCallId,
        'toolName': message.toolName,
        'contentBlocks': [
          for (final block in message.content)
            switch (block) {
              ToolResultTextContent() => {'type': 'text', 'text': block.text},
              ToolResultImageContent() => {
                'type': 'image',
                if (block.image.source.url case final url?) 'url': url,
                if (block.image.source.mimeType case final mimeType?)
                  'mimeType': mimeType,
                if (block.image.source.base64Data case final base64?)
                  'base64': base64,
              },
            },
        ],
        // Legacy readers only understand the flattened textual result.
        'content': message.text,
        if (details != null) 'details': details,
        if (message.usage != null) 'usage': message.usage!.toJson(),
        if (message.addedToolNames != null)
          'addedToolNames': message.addedToolNames,
        'isError': message.isError,
        if (message.durationMs != null) 'durationMs': message.durationMs,
        'timestamp': message.timestamp,
      };
    }
    if (message is HarnessCustomMessage) {
      final details = _jsonCompatibleValue(message.details);
      return {
        'role': 'custom',
        'customType': message.customType,
        'display': message.display,
        if (message.textContent case final text?) 'textContent': text,
        if (message.blockContent case final blocks?)
          'contentBlocks': [
            for (final block in blocks) _encodeUserContent(block),
          ],
        if (details != null) 'details': details,
        'timestamp': message.timestamp,
      };
    }
    return {'role': message.role, 'timestamp': message.timestamp};
  }

  static AgentMessage? decode(Object? value) {
    if (value is! Map<String, dynamic>) return null;
    try {
      final timestamp =
          _optionalInt(value['timestamp']) ??
          DateTime.now().millisecondsSinceEpoch;
      switch (value['role']) {
        case 'user':
          final text = _optionalString(value['text']);
          final images = _optionalList(value['images']) ?? const [];
          return UserMessage(
            content: [
              if (text != null && text.isNotEmpty) UserTextContent(text),
              for (final image in images)
                UserImageContent(_decodeImageContent(_requireJsonMap(image))),
            ],
            timestamp: timestamp,
          );
        case 'assistant':
          final stopReasonName = _optionalString(value['stopReason']);
          return AssistantMessage(
            content: _decodeAssistantContent(value),
            stopReason: StopReason.values.firstWhere(
              (reason) => reason.name == stopReasonName,
              orElse: () => StopReason.stop,
            ),
            errorMessage: _optionalString(value['errorMessage']),
            usage: _decodeOptionalUsage(value['usage']),
            provider: _optionalString(value['provider']),
            model: _optionalString(value['model']),
            thinkingLevel: _optionalString(value['thinkingLevel']),
            timestamp: timestamp,
          );
        case 'toolResult':
          return ToolResultMessage(
            toolCallId: _optionalString(value['toolCallId']) ?? '',
            toolName: _optionalString(value['toolName']) ?? '',
            content: _decodeToolResultContent(value),
            details: value['details'],
            usage: _decodeOptionalUsage(value['usage']),
            addedToolNames: _optionalStringList(value['addedToolNames']),
            isError: _optionalBool(value['isError']) ?? false,
            durationMs: _optionalInt(value['durationMs']),
            timestamp: timestamp,
          );
        case 'custom':
          final customType = value['customType'];
          if (customType is! String || customType.isEmpty) return null;
          return HarnessCustomMessage(
            customType: customType,
            display: _optionalBool(value['display']) ?? false,
            textContent: _optionalString(value['textContent']),
            blockContent: _decodeOptionalUserContent(value['contentBlocks']),
            details: value['details'],
            timestamp: timestamp,
          );
        default:
          return null;
      }
    } on _CodecDecodeError {
      return null;
    }
  }

  static Map<String, dynamic> _encodeUserContent(UserContent block) =>
      switch (block) {
        UserTextContent() => {'type': 'text', 'text': block.text},
        UserImageContent() => {
          'type': 'image',
          if (block.image.source.url case final url?) 'url': url,
          if (block.image.source.mimeType case final mimeType?)
            'mimeType': mimeType,
          if (block.image.source.base64Data case final base64?)
            'base64': base64,
        },
      };

  static List<UserContent>? _decodeOptionalUserContent(Object? value) {
    if (value == null) return null;
    final list = _optionalList(value)!;
    final blocks = <UserContent>[];
    for (final rawBlock in list) {
      final block = _requireJsonMap(rawBlock);
      final type = _requireString(block['type']);
      switch (type) {
        case 'text':
          blocks.add(UserTextContent(_optionalString(block['text']) ?? ''));
        case 'image':
          blocks.add(UserImageContent(_decodeImageContent(block)));
      }
    }
    return List<UserContent>.unmodifiable(blocks);
  }

  static List<AssistantContent> _decodeAssistantContent(
    Map<String, dynamic> value,
  ) {
    final content = _optionalList(value['content']);
    if (content != null) {
      final blocks = <AssistantContent>[];
      for (final rawItem in content) {
        final item = _requireJsonMap(rawItem);
        final type = _requireString(item['type']);
        switch (type) {
          case 'text':
            blocks.add(
              AssistantTextContent(
                _optionalString(item['text']) ?? '',
                signature: _optionalString(item['signature']),
              ),
            );
          case 'thinking':
            blocks.add(
              AssistantThinkingContent(
                _optionalString(item['thinking']) ?? '',
                signature: _optionalString(item['signature']),
              ),
            );
          case 'toolCall':
            blocks.add(
              ToolCallContent(
                id: _optionalString(item['id']) ?? '',
                name: _optionalString(item['name']) ?? '',
                arguments: _optionalStringKeyMap(item['arguments']) ?? const {},
                thoughtSignature: _optionalString(item['thoughtSignature']),
              ),
            );
        }
      }
      return blocks;
    }
    final text = _optionalString(value['text']);
    final thinkingList = _optionalStringList(value['thinking']) ?? const [];
    final toolCalls = _optionalList(value['toolCalls']) ?? const [];
    return [
      if (text != null && text.isNotEmpty) AssistantTextContent(text),
      for (final thinking in thinkingList) AssistantThinkingContent(thinking),
      for (final rawCall in toolCalls)
        _decodeLegacyToolCall(_requireJsonMap(rawCall)),
    ];
  }

  static ToolCallContent _decodeLegacyToolCall(Map<String, dynamic> call) =>
      ToolCallContent(
        id: _optionalString(call['id']) ?? '',
        name: _optionalString(call['name']) ?? '',
        arguments: _optionalStringKeyMap(call['arguments']) ?? const {},
        thoughtSignature: _optionalString(call['thoughtSignature']),
      );

  static List<ToolResultContent> _decodeToolResultContent(
    Map<String, dynamic> value,
  ) {
    final blocks = _optionalList(value['contentBlocks']);
    if (blocks != null) {
      final result = <ToolResultContent>[];
      for (final rawBlock in blocks) {
        final block = _requireJsonMap(rawBlock);
        final type = _requireString(block['type']);
        switch (type) {
          case 'text':
            result.add(
              ToolResultTextContent(_optionalString(block['text']) ?? ''),
            );
          case 'image':
            result.add(ToolResultImageContent(_decodeImageContent(block)));
        }
      }
      return List<ToolResultContent>.unmodifiable(result);
    }
    final text = _optionalString(value['content']);
    return [
      if (text != null && text.isNotEmpty) ToolResultTextContent(text),
    ];
  }

  static Usage? decodeUsage(Object? value) {
    if (value == null) return null;
    try {
      return _decodeUsageStrict(value);
    } on _CodecDecodeError {
      return null;
    }
  }

  static Usage? _decodeOptionalUsage(Object? value) =>
      value == null ? null : _decodeUsageStrict(value);

  static Usage _decodeUsageStrict(Object? value) {
    final map = _requireJsonMap(value);
    final rawCost = map['cost'];
    final Cost cost;
    if (rawCost == null) {
      cost = const Cost();
    } else {
      final costMap = _requireJsonMap(rawCost);
      cost = Cost(
        input: _optionalDouble(costMap['input']) ?? 0,
        output: _optionalDouble(costMap['output']) ?? 0,
        cacheRead: _optionalDouble(costMap['cacheRead']) ?? 0,
        cacheWrite: _optionalDouble(costMap['cacheWrite']) ?? 0,
        total: _optionalDouble(costMap['total']) ?? 0,
      );
    }
    return Usage(
      input: _optionalInt(map['input']) ?? 0,
      output: _optionalInt(map['output']) ?? 0,
      cacheRead: _optionalInt(map['cacheRead']) ?? 0,
      cacheWrite: _optionalInt(map['cacheWrite']) ?? 0,
      totalTokens: _optionalInt(map['totalTokens']) ?? 0,
      cost: cost,
    );
  }

  static ImageContent _decodeImageContent(Map<String, dynamic> map) {
    final url = _optionalString(map['url']);
    final mimeType = _optionalString(map['mimeType']);
    final base64 = _optionalString(map['base64']);
    if (url != null) {
      return ImageContent(source: ImageSource.url(url: url));
    }
    if (mimeType != null && base64 != null) {
      return ImageContent(
        source: ImageSource.base64(mimeType: mimeType, base64Data: base64),
      );
    }
    throw const _CodecDecodeError();
  }

  static Map<String, dynamic> _requireJsonMap(Object? value) {
    if (value is Map<String, dynamic>) return value;
    throw const _CodecDecodeError();
  }

  static String _requireString(Object? value) {
    if (value is String) return value;
    throw const _CodecDecodeError();
  }

  static String? _optionalString(Object? value) {
    if (value == null) return null;
    if (value is String) return value;
    throw const _CodecDecodeError();
  }

  static bool? _optionalBool(Object? value) {
    if (value == null) return null;
    if (value is bool) return value;
    throw const _CodecDecodeError();
  }

  static int? _optionalInt(Object? value) {
    if (value == null) return null;
    if (value is num && value.isFinite) return value.toInt();
    throw const _CodecDecodeError();
  }

  static double? _optionalDouble(Object? value) {
    if (value == null) return null;
    if (value is num && value.isFinite) return value.toDouble();
    throw const _CodecDecodeError();
  }

  static List<Object?>? _optionalList(Object? value) {
    if (value == null) return null;
    if (value is List) return value;
    throw const _CodecDecodeError();
  }

  static List<String>? _optionalStringList(Object? value) {
    if (value == null) return null;
    if (value is! List) throw const _CodecDecodeError();
    final result = <String>[];
    for (final item in value) {
      if (item is! String) throw const _CodecDecodeError();
      result.add(item);
    }
    return List<String>.unmodifiable(result);
  }

  static Map<String, dynamic>? _optionalStringKeyMap(Object? value) {
    if (value == null) return null;
    if (value is Map<String, dynamic>) return value;
    if (value is Map && value.keys.every((key) => key is String)) {
      return Map<String, dynamic>.from(value);
    }
    throw const _CodecDecodeError();
  }

  static Object? _jsonCompatibleValue(Object? value) {
    if (value == null) return null;
    try {
      return jsonDecode(jsonEncode(value));
    } catch (_) {
      return null;
    }
  }
}

class _CodecDecodeError implements Exception {
  const _CodecDecodeError();
}
