import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/cloud_sync/backend/cloud_sync_backend.dart';
import '../../../core/cloud_sync/change_review.dart';
import '../../../core/cloud_sync/content_selection.dart';
import '../../../core/cloud_sync/oauth/cloud_drive_oauth_models.dart';
import 'cloud_sync_provider_wiring.dart';

enum CloudSyncBackendKind { webDav, github, googleDrive, oneDrive }

extension CloudSyncBackendKindX on CloudSyncBackendKind {
  // Keep the implementation and persisted account format while OAuth review
  // prevents offering Google Drive to new users.
  bool get acceptsNewConnections => this != CloudSyncBackendKind.googleDrive;

  bool get usesOAuth =>
      this == CloudSyncBackendKind.googleDrive ||
      this == CloudSyncBackendKind.oneDrive;

  CloudDriveOAuthProvider get oauthProvider => switch (this) {
    CloudSyncBackendKind.googleDrive => CloudDriveOAuthProvider.googleDrive,
    CloudSyncBackendKind.oneDrive => CloudDriveOAuthProvider.oneDrive,
    _ => throw StateError('$name does not use OAuth'),
  };
}

enum CloudSyncConnectionStatus { disconnected, restoring, connected }

enum CloudSyncActivityStatus { idle, syncing, paused }

enum CloudSyncCapabilityMode { bidirectional, manualBackupOnly }

enum CloudSyncConflictChoice { local, remote, keepBoth }

enum CloudSyncDataKind { settings, prompts, galleries, largeBinary }

const cloudSyncSelectableDataKinds = <CloudSyncDataKind>{
  CloudSyncDataKind.settings,
  CloudSyncDataKind.prompts,
  CloudSyncDataKind.galleries,
};

@immutable
class CloudSyncChangeSummary {
  const CloudSyncChangeSummary({
    required this.kind,
    required this.added,
    required this.modified,
    required this.deleted,
  });

  final CloudSyncDataKind kind;
  final int added;
  final int modified;
  final int deleted;
  int get total => added + modified + deleted;
}

enum CloudSyncPreviewPurpose { merge, pull, restore }

@immutable
class CloudSyncPreviewView {
  /// A merge, which is confirmed as a whole.
  const CloudSyncPreviewView({required this.changes})
    : purpose = CloudSyncPreviewPurpose.merge,
      snapshotId = null,
      items = const [],
      isBaseLost = false;

  /// A pull, or a restore of [snapshotId], confirmed item by item.
  const CloudSyncPreviewView.items(
    this.items, {
    this.snapshotId,
    this.isBaseLost = false,
  }) : purpose = snapshotId == null
           ? CloudSyncPreviewPurpose.pull
           : CloudSyncPreviewPurpose.restore,
       changes = const [];

  final CloudSyncPreviewPurpose purpose;
  final String? snapshotId;
  final List<CloudSyncChangeSummary> changes;
  final List<CloudSyncItemChange> items;

  /// 上次同步的记录损坏后丢失，分不清哪边改过。
  final bool isBaseLost;
  int get conflictSafeDeletionCount =>
      changes.fold(0, (sum, row) => sum + row.deleted);
}

/// What a finished pull or restore did to local data.
@immutable
class CloudSyncPullReport {
  const CloudSyncPullReport({required this.applied, this.kept = 0});

  final int applied;

  /// Accepted items left alone, because they were edited in the meantime.
  final int kept;
}

@immutable
class CloudSyncConnectionDraft {
  const CloudSyncConnectionDraft({
    required this.backend,
    this.serverUrl = '',
    this.username = '',
    this.secret = '',
    this.owner = '',
    this.repository = '',
    this.branch = 'main',
    this.path = '',
    this.allowInsecureHttp = false,
    this.accountId = '',
    this.accountLabel = '',
  });

  final CloudSyncBackendKind backend;
  final String serverUrl;
  final String username;
  final String secret;
  final String owner;
  final String repository;
  final String branch;
  final String path;
  final bool allowInsecureHttp;
  final String accountId;
  final String accountLabel;
}

@immutable
class CloudSyncCapabilityResult {
  const CloudSyncCapabilityResult({
    required this.succeeded,
    required this.mode,
    required this.message,
    this.supportsHistory = false,
    this.supportsDelete = false,
    this.warnings = const [],
  });

