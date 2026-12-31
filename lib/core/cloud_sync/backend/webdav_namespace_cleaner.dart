import '../bounded_transfer_scheduler.dart';
import '../operation.dart';
import 'backend_http.dart';
import 'cloud_sync_backend.dart';
import 'webdav_multistatus_parser.dart';
import 'webdav_propfind.dart';
import 'webdav_status.dart';

/// Deletes only verified files. Collections are deliberately left in place.
class WebDavNamespaceCleaner {
  const WebDavNamespaceCleaner({
    required this.http,
    required this.headers,
    required this.root,
    required this.objects,
    required this.snapshots,
    required this.maxConcurrentItems,
  });

  final BackendHttp http;
  final Map<String, String> headers;
  final Uri root;
  final Uri objects;
  final Uri snapshots;
  final int maxConcurrentItems;

  Uri get _head => root.resolve('HEAD.json');

  Future<void> clean() async {
    final first = await _inventory();
    final verified = await _inventory();
    if (!_sameInventory(first, verified)) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        'WebDAV 同步空间在删除前发生变化；并发数据已保留。',
      );
    }
    // Without HEAD an interrupted deletion leaves unused files, not a backup
    // that points at missing ones.
    final headEtag = verified.remove(_head);
    if (headEtag != null) await _delete(_head, headEtag);
    await BoundedTransferScheduler(
      maxConcurrentItems: maxConcurrentItems.clamp(
        1,
        cloudTransferPlatformLimits.maxConcurrentItems,
      ),
    ).run<MapEntry<Uri, String>, void>(
      items: [
        for (final entry in verified.entries)
          BoundedTransferItem(value: entry, bytes: 0),
      ],
      token: OperationToken.current ?? OperationToken(),
      transfer: (entry) => _delete(entry.key, entry.value),
    );
    final remaining = await _inventory();
    if (remaining.isNotEmpty) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        '删除期间出现了新的 WebDAV 对象；并发数据已保留。',
      );
    }
  }

  Future<void> _delete(Uri uri, String etag) async {
    final response = await http.request(
      'DELETE',
      uri,
      headers: {...headers, 'If-Match': etag},
      retryable: true,
    );
    final status = response.statusCode ?? 0;
    // The answer to an earlier attempt may have been lost.
    if (status == 404) return;
    if (status == 412) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        'WebDAV 对象在删除期间发生变化；其余数据已保留。',
      );
    }
    if (!{200, 202, 204}.contains(status)) {
      throw CloudBackendException(
        webDavErrorKind(status),
        '删除 WebDAV 对象失败（HTTP $status）；其余数据已保留。',
        statusCode: status,
      );
    }
  }

  Future<Map<Uri, String>> _inventory() async {
    final result = <Uri, String>{};
    for (final entry in await _scan(root)) {
      if (entry.isCollection) {
        if (entry.uri != objects && entry.uri != snapshots) {
          throw const CloudBackendException(
            CloudBackendErrorKind.conflict,
            'WebDAV 同步空间包含未知目录，已保留全部数据。',
          );
        }
        continue;
      }
      if (entry.uri != _head) {
        throw const CloudBackendException(
          CloudBackendErrorKind.conflict,
          'WebDAV 同步空间包含未知文件，已保留全部数据。',
        );
      }
      result[entry.uri] = entry.etag!;
    }
    for (final collection in [objects, snapshots]) {
      for (final entry in await _scan(collection)) {
        if (entry.isCollection) {
          throw const CloudBackendException(
            CloudBackendErrorKind.conflict,
            'WebDAV 数据目录包含未知子目录，已保留全部数据。',
          );
        }
        result[entry.uri] = entry.etag!;
      }
    }
    return result;
  }

  Future<List<_Entry>> _scan(Uri collection) async {
    final listing = await WebDavPropfind(http: http, headers: headers).list(
      collection,
      properties: const ['resourcetype', 'getetag'],
      start: () => <_Entry>[],
      add: (entries, resource) {
        final entry = _entryOf(collection, resource);
        if (entry != null) entries.add(entry);
        return true;
      },
    );
    if (listing.status == 404) return const [];
    if (listing.status != 207) {
      throw CloudBackendException(
        webDavErrorKind(listing.status),
        '读取 WebDAV 删除清单失败（HTTP ${listing.status}）。',
        statusCode: listing.status,
      );
    }
    return listing.value;
  }

  /// Null for the collection itself.
  _Entry? _entryOf(Uri collection, WebDavResource resource) {
    final href = Uri.tryParse(resource.href);
    final properties = resource.properties;
    if (resource.href.isEmpty || href == null || properties == null) {
      throw _unverifiable();
    }
    var uri = collection.resolveUri(href);
    if (_sameResourcePath(uri.path, collection.path)) return null;
    final isCollection = properties.isCollection ?? false;
    final etag = properties.etag;
    if (!_isDirectChild(collection, uri) || (!isCollection && etag == null)) {
      throw _unverifiable();
    }
    if (isCollection && !uri.path.endsWith('/')) {
      uri = uri.replace(path: '${uri.path}/');
    }
    return (uri: uri, etag: etag, isCollection: isCollection);
  }

  bool _isDirectChild(Uri collection, Uri uri) {
    if (uri.scheme != root.scheme ||
        uri.host != root.host ||
        uri.port != root.port ||
        uri.query.isNotEmpty ||
        uri.fragment.isNotEmpty) {
      return false;
    }
    final parent = collection.path.endsWith('/')
        ? collection.path
        : '${collection.path}/';
    if (!uri.path.startsWith(parent)) return false;
    var relative = uri.path.substring(parent.length);
    if (relative.endsWith('/')) {
      relative = relative.substring(0, relative.length - 1);
    }
    return relative.isNotEmpty && !relative.contains('/');
  }

  static bool _sameInventory(Map<Uri, String> a, Map<Uri, String> b) =>
      a.length == b.length &&
      a.entries.every((entry) => b[entry.key] == entry.value);

  static bool _sameResourcePath(String a, String b) =>
      a.replaceFirst(RegExp(r'/$'), '') == b.replaceFirst(RegExp(r'/$'), '');

  static CloudBackendException _unverifiable() => const CloudBackendException(
    CloudBackendErrorKind.invalidResponse,
    'WebDAV 删除清单无法安全验证，未删除任何数据。',
  );
}

typedef _Entry = ({Uri uri, String? etag, bool isCollection});
