import 'dart:io';

import 'backend/cloud_sync_backend.dart';
import 'data_source.dart';
import 'journal.dart';
import 'models.dart';
import 'oauth/cloud_drive_oauth_client.dart';
import 'operation.dart';
import 'snapshot_uploader.dart';
import 'sync_types.dart';
import 'telemetry_log.dart';

class SyncOperationRunner {
  const SyncOperationRunner({
    required this.backend,
    required this.dataSource,
    required this.journalStore,
    required this.now,
  });

  final CloudSyncBackend backend;
  final CloudSyncDataSource dataSource;
  final JournalStore journalStore;
  final DateTime Function() now;

  Future<SyncJournal> prepare({
    required String operationId,
    required JournalOperation operation,
    required String snapshotId,
    required CloudSyncSnapshotData target,
    required CloudSyncSnapshotData? recoveryPoint,
    CloudSyncSnapshotData? base,
    required String? expectedRevision,
    required bool uploadRequired,
  }) => journalStore.runExclusive(() async {
    if (await journalStore.read() != null) {
      throw StateError('A cloud sync operation is pending recovery.');
    }
    final appliesLocally = operation != JournalOperation.uploadLocal;
    if (appliesLocally != (recoveryPoint != null)) {
      throw ArgumentError(
        appliesLocally
            ? 'A local recovery point is required.'
            : 'Upload-only operations must not create a recovery point.',
        'recoveryPoint',
      );
    }
    await dataSource.stage(
      operationId,
      target,
      recoveryPoint: recoveryPoint,
      base: base,
    );
    final fingerprint = await dataSource.stagedFingerprint(operationId);
    final journal = SyncJournal(
      operationId: operationId,
      operation: operation,
      phase: JournalPhase.prepared,
      updatedAt: now().toUtc(),
      snapshotId: snapshotId,
      targetFingerprint: fingerprint,
      expectedRevision: expectedRevision,
      uploadRequired: uploadRequired,
    );
    await journalStore.write(journal);
    return journal;
  });

  Future<CloudSyncSnapshotData> run(
    SyncJournal journal, {
    required OperationToken token,
    SyncProgressCallback? onProgress,
  }) async {
    if (!identical(OperationToken.current, token)) {
      return token.runInScope(
        () => run(journal, token: token, onProgress: onProgress),
      );
    }
    return _cleaningUpFailures(journal, onProgress, () async {
      final target = await _readTarget(journal);
      var current = journal;
      if (current.uploadRequired) {
        // Other devices must not receive a snapshot that is rejected here.
        if (current.appliesLocally) {
          await dataSource.preflight(current.operationId);
        }
        current =
            await SnapshotUploader(
              backend: backend,
              dataSource: dataSource,
              now: now,
            ).upload(
              journal: current,
              snapshot: target,
              token: token,
              checkpoint: journalStore.write,
              onProgress: onProgress,
            );
      }
      if (current.appliesLocally) {
        current = await _applyLocally(current, token, onProgress);
      }
      await _saveBase(current, onProgress);
      return target;
    });
  }

  /// Finishes local writes that had begun and drops anything earlier, because
  /// local data may have been edited since. Returns whether there was an
  /// interrupted operation.
  Future<bool> recoverPending({
    required OperationToken token,
    SyncProgressCallback? onProgress,
  }) async {
    final wasPending = await _settlePending(token, onProgress);
    if (dataSource case final CloudSyncLeftoverCleaner cleaner) {
      await cleaner.clearUp();
    }
    return wasPending;
  }

  Future<bool> _settlePending(
    OperationToken token,
    SyncProgressCallback? onProgress,
  ) async {
    final SyncJournal? journal;
    try {
      journal = await journalStore.read();
    } on CloudDamagedLocalStateException catch (error) {
      _logAbandoned(error);
      if (dataSource case final CloudSyncStateRepairer repairer) {
        await repairer.discardOperations();
      }
      await journalStore.delete();
      return true;
    }
    if (journal == null) return false;
    logCloudSyncMetrics(
      'Cloud sync settles an interrupted operation: '
      'operation=${journal.operation.name}, phase=${journal.phase.name}',
    );
    try {
      await _settle(journal, token, onProgress);
    } catch (error) {
      if (!_isDamage(error)) rethrow;
      // Nothing can finish or undo it anymore. Local data stays as it is, and
      // the old base makes the next pull list whatever is half written.
      _logAbandoned(error);
      await _close(journal);
    }
    return true;
  }

  static bool _isDamage(Object error) => switch (error) {
    CloudFormatException() => true,
    CloudSyncRollbackException(:final rollbackError) => _isDamage(
      rollbackError,
    ),
    _ => false,
  };

