import 'dart:convert';
import 'dart:io';

import '../../core/cloud_sync/data_source.dart';
import '../../core/cloud_sync/models.dart';
import 'best_effort_json_file.dart';
import 'cloud_sync_operation_storage.dart';
import 'portable_sync_record.dart';

/// Keeps the previews of a merge and of restores until they are confirmed.
class CloudSyncPreviewStorage implements CloudSyncPreviewStore {
  const CloudSyncPreviewStorage(this._root, this._operations);

  final Directory _root;
  final CloudSyncOperationStorage _operations;

  Directory get _syncPreview => Directory('${_root.path}/previews/sync');
  Directory _restorePreview(String id) {
    _validatePreviewId(id);
    return Directory('${_root.path}/previews/restore/$id');
  }

  @override
  Future<void> saveSyncPreview(CloudSyncPreparedPreview preview) =>
      _exclusivePreview(() => _saveSyncPreview(preview));

  Future<void> _saveSyncPreview(CloudSyncPreparedPreview preview) async {
    final root = _syncPreview;
    final metadata = File('${root.path}/preview.json');
    if (await metadata.exists()) await metadata.delete();
    final remote = preview.remote;
    final remoteDirectory = Directory('${root.path}/remote');
    if (remote == null && await remoteDirectory.exists()) {
      await remoteDirectory.delete(recursive: true);
    }
    await _operations.writeSnapshots([
      (Directory('${root.path}/local'), (id: null, data: preview.local)),
      (Directory('${root.path}/base'), (id: null, data: preview.base)),
      if (remote != null) (remoteDirectory, (id: null, data: remote)),
    ]);
    await _writePreviewMetadata(metadata, {
      'version': 1,
      'remoteRevision': preview.remoteRevision,
      'remoteHead': preview.remoteHead == null
          ? null
          : base64Encode(preview.remoteHead!.encode()),
      'hasRemote': remote != null,
    });
  }

  @override
  Future<CloudSyncPreparedPreview?> readSyncPreview() =>
      _exclusivePreview(_readSyncPreview);

  Future<CloudSyncPreparedPreview?> _readSyncPreview() async {
    final root = _syncPreview;
    final metadata = await _readPreviewMetadata(
      File('${root.path}/preview.json'),
    );
    if (metadata == null) return null;
    if (metadata.keys.toSet().difference({
          'version',
          'remoteRevision',
          'remoteHead',
          'hasRemote',
        }).isNotEmpty ||
        metadata['version'] != 1 ||
        metadata['remoteRevision'] is! String? ||
        metadata['remoteHead'] is! String? ||
        metadata['hasRemote'] is! bool) {
      throw const CloudFormatException('invalid sync preview metadata');
    }
    final hasRemote = metadata['hasRemote'] as bool;
    final headText = metadata['remoteHead'] as String?;
    final head = headText == null
        ? null
        : SnapshotHead.decode(base64Decode(headText));
    if (hasRemote != (head != null)) {
      throw const CloudFormatException('invalid sync preview remote state');
    }
    final local = await _operations.readSnapshot(
      Directory('${root.path}/local'),
    );
    final base = await _operations.readSnapshot(Directory('${root.path}/base'));
    final remote = hasRemote
        ? await _operations.readSnapshot(Directory('${root.path}/remote'))
        : null;
    if (local == null || base == null || (hasRemote && remote == null)) {
      throw const CloudFormatException('sync preview descriptor is missing');
    }
    return CloudSyncPreparedPreview(
      local: local,
      base: base,
      remoteRevision: metadata['remoteRevision'] as String?,
      remoteHead: head,
      remote: remote,
    );
  }

  @override
  Future<void> deleteSyncPreview() => _exclusivePreview(_deleteSyncPreview);

  Future<void> _deleteSyncPreview() async {
    if (await _syncPreview.exists()) {
      await _syncPreview.delete(recursive: true);
    }
  }

  /// [damaged] holds the local records whose file nobody can read, by cloud id.
  /// Nothing in the snapshot itself tells them from the others.
  @override
  Future<void> saveRestorePreview(
    String snapshotId,
    CloudSyncPreparedRestore preview, {
    Map<String, PortableSyncRecord> damaged = const {},
  }) => _exclusivePreview(
    () => _saveRestorePreview(snapshotId, preview, damaged),
  );