  const CloudSyncCapabilityResult.unavailable()
    : succeeded = false,
      mode = CloudSyncCapabilityMode.manualBackupOnly,
      message = '',
      supportsHistory = false,
      supportsDelete = false,
      warnings = const [];

  final bool succeeded;
  final CloudSyncCapabilityMode mode;
  final String message;
  final bool supportsHistory;
  final bool supportsDelete;
  final List<CloudBackendWarning> warnings;
}

@immutable
class CloudSyncConnectRequest {
  const CloudSyncConnectRequest({
    required this.connection,
    required this.dataKinds,
    this.contentSelection = const CloudSyncContentSelection(),
  });

  final CloudSyncConnectionDraft connection;
  final Set<CloudSyncDataKind> dataKinds;
  final CloudSyncContentSelection contentSelection;
}

enum CloudSyncInitialAction { upload, mergePreview }

@immutable
class CloudSyncProgressView {
  const CloudSyncProgressView({
    required this.stage,
    required this.objectName,
    required this.completedBytes,
    required this.totalBytes,
    required this.completedObjects,
    required this.totalObjects,
    this.reusedObjects = 0,
  });

  final String stage;
  final String objectName;
  final int completedBytes;
  final int totalBytes;
  final int completedObjects;
  final int totalObjects;
  final int reusedObjects;

  /// 没有总数时只有已处理的条数。
  String? get objectCount => switch ((completedObjects, totalObjects)) {
    (0, 0) => null,
    (final completed, 0) => '$completed',
    (final completed, final total) => '$completed / $total',
  };

  double? get fraction {
    if (stage == 'preparing') return null;
    if (totalBytes > 0) return completedBytes / totalBytes;
    if (totalObjects > 0) return completedObjects / totalObjects;
    return null;
  }
}

@immutable
class CloudSyncMetricsView {
  const CloudSyncMetricsView({
    required this.elapsedMilliseconds,
    required this.requestCount,
    required this.bytesRead,
    required this.bytesWritten,
    required this.hashPasses,
    required this.payloadReads,
    required this.localBytesRead,
    required this.localBytesWritten,
    required this.flushes,
    required this.stageMilliseconds,
  });

  final int elapsedMilliseconds;
  final int requestCount;
  final int bytesRead;
  final int bytesWritten;
  final int hashPasses;
  final int payloadReads;
  final int localBytesRead;
  final int localBytesWritten;
  final int flushes;
  final Map<String, int> stageMilliseconds;
}

@immutable
class CloudSyncLogEntry {
  const CloudSyncLogEntry({required this.time, required this.message});

  final DateTime time;
  final String message;
}

@immutable
class CloudSyncSnapshotView {
  const CloudSyncSnapshotView({
    required this.id,
    required this.createdAt,
    required this.objectCount,
  });

  final String id;
  final DateTime createdAt;
  final int objectCount;
}

@immutable
class CloudSyncConflictView {
  const CloudSyncConflictView({
    required this.id,
    required this.kind,
    required this.title,
    required this.baseSummary,
    required this.localSummary,
    required this.remoteSummary,
    this.choice,
  });

  final String id;
  final CloudSyncDataKind kind;
  final String title;
  final String baseSummary;
  final String localSummary;
  final String remoteSummary;
  final CloudSyncConflictChoice? choice;

  CloudSyncConflictChoice get effectiveChoice =>
      choice ??
      (kind == CloudSyncDataKind.largeBinary
          ? CloudSyncConflictChoice.keepBoth
          : CloudSyncConflictChoice.local);
}

@immutable
class CloudSyncUiState {
  const CloudSyncUiState({
    this.connectionStatus = CloudSyncConnectionStatus.disconnected,
    this.activityStatus = CloudSyncActivityStatus.idle,
    this.backend,
    this.accountId,
    this.accountLabel,
    this.deviceName,
    this.lastSync,
    this.remoteRevision,
    this.capabilityMode = CloudSyncCapabilityMode.bidirectional,
    this.supportsHistory = true,
    this.supportsDelete = true,
    this.capabilityWarnings = const [],
    this.progress,
    this.metrics,
    this.logs = const [],
    this.snapshots = const [],
    this.conflicts = const [],
    this.remoteExists,
    this.pendingPreview,
    this.pendingFfdkjInstall = false,
    this.contentSelection = const CloudSyncContentSelection(),
    this.error,
  });

