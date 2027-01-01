import '../../../core/cloud_sync/change_review.dart';
import '../../../core/cloud_sync/coordinator.dart';
import '../../../core/cloud_sync/merge.dart';
import '../../../core/cloud_sync/operation.dart';
import '../../../core/cloud_sync/outage_wait.dart';
import '../../../core/cloud_sync/telemetry.dart';
import 'cloud_sync_conflict_mapper.dart';
import 'cloud_sync_progress_mapper.dart';
import 'cloud_sync_ui_provider.dart';

typedef CloudSyncStateReader = CloudSyncUiState Function();
typedef CloudSyncStateWriter = void Function(CloudSyncUiState state);
typedef CloudSyncErrorRecorder =
    void Function(Object error, {bool resetActivity});

/// Keeps the system from suspending the app during a transfer.
typedef CloudSyncForegroundRunner =
    Future<T> Function<T>(Future<T> Function() transfer);

Future<T> runCloudSyncTransfer<T>(Future<T> Function() transfer) => transfer();

typedef OutageWaitFactory =
    OutageWait Function({void Function(bool isWaiting)? onChanged});

/// Executes coordinator-backed preview, transfer, merge, and restore flows.
/// Connection setup, credentials, and lifecycle remain owned by the
/// application service.
class CloudSyncOperationRunner {
  const CloudSyncOperationRunner({
    required this.coordinator,
    required this.readState,
    required this.writeState,
    required this.recordError,
    required this.readPendingFfdkjIntent,
    required this.persistSyncState,
    this.runInForeground = runCloudSyncTransfer,
    this.createOutageWait = OutageWait.new,
  });

  final SyncCoordinator? Function() coordinator;
  final CloudSyncStateReader readState;
  final CloudSyncStateWriter writeState;
  final CloudSyncErrorRecorder recordError;
  final bool Function() readPendingFfdkjIntent;
  final Future<void> Function(String revision, DateTime lastSync)
  persistSyncState;
  final CloudSyncForegroundRunner runInForeground;
  final OutageWaitFactory createOutageWait;

  Future<void> previewInitial() async {
    readState().ensureNoPendingPreview();
    final preview = await _trace(
      'previewInitial',
      () => buildCloudSyncPreview(_requireCoordinator()),
    );
    final state = readState();
    writeState(
      state.copyWith(
        remoteRevision: preview.remoteRevision,
        conflicts: preview.conflicts,
        pendingPreview: CloudSyncPreviewView(changes: preview.changes),
      ),
    );
  }

  Future<void> runSync(
    OperationToken operation, {
    CloudSyncInitialAction? direction,
  }) async {
    final coordinator = _requireCoordinator();
    _start();
    try {
      final outcome = await _transfer(
        'sync',
        (onProgress) async => switch (direction) {
          CloudSyncInitialAction.upload => await coordinator.uploadLocal(
            token: operation,
            onProgress: onProgress,
          ),
          _ when readState().remoteExists != true =>
            await coordinator.uploadLocal(
              token: operation,
              onProgress: onProgress,
            ),
          _
              when readState().capabilityMode ==
                  CloudSyncCapabilityMode.manualBackupOnly =>
            await coordinator.uploadLocal(
              token: operation,
              onProgress: onProgress,
            ),
          _ => await coordinator.synchronize(
            token: operation,
            onProgress: onProgress,
          ),
        },
      );
      final lastSync = DateTime.now().toUtc();
      final state = readState();
      writeState(
        state.copyWith(
          activityStatus: CloudSyncActivityStatus.idle,
          lastSync: lastSync,
          remoteRevision: outcome.snapshotId,
          remoteExists: true,
          clearProgress: true,
          conflicts: const [],
          snapshots: outcome.uploaded
              ? _prependSnapshot(
                  state.snapshots,
                  CloudSyncSnapshotView(
                    id: outcome.snapshotId,
                    createdAt: lastSync,
                    objectCount: outcome.snapshot.records.values
                        .where((record) => !record.deleted)
                        .length,
                  ),
                )
              : state.snapshots,
          clearPendingPreview: true,
          pendingFfdkjInstall: readPendingFfdkjIntent(),
        ),
      );
      await persistSyncState(outcome.snapshotId, lastSync);
    } catch (error) {
      _recordOperationError(error);
      rethrow;
    }
  }

