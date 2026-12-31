import '../../../core/cloud_sync/backend/cloud_sync_backend.dart';
import '../../../core/cloud_sync/data_source.dart';
import '../../../core/cloud_sync/models.dart';
import '../../../core/cloud_sync/oauth/cloud_drive_oauth_client.dart';
import '../../../core/cloud_sync/operation.dart';
import '../../../core/cloud_sync/sync_types.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/log_redaction.dart';
import 'cloud_sync_operation_runner.dart';
import 'cloud_sync_ui_provider.dart';

class CloudSyncErrorReporter {
  const CloudSyncErrorReporter({
    required this.readState,
    required this.writeState,
  });

  final CloudSyncStateReader readState;
  final CloudSyncStateWriter writeState;

  void record(Object error, {bool resetActivity = false}) {
    if (error is OperationCancelledException) {
      AppLogger.i('Cloud sync operation cancelled', 'CloudSync');
      if (resetActivity) {
        writeState(
          readState().copyWith(
            activityStatus: CloudSyncActivityStatus.idle,
            clearProgress: true,
          ),
        );
      }
      return;
    }
    final detail = redactLogText(
      error.toString(),
    ).replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
    AppLogger.e(
      'Cloud sync operation failed: type=${error.runtimeType}, '
          'detail=${detail.length > 500 ? detail.substring(0, 500) : detail}',
      'CloudSync',
    );
    final state = readState();
    final message = cloudSyncErrorMessage(error);
    if (!resetActivity && state.error == message) return;
    writeState(
      state.copyWith(
        activityStatus: resetActivity ? CloudSyncActivityStatus.idle : null,
        clearProgress: resetActivity,
        error: message,
        logs: [
          ...state.logs.length > 99
              ? state.logs.sublist(state.logs.length - 99)
              : state.logs,
          CloudSyncLogEntry(time: DateTime.now(), message: message),
        ],
      ),
    );
  }
}

String cloudSyncErrorMessage(Object error) => switch (error) {
  // An overloaded service, or Nutstore once its request limit is used up.
  CloudBackendException(statusCode: 503) =>
    'backend.${CloudBackendErrorKind.rateLimited.name}',
  CloudBackendException(kind: final kind) => 'backend.${kind.name}',
  CloudDriveOAuthException(
    code: CloudDriveOAuthFailureCode.authorizationFailed,
  ) =>
    'oauth.authorizationFailed',
  CloudPreviewStaleException() ||
  CloudSyncLocalDataChangedException() => 'previewStale',
  CloudFormatException() => 'format',
  FormatException() => 'configuration',
  StateError() => 'state',
  _ => 'unknown',
};