  final CloudSyncConnectionStatus connectionStatus;
  final CloudSyncActivityStatus activityStatus;
  final CloudSyncBackendKind? backend;
  final String? accountId;
  final String? accountLabel;
  final String? deviceName;
  final DateTime? lastSync;
  final String? remoteRevision;
  final CloudSyncCapabilityMode capabilityMode;
  final bool supportsHistory;
  final bool supportsDelete;
  final List<CloudBackendWarning> capabilityWarnings;
  final CloudSyncProgressView? progress;
  final CloudSyncMetricsView? metrics;
  final List<CloudSyncLogEntry> logs;
  final List<CloudSyncSnapshotView> snapshots;
  final List<CloudSyncConflictView> conflicts;
  final bool? remoteExists;
  final CloudSyncPreviewView? pendingPreview;
  final bool pendingFfdkjInstall;
  final CloudSyncContentSelection contentSelection;
  final String? error;

  bool get isConnected =>
      connectionStatus == CloudSyncConnectionStatus.connected;
  bool get needsConflictResolution => conflicts.isNotEmpty;
  bool get isBusy =>
      connectionStatus == CloudSyncConnectionStatus.restoring ||
      activityStatus != CloudSyncActivityStatus.idle;
  bool get needsPreviewConfirmation => pendingPreview != null;

  void ensureNoPendingPreview() {
    if (pendingPreview != null) {
      throw StateError('Confirm or finish the pending preview first.');
    }
  }

  void ensureRestoreAvailable() {
    if (capabilityMode == CloudSyncCapabilityMode.manualBackupOnly ||
        !supportsHistory) {
      throw StateError('Snapshot restore is unavailable on this backend.');
    }
  }

  CloudSyncUiState copyWith({
    CloudSyncConnectionStatus? connectionStatus,
    CloudSyncActivityStatus? activityStatus,
    CloudSyncBackendKind? backend,
    String? accountId,
    String? accountLabel,
    String? deviceName,
    DateTime? lastSync,
    String? remoteRevision,
    CloudSyncCapabilityMode? capabilityMode,
    bool? supportsHistory,
    bool? supportsDelete,
    List<CloudBackendWarning>? capabilityWarnings,
    CloudSyncProgressView? progress,
    CloudSyncMetricsView? metrics,
    List<CloudSyncLogEntry>? logs,
    List<CloudSyncSnapshotView>? snapshots,
    List<CloudSyncConflictView>? conflicts,
    bool? remoteExists,
    CloudSyncPreviewView? pendingPreview,
    bool? pendingFfdkjInstall,
    CloudSyncContentSelection? contentSelection,
    String? error,
    bool clearProgress = false,
    bool clearError = false,
    bool clearPendingPreview = false,
    bool clearRemoteRevision = false,
  }) => CloudSyncUiState(
    connectionStatus: connectionStatus ?? this.connectionStatus,
    activityStatus: activityStatus ?? this.activityStatus,
    backend: backend ?? this.backend,
    accountId: accountId ?? this.accountId,
    accountLabel: accountLabel ?? this.accountLabel,
    deviceName: deviceName ?? this.deviceName,
    lastSync: lastSync ?? this.lastSync,
    remoteRevision: clearRemoteRevision
        ? null
        : remoteRevision ?? this.remoteRevision,
    capabilityMode: capabilityMode ?? this.capabilityMode,
    supportsHistory: supportsHistory ?? this.supportsHistory,
    supportsDelete: supportsDelete ?? this.supportsDelete,
    capabilityWarnings: capabilityWarnings ?? this.capabilityWarnings,
    progress: clearProgress ? null : progress ?? this.progress,
    metrics: metrics ?? this.metrics,
    logs: logs ?? this.logs,
    snapshots: snapshots ?? this.snapshots,
    conflicts: conflicts ?? this.conflicts,
    remoteExists: remoteExists ?? this.remoteExists,
    pendingPreview: clearPendingPreview
        ? null
        : pendingPreview ?? this.pendingPreview,
    pendingFfdkjInstall: pendingFfdkjInstall ?? this.pendingFfdkjInstall,
    contentSelection: contentSelection ?? this.contentSelection,
    error: clearError ? null : error ?? this.error,
  );
}

abstract interface class CloudSyncUiPort {
  Future<CloudSyncCapabilityResult> testConnection(
    CloudSyncConnectionDraft connection,
  );

