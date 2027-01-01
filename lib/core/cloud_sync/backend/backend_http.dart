import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../operation.dart';
import '../outage_wait.dart';
import 'backend_http_metrics.dart';
import 'cloud_sync_backend.dart';
import 'connection_failure.dart';

typedef BackendHttpClock = DateTime Function();
typedef BackendHttpSleeper = Future<void> Function(Duration duration);
typedef BackendHttpJitter = Duration Function(Duration delay, int attempt);
typedef BackendHttpRetryResponse = bool Function(Response<Uint8List> response);

/// Consumes a successful response while it arrives instead of buffering it.
class BackendHttpBodyReader {
  const BackendHttpBodyReader({
    required this.maxBytes,
    required this.read,
    this.canAskForLess = false,
  });

  final int maxBytes;

  /// Runs once per attempt and must start from a clean state, because a retry
  /// replays the body. Returning early aborts the rest of the download.
  final Future<void> Function(Stream<Uint8List> body) read;

  /// Whether smaller requests can replace this one if its answer keeps breaking
  /// off. That beats waiting for a network that is there.
  final bool canAskForLess;
}

typedef _ReceivedResponse = ({Response<Uint8List> response, int receivedBytes});

/// Everything that stays the same when a request is sent again.
class _Call {
  const _Call({
    required this.method,
    required this.uri,
    required this.headers,
    required this.data,
    required this.isRead,
    required this.requestBytes,
    required this.cancelToken,
    required this.maxResponseBytes,
    required this.tooLargeKind,
    required this.bodyReader,
    required this.mayRetry,
    required this.retryResponse,
    required this.onRetry,
    required this.followRedirects,
    required this.receiveTimeout,
    required this.endpointCategory,
  });

