import 'package:crypto/crypto.dart';

import '../operation.dart';
import '../telemetry.dart';
import '../telemetry_log.dart';
import 'backend_http.dart';
import 'cloud_object_inventory_verifier.dart';
import 'cloud_object_locator.dart';
import 'cloud_object_naming.dart';
import 'cloud_sync_backend.dart';
import 'webdav_entity_tag.dart';
import 'webdav_multistatus_parser.dart';
import 'webdav_propfind.dart';
import 'webdav_status.dart';

/// Reads one strict, operation-scoped inventory of immutable WebDAV objects.
class WebDavOperationInventory {
  const WebDavOperationInventory({
    required this.http,
    required this.headers,
    required this.objects,
    required this.verifiedObjectProofs,
    required this.proofFor,
    this.entityTagOf = strongEntityTag,
  });

  final BackendHttp http;
  final Map<String, String> headers;
  final Uri objects;
  final Map<String, String> verifiedObjectProofs;
  final String Function(String objectId, String etag) proofFor;

  /// Reads a listed ETag. Null unless it pins the content of the file.
  final String? Function(String? value) entityTagOf;

  static const _properties = ['resourcetype', 'getetag', 'getcontentlength'];

  Future<CloudObjectInventoryResult> findExisting(
    Map<String, int> expectedObjects, {
    required Map<String, String> trustedRevisions,
    required int maxConcurrentItems,
    OperationToken? token,
    CloudObjectInventoryProgressCallback? onProgress,
  }) async {
    if (expectedObjects.isEmpty) return CloudObjectInventoryResult.empty();
    final located = await _locate(
      expectedObjects,
      maxConcurrentItems: maxConcurrentItems,
      token: token,
      onProgress: onProgress,
    );
    final candidates = [
      for (final MapEntry(key: objectId, value: object) in located.entries)
        CloudObjectInventoryCandidate(
          objectId: objectId,
          size: expectedObjects[objectId]!,
          revision: object.etag,
          verificationRevision: proofFor(objectId, object.etag),
        ),
    ];

    return verifyCloudObjectInventory(
      candidates: candidates,
      isTrusted: (candidate) => _proofsOf(
        candidate.objectId,
        trustedRevisions,
      ).contains(candidate.verificationRevision),
      onVerified: (candidate) => verifiedObjectProofs[candidate.objectId] =
          candidate.verificationRevision,
      maxConcurrentItems: maxConcurrentItems,
      token: token,
      onProgress: onProgress,
      verify: (candidate) async {
        final content = await http.request(
          'GET',
          located[candidate.objectId]!.uri,
          headers: {...headers, 'If-Match': candidate.revision},
          maxResponseBytes: maxCloudObjectResponseBytes,
        );
        if (content.statusCode == 412) {
          throw const CloudBackendException(
            CloudBackendErrorKind.conflict,
            'WebDAV 对象清单在校验期间发生变化。',
          );
        }
        if (content.statusCode != 200) {
          throw _invalid('读取 WebDAV 不可变对象失败（HTTP ${content.statusCode ?? 0}）。');
        }
        CloudSyncTelemetry.recordHashPass();
        return sha256.convert(BackendHttp.bytesOf(content)).toString() ==
            candidate.objectId;
      },
    );
  }

  /// Finds objects that still have the ETag under which their bytes were last
  /// checked, for servers that may ignore conditions. It downloads nothing, and
  /// on a server that never lists files every object is simply checked again.
  Future<CloudObjectInventoryResult> findUnchanged(
    Map<String, int> expectedObjects, {
    required Map<String, String> trustedRevisions,
    required int maxConcurrentItems,
    OperationToken? token,
    CloudObjectInventoryProgressCallback? onProgress,
  }) async {
    final checked = Map.of(expectedObjects)
      ..removeWhere(
        (objectId, _) => !_proofsOf(
          objectId,
          trustedRevisions,
        ).any((proof) => proof.startsWith(proofFor(objectId, ''))),
      );
    if (checked.isEmpty) return CloudObjectInventoryResult.empty();
    final Map<String, _RemoteObject> located;
    try {
      located = await _locate(
        checked,
        maxConcurrentItems: maxConcurrentItems,
        token: token,
        onProgress: onProgress,
      );
    } on CloudBackendException catch (error) {
      // Checking again downloads the whole backup, which an outage does not
      // call for. Some servers refuse nothing but listings, though.
      if (error.isOutage && error.kind != CloudBackendErrorKind.authorization) {
        rethrow;
      }
      logCloudSyncMetrics(
        'Unable to look for unchanged WebDAV objects: '
        'kind=${error.kind.name}, status=${error.statusCode ?? 'none'}',
      );
      return CloudObjectInventoryResult.empty();
    }
    final unchanged = {
      for (final MapEntry(key: objectId, value: object) in located.entries)
        if (proofFor(objectId, object.etag) case final proof
            when _proofsOf(objectId, trustedRevisions).contains(proof))
          objectId: proof,
    };
    verifiedObjectProofs.addAll(unchanged);
    return CloudObjectInventoryResult(
      existingObjectIds: unchanged.keys.toSet(),
      verifiedRevisions: unchanged,
    );
  }

  Set<String> _proofsOf(
    String objectId,
    Map<String, String> trustedRevisions,
  ) => {?trustedRevisions[objectId], ?verifiedObjectProofs[objectId]};

