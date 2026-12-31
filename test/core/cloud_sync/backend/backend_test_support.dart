import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

class TestHttpResponse {
  const TestHttpResponse(
    this.status, [
    this.body = '',
    this.headers = const {},
  ]);

  final int status;
  final Object body;
  final Map<String, List<String>> headers;
}

class RecordingAdapter implements HttpClientAdapter {
  RecordingAdapter(this.handler);

  final FutureOr<TestHttpResponse> Function(RequestOptions request) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final response = await handler(options);
    return response.body is List<int>
        ? ResponseBody.fromBytes(
            response.body as List<int>,
            response.status,
            headers: response.headers,
          )
        : ResponseBody.fromString(
            response.body as String,
            response.status,
            headers: response.headers,
          );
  }

  @override
  void close({bool force = false}) {}
}

/// Answers the requests chosen by [isUpload] with [rejection] and leaves the
/// others to [api].
class UploadRejectingAdapter implements HttpClientAdapter {
  UploadRejectingAdapter(this.api, this.rejection, {required this.isUpload});

  final HttpClientAdapter api;
  final TestHttpResponse rejection;
  final bool Function(RequestOptions request) isUpload;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => isUpload(options)
      ? RecordingAdapter(
          (_) => rejection,
        ).fetch(options, requestStream, cancelFuture)
      : api.fetch(options, requestStream, cancelFuture);

  @override
  void close({bool force = false}) => api.close(force: force);
}

String jsonBody(Object? value) => jsonEncode(value);