  final String method;
  final Uri uri;
  final Map<String, String>? headers;
  final Object? data;
  final bool isRead;
  final int? requestBytes;
  final CancelToken? cancelToken;
  final int maxResponseBytes;
  final CloudBackendErrorKind tooLargeKind;
  final BackendHttpBodyReader? bodyReader;
  final bool mayRetry;
  final BackendHttpRetryResponse? retryResponse;
  final void Function()? onRetry;
  final bool followRedirects;
  final Duration receiveTimeout;
  final BackendHttpEndpointCategory endpointCategory;
}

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
       _sleeper = sleeper ?? OperationToken.sleep,
       _jitter = jitter ?? _fullJitter;

  final Dio dio;
  final BackendHttpRequestObserver? _observer;
  final BackendHttpClock _clock;
  final BackendHttpSleeper _sleeper;
  final BackendHttpJitter _jitter;

  static const _slowestUploadBytesPerSecond = 16 * 1024;
  static const _maxAttempts = 3;

  /// Limits only how long it takes to reach the server. Without it Android keeps
  /// trying for minutes when the network swallows everything.
  static const _connectTimeout = Duration(seconds: 15);

  static const _reads = {'GET', 'HEAD', 'OPTIONS', 'PROPFIND'};

  var _concurrentRequests = 0;
  var _maxConcurrentRequests = 0;

  /// Sends a request and, if [retryable], repeats it a few times right away.
  ///
  /// While the operation may wait for the network, reads sit out an outage and
  /// writes fail at the first lost connection: only their callers can find out
  /// what became of them, see [OutageWait.retry]. [onRetry] runs before each
  /// repetition, after which the server may hold a part of [data].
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
    void Function()? onRetry,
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
    final isRead = _reads.contains(normalizedMethod);
    final observesRequest = _observer != null;
    final call = _Call(
      method: normalizedMethod,
      uri: uri,
      headers: headers,
      data: normalizedData,
      isRead: isRead,
      requestBytes: observesRequest ? _requestBytes(normalizedData) : null,
      cancelToken: effectiveCancelToken,
      maxResponseBytes: maxResponseBytes,
      tooLargeKind: tooLargeKind,
      bodyReader: bodyReader,
      mayRetry: retryable ?? isRead,
      retryResponse: retryResponse,
      onRetry: onRetry,
      followRedirects: followRedirects,
      receiveTimeout: receiveTimeout,
      endpointCategory: endpointCategory,
    );
    if (observesRequest) {
      _concurrentRequests++;
      if (_concurrentRequests > _maxConcurrentRequests) {
        _maxConcurrentRequests = _concurrentRequests;
      }
    }
    try {
      return await (isRead && call.mayRetry
          ? OutageWait.retry(
              (isRepeat) => _sendWithRetries(call, isRepeat: isRepeat),
            )
          : _sendWithRetries(call, isRepeat: false));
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

  /// [isRepeat] tells that [OutageWait] repeats a read that got lost.
  Future<Response<Uint8List>> _sendWithRetries(
    _Call call, {
    required bool isRepeat,
  }) async {
    final outage = OutageWait.current;
    for (var attempt = 1; ; attempt++) {
      final startedAt = _observer == null ? null : _clock();
      final _ReceivedResponse received;
      try {
        received = await _request(
          call.method,
          call.uri,
          headers: call.headers,
          data: call.data,
          cancelToken: call.cancelToken,
          maxResponseBytes: call.maxResponseBytes,
          tooLargeKind: call.tooLargeKind,
          bodyReader: call.bodyReader,
          receiveTimeout: call.receiveTimeout,
          redirectsRemaining: call.followRedirects ? 5 : 0,
          returnRedirectResponse: !call.followRedirects,
        );
      } on CloudBackendException catch (error) {
        final isLost = error is CloudConnectionLostException;
        final isOutage = isLost && (outage?.recordLoss() ?? false);
        final retry =
            call.mayRetry &&
            attempt < _maxAttempts &&
            (call.isRead || outage == null) &&
            // OutageWait repeats these, and repeating both multiplies attempts.
            !(isOutage || (isLost && isRepeat)) &&
            error.kind == CloudBackendErrorKind.network &&
            !isRefusedCertificate(error.cause);
        _record(
          call,
          attempt: attempt,
          statusCode: error.statusCode,
          retry: retry,
          startedAt: startedAt,
        );
        if (!retry) rethrow;
        await _waitBeforeRetry(call, _retryDelay(null, attempt));
        continue;
      } on Object {
        _record(call, attempt: attempt, retry: false, startedAt: startedAt);
        rethrow;
      }

      final response = received.response;
      final isTransient = _transientStatuses.contains(response.statusCode);
      if (!isTransient) outage?.recordAnswer();
      final retry =
          call.mayRetry &&
          attempt < _maxAttempts &&
          (isTransient || (call.retryResponse?.call(response) ?? false));
      _record(
        call,
        attempt: attempt,
        statusCode: response.statusCode,
        responseBytes: received.receivedBytes,
        retry: retry,
        startedAt: startedAt,
      );
      if (!retry) return response;
      await _waitBeforeRetry(call, _retryDelay(response, attempt));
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

  Future<void> _waitBeforeRetry(_Call call, Duration duration) async {
    final cancelToken = call.cancelToken;
    if (cancelToken == null) {
      await _sleeper(duration);
    } else {
      await Future.any<void>([
        _sleeper(duration),
        cancelToken.whenCancel.then<void>((error) => throw error),
      ]);
    }
    call.onRetry?.call();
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

  void _record(
    _Call call, {
    required int attempt,
    int? statusCode,
    int? responseBytes,
    required bool retry,
    required DateTime? startedAt,
  }) {
    final observer = _observer;
    if (observer == null || startedAt == null) return;
    final measured = _clock().difference(startedAt);
    observer(
      BackendHttpRequestMetric(
        method: call.method,
        endpointCategory: call.endpointCategory,
        attempt: attempt,
        statusCode: statusCode,
        requestBytes: call.requestBytes,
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
    var isAnswering = false;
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
          connectTimeout: _connectTimeout,
          sendTimeout: _sendTimeout(data),
          receiveTimeout: receiveTimeout,
        ),
      );
      isAnswering = true;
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
      throw _connectionFailure(
        error,
        bodyReader: isAnswering ? bodyReader : null,
      );
    } on IOException catch (error) {
      // Dio wraps failures only until the headers arrive.
      throw _connectionFailure(
        error,
        bodyReader: isAnswering ? bodyReader : null,
      );
    }
  }

  /// [bodyReader] is given once it has been reading the answer.
  static CloudBackendException _connectionFailure(
    Object error, {
    required BackendHttpBodyReader? bodyReader,
  }) {
    final message = isRefusedCertificate(error)
        ? '无法验证服务器证书，请检查服务地址或证书配置。'
        : switch (error) {
            DioException(
              type: DioExceptionType.connectionTimeout ||
                  DioExceptionType.sendTimeout ||
                  DioExceptionType.receiveTimeout,
            ) =>
              '网络连接超时，请检查网络或代理后重试。',
            DioException(type: DioExceptionType.connectionError) =>
              '无法连接服务器，请检查网络、代理和服务地址后重试。',
            _ => '网络请求失败，请检查网络、代理和服务地址后重试。',
          };
    if (!isConnectionLost(error)) {
      return CloudBackendException(
        CloudBackendErrorKind.network,
        message,
        cause: error,
      );
    }
    return bodyReader?.canAskForLess ?? false
        ? CloudUnreadableResponseException(
            CloudBackendErrorKind.network,
            message,
            cause: error,
          )
        : CloudConnectionLostException(message, cause: error);
  }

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
      await for (final chunk
          in response.data?.stream ?? const Stream<Uint8List>.empty()) {
        if (receivedBytes == 0 && !_transientStatuses.contains(status)) {
          OutageWait.current?.recordFirstBytes();
        }
        receivedBytes += chunk.length;
        if (receivedBytes > maxBytes) throw tooLarge;
        yield chunk;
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
