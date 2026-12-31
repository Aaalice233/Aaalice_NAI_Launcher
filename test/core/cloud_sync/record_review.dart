import 'package:nai_launcher/core/cloud_sync/change_review.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';

/// Treats every record as one item, for sources that hold plain records.
mixin RecordReview implements CloudSyncReviewableDataSource {
  @override
  Future<CloudSyncChangeReview> reviewChanges({
    required CloudSyncSnapshotData local,
    required CloudSyncSnapshotData target,
    required CloudSyncSnapshotData? base,
    bool targetIsComplete = false,
  }) async => CloudSyncChangeReview(
    local: local,
    target: target,
    base: base,
    changes: [
      for (final id in {...local.records.keys, ...target.records.keys})
        if (_live(local, id) != _live(target, id))
          CloudSyncItemChange(
            id: id,
            category: CloudSyncItemCategory.settings,
            type: CloudSyncItemType.other,
            title: id,
            kind: _live(target, id) == null
                ? CloudSyncItemChangeKind.deleted
                : _live(local, id) == null
                ? CloudSyncItemChangeKind.added
                : CloudSyncItemChangeKind.modified,
            origin: CloudSyncChangeOrigin.unknown,
          ),
    ],
  );

  @override
  Future<CloudSyncChangeSelection> selectChanges(
    CloudSyncChangeReview review, {
    required Set<String> accepted,
    required bool reread,
  }) async {
    final current = reread ? await captureLocal() : review.local;
    final kept = {
      for (final id in accepted)
        if (_live(current, id) != _live(review.local, id)) id,
    };
    final chosen = accepted.difference(kept);
    return CloudSyncChangeSelection(
      local: current,
      keptIds: kept,
      result: CloudSyncSnapshotData([
        for (final id in {
          ...current.records.keys,
          ...review.target.records.keys,
        })
          ?(chosen.contains(id) || _live(current, id) == null
                  ? review.target
                  : current)
              .records[id],
      ]),
    );
  }

  static CloudSyncRecord? _live(CloudSyncSnapshotData snapshot, String id) {
    final record = snapshot.records[id];
    return record == null || record.deleted ? null : record;
  }
}

/// Answers every question with "take the backup".
extension TakeEverything on SyncCoordinator {
  Future<SyncOutcome> pullEverything({
    OperationToken? token,
    SyncProgressCallback? onProgress,
  }) async {
    final pulled = await pull(token: token, onProgress: onProgress);
    return pulled.outcome ??
        await confirmPull(
          pulled.review.everyId,
          token: token,
          onProgress: onProgress,
        );
  }

  Future<SyncOutcome> restoreEverything(
    String snapshotId, {
    OperationToken? token,
  }) async {
    final review = await previewRestore(snapshotId, token: token);
    return restore(snapshotId, accepted: review.everyId, token: token);
  }
}
