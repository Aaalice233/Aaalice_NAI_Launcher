import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_client.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/sync_types.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync_data_adapter.dart';
import 'package:nai_launcher/data/services/precise_ref_portable_importer.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_error_reporter.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_ui_provider.dart';

import '../../helpers/log_capture.dart';

void main() {
  test(
    'redacts the full query and repeated key before bounding the log',
    () async {
      var state = const CloudSyncUiState();
      final reporter = CloudSyncErrorReporter(
        readState: () => state,
        writeState: (next) => state = next,
      );
      const endpoint = 'https://cloud.example.test/items';
      const apiKey = 'sync-fixture-key';
      final error = StateError(
        '$endpoint?api_key=$apiKey&login=bob&tags=${'x' * 600} '
        'retry saw $apiKey',
      );

      final logs = await captureLogs(() => reporter.record(error));

      expect(logs.single, contains('$endpoint retry saw [REDACTED]'));
      expect(logs.single, isNot(contains(apiKey)));
      expect(logs.single, isNot(contains('&login=')));
      expect(logs.single, isNot(contains('&tags=')));
    },
  );

  test('a service that turns requests away asks the user to wait', () {
    CloudBackendException refused(CloudBackendErrorKind kind, int status) =>
        CloudBackendException(kind, '', statusCode: status);

    for (final error in [
      refused(CloudBackendErrorKind.rateLimited, 429),
      // WebDAV services such as Nutstore, and GitHub.
      refused(CloudBackendErrorKind.invalidResponse, 503),
      refused(CloudBackendErrorKind.network, 503),
    ]) {
      expect(cloudSyncErrorMessage(error), 'backend.rateLimited');
    }
    expect(
      cloudSyncErrorMessage(
        refused(CloudBackendErrorKind.invalidResponse, 500),
      ),
      'backend.invalidResponse',
    );
  });

  test('an unreachable login service counts as a network failure', () {
    expect(
      cloudSyncErrorMessage(
        const CloudDriveOAuthException(
          CloudDriveOAuthFailureCode.networkUnavailable,
          '',
        ),
      ),
      cloudSyncErrorMessage(const CloudConnectionLostException('')),
    );
  });

  test('failures that have nothing to do with the connection say so', () {
    const rejected = CloudSyncPreflightException('Album identity mismatch');
    const locked = PathAccessException('note.json', OSError('in use', 32));

    expect(cloudSyncErrorMessage(rejected), 'format');
    expect(cloudSyncErrorMessage(locked), 'localFile');
    expect(
      cloudSyncErrorMessage(const CloudSyncRollbackException(rejected, locked)),
      'format',
    );
    expect(
      cloudSyncErrorMessage(
        const CloudSyncRollbackException(OperationCancelledException(), locked),
      ),
      'localFile',
    );
    expect(
      cloudSyncErrorMessage(const CloudSyncLocalSkillException('missing')),
      'localSkill',
    );
    expect(
      cloudSyncErrorMessage(const InvalidPreciseRefImageException()),
      'format',
    );
    expect(
      cloudSyncErrorMessage(
        const CloudDriveOAuthException(
          CloudDriveOAuthFailureCode.invalidGrant,
          'revoked',
        ),
      ),
      'backend.authentication',
    );
  });

  test('用户取消只结束当前操作，不算失败', () {
    var state = const CloudSyncUiState(
      activityStatus: CloudSyncActivityStatus.syncing,
      progress: CloudSyncProgressView(
        stage: 'uploading',
        objectName: 'settings.json',
        completedBytes: 1,
        totalBytes: 2,
        completedObjects: 1,
        totalObjects: 2,
      ),
    );
    CloudSyncErrorReporter(
      readState: () => state,
      writeState: (next) => state = next,
    ).record(const OperationCancelledException(), resetActivity: true);

    expect(state.activityStatus, CloudSyncActivityStatus.idle);
    expect(state.progress, isNull);
    expect(state.error, isNull);
    expect(state.logs, isEmpty);
  });
}
