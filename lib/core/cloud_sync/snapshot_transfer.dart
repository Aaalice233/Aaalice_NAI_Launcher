import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;

import 'backend/cloud_sync_backend.dart';
import 'bounded_transfer_scheduler.dart';
import 'data_source.dart';
import 'item_batches.dart';
import 'models.dart';
import 'operation.dart';
import 'snapshot_layout.dart';
import 'sync_types.dart';
import 'telemetry.dart';
import 'verified_object_log.dart';

class CloudSnapshotTransfer {
  const CloudSnapshotTransfer({
    required this.backend,
    required this.dataSource,
    this.transferLimits,
  });

  final CloudSyncBackend backend;
  final CloudSyncDataSource dataSource;
  final CloudTransferLimits? transferLimits;

  CloudTransferLimits get _transferLimits =>
      transferLimits ?? cloudTransferPlatformLimits;

  Future<CloudSyncSnapshotData> downloadHead(
    SnapshotHead head,
    OperationToken token,
    SyncProgressCallback? onProgress,
  ) async {
    final manifest = await readPublishedManifest(head, token);
    final snapshot = await downloadManifest(manifest, token, onProgress);
    if (dataSource case final CloudSyncLayoutStore store) {
      await store.writeLayout(
        SnapshotLayout.of(manifest, pageStarts: manifest.pageStarts),
      );
    }
    return snapshot;
  }

  Future<CloudSyncSnapshotData> downloadId(
    String snapshotId,
    OperationToken token,
    SyncProgressCallback? onProgress,
  ) async => downloadManifest(
    await _resolveManifest(snapshotId, await _readManifest(snapshotId), token),
    token,
    onProgress,
  );

  /// The manifest that [head] refers to, in exactly the form it was published.
  Future<SnapshotManifest> readPublishedManifest(
    SnapshotHead head,
    OperationToken token,
  ) async {
    final bytes = await _readManifest(head.snapshotId);
    head.verifyManifest(bytes);
    return _resolveManifest(head.snapshotId, bytes, token);
  }

  Future<Uint8List> _readManifest(String snapshotId) async {
    final read = await backend.readSnapshotManifest(snapshotId);
    if (read == null) {
      throw const CloudFormatException('snapshot manifest is missing');
    }
    return read.bytes;
  }

  Future<CloudSyncSnapshotData> downloadManifest(
    SnapshotManifest manifest,
    OperationToken token,
    SyncProgressCallback? onProgress,
  ) async {
    final sizes = {
      for (final ref in manifest.records)
        if (!ref.deleted) ref.objectId!: ref.size!,
    };
    final transfers = _transfersOf(manifest, sizes);
    final total = transfers.fold<int>(0, (sum, item) => sum + item.bytes);
    var bytesCompleted = 0;
    var objectsCompleted = 0;
    onProgress?.call(
      SyncProgress(
        phase: SyncPhase.downloading,
        objectsTotal: transfers.length,
        bytesTotal: total,
      ),
    );

    final objects = <String, _DownloadedObject>{};
    final proofs = VerifiedObjectLog.connect(backend, dataSource);
    try {
      await _scheduler.run<_Transfer, void>(
        items: [
          for (final item in transfers)
            BoundedTransferItem(value: item, bytes: item.bytes),
        ],
        token: token,
        transfer: (item) async {
          objects.addAll(await _readMembers(item, sizes, token, proofs));
          bytesCompleted += item.bytes;
          objectsCompleted++;
          onProgress?.call(
            SyncProgress(
              phase: SyncPhase.downloading,
              objectId: item.objectId,
              objectsCompleted: objectsCompleted,
              objectsTotal: transfers.length,
              bytesCompleted: bytesCompleted,
              bytesTotal: total,
            ),
          );
        },
      );
    } finally {
      await proofs?.flush();
    }
    onProgress?.call(
      SyncProgress(
        phase: SyncPhase.verifying,
        objectsCompleted: transfers.length,
        objectsTotal: transfers.length,
        bytesCompleted: total,
        bytesTotal: total,
      ),
    );
    return _buildSnapshot(manifest, objects);
  }

  static List<_Transfer> _transfersOf(
    SnapshotManifest manifest,
    Map<String, int> sizes,
  ) {
    final packed = {for (final members in manifest.packs.values) ...members};
    return [
      for (final MapEntry(key: packId, value: members)
          in manifest.packs.entries)
        (
          objectId: packId,
          members: members,
          bytes: members.fold(0, (sum, id) => sum + sizes[id]!),
        ),
      for (final MapEntry(key: id, value: size) in sizes.entries)
        if (!packed.contains(id)) (objectId: id, members: [id], bytes: size),
    ];
  }

  /// Returns the objects that travel together. A pack is only downloaded when
  /// one of its members is not here yet, and is not kept itself.
  Future<Map<String, _DownloadedObject>> _readMembers(
    _Transfer transfer,
    Map<String, int> sizes,
    OperationToken token,
    VerifiedObjectLog? proofs,
  ) async {
    final objects = <String, _DownloadedObject>{};
    await mapInBatches(transfer.members, (id) async {
      final local = await _resolveLocally(id, sizes[id]!);
      if (local != null) objects[id] = local;
    }, token: token);
    if (objects.length == transfer.members.length) return objects;

    await token.checkpoint();
    final read = await backend.readObject(transfer.objectId);
    if (read == null) {
      throw CloudFormatException('object ${transfer.objectId} is missing');
    }
    await proofs?.add(transfer.objectId);
    if (read.bytes.length != transfer.bytes) {
      throw CloudFormatException(
        'object ${transfer.objectId} failed size or SHA-256 validation',
      );
    }
    final missing = <String, Uint8List>{};
    var offset = 0;
    for (final id in transfer.members) {
      final end = offset + sizes[id]!;
      if (!objects.containsKey(id)) {
        missing[id] = Uint8List.sublistView(read.bytes, offset, end);
      }
      offset = end;
    }
    await mapInBatches(missing.entries, (entry) async {
      final MapEntry(key: id, value: bytes) = entry;
      objects[id] = await _materializeObject(id, bytes.length, bytes);
    }, token: token);
    return objects;
  }