  Future<void> _saveRestorePreview(
    String snapshotId,
    CloudSyncPreparedRestore preview,
    Map<String, PortableSyncRecord> damaged,
  ) async {
    final root = _restorePreview(snapshotId);
    final metadata = File('${root.path}/preview.json');
    if (await metadata.exists()) await metadata.delete();
    await _operations.writeSnapshots([
      (Directory('${root.path}/local'), (id: null, data: preview.local)),
      (Directory('${root.path}/target'), (id: null, data: preview.target)),
    ]);
    await _damagedRecords(snapshotId).write({
      for (final MapEntry(key: id, value: record) in damaged.entries)
        id: {
          'adapterId': record.adapterId,
          'id': record.id,
          'kind': record.kind,
          'data': record.data,
          'damagedResource': record.damagedResource,
        },
    });
    await _writePreviewMetadata(metadata, {
      'version': 2,
      'snapshotId': snapshotId,
      'remoteRevision': preview.remoteRevision,
    });
  }

  /// Without this list the restore merely leaves the damaged files alone.
  BestEffortJsonFile _damagedRecords(String snapshotId) => BestEffortJsonFile(
    File('${_restorePreview(snapshotId).path}/damaged.json'),
    'list of damaged files',
  );

  Future<Map<String, PortableSyncRecord>> readDamagedRecords(
    String snapshotId,
  ) async =>
      await _damagedRecords(snapshotId).read(
        (content) => {
          for (final MapEntry(key: id, :value)
              in (content! as Map<String, Object?>).entries)
            id: switch (value) {
              {
                'adapterId': final String adapterId,
                'id': final String portableId,
                'kind': final String kind,
                'data': final Map<String, Object?> data,
                'damagedResource': final String damagedResource,
              } =>
                PortableSyncRecord(
                  adapterId: adapterId,
                  id: portableId,
                  kind: kind,
                  data: data,
                  damagedResource: damagedResource,
                ),
              _ => throw const CloudFormatException('invalid damaged record'),
            },
        },
      ) ??
      const {};

  @override
  Future<CloudSyncPreparedRestore?> readRestorePreview(String snapshotId) =>
      _exclusivePreview(() => _readRestorePreview(snapshotId));

  Future<CloudSyncPreparedRestore?> _readRestorePreview(
    String snapshotId,
  ) async {
    final root = _restorePreview(snapshotId);
    final metadata = await _readPreviewMetadata(
      File('${root.path}/preview.json'),
    );
    if (metadata == null) return null;
    if (metadata.keys.toSet().difference({
          'version',
          'snapshotId',
          'remoteRevision',
        }).isNotEmpty ||
        metadata.keys.length != 3 ||
        metadata['version'] != 2 ||
        metadata['snapshotId'] != snapshotId ||
        (metadata['remoteRevision'] != null &&
            metadata['remoteRevision'] is! String)) {
      throw const CloudFormatException('invalid restore preview metadata');
    }
    final local = await _operations.readSnapshot(
      Directory('${root.path}/local'),
    );
    final target = await _operations.readSnapshot(
      Directory('${root.path}/target'),
    );
    if (local == null || target == null) {
      throw const CloudFormatException('restore preview descriptor is missing');
    }
    return CloudSyncPreparedRestore(
      local: local,
      target: target,
      remoteRevision: metadata['remoteRevision'] as String?,
    );
  }

  @override
  Future<void> deleteRestorePreviews() =>
      _exclusivePreview(_deleteRestorePreviews);

  Future<void> _deleteRestorePreviews() async {
    final root = Directory('${_root.path}/previews/restore');
    if (await root.exists()) await root.delete(recursive: true);
  }

  Future<void> _writePreviewMetadata(
    File destination,
    Map<String, Object?> value,
  ) async {
    await destination.parent.create(recursive: true);
    final temporary = File('${destination.path}.tmp');
    if (await temporary.exists()) await temporary.delete();
    await temporary.writeAsString(jsonEncode(value), flush: true);
    await temporary.rename(destination.path);
  }

  Future<Map<String, dynamic>?> _readPreviewMetadata(File file) async {
    if (!await file.exists()) return null;
    if (await file.length() > 64 * 1024) {
      throw const CloudFormatException('preview metadata is too large');
    }
    final value = jsonDecode(await file.readAsString());
    if (value is! Map<String, dynamic>) {
      throw const CloudFormatException('invalid preview metadata');
    }
    return value;
  }

  Future<T> _exclusivePreview<T>(Future<T> Function() action) =>
      _operations.runExclusiveMutation(action);

  void _validatePreviewId(String value) {
    if (!RegExp(r'^[A-Za-z0-9._-]{1,200}$').hasMatch(value)) {
      throw const CloudFormatException('invalid preview snapshot id');
    }
  }
}
