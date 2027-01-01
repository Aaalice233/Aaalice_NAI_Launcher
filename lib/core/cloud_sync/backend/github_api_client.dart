import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../operation.dart';
import '../outage_wait.dart';
import 'backend_http.dart';
import 'cloud_sync_backend.dart';
import 'github_backend_support.dart';

class GitHubTreeBase {
  const GitHubTreeBase({required this.commit, required this.tree});

  final String commit;
  final String tree;
}

class GitHubTreeEntry {
  const GitHubTreeEntry({required this.sha, this.size});

  final String sha;

  /// Null for directories.
  final int? size;

  bool get isDirectory => size == null;
}

class GitHubDirectory {
  const GitHubDirectory(this.entries, {required this.isComplete});

  final Map<String, GitHubTreeEntry> entries;

  /// False when GitHub left entries out, so a missing name proves nothing.
  final bool isComplete;
}

class GitHubApiClient {
  GitHubApiClient({
    required this.owner,
    required this.repository,
    required this.branch,
    required String token,
    Dio? dio,
    Uri? apiBaseUri,
    BackendHttpSleeper? sleeper,
  }) : _authorization = 'Bearer $token',
       sleeper = sleeper ?? OperationToken.sleep,
       _http = BackendHttp(dio: dio, sleeper: sleeper),
       _apiBase = apiBaseUri ?? Uri.parse('https://api.github.com/');

  final String owner;
  final String repository;
  final String branch;
  final BackendHttpSleeper sleeper;
  final String _authorization;
  final BackendHttp _http;
  final Uri _apiBase;

  static const _initialMessage = 'cloud-sync: initialize repository';

  // GitHub can take a few seconds to know everywhere what it has just stored.
  static const _replicationDelays = [
    Duration(seconds: 2),
    Duration(seconds: 5),
  ];

  String get repo => 'repos/${segment(owner)}/${segment(repository)}';

  Map<String, String> get _headers => {
    'Authorization': _authorization,
    'Accept': 'application/vnd.github+json',
    'Content-Type': 'application/json',
    'X-GitHub-Api-Version': '2022-11-28',
    'Accept-Encoding': 'identity',
  };

  Future<Map<String, dynamic>> repositoryInfo() =>
      jsonRequest('GET', repo, action: '检查仓库');

  Future<String> ensureBranch(Map<String, dynamic> repository, String root) =>
      // Looks up first what an attempt with an unknown outcome has created.
      OutageWait.retry((_) => _ensureBranch(repository, root));

  Future<String> _ensureBranch(
    Map<String, dynamic> repository,
    String root,
  ) async {
    final existing = await branchShaOrNull();
    if (existing != null) return existing;
    final sha =
        await _requireUnusedRepository() ?? await _createInitialCommit(root);
    if (branch != repository['default_branch']) {
      await jsonRequest(
        'POST',
        '$repo/git/refs',
        action: '创建同步分支',
        accepted: const {201},
        data: {'ref': 'refs/heads/$branch', 'sha': sha},
      );
    }
    return sha;
  }