  Future<_DownloadedObject?> _resolveLocally(String id, int size) async {
    if (dataSource case final CloudSyncLocalPayloadResolver resolver) {
      final payload = await resolver.resolveLocalPayload(
        expectedLength: size,
        expectedSha256: id,
      );
      if (payload != null) {
        _verifyPayloadIdentity(payload, id, size);
        return _DownloadedObject(payload: payload, bytes: null);
      }
    }
    return null;
  }

  Future<_DownloadedObject> _materializeObject(
    String id,
    int size,
    Uint8List bytes,
  ) async {
    if (dataSource case final CloudSyncPayloadMaterializer materializer) {
      final payload = await materializer.materializeRemotePayload(
        bytes,
        expectedLength: size,
        expectedSha256: id,
      );
      _verifyPayloadIdentity(payload, id, size);
      return _DownloadedObject(payload: payload, bytes: null);
    }
    CloudSyncTelemetry.recordHashPass();
    if (bytes.length != size || hashes.sha256.convert(bytes).toString() != id) {
      throw CloudFormatException(
        'object $id failed size or SHA-256 validation',
      );
    }
    return _DownloadedObject(payload: null, bytes: bytes);
  }

  void _verifyPayloadIdentity(CloudSyncPayload payload, String id, int size) {
    if (payload.length != size || payload.sha256 != id) {
      throw const CloudFormatException(
        'materialized payload identity mismatch',
      );
    }
  }

  CloudSyncSnapshotData _buildSnapshot(
    SnapshotManifest manifest,
    Map<String, _DownloadedObject> objects,
  ) {
    final records = <CloudSyncRecord>[];
    for (final ref in manifest.records) {
      if (ref.deleted) {
        records.add(
          CloudSyncRecord(
            id: ref.recordId,
            kind: ref.kind,
            binary: ref.binary,
            deleted: true,
            tombstoneIdentity: ref.tombstoneIdentity,
          ),
        );
      } else {
        records.add(
          CloudSyncRecord(
            id: ref.recordId,
            kind: ref.kind,
            binary: ref.binary,
            deleted: false,
            bytes: objects[ref.objectId!]!.bytes,
            payload: objects[ref.objectId!]!.payload,
          ),
        );
      }
    }
    return CloudSyncSnapshotData(records);
  }

  Future<bool> matches(
    String snapshotId,
    CloudSyncSnapshotData snapshot,
    OperationToken token,
  ) async {
    await token.checkpoint();
    final remote = await downloadId(snapshotId, token, null);
    if (remote.records.length != snapshot.records.length) return false;
    for (final entry in remote.records.entries) {
      if (snapshot.records[entry.key] != entry.value) return false;
    }
    return true;
  }

  Future<SnapshotManifest> _resolveManifest(
    String snapshotId,
    List<int> encodedManifest,
    OperationToken token,
  ) async {
    final document = SnapshotManifestDocument.decode(encodedManifest);
    if (document.snapshotId != snapshotId) {
      throw const CloudFormatException('snapshot manifest identity mismatch');
    }
    return document.resolve((pages) => _readManifestPages(pages, token));
  }

  Future<List<Uint8List>> _readManifestPages(
    List<SnapshotManifestPageRef> pages,
    OperationToken token,
  ) async {
    final read = await _scheduler.run<SnapshotManifestPageRef, Uint8List>(
      items: [
        for (final page in pages)
          BoundedTransferItem(value: page, bytes: page.size),
      ],
      token: token,
      transfer: (page) async {
        final read = await backend.readObject(page.objectId);
        if (read == null) {
          throw CloudFormatException(
            'manifest page ${page.objectId} is missing',
          );
        }
        return read.bytes;
      },
    );
    await VerifiedObjectLog.connect(
      backend,
      dataSource,
    )?.addAll([for (final page in pages) page.objectId]);
    return read;
  }

  BoundedTransferScheduler get _scheduler => BoundedTransferScheduler(
    maxConcurrentItems: _transferConcurrency,
    maxBytesInFlight: _transferLimits.maxBytesInFlight,
  );

  int get _transferConcurrency {
    final requested = backend is ConcurrentCloudObjectUploadBackend
        ? (backend as ConcurrentCloudObjectUploadBackend)
              .maxConcurrentObjectUploads
        : 4;
    return requested.clamp(1, _transferLimits.maxConcurrentItems);
  }
}

/// One remote object and the record objects it holds, in the order of its
/// bytes: every member of a pack, or just itself.
typedef _Transfer = ({String objectId, List<String> members, int bytes});

final class _DownloadedObject {
  const _DownloadedObject({required this.payload, required this.bytes});

  final CloudSyncPayload? payload;
  final Uint8List? bytes;
}
