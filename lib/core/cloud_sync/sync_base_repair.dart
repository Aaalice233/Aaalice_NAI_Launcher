import 'backend/cloud_sync_backend.dart';
import 'data_source.dart';
import 'models.dart';
import 'operation.dart';
import 'snapshot_transfer.dart';
import 'sync_types.dart';
import 'telemetry_log.dart';

/// Makes the base readable again if it was damaged. Its content was published
/// once and is still in the cloud, from where only the damaged part is fetched.
class SyncBaseRepair {
  const SyncBaseRepair({required this.dataSource, required this.transfer});

  final CloudSyncDataSource dataSource;
  final CloudSnapshotTransfer transfer;

  /// Returns whether anything had to be repaired.
  Future<bool> run(
    OperationToken token,
    SyncProgressCallback? onProgress,
  ) async {
    if (dataSource case final CloudSyncStateRepairer repairer
        when !await _isReadable()) {
      final snapshotId = await repairer.readBaseSnapshotId();
      final isRepaired =
          snapshotId != null &&
          await _downloadAgain(snapshotId, token, onProgress) &&
          await _isReadable();
      if (!isRepaired) await repairer.forgetBase();
      logCloudSyncMetrics(
        'Cloud sync found its base damaged: '
        '${isRepaired ? 'downloaded again' : 'forgotten'}',
      );
      return true;
    }
    return false;
  }

  Future<bool> _isReadable() async {
    try {
      await dataSource.readBase();
      return true;
    } on CloudFormatException {
      return false;
    }
  }

  /// Downloading stores every object, which replaces the damaged ones. Returns
  /// false if the cloud does not have that snapshot anymore.
  Future<bool> _downloadAgain(
    String snapshotId,
    OperationToken token,
    SyncProgressCallback? onProgress,
  ) async {
    try {
      await transfer.downloadId(snapshotId, token, onProgress);
      return true;
    } on CloudFormatException {
      await _requireWorkingCloud();
      return false;
    } on CloudBackendException catch (error) {
      switch (error.kind) {
        case CloudBackendErrorKind.notFound:
        // Content that does not match its name.
        case CloudBackendErrorKind.conflict:
          await _requireWorkingCloud();
          return false;
        default:
          rethrow;
      }
    }
  }

  /// The sign-in page of a network looks like a damaged backup, and a
  /// repository without access like a missing one, but HEAD does as well.
  Future<void> _requireWorkingCloud() async {
    if (await transfer.backend.readHead() case final head?) {
      SnapshotHead.decode(head.bytes);
    }
  }
}
