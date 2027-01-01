import 'dart:convert';
import 'dart:math';

import 'backend/cloud_sync_backend.dart';
import 'change_review.dart';
import 'data_source.dart';
import 'journal.dart';
import 'merge.dart';
import 'models.dart';
import 'operation.dart';
import 'record_merge.dart';
import 'snapshot_transfer.dart';
import 'step_progress.dart';
import 'sync_base_repair.dart';
import 'sync_operation_runner.dart';
import 'sync_types.dart';

export 'sync_types.dart';

class SyncCoordinator {
  SyncCoordinator({
    required this.backend,
    required this.dataSource,
    required this.journalStore,
    DateTime Function()? now,
    Random? random,
  }) : _now = now ?? DateTime.now,
       _random = random ?? Random.secure();

  static const _maxPullAttempts = 3;

  final CloudSyncBackend backend;
  final CloudSyncReviewableDataSource dataSource;
  final JournalStore journalStore;
  final DateTime Function() _now;
  final Random _random;
  _PendingSyncPreview? _pendingSyncPreview;
  _PendingPull? _pendingPull;
  final Map<String, _PendingRestorePreview> _restorePreviews = {};

  CloudSnapshotTransfer get _transfer =>
      CloudSnapshotTransfer(backend: backend, dataSource: dataSource);

  SyncOperationRunner get _runner => SyncOperationRunner(
    backend: backend,
    dataSource: dataSource,
    journalStore: journalStore,
    now: _now,
  );

  SyncBaseRepair get _baseRepair =>
      SyncBaseRepair(dataSource: dataSource, transfer: _transfer);

  Future<SyncPreview> preview({
    ConflictResolver<CloudSyncRecord>? resolve,
    OperationToken? token,
    SyncProgressCallback? onProgress,
  }) async {
    final cancellation = token ?? OperationToken();
    if (!identical(OperationToken.current, cancellation)) {
      return cancellation.runInScope(
        () => preview(
          resolve: resolve,
          token: cancellation,
          onProgress: onProgress,
        ),
      );
    }
    await _baseRepair.run(cancellation, onProgress);
    final local = await _readLocal(onProgress, dataSource.captureLocal);
    final base =
        await dataSource.readBase() ?? const CloudSyncSnapshotData.empty();
    final remoteHead = await backend.readHead();
    await cancellation.checkpoint();
    if (remoteHead == null) {
      _pendingSyncPreview = _PendingSyncPreview(
        local: local,
        base: base,
        remoteRevision: null,
        remoteHead: null,
        remote: null,
      );
      await _saveSyncPreview(_pendingSyncPreview!);
      return SyncPreview(
        localSnapshot: local,
        snapshot: local,
        conflicts: const [],
        remoteRevision: null,
        remoteSnapshotId: null,
        remoteSnapshot: null,
      );
    }
    final head = SnapshotHead.decode(remoteHead.bytes);
    final remote = await _transfer.downloadHead(head, cancellation, onProgress);
    final inputs = _PendingSyncPreview(
      local: local,
      base: base,
      remoteRevision: remoteHead.revision,
      remoteHead: head,
      remote: remote,
    );
    _pendingSyncPreview = inputs;
    await _saveSyncPreview(inputs);
    final merged = await _mergePreview(inputs, resolve);
    return SyncPreview(
      localSnapshot: local,
      snapshot: merged.snapshot,
      conflicts: merged.conflicts,
      remoteRevision: remoteHead.revision,
      remoteSnapshotId: head.snapshotId,
      remoteSnapshot: remote,
    );
  }

