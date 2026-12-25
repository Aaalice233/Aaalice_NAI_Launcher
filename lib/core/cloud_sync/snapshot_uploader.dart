import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;

import 'backend/cloud_sync_backend.dart';
import 'bounded_transfer_scheduler.dart';
import 'data_source.dart';
import 'journal.dart';
import 'models.dart';
import 'operation.dart';
import 'snapshot_layout.dart';
import 'snapshot_transfer.dart';
import 'snapshot_upload_plan.dart';
import 'sync_types.dart';
import 'telemetry.dart';
import 'telemetry_log.dart';
import 'verified_object_log.dart';

typedef JournalCheckpoint = Future<void> Function(SyncJournal journal);

class SnapshotUploader {
  const SnapshotUploader({
    required this.backend,
    required this.dataSource,
    required this.now,
    this.transferLimits,
  });

  final CloudSyncBackend backend;
  final CloudSyncDataSource dataSource;
  final DateTime Function() now;
  final CloudTransferLimits? transferLimits;

  CloudTransferLimits get _transferLimits =>
      transferLimits ?? cloudTransferPlatformLimits;

  /// Publishes [snapshot] for an operation that [journal] has just prepared.
  Future<SyncJournal> upload({
    required SyncJournal journal,
    required CloudSyncSnapshotData snapshot,
    required OperationToken token,
    required JournalCheckpoint checkpoint,
    SyncProgressCallback? onProgress,
  }) async {
    var current = journal;
    final proofs = VerifiedObjectLog.connect(backend, dataSource);
    final plan = await SnapshotUploadPlan.prepare(
      dataSource: dataSource,
      snapshot: snapshot,
      snapshotId: current.snapshotId,
      previousLayout: await _previousLayout(journal, proofs, token),
      now: now,
      token: token,
    );
    final manifestBytes = plan.manifestBytes;
    final manifestSha = hashes.sha256.convert(manifestBytes).toString();

    final existing = await _findExistingObjects(
      plan.payloads,
      proofs,
      token,
      onProgress,
    );
    final progress = _UploadProgress(plan, existing, onProgress);
    if (existing.length < plan.payloads.length) {
      current = current.copyWith(
        phase: JournalPhase.uploadingObjects,
        now: now(),
      );
      await checkpoint(current);
    }
    await _uploadObjects(plan.payloads, existing, proofs, token, progress);
    await proofs?.compact(plan.payloads.keys.toSet());

    current = current.copyWith(
      phase: JournalPhase.uploadingManifest,
      manifestSha256: manifestSha,
      now: now(),
    );
    await checkpoint(current);
    await token.checkpoint();
    await backend.putSnapshotManifest(
      current.snapshotId,
      Uint8List.fromList(manifestBytes),
      sha256: manifestSha,
      payloadVerified: true,
    );
    progress.completed(current.snapshotId, manifestBytes.length);

    final head = SnapshotHead(
      version: plan.version,
      snapshotId: current.snapshotId,
      manifestSha256: manifestSha,
      updatedAt: now().toUtc(),
    );
    current = current.copyWith(phase: JournalPhase.committingHead, now: now());
    await checkpoint(current);
    progress.report(SyncPhase.committing);
    await token.checkpoint();
    final remote = await backend.readHead();
    // Throws for a HEAD of a newer release, which must not be replaced.
    if (remote != null) SnapshotHead.tryDecode(remote.bytes);
    if (remote?.revision != current.expectedRevision) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        'Remote HEAD advanced while uploading the snapshot.',
      );
    }
    await backend.commitHead(
      Uint8List.fromList(head.encode()),
      expectedRevision: current.expectedRevision,
    );
    return _checkpointCommitted(current, token, checkpoint);
  }

  /// The division of the last known backup. This device does not have it yet
  /// when an earlier release or another device published that backup.
  Future<SnapshotLayout> _previousLayout(
    SyncJournal journal,
    VerifiedObjectLog? proofs,
    OperationToken token,
  ) async {
    if (dataSource case final CloudSyncLayoutStore store) {
      final stored = await store.readLayout();
      if (journal.expectedRevision == null) {
        return stored?.withoutSingles() ?? const SnapshotLayout();
      }
      return stored ??
          await _publishedLayout(token) ??
          // Images that were checked by themselves are stored that way.
          SnapshotLayout(singles: {...?(await proofs?.load())?.keys});
    }
    return const SnapshotLayout();
  }

  /// Null when the published backup is damaged, which must not block the upload
  /// that replaces it.
  Future<SnapshotLayout?> _publishedLayout(OperationToken token) async {
    try {
      final head = await backend.readHead();
      if (head == null) return const SnapshotLayout();
      final manifest = await CloudSnapshotTransfer(
        backend: backend,
        dataSource: dataSource,
        transferLimits: transferLimits,
      ).readPublishedManifest(SnapshotHead.decode(head.bytes), token);
      return SnapshotLayout.of(manifest, pageStarts: manifest.pageStarts);
    } on Exception catch (error) {
      if (_isOutage(error)) rethrow;
      logCloudSyncMetrics(
        'Unable to read how the published backup is divided: '
        'type=${error.runtimeType}',
      );
      return null;
    }
  }

  /// Whether reading may succeed later, as opposed to a file that the service
  /// cannot hand out. Giving up on it too early uploads every image again.
  static bool _isOutage(Exception error) => switch (error) {
    OperationCancelledException() => true,
    CloudBackendException(statusCode: 503) => true,
    CloudBackendException(:final kind, :final statusCode) => switch (kind) {
      CloudBackendErrorKind.authentication ||
      CloudBackendErrorKind.authorization ||
      CloudBackendErrorKind.rateLimited => true,
      CloudBackendErrorKind.network => (statusCode ?? 0) < 500,
      _ => false,
    },
    _ => false,
  };

  Future<Set<String>> _findExistingObjects(
    Map<String, CloudSyncPayload> payloads,
    VerifiedObjectLog? proofs,
    OperationToken token,
    SyncProgressCallback? onProgress,
  ) async {
    if (backend case final CloudObjectInventoryBackend inventory) {
      final trustedRevisions = await proofs?.load() ?? const {};
      try {
        final result = await inventory.findExistingObjects(
          {for (final entry in payloads.entries) entry.key: entry.value.length},
          trustedRevisions: trustedRevisions,
          token: token,
          onProgress: (progress) {
            proofs?.checkIn(payloads.keys);
            onProgress?.call(
              SyncProgress(
                phase: SyncPhase.verifying,
                objectsCompleted: progress.objectsCompleted,
                objectsTotal: progress.objectsTotal,
                bytesCompleted: progress.bytesCompleted,
                bytesTotal: progress.bytesTotal,
              ),
            );
          },
        );
        if (result.any((id) => !payloads.containsKey(id))) {
          throw const CloudFormatException(
            'backend inventory returned an unknown object',
          );
        }
        return result.existingObjectIds;
      } finally {
        await proofs?.addAll(payloads.keys);
      }
    }
    return const {};
  }

  Future<void> _uploadObjects(
    Map<String, CloudSyncPayload> payloads,
    Set<String> existing,
    VerifiedObjectLog? proofs,
    OperationToken token,
    _UploadProgress progress,
  ) async {
    final scheduler = BoundedTransferScheduler(
      maxConcurrentItems: _uploadConcurrency,
      maxBytesInFlight: _transferLimits.maxBytesInFlight,
    );
    try {
      await scheduler.run<String, void>(
        items: [
          for (final entry in payloads.entries)
            if (!existing.contains(entry.key))
              BoundedTransferItem(value: entry.key, bytes: entry.value.length),
        ],
        token: token,
        transfer: (objectId) async {
          final payload = payloads[objectId]!;
          await _uploadObject(objectId, payload);
          progress.completed(objectId, payload.length);
          await proofs?.add(objectId);
        },
      );
    } finally {
      await proofs?.flush();
    }
  }

  Future<void> _uploadObject(String objectId, CloudSyncPayload payload) async {
    if (backend is! CloudObjectInventoryBackend) {
      final existing = await backend.readObject(objectId);
      if (existing != null) {
        _verifyObject(objectId, payload.length, existing.bytes);
        return;
      }
    }
    final bytes = await _readPayloadForUpload(payload);
    await backend.putObject(
      objectId,
      bytes,
      sha256: objectId,
      payloadVerified: true,
    );
  }

  Future<Uint8List> _readPayloadForUpload(CloudSyncPayload payload) async {
    final builder = BytesBuilder(copy: false);
    var length = 0;
    await for (final chunk in payload.readStream()) {
      length += chunk.length;
      if (length > payload.length) {
        throw const CloudFormatException('record payload length mismatch');
      }
      builder.add(chunk);
    }
    if (length != payload.length) {
      throw const CloudFormatException('record payload length mismatch');
    }
    final bytes = builder.takeBytes();
    if (payload is! VerifiedCloudSyncPayload) {
      CloudSyncTelemetry.recordHashPass();
    }
    if (payload is! VerifiedCloudSyncPayload &&
        hashes.sha256.convert(bytes).toString() != payload.sha256) {
      throw const CloudFormatException('record payload checksum mismatch');
    }
    return bytes;
  }

  void _verifyObject(String objectId, int size, List<int> bytes) {
    if (bytes.length != size ||
        hashes.sha256.convert(bytes).toString() != objectId) {
      throw CloudFormatException(
        'object $objectId failed size or SHA-256 validation',
      );
    }
  }

  int get _uploadConcurrency {
    final requested = backend is ConcurrentCloudObjectUploadBackend
        ? (backend as ConcurrentCloudObjectUploadBackend)
              .maxConcurrentObjectUploads
        : 1;
    return requested.clamp(1, _transferLimits.maxConcurrentItems);
  }

  Future<SyncJournal> _checkpointCommitted(
    SyncJournal current,
    OperationToken token,
    JournalCheckpoint checkpoint,
  ) async {
    var committed = current;
    // Local writes are recorded as started by whoever performs them.
    if (!current.appliesLocally) {
      committed = current.copyWith(phase: JournalPhase.savingBase, now: now());
      await checkpoint(committed);
    }
    await token.checkpoint();
    return committed;
  }
}

