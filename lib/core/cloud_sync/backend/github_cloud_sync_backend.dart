import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../operation.dart';
import '../telemetry.dart';
import 'backend_http.dart';
import 'cloud_namespace.dart';
import 'cloud_object_inventory_verifier.dart';
import 'cloud_object_locator.dart';
import 'cloud_object_naming.dart';
import 'cloud_sync_backend.dart';
import 'github_api_client.dart';
import 'github_backend_support.dart';
import 'github_upload_session.dart';

class GitHubCloudSyncBackend
    implements
        CloudSyncBackend,
        CloudObjectInventoryBackend,
        ConcurrentCloudObjectUploadBackend {
  GitHubCloudSyncBackend({
    required this.owner,
    required this.repository,
    required this.branch,
    required String token,
    this.namespace = defaultCloudSyncV3Namespace,
    Dio? dio,
    Uri? apiBaseUri,
    BackendHttpSleeper? sleeper,
  }) : _api = GitHubApiClient(
         owner: owner,
         repository: repository,
         branch: branch,
         token: token,
         dio: _withTelemetry(dio),
         apiBaseUri: apiBaseUri,
         sleeper: sleeper,
       ) {
    for (final value in [owner, repository, branch]) {
      if (value.trim().isEmpty) throw ArgumentError('GitHub 配置不能为空');
    }
    GitHubBackendSupport.validatePath(namespace);
  }

  static const int _blobLimit = 100 * 1024 * 1024;

  static Dio _withTelemetry(Dio? dio) {
    final client = dio ?? Dio();
    if (!client.interceptors.any(
      (interceptor) => interceptor is _GitHubTelemetryInterceptor,
    )) {
      client.interceptors.add(const _GitHubTelemetryInterceptor());
    }
    return client;
  }

  final String owner;
  final String repository;
  final String branch;
  final String namespace;
  final GitHubApiClient _api;

  /// The commit that reads are pinned to, so that one operation never mixes
  /// two published states.
  ({String? commit})? _view;
  GitHubUploadSession? _session;
  Future<GitHubUploadSession>? _sessionStart;
  final Map<String, String> _verifiedObjectProofs = {};

  @override
  int get maxConcurrentObjectUploads => 4;

  String get _root => namespace.replaceAll(RegExp(r'^/+|/+$'), '');
  String get _headPath => '$_root/HEAD.json';
  String get _objectsPath => '$_root/objects';
  String get _snapshotsPath => '$_root/snapshots';

  @override
  Future<CloudBackendCapability> testCapability() async {
    final repository = await _api.repositoryInfo();
    final permissions = repository['permissions'];
    if (permissions is Map && permissions['push'] == false) {
      throw const CloudBackendException(
        CloudBackendErrorKind.authorization,
        'Token 对该仓库没有写权限；私有仓库通常需要 Contents 读写权限。',
        statusCode: 403,
      );
    }
    final isPrivate = repository['private'] == true;
    return CloudBackendCapability(
      mode: CloudBackendMode.bidirectional,
      message: 'GitHub 连接正常，可以推送和拉取备份。',
      supportsHistory: true,
      supportsDelete: true,
      warnings: [if (!isPrivate) CloudBackendWarning.githubPublicRepository],
    );
  }

  @override
  Future<CloudHeadRead?> readHead() async {
    // The uploader rechecks HEAD before committing. This refreshes only the
    // published view; files awaiting the atomic commit stay in their session.
    final commit = await _refreshView();
    if (commit == null) return null;
    final head = await _api.readFile(
      _headPath,
      commit: commit,
      maxBytes: maxCloudHeadResponseBytes,
    );
    if (head == null) return null;
    return CloudHeadRead(
      bytes: head.bytes,
      revision: '${head.revision}:$commit',
    );
  }

  @override
  Future<CloudObjectRead?> readObject(String objectId) async {
    GitHubBackendSupport.validateId(objectId);
    final read = await _readPublished(
      '$_objectsPath/$objectId',
      maxBytes: maxCloudObjectResponseBytes,
    );
    if (read != null &&
        CloudObjectNaming.isContentAddressedId(objectId) &&
        _hashBytes(read.bytes) != objectId) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        'GitHub 不可变对象内容与对象标识不一致。',
      );
    }
    if (read != null && CloudObjectNaming.isContentAddressedId(objectId)) {
      _verifiedObjectProofs[objectId] = _proof(read.revision);
    }
    return read;
  }

  @override
  Future<CloudObjectRead?> readSnapshotManifest(String snapshotId) async {
    GitHubBackendSupport.validateId(snapshotId);
    return _readPublished(
      '$_snapshotsPath/$snapshotId.json',
      maxBytes: maxCloudManifestResponseBytes,
    );
  }

  @override
  Future<CloudObjectInventoryResult> findExistingObjects(
    Map<String, int> expectedObjects, {
    Map<String, String> trustedRevisions = const {},
    OperationToken? token,
    CloudObjectInventoryProgressCallback? onProgress,
  }) async {
    for (final entry in expectedObjects.entries) {
      GitHubBackendSupport.validateId(entry.key);
      if (entry.value < 0 || !RegExp(r'^[a-f0-9]{64}$').hasMatch(entry.key)) {
        throw ArgumentError('GitHub 对象清单包含无效的 SHA256 或大小');
      }
    }
    // Files staged by a cancelled upload must not reach this one's commit.
    final session = _session = await _startSession();
    final listing = await _listObjects(session.base, expectedObjects);
    final listed = listing.found;
    final candidates = <CloudObjectInventoryCandidate>[];
    for (final MapEntry(key: objectId, value: file) in listed.entries) {
      final size = expectedObjects[objectId]!;
      if (file.size != size) {
        throw const CloudBackendException(
          CloudBackendErrorKind.conflict,
          'GitHub 已存在大小不一致的不可变对象。',
        );
      }
      candidates.add(
        CloudObjectInventoryCandidate(
          objectId: objectId,
          size: size,
          revision: file.sha,
          verificationRevision: _proof(file.sha),
        ),
      );
    }
    final result = await verifyCloudObjectInventory(
      candidates: candidates,
      isTrusted: (candidate) =>
          trustedRevisions[candidate.objectId] ==
              candidate.verificationRevision ||
          _verifiedObjectProofs[candidate.objectId] ==
              candidate.verificationRevision,
      onVerified: (candidate) => _verifiedObjectProofs[candidate.objectId] =
          candidate.verificationRevision,
      maxConcurrentItems: maxConcurrentObjectUploads,
      token: token,
      onProgress: onProgress,
      verify: (candidate) async {
        final read = await _api.readBlob(
          candidate.revision,
          maxBytes: maxCloudObjectResponseBytes,
        );
        if (_hashBytes(read.bytes) != candidate.objectId) {
          throw const CloudBackendException(
            CloudBackendErrorKind.conflict,
            'GitHub 已存在内容不一致的不可变对象。',
          );
        }
        return true;
      },
    );
    final uploaded = {
      for (final MapEntry(key: objectId, value: size)
          in expectedObjects.entries)
        if (!listed.containsKey(objectId))
          if (_uploadedBlob(objectId, trustedRevisions) case final sha?)
            objectId: GitHubTreeEntry(sha: sha, size: size),
    };
    final adopted = await session.adopt(_objectsPath, uploaded);
    if (listing.isComplete) {
      session.expectAbsent([
        for (final objectId in expectedObjects.keys)
          if (!listed.containsKey(objectId) && !adopted.contains(objectId))
            '$_objectsPath/$objectId',
      ]);
    }
    final proofs = {
      ...result.verifiedRevisions,
      for (final objectId in adopted) objectId: _proof(uploaded[objectId]!.sha),
    };
    _verifiedObjectProofs.addAll(proofs);
    return CloudObjectInventoryResult(
      existingObjectIds: proofs.keys.toSet(),
      verifiedRevisions: proofs,
    );
  }

  /// Published objects among [expectedObjects]. Those that a shortened or
  /// unreadable listing hides are looked up by path before they are uploaded.
  Future<CloudObjectListing<GitHubTreeEntry>> _listObjects(
    GitHubTreeBase base,
    Map<String, int> expectedObjects,
  ) async {
    const nothing = CloudObjectListing<GitHubTreeEntry>({}, isComplete: true);
    if (expectedObjects.isEmpty) return nothing;
    try {
      final directory = await _api.findDirectory(base.tree, _objectsPath);
      if (directory == null) return nothing;
      final listing = await _api.readDirectory(
        directory,
        where: expectedObjects.containsKey,
      );
      return CloudObjectListing(
        listing.entries,
        isComplete: listing.isComplete,
      );
    } on CloudBackendException catch (error) {
      if (!affectsOnlyListings(error)) rethrow;
      return const CloudObjectListing({}, isComplete: false);
    }
  }

  /// The blob that holds [objectId] in this repository, if one is on record.
  String? _uploadedBlob(String objectId, Map<String, String> trustedRevisions) {
    final proof = _verifiedObjectProofs[objectId] ?? trustedRevisions[objectId];
    final prefix = _proof('');
    if (proof == null || !proof.startsWith(prefix)) return null;
    final sha = proof.substring(prefix.length);
    return GitHubBackendSupport.isGitSha(sha) ? sha : null;
  }

  @override
  Map<String, String> verifiedObjectProofs(Iterable<String> objectIds) => {
    for (final objectId in objectIds)
      if (_verifiedObjectProofs[objectId] case final proof?) objectId: proof,
  };

  String _proof(String blobSha) => 'github:$owner/$repository:$blobSha';

  @override
  Future<CloudCommitResult> putObject(
    String objectId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) {
    GitHubBackendSupport.validateId(objectId);
    return _stageImmutable(
      '$_objectsPath/$objectId',
      bytes,
      sha256,
      maxBytes: maxCloudObjectResponseBytes,
      payloadVerified: payloadVerified,
    );
  }

  @override
  Future<CloudCommitResult> putSnapshotManifest(
    String snapshotId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) {
    GitHubBackendSupport.validateId(snapshotId);
    return _stageImmutable(
      '$_snapshotsPath/$snapshotId.json',
      bytes,
      sha256,
      maxBytes: maxCloudManifestResponseBytes,
      payloadVerified: payloadVerified,
    );
  }

  Future<CloudCommitResult> _stageImmutable(
    String path,
    Uint8List bytes,
    String expectedHash, {
    required int maxBytes,
    required bool payloadVerified,
  }) async {
    _checkProtocolSize(bytes, maxBytes);
    if (!payloadVerified && _hashBytes(bytes) != expectedHash) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        '上传内容与声明的 SHA-256 不一致。',
      );
    }
    final session = await _currentSession();
    final existing = session.isAbsent(path)
        ? null
        : await _api.readFile(
            path,
            commit: session.base.commit,
            maxBytes: maxBytes,
          );
    if (existing != null) {
      if (_hashBytes(existing.bytes) == expectedHash) {
        if (path.startsWith('$_objectsPath/')) {
          _verifiedObjectProofs[expectedHash] = _proof(existing.revision);
        }
        return CloudCommitResult(revision: existing.revision);
      }
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        '远端已存在同名但内容不同的不可变数据。',
      );
    }
    final blobSha = await _api.createBlob(bytes, action: '暂存不可变数据');
    if (!GitHubBackendSupport.matchesGitBlobSha(bytes, blobSha)) {
      throw const CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        'GitHub 返回的 blob SHA 与上传内容不匹配。',
      );
    }
    session.stage(path, blobSha);
    if (path.startsWith('$_objectsPath/')) {
      _verifiedObjectProofs[expectedHash] = _proof(blobSha);
    }
    return CloudCommitResult(revision: blobSha);
  }

  @override
  Future<CloudCommitResult> commitHead(
    Uint8List bytes, {
    required String? expectedRevision,
  }) async {
    _checkProtocolSize(bytes, maxCloudHeadResponseBytes);
    final session = await _currentSession();
    try {
      final current = await _api.readFile(
        _headPath,
        commit: session.base.commit,
        maxBytes: maxCloudHeadResponseBytes,
      );
      final expected = _HeadRevision.parse(expectedRevision);
      final isExpected = expected == null
          ? current == null
          : current?.revision == expected.file &&
                session.base.commit == expected.commit;
      if (!isExpected) {
        throw const CloudBackendException(
          CloudBackendErrorKind.conflict,
          '远端 HEAD 或分支已被其他提交更新，请重新读取后重试。',
        );
      }
      final headBlob = await _api.createBlob(bytes, action: '暂存 HEAD');
      session.stage(_headPath, headBlob);
      final commit = await session.commit('cloud-sync: commit snapshot');
      return CloudCommitResult(revision: '$headBlob:$commit');
    } finally {
      _session = null;
      _view = null;
    }
  }

  Future<GitHubUploadSession> _currentSession() async {
    final existing = _session;
    if (existing != null) return existing;
    final starting = _sessionStart ??= _startSession();
    try {
      final session = await starting;
      return _session ??= session;
    } finally {
      if (identical(_sessionStart, starting)) _sessionStart = null;
    }
  }

  Future<GitHubUploadSession> _startSession() async {
    var commit = await _publishedCommit();
    if (commit == null) {
      // Only an explicit upload may create the first commit; connection
      // checks, previews and reads must leave an empty repository untouched.
      await _api.ensureBranch(await _api.repositoryInfo(), _root);
      commit = await _refreshView();
    }
    if (commit == null) {
      throw const CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        'GitHub 初始化后未返回同步分支。',
      );
    }
    return GitHubUploadSession(_api, await _api.readTreeBase(commit));
  }

  Future<String?> _publishedCommit() async {
    final view = _view;
    return view == null ? await _refreshView() : view.commit;
  }

  Future<String?> _refreshView() async {
    final commit = await _api.publishedCommit();
    _view = (commit: commit);
    return commit;
  }

  Future<CloudObjectRead?> _readPublished(
    String path, {
    required int maxBytes,
  }) async {
    final commit = await _publishedCommit();
    if (commit == null) return null;
    return _api.readFile(path, commit: commit, maxBytes: maxBytes);
  }

  @override
  Future<List<String>> listSnapshotIds({int limit = 20}) async {
    if (limit <= 0) return const [];
    final commit = await _refreshView();
    if (commit == null) return const [];
    final base = await _api.readTreeBase(commit);
    final directory = await _api.findDirectory(base.tree, _snapshotsPath);
    if (directory == null) return const [];
    final manifests = await _api.readDirectory(
      directory,
      where: (name) => name.endsWith('.json'),
    );
    if (!manifests.isComplete) {
      // GitHub leaves out the end of the list, which is the newest history.
      throw const CloudUnreadableResponseException(
        CloudBackendErrorKind.invalidResponse,
        'GitHub 快照清单被截断，无法列出最近的历史备份。',
      );
    }
    final ids = [
      for (final MapEntry(key: name, value: entry) in manifests.entries.entries)
        if (!entry.isDirectory)
          ?CloudObjectNaming.snapshotIdFromManifestName(name),
    ]..sort((a, b) => b.compareTo(a));
    return ids.take(limit).toList(growable: false);
  }

  @override
  Future<void> deleteNamespace() async {
    final commit = await _refreshView();
    if (commit != null) await _deleteNamespaceFrom(commit);
    _verifiedObjectProofs.clear();
    _session = null;
    _view = null;
  }

  Future<void> _deleteNamespaceFrom(String commit) async {
    final base = await _api.readTreeBase(commit);
    if (await _api.findDirectory(base.tree, _root) == null) return;
    final tree = await _api.createTree(
      baseTree: base.tree,
      entries: [
        {'path': _root, 'mode': '040000', 'type': 'tree', 'sha': null},
      ],
    );
    await _api.commitTree(
      parent: base.commit,
      tree: tree,
      message: 'cloud-sync: delete namespace',
    );
  }

  static String _hashBytes(List<int> bytes) {
    CloudSyncTelemetry.recordHashPass();
    return sha256.convert(bytes).toString();
  }

  static void _checkProtocolSize(Uint8List bytes, int maxBytes) {
    GitHubBackendSupport.checkContentsSize(bytes, _blobLimit);
    if (bytes.length > maxBytes) {
      throw const CloudBackendException(
        CloudBackendErrorKind.payloadTooLarge,
        '上传内容超过云同步协议允许的大小上限。',
      );
    }
  }
}