  Future<SyncOutcome> synchronize({
    ConflictResolver<CloudSyncRecord>? resolve,
    OperationToken? token,
    SyncProgressCallback? onProgress,
  }) async {
    final cancellation = token ?? OperationToken();
    if (!identical(OperationToken.current, cancellation)) {
      return cancellation.runInScope(
        () => synchronize(
          resolve: resolve,
          token: cancellation,
          onProgress: onProgress,
        ),
      );
    }
    await recoverPending(token: cancellation, onProgress: onProgress);
    final plan = await _previewForSynchronization(
      resolve: resolve,
      token: cancellation,
      onProgress: onProgress,
    );
    if (!plan.canApply) throw DeferredSyncConflictException(plan.conflicts);
    final matches =
        plan.remoteSnapshot != null &&
        _sameSnapshot(plan.snapshot, plan.remoteSnapshot!);
    final snapshotId = matches ? plan.remoteSnapshotId! : _newId('snapshot');
    _pendingSyncPreview = null;
    final journal = await _runner.prepare(
      operationId: _newId('op'),
      operation: JournalOperation.synchronize,
      snapshotId: snapshotId,
      target: plan.snapshot,
      recoveryPoint: await _buildRecoveryPoint(
        local: plan.localSnapshot,
        target: plan.snapshot,
      ),
      expectedRevision: plan.remoteRevision,
      uploadRequired: !matches,
    );
    await _deleteSyncPreview();
    final target = await _runner.run(
      journal,
      token: cancellation,
      onProgress: onProgress,
    );
    return SyncOutcome(
      snapshotId: snapshotId,
      uploaded: !matches,
      snapshot: target,
    );
  }

  Future<SyncPreview> _previewForSynchronization({
    ConflictResolver<CloudSyncRecord>? resolve,
    required OperationToken token,
    SyncProgressCallback? onProgress,
  }) async {
    final cached = _pendingSyncPreview ?? await _readSyncPreview();
    if (cached == null) {
      return preview(resolve: resolve, token: token, onProgress: onProgress);
    }
    _pendingSyncPreview = cached;
    final remoteHead = await backend.readHead();
    if (remoteHead?.revision != cached.remoteRevision) {
      _pendingSyncPreview = null;
      await _deleteSyncPreview();
      throw const CloudPreviewStaleException();
    }
    final local = await _readLocal(onProgress, dataSource.captureLocal);
    await token.checkpoint();
    if (!_sameSnapshot(local, cached.local)) {
      _pendingSyncPreview = null;
      await _deleteSyncPreview();
      throw const CloudPreviewStaleException();
    }
    final remote = cached.remote;
    if (remote == null) {
      return SyncPreview(
        localSnapshot: local,
        snapshot: local,
        conflicts: const [],
        remoteRevision: null,
        remoteSnapshotId: null,
        remoteSnapshot: null,
      );
    }
    final merged = await _mergePreview(cached, resolve);
    return SyncPreview(
      localSnapshot: local,
      snapshot: merged.snapshot,
      conflicts: merged.conflicts,
      remoteRevision: cached.remoteRevision,
      remoteSnapshotId: cached.remoteHead!.snapshotId,
      remoteSnapshot: remote,
    );
  }

  Future<CloudRecordMergeResult> _mergePreview(
    _PendingSyncPreview inputs,
    ConflictResolver<CloudSyncRecord>? resolve,
  ) => const CloudRecordMerger().merge(
    base: inputs.base,
    local: inputs.local,
    remote: inputs.remote!,
    resolve: resolve,
    conflictCopier: dataSource is CloudSyncConflictRecordCopier
        ? dataSource as CloudSyncConflictRecordCopier
        : null,
  );

  Future<void> discardPending() async {
    await _runner.discardPending();
    _pendingSyncPreview = null;
    await _deleteSyncPreview();
    await discardReviews();
  }

  /// Forgets every pull and restore that waits to be confirmed.
  Future<void> discardReviews() async {
    _pendingPull = null;
    await _deleteRestorePreviews();
  }

  Future<void> recoverPending({
    OperationToken? token,
    SyncProgressCallback? onProgress,
  }) async {
    final cancellation = token ?? OperationToken();
    if (!identical(OperationToken.current, cancellation)) {
      return cancellation.runInScope(
        () => recoverPending(token: cancellation, onProgress: onProgress),
      );
    }
    final hasSettled = await _runner.recoverPending(
      token: cancellation,
      onProgress: onProgress,
    );
    final hasRepaired = await _baseRepair.run(cancellation, onProgress);
    if (!hasSettled && !hasRepaired) return;
    // Recovery can change the persisted base without changing local records or
    // remote HEAD. Cached merge inputs are therefore no longer trustworthy;
    // restore previews do not depend on the base.
    _pendingSyncPreview = null;
    await _deleteSyncPreview();
  }

