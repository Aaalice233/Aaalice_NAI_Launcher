import 'dart:async';
import 'dart:convert';
import 'dart:math';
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
    final bytes = switch (response.body) {
      final String text => utf8.encode(text),
      final body => Uint8List.fromList(body as List<int>),
    };
    return ResponseBody(
      Stream.fromIterable(_pieces(bytes)),
      response.status,
      headers: response.headers,
    );
  }

  /// Sockets deliver a large body piece by piece.
  static Iterable<Uint8List> _pieces(Uint8List bytes) sync* {
    const size = 64 * 1024;
    for (var start = 0; start < bytes.length; start += size) {
      yield Uint8List.sublistView(
        bytes,
        start,
        min(start + size, bytes.length),
      );
    }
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

/// Loses the connection to [api] as soon as [uploadsLeft] uploads got through.
class InterruptedConnection implements HttpClientAdapter {
  InterruptedConnection(
    this.api, {
    required this.isUpload,
    required this.isDownload,
  });

  final HttpClientAdapter api;
  final bool Function(RequestOptions request) isUpload;
  final bool Function(RequestOptions request) isDownload;
  int? uploadsLeft;
  int uploads = 0;
  int downloads = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    if (uploadsLeft case final left? when left <= 0) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'connection lost',
      );
    }
    if (isUpload(options)) {
      uploads++;
      if (uploadsLeft case final left?) uploadsLeft = left - 1;
    }
    if (isDownload(options)) downloads++;
    return api.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => api.close(force: force);
}

String jsonBody(Object? value) => jsonEncode(value);