class _GitHubTelemetryInterceptor extends Interceptor {
  const _GitHubTelemetryInterceptor();

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    final body = response.data;
    if (body is ResponseBody) {
      body.stream = _recordingStream(
        body.stream,
        bytesWritten: _requestBodyBytes(response.requestOptions.data),
      );
    } else {
      CloudSyncTelemetry.recordRequest(
        bytesRead: _responseBodyBytes(body),
        bytesWritten: _requestBodyBytes(response.requestOptions.data),
      );
    }
    handler.next(response);
  }

  @override
  void onError(DioException error, ErrorInterceptorHandler handler) {
    CloudSyncTelemetry.recordRequest(
      bytesRead: _responseBodyBytes(error.response?.data),
      bytesWritten: _requestBodyBytes(error.requestOptions.data),
    );
    handler.next(error);
  }

  static Stream<Uint8List> _recordingStream(
    Stream<Uint8List> source, {
    required int bytesWritten,
  }) {
    late StreamController<Uint8List> controller;
    StreamSubscription<Uint8List>? subscription;
    var bytesRead = 0;
    var recorded = false;

    void record() {
      if (recorded) return;
      recorded = true;
      CloudSyncTelemetry.recordRequest(
        bytesRead: bytesRead,
        bytesWritten: bytesWritten,
      );
    }

    controller = StreamController<Uint8List>(
      sync: true,
      onListen: () {
        subscription = source.listen(
          (chunk) {
            bytesRead += chunk.length;
            controller.add(chunk);
          },
          onError: (Object error, StackTrace stackTrace) {
            record();
            controller.addError(error, stackTrace);
          },
          onDone: () {
            record();
            controller.close();
          },
        );
      },
      onPause: () => subscription?.pause(),
      onResume: () => subscription?.resume(),
      onCancel: () async {
        await subscription?.cancel();
        record();
      },
    );
    return controller.stream;
  }

  static int _requestBodyBytes(Object? data) => switch (data) {
    null => 0,
    final Uint8List bytes => bytes.length,
    final List<int> bytes => bytes.length,
    final String text => utf8.encode(text).length,
    _ => 0,
  };

  static int _responseBodyBytes(Object? data) => switch (data) {
    null => 0,
    ResponseBody _ => 0,
    final Uint8List bytes => bytes.length,
    final List<int> bytes => bytes.length,
    final String text => utf8.encode(text).length,
    _ => 0,
  };
}

class _HeadRevision {
  const _HeadRevision(this.file, this.commit);

  final String file;
  final String commit;

  static _HeadRevision? parse(String? value) {
    if (value == null) return null;
    final separator = value.indexOf(':');
    if (separator <= 0 || separator == value.length - 1) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        'HEAD revision 格式无效，请重新读取远端状态。',
      );
    }
    return _HeadRevision(
      value.substring(0, separator),
      value.substring(separator + 1),
    );
  }
}
