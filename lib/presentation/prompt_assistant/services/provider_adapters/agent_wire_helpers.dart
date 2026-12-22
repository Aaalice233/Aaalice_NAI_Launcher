import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../models/agent_protocol.dart';
import '../llm_request_retry_policy.dart';
import 'reasoning_rejection.dart';

/// SSE（Server-Sent Events）增量解析器。
///
/// 以字节块喂入，行尾可以是 LF、CRLF 或单独的 CR（SSE 规范，对齐 Pi 1.10.0
/// `utils/sse.ts`；块末尾的 CR 与下一块开头的 LF 合成一个 CRLF），
/// 空行界定一个事件，聚合 `event:`/`data:` 行后回调。只扫描新到的字节，
/// 字节缓冲保证跨块的 UTF-8 多字节字符不会在行中间被截断解码。
class AgentSseParser {
  final void Function(String event, String data) onEvent;

  AgentSseParser({required this.onEvent});

  final BytesBuilder _bytes = BytesBuilder(copy: false);
  String? _pendingEventName;
  final List<String> _dataLines = [];

  /// 上一块以 CR 结尾，下一块开头的 LF 属于同一个 CRLF。
  var _skipLeadingLf = false;

  /// 喂入一个字节块，可能触发零或多个事件回调。
  void push(Uint8List chunk) {
    if (chunk.isEmpty) return;
    var start = _skipLeadingLf && chunk[0] == 0x0A ? 1 : 0;
    _skipLeadingLf = false;
    for (var i = start; i < chunk.length; i++) {
      final byte = chunk[i];
      if (byte != 0x0A && byte != 0x0D) continue;
      _bytes.add(Uint8List.sublistView(chunk, start, i));
      _handleLine(utf8.decode(_bytes.takeBytes(), allowMalformed: true));
      if (byte == 0x0D) {
        if (i + 1 == chunk.length) {
          _skipLeadingLf = true;
        } else if (chunk[i + 1] == 0x0A) {
          i++;
        }
      }
      start = i + 1;
    }
    if (start < chunk.length) {
      _bytes.add(Uint8List.sublistView(chunk, start));
    }
  }

  /// 流结束时调用，冲刷缓冲中的最后一行。
  void close() {
    _skipLeadingLf = false;
    final remaining = _bytes.takeBytes();
    if (remaining.isNotEmpty) {
      _handleLine(utf8.decode(remaining, allowMalformed: true));
    }
    if (_dataLines.isNotEmpty) {
      _dispatch();
    }
  }

  void _handleLine(String line) {
    if (line.isEmpty) {
      _dispatch();
      return;
    }
    if (line.startsWith(':')) {
      return;
    }
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) {
      value = value.substring(1);
    }
    switch (field) {
      case 'event':
        _pendingEventName = value;
      case 'data':
        _dataLines.add(value);
    }
  }

  void _dispatch() {
    if (_dataLines.isNotEmpty) {
      onEvent(_pendingEventName ?? '', _dataLines.join('\n'));
    }
    _pendingEventName = null;
    _dataLines.clear();
  }
}

// 自动重试只按错误文本分类，Dart 传输异常的原文（含本地化的系统错误）不在
// 分类词表里，需显式标注。
const _networkErrorLabel = 'network error';

/// 把 dio/网络异常映射为线错误事件。
AgentWireError agentWireErrorFrom(Object error, AgentChatRequest request) {
  final provider = request.provider;
  final networkLabel = _isTransientConnectionError(error)
      ? ': $_networkErrorLabel'
      : '';
  if (error is DioException) {
    if (error.type == DioExceptionType.cancel) {
      return const AgentWireError('aborted');
    }
    final status = error.response?.statusCode;
    final field = rejectedReasoningField(error);
    final responseDetail = providerErrorDetail(error.response?.data);
    final detail =
        responseDetail ??
        (field == null ? error.message : error.response?.data.toString()) ??
        error.error?.toString() ??
        '';
    return AgentWireError(
      'LLM request failed'
      '${status != null ? ': HTTP $status' : ''}'
      '$networkLabel'
      ': provider=${provider.name}'
      '${field == null ? '' : ', model=${request.model}'}'
      '${detail.trim().isNotEmpty ? ': $detail' : ''}',
      retryMessage: status == null
          ? '$detail$networkLabel'
          : [
              'HTTP $status',
              if (responseDetail != null) responseDetail,
            ].join(': '),
      rejectedReasoningField: field,
    );
  }
  if (error is ProviderResponseError) {
    return AgentWireError(
      error.describe(provider.name, request.model),
      retryMessage: error.message,
      rejectedReasoningField: error.field,
    );
  }
  final detail = error.toString();
  return AgentWireError(
    'LLM request failed$networkLabel: provider=${provider.name}: $detail',
    retryMessage: '$detail$networkLabel',
  );
}

/// 解析一条 SSE data 为 JSON 对象；非 JSON 返回 null。
Map<String, dynamic>? parseSseJson(String data) {
  final trimmed = data.trim();
  if (trimmed.isEmpty || trimmed == '[DONE]') {
    return null;
  }
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
  } catch (_) {
    // 忽略无法解析的行（例如供应商插入的注释/非 JSON 心跳）。
  }
  return null;
}

bool _isTransientConnectionError(Object error) {
  if (error is DioException) {
    if (error.response != null) return false;
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      DioExceptionType.unknown =>
        error.error != null && _isTransientConnectionError(error.error!),
      _ => false,
    };
  }
  return error is TimeoutException || isTransientNetworkFailure(error);
}

/// 流式 POST：返回 SSE 字节流。只发一次请求，重试预算由智能体外层统一管理。
Stream<Uint8List> agentStreamPost(
  Dio dio, {
  required String endpoint,
  required Object payload,
  required Map<String, dynamic> headers,
  required CancelToken cancelToken,
  Duration? receiveTimeout = const Duration(minutes: 5),
}) async* {
  late final Response<ResponseBody> response;
  try {
    response = await dio.post<ResponseBody>(
      endpoint,
      data: payload,
      options: Options(
        headers: headers,
        responseType: ResponseType.stream,
        sendTimeout: const Duration(seconds: 30),
        receiveTimeout: receiveTimeout,
      ),
      cancelToken: cancelToken,
    );
  } on DioException catch (error) {
    final response = error.response;
    final responseBody = response?.data;
    if (response != null && responseBody is ResponseBody) {
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in responseBody.stream) {
        bytes.add(chunk);
      }
      final text = utf8.decode(bytes.takeBytes(), allowMalformed: true);
      dynamic decoded = text;
      try {
        decoded = jsonDecode(text);
      } catch (_) {
        // 非 JSON 错误正文仍需原样呈现，避免 Dio 的通用状态说明掩盖根因。
      }
      response.data = decoded;
    }
    rethrow;
  }
  final body = response.data;
  if (body == null) {
    throw StateError('LLM stream response is empty: $endpoint');
  }
  yield* body.stream.cast<Uint8List>();
}

/// 宽松地把工具参数 JSON 字符串解析为 Map；失败返回空 Map。
Map<String, dynamic> parseToolArguments(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) {
    return const {};
  }
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
  } catch (_) {
    // 参数非法时按空参数处理，由工具执行层报错并让模型重试。
  }
  return const {};
}
