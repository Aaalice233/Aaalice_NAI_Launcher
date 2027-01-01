import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/cloud_drive_provider.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_client.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_config.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_models.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/outage_wait.dart';

import 'virtual_clock.dart';

const _outage = Duration(seconds: 30);

void main() {
  late VirtualClock clock;
  late _Tokens tokens;
  late Future<String> Function() accessToken;

  setUp(() {
    clock = VirtualClock();
    tokens = _Tokens(clock);
    OAuthCloudDriveProvider(
      id: CloudDriveOAuthProvider.oneDrive,
      config: CloudDriveOAuthConfig.forTesting(
        platform: CloudDriveOAuthPlatform.windows,
      ),
      tokens: tokens,
      backendBuilder: ({required accessTokenProvider, required namespace}) {
        accessToken = accessTokenProvider;
        return _Backend();
      },
    ).createBackend(accountId: 'account', namespace: 'namespace');
  });

  /// Asks for a token in an operation that has reached the cloud before.
  Future<String> tokenDuringTransfer() {
    final outage = clock.outageWait()..recordAnswer();
    return outage.run(() => accessToken());
  }

  test('a transfer waits for the network to renew its login', () async {
    tokens.failure = CloudDriveOAuthFailureCode.networkUnavailable;

    expect(await tokenDuringTransfer(), 'token');

    expect(clock.now, greaterThanOrEqualTo(_outage));
    expect(clock.now, lessThan(const Duration(seconds: 36)));
  });

  group('to the network,', () {
    late List<bool> changes;
    late OutageWait outage;
    setUp(() {
      changes = [];
      outage = clock.outageWait(onChanged: changes.add)..recordAnswer();
    });

    /// A request that fails while the network is away for [lasting].
    Future<void> requestWhileAway({required Duration lasting}) {
      final backAt = clock.now + lasting;
      return OutageWait.retry((_) async {
        if (clock.now >= backAt) return;
        outage.recordLoss();
        throw const CloudConnectionLostException('');
      });
    }

    test('a renewed login is an answer', () async {
      tokens.failure = CloudDriveOAuthFailureCode.networkUnavailable;

      await outage.run(() async {
        await accessToken();
        expect(changes, [true, false]);

        // More than what is left of the first minute.
        await requestWhileAway(lasting: const Duration(seconds: 50));
      });

      expect(clock.now, greaterThan(OutageWait.limit));
    });

    test('a stored login is none', () async {
      await outage.run(() async {
        final other = requestWhileAway(lasting: _outage);
        await clock.sleep(const Duration(seconds: 10));

        await accessToken();

        expect(changes, [true]);
        await other;
      });
    });
  });

  test('cancelling ends the wait for a login', () async {
    tokens.failure = CloudDriveOAuthFailureCode.networkUnavailable;
    final token = OperationToken();
    final cancelled = clock
        .sleep(const Duration(seconds: 10))
        .then((_) => token.cancel());

    await expectLater(
      token.runInScope(tokenDuringTransfer),
      throwsA(isA<OperationCancelledException>()),
    );

    await cancelled;
    expect(clock.now, const Duration(seconds: 10));
  });

  test('everything else reports the lost connection at once', () async {
    tokens.failure = CloudDriveOAuthFailureCode.networkUnavailable;

    await expectLater(
      accessToken(),
      throwsA(isA<CloudConnectionLostException>()),
    );

    expect(clock.now, Duration.zero);
  });

  test('a login that has ended is reported at once', () async {
    tokens.failure = CloudDriveOAuthFailureCode.invalidGrant;

    await expectLater(
      tokenDuringTransfer(),
      throwsA(
        isA<CloudDriveOAuthException>().having(
          (error) => error.requiresReauthentication,
          'requiresReauthentication',
          isTrue,
        ),
      ),
    );

    expect(clock.now, Duration.zero);
  });
}

/// Fails with [failure] until the network is back.
class _Tokens extends Fake implements CloudDriveOAuthTokenProvider {
  _Tokens(this._clock);

  final VirtualClock _clock;
  CloudDriveOAuthFailureCode? failure;

  @override
  Future<String> accessToken(
    CloudDriveOAuthProvider provider,
    String accountId,
  ) async {
    if (failure case final code? when _clock.now < _outage) {
      throw CloudDriveOAuthException(code, '');
    }
    return 'token';
  }
}

class _Backend extends Fake implements CloudSyncBackend {}
