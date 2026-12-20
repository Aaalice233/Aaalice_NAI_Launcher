import 'backend/cloud_sync_backend.dart';
import 'data_source.dart';
import 'journal.dart';
import 'models.dart';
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
    await dataSource.stage(operationId, target, recoveryPoint: recoveryPoint);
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
    required bool recovering,
    SyncProgressCallback? onProgress,
  }) => journalStore.runExclusive(() async {
    if (!identical(OperationToken.current, token)) {
      return token.runInScope(
        () => run(
          journal,
          token: token,
          recovering: recovering,
          onProgress: onProgress,
        ),
      );
    }
    var current = journal;
    var baseSaved = false;
    try {
      final target = await dataSource.readStaged(current.operationId);
      if (await dataSource.stagedFingerprint(current.operationId) !=
          current.targetFingerprint) {
        throw const CloudFormatException('staged target fingerprint mismatch');
      }
      if (current.uploadRequired &&
          current.phase.index <= JournalPhase.committingHead.index) {
        current =
            await ResumableSnapshotUploader(
              backend: backend,
              dataSource: dataSource,
              now: now,
            ).resume(
              journal: current,
              snapshot: target,
              token: token,
              checkpoint: journalStore.write,
              onProgress: onProgress,
            );
      }
      if (current.appliesLocally) {
        if (recovering && current.phase == JournalPhase.applyStarted) {
          await dataSource.rollbackForRecovery(current.operationId);
        }
        if (current.phase != JournalPhase.savingBase) {
          // Once an upload operation has committed its own HEAD, a peer
          // subsequently advancing HEAD must not roll back our local apply.
          if (!current.uploadRequired) {
            await _assertRemoteGuard(current);
          }
          if (current.phase != JournalPhase.applyStarted) {
            current = current.copyWith(
              phase: JournalPhase.applyStarted,
              now: now(),
            );
            await journalStore.write(current);
          }
          onProgress?.call(const SyncProgress(phase: SyncPhase.applying));
          await token.checkpoint();
          await dataSource.apply(current.operationId);
          if (!current.uploadRequired) {
            await _assertRemoteGuard(current);
          }
        }
      }
      current = current.copyWith(phase: JournalPhase.savingBase, now: now());
      await journalStore.write(current);
      onProgress?.call(const SyncProgress(phase: SyncPhase.saving));
      await dataSource.saveBase(target, current.snapshotId);
      baseSaved = true;
      await _complete(current);
      onProgress?.call(const SyncProgress(phase: SyncPhase.completed));
      return target;
    } catch (error, stackTrace) {
      final durable = await journalStore.read() ?? current;
      _logOperationFailure(error, durable);
      if (baseSaved || _mustRemainRecoverable(error, durable)) rethrow;
      await _rollbackAndClean(durable, error, stackTrace, onProgress);
      rethrow;
    }
  });

  Future<void> _assertRemoteGuard(SyncJournal journal) async {
    final remote = await backend.readHead();
    if (remote?.revision != journal.expectedRevision) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        'Remote HEAD advanced before the local apply.',
      );
    }
  }

  Future<void> discardPending() => journalStore.runExclusive(() async {
    var journal = await journalStore.read();
    if (journal == null) return;
    if (journal.phase == JournalPhase.completed) {
      await dataSource.completeOperation(journal.operationId);
      await journalStore.delete();
      return;
    }
    final needsLocalRollback =
        journal.appliesLocally &&
        journal.phase.index >= JournalPhase.applyStarted.index;
    final needsBaseRollback =
        journal.phase == JournalPhase.savingBase ||
        journal.phase == JournalPhase.rollbackStarted;
    if (needsLocalRollback || needsBaseRollback) {
      if (journal.phase != JournalPhase.rollbackStarted) {
        journal = journal.copyWith(
          phase: JournalPhase.rollbackStarted,
          now: now(),
        );
        await journalStore.write(journal);
      }
      if (needsLocalRollback) {
        await dataSource.rollbackForRecovery(journal.operationId);
      }
      if (needsBaseRollback) {
        await dataSource.restoreBaseForRecovery(journal.operationId);
      }
    }
    await journalStore.write(
      journal.copyWith(phase: JournalPhase.completed, now: now()),
    );
    await dataSource.rollback(journal.operationId);
    await journalStore.delete();
  });

  Future<void> recoverPending({
    OperationToken? token,
    SyncProgressCallback? onProgress,
  }) => journalStore.runExclusive(() async {
    final journal = await journalStore.read();
    if (journal == null) return;
    if (journal.phase == JournalPhase.completed) {
      await dataSource.completeOperation(journal.operationId);
      await journalStore.delete();
      return;
    }
    if (journal.phase == JournalPhase.rollbackStarted) {
      if (journal.appliesLocally) {
        await dataSource.rollbackForRecovery(journal.operationId);
      }
      await dataSource.restoreBaseForRecovery(journal.operationId);
      await journalStore.write(
        journal.copyWith(phase: JournalPhase.completed, now: now()),
      );
      await dataSource.rollback(journal.operationId);
      await journalStore.delete();
      return;
    }
    await run(
      journal,
      token: token ?? OperationToken(),
      recovering: true,
      onProgress: onProgress,
    );
  });

  Future<void> _complete(SyncJournal journal) async {
    await journalStore.write(
      journal.copyWith(phase: JournalPhase.completed, now: now()),
    );
    await dataSource.completeOperation(journal.operationId);
    await journalStore.delete();
  }

  Future<void> _rollbackAndClean(
    SyncJournal journal,
    Object original,
    StackTrace stackTrace,
    SyncProgressCallback? onProgress,
  ) async {
    onProgress?.call(const SyncProgress(phase: SyncPhase.rollingBack));
    final needsLocalRollback =
        journal.appliesLocally &&
        journal.phase.index >= JournalPhase.applyStarted.index;
    final needsBaseRollback =
        journal.phase == JournalPhase.savingBase ||
        journal.phase == JournalPhase.rollbackStarted;
    final rollback = journal.copyWith(
      phase: (needsLocalRollback || needsBaseRollback)
          ? JournalPhase.rollbackStarted
          : JournalPhase.completed,
      error: original,
      stackTrace: stackTrace,
      now: now(),
    );
    await journalStore.write(rollback);
    try {
      if (needsLocalRollback) {
        await dataSource.rollbackForRecovery(journal.operationId);
      }
      if (needsBaseRollback) {
        await dataSource.restoreBaseForRecovery(journal.operationId);
      }
      if (rollback.phase != JournalPhase.completed) {
        await journalStore.write(
          rollback.copyWith(phase: JournalPhase.completed, now: now()),
        );
      }
      await dataSource.rollback(journal.operationId);
      await journalStore.delete();
    } catch (rollbackError) {
      throw CloudSyncRollbackException(original, rollbackError);
    }
  }
}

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

bool _mustRemainRecoverable(Object error, SyncJournal journal) {
  if (journal.phase == JournalPhase.completed) return true;
  if (error is CloudBackendException &&
      (error.kind == CloudBackendErrorKind.network ||
          error.kind == CloudBackendErrorKind.invalidResponse)) {
    return true;
  }
  if (error is OperationCancelledException &&
      journal.uploadRequired &&
      (journal.phase == JournalPhase.committingHead ||
          journal.phase == JournalPhase.applyStarted ||
          journal.phase == JournalPhase.savingBase)) {
    return true;
  }
  // A base write or process-adjacent local IO failure is safely replayable.
  return journal.phase == JournalPhase.savingBase &&
      error is! OperationCancelledException;
}
