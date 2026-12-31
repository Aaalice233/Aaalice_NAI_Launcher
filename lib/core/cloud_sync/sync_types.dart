import 'change_review.dart';
import 'data_source.dart';
import 'merge.dart';
import 'operation.dart';

typedef SyncProgressCallback = void Function(SyncProgress progress);

class CloudPreviewStaleException implements Exception {
  const CloudPreviewStaleException();

  @override
  String toString() => 'CloudPreviewStaleException';
}

class SyncPreview {
  const SyncPreview({
    required this.localSnapshot,
    required this.snapshot,
    required this.conflicts,
    required this.remoteRevision,
    required this.remoteSnapshotId,
    required this.remoteSnapshot,
  });

  final CloudSyncSnapshotData localSnapshot;
  final CloudSyncSnapshotData snapshot;
  final List<MergeConflict<CloudSyncRecord>> conflicts;
  final String? remoteRevision;
  final String? remoteSnapshotId;
  final CloudSyncSnapshotData? remoteSnapshot;

  bool get canApply => conflicts.isEmpty;
}

class SyncOutcome {
  const SyncOutcome({
    required this.snapshotId,
    required this.uploaded,
    required this.snapshot,
    this.keptIds = const {},
  });
  final String snapshotId;
  final bool uploaded;
  final CloudSyncSnapshotData snapshot;

  /// Accepted items left as they are, because they were edited meanwhile.
  final Set<String> keptIds;
}

/// What a pull did, or what it has to ask first.
class PullResult {
  const PullResult(this.review, {this.outcome});
  final CloudSyncChangeReview review;

  /// Null while [review] waits to be confirmed.
  final SyncOutcome? outcome;
}

class DeferredSyncConflictException implements Exception {
  const DeferredSyncConflictException(this.conflicts);
  final List<MergeConflict<CloudSyncRecord>> conflicts;
  @override
  String toString() =>
      'DeferredSyncConflictException(${conflicts.length} conflicts)';
}

class CloudSyncRollbackException implements Exception {
  const CloudSyncRollbackException(this.originalError, this.rollbackError);
  final Object originalError;
  final Object rollbackError;
  @override
  String toString() =>
      'Cloud sync failed: $originalError; rollback also failed: $rollbackError';
}

class SnapshotHistoryEntry {
  const SnapshotHistoryEntry({
    required this.id,
    required this.createdAt,
    required this.objectCount,
  });
  final String id;
  final DateTime createdAt;
  final int objectCount;
}
