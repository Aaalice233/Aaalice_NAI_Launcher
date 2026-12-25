import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'backend_test_support.dart';

class FakeWebDavApi {
  FakeWebDavApi({this.entityTag = _quoted}) : _isNutstore = false;

  /// Nutstore overwrites files that should only be created, sends ETags
  /// without their quotes and lists a collection in pages.
  FakeWebDavApi.nutstore()
    : _isNutstore = true,
      entityTag = _bare,
      omitPutEtag = true;

  static const _nutstorePageSize = 750;
  static String _quoted(String revision) => '"$revision"';
  static String _bare(String revision) => revision;

  /// How the revision of a file is sent, or null for a server without ETags.
  final String? Function(String revision) entityTag;
  final bool _isNutstore;
  final Map<String, Uint8List> _files = {};
  final Map<String, String> _revisions = {};
  final Set<String> _collections = {'/sync/'};

  /// Paths by collection, kept while the pages of a listing are read.
  final Map<String, List<String>> _members = {};
  var _revision = 0;
  bool omitPutEtag = false;
  bool loseNextDeleteResponse = false;

  Iterable<String> get paths => _files.keys;

  void putFile(String path, List<int> bytes) {
    final parent = _parentCollection(path);
    for (
      var end = parent.indexOf('/', 1);
      end >= 0;
      end = parent.indexOf('/', end + 1)
    ) {
      _collections.add(parent.substring(0, end + 1));
    }
    _write(path, bytes);
  }

  void removeFile(String path) {
    _files.remove(path);
    _revisions.remove(path);
    _members.clear();
  }

  void _write(String path, List<int> bytes) {
    _files[path] = Uint8List.fromList(bytes);
    _revisions[path] = 'stateful-${++_revision}';
    _members.clear();
  }

  String? _etagOf(String path) => switch (_revisions[path]) {
    final revision? => entityTag(revision),
    null => null,
  };

  Map<String, List<String>> _etagHeader(String path) => {
    if (_etagOf(path) case final etag?) 'etag': [etag],
  };

  TestHttpResponse handle(RequestOptions request) {
    final path = request.uri.path;
    switch (request.method) {
      case 'MKCOL':
        if (_collections.contains(path)) return const TestHttpResponse(405);
        final parent = _parentCollection(path);
        if (!_collections.contains(parent)) return const TestHttpResponse(409);
        _collections.add(_collectionPath(path));
        _members.clear();
        return const TestHttpResponse(201);
      case 'GET':
        final bytes = _files[path];
        if (bytes == null) return const TestHttpResponse(404);
        return TestHttpResponse(200, bytes, _etagHeader(path));
      case 'HEAD':
        if (!_files.containsKey(path)) return const TestHttpResponse(404);
        return TestHttpResponse(200, '', _etagHeader(path));
      case 'PUT':
        if (!_collections.contains(_parentCollection(path))) {
          return const TestHttpResponse(409);
        }
        final existing = _files[path];
        if (!_isNutstore &&
            request.headers['If-None-Match'] == '*' &&
            existing != null) {
          return const TestHttpResponse(412);
        }
        final expected = request.headers['If-Match']?.toString();
        if (expected != null && expected != _etagOf(path)) {
          return const TestHttpResponse(412);
        }
        _write(path, request.data as List<int>);
        return TestHttpResponse(existing == null ? 201 : 204, '', {
          if (!omitPutEtag) ..._etagHeader(path),
        });
      case 'DELETE':
        final expected = request.headers['If-Match']?.toString();
        if (!_files.containsKey(path)) return const TestHttpResponse(404);
        if (expected != null && expected != _etagOf(path)) {
          return const TestHttpResponse(412);
        }
        removeFile(path);
        if (loseNextDeleteResponse) {
          loseNextDeleteResponse = false;
          return const TestHttpResponse(502);
        }
        return const TestHttpResponse(204);
      case 'PROPFIND':
        return _propfind(request.uri, request.headers['Depth']?.toString());
      default:
        return TestHttpResponse(
          500,
          'unexpected ${request.method} ${request.uri}',
        );
    }
  }

  TestHttpResponse _propfind(Uri uri, String? depth) {
    final path = uri.path;
    final collection = _collectionPath(path);
    final isCollection = _collections.contains(collection);
    if (!isCollection && !_files.containsKey(path)) {
      return const TestHttpResponse(404);
    }
    final listed = [
      isCollection ? collection : path,
      if (depth == '1' && isCollection) ..._membersOf(collection),
    ];
    final start = int.parse(uri.queryParameters['start'] ?? '0');
    final end = _isNutstore ? start + _nutstorePageSize : listed.length;
    return TestHttpResponse(
      207,
      '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:">'
      '${listed.skip(start).take(end - start).map(_entry).join()}'
      '</d:multistatus>',
      {
        'date': ['Thu, 12 Mar 2026 12:00:00 GMT'],
        if (end < listed.length)
          'link': ['<https://dav.example$path?start=$end>; rel="next"'],
      },
    );
  }

  List<String> _membersOf(String collection) => _members[collection] ??= [
    for (final path in _collections.followedBy(_files.keys))
      if (path != collection && _parentCollection(path) == collection) path,
  ];

  String _entry(String path) {
    final etag = _etagOf(path);
    return '<d:response><d:href>$path</d:href><d:propstat>'
        '<d:status>HTTP/1.1 200 OK</d:status><d:prop>'
        '${etag == null ? '' : '<d:getetag>$etag</d:getetag>'}'
        '<d:getlastmodified>Tue, 10 Mar 2026 12:00:00 GMT</d:getlastmodified>'
        '<d:getcontentlength>${_files[path]?.length ?? 0}</d:getcontentlength>'
        '<d:resourcetype>${path.endsWith('/') ? '<d:collection/>' : ''}'
        '</d:resourcetype>'
        '</d:prop></d:propstat></d:response>';
  }

  static String _collectionPath(String path) =>
      path.endsWith('/') ? path : '$path/';

  static String _parentCollection(String path) {
    final normalized = path.endsWith('/')
        ? path.substring(0, path.length - 1)
        : path;
    final slash = normalized.lastIndexOf('/');
    return normalized.substring(0, slash + 1);
  }
}