  Future<List<SnapshotHistoryEntry>> history({
    int limit = 20,
    OperationToken? token,
  }) async {
    final cancellation = token ?? OperationToken();
    if (!identical(OperationToken.current, cancellation)) {
      return cancellation.runInScope(
        () => history(limit: limit, token: cancellation),
      );
    }
    final ids = await backend.listSnapshotIds(limit: limit);
    final entries = <SnapshotHistoryEntry>[];
    for (final id in ids) {
      await cancellation.checkpoint();
      final read = await backend.readSnapshotManifest(id);
      if (read == null) {
        throw const CloudFormatException('history manifest is missing');
      }
      final SnapshotManifestDocument manifest;
      try {
        manifest = SnapshotManifestDocument.decode(read.bytes);
      } on CloudDamagedDocumentException {
        // Its upload was interrupted, so it never became a backup.
        continue;
      }
      if (manifest.snapshotId != id) {
        throw const CloudFormatException('history manifest identity mismatch');
      }
      entries.add(
        SnapshotHistoryEntry(
          id: id,
          createdAt: manifest.createdAt,
          objectCount: manifest.liveRecordCount,
        ),
      );
    }
    return entries;
  }

  Future<CloudSyncChangeReview> previewRestore(
    String snapshotId, {
    OperationToken? token,
    SyncProgressCallback? onProgress,
  }) async {
    final cancellation = token ?? OperationToken();
    if (!identical(OperationToken.current, cancellation)) {
      return cancellation.runInScope(
        () => previewRestore(
          snapshotId,
          token: cancellation,
          onProgress: onProgress,
        ),
      );
    }
    await _baseRepair.run(cancellation, onProgress);
    final head = await backend.readHead();
    final target = await _transfer.downloadId(
      snapshotId,
      cancellation,
      onProgress,
    );
    final local = await _readLocal(onProgress, dataSource.captureLocal);
    final review = await _review(local: local, target: target);
    await _deleteRestorePreviews();
    final preview = _PendingRestorePreview(
      review: review,
      remoteRevision: head?.revision,
    );
    _restorePreviews[snapshotId] = preview;
    await _saveRestorePreview(snapshotId, preview);
    return review;
  }

  /// Makes the [accepted] changes of [previewRestore] and publishes the result.
  Future<SyncOutcome> restore(
    String oldSnapshotId, {
    required Set<String> accepted,
    OperationToken? token,
    SyncProgressCallback? onProgress,
  }) async {
    final cancellation = token ?? OperationToken();
    if (!identical(OperationToken.current, cancellation)) {
      return cancellation.runInScope(
        () => restore(
          oldSnapshotId,
          accepted: accepted,
          token: cancellation,
          onProgress: onProgress,
        ),
      );
    }
    await recoverPending(token: cancellation, onProgress: onProgress);
    final head = await backend.readHead();
    final preview =
        _restorePreviews[oldSnapshotId] ??
        await _readRestorePreview(oldSnapshotId);
    if (preview == null || preview.remoteRevision != head?.revision) {
      await _deleteRestorePreviews();
      throw const CloudPreviewStaleException();
    }
    final selection = await _readLocal(
      onProgress,
      () => dataSource.selectChanges(
        preview.review,
        accepted: accepted,
        reread: true,
      ),
    );
    final newId = _newId('snapshot');
    final journal = await _runner.prepare(
      operationId: _newId('restore'),
      operation: JournalOperation.restore,
      snapshotId: newId,
      target: selection.result,
      recoveryPoint: await _buildRecoveryPoint(
        local: selection.local,
        target: selection.result,
      ),
      expectedRevision: head?.revision,
      uploadRequired: true,
    );
    var keptIds = selection.keptIds;
    CloudSyncSnapshotData target;
    try {
      target = await _runner.run(
        journal,
        token: cancellation,
        onProgress: onProgress,
      );
    } on CloudSyncLocalDataChangedException {
      final outcome = await _finishRestore(
        selection,
        newId,
        token: cancellation,
        onProgress: onProgress,
      );
      target = outcome.snapshot;
      keptIds = keptIds.union(outcome.keptIds);
    }
    // Until then a failed restore is confirmed again against what was reviewed.
    await _deleteRestorePreviews();
    return SyncOutcome(
      snapshotId: newId,
      uploaded: true,
      snapshot: target,
      keptIds: keptIds,
    );
  }