  Future<void> _settle(
    SyncJournal journal,
    OperationToken token,
    SyncProgressCallback? onProgress,
  ) async {
    switch (journal.phase) {
      case JournalPhase.prepared:
      case JournalPhase.uploadingObjects:
      case JournalPhase.uploadingManifest:
      case JournalPhase.completed:
        await _close(journal);
      case JournalPhase.committingHead:
        if (await _isCurrentHead(journal)) await _saveUnappliedBase(journal);
        await _close(journal);
      case JournalPhase.applyStarted:
        await _requireRecoveryPoint(journal);
        // Cleaning up after a failure here would undo later edits as well.
        final restored = await _undoLocalWrites(journal);
        await _cleaningUpFailures(
          restored,
          onProgress,
          () => _applyAgain(restored, token, onProgress),
        );
      case JournalPhase.savingBase:
        await _readTarget(journal);
        await _saveBase(journal, onProgress);
      case JournalPhase.rollbackStarted when journal.rejectedBeforeWriting:
        final untouched = await _advance(journal, journal.untouchedPhase);
        await _settle(untouched, token, onProgress);
      case JournalPhase.rollbackStarted:
        if (journal.appliesLocally) {
          await _requireRecoveryPoint(journal);
          await dataSource.rollbackForRecovery(
            journal.operationId,
            keepEdits: true,
          );
        }
        await _close(journal);
    }
  }

  Future<void> _applyAgain(
    SyncJournal journal,
    OperationToken token,
    SyncProgressCallback? onProgress,
  ) async {
    if (!await _isCurrentHead(journal)) return _close(journal);
    await _readTarget(journal);
    final SyncJournal applied;
    try {
      applied = await _applyLocally(journal, token, onProgress);
    } on CloudSyncLocalDataChangedException {
      return _close(journal);
    }
    await _saveBase(applied, onProgress);
  }

  /// Without it nothing tells later edits apart, and writing the target again
  /// would undo them.
  Future<void> _requireRecoveryPoint(SyncJournal journal) async {
    if (await dataSource.readRecoveryPoint(journal.operationId) != null) return;
    throw const CloudDamagedLocalStateException('recovery point is missing');
  }

  Future<CloudSyncSnapshotData> _readTarget(SyncJournal journal) async {
    final target = await dataSource.readStaged(journal.operationId);
    if (await dataSource.stagedFingerprint(journal.operationId) !=
        journal.targetFingerprint) {
      throw const CloudDamagedLocalStateException(
        'staged target fingerprint mismatch',
      );
    }
    return target;
  }

  Future<SyncJournal> _applyLocally(
    SyncJournal journal,
    OperationToken token,
    SyncProgressCallback? onProgress,
  ) async {
    await _requireCurrentHead(journal);
    await token.checkpoint();
    onProgress?.call(const SyncProgress(phase: SyncPhase.applying));
    var current = journal;
    try {
      await dataSource.apply(
        journal.operationId,
        beforeWriting: () async =>
            current = await _advance(journal, JournalPhase.applyStarted),
      );
    } catch (_) {
      // Rejected only now, after the snapshot was published.
      if (current.phase == JournalPhase.committingHead) {
        await _saveUnappliedBase(journal);
      }
      rethrow;
    }
    // Losing the check below must not make recovery repeat a finished write.
    final applied = await _advance(current, JournalPhase.savingBase);
    await _requireCurrentHead(applied);
    return applied;
  }

  /// Also resets the phase, so that edits made from here on are kept.
  Future<SyncJournal> _undoLocalWrites(SyncJournal journal) async {
    await dataSource.rollbackForRecovery(journal.operationId, keepEdits: true);
    return _advance(journal, journal.untouchedPhase);
  }

  /// Local data never received the published snapshot; saves what both share.
  Future<void> _saveUnappliedBase(SyncJournal journal) async {
    final common = switch (journal.operation) {
      JournalOperation.uploadLocal => await _readTarget(journal),
      JournalOperation.synchronize => await dataSource.readRecoveryPoint(
        journal.operationId,
      ),
      // These replace local data instead of merging it, so the old base holds.
      JournalOperation.restore || JournalOperation.downloadRemote => null,
    };
    if (common != null) await dataSource.saveBase(common, journal.snapshotId);
  }

  Future<void> _saveBase(
    SyncJournal journal,
    SyncProgressCallback? onProgress,
  ) async {
    onProgress?.call(const SyncProgress(phase: SyncPhase.saving));
    await dataSource.saveBase(
      await dataSource.readStagedBase(journal.operationId),
      journal.snapshotId,
    );
    await _close(journal);
    onProgress?.call(const SyncProgress(phase: SyncPhase.completed));
  }

