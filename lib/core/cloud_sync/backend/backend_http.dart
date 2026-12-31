import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../operation.dart';
import 'backend_http_metrics.dart';
import 'cloud_sync_backend.dart';

typedef BackendHttpClock = DateTime Function();
typedef BackendHttpSleeper = Future<void> Function(Duration duration);
typedef BackendHttpJitter = Duration Function(Duration delay, int attempt);
typedef BackendHttpRetryResponse = bool Function(Response<Uint8List> response);

/// Consumes a successful response while it arrives instead of buffering it.
class BackendHttpBodyReader {
  const BackendHttpBodyReader({required this.maxBytes, required this.read});

  final int maxBytes;

  /// Runs once per attempt and must start from a clean state, because a retry
  /// replays the body. Returning early aborts the rest of the download.
  final Future<void> Function(Stream<Uint8List> body) read;
}

typedef _ReceivedResponse = ({Response<Uint8List> response, int receivedBytes});

class BackendHttp {
  BackendHttp({
    Dio? dio,
    BackendHttpRequestObserver? observer,
    BackendHttpClock? clock,
    BackendHttpSleeper? sleeper,
    BackendHttpJitter? jitter,
  }) : dio = dio ?? Dio(),
       _observer = observer,
       _clock = clock ?? _systemClock,
       _sleeper = sleeper ?? Future<void>.delayed,
       _jitter = jitter ?? _fullJitter;

  final Dio dio;
  final BackendHttpRequestObserver? _observer;
  final BackendHttpClock _clock;
  final BackendHttpSleeper _sleeper;
  final BackendHttpJitter _jitter;

  static const _slowestUploadBytesPerSecond = 16 * 1024;

  var _concurrentRequests = 0;
  var _maxConcurrentRequests = 0;

