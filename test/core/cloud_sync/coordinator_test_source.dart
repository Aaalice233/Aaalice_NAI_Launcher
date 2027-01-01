import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_layout.dart';
import 'package:nai_launcher/core/cloud_sync/step_progress.dart';

import 'record_review.dart';

class MemorySyncSource
    with RecordReview
    implements
        CloudSyncPreviewStore,
        CloudObjectVerificationDataSource,
        CloudSyncLayoutStore,
        CloudSyncAppendOnlyRecords {
  MemorySyncSource(this.local);
  CloudSyncSnapshotData local;
  CloudSyncSnapshotData? base;
  CloudSyncSnapshotData? staged;
  int rollbacks = 0;
  String? savedSnapshotId;
  bool failSaveBaseOnce = false;
  bool failCompleteOnce = false;
  int captureCount = 0;
  Future<void> Function()? beforeApply;
  final List<CloudSyncSnapshotData?> stagedRecoveryPoints = [];
  final Map<String, CloudSyncSnapshotData> stages = {};
  final Map<String, CloudSyncSnapshotData> stagedBases = {};
  final Map<String, CloudSyncSnapshotData?> recoveryPoints = {};
  final Map<String, CloudSyncSnapshotData?> baseRecoveryPoints = {};
  CloudSyncPreparedPreview? syncPreview;
  final Map<String, CloudSyncPreparedRestore> restorePreviews = {};
  Map<String, String> verifiedObjects = {};
  SnapshotLayout? layout;

  /// Picks the records that are added but never edited.
  bool Function(String recordId) isAppendOnly = (_) => false;

  @override
  Future<Set<String>> appendOnlyRecordIds(
    CloudSyncSnapshotData snapshot,
  ) async => snapshot.records.keys.where(isAppendOnly).toSet();

  @override
  Future<Map<String, String>> readVerifiedCloudObjects() async =>
      Map.of(verifiedObjects);

  @override
  Future<void> appendVerifiedCloudObjects(Map<String, String> revisions) async {
    verifiedObjects.addAll(revisions);
  }

  @override
  Future<void> writeVerifiedCloudObjects(Map<String, String> revisions) async {
    verifiedObjects = Map.of(revisions);
  }

  @override
  Future<SnapshotLayout?> readLayout() async => layout;

  @override
  Future<void> writeLayout(SnapshotLayout layout) async {
    this.layout = layout;
  }

  @override
  Future<void> saveSyncPreview(CloudSyncPreparedPreview preview) async {
    syncPreview = preview;
  }

  @override
  Future<CloudSyncPreparedPreview?> readSyncPreview() async => syncPreview;

  @override
  Future<void> deleteSyncPreview() async => syncPreview = null;

  @override
  Future<void> saveRestorePreview(
    String snapshotId,
    CloudSyncPreparedRestore preview,
  ) async {
    restorePreviews[snapshotId] = preview;
  }

  @override
  Future<CloudSyncPreparedRestore?> readRestorePreview(
    String snapshotId,
  ) async => restorePreviews[snapshotId];

  @override
  Future<void> deleteRestorePreviews() async => restorePreviews.clear();

  @override
  Future<CloudSyncSnapshotData> captureLocal() async {
    captureCount++;
    StepProgress.add(1);
    return local;
  }

  @override
  Future<CloudSyncSnapshotData?> readBase() async => base;
  @override
  Future<void> stage(
    String operationId,
    CloudSyncSnapshotData snapshot, {
    CloudSyncSnapshotData? recoveryPoint,
    CloudSyncSnapshotData? base,
  }) async {
    staged = snapshot;
    stagedBases[operationId] = base ?? snapshot;
    stagedRecoveryPoints.add(recoveryPoint);
    stages[operationId] = snapshot;
    recoveryPoints[operationId] = recoveryPoint;
    baseRecoveryPoints[operationId] = this.base;
  }

  @override
  Future<CloudSyncSnapshotData> readStaged(String operationId) async =>
      stages[operationId]!;
  @override
  Future<CloudSyncSnapshotData> readStagedBase(String operationId) async =>
      stagedBases[operationId]!;
  @override
  Future<String> stagedFingerprint(String operationId) async =>
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  @override
  Future<CloudSyncSnapshotData?> readRecoveryPoint(String operationId) async =>
      recoveryPoints[operationId];
  @override
  Future<void> preflight(String operationId) async {}
  @override
  Future<void> apply(
    String operationId, {
    Future<void> Function()? beforeWriting,
  }) async {
    await beforeWriting?.call();
    await beforeApply?.call();
    local = staged!;
  }

  @override
  Future<void> rollback(String operationId) async {
    rollbacks++;
    staged = null;
    stages.remove(operationId);
    recoveryPoints.remove(operationId);
    baseRecoveryPoints.remove(operationId);
  }

  @override
  Future<void> rollbackForRecovery(
    String operationId, {
    bool keepEdits = false,
  }) async {
    rollbacks++;
    final recovery = recoveryPoints[operationId];
    if (recovery != null) local = recovery;
  }

  @override
  Future<void> restoreBaseForRecovery(String operationId) async {
    if (!baseRecoveryPoints.containsKey(operationId)) {
      throw StateError('base recovery state is missing');
    }
    base = baseRecoveryPoints[operationId];
  }

  @override
  Future<void> saveBase(
    CloudSyncSnapshotData snapshot,
    String snapshotId,
  ) async {
    if (failSaveBaseOnce) {
      failSaveBaseOnce = false;
      throw StateError('simulated base write crash');
    }
    base = snapshot;
    savedSnapshotId = snapshotId;
  }

  @override
  Future<void> completeOperation(
    String operationId, {
    required bool appliesLocally,
  }) async {
    if (failCompleteOnce) {
      failCompleteOnce = false;
      throw StateError('simulated operation cleanup failure');
    }
    stages.remove(operationId);
    recoveryPoints.remove(operationId);
    baseRecoveryPoints.remove(operationId);
  }
}
