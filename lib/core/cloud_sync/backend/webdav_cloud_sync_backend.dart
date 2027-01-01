import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../operation.dart';
import '../outage_wait.dart';
import '../telemetry.dart';
import 'backend_http.dart';
import 'cloud_namespace.dart';
import 'cloud_object_naming.dart';
import 'cloud_sync_backend.dart';
import 'webdav_backend_config.dart';
import 'webdav_capability_probe.dart';
import 'webdav_collection_ensurer.dart';
import 'webdav_entity_tag.dart';
import 'webdav_etag_reader.dart';
import 'webdav_namespace_cleaner.dart';
import 'webdav_operation_inventory.dart';
import 'webdav_propfind.dart';
import 'webdav_status.dart';

class WebDavCloudSyncBackend
    implements
        CloudSyncBackend,
        ReadOnlyCloudSyncBackendValidation,
        ConcurrentCloudObjectUploadBackend,
        CloudObjectInventoryBackend {
  factory WebDavCloudSyncBackend.fromConfig({
    required WebDavBackendConfig config,
    required String username,
    required String password,
    Dio? dio,
    BackendHttpSleeper? sleeper,
  }) => WebDavCloudSyncBackend(
    baseUri: config.baseUri,
    username: username,
    password: password,
    dio: dio,
    namespace: config.namespace,
    allowInsecureHttp: config.allowInsecureHttp,
    sleeper: sleeper,
  );

  WebDavCloudSyncBackend({
    required Uri baseUri,
    required String username,
    required String password,
    Dio? dio,
    this.namespace = defaultCloudSyncV3Namespace,
    bool allowInsecureHttp = false,
    BackendHttpSleeper? sleeper,
  }) : _baseUri = _directoryUri(
         WebDavBackendConfig(
           baseUri: baseUri,
           namespace: namespace,
           allowInsecureHttp: allowInsecureHttp,
         ).baseUri,
       ),
       _authorization =
           'Basic ${base64Encode(utf8.encode('$username:$password'))}',
       _http = BackendHttp(dio: _withTelemetry(dio), sleeper: sleeper) {
    _collections = WebDavCollectionEnsurer(
      http: _http,
      headers: _headers,
      baseUri: _baseUri,
    );
  }

  static const _maxPutAttempts = 3;

  final Uri _baseUri;
  final String _authorization;
  final BackendHttp _http;
  late final WebDavCollectionEnsurer _collections;
  final String namespace;
  CloudBackendMode? _verifiedMode;
  late final String _verificationScope = sha256
      .convert(utf8.encode('$_baseUri\n$_authorization\n$namespace'))
      .toString();
  final Map<String, String> _verifiedObjectProofs = {};

  /// Whether conditions may be ignored, so that every write is read back.
  bool get _isManual => _verifiedMode == CloudBackendMode.manualBackupOnly;

  @override
  int get maxConcurrentObjectUploads => _isManual ? 1 : 4;
  Map<String, String> get _headers => {
    'Authorization': _authorization,
    'Accept-Encoding': 'identity',
  };

  Uri get _root => _baseUri.resolve('$namespace/');
  Uri get _objects => _root.resolve('objects/');
  Uri get _snapshots => _root.resolve('snapshots/');
  Uri get _head => _root.resolve('HEAD.json');

  @override
  Future<CloudBackendCapability> testCapability() async {
    final capability = await WebDavCapabilityProbe(
      http: _http,
      headers: _headers,
      baseUri: _baseUri,
      root: _root,
      objects: _objects,
      snapshots: _snapshots,
    ).run();
    _verifiedMode = capability.mode;
    return capability;
  }

  @override
  Future<void> validateConnectionReadOnly() async {
    final response = await _http.request(
      'PROPFIND',
      _baseUri,
      headers: {
        ..._headers,
        'Depth': '0',
        'Content-Type': 'application/xml; charset=utf-8',
      },
      data: utf8.encode(
        '<?xml version="1.0"?><d:propfind xmlns:d="DAV:">'
        '<d:prop><d:resourcetype/></d:prop></d:propfind>',
      ),
      maxResponseBytes: maxCloudListingResponseBytes,
    );
    _expect(response, const {207}, action: '验证 WebDAV 连接');
    // Read-only validation cannot prove CAS semantics. Keep all later writes
    // on the conservative manual-backup path until an explicit probe runs.
    _verifiedMode = CloudBackendMode.manualBackupOnly;
  }

  @override
  Future<CloudHeadRead?> readHead() async {
    final value = await _get(_head, maxBytes: maxCloudHeadResponseBytes);
    return value == null
        ? null
        : CloudHeadRead(bytes: value.bytes, revision: value.revision);
  }

  @override
  Future<CloudObjectRead?> readObject(String objectId) async {
    final read = await _get(
      _objectUri(objectId),
      maxBytes: maxCloudObjectResponseBytes,
    );
    if (read != null && CloudObjectNaming.isContentAddressedId(objectId)) {
      if (_sha256(read.bytes) != objectId) {
        throw const CloudBackendException(
          CloudBackendErrorKind.conflict,
          'WebDAV 不可变对象内容与对象标识不一致。',
        );
      }
      _rememberProof(objectId, read.entityTag);
    }
    return read;
  }

  @override
  Map<String, String> verifiedObjectProofs(Iterable<String> objectIds) => {
    for (final objectId in objectIds)
      objectId: ?_verifiedObjectProofs[objectId],
  };

  String _proofFor(String objectId, String etag) =>
      'webdav:$_verificationScope:${_objectUri(objectId)}:$etag';

  void _rememberProof(String? objectId, String? entityTag) {
    if (objectId == null || entityTag == null) return;
    _verifiedObjectProofs[objectId] = _proofFor(objectId, entityTag);
  }

  @override
  Future<CloudObjectRead?> readSnapshotManifest(String snapshotId) =>
      _get(_snapshotUri(snapshotId), maxBytes: maxCloudManifestResponseBytes);

  @override
  Future<CloudObjectInventoryResult> findExistingObjects(
    Map<String, int> expectedObjects, {
    Map<String, String> trustedRevisions = const {},
    OperationToken? token,
    CloudObjectInventoryProgressCallback? onProgress,
  }) async {
    for (final entry in expectedObjects.entries) {
      CloudObjectNaming.validateId(entry.key);
      if (entry.value < 0 || entry.value > maxCloudObjectResponseBytes) {
        throw const CloudBackendException(
          CloudBackendErrorKind.invalidResponse,
          '对象清单包含非法大小。',
        );
      }
    }
    if (expectedObjects.isEmpty) return CloudObjectInventoryResult.empty();
    final inventory = WebDavOperationInventory(
      http: _http,
      headers: _headers,
      objects: _objects,
      verifiedObjectProofs: _verifiedObjectProofs,
      proofFor: _proofFor,
      entityTagOf: _isManual ? comparableEntityTag : strongEntityTag,
    );
    if (_isManual) {
      // These servers cannot prove immutable-create CAS, so a listing entry is
      // no proof by itself. Whatever was not checked before stays on the
      // conservative GET -> PUT -> GET path.
      return inventory.findUnchanged(
        expectedObjects,
        trustedRevisions: trustedRevisions,
        token: token,
        onProgress: onProgress,
        maxConcurrentItems: maxConcurrentObjectUploads,
      );
    }
    await _ensureCollection(_objects);
    return inventory.findExisting(
      expectedObjects,
      trustedRevisions: trustedRevisions,
      token: token,
      onProgress: onProgress,
      maxConcurrentItems: maxConcurrentObjectUploads,
    );
  }

  @override
  Future<CloudCommitResult> putObject(
    String objectId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    _checkUploadSize(bytes, maxCloudObjectResponseBytes);
    if (!payloadVerified) _checkDeclaredHash(bytes, sha256);
    await _ensureCollection(_objects);
    return _putImmutable(
      _objectUri(objectId),
      bytes,
      sha256: sha256,
      maxBytes: maxCloudObjectResponseBytes,
      proofObjectId: objectId,
    );
  }

  @override
  Future<CloudCommitResult> putSnapshotManifest(
    String snapshotId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    _checkUploadSize(bytes, maxCloudManifestResponseBytes);
    if (!payloadVerified) _checkDeclaredHash(bytes, sha256);
    await _ensureCollection(_snapshots);
    return _putImmutable(
      _snapshotUri(snapshotId),
      bytes,
      sha256: sha256,
      maxBytes: maxCloudManifestResponseBytes,
    );
  }

  /// An object is named after its content. Anything else under that name is what
  /// an interrupted upload left behind and gets replaced. Nobody else uses the
  /// name of a snapshot, so the same holds for a manifest that is sent again.
  Future<CloudCommitResult> _putImmutable(
    Uri uri,
    Uint8List bytes, {
    required String sha256,
    required int maxBytes,
    String? proofObjectId,
  }) => OutageWait.retry(
    (isRepeat) => (_isManual ? _putAndReadBack : _putConditionally)(
      uri,
      bytes,
      sha256: sha256,
      maxBytes: maxBytes,
      proofObjectId: proofObjectId,
      isRepeat: isRepeat,
    ),
  );

  Future<CloudCommitResult> _putAndReadBack(
    Uri uri,
    Uint8List bytes, {
    required String sha256,
    required int maxBytes,
    required String? proofObjectId,
    required bool isRepeat,
  }) async {
    final existing = await _get(uri, maxBytes: maxBytes);
    if (existing != null) {
      final adopted = _adopt(existing, sha256, proofObjectId);
      if (adopted != null) return adopted;
      if (proofObjectId != sha256 && !isRepeat) {
        throw const CloudBackendException(
          CloudBackendErrorKind.conflict,
          '手动备份目标已存在同名但内容不同的数据。',
        );
      }
    }
    final response = await _http.request(
      'PUT',
      uri,
      headers: _headers,
      data: bytes,
      // Replaying the same PUT after a transient failure cannot change valid
      // content. The post-write GET remains the final integrity check.
      retryable: true,
    );
    _expect(response, const {200, 201, 204}, action: '上传手动备份对象');
    final stored = await _get(uri, maxBytes: maxBytes);
    final written = stored == null
        ? null
        : _adopt(stored, sha256, proofObjectId);
    if (written == null) {
      throw const CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        '手动备份对象写入后无法验证。',
      );
    }
    return written;
  }

  Future<CloudCommitResult> _putConditionally(
    Uri uri,
    Uint8List bytes, {
    required String sha256,
    required int maxBytes,
    required String? proofObjectId,
    required bool isRepeat,
  }) async {
    var mayReplace = proofObjectId == sha256 || isRepeat;
    var existing = isRepeat ? await _get(uri, maxBytes: maxBytes) : null;
    for (var attempt = 0; ; attempt++) {
      if (existing != null) {
        final adopted = _adopt(existing, sha256, proofObjectId);
        if (adopted != null) return adopted;
      }
      if (attempt == _maxPutAttempts || (existing != null && !mayReplace)) {
        throw const CloudBackendException(
          CloudBackendErrorKind.conflict,
          '远端已存在同名但内容不同的不可变数据。',
          statusCode: 412,
        );
      }
      final response = await _http.request(
        'PUT',
        uri,
        headers: {
          ..._headers,
          if (existing == null)
            'If-None-Match': '*'
          else
            'If-Match': existing.revision,
        },
        data: bytes,
        retryable: true,
        onRetry: () => mayReplace = true,
      );
      if (response.statusCode != 412) {
        return _finishPut(uri, response, proofObjectId);
      }
      existing = await _get(uri, maxBytes: maxBytes);
    }
  }

  Future<CloudCommitResult> _finishPut(
    Uri uri,
    Response<Uint8List> response,
    String? proofObjectId,
  ) async {
    _expect(response, const {200, 201, 204}, action: '上传对象');
    // Only the PUT response pins our bytes; a later PROPFIND ETag cannot.
    final writtenEtag = strongEntityTag(response.headers.value('etag'));
    _rememberProof(proofObjectId, writtenEtag);
    final revision = writtenEtag ?? strongEntityTag(await _readEtag(uri));
    if (revision == null) {
      throw const CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        '对象已上传，但服务器未提供强 ETag，无法验证提交。',
      );
    }
    return CloudCommitResult(revision: revision);
  }

  /// Null unless [stored] is exactly what was to be uploaded.
  CloudCommitResult? _adopt(
    _StoredFile stored,
    String sha256,
    String? proofObjectId,
  ) {
    if (_sha256(stored.bytes) != sha256) return null;
    _rememberProof(proofObjectId, stored.entityTag);
    return CloudCommitResult(revision: stored.revision);
  }

  @override
  Future<CloudCommitResult> commitHead(
    Uint8List bytes, {
    required String? expectedRevision,
  }) async {
    return _commitMutable(
      _head,
      bytes,
      expectedRevision: expectedRevision,
      label: 'HEAD',
      maxBytes: maxCloudHeadResponseBytes,
    );
  }

  Future<CloudCommitResult> _commitMutable(
    Uri uri,
    Uint8List bytes, {
    required String? expectedRevision,
    required String label,
    required int maxBytes,
  }) async {
    _checkUploadSize(bytes, maxBytes);
    await _ensureCollection(_root);
    if (_isManual) {
      final response = await _http.request(
        'PUT',
        uri,
        headers: _headers,
        data: bytes,
      );
      _expect(response, const {200, 201, 204}, action: '提交手动备份 $label');
      final stored = await _get(uri, maxBytes: maxBytes);
      if (stored == null || !_sameBytes(stored.bytes, bytes)) {
        throw CloudBackendException(
          CloudBackendErrorKind.invalidResponse,
          '手动备份 $label 写入后无法验证。',
        );
      }
      return CloudCommitResult(revision: stored.revision);
    }
    final response = await _http.request(
      'PUT',
      uri,
      headers: {
        ..._headers,
        expectedRevision == null ? 'If-None-Match' : 'If-Match':
            expectedRevision ?? '*',
      },
      data: bytes,
    );
    if (response.statusCode == 412) {
      throw CloudBackendException(
        CloudBackendErrorKind.conflict,
        '远端 $label 已被其他设备更新，请重新读取后重试。',
        statusCode: 412,
      );
    }
    _expect(response, const {200, 201, 204}, action: '提交 $label');
    final revision =
        strongEntityTag(response.headers.value('etag')) ??
        strongEntityTag(await _readEtag(uri));
    if (revision == null) {
      throw CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        '$label 已写入，但服务器未提供强 ETag。',
      );
    }
    return CloudCommitResult(revision: revision);
  }

  @override
  Future<List<String>> listSnapshotIds({int limit = 20}) async {
    if (limit <= 0) return const [];
    final listing = await WebDavPropfind(http: _http, headers: _headers).list(
      _snapshots,
      properties: const ['resourcetype'],
      start: () => <String>[],
      add: (ids, resource) {
        final path = Uri.tryParse(resource.href)?.path;
        final properties = resource.properties;
        if (path == null || properties == null) return true;
        if (properties.isCollection ?? false) return true;
        final snapshotId = CloudObjectNaming.snapshotIdFromManifestName(
          path.split('/').last,
        );
        if (snapshotId != null) ids.add(snapshotId);
        return true;
      },
    );
    if (listing.status == 404) return const [];
    _expectStatus(listing.status, const {207}, action: '读取快照历史');
    final ids = listing.value..sort((a, b) => b.compareTo(a));
    return ids.take(limit).toList(growable: false);
  }

  @override
  Future<void> deleteNamespace() async {
    await WebDavNamespaceCleaner(
      http: _http,
      headers: _headers,
      root: _root,
      objects: _objects,
      snapshots: _snapshots,
      maxConcurrentItems: maxConcurrentObjectUploads,
    ).clean();
    _verifiedObjectProofs.clear();
  }

  Future<_StoredFile?> _get(Uri uri, {required int maxBytes}) async {
    final response = await _http.request(
      'GET',
      uri,
      headers: _headers,
      maxResponseBytes: maxBytes,
    );
    // Some WebDAV services return 409 instead of 404 when the requested
    // resource's parent collection has not been created yet. A conditional
    // conflict is impossible here because this is an unconditional GET.
    if (response.statusCode == 404 || response.statusCode == 409) return null;
    _expect(response, const {200}, action: '下载对象');
    final bytes = BackendHttp.bytesOf(response);
    final etag = response.headers.value('etag')?.trim() ?? '';
    if (_isManual) {
      return _StoredFile(
        bytes: bytes,
        revision: etag.isEmpty ? _sha256(bytes) : etag,
        entityTag: comparableEntityTag(etag),
      );
    }
    final entityTag = strongEntityTag(etag);
    if (entityTag == null) {
      throw const CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        '下载响应缺少强 ETag。',
      );
    }
    return _StoredFile(bytes: bytes, revision: entityTag, entityTag: entityTag);
  }

  Future<void> _ensureCollection(Uri uri) async {
    await _collections.ensure(uri);
  }

  Future<String?> _readEtag(Uri uri) =>
      WebDavEtagReader(http: _http, headers: _headers).read(uri);

  Uri _objectUri(String id) {
    CloudObjectNaming.validateId(id);
    return _objects.resolve(Uri.encodeComponent(id));
  }

  Uri _snapshotUri(String id) {
    final name = CloudObjectNaming.manifestFileName(id);
    return _snapshots.resolve(Uri.encodeComponent(name));
  }

  void _expect(
    Response<Uint8List> response,
    Set<int> accepted, {
    required String action,
  }) => _expectStatus(response.statusCode ?? 0, accepted, action: action);

  void _expectStatus(int status, Set<int> accepted, {required String action}) {
    if (accepted.contains(status)) return;
    throw CloudBackendException(
      webDavErrorKind(status),
      '$action失败（HTTP $status）。',
      statusCode: status,
    );
  }

  static final Expando<bool> _telemetryInstalled = Expando<bool>();

  static Dio _withTelemetry(Dio? dio) {
    final client = dio ?? Dio();
    if (_telemetryInstalled[client] != true) {
      client.interceptors.add(_WebDavTelemetryInterceptor());
      _telemetryInstalled[client] = true;
    }
    return client;
  }

  static Uri _directoryUri(Uri uri) => uri.replace(
    path: uri.path.endsWith('/') ? uri.path : '${uri.path}/',
    query: null,
    fragment: null,
  );

  static void _checkDeclaredHash(Uint8List bytes, String expectedHash) {
    if (_sha256(bytes) != expectedHash) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        '上传内容与声明的 SHA-256 不一致。',
      );
    }
  }

  static String _sha256(Uint8List bytes) {
    CloudSyncTelemetry.recordHashPass();
    return sha256.convert(bytes).toString();
  }

  static bool _sameBytes(List<int> first, List<int> second) =>
      first.length == second.length &&
      _sha256(Uint8List.fromList(first)) == _sha256(Uint8List.fromList(second));

  static void _checkUploadSize(Uint8List bytes, int maxBytes) {
    if (bytes.length > maxBytes) {
      throw const CloudBackendException(
        CloudBackendErrorKind.payloadTooLarge,
        '上传内容超过云同步允许的大小上限。',
      );
    }
  }
}

