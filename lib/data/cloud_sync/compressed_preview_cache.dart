import 'dart:io';

import '../../core/cloud_sync/data_source.dart';
import '../../core/cloud_sync/models.dart';
import 'best_effort_json_file.dart';
import 'tag_library_thumbnail_compressor.dart';
import 'verified_blob_store.dart';

/// Without a [compressed] result nobody could decode the original.
typedef _KnownPreview = ({String stamp, BlobIdentity? compressed});

/// Remembers what every original was compressed to, so that it is neither read
/// nor compressed again until it changes. The content itself is kept among the
/// blobs of the backup. Losing any of it only costs time.
class CompressedPreviewCache {
  CompressedPreviewCache(
    Directory root,
    this._blobs, {
    this.decoder = TagLibraryThumbnailCompressor.decoder,
  }) : _file = BestEffortJsonFile(
        File('${root.path}/compressed-previews.json'),
        'list of compressed previews',
      );

  static const _version = 2;

  /// How many results may be lost when the app is killed.
  static const _saveInterval = 16;

  /// Another one may read what this one could not.
  final String decoder;
  final VerifiedBlobStore _blobs;
  final BestEffortJsonFile _file;
  late final Future<Map<String, _KnownPreview>> _previews = _load();
  Future<void> _saves = Future.value();
  int _unsaved = 0;

  /// What the original at [path] was compressed to while it had this [stamp].
  Future<CloudSyncPayload?> find(String path, String stamp) async {
    final preview = (await _previews)[path];
    final compressed = preview?.stamp == stamp ? preview?.compressed : null;
    if (compressed == null) return null;
    try {
      return await _blobs.open(compressed);
    } on CloudFormatException {
      return null;
    }
  }

  /// Whether the original at [path] could not be decoded while it had this
  /// [stamp].
  Future<bool> isDamaged(String path, String stamp) async =>
      (await _previews)[path] == (stamp: stamp, compressed: null);

  Future<void> addDamaged(String path, String stamp) =>
      _remember(path, (stamp: stamp, compressed: null));

  /// Without a [stamp] the result only serves this backup.
  Future<CloudSyncPayload> add(
    String path,
    String? stamp,
    List<int> compressed,
  ) async {
    final payload = await _blobs.putBytes(compressed);
    if (stamp != null) {
      await _remember(path, (
        stamp: stamp,
        compressed: (length: payload.length, sha256: payload.sha256),
      ));
    }
    return payload;
  }

  Future<void> _remember(String path, _KnownPreview preview) async {
    (await _previews)[path] = preview;
    if (++_unsaved >= _saveInterval) await save();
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
        'decoder': decoder,
        'previews': {
          for (final MapEntry(key: path, value: preview)
              in (await _previews).entries)
            path: [
              preview.stamp,
              if (preview.compressed case (:final length, :final sha256)) ...[
                length,
                sha256,
              ],
            ],
        },
      });
    });
  }

  Future<Map<String, _KnownPreview>> _load() async =>
      await _file.read((content) {
        final json = strictJsonMap(content, const {
          'version',
          'decoder',
          'previews',
        });
        if (json['version'] != _version) return null;
        final retriesDamaged = json['decoder'] != decoder;
        final known = <String, _KnownPreview>{};
        for (final MapEntry(key: path, :value)
            in (json['previews']! as Map<String, Object?>).entries) {
          switch (value) {
            case [final String stamp, final int length, final String sha256]:
              known[path] = (
                stamp: stamp,
                compressed: (length: length, sha256: sha256),
              );
            case [final String stamp]:
              if (retriesDamaged) continue;
              known[path] = (stamp: stamp, compressed: null);
            default:
              throw const CloudFormatException('invalid compressed preview');
          }
        }
        return known;
      }) ??
      {};
}
