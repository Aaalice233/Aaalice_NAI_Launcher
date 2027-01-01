import 'backend_http.dart';
import 'cloud_sync_backend.dart';
import 'webdav_propfind.dart';
import 'webdav_status.dart';

class WebDavEtagReader {
  const WebDavEtagReader({required this.http, required this.headers});

  final BackendHttp http;
  final Map<String, String> headers;

  Future<String?> read(Uri uri) async {
    final head = await http.request('HEAD', uri, headers: headers);
    if (head.statusCode == 404) return null;
    _expect(head.statusCode ?? 0, const {200, 204});
    final direct = head.headers.value('etag')?.trim();
    if (direct != null && direct.isNotEmpty) return direct;

    final lookup = await WebDavPropfind(
      http: http,
      headers: headers,
    ).lookUp(uri, properties: const ['getetag']);
    if (lookup.status == 404) return null;
    _expect(lookup.status, const {207});
    // Depth 0 has exactly one resource. Using that response also supports
    // servers that canonicalize or decode the returned href differently.
    if (lookup.value.length != 1) return null;
    return lookup.value.single.properties?.etag;
  }

  static void _expect(int status, Set<int> accepted) {
    if (accepted.contains(status)) return;
    throw CloudBackendException(
      webDavErrorKind(status),
      '读取 WebDAV ETag 失败（HTTP $status）。',
      statusCode: status,
    );
  }
}
