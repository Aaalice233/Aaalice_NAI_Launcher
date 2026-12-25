import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/backend_http.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/webdav_propfind.dart';

import 'backend_test_support.dart';

void main() {
  final folder = Uri.parse('https://dav.example/sync/objects/');

  Future<(WebDavPropfindResult<List<String>>, List<RequestOptions>)> list(
    FutureOr<TestHttpResponse> Function(RequestOptions request) handler, {
    int maxNames = 1000,
  }) async {
    final adapter = RecordingAdapter(handler);
    final result =
        await WebDavPropfind(
          http: BackendHttp(
            dio: Dio()..httpClientAdapter = adapter,
            sleeper: (_) async {},
          ),
          headers: const {'Authorization': 'Basic secret'},
        ).list(
          folder,
          properties: const ['getetag'],
          start: () => <String>[],
          add: (names, resource) {
            names.add(resource.href.split('/').last);
            return names.length < maxNames;
          },
        );
    return (result, adapter.requests);
  }

  test('every linked page is read', () async {
    final (result, requests) = await list(
      (request) => switch (request.uri.queryParameters['mk']) {
        null => _page(['a', 'b'], next: '$folder?mk=2%2F%3D'),
        '2/=' => _page(['c'], next: '/sync/objects/?mk=3'),
        '3' => _page(['d']),
        final other => fail('Unexpected page $other'),
      },
    );

    expect(result.value, ['a', 'b', 'c', 'd']);
    expect(result.isComplete, isTrue);
    expect(requests.map((request) => request.method).toSet(), {'PROPFIND'});
    expect(requests.map((request) => request.headers['Depth']).toSet(), {'1'});
  });

  test('credentials never follow a link to another address', () async {
    final (_, requests) = await list(
      (request) => request.uri.query.isEmpty
          ? _page(['a'], next: 'https://mallory.example/x/?mk=2')
          : _page(['b']),
    );

    expect(requests.last.uri, folder.replace(query: 'mk=2'));
  });

  test('links other than to the next page are ignored', () async {
    final (result, requests) = await list(
      (_) => const TestHttpResponse(207, _empty, {
        'link': ['</a?mk=1>; rel="prev"', '</b>; rel="describedby"'],
      }),
    );

    expect(result.isComplete, isTrue);
    expect(requests, hasLength(1));
  });

  test('a page that fails halfway is counted once', () async {
    var attempts = 0;
    final (result, _) = await list(
      (request) => request.uri.query.isEmpty
          ? _page(['a'], next: '?mk=2')
          : ++attempts == 1
          ? const TestHttpResponse(502)
          : _page(['b']),
    );

    expect(attempts, 2);
    expect(result.value, ['a', 'b']);
  });

  test('no further page is read once enough is known', () async {
    final (result, requests) = await list(
      (_) => _page(['a', 'b'], next: '?mk=2'),
      maxNames: 2,
    );

    expect(result.value, ['a', 'b']);
    expect(result.isComplete, isFalse);
    expect(requests, hasLength(1));
  });

  for (final (problem, handler)
      in <(String, TestHttpResponse Function(RequestOptions request))>[
        ('repeats itself', (_) => _page(['a'], next: '?mk=same')),
        ('has no address', (_) => _page(['a'], next: '/sync/objects/')),
        (
          'is refused',
          (request) => request.uri.query.isEmpty
              ? _page(['a'], next: '?mk=2')
              : const TestHttpResponse(404),
        ),
      ]) {
    test('a listing whose next page $problem is not complete', () async {
      await expectLater(
        list(handler),
        throwsA(isA<CloudUnreadableResponseException>()),
      );
    });
  }
}

const _empty = '<d:multistatus xmlns:d="DAV:"></d:multistatus>';

TestHttpResponse _page(List<String> names, {String? next}) => TestHttpResponse(
  207,
  _empty.replaceFirst(
    '><',
    '>${[for (final name in names) '<d:response><d:href>/sync/objects/$name</d:href></d:response>'].join()}<',
  ),
  {
    if (next != null) 'link': ['<$next>; rel="next"'],
  },
);