  /// Whether HEAD still is the snapshot this operation published or downloaded.
  Future<bool> _isCurrentHead(SyncJournal journal) async {
    final remote = await backend.readHead();
    if (!journal.uploadRequired) {
      return remote?.revision == journal.expectedRevision;
    }
    if (remote == null) return false;
    try {
      final head = SnapshotHead.decode(remote.bytes);
      return head.snapshotId == journal.snapshotId &&
          head.manifestSha256 == journal.manifestSha256;
    } on CloudFormatException {
      // A HEAD published from here is always readable here.
      return false;
    }
  }

  Future<void> _requireCurrentHead(SyncJournal journal) async {
    if (await _isCurrentHead(journal)) return;
    throw const CloudBackendException(
      CloudBackendErrorKind.conflict,
      'Remote HEAD changed around the local apply.',
    );
  }

  Future<void> discardPending() async {
    final journal = await journalStore.read();
    if (journal == null) return;
    if (journal.phase == JournalPhase.completed) return _close(journal);
    if (journal.appliesLocally &&
        journal.phase.index >= JournalPhase.applyStarted.index &&
        journal.phase.index <= JournalPhase.savingBase.index) {
      await dataSource.rollbackForRecovery(
        journal.operationId,
        keepEdits: true,
      );
    }
    if (journal.phase == JournalPhase.savingBase) {
      await dataSource.restoreBaseForRecovery(journal.operationId);
    }
    await dataSource.rollback(journal.operationId);
    await journalStore.delete();
  }

  Future<SyncJournal> _advance(SyncJournal journal, JournalPhase phase) async {
    final advanced = journal.copyWith(phase: phase, now: now());
    await journalStore.write(advanced);
    return advanced;
  }

  Future<void> _close(SyncJournal journal) async {
    if (journal.phase != JournalPhase.completed) {
      await _advance(journal, JournalPhase.completed);
    }
    await dataSource.completeOperation(
      journal.operationId,
      appliesLocally: journal.appliesLocally,
    );
    await journalStore.delete();
  }

  Future<T> _cleaningUpFailures<T>(
    SyncJournal journal,
    SyncProgressCallback? onProgress,
    Future<T> Function() action,
  ) async {
    try {
      return await action();
    } catch (error, stackTrace) {
      final durable = await journalStore.read();
      _logOperationFailure(error, durable ?? journal);
      if (durable != null && !_mustRemainRecoverable(error, durable)) {
        await _rollbackAndClean(durable, error, stackTrace, onProgress);
      }
      rethrow;
    }
  }

  Future<void> _rollbackAndClean(
    SyncJournal journal,
    Object original,
    StackTrace stackTrace,
    SyncProgressCallback? onProgress,
  ) async {
    try {
      if (journal.appliesLocally &&
          journal.phase.index >= JournalPhase.applyStarted.index) {
        onProgress?.call(const SyncProgress(phase: SyncPhase.rollingBack));
        await journalStore.write(
          journal.copyWith(
            phase: JournalPhase.rollbackStarted,
            error: original,
            stackTrace: stackTrace,
            now: now(),
          ),
        );
        await dataSource.rollbackForRecovery(journal.operationId);
      }
      await _close(journal);
    } catch (rollbackError) {
      throw CloudSyncRollbackException(original, rollbackError);
    }
  }
}

void _logAbandoned(Object error) => logCloudSyncMetrics(
  'Cloud sync abandons an operation whose local state is damaged: $error',
);

void _logOperationFailure(Object error, SyncJournal journal) {
  final details = error is CloudBackendException
      ? 'kind=${error.kind.name}, status=${error.statusCode ?? 'none'}, '
            'message=${error.message}'
      : 'type=${error.runtimeType}';
  logCloudSyncMetrics(
    'Cloud sync operation failed: operation=${journal.operation.name}, '
    'phase=${journal.phase.name}, $details',
  );
}

bool _mustRemainRecoverable(
  Object error,
  SyncJournal journal,
) => switch (journal.phase) {
  // Nothing was published and no local data was written.
  JournalPhase.prepared ||
  JournalPhase.uploadingObjects ||
  JournalPhase.uploadingManifest => false,
  // Only a conflict proves that HEAD did not take the snapshot.
  JournalPhase.committingHead => switch (error) {
    OperationCancelledException() ||
    CloudDriveOAuthException() ||
    FileSystemException() => true,
    CloudBackendException(:final kind) =>
      kind != CloudBackendErrorKind.conflict,
    _ => false,
  },
  // Undone right away, before the user can edit half-written data.
  JournalPhase.applyStarted => false,
  // Complete local data is only undone for a cancelled pull or a newer HEAD.
  JournalPhase.savingBase => switch (error) {
    OperationCancelledException() => journal.uploadRequired,
    CloudBackendException(:final kind) =>
      kind != CloudBackendErrorKind.conflict,
    _ => true,
  },
  JournalPhase.rollbackStarted || JournalPhase.completed => true,
};