  /// Takes over the published [selection] except for what was edited during
  /// its upload.
  Future<SyncOutcome> _finishRestore(
    CloudSyncChangeSelection selection,
    String snapshotId, {
    required OperationToken token,
    required SyncProgressCallback? onProgress,
  }) async {
    final head = await backend.readHead();
    if (head == null ||
        SnapshotHead.decode(head.bytes).snapshotId != snapshotId) {
      throw const CloudPreviewStaleException();
    }
    final review = await dataSource.reviewChanges(
      local: selection.local,
      target: selection.result,
      base: selection.local,
      targetIsComplete: true,
    );
    return _applyPull(
      _PendingPull(
        review: review,
        snapshotId: snapshotId,
        remoteRevision: head.revision,
      ),
      accepted: review.everyId,
      reread: true,
      token: token,
      onProgress: onProgress,
    );
  }

  Future<SyncOutcome> uploadLocal({
    OperationToken? token,
    SyncProgressCallback? onProgress,
  }) async {
    final cancellation = token ?? OperationToken();
    if (!identical(OperationToken.current, cancellation)) {
      return cancellation.runInScope(
        () => uploadLocal(token: cancellation, onProgress: onProgress),
      );
    }
    await recoverPending(token: cancellation, onProgress: onProgress);
    onProgress?.call(const SyncProgress(phase: SyncPhase.preparing));
    final head = await backend.readHead();
    final local = await _readLocal(onProgress, dataSource.captureLocal);
    final snapshotId = _newId('snapshot');
    final journal = await _runner.prepare(
      operationId: _newId('upload'),
      operation: JournalOperation.uploadLocal,
      snapshotId: snapshotId,
      target: local,
      recoveryPoint: null,
      expectedRevision: head?.revision,
      uploadRequired: true,
    );
    final target = await _runner.run(
      journal,
      token: cancellation,
      onProgress: onProgress,
    );
    return SyncOutcome(
      snapshotId: snapshotId,
      uploaded: true,
      snapshot: target,
    );
  }