  Future<Response<Uint8List>> request(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? data,
    CancelToken? cancelToken,
    int maxResponseBytes = 1024 * 1024,
    CloudBackendErrorKind tooLargeKind = CloudBackendErrorKind.invalidResponse,
    BackendHttpBodyReader? bodyReader,
    bool? retryable,
    BackendHttpRetryResponse? retryResponse,
    bool followRedirects = true,
    Duration receiveTimeout = const Duration(minutes: 2),
    BackendHttpEndpointCategory endpointCategory =
        BackendHttpEndpointCategory.unspecified,
  }) async {
    final operation = OperationToken.current;
    operation?.throwIfCancelled();
    final effectiveCancelToken = operation == null
        ? cancelToken
        : CancelToken();
    void Function()? removeOperationListener;
    if (operation != null) {
      final linked = effectiveCancelToken!;
      removeOperationListener = operation.addCancellationListener(
        () => linked.cancel(const OperationCancelledException()),
      );
      if (cancelToken != null) _forwardCancellation(cancelToken, linked);
    }

    final normalizedMethod = method.toUpperCase();
    final normalizedData = data is List<int> && data is! Uint8List
        ? Uint8List.fromList(data)
        : data;
    final mayRetry =
        retryable ??
        const {'GET', 'HEAD', 'OPTIONS', 'PROPFIND'}.contains(normalizedMethod);
    final observesRequest = _observer != null;
    final requestBytes = observesRequest ? _requestBytes(normalizedData) : null;
    if (observesRequest) {
      _concurrentRequests++;
      if (_concurrentRequests > _maxConcurrentRequests) {
        _maxConcurrentRequests = _concurrentRequests;
      }
    }
    try {
      const maxAttempts = 3;
      for (var attempt = 1; ; attempt++) {
        final startedAt = observesRequest ? _clock() : null;
        _ReceivedResponse received;
        try {
          received = await _request(
            normalizedMethod,
            uri,
            headers: headers,
            data: normalizedData,
            cancelToken: effectiveCancelToken,
            maxResponseBytes: maxResponseBytes,
            tooLargeKind: tooLargeKind,
            bodyReader: bodyReader,
            receiveTimeout: receiveTimeout,
            redirectsRemaining: followRedirects ? 5 : 0,
            returnRedirectResponse: !followRedirects,
          );
        } on CloudBackendException catch (error, stackTrace) {
          final retry =
              mayRetry &&
              attempt < maxAttempts &&
              error.kind == CloudBackendErrorKind.network;
          _record(
            method: normalizedMethod,
            endpointCategory: endpointCategory,
            attempt: attempt,
            statusCode: error.statusCode,
            requestBytes: requestBytes,
            responseBytes: null,
            retry: retry,
            startedAt: startedAt,
          );
          if (!retry) {
            Error.throwWithStackTrace(error, stackTrace);
          }
          await _waitBeforeRetry(
            _retryDelay(null, attempt),
            effectiveCancelToken,
          );
          continue;
        } on Object catch (error, stackTrace) {
          _record(
            method: normalizedMethod,
            endpointCategory: endpointCategory,
            attempt: attempt,
            statusCode: null,
            requestBytes: requestBytes,
            responseBytes: null,
            retry: false,
            startedAt: startedAt,
          );
          Error.throwWithStackTrace(error, stackTrace);
        }

        final response = received.response;
        final retry =
            mayRetry &&
            attempt < maxAttempts &&
            (_transientStatuses.contains(response.statusCode) ||
                (retryResponse?.call(response) ?? false));
        _record(
          method: normalizedMethod,
          endpointCategory: endpointCategory,
          attempt: attempt,
          statusCode: response.statusCode,
          requestBytes: requestBytes,
          responseBytes: received.receivedBytes,
          retry: retry,
          startedAt: startedAt,
        );
        if (!retry) return response;
        await _waitBeforeRetry(
          _retryDelay(response, attempt),
          effectiveCancelToken,
        );
      }
    } catch (error, stackTrace) {
      if (operation?.isCancelled ?? false) {
        Error.throwWithStackTrace(
          const OperationCancelledException(),
          stackTrace,
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    } finally {
      removeOperationListener?.call();
      if (observesRequest) _concurrentRequests--;
    }
  }

  static const _transientStatuses = {408, 425, 429, 500, 502, 503, 504};

  static void _forwardCancellation(CancelToken source, CancelToken target) {
    if (source.isCancelled) {
      target.cancel(source.cancelError);
      return;
    }
    unawaited(
      source.whenCancel.then<void>((error) {
        if (!target.isCancelled) target.cancel(error);
      }),
    );
  }

  /// Dio applies the send timeout to the whole request body, so a fixed value
  /// would reject every large object on a slow uplink.
  static Duration _sendTimeout(Object? data) {
    final bytes = switch (data) {
      final Uint8List value => value.length,
      final String value => value.length,
      _ => 0,
    };
    return Duration(seconds: 30 + bytes ~/ _slowestUploadBytesPerSecond);
  }

  Future<void> _waitBeforeRetry(
    Duration duration,
    CancelToken? cancelToken,
  ) async {
    if (cancelToken == null) {
      await _sleeper(duration);
      return;
    }
    await Future.any<void>([
      _sleeper(duration),
      cancelToken.whenCancel.then<void>((error) => throw error),
    ]);
  }

  Duration _retryDelay(Response<Uint8List>? response, int attempt) {
    const maximumDelay = Duration(seconds: 30);
    Duration bounded(Duration delay) {
      if (delay.isNegative) return Duration.zero;
      return delay > maximumDelay ? maximumDelay : delay;
    }

    final retryAfter = response?.headers.value('retry-after');
    final seconds = int.tryParse(retryAfter ?? '');
    if (seconds != null) {
      return bounded(Duration(seconds: seconds));
    }
    if (retryAfter != null) {
      final date = _parseHttpDate(retryAfter);
      if (date != null) {
        final delay = date.difference(_clock().toUtc());
        if (!delay.isNegative) return bounded(delay);
      }
    }
    final base = Duration(milliseconds: attempt == 1 ? 300 : 900);
    final jittered = _jitter(base, attempt);
    return bounded(jittered);
  }

  void _record({
    required String method,
    required BackendHttpEndpointCategory endpointCategory,
    required int attempt,
    required int? statusCode,
    required int? requestBytes,
    required int? responseBytes,
    required bool retry,
    required DateTime? startedAt,
  }) {
    final observer = _observer;
    if (observer == null || startedAt == null) return;
    final measured = _clock().difference(startedAt);
    observer(
      BackendHttpRequestMetric(
        method: method,
        endpointCategory: endpointCategory,
        attempt: attempt,
        statusCode: statusCode,
        requestBytes: requestBytes,
        responseBytes: responseBytes,
        retry: retry,
        concurrentRequests: _concurrentRequests,
        maxConcurrentRequests: _maxConcurrentRequests,
        elapsed: measured.isNegative ? Duration.zero : measured,
      ),
    );
  }

  static int? _requestBytes(Object? data) {
    if (data == null) return 0;
    if (data is Uint8List) return data.length;
    if (data is String) return utf8.encode(data).length;
    return null;
  }

  static DateTime _systemClock() => DateTime.now().toUtc();

  static final Random _jitterRandom = Random.secure();

  static Duration _fullJitter(Duration delay, int attempt) {
    final maximum = delay.inMilliseconds;
    if (maximum <= 0) return Duration.zero;
    return Duration(milliseconds: _jitterRandom.nextInt(maximum + 1));
  }

  static DateTime? _parseHttpDate(String value) {
    try {
      return HttpDate.parse(value).toUtc();
    } on FormatException {
      return DateTime.tryParse(value)?.toUtc();
    }
  }

  Future<_ReceivedResponse> _request(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? data,
    CancelToken? cancelToken,
    required int maxResponseBytes,
    required CloudBackendErrorKind tooLargeKind,
    required BackendHttpBodyReader? bodyReader,
    required Duration receiveTimeout,
    required int redirectsRemaining,
    required bool returnRedirectResponse,
  }) async {
    final attempt = CancelToken();
    if (cancelToken != null) _forwardCancellation(cancelToken, attempt);
    try {
      final streamed = await dio.request<ResponseBody>(
        uri.toString(),
        data: data,
        cancelToken: attempt,
        options: Options(
          method: method,
          headers: headers,
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (_) => true,
          sendTimeout: _sendTimeout(data),
          receiveTimeout: receiveTimeout,
        ),
      );
      final received = await _receive(
        streamed,
        maxResponseBytes: maxResponseBytes,
        tooLargeKind: tooLargeKind,
        bodyReader: bodyReader,
        abort: attempt.cancel,
      );
      final response = received.response;
      final status = response.statusCode ?? 0;
      if ({301, 302, 303, 307, 308}.contains(status)) {
        if (returnRedirectResponse) return received;
        final location = response.headers.value('location');
        if (location == null || redirectsRemaining == 0) {
          throw CloudBackendException(
            CloudBackendErrorKind.redirectRejected,
            '服务器返回了无效或过多的重定向。',
            statusCode: status,
          );
        }
        final target = uri.resolve(location);
        if (!_sameOrigin(uri, target)) {
          throw CloudBackendException(
            CloudBackendErrorKind.redirectRejected,
            '服务器尝试重定向到其他主机；请求已拦截，认证信息未发送。',
            statusCode: status,
          );
        }
        final becomesGet =
            status == 303 ||
            ((status == 301 || status == 302) && method == 'POST');
        return await _request(
          becomesGet ? 'GET' : method,
          target,
          headers: headers,
          data: becomesGet ? null : data,
          cancelToken: cancelToken,
          maxResponseBytes: maxResponseBytes,
          tooLargeKind: tooLargeKind,
          bodyReader: bodyReader,
          receiveTimeout: receiveTimeout,
          redirectsRemaining: redirectsRemaining - 1,
          returnRedirectResponse: false,
        );
      }
      return received;
    } on CloudBackendException {
      rethrow;
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      throw CloudBackendException(
        CloudBackendErrorKind.network,
        _networkMessage(error.type),
        cause: error,
      );
    }
  }

  static String _networkMessage(DioExceptionType type) => switch (type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => '网络连接超时，请检查网络或代理后重试。',
    DioExceptionType.badCertificate => '无法验证服务器证书，请检查服务地址或证书配置。',
    DioExceptionType.connectionError => '无法连接服务器，请检查网络、代理和服务地址后重试。',
    _ => '网络请求失败，请检查网络、代理和服务地址后重试。',
  };

  Future<_ReceivedResponse> _receive(
    Response<ResponseBody> response, {
    required int maxResponseBytes,
    required CloudBackendErrorKind tooLargeKind,
    required BackendHttpBodyReader? bodyReader,
    required void Function() abort,
  }) async {
    if (maxResponseBytes < 0) throw ArgumentError.value(maxResponseBytes);
    final status = response.statusCode ?? 0;
    final method = response.requestOptions.method.toUpperCase();
    final responseMustBeBodyless =
        method == 'HEAD' ||
        status == 204 ||
        status == 304 ||
        (status >= 100 && status < 200);
    if (responseMustBeBodyless) {
      await _discardBody(response);
      return (
        response: _copyResponse(response, Uint8List(0)),
        receivedBytes: 0,
      );
    }
    final reader = status >= 200 && status < 300 ? bodyReader : null;
    final maxBytes = reader?.maxBytes ?? maxResponseBytes;
    final tooLarge = CloudUnreadableResponseException(
      tooLargeKind,
      '服务器响应超过允许的大小上限。',
      statusCode: response.statusCode,
    );
    final declared = int.tryParse(
      response.headers.value('content-length') ?? '',
    );
    var receivedBytes = 0;
    var finished = false;
    Stream<Uint8List> body() async* {
      try {
        await for (final chunk
            in response.data?.stream ?? const Stream<Uint8List>.empty()) {
          receivedBytes += chunk.length;
          if (receivedBytes > maxBytes) throw tooLarge;
          yield chunk;
        }
      } on IOException catch (error) {
        // Dio wraps failures only until the headers arrive.
        throw CloudBackendException(
          CloudBackendErrorKind.network,
          _networkMessage(DioExceptionType.unknown),
          cause: error,
        );
      }
      finished = true;
    }

    try {
      if (declared != null && declared > maxBytes) {
        await _discardBody(response);
        throw tooLarge;
      }
      final builder = BytesBuilder(copy: false);
      if (reader == null) {
        await for (final chunk in body()) {
          builder.add(chunk);
        }
      } else {
        await reader.read(body());
      }
      return (
        response: _copyResponse(response, builder.takeBytes()),
        receivedBytes: receivedBytes,
      );
    } finally {
      // Dio keeps downloading after its stream loses the listener; only a
      // cancelled token closes the connection.
      if (!finished) abort();
    }
  }

  static Future<void> _discardBody(Response<ResponseBody> response) async {
    final subscription = response.data?.stream.listen((_) {});
    await subscription?.cancel();
  }

  static Response<Uint8List> _copyResponse(
    Response<ResponseBody> response,
    Uint8List bytes,
  ) {
    return Response<Uint8List>(
      data: bytes,
      headers: response.headers,
      requestOptions: response.requestOptions,
      statusCode: response.statusCode,
      statusMessage: response.statusMessage,
      redirects: response.redirects,
      extra: response.extra,
      isRedirect: response.isRedirect,
    );
  }

  static Uint8List bytesOf(Response<Uint8List> response) =>
      response.data ?? Uint8List(0);

  static String textOf(Response<Uint8List> response, {int max = 512}) {
    final text = rawTextOf(response).trim();
    final withoutHtml = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
    final normalized = withoutHtml.replaceAll(RegExp(r'\s+'), ' ').trim();
    return normalized.length <= max ? normalized : normalized.substring(0, max);
  }

  static String rawTextOf(Response<Uint8List> response) =>
      utf8.decode(bytesOf(response), allowMalformed: true);

  static bool _sameOrigin(Uri first, Uri second) =>
      first.scheme.toLowerCase() == second.scheme.toLowerCase() &&
      first.host.toLowerCase() == second.host.toLowerCase() &&
      first.port == second.port;
}