  Future<void> loadHistory() async {
    final state = readState();
    if (!state.supportsHistory) return;
    try {
      final history = await _trace(
        'history',
        () => _requireCoordinator().history(),
      );
      writeState(
        readState().copyWith(
          snapshots: history
              .map(
                (entry) => CloudSyncSnapshotView(
                  id: entry.id,
                  createdAt: entry.createdAt,
                  objectCount: entry.objectCount,
                ),
              )
              .toList(growable: false),
          clearError: true,
        ),
      );
    } catch (error) {
      recordError(error, resetActivity: false);
      rethrow;
    }
  }

  Future<void> runResolvedMerge(
    OperationToken operation,
    Map<String, CloudSyncConflictChoice> choices,
  ) async {
    final coordinator = _requireCoordinator();
    _start();
    try {
      final outcome = await _transfer(
        'resolvedMerge',
        (onProgress) => coordinator.synchronize(
          token: operation,
          onProgress: onProgress,
          resolve: (conflict) => switch (choices[conflict.id]) {
            CloudSyncConflictChoice.local => ConflictChoice.local,
            CloudSyncConflictChoice.remote => ConflictChoice.remote,
            CloudSyncConflictChoice.keepBoth => ConflictChoice.keepBoth,
            null => ConflictChoice.defer,
          },
        ),
      );
      choices.clear();
      final lastSync = DateTime.now().toUtc();
      final state = readState();
      writeState(
        state.copyWith(
          activityStatus: CloudSyncActivityStatus.idle,
          lastSync: lastSync,
          remoteRevision: outcome.snapshotId,
          conflicts: const [],
          clearProgress: true,
          clearPendingPreview: true,
          pendingFfdkjInstall: readPendingFfdkjIntent(),
        ),
      );
      await persistSyncState(outcome.snapshotId, lastSync);
    } catch (error) {
      if (error is CloudPreviewStaleException) choices.clear();
      _recordOperationError(error);
      rethrow;
    }
  }

  /// Completes with null when the differences wait to be confirmed.
  Future<CloudSyncPullReport?> pull(OperationToken operation) async {
    final coordinator = _requireCoordinator();
    _start();
    try {
      final result = await _transfer(
        'pull',
        (onProgress) =>
            coordinator.pull(token: operation, onProgress: onProgress),
      );
      final outcome = result.outcome;
      if (outcome == null) {
        final CloudSyncChangeReview(:changes, :isBaseLost) = result.review;
        _awaitConfirmation(
          CloudSyncPreviewView.items(changes, isBaseLost: isBaseLost),
        );
        return null;
      }
      return await _finishPull(outcome, result.review.everyId);
    } catch (error) {
      _recordOperationError(error);
      rethrow;
    }
  }

  /// Completes with null when the differences wait to be confirmed.
  Future<CloudSyncPullReport?> previewRestore(
    String snapshotId,
    OperationToken operation,
  ) async {
    readState().ensureNoPendingPreview();
    final coordinator = _requireCoordinator();
    _start(clearError: false);
    try {
      final CloudSyncChangeReview(:changes, :isBaseLost) = await _transfer(
        'previewRestore',
        (onProgress) => coordinator.previewRestore(
          snapshotId,
          token: operation,
          onProgress: onProgress,
        ),
      );
      if (changes.isEmpty) {
        _stop();
        return const CloudSyncPullReport(applied: 0);
      }
      _awaitConfirmation(
        CloudSyncPreviewView.items(
          changes,
          snapshotId: snapshotId,
          isBaseLost: isBaseLost,
        ),
      );
      return null;
    } catch (error) {
      recordError(error, resetActivity: true);
      rethrow;
    }
  }

  Future<CloudSyncPullReport> confirmPreview(
    CloudSyncPreviewView preview,
    Set<String> accepted,
    OperationToken operation,
  ) async {
    final coordinator = _requireCoordinator();
    _start();
    try {
      final snapshotId = preview.snapshotId;
      final outcome = await _transfer(
        snapshotId == null ? 'confirmPull' : 'restore',
        (onProgress) => snapshotId == null
            ? coordinator.confirmPull(
                accepted,
                token: operation,
                onProgress: onProgress,
              )
            : coordinator.restore(
                snapshotId,
                accepted: accepted,
                token: operation,
                onProgress: onProgress,
              ),
      );
      return await _finishPull(outcome, accepted);
    } catch (error) {
      _recordOperationError(error);
      rethrow;
    }
  }

  Future<void> discardPreview() async {
    await _requireCoordinator().discardReviews();
    writeState(readState().copyWith(clearPendingPreview: true));
  }

