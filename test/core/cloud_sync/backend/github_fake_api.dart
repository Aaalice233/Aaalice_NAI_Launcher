import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import 'backend_test_support.dart';

class FakeGitHubApi implements HttpClientAdapter {
  FakeGitHubApi({
    Map<String, Uint8List>? initialFiles,
    this.repositoryPrivate = true,
    this.emptyRepository = false,
    this.defaultBranch = 'sync',
    this.requestedBranchMissing = false,
  }) {
    if (emptyRepository) return;
    final files = Map<String, Uint8List>.from(initialFiles ?? {});
    files.values.forEach(_store);
    _commits['c0'] = files;
    _trees['t0'] = files;
    _commitTrees['c0'] = 't0';
  }

  final bool repositoryPrivate;
  bool emptyRepository;
  final String defaultBranch;
  bool requestedBranchMissing;
  final List<RequestOptions> requests = [];
  final Map<String, Uint8List> blobs = {};
  final Map<String, Map<String, Uint8List>> _commits = {};
  final Map<String, Map<String, Uint8List>> _trees = {};
  final Map<String, String> _commitTrees = {};
  final Map<String, String> _parents = {};
  final Map<String, String> _messages = {};
  String branch = 'c0';
  int _sequence = 1;
  bool conflictNextRefUpdate = false;

  /// Directory listings beyond this many entries are cut short, which
  /// [reportsShortenedListings] admits.
  int? maxListedEntries;
  bool reportsShortenedListings = true;

  /// The status that answers every listing of the objects directory.
  int? objectListingStatus;

  /// How many of the next file reads meet a server without the newest commit.
  int readsBeforeReplication = 0;

  /// How many of the next staging trees are refused as if GitHub had not yet
  /// replicated their blobs.
  int treesBeforeReplication = 0;
  bool advanceBranchAfterNextBranchRead = false;
  bool advanceBranchAfterNextTreeBaseRead = false;
  Map<String, Uint8List>? filesForNextBranchAdvance;

  Map<String, Uint8List> get files => emptyRepository ? {} : _commits[branch]!;
  int get snapshotCommitCount =>
      requests.where((r) => r.method == 'PATCH').length;

  /// Drops every blob that no published commit refers to.
  void collectUnreachableBlobs() {
    final published = files.values.map(_blobSha).toSet();
    blobs.removeWhere((sha, _) => !published.contains(sha));
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(request);
    final result = _handle(request);
    return result.body is List<int>
        ? ResponseBody.fromBytes(
            result.body as List<int>,
            result.status,
            headers: result.headers,
          )
        : ResponseBody.fromString(
            result.body as String,
            result.status,
            headers: result.headers,
          );
  }

