import 'dart:convert';

import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_client.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_config.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_models.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/mobile_oauth_clients.dart';
import 'package:flutter_appauth/flutter_appauth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';

void main() {
  const tenantId = '9188040d-6c67-4c5b-b112-36a304b66dad';
  const clientId = 'microsoft-client';
  final config = CloudDriveOAuthProviderConfig(
    provider: CloudDriveOAuthProvider.oneDrive,
    platform: CloudDriveOAuthPlatform.android,
    clientId: clientId,
    clientSecret: null,
    redirectUri: Uri.parse(
      'com.aaalice.nailauncher.oauth://oauth2redirect/microsoft',
    ),
    authorizationEndpoint: Uri.parse(
      'https://login.microsoftonline.com/common/oauth2/v2.0/authorize',
    ),
    tokenEndpoint: Uri.parse(
      'https://login.microsoftonline.com/common/oauth2/v2.0/token',
    ),
    revocationEndpoint: null,
    issuer: Uri.parse('https://login.microsoftonline.com/common/v2.0'),
    scopes: const <String>[
      'openid',
      'profile',
      'offline_access',
      'Files.ReadWrite.AppFolder',
    ],
  );

  test(
    'OneDrive exchanges the authorization code with explicit endpoints',
    () async {
      final appAuth = _FakeFlutterAppAuth();
      appAuth.authorizationResponse = const AuthorizationResponse(
        authorizationCode: 'authorization-code',
        codeVerifier: 'code-verifier',
      );
      appAuth.tokenResponses.add(
        TokenResponse(
          'access-token',
          'refresh-token',
          DateTime.utc(2026, 9, 2, 11),
          _jwt(<String, Object?>{
            'oid': 'object-id',
            'tid': tenantId,
            'preferred_username': 'person@example.com',
          }),
          'Bearer',
          null,
          null,
        ),
      );
      final client = AppAuthOneDriveOAuthClient(
        config: config,
        appAuth: appAuth,
      );

      final session = await client.authenticate();

      expect(session.accountId, '$tenantId:object-id');
      expect(session.displayIdentifier, 'person@example.com');
      final authorizationRequest = appAuth.authorizationRequests.single;
      final tokenRequest = appAuth.tokenRequests.single;
      expect(authorizationRequest.issuer, isNull);
      expect(
        authorizationRequest.serviceConfiguration?.authorizationEndpoint,
        config.authorizationEndpoint.toString(),
      );
      expect(tokenRequest.issuer, isNull);
      expect(
        tokenRequest.serviceConfiguration?.tokenEndpoint,
        config.tokenEndpoint.toString(),
      );
      expect(tokenRequest.authorizationCode, 'authorization-code');
      expect(tokenRequest.codeVerifier, 'code-verifier');
      expect(tokenRequest.nonce, authorizationRequest.nonce);
    },
  );

  test('OneDrive refresh preserves an unrotated refresh token', () async {
    final appAuth = _FakeFlutterAppAuth();
    appAuth.tokenResponses.add(
      TokenResponse(
        'new-access-token',
        null,
        DateTime.utc(2026, 9, 2, 12),
        null,
        'Bearer',
        null,
        null,
      ),
    );
    final client = AppAuthOneDriveOAuthClient(config: config, appAuth: appAuth);
    final current = CloudDriveOAuthSession(
      provider: CloudDriveOAuthProvider.oneDrive,
      accountId: '$tenantId:object-id',
      displayIdentifier: 'person@example.com',
      accessToken: 'old-access-token',
      refreshToken: 'old-refresh-token',
      expiresAt: DateTime.utc(2026, 9, 2, 10),
    );

    final refreshed = await client.refresh(current);

    expect(refreshed.accessToken, 'new-access-token');
    expect(refreshed.refreshToken, 'old-refresh-token');
    final request = appAuth.tokenRequests.single;
    expect(request.refreshToken, 'old-refresh-token');
    expect(
      request.serviceConfiguration?.tokenEndpoint,
      config.tokenEndpoint.toString(),
    );
  });

  group('a login that cannot be renewed', () {
    CloudDriveOAuthSession expired(CloudDriveOAuthProvider provider) =>
        CloudDriveOAuthSession(
          provider: provider,
          accountId: 'account',
          displayIdentifier: 'person@example.com',
          accessToken: 'old-access-token',
          refreshToken: 'old-refresh-token',
          expiresAt: DateTime.utc(2026, 9, 2, 10),
        );

    Matcher failsWith(CloudDriveOAuthFailureCode code) => throwsA(
      isA<CloudDriveOAuthException>().having(
        (error) => error.code,
        'code',
        code,
      ),
    );

    for (final (platform, type, code) in [
      ('Android', '0', '3'),
      ('macOS', 'org.openid.appauth.general', '-5'),
    ]) {
      test('is told from a lost connection by AppAuth on $platform', () async {
        final appAuth = _FakeFlutterAppAuth()
          ..tokenFailure = FlutterAppAuthPlatformErrorDetails(
            type: type,
            code: code,
          );
        final client = AppAuthOneDriveOAuthClient(
          config: config,
          appAuth: appAuth,
        );

        await expectLater(
          client.refresh(expired(CloudDriveOAuthProvider.oneDrive)),
          failsWith(CloudDriveOAuthFailureCode.networkUnavailable),
        );
      });
    }

    test('still has to be renewed when the server says so', () async {
      final appAuth = _FakeFlutterAppAuth()
        ..tokenFailure = FlutterAppAuthPlatformErrorDetails(
          type: '2',
          code: '2002',
          error: FlutterAppAuthOAuthError.invalidGrant,
        );
      final client = AppAuthOneDriveOAuthClient(
        config: config,
        appAuth: appAuth,
      );

      await expectLater(
        client.refresh(expired(CloudDriveOAuthProvider.oneDrive)),
        failsWith(CloudDriveOAuthFailureCode.invalidGrant),
      );
    });

    for (final (description, code) in [
      ('7: ', CloudDriveOAuthFailureCode.networkUnavailable),
      ('15: Timed out', CloudDriveOAuthFailureCode.networkUnavailable),
      ('17: API not connected', CloudDriveOAuthFailureCode.authorizationFailed),
      (null, CloudDriveOAuthFailureCode.authorizationFailed),
    ]) {
      test('keeps its Google account after "$description"', () async {
        final client = GoogleSignInAndroidCloudDriveOAuthClient(
          config: CloudDriveOAuthProviderConfig(
            provider: CloudDriveOAuthProvider.googleDrive,
            platform: CloudDriveOAuthPlatform.android,
            clientId: 'google-client',
            clientSecret: null,
            redirectUri: config.redirectUri,
            authorizationEndpoint: config.authorizationEndpoint,
            tokenEndpoint: config.tokenEndpoint,
            revocationEndpoint: null,
            issuer: config.issuer,
            scopes: const [],
          ),
          signIn: _FailingGoogleSignIn(
            GoogleSignInException(
              code: GoogleSignInExceptionCode.unknownError,
              description: description,
            ),
          ),
        );

        await expectLater(
          client.refresh(expired(CloudDriveOAuthProvider.googleDrive)),
          failsWith(code),
        );
      });
    }
  });
}