  void _awaitConfirmation(CloudSyncPreviewView preview) {
    _stop();
    writeState(readState().copyWith(pendingPreview: preview));
  }

  Future<CloudSyncPullReport> _finishPull(
    SyncOutcome outcome,
    Set<String> accepted,
  ) async {
    final lastSync = DateTime.now().toUtc();
    _stop();
    writeState(
      readState().copyWith(
        lastSync: lastSync,
        remoteRevision: outcome.snapshotId,
        remoteExists: true,
        clearPendingPreview: true,
        pendingFfdkjInstall: readPendingFfdkjIntent(),
      ),
    );
    await persistSyncState(outcome.snapshotId, lastSync);
    return CloudSyncPullReport(
      applied: accepted.difference(outcome.keptIds).length,
      kept: outcome.keptIds.length,
    );
  }

  void _recordOperationError(Object error) {
    if (error is CloudPreviewStaleException) {
      writeState(
        readState().copyWith(conflicts: const [], clearPendingPreview: true),
      );
    }
    recordError(error, resetActivity: true);
  }

  static List<CloudSyncSnapshotView> _prependSnapshot(
    List<CloudSyncSnapshotView> existing,
    CloudSyncSnapshotView latest,
  ) => [
    latest,
    for (final snapshot in existing)
      if (snapshot.id != latest.id) snapshot,
  ];

  SyncCoordinator _requireCoordinator() =>
      coordinator() ?? (throw StateError('Cloud sync is not connected.'));

  void _stop() => writeState(
    readState().copyWith(
      activityStatus: CloudSyncActivityStatus.idle,
      clearProgress: true,
    ),
  );

  void _start({bool clearError = true}) {
    final state = readState();
    writeState(
      state.copyWith(
        activityStatus: CloudSyncActivityStatus.syncing,
        progress: mapCloudSyncProgress(
          const SyncProgress(phase: SyncPhase.preparing),
        ),
        clearError: clearError,
      ),
    );
  }

  /// Runs an operation that sits out lost connections.
  Future<T> _transfer<T>(
    String operation,
    Future<T> Function(SyncProgressCallback onProgress) action,
  ) => runInForeground(() async {
    final progress = _TransferProgress(_updateProgress);
    try {
      return await _trace(
        operation,
        () => createOutageWait(
          onChanged: progress.setWaiting,
        ).run(() => action(progress.update)),
      );
    } finally {
      progress.close();
    }
  });

  Future<T> _trace<T>(String operation, Future<T> Function() action) =>
      CloudSyncTelemetry.trace(
        operation,
        () {
          CloudSyncTelemetry.enterStage(SyncPhase.preparing.name);
          return action();
        },
        onComplete: (metrics) {
          writeState(
            readState().copyWith(
              metrics: CloudSyncMetricsView(
                elapsedMilliseconds: metrics.elapsed.inMilliseconds,
                requestCount: metrics.requestCount,
                bytesRead: metrics.bytesRead,
                bytesWritten: metrics.bytesWritten,
                hashPasses: metrics.hashPasses,
                payloadReads: metrics.payloadReads,
                localBytesRead: metrics.localBytesRead,
                localBytesWritten: metrics.localBytesWritten,
                flushes: metrics.flushes,
                stageMilliseconds: {
                  for (final entry in metrics.stageDurations.entries)
                    entry.key: entry.value.inMilliseconds,
                },
              ),
            ),
          );
        },
      );

  void _updateProgress(SyncProgress progress) {
    CloudSyncTelemetry.enterStage(progress.phase.name);
    final state = readState();
    writeState(state.copyWith(progress: mapCloudSyncProgress(progress)));
  }
}

/// Shows that a transfer waits for the network in place of its last progress,
/// which returns with the network.
class _TransferProgress {
  _TransferProgress(this._publish);

  final SyncProgressCallback _publish;
  SyncProgress _latest = const SyncProgress(phase: SyncPhase.preparing);
  bool _isWaiting = false;
  bool _isClosed = false;

  void update(SyncProgress progress) {
    _latest = progress;
    _show();
  }

  void setWaiting(bool isWaiting) {
    _isWaiting = isWaiting;
    _show();
  }

  /// Requests that were on their way can still end after a cancelled transfer.
  void close() => _isClosed = true;

  void _show() {
    if (_isClosed) return;
    _publish(_isWaiting ? _latest.inPhase(SyncPhase.retryWaiting) : _latest);
  }
}