  Future<void> detectRemote(CloudSyncConnectionDraft connection);

  Future<void> connect(CloudSyncConnectRequest request);

  Future<CloudSyncConnectionDraft> authorizeCloudDrive(
    CloudSyncBackendKind backend,
  );

  Future<void> cancelCloudDriveAuthorization(CloudSyncBackendKind backend);

  Future<void> discardCloudDriveAuthorization(
    CloudSyncConnectionDraft connection,
  );

  Future<void> pushNow();

  /// Completes with null when the pull waits for [confirmPreview].
  Future<CloudSyncPullReport?> pullNow();

  Future<void> applyPendingPreview();

  Future<void> pause();

  Future<void> resume();

  Future<void> cancel();

  /// Completes with null when the restore waits for [confirmPreview].
  Future<CloudSyncPullReport?> previewRestoreSnapshot(String snapshotId);

  /// Makes the [accepted] changes of the pending pull or restore.
  Future<CloudSyncPullReport> confirmPreview(Set<String> accepted);

  Future<void> discardPreview();

  Future<void> refreshHistory();

  Future<void> deleteRemoteNamespace();

  Future<void> updateContentSelection(CloudSyncContentSelection selection);

  Future<void> rebuildCompactBackup();

  Future<void> disconnect();

  Future<void> resolveConflict(
    String conflictId,
    CloudSyncConflictChoice choice,
  );

  Future<void> resolveAllConflicts(CloudSyncConflictChoice choice);

  Future<void> respondToFfdkjInstallIntent({required bool install});
}

/// Test/embedding adapter whose operations are unsupported unless overridden.
class CloudSyncUiPortAdapter implements CloudSyncUiPort {
  const CloudSyncUiPortAdapter();

  @override
  Future<CloudSyncCapabilityResult> testConnection(
    CloudSyncConnectionDraft connection,
  ) async => const CloudSyncCapabilityResult.unavailable();

  @override
  Future<void> cancel() => _unavailable();

  @override
  Future<void> applyPendingPreview() => _unavailable();

  @override
  Future<void> connect(CloudSyncConnectRequest request) => _unavailable();

  @override
  Future<CloudSyncConnectionDraft> authorizeCloudDrive(
    CloudSyncBackendKind backend,
  ) => _unavailable();

  @override
  Future<void> cancelCloudDriveAuthorization(CloudSyncBackendKind backend) =>
      _unavailable();

  @override
  Future<void> discardCloudDriveAuthorization(
    CloudSyncConnectionDraft connection,
  ) => _unavailable();

  @override
  Future<void> deleteRemoteNamespace() => _unavailable();

  @override
  Future<void> updateContentSelection(CloudSyncContentSelection selection) =>
      _unavailable();

  @override
  Future<void> rebuildCompactBackup() => _unavailable();

  @override
  Future<void> detectRemote(CloudSyncConnectionDraft connection) =>
      _unavailable();

  @override
  Future<void> disconnect() => _unavailable();

  @override
  Future<void> pause() => _unavailable();

  @override
  Future<void> refreshHistory() => _unavailable();

  @override
  Future<void> resolveAllConflicts(CloudSyncConflictChoice choice) =>
      _unavailable();

  @override
  Future<void> resolveConflict(
    String conflictId,
    CloudSyncConflictChoice choice,
  ) => _unavailable();

  @override
  Future<CloudSyncPullReport?> previewRestoreSnapshot(String snapshotId) =>
      _unavailable();

  @override
  Future<CloudSyncPullReport> confirmPreview(Set<String> accepted) =>
      _unavailable();

  @override
  Future<void> discardPreview() => _unavailable();

  @override
  Future<void> respondToFfdkjInstallIntent({required bool install}) =>
      _unavailable();

  @override
  Future<void> resume() => _unavailable();

  @override
  Future<void> pushNow() => _unavailable();

  @override
  Future<CloudSyncPullReport?> pullNow() => _unavailable();

  Future<T> _unavailable<T>() async {
    throw StateError('Cloud sync service is not connected.');
  }
}

final cloudSyncUiPortProvider = Provider<CloudSyncUiPort>(
  (ref) => ref.watch(cloudSyncApplicationServiceProvider),
);

final cloudSyncUiStateProvider = Provider<CloudSyncUiState>(
  (ref) => ref.watch(cloudSyncApplicationStateProvider),
);