String _jwt(Map<String, Object?> claims) {
  String encode(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${encode(<String, Object?>{'alg': 'RS256', 'typ': 'JWT'})}.'
      '${encode(claims)}.signature';
}

final class _FakeFlutterAppAuth extends FlutterAppAuth {
  AuthorizationResponse? authorizationResponse;
  final List<TokenResponse> tokenResponses = <TokenResponse>[];
  final List<AuthorizationRequest> authorizationRequests =
      <AuthorizationRequest>[];
  final List<TokenRequest> tokenRequests = <TokenRequest>[];
  FlutterAppAuthPlatformErrorDetails? tokenFailure;

  @override
  Future<AuthorizationResponse> authorize(AuthorizationRequest request) async {
    authorizationRequests.add(request);
    final response = authorizationResponse;
    if (response == null) {
      throw StateError('Missing authorization response');
    }
    return response;
  }

  @override
  Future<TokenResponse> token(TokenRequest request) async {
    tokenRequests.add(request);
    if (tokenFailure case final details?) {
      throw FlutterAppAuthPlatformException(
        code: 'token_failed',
        platformErrorDetails: details,
      );
    }
    if (tokenResponses.isEmpty) {
      throw StateError('Missing token response');
    }
    return tokenResponses.removeAt(0);
  }
}

final class _FailingGoogleSignIn extends Fake implements GoogleSignIn {
  _FailingGoogleSignIn(this._error);

  final GoogleSignInException _error;

  @override
  Future<void> initialize({
    String? clientId,
    String? serverClientId,
    String? nonce,
    String? hostedDomain,
  }) async {}

  @override
  Future<GoogleSignInAccount?>? attemptLightweightAuthentication({
    bool reportAllExceptions = false,
  }) => Future.error(_error);
}