  TestHttpResponse _handle(RequestOptions request) {
    final path = request.uri.path;
    if (path == '/repos/alice/private') {
      return TestHttpResponse(
        200,
        jsonBody({
          'size': emptyRepository ? 0 : 1,
          'default_branch': defaultBranch,
          'private': repositoryPrivate,
          'permissions': {'push': true},
        }),
      );
    }
    if (request.method == 'GET' && path.endsWith('/branches')) {
      final names = {
        if (!emptyRepository) ...{
          defaultBranch,
          if (!requestedBranchMissing) 'sync',
        },
      };
      return TestHttpResponse(
        200,
        jsonBody([
          for (final name in names.take(
            int.parse(request.uri.queryParameters['per_page']!),
          ))
            {
              'name': name,
              'commit': {'sha': branch},
            },
        ]),
      );
    }
    if (path.endsWith('/branches/sync')) {
      if (emptyRepository || requestedBranchMissing) {
        return const TestHttpResponse(404, '{}');
      }
      final commit = branch;
      final response = TestHttpResponse(
        200,
        jsonBody({
          'commit': {'sha': commit},
        }),
      );
      if (advanceBranchAfterNextBranchRead) {
        advanceBranchAfterNextBranchRead = false;
        final next = filesForNextBranchAdvance;
        filesForNextBranchAdvance = null;
        next == null ? _advanceExternal() : _advance(next);
      }
      return response;
    }
    if (request.method == 'PUT' && path.contains('/contents/')) {
      if (!emptyRepository) return const TestHttpResponse(422, '{}');
      final body = _body(request);
      final filePath = path.split('/contents/').last;
      _advance({filePath: base64Decode(body['content'] as String)});
      _messages[branch] = body['message'] as String;
      emptyRepository = false;
      requestedBranchMissing = defaultBranch != 'sync';
      return TestHttpResponse(
        201,
        jsonBody({
          'commit': {'sha': branch},
        }),
      );
    }
    if (request.method == 'POST' && path.endsWith('/git/refs')) {
      final body = _body(request);
      if (emptyRepository || body['ref'] != 'refs/heads/sync') {
        return const TestHttpResponse(422, '{}');
      }
      branch = body['sha'] as String;
      requestedBranchMissing = false;
      return TestHttpResponse(
        201,
        jsonBody({
          'object': {'sha': branch},
        }),
      );
    }
    if (emptyRepository && path.contains('/git/')) {
      return TestHttpResponse(
        409,
        jsonBody({'message': 'Git Repository is empty.'}),
      );
    }
    if (request.method == 'GET' && path.contains('/git/commits/')) {
      final commit = Uri.decodeComponent(path.split('/').last);
      final tree = _commitTrees[commit];
      if (tree == null) return const TestHttpResponse(404, '{}');
      final response = TestHttpResponse(
        200,
        jsonBody({
          'sha': commit,
          'message': _messages[commit] ?? 'change',
          'tree': {'sha': tree},
        }),
      );
      if (advanceBranchAfterNextTreeBaseRead) {
        advanceBranchAfterNextTreeBaseRead = false;
        _advanceExternal();
      }
      return response;
    }
    if (request.method == 'GET' && path.contains('/contents/')) {
      return _readContents(request);
    }
    if (request.method == 'GET' && path.contains('/git/blobs/')) {
      final sha = path.split('/').last;
      final bytes = blobs[sha];
      return bytes == null
          ? const TestHttpResponse(404, '{}')
          : TestHttpResponse(200, bytes);
    }
    if (request.method == 'GET' && path.contains('/git/trees/')) {
      return _readTree(Uri.decodeComponent(path.split('/').last));
    }
    if (request.method == 'POST' && path.endsWith('/git/blobs')) {
      final body = _body(request);
      final sha = _store(base64Decode(body['content'] as String));
      return TestHttpResponse(201, jsonBody({'sha': sha}));
    }
    if (request.method == 'POST' && path.endsWith('/git/trees')) {
      return _createTree(request);
    }
    if (request.method == 'POST' && path.endsWith('/git/commits')) {
      final body = _body(request);
      final commit = 'c${_sequence++}';
      final tree = body['tree'] as String;
      final parent = (body['parents'] as List).single as String;
      _commits[commit] = Map.from(_trees[tree]!);
      _commitTrees[commit] = tree;
      _parents[commit] = parent;
      _messages[commit] = body['message'] as String;
      return TestHttpResponse(201, jsonBody({'sha': commit}));
    }
    if (request.method == 'PATCH' && path.contains('/git/refs/heads/')) {
      final body = _body(request);
      final target = body['sha'] as String;
      if (conflictNextRefUpdate) {
        conflictNextRefUpdate = false;
        _advanceExternal();
      }
      if (body['force'] != false || _parents[target] != branch) {
        return const TestHttpResponse(422, '{}');
      }
      branch = target;
      return TestHttpResponse(
        200,
        jsonBody({
          'object': {'sha': target},
        }),
      );
    }
    return TestHttpResponse(
      500,
      jsonBody({'unexpected': '${request.method} $path'}),
    );
  }

