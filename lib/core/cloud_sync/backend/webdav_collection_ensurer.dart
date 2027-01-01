import '../outage_wait.dart';
import 'backend_http.dart';
import 'cloud_sync_backend.dart';
import 'webdav_multistatus_parser.dart';
import 'webdav_propfind.dart';
import 'webdav_status.dart';

class WebDavCollectionEnsurer {
  WebDavCollectionEnsurer({
    required this.http,
    required this.headers,
    required this.baseUri,
  });

  final BackendHttp http;
  final Map<String, String> headers;
  final Uri baseUri;
  final Map<Uri, DateTime> _recentCollections = {};
  final Map<Uri, Future<void>> _inFlightCollections = {};

  static const _cacheTtl = Duration(seconds: 30);

  Future<void> ensure(Uri collection) async {
    final segments = collection.pathSegments
        .where((value) => value.isNotEmpty)
        .toList();
    final baseCount = baseUri.pathSegments
        .where((value) => value.isNotEmpty)
        .length;
    var current = baseUri;
    for (final segment in segments.skip(baseCount)) {
      current = current.resolve('${Uri.encodeComponent(segment)}/');
      final checkedAt = _recentCollections[current];
      if (checkedAt != null &&
          DateTime.now().toUtc().difference(checkedAt) < _cacheTtl) {
        continue;
      }
      await _ensureSingleFlight(current);
    }
  }

  Future<void> _ensureSingleFlight(Uri collection) {
    final existing = _inFlightCollections[collection];
    if (existing != null) return existing;

    late final Future<void> future;
    future = _ensureOne(collection)
        .then((_) {
          _recentCollections[collection] = DateTime.now().toUtc();
        })
        .whenComplete(() {
          if (identical(_inFlightCollections[collection], future)) {
            _inFlightCollections.remove(collection);
          }
        });
    _inFlightCollections[collection] = future;
    return future;
  }

  Future<void> _ensureOne(Uri collection) async {
    // A collection that an earlier attempt created is recognized below.
    final created = await OutageWait.retry(
      (_) => http.request(
        'MKCOL',
        collection,
        headers: {...headers, 'Content-Length': '0'},
      ),
    );
    final status = created.statusCode ?? 0;
    if (const {200, 201, 204}.contains(status)) return;

    // Several widely used servers return a non-standard 400 or 409 when the
    // collection already exists; 405 is standard but can also describe a file.
    // Verify the resource instead of hiding malformed paths and file conflicts.
    if (const {400, 405, 409}.contains(status) &&
        await _isExistingCollection(collection)) {
      return;
    }
    throw _failure(status);
  }

  Future<bool> _isExistingCollection(Uri collection) async {
    try {
      final lookup = await WebDavPropfind(
        http: http,
        headers: headers,
      ).lookUp(collection, properties: const ['resourcetype']);
      if (lookup.status != 207) {
        final failure = _failure(lookup.status);
        if (failure.isOutage) throw failure;
        return false;
      }
      return lookup.value.any((resource) {
        final href = Uri.tryParse(resource.href);
        return href != null &&
            _sameResource(collection, collection.resolveUri(href)) &&
            (resource.properties?.isCollection ?? false);
      });
    } on WebDavMalformedMultistatusException {
      return false;
    }
  }

  static bool _sameResource(Uri expected, Uri actual) =>
      expected.scheme == actual.scheme &&
      expected.host == actual.host &&
      expected.port == actual.port &&
      expected.query.isEmpty &&
      actual.query.isEmpty &&
      expected.fragment.isEmpty &&
      actual.fragment.isEmpty &&
      expected.path.replaceFirst(RegExp(r'/$'), '') ==
          actual.path.replaceFirst(RegExp(r'/$'), '');

  static CloudBackendException _failure(int status) => CloudBackendException(
    webDavErrorKind(status),
    status == 400
        ? '创建 WebDAV 目录失败（HTTP 400）。请确认 WebDAV 地址指向可写目录。'
        : '创建 WebDAV 目录失败（HTTP $status）。',
    statusCode: status,
  );
}