  Future<Map<String, _RemoteObject>> _locate(
    Map<String, int> expectedObjects, {
    required int maxConcurrentItems,
    required OperationToken? token,
    required CloudObjectInventoryProgressCallback? onProgress,
  }) => locateCloudObjects<_RemoteObject>(
    expectedIds: expectedObjects.keys,
    maxConcurrentItems: maxConcurrentItems,
    token: token,
    onProgress: onProgress,
    readListing: (maxFiles) => _readListing(expectedObjects, maxFiles),
    lookUp: (objectId) => _lookUp(objectId, expectedObjects[objectId]!),
  );

  Future<CloudObjectListing<_RemoteObject>> _readListing(
    Map<String, int> expectedObjects,
    int maxFiles,
  ) async {
    final listing = await _propfind.list(
      objects,
      properties: _properties,
      start: () => (seen: <String>{}, found: <String, _RemoteObject>{}),
      add: (inventory, resource) {
        final uri = _resolveSafeHref(resource.href);
        if (_sameResource(uri, objects)) return true;
        final name = _objectIdOf(uri);
        if (name == null) return true;
        if (!inventory.seen.add(name)) {
          throw _invalid('WebDAV 对象清单包含重复对象。');
        }
        if (expectedObjects[name] case final expectedLength?) {
          final object = _remoteObject(uri, resource, expectedLength);
          if (object != null) inventory.found[name] = object;
        }
        return inventory.seen.length < maxFiles;
      },
    );
    if (listing.status == 404) {
      return const CloudObjectListing({}, isComplete: true);
    }
    if (listing.status != 207) throw _failure(listing.status);
    return CloudObjectListing(
      listing.value.found,
      isComplete: listing.isComplete,
    );
  }

  Future<_RemoteObject?> _lookUp(String objectId, int expectedLength) async {
    final lookup = await _propfind.lookUp(
      objects.resolve(Uri.encodeComponent(objectId)),
      properties: _properties,
    );
    if (lookup.status == 404) return null;
    if (lookup.status != 207) throw _failure(lookup.status);
    if (lookup.value.length != 1) {
      throw _invalid('WebDAV 没有返回所查询对象的属性。');
    }
    final resource = lookup.value.single;
    final uri = _resolveSafeHref(resource.href);
    if (_objectIdOf(uri) != objectId) {
      throw _invalid('WebDAV 返回了其他对象的属性。');
    }
    return _remoteObject(uri, resource, expectedLength);
  }

  /// Null when the file cannot stand in for an upload: it is a directory, only
  /// a part of what an interrupted upload sent, or lacks an ETag that pins its
  /// content.
  _RemoteObject? _remoteObject(
    Uri uri,
    WebDavResource resource,
    int expectedLength,
  ) {
    final properties = resource.properties;
    if (properties == null) return null;
    final isCollection = properties.isCollection;
    if (isCollection == null) {
      throw _invalid('WebDAV 对象清单缺少 resourcetype。');
    }
    if (isCollection) return null;
    final length = properties.contentLength;
    if (length == null || length < 0) {
      throw _invalid('WebDAV 对象清单包含非法 getcontentlength。');
    }
    if (length != expectedLength) return null;
    final etag = entityTagOf(properties.etag);
    return etag == null ? null : (uri: uri, etag: etag);
  }

  WebDavPropfind get _propfind => WebDavPropfind(http: http, headers: headers);

  Uri _resolveSafeHref(String href) {
    final parsed = href.isEmpty ? null : Uri.tryParse(href);
    if (parsed == null) throw _invalid('WebDAV 对象清单包含空或非法 href。');
    final resolved = objects.resolveUri(parsed);
    if (resolved.scheme != objects.scheme ||
        resolved.host != objects.host ||
        resolved.port != objects.port ||
        resolved.userInfo.isNotEmpty ||
        resolved.query.isNotEmpty ||
        resolved.fragment.isNotEmpty) {
      throw _invalid('WebDAV 对象清单包含越界 href。');
    }
    return resolved;
  }

  /// Null for anything else in the folder, like the conflict copy of a sync
  /// client.
  String? _objectIdOf(Uri uri) {
    final isChild =
        uri.path.startsWith(objects.path) &&
        uri.path.lastIndexOf('/', uri.path.length - 2) ==
            objects.path.length - 1;
    if (!isChild) throw _invalid('WebDAV 对象清单包含越界 href。');
    // Uri.parse has already decoded every character that an id may contain.
    final name = uri.path.substring(objects.path.length);
    return CloudObjectNaming.isValidId(name) ? name : null;
  }

  static bool _sameResource(Uri first, Uri second) =>
      first.scheme == second.scheme &&
      first.host == second.host &&
      first.port == second.port &&
      first.path.replaceFirst(RegExp(r'/$'), '') ==
          second.path.replaceFirst(RegExp(r'/$'), '');

  static CloudBackendException _failure(int status) => CloudBackendException(
    webDavErrorKind(status),
    '读取 WebDAV 对象清单失败（HTTP $status）。',
    statusCode: status,
  );

  static CloudBackendException _invalid(String message) =>
      CloudBackendException(CloudBackendErrorKind.invalidResponse, message);
}

typedef _RemoteObject = ({Uri uri, String etag});