class _UploadProgress {
  _UploadProgress(SnapshotUploadPlan plan, Set<String> existing, this._report)
    : _reused = existing.length,
      _objectsTotal = plan.payloads.length + 1,
      _bytesTotal = plan.payloads.values.fold(
        plan.manifestBytes.length,
        (sum, payload) => sum + payload.length,
      ),
      _objectsCompleted = existing.length,
      _bytesCompleted = existing.fold(
        0,
        (sum, id) => sum + plan.payloads[id]!.length,
      ) {
    if (_reused > 0) {
      _report?.call(
        SyncProgress(
          phase: SyncPhase.reusing,
          objectsCompleted: _reused,
          objectsTotal: plan.payloads.length,
          objectsReused: _reused,
        ),
      );
    }
    report(SyncPhase.uploading);
  }

  final SyncProgressCallback? _report;
  final int _reused;
  final int _objectsTotal;
  final int _bytesTotal;
  int _objectsCompleted;
  int _bytesCompleted;

  void completed(String objectId, int bytes) {
    _objectsCompleted++;
    _bytesCompleted += bytes;
    report(SyncPhase.uploading, objectId: objectId);
  }

  void report(SyncPhase phase, {String? objectId}) => _report?.call(
    SyncProgress(
      phase: phase,
      objectId: objectId,
      objectsCompleted: _objectsCompleted,
      objectsTotal: _objectsTotal,
      bytesCompleted: _bytesCompleted,
      bytesTotal: _bytesTotal,
      objectsReused: _reused,
    ),
  );
}
