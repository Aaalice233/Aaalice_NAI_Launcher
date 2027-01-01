import 'dart:convert';

import 'backend_http.dart';
import 'cloud_sync_backend.dart';
import 'webdav_multistatus_parser.dart';
import 'webdav_status.dart';

typedef WebDavPropfindResult<T> = ({int status, T value, bool isComplete});

/// [next] links the rest of the listing and is null on the last page.
typedef _Page<T> = ({WebDavPropfindResult<T> result, String? next});

/// Sends PROPFIND requests and reads the answer one resource at a time, so a
/// collection may hold any number of files.
class WebDavPropfind {
  const WebDavPropfind({required this.http, required this.headers});

  static const _maxSingleResourceBytes = 64 * 1024;
  static final _nextLink = RegExp(
    r'<([^>]*)>[^<]*?;\s*rel="?next\b',
    caseSensitive: false,
  );

  final BackendHttp http;
  final Map<String, String> headers;

  /// Adds [collection] and its members to a value from [start]; a retried
  /// request begins with a new one. Reading ends once [add] returns false.
  Future<WebDavPropfindResult<T>> list<T>(
    Uri collection, {
    required List<String> properties,
    required T Function() start,
    required bool Function(T value, WebDavResource resource) add,
  }) async {
    final (:result, :next) = await _fold(
      collection,
      depth: 1,
      properties: properties,
      maxBytes: maxCloudStreamedListingBytes,
      start: start,
      add: add,
    );
    var isComplete = result.isComplete;
    final visited = <String>{};
    for (var link = next; isComplete && link != null;) {
      // Following only the query keeps credentials away from other addresses.
      final query = Uri.tryParse(link)?.query ?? '';
      if (query.isEmpty ||
          !visited.add(query) ||
          visited.length >= maxCloudListingPages) {
        throw const CloudUnreadableResponseException(
          CloudBackendErrorKind.invalidResponse,
          'WebDAV 目录清单的分页无法继续。',
        );
      }
      final page = await _collect(
        collection.replace(query: query),
        depth: 1,
        properties: properties,
        maxBytes: maxCloudStreamedListingBytes,
      );
      if (page.result.status != 207) {
        throw CloudUnreadableResponseException(
          webDavErrorKind(page.result.status),
          '读取 WebDAV 目录清单的后续页失败（HTTP ${page.result.status}）。',
          statusCode: page.result.status,
        );
      }
      isComplete = page.result.value.every(
        (resource) => add(result.value, resource),
      );
      link = page.next;
    }
    return (status: result.status, value: result.value, isComplete: isComplete);
  }

  Future<WebDavPropfindResult<List<WebDavResource>>> lookUp(
    Uri uri, {
    required List<String> properties,
  }) async => (await _collect(
    uri,
    depth: 0,
    properties: properties,
    maxBytes: _maxSingleResourceBytes,
  )).result;

  Future<_Page<List<WebDavResource>>> _collect(
    Uri uri, {
    required int depth,
    required List<String> properties,
    required int maxBytes,
  }) => _fold(
    uri,
    depth: depth,
    properties: properties,
    maxBytes: maxBytes,
    start: () => <WebDavResource>[],
    add: (resources, resource) {
      resources.add(resource);
      return true;
    },
  );

  Future<_Page<T>> _fold<T>(
    Uri uri, {
    required int depth,
    required List<String> properties,
    required int maxBytes,
    required T Function() start,
    required bool Function(T value, WebDavResource resource) add,
  }) async {
    var value = start();
    var isComplete = true;
    final response = await http.request(
      'PROPFIND',
      uri,
      headers: {
        ...headers,
        'Depth': '$depth',
        'Content-Type': 'application/xml; charset=utf-8',
      },
      data: utf8.encode(
        '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop>'
        '${[for (final name in properties) '<d:$name/>'].join()}'
        '</d:prop></d:propfind>',
      ),
      bodyReader: BackendHttpBodyReader(
        maxBytes: maxBytes,
        canAskForLess: depth > 0,
        read: (body) async {
          value = start();
          isComplete = true;
          final parser = WebDavMultistatusParser(
            (resource) => add(value, resource),
          );
          await for (final chunk in body) {
            if (!parser.add(chunk)) {
              isComplete = false;
              return;
            }
          }
          parser.close();
        },
      ),
    );
    return (
      result: (
        status: response.statusCode ?? 0,
        value: value,
        isComplete: isComplete,
      ),
      // Nutstore lists at most 750 members per answer.
      next: _nextLink
          .firstMatch(response.headers['link']?.join(', ') ?? '')
          ?.group(1),
    );
  }
}