class _StoredFile extends CloudObjectRead {
  const _StoredFile({
    required super.bytes,
    required super.revision,
    required this.entityTag,
  });

  /// Null when the server sent nothing that pins these bytes.
  final String? entityTag;
}

final class _WebDavTelemetryInterceptor extends Interceptor {
  static const _requestBytesKey = 'webdavTelemetryRequestBytes';
  static const _recordedKey = 'webdavTelemetryRecorded';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    options.extra[_requestBytesKey] = _byteLength(options.data);
    super.onRequest(options, handler);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    final body = response.data;
    if (body is ResponseBody) {
      body.stream = _recordResponse(body.stream, response.requestOptions);
    } else {
      _record(response.requestOptions, bytesRead: _byteLength(body));
    }
    super.onResponse(response, handler);
  }

  @override
  void onError(DioException error, ErrorInterceptorHandler handler) {
    _record(error.requestOptions);
    super.onError(error, handler);
  }

  Stream<Uint8List> _recordResponse(
    Stream<Uint8List> stream,
    RequestOptions options,
  ) async* {
    var bytesRead = 0;
    try {
      await for (final chunk in stream) {
        bytesRead += chunk.length;
        yield chunk;
      }
    } finally {
      _record(options, bytesRead: bytesRead);
    }
  }

  static void _record(RequestOptions options, {int bytesRead = 0}) {
    if (options.extra[_recordedKey] == true) return;
    options.extra[_recordedKey] = true;
    CloudSyncTelemetry.recordRequest(
      bytesRead: bytesRead,
      bytesWritten: options.extra[_requestBytesKey] as int? ?? 0,
    );
  }

  static int _byteLength(Object? value) {
    if (value is Uint8List) return value.length;
    if (value is List<int>) return value.length;
    if (value is String) return utf8.encode(value).length;
    return 0;
  }
}
