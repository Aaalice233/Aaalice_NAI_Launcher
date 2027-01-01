import 'backend/cloud_sync_backend.dart';
import 'oauth/cloud_drive_oauth_client.dart';
import 'oauth/cloud_drive_oauth_config.dart';
import 'oauth/cloud_drive_oauth_models.dart';
import 'outage_wait.dart';

/// Authenticates a cloud-drive destination and creates its storage adapter.
///
/// Sync policy and snapshot semantics deliberately remain outside this layer;
/// Google Drive and OneDrive only provide identity, tokens, capability claims,
/// and file operations to the shared cloud-sync engine.
abstract interface class CloudDriveProvider {
  CloudDriveOAuthProvider get id;

  CloudDriveOAuthConfigDiagnostic diagnose();

  Future<CloudDriveOAuthSession> connect();

  Future<void> cancelConnect();

  CloudSyncBackend createBackend({
    required String accountId,
    required String namespace,
  });

  Future<void> disconnect(String accountId);
}

typedef CloudDriveBackendBuilder =
    CloudSyncBackend Function({
      required Future<String> Function() accessTokenProvider,
      required String namespace,
    });

final class OAuthCloudDriveProvider implements CloudDriveProvider {
  OAuthCloudDriveProvider({
    required this.id,
    required CloudDriveOAuthConfig config,
    required CloudDriveOAuthTokenProvider tokens,
    required CloudDriveBackendBuilder backendBuilder,
  }) : _config = config,
       _tokens = tokens,
       _backendBuilder = backendBuilder;

  @override
  final CloudDriveOAuthProvider id;
  final CloudDriveOAuthConfig _config;
  final CloudDriveOAuthTokenProvider _tokens;
  final CloudDriveBackendBuilder _backendBuilder;

  @override
  CloudDriveOAuthConfigDiagnostic diagnose() => _config.diagnose(id);

  @override
  Future<CloudDriveOAuthSession> connect() async {
    final diagnostic = diagnose();
    if (!diagnostic.isConfigured) {
      throw CloudDriveOAuthException(
        CloudDriveOAuthFailureCode.notConfigured,
        diagnostic.reasons.join('\n'),
      );
    }
    final session = await _tokens.connect(id);
    if (session.provider != id) {
      throw const CloudDriveOAuthException(
        CloudDriveOAuthFailureCode.malformedResponse,
        'OAuth provider identity changed during connection',
      );
    }
    return session;
  }

  @override
  Future<void> cancelConnect() => _tokens.cancelConnect(id);

  @override
  CloudSyncBackend createBackend({
    required String accountId,
    required String namespace,
  }) {
    if (accountId.trim().isEmpty) {
      throw ArgumentError.value(accountId, 'accountId', 'must not be empty');
    }
    return _backendBuilder(
      accessTokenProvider: () => _accessToken(accountId),
      namespace: namespace,
    );
  }

  /// Tokens expire during long transfers, and renewing one needs the network
  /// like any other request.
  Future<String> _accessToken(String accountId) => OutageWait.retry((
    isRepeat,
  ) async {
    try {
      final token = await _tokens.accessToken(id, accountId);
      // The first attempt may have found a stored token that is still valid.
      if (isRepeat) OutageWait.current?.recordAnswer();
      return token;
    } on CloudDriveOAuthException catch (error) {
      if (error.code != CloudDriveOAuthFailureCode.networkUnavailable) rethrow;
      throw CloudConnectionLostException('无法连接登录服务，请检查网络或代理后重试。', cause: error);
    }
  });

  @override
  Future<void> disconnect(String accountId) =>
      _tokens.disconnect(id, accountId);
}

final class CloudDriveProviderRegistry {
  CloudDriveProviderRegistry(Iterable<CloudDriveProvider> providers)
    : _providers = Map.unmodifiable({
        for (final provider in providers) provider.id: provider,
      }) {
    if (_providers.length != providers.length) {
      throw ArgumentError('Duplicate cloud-drive provider');
    }
  }

  final Map<CloudDriveOAuthProvider, CloudDriveProvider> _providers;

  CloudDriveProvider require(CloudDriveOAuthProvider id) {
    final provider = _providers[id];
    if (provider == null) {
      throw CloudDriveOAuthException(
        CloudDriveOAuthFailureCode.platformUnsupported,
        'Cloud-drive provider ${id.id} is unavailable on this platform',
      );
    }
    return provider;
  }
}