  TestHttpResponse _readContents(RequestOptions request) {
    const marker = '/contents/';
    final path = Uri.decodeComponent(
      request.uri.path.substring(
        request.uri.path.indexOf(marker) + marker.length,
      ),
    );
    final requestedRef = request.uri.queryParameters['ref'];
    final ref = requestedRef == null || requestedRef == 'sync'
        ? branch
        : requestedRef;
    final files = readsBeforeReplication > 0 ? null : _commits[ref];
    if (files == null) {
      readsBeforeReplication--;
      return TestHttpResponse(
        404,
        jsonBody({'message': 'No commit found for the ref $ref'}),
      );
    }
    final bytes = files[path];
    if (bytes != null) {
      final accept = request.headers['Accept']?.toString() ?? '';
      if (accept.contains('raw')) return TestHttpResponse(200, bytes);
      final sha = _store(bytes);
      return TestHttpResponse(
        200,
        jsonBody({
          'sha': sha,
          'size': bytes.length,
          'encoding': 'base64',
          'content': base64Encode(bytes),
        }),
      );
    }
    final prefix = '$path/';
    final children = files.keys
        .where((key) => key.startsWith(prefix))
        .map((key) => key.substring(prefix.length))
        .where((key) => key.isNotEmpty && !key.contains('/'))
        .map(
          (key) => <String, Object>{
            'type': 'file',
            'name': key,
            'path': '$path/$key',
          },
        )
        .toList(growable: false);
    if (children.isNotEmpty ||
        files.keys.any((key) => key.startsWith(prefix))) {
      return TestHttpResponse(200, jsonBody(children));
    }
    return const TestHttpResponse(404, '{}');
  }

  TestHttpResponse _createTree(RequestOptions request) {
    if (treesBeforeReplication > 0) {
      treesBeforeReplication--;
      return _unknownObject;
    }
    final body = _body(request);
    final baseTree = _trees[body['base_tree']];
    if (baseTree == null) return _unknownObject;
    final base = Map<String, Uint8List>.from(baseTree);
    for (final raw in body['tree'] as List) {
      final entry = raw as Map<String, dynamic>;
      final path = entry['path'] as String;
      final sha = entry['sha'];
      if (sha == null) {
        base.removeWhere((key, _) => key == path || key.startsWith('$path/'));
        continue;
      }
      final bytes = blobs[sha];
      if (bytes == null) return _unknownObject;
      base[path] = bytes;
    }
    final tree = 't${_sequence++}';
    _trees[tree] = base;
    return TestHttpResponse(201, jsonBody({'sha': tree}));
  }

  void _advanceExternal() => _advance(Map<String, Uint8List>.from(files));

  void _advance(Map<String, Uint8List> next) {
    next.values.forEach(_store);
    final parent = branch;
    final tree = 't${_sequence++}';
    final commit = 'c${_sequence++}';
    _trees[tree] = next;
    _commits[commit] = next;
    _commitTrees[commit] = tree;
    _parents[commit] = parent;
    branch = commit;
  }

  static Map<String, dynamic> _body(RequestOptions request) =>
      jsonDecode(request.data as String) as Map<String, dynamic>;

  static const _unknownObject = TestHttpResponse(
    422,
    '{"message":"GitRPC::BadObjectState"}',
  );

  static final Expando<String> _blobShas = Expando();

  static String _blobSha(Uint8List bytes) => _blobShas[bytes] ??= sha1.convert([
    ...utf8.encode('blob ${bytes.length}\u0000'),
    ...bytes,
  ]).toString();

  String _store(Uint8List bytes) {
    final sha = _blobSha(bytes);
    blobs[sha] = bytes;
    return sha;
  }

  /// Subdirectories are addressed as `<root tree>:<path>/`.
  TestHttpResponse _readTree(String treeSha) {
    final [root, ...rest] = treeSha.split(':');
    final files = _trees[root];
    if (files == null) return const TestHttpResponse(404, '{}');
    final prefix = rest.join();
    if (objectListingStatus case final status?
        when prefix.endsWith('objects/')) {
      return TestHttpResponse(status, '{"message":"Server Error"}');
    }
    final entries = <String, Map<String, Object>>{};
    for (final MapEntry(key: path, value: bytes) in files.entries) {
      if (!path.startsWith(prefix)) continue;
      final name = path.substring(prefix.length);
      final slash = name.indexOf('/');
      if (slash < 0) {
        entries[name] = {
          'path': name,
          'mode': '100644',
          'type': 'blob',
          'sha': _blobSha(bytes),
          'size': bytes.length,
        };
      } else {
        final directory = name.substring(0, slash);
        entries[directory] ??= {
          'path': directory,
          'mode': '040000',
          'type': 'tree',
          'sha': '$root:$prefix$directory/',
        };
      }
    }
    final limit = maxListedEntries ?? entries.length;
    return TestHttpResponse(
      200,
      jsonBody({
        'sha': treeSha,
        'tree': entries.values.take(limit).toList(),
        'truncated': reportsShortenedListings && entries.length > limit,
      }),
    );
  }

  @override
  void close({bool force = false}) {}
}
