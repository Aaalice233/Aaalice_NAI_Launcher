import 'dart:io';

import '../../core/cloud_sync/data_source.dart';
import '../../core/cloud_sync/models.dart';
import 'best_effort_json_file.dart';
import 'verified_blob_store.dart';

typedef _CompressedPreview = ({String stamp, int length, String sha256});

/// Remembers what every original was compressed to, so that it is neither read
/// nor compressed again until it changes. The content itself is kept among the
/// blobs of the backup. Losing any of it only costs time.
class CompressedPreviewCache {
  CompressedPreviewCache(Directory root, this._blobs)
    : _file = BestEffortJsonFile(
        File('${root.path}/compressed-previews.json'),
        'list of compressed previews',
      );

  static const _version = 1;

  /// How many results may be lost when the app is killed.
  static const _saveInterval = 16;

  final VerifiedBlobStore _blobs;
  final BestEffortJsonFile _file;
  late final Future<Map<String, _CompressedPreview>> _previews = _load();
  Future<void> _saves = Future.value();
  int _unsaved = 0;

  /// What the original at [path] was compressed to while it had this [stamp].
  Future<CloudSyncPayload?> find(String path, String stamp) async {
    final preview = (await _previews)[path];
    if (preview == null || preview.stamp != stamp) return null;
    try {
      return await _blobs.open((
        length: preview.length,
        sha256: preview.sha256,
      ));
    } on CloudFormatException {
      return null;
    }
  }

  /// Without a [stamp] the result only serves this backup.
  Future<CloudSyncPayload> add(
    String path,
    String? stamp,
    List<int> compressed,
  ) async {
    final payload = await _blobs.putBytes(compressed);
    if (stamp == null) return payload;
    (await _previews)[path] = (
      stamp: stamp,
      length: payload.length,
      sha256: payload.sha256,
    );
    if (++_unsaved >= _saveInterval) await save();
    return payload;
  }

  /// Forgets originals that are not among [paths].
  Future<void> retain(Set<String> paths) async {
    final previews = await _previews;
    final before = previews.length;
    previews.removeWhere((path, _) => !paths.contains(path));
    _unsaved += before - previews.length;
  }

  Future<void> save() {
    if (_unsaved == 0) return _saves;
    _unsaved = 0;
    return _saves = _saves.then((_) async {
      await _file.write({
        'version': _version,
        'previews': {
          for (final MapEntry(key: path, value: preview)
              in (await _previews).entries)
            path: [preview.stamp, preview.length, preview.sha256],
        },
      });
    });
  }

  Future<Map<String, _CompressedPreview>> _load() async =>
      await _file.read((content) {
        final json = strictJsonMap(content, const {'version', 'previews'});
        if (json['version'] != _version) return null;
        return {
          for (final MapEntry(key: path, value: [stamp, length, sha256])
              in (json['previews']! as Map<String, Object?>)
                  .cast<String, List<Object?>>()
                  .entries)
            path: (
              stamp: stamp! as String,
              length: length! as int,
              sha256: sha256! as String,
            ),
        };
      }) ??
      {};
}