  Future<String> _createInitialCommit(String root) async {
    final initialized = await jsonRequest(
      'PUT',
      contents('$root/.init', forWrite: true),
      action: '初始化空仓库',
      accepted: const {200, 201},
      data: {
        'message': _initialMessage,
        'content': base64Encode(utf8.encode('Aaalice cloud sync\n')),
      },
    );
    final commit = initialized['commit'];
    final sha = commit is Map ? commit['sha'] : null;
    if (sha is! String) {
      throw const CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        'GitHub 初始化响应缺少 commit SHA。',
      );
    }
    return sha;
  }

  Future<String?> branchShaOrNull() async {
    final response = await request(
      'GET',
      '$repo/branches/${segment(branch)}',
      action: '读取分支 revision',
      allowNotFound: true,
    );
    if (response == null) return null;
    final value = decodeJson(response);
    final commit = value is Map ? value['commit'] : null;
    final sha = commit is Map ? commit['sha'] : null;
    if (sha is! String) {
      throw const CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        'GitHub 分支响应缺少 commit SHA。',
      );
    }
    return sha;
  }

  /// The commit that [branch] points to, or null while the repository is empty.
  Future<String?> publishedCommit() async {
    final commit = await branchShaOrNull();
    if (commit != null) return commit;
    // A missing requested branch is only an empty backup when the accessible
    // repository holds nothing else. Repository size can lag behind commits.
    await repositoryInfo();
    await _requireUnusedRepository();
    return null;
  }

  Future<GitHubTreeBase> readTreeBase(String commitSha) async {
    final commit = await jsonRequest(
      'GET',
      '$repo/git/commits/${segment(commitSha)}',
      action: '读取分支 tree',
    );
    final tree = commit['tree'];
    final treeSha = tree is Map ? tree['sha'] : null;
    if (treeSha is! String || treeSha.isEmpty) {
      throw const CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        'GitHub commit 响应缺少 tree SHA。',
      );
    }
    return GitHubTreeBase(commit: commitSha, tree: treeSha);
  }

  /// Returns the first commit when an interrupted upload stopped before it
  /// created [branch], or null for an empty repository. Any other content means
  /// that the configured branch is wrong.
  Future<String?> _requireUnusedRepository() async {
    final response = await request(
      'GET',
      '$repo/branches?per_page=2',
      action: '检查仓库是否为空',
    );
    final branches = decodeJson(response!);
    if (branches is! List) {
      throw const CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        'GitHub 分支清单响应格式无效。',
      );
    }
    if (branches.isEmpty) return null;
    if (branches case [{'commit': {'sha': final String sha}}]) {
      final commit = await jsonRequest(
        'GET',
        '$repo/git/commits/${segment(sha)}',
        action: '检查仓库是否为空',
      );
      if (commit case {
        'message': final String message,
      } when message.startsWith(_initialMessage)) {
        return sha;
      }
    }
    throw CloudBackendException(
      CloudBackendErrorKind.notFound,
      '找不到分支 "$branch"，请检查分支名称或 Token 对私有仓库的访问权限。',
      statusCode: 404,
    );
  }

  /// The tree of the directory [path], or null when it does not exist.
  Future<String?> findDirectory(String rootTree, String path) async {
    var treeSha = rootTree;
    for (final name in path.split('/')) {
      final parent = await readDirectory(
        treeSha,
        where: (candidate) => candidate == name,
      );
      final entry = parent.entries[name];
      if (entry == null && !parent.isComplete) {
        throw const CloudUnreadableResponseException(
          CloudBackendErrorKind.invalidResponse,
          'GitHub 目录清单被截断，无法定位同步目录。',
        );
      }
      if (entry == null || !entry.isDirectory) return null;
      treeSha = entry.sha;
    }
    return treeSha;
  }

  /// Lists the entries of one directory that satisfy [where]. Subdirectories
  /// are trees of their own, so the rest of the repository adds nothing.
  Future<GitHubDirectory> readDirectory(
    String treeSha, {
    required bool Function(String name) where,
  }) async {
    final decoder = const Utf8Decoder(allowMalformed: true).fuse(
      JsonDecoder(
        (key, value) =>
            key is int && value is Map ? _directoryEntry(value, where) : value,
      ),
    );
    Object? listing;
    await request(
      'GET',
      '$repo/git/trees/${segment(treeSha)}',
      action: '读取仓库目录',
      bodyReader: BackendHttpBodyReader(
        maxBytes: maxCloudStreamedListingBytes,
        canAskForLess: true,
        read: (body) async {
          try {
            listing = await decoder.bind(body).single;
          } on FormatException catch (error) {
            throw CloudUnreadableResponseException(
              CloudBackendErrorKind.invalidResponse,
              'GitHub 返回了无法解析的目录清单。',
              cause: error,
            );
          }
        },
      ),
    );
    if (listing case {'tree': final List tree, 'truncated': final truncated}) {
      final entries = <String, GitHubTreeEntry>{};
      for (final entry in tree.whereType<MapEntry<String, GitHubTreeEntry>>()) {
        if (entries.containsKey(entry.key)) throw _invalidDirectoryEntry;
        entries[entry.key] = entry.value;
      }
      return GitHubDirectory(entries, isComplete: truncated == false);
    }
    throw const CloudBackendException(
      CloudBackendErrorKind.invalidResponse,
      'GitHub 目录清单格式无效。',
    );
  }

  static const _invalidDirectoryEntry = CloudBackendException(
    CloudBackendErrorKind.invalidResponse,
    'GitHub 目录清单包含无效或重复的条目。',
  );

  static MapEntry<String, GitHubTreeEntry>? _directoryEntry(
    Map<dynamic, dynamic> value,
    bool Function(String name) where,
  ) {
    final name = value['path'];
    final sha = value['sha'];
    final size = value['size'];
    if (name is! String || name.isEmpty) throw _invalidDirectoryEntry;
    if (!where(name)) return null;
    if (sha is! String || sha.isEmpty) throw _invalidDirectoryEntry;
    return switch (value['type']) {
      'blob' when size is int && size >= 0 => MapEntry(
        name,
        GitHubTreeEntry(sha: sha, size: size),
      ),
      'blob' => throw _invalidDirectoryEntry,
      'tree' => MapEntry(name, GitHubTreeEntry(sha: sha)),
      _ => null,
    };
  }

  /// Reads a file as it was in [commit], or null when it did not exist.
  Future<CloudObjectRead?> readFile(
    String path, {
    required String commit,
    required int maxBytes,
  }) async {
    final response = await afterReplication(
      () => request(
        'GET',
        contents(path, ref: commit),
        action: '读取仓库文件',
        allowNotFound: true,
        maxResponseBytes: maxBytes,
        headers: const {'Accept': 'application/vnd.github.raw+json'},
      ),
    );
    if (response == null) return null;
    final bytes = BackendHttp.bytesOf(response);
    return CloudObjectRead(
      bytes: bytes,
      revision: GitHubBackendSupport.gitBlobSha(bytes),
    );
  }

  Future<CloudObjectRead> readBlob(
    String blobSha, {
    required int maxBytes,
  }) async {
    final response = await request(
      'GET',
      '$repo/git/blobs/${segment(blobSha)}',
      action: '读取不可变 blob',
      maxResponseBytes: maxBytes,
      headers: const {'Accept': 'application/vnd.github.raw+json'},
    );
    final bytes = BackendHttp.bytesOf(response!);
    if (!GitHubBackendSupport.matchesGitBlobSha(bytes, blobSha)) {
      throw const CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        'GitHub blob 内容与 SHA 不匹配。',
      );
    }
    return CloudObjectRead(bytes: bytes, revision: blobSha);
  }

  Future<String> createBlob(Uint8List bytes, {required String action}) =>
      OutageWait.retry((isRepeat) async {
        if (isRepeat) {
          final sha = GitHubBackendSupport.gitBlobSha(bytes);
          if (await _hasBlob(sha)) return sha;
        }
        final blob = await jsonRequest(
          'POST',
          '$repo/git/blobs',
          action: action,
          accepted: const {201},
          data: {'content': base64Encode(bytes), 'encoding': 'base64'},
        );
        return requiredSha(blob, 'GitHub 未返回 blob SHA。');
      });

  /// Any other answer than yes only means another upload, which yields the same
  /// SHA.
  Future<bool> _hasBlob(String sha) async {
    final response = await _http.request(
      'HEAD',
      _apiBase.resolve('$repo/git/blobs/${segment(sha)}'),
      headers: _headers,
    );
    return response.statusCode == 200;
  }

  /// Applies [entries] to [baseTree] without publishing anything.
  Future<String> createTree({
    required String baseTree,
    required List<Map<String, Object?>> entries,
  }) => OutageWait.retry(
    (_) async => requiredSha(
      await jsonRequest(
        'POST',
        '$repo/git/trees',
        action: '创建原子同步 tree',
        accepted: const {201},
        data: {'base_tree': baseTree, 'tree': entries},
      ),
      'GitHub 未返回 tree SHA。',
    ),
  );

  /// Publishes [tree] as the successor of [parent].
  Future<String> commitTree({
    required String parent,
    required String tree,
    required String message,
  }) async {
    // Nobody sees a commit until the branch points to it.
    final commit = await OutageWait.retry(
      (_) => jsonRequest(
        'POST',
        '$repo/git/commits',
        action: '创建原子同步 commit',
        accepted: const {201},
        data: {
          'message': message,
          'tree': tree,
          'parents': [parent],
        },
      ),
    );
    final commitSha = requiredSha(commit, 'GitHub 未返回 commit SHA。');
    await jsonRequest(
      'PATCH',
      '$repo/git/refs/heads/${segment(branch)}',
      action: '条件更新同步分支',
      data: {'sha': commitSha, 'force': false},
    );
    return commitSha;
  }

  /// Repeats [action] while GitHub does not know an object that it has stored.
  Future<T> afterReplication<T>(
    Future<T> Function() action, {
    List<Duration> delays = _replicationDelays,
  }) async {
    for (final delay in delays) {
      try {
        return await action();
      } on CloudBackendException catch (error) {
        if (!isUnknownObject(error)) rethrow;
      }
      final wait = sleeper(delay);
      await (OperationToken.current?.race(wait) ?? wait);
    }
    return action();
  }

  static bool isUnknownObject(CloudBackendException error) =>
      const {404, 409, 422}.contains(error.statusCode);

  Future<Map<String, dynamic>> jsonRequest(
    String method,
    String path, {
    required String action,
    Set<int> accepted = const {200},
    Object? data,
    int maxResponseBytes = maxCloudJsonApiResponseBytes,
  }) async {
    final response = await request(
      method,
      path,
      action: action,
      accepted: accepted,
      data: data,
      maxResponseBytes: maxResponseBytes,
    );
    final value = decodeJson(response!);
    if (value is! Map) {
      throw CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        '$action失败：GitHub 返回格式无效。',
      );
    }
    return value.cast<String, dynamic>();
  }

  Future<Response<Uint8List>?> request(
    String method,
    String path, {
    required String action,
    Set<int> accepted = const {200},
    Object? data,
    bool allowNotFound = false,
    int maxResponseBytes = maxCloudJsonApiResponseBytes,
    BackendHttpBodyReader? bodyReader,
    Map<String, String>? headers,
  }) async {
    final response = await _http.request(
      method,
      _apiBase.resolve(path),
      headers: {..._headers, ...?headers},
      data: data == null ? null : jsonEncode(data),
      maxResponseBytes: maxResponseBytes,
      bodyReader: bodyReader,
      retryResponse: GitHubBackendSupport.isRateLimited,
    );
    final status = response.statusCode ?? 0;
    if (accepted.contains(status)) return response;
    if (allowNotFound &&
        status == 404 &&
        !GitHubBackendSupport.isUnknownCommit(response)) {
      return null;
    }
    GitHubBackendSupport.throwResponse(response, action);
  }

  dynamic decodeJson(Response<Uint8List> response) =>
      GitHubBackendSupport.decodeJson(response);

  String contents(String path, {bool forWrite = false, String? ref}) {
    final endpoint = '$repo/contents/${path.split('/').map(segment).join('/')}';
    if (forWrite) return endpoint;
    return '$endpoint?ref=${Uri.encodeQueryComponent(ref ?? branch)}';
  }

  static String requiredSha(Map value, String message) {
    final sha = value['sha'];
    if (sha is! String || sha.isEmpty) {
      throw CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        message,
      );
    }
    return sha;
  }

  static String segment(String value) => Uri.encodeComponent(value);
}