  /// Downloads the backup and compares it with local data. Additions alone are
  /// made at once; anything else waits for [confirmPull].
  Future<PullResult> pull({
    OperationToken? token,
    SyncProgressCallback? onProgress,
  }) async {
    final cancellation = token ?? OperationToken();
    if (!identical(OperationToken.current, cancellation)) {
      return cancellation.runInScope(
        () => pull(token: cancellation, onProgress: onProgress),
      );
    }
    _pendingPull = null;
    await recoverPending(token: cancellation, onProgress: onProgress);
    final headRead = await backend.readHead();
    if (headRead == null) throw StateError('Remote snapshot is missing.');
    final head = SnapshotHead.decode(headRead.bytes);
    final snapshot = await _transfer.downloadHead(
      head,
      cancellation,
      onProgress,
    );
    final currentHead = await backend.readHead();
    await cancellation.checkpoint();
    if (currentHead?.revision != headRead.revision) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        'Remote HEAD advanced while downloading the snapshot.',
      );
    }
    final local = await _readLocal(onProgress, dataSource.captureLocal);
    onProgress?.call(const SyncProgress(phase: SyncPhase.merging));
    final pending = _PendingPull(
      review: await _review(local: local, target: snapshot),
      snapshotId: head.snapshotId,
      remoteRevision: headRead.revision,
    );
    await cancellation.checkpoint();
    if (pending.review.needsConfirmation) {
      _pendingPull = pending;
      return PullResult(pending.review);
    }
    return PullResult(
      pending.review,
      outcome: await _applyPull(
        pending,
        accepted: pending.review.everyId,
        reread: false,
        token: cancellation,
        onProgress: onProgress,
      ),
    );
  }

  /// Makes the [accepted] changes of the last [pull] and keeps the rest of the
  /// local data as it is.
  Future<SyncOutcome> confirmPull(
    Set<String> accepted, {
    OperationToken? token,
    SyncProgressCallback? onProgress,
  }) async {
    final cancellation = token ?? OperationToken();
    if (!identical(OperationToken.current, cancellation)) {
      return cancellation.runInScope(
        () =>
            confirmPull(accepted, token: cancellation, onProgress: onProgress),
      );
    }
    await recoverPending(token: cancellation, onProgress: onProgress);
    final pending = _pendingPull;
    final head = await backend.readHead();
    if (pending == null || head?.revision != pending.remoteRevision) {
      _pendingPull = null;
      throw const CloudPreviewStaleException();
    }
    onProgress?.call(const SyncProgress(phase: SyncPhase.merging));
    final outcome = await _applyPull(
      pending,
      accepted: accepted,
      reread: false,
      token: cancellation,
      onProgress: onProgress,
    );
    _pendingPull = null;
    return outcome;
  }

  /// Reads local data again only if it was edited since the review, which the
  /// data source notices right before it writes.
  Future<SyncOutcome> _applyPull(
    _PendingPull pending, {
    required Set<String> accepted,
    required bool reread,
    required OperationToken token,
    required SyncProgressCallback? onProgress,
  }) async {
    for (var attempt = 1; ; attempt++) {
      try {
        return await _tryPull(
          pending,
          accepted: accepted,
          reread: reread || attempt > 1,
          token: token,
          onProgress: onProgress,
        );
      } on CloudSyncLocalDataChangedException {
        if (attempt == _maxPullAttempts) rethrow;
      }
    }
  }

  Future<SyncOutcome> _tryPull(
    _PendingPull pending, {
    required Set<String> accepted,
    required bool reread,
    required OperationToken token,
    required SyncProgressCallback? onProgress,
  }) async {
    Future<CloudSyncChangeSelection> select() => dataSource.selectChanges(
      pending.review,
      accepted: accepted,
      reread: reread,
    );
    final selection = await (reread
        ? _readLocal(onProgress, select)
        : select());
    final journal = await _runner.prepare(
      operationId: _newId('download'),
      operation: JournalOperation.downloadRemote,
      snapshotId: pending.snapshotId,
      target: selection.result,
      recoveryPoint: await _buildRecoveryPoint(
        local: selection.local,
        target: selection.result,
      ),
      // Whatever stays local then still counts as an edit in later syncs.
      base: pending.review.target,
      expectedRevision: pending.remoteRevision,
      uploadRequired: false,
    );
    final target = await _runner.run(
      journal,
      token: token,
      onProgress: onProgress,
    );
    return SyncOutcome(
      snapshotId: pending.snapshotId,
      uploaded: false,
      snapshot: target,
      keptIds: selection.keptIds,
    );
  }

  /// Passes on how far [read] is, because a large library takes a while.
  Future<T> _readLocal<T>(
    SyncProgressCallback? onProgress,
    Future<T> Function() read,
  ) {
    onProgress?.call(const SyncProgress(phase: SyncPhase.scanning));
    onProgress?.call(const SyncProgress(phase: SyncPhase.hashing));
    return StepProgress.listen(
      (completed) => onProgress?.call(
        SyncProgress(phase: SyncPhase.hashing, objectsCompleted: completed),
      ),
      read,
    );
  }

  Future<CloudSyncChangeReview> _review({
    required CloudSyncSnapshotData local,
    required CloudSyncSnapshotData target,
  }) async => dataSource.reviewChanges(
    local: local,
    target: target,
    base: await dataSource.readBase(),
  );

  Future<void> _saveSyncPreview(_PendingSyncPreview preview) async {
    final store = dataSource;
    if (store is! CloudSyncPreviewStore) return;
    await (store as CloudSyncPreviewStore).saveSyncPreview(
      CloudSyncPreparedPreview(
        local: preview.local,
        base: preview.base,
        remoteRevision: preview.remoteRevision,
        remoteHead: preview.remoteHead,
        remote: preview.remote,
      ),
    );
  }

  Future<_PendingSyncPreview?> _readSyncPreview() async {
    final store = dataSource;
    if (store is! CloudSyncPreviewStore) return null;
    final preview = await (store as CloudSyncPreviewStore).readSyncPreview();
    if (preview == null) return null;
    return _PendingSyncPreview(
      local: preview.local,
      base: preview.base,
      remoteRevision: preview.remoteRevision,
      remoteHead: preview.remoteHead,
      remote: preview.remote,
    );
  }

  Future<void> _deleteSyncPreview() async {
    final store = dataSource;
    if (store is CloudSyncPreviewStore) {
      await (store as CloudSyncPreviewStore).deleteSyncPreview();
    }
  }

  Future<void> _saveRestorePreview(
    String snapshotId,
    _PendingRestorePreview preview,
  ) async {
    final store = dataSource;
    if (store is! CloudSyncPreviewStore) return;
    await (store as CloudSyncPreviewStore).saveRestorePreview(
      snapshotId,
      CloudSyncPreparedRestore(
        local: preview.review.local,
        target: preview.review.target,
        remoteRevision: preview.remoteRevision,
      ),
    );
  }

  Future<_PendingRestorePreview?> _readRestorePreview(String snapshotId) async {
    final store = dataSource;
    if (store is! CloudSyncPreviewStore) return null;
    final preview = await (store as CloudSyncPreviewStore).readRestorePreview(
      snapshotId,
    );
    if (preview == null) return null;
    return _PendingRestorePreview(
      review: await _review(local: preview.local, target: preview.target),
      remoteRevision: preview.remoteRevision,
    );
  }

  Future<void> _deleteRestorePreviews() async {
    _restorePreviews.clear();
    final store = dataSource;
    if (store is CloudSyncPreviewStore) {
      await (store as CloudSyncPreviewStore).deleteRestorePreviews();
    }
  }

  Future<CloudSyncSnapshotData> _buildRecoveryPoint({
    required CloudSyncSnapshotData local,
    required CloudSyncSnapshotData target,
  }) {
    final source = dataSource;
    if (source is CloudSyncRecoveryPointBuilder) {
      return (source as CloudSyncRecoveryPointBuilder).buildRecoveryPoint(
        local: local,
        target: target,
      );
    }
    return Future.value(local);
  }

  bool _sameSnapshot(CloudSyncSnapshotData left, CloudSyncSnapshotData right) {
    if (left.records.length != right.records.length) return false;
    for (final entry in left.records.entries) {
      if (!_sameRecord(entry.value, right.records[entry.key])) return false;
    }
    return true;
  }

  bool _sameRecord(CloudSyncRecord? left, CloudSyncRecord? right) =>
      left == null
      ? right == null
      : right != null &&
            right.id == left.id &&
            right.kind == left.kind &&
            right.binary == left.binary &&
            right.deleted == left.deleted &&
            right.tombstoneIdentity == left.tombstoneIdentity &&
            right.payload?.length == left.payload?.length &&
            right.payload?.sha256 == left.payload?.sha256;

  String _newId(String prefix) {
    final timestamp = _now().toUtc().microsecondsSinceEpoch;
    final entropy = List.generate(8, (_) => _random.nextInt(256));
    return '$prefix-$timestamp-${base64Url.encode(entropy).replaceAll('=', '')}';
  }
}

final class _PendingSyncPreview {
  const _PendingSyncPreview({
    required this.local,
    required this.base,
    required this.remoteRevision,
    required this.remoteHead,
    required this.remote,
  });

  final CloudSyncSnapshotData local;
  final CloudSyncSnapshotData base;
  final String? remoteRevision;
  final SnapshotHead? remoteHead;
  final CloudSyncSnapshotData? remote;
}

final class _PendingPull {
  const _PendingPull({
    required this.review,
    required this.snapshotId,
    required this.remoteRevision,
  });

  final CloudSyncChangeReview review;
  final String snapshotId;
  final String remoteRevision;
}

final class _PendingRestorePreview {
  const _PendingRestorePreview({
    required this.review,
    required this.remoteRevision,
  });

  final CloudSyncChangeReview review;
  final String? remoteRevision;
}
