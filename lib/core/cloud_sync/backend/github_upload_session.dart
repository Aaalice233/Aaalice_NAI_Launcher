import 'package:collection/collection.dart';

import 'cloud_object_locator.dart';
import 'cloud_sync_backend.dart';
import 'github_api_client.dart';

/// Collects one backup for publication. Uploaded blobs stay invisible until a
/// single commit adds all of them to the branch.
class GitHubUploadSession {
  GitHubUploadSession(this._api, this.base) : _tree = base.tree;

  // Every request rewrites the whole directory, and GitHub limits the time a
  // single request may take.
  static const _entriesPerTree = 1000;

  final GitHubApiClient _api;

  /// The branch state that the commit will follow.
  final GitHubTreeBase base;
  final Map<String, String> _stagedBlobs = {};
  final Set<String> _absentPaths = {};
  String _tree;

  /// Whether [path] is known to be new, so that it needs no lookup.
  bool isAbsent(String path) => _absentPaths.contains(path);

  void expectAbsent(Iterable<String> paths) => _absentPaths.addAll(paths);

  void stage(String path, String blobSha) => _stagedBlobs[path] = blobSha;

  /// Stages files that an interrupted upload stored without a commit, and
  /// returns the names that need no upload. GitHub refuses trees with unknown
  /// blobs; as far as the result can be listed, it is compared as well.
  Future<Set<String>> adopt(
    String directory,
    Map<String, GitHubTreeEntry> files,
  ) async {
    if (files.isEmpty) return const {};
    var tree = _tree;
    var mayBeLate = true;
    final adopted = <String, GitHubTreeEntry>{};
    for (final batch in files.entries.slices(_entriesPerTree)) {
      Future<String> addBatch() => _api.createTree(
        baseTree: tree,
        entries: [
          for (final MapEntry(key: name, value: file) in batch)
            _fileEntry('$directory/$name', file.sha),
        ],
      );
      try {
        tree = await (mayBeLate ? _api.afterReplication(addBatch) : addBatch());
        adopted.addEntries(batch);
      } on CloudBackendException catch (error) {
        if (!GitHubApiClient.isUnknownObject(error)) rethrow;
        // Whatever is missing now is gone for good, not late.
        mayBeLate = false;
      }
    }
    if (adopted.isEmpty || await _contradicts(tree, directory, adopted)) {
      return const {};
    }
    _tree = tree;
    return adopted.keys.toSet();
  }

  /// Whether listing [directory] of [tree] shows anything other than [files].
  Future<bool> _contradicts(
    String tree,
    String directory,
    Map<String, GitHubTreeEntry> files,
  ) async {
    try {
      final listing = await _api.afterReplication(() async {
        final treeSha = await _api.findDirectory(tree, directory);
        return treeSha == null
            ? const GitHubDirectory({}, isComplete: true)
            : await _api.readDirectory(treeSha, where: files.containsKey);
      });
      return files.entries.any((file) {
        final stored = listing.entries[file.key];
        if (stored == null) return listing.isComplete;
        return stored.sha != file.value.sha || stored.size != file.value.size;
      });
    } on CloudBackendException catch (error) {
      if (!affectsOnlyListings(error)) rethrow;
      return false;
    }
  }

  Future<String> commit(String message) async {
    for (final batch in _stagedBlobs.entries.slices(_entriesPerTree)) {
      _tree = await _api.afterReplication(
        () => _api.createTree(
          baseTree: _tree,
          entries: [
            for (final MapEntry(key: path, value: sha) in batch)
              _fileEntry(path, sha),
          ],
        ),
      );
    }
    return _api.commitTree(parent: base.commit, tree: _tree, message: message);
  }

  static Map<String, Object?> _fileEntry(String path, String blobSha) => {
    'path': path,
    'mode': '100644',
    'type': 'blob',
    'sha': blobSha,
  };
}
