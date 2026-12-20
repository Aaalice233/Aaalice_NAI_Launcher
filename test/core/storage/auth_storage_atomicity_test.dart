import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/crypto/nai_crypto_service.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint.dart';
import 'package:nai_launcher/core/network/nai_api_endpoint_service.dart';
import 'package:nai_launcher/core/services/auth_error_service.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/core/storage/secure_storage_unavailable_exception.dart';
import 'package:nai_launcher/data/datasources/remote/nai_auth_api_service.dart';
import 'package:nai_launcher/data/models/auth/saved_account.dart';
import 'package:nai_launcher/data/services/account_manager_provider.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _tokenA = 'pst-account-a-token-123456';
const _tokenB = 'pst-account-b-token-789012';
const _jwtB = 'header.payload.signatureB';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FaultInjectingSecureStorage rawStorage;
  late SecureStorageService service;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'auto_login': true});
    rawStorage = _FaultInjectingSecureStorage();
    service = SecureStorageService(storage: rawStorage);
    await service.clearAll();
  });

  Future<void> simulateColdRestart() async {
    // Clears the process-wide memory cache without mutating rawStorage.backing.
    SecureStorageService.clearMemoryCacheForTesting();
  }

  group('SecureStorageService atomic active-session persistence', () {
    test(
      'saveAuth persists one versioned atomic JSON record and cleans legacy keys',
      () async {
        final expiry = DateTime.utc(2030, 1, 2, 3, 4, 5);
        await service.saveAuth(
          accessToken: _tokenA,
          expiry: expiry,
          email: 'alice@example.invalid',
        );

        final activeKeys = rawStorage.backing.keys.toList();
        expect(activeKeys, hasLength(1));
        expect(activeKeys, isNot(contains(StorageKeys.accessToken)));
        expect(activeKeys, isNot(contains(StorageKeys.tokenExpiry)));
        expect(activeKeys, isNot(contains(StorageKeys.userEmail)));

        final decoded =
            jsonDecode(rawStorage.backing.values.single)
                as Map<String, dynamic>;
        expect(decoded['version'], 1);
        expect(decoded['accessToken'], _tokenA);
        expect(decoded['tokenExpiry'], expiry.toIso8601String());
        expect(decoded['userEmail'], 'alice@example.invalid');

        // Cold restart (fresh cache / process) reads the same coherent record.
        await simulateColdRestart();
        final coldService = SecureStorageService(storage: rawStorage);
        expect(await coldService.getAccessToken(), _tokenA);
        expect(await coldService.getTokenExpiry(), expiry);
        expect(await coldService.getUserEmail(), 'alice@example.invalid');
      },
    );

    test(
      'failed saveAuth propagates error and does not poison memory cache or overwrite previous durable session',
      () async {
        final expiryA = DateTime.utc(2030, 1, 1);
        await service.saveAuth(
          accessToken: _tokenA,
          expiry: expiryA,
          email: 'alice@example.invalid',
        );

        rawStorage.failNextWrite = const SecureStorageUnavailableException(
          SecureStorageStep.writeFile,
          osErrorCode: 5,
        );

        await expectLater(
          service.saveAuth(
            accessToken: _tokenB,
            expiry: DateTime.utc(2031, 1, 1),
            email: 'bob@example.invalid',
          ),
          throwsA(isA<SecureStorageUnavailableException>()),
        );

        // In-memory hot reads must still reflect Account A, not failed Account B.
        expect(await service.getAccessToken(), _tokenA);
        expect(await service.getTokenExpiry(), expiryA);
        expect(await service.getUserEmail(), 'alice@example.invalid');

        // Cold restart must also see Account A coherently.
        await simulateColdRestart();
        final coldService = SecureStorageService(storage: rawStorage);
        expect(await coldService.getAccessToken(), _tokenA);
        expect(await coldService.getTokenExpiry(), expiryA);
        expect(await coldService.getUserEmail(), 'alice@example.invalid');
      },
    );

    test(
      'migrates legacy 3-key storage cleanly on cold start and removes legacy keys',
      () async {
        final legacyExpiry = DateTime.utc(2029, 6, 15, 12, 0, 0);
        rawStorage.backing[StorageKeys.accessToken] = 'Bearer $_tokenA';
        rawStorage.backing[StorageKeys.tokenExpiry] = legacyExpiry
            .toIso8601String();
        rawStorage.backing[StorageKeys.userEmail] = 'legacy@example.invalid';

        await simulateColdRestart();
        final coldService = SecureStorageService(storage: rawStorage);

        expect(await coldService.getAccessToken(), _tokenA);
        expect(await coldService.getTokenExpiry(), legacyExpiry);
        expect(await coldService.getUserEmail(), 'legacy@example.invalid');

        // Migrated to single atomic record and legacy keys cleaned up.
        expect(rawStorage.backing.containsKey(StorageKeys.accessToken), isFalse);
        expect(rawStorage.backing.containsKey(StorageKeys.tokenExpiry), isFalse);
        expect(rawStorage.backing.containsKey(StorageKeys.userEmail), isFalse);
        expect(rawStorage.backing, hasLength(1));
      },
    );

    test(
      'serializes concurrent saveAuth, replaceAuthIfCurrent, and clearAuth without interleaving',
      () async {
        await service.saveAuth(
          accessToken: _tokenA,
          expiry: DateTime.utc(2030),
          email: 'alice@example.invalid',
        );

        final gate = Completer<void>();
        rawStorage.blockNextWrite = gate;

        // Start a saveAuth to Account B that suspends on disk write.
        final saveB = service.saveAuth(
          accessToken: _tokenB,
          expiry: DateTime.utc(2031),
          email: 'bob@example.invalid',
        );
        // Queue a stale replaceAuthIfCurrent expecting Account A behind saveB.
        final staleReplace = service.replaceAuthIfCurrent(
          expectedToken: _tokenA,
          accessToken: 'pst-stale-refresh-999999',
          expiry: DateTime.utc(2032),
          email: 'alice@example.invalid',
        );

        gate.complete();
        await saveB;
        expect(await staleReplace, isFalse);

        // Final durable state must be Account B, never overwritten by stale replace.
        await simulateColdRestart();
        final cold = SecureStorageService(storage: rawStorage);
        expect(await cold.getAccessToken(), _tokenB);
        expect(await cold.getUserEmail(), 'bob@example.invalid');
      },
    );

    test(
      'replaceAuthIfCurrent works on a cold memory cache when stored token matches',
      () async {
        await service.saveAuth(
          accessToken: _tokenA,
          expiry: DateTime.utc(2030),
          email: 'alice@example.invalid',
        );
        await simulateColdRestart();
        final cold = SecureStorageService(storage: rawStorage);

        final replaced = await cold.replaceAuthIfCurrent(
          expectedToken: _tokenA,
          accessToken: _tokenB,
          expiry: DateTime.utc(2031),
          email: 'alice@example.invalid',
        );

        expect(replaced, isTrue);
        expect(await cold.getAccessToken(), _tokenB);
      },
    );

    test(
      'clearAuth serialized before replaceAuthIfCurrent prevents late refresh resurrection',
      () async {
        await service.saveAuth(
          accessToken: _tokenA,
          expiry: DateTime.utc(2030),
          email: 'alice@example.invalid',
        );
        final deleteGate = Completer<void>();
        rawStorage.blockNextDelete = deleteGate;

        final clearing = service.clearAuth();
        final lateReplace = service.replaceAuthIfCurrent(
          expectedToken: _tokenA,
          accessToken: _tokenB,
          expiry: DateTime.utc(2031),
          email: 'alice@example.invalid',
        );

        deleteGate.complete();
        await clearing;
        expect(await lateReplace, isFalse);

        await simulateColdRestart();
        final cold = SecureStorageService(storage: rawStorage);
        expect(await cold.getAccessToken(), isNull);
      },
    );

    test(
      'getAccessToken propagates SecureStorageUnavailableException on cold read',
      () async {
        rawStorage.failNextRead = const SecureStorageUnavailableException(
          SecureStorageStep.readFile,
          osErrorCode: 32,
        );
        await simulateColdRestart();
        final cold = SecureStorageService(storage: rawStorage);

        await expectLater(
          cold.getAccessToken(),
          throwsA(isA<SecureStorageUnavailableException>()),
        );
      },
    );
  });

  group('AuthNotifier storage failure and cold-restart coherence', () {
    late Directory hiveDir;

    setUp(() async {
      hiveDir = await Directory.systemTemp.createTemp('auth_atomicity_hive_');
      Hive.init(hiveDir.path);
    });

    tearDown(() async {
      await Hive.close();
      if (await hiveDir.exists()) {
        await hiveDir.delete(recursive: true);
      }
    });

    test(
      'loginWithToken reports failure and preserves prior session when active-session write fails',
      () async {
        final endpoints = NaiApiEndpointService();
        final api = _FakeAuthApiService();

        // Seed Account A durably.
        await service.saveAuth(
          accessToken: _tokenA,
          expiry: DateTime.utc(2030),
          email: 'Alice',
        );
        await service.saveAccountToken('acc-a', _tokenA);

        final container = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(service),
            naiApiEndpointServiceProvider.overrideWithValue(endpoints),
            naiAuthApiServiceProvider.overrideWithValue(api),
            accountManagerNotifierProvider.overrideWith(
              () => _SeededAccountsNotifier([
                SavedAccount(
                  id: 'acc-a',
                  email: 'alice@example.invalid',
                  nickname: 'Alice',
                  createdAt: DateTime.utc(2026, 1, 1),
                  lastUsedAt: DateTime.utc(2026, 1, 2),
                ),
              ]),
            ),
            authNotifierProvider.overrideWith(_SignedInAliceAuth.new),
          ],
        );
        addTearDown(container.dispose);

        rawStorage.failNextWrite = const SecureStorageUnavailableException(
          SecureStorageStep.writeFile,
          osErrorCode: 32,
        );

        final ok = await container
            .read(authNotifierProvider.notifier)
            .loginWithToken(_tokenB, accountId: 'acc-b', displayName: 'Bob');

        expect(ok, isFalse);
        final state = container.read(authNotifierProvider);
        expect(state.isAuthenticated, isTrue);
        expect(state.accountId, 'acc-a');
        expect(state.errorCode, AuthErrorCode.secureStorageUnavailable);

        // Cold restart into a fresh ProviderContainer recovers Alice cleanly.
        await simulateColdRestart();
        final coldStorage = SecureStorageService(storage: rawStorage);
        final coldContainer = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(coldStorage),
            naiApiEndpointServiceProvider.overrideWithValue(
              NaiApiEndpointService(),
            ),
            naiAuthApiServiceProvider.overrideWithValue(api),
            accountManagerNotifierProvider.overrideWith(
              () => _SeededAccountsNotifier([
                SavedAccount(
                  id: 'acc-a',
                  email: 'alice@example.invalid',
                  nickname: 'Alice',
                  createdAt: DateTime.utc(2026, 1, 1),
                  lastUsedAt: DateTime.utc(2026, 1, 2),
                ),
              ]),
            ),
          ],
        );
        addTearDown(coldContainer.dispose);
        await coldContainer.read(authNotifierProvider.notifier).whenInitialized;

        final restored = coldContainer.read(authNotifierProvider);
        expect(restored.status, AuthStatus.authenticated);
        expect(restored.accountId, 'acc-a');
        expect(restored.displayName, 'Alice');
      },
    );

    test(
      'loginWithCredentials rolls back newly added per-account credentials when accessKey or active-session write fails',
      () async {
        final api = _FakeAuthApiService(loginAccessToken: _jwtB);
        final crypto = _FakeCryptoService('derived-access-key-b');

        final container = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(service),
            naiApiEndpointServiceProvider.overrideWithValue(
              NaiApiEndpointService(),
            ),
            naiAuthApiServiceProvider.overrideWithValue(api),
            naiCryptoServiceProvider.overrideWithValue(crypto),
            authNotifierProvider.overrideWith(_UnauthenticatedAuth.new),
          ],
        );
        addTearDown(container.dispose);
        await container.read(accountManagerNotifierProvider.notifier).whenLoaded;

        // Allow per-account token write, then fail accessKey write.
        rawStorage.failOnKeyPrefix = StorageKeys.accountAccessKeyPrefix;
        rawStorage.failOnKeyPrefixError =
            const SecureStorageUnavailableException(
              SecureStorageStep.writeFile,
              osErrorCode: 32,
            );

        final ok = await container
            .read(authNotifierProvider.notifier)
            .loginWithCredentials('bob@example.invalid', 'secret');

        expect(ok, isFalse);
        expect(
          container.read(authNotifierProvider).errorCode,
          AuthErrorCode.secureStorageUnavailable,
        );
        // Newly added account should not remain orphaned in AccountManager or secure storage.
        expect(container.read(accountManagerNotifierProvider).accounts, isEmpty);

        // Cold restart must NOT auto-login into the half-written Bob account.
        rawStorage.failOnKeyPrefix = null;
        await simulateColdRestart();
        final coldStorage = SecureStorageService(storage: rawStorage);
        final coldContainer = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(coldStorage),
            naiApiEndpointServiceProvider.overrideWithValue(
              NaiApiEndpointService(),
            ),
            naiAuthApiServiceProvider.overrideWithValue(api),
          ],
        );
        addTearDown(coldContainer.dispose);
        await coldContainer.read(authNotifierProvider.notifier).whenInitialized;

        expect(
          coldContainer.read(authNotifierProvider).status,
          AuthStatus.unauthenticated,
        );
      },
    );

    test(
      'loginWithCredentials rolls back newly added account and accessKey when active-session saveAuth fails',
      () async {
        final api = _FakeAuthApiService(loginAccessToken: _jwtB);
        final crypto = _FakeCryptoService('derived-access-key-b');

        final container = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(service),
            naiApiEndpointServiceProvider.overrideWithValue(
              NaiApiEndpointService(),
            ),
            naiAuthApiServiceProvider.overrideWithValue(api),
            naiCryptoServiceProvider.overrideWithValue(crypto),
            authNotifierProvider.overrideWith(_UnauthenticatedAuth.new),
          ],
        );
        addTearDown(container.dispose);
        await container.read(accountManagerNotifierProvider.notifier).whenLoaded;

        // Allow account token + accessKey writes, then fail the atomic active-session write.
        rawStorage.failOnKeyPrefix = SecureStorageService.activeAuthSessionKey;
        rawStorage.failOnKeyPrefixError =
            const SecureStorageUnavailableException(
              SecureStorageStep.writeFile,
              osErrorCode: 32,
            );

        final ok = await container
            .read(authNotifierProvider.notifier)
            .loginWithCredentials('carol@example.invalid', 'secret');

        expect(ok, isFalse);
        expect(
          container.read(authNotifierProvider).errorCode,
          AuthErrorCode.secureStorageUnavailable,
        );
        expect(container.read(accountManagerNotifierProvider).accounts, isEmpty);
        expect(rawStorage.backing, isEmpty);

        rawStorage.failOnKeyPrefix = null;
        await simulateColdRestart();
        final coldStorage = SecureStorageService(storage: rawStorage);
        final coldContainer = ProviderContainer(
          overrides: [
            secureStorageServiceProvider.overrideWithValue(coldStorage),
            naiApiEndpointServiceProvider.overrideWithValue(
              NaiApiEndpointService(),
            ),
            naiAuthApiServiceProvider.overrideWithValue(api),
          ],
        );
        addTearDown(coldContainer.dispose);
        await coldContainer.read(authNotifierProvider.notifier).whenInitialized;
        expect(
          coldContainer.read(authNotifierProvider).status,
          AuthStatus.unauthenticated,
        );
      },
    );
  });
}

class _FaultInjectingSecureStorage extends FlutterSecureStorage {
  final Map<String, String> backing = {};
  Object? failNextWrite;
  Object? failNextRead;
  String? failOnKeyPrefix;
  Object? failOnKeyPrefixError;
  Completer<void>? blockNextWrite;
  Completer<void>? blockNextDelete;

  @override
  Future<void> write({
    required String key,
    required String? value,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    final gate = blockNextWrite;
    if (gate != null) {
      blockNextWrite = null;
      await gate.future;
    }
    final nextError = failNextWrite;
    if (nextError != null) {
      failNextWrite = null;
      throw nextError;
    }
    if (failOnKeyPrefix != null && key.startsWith(failOnKeyPrefix!)) {
      throw failOnKeyPrefixError ?? StateError('injected write failure');
    }
    if (value == null) {
      backing.remove(key);
    } else {
      backing[key] = value;
    }
  }

  @override
  Future<String?> read({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    final nextError = failNextRead;
    if (nextError != null) {
      failNextRead = null;
      throw nextError;
    }
    return backing[key];
  }

  @override
  Future<void> delete({
    required String key,
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    final gate = blockNextDelete;
    if (gate != null) {
      blockNextDelete = null;
      await gate.future;
    }
    backing.remove(key);
  }

  @override
  Future<void> deleteAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    backing.clear();
  }

  @override
  Future<Map<String, String>> readAll({
    IOSOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    MacOsOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    return Map<String, String>.of(backing);
  }
}

class _FakeAuthApiService extends NAIAuthApiService {
  _FakeAuthApiService({this.loginAccessToken = _jwtB}) : super(Dio());

  final String loginAccessToken;

  @override
  Future<Map<String, dynamic>> loginWithKey(
    String accessKey, {
    NaiApiEndpointConfig endpoint = NaiApiEndpointConfig.official,
  }) async => {'accessToken': loginAccessToken};

  @override
  Future<TokenValidationResult> validateToken(
    String token, {
    NaiApiEndpointConfig endpoint = NaiApiEndpointConfig.official,
    bool allowAnyTokenFormat = false,
  }) async => const TokenValidationResult.subscribed({'tier': 3});
}

class _FakeCryptoService extends NAICryptoService {
  _FakeCryptoService(this._key);

  final String _key;

  @override
  Future<String> deriveAccessKey(String email, String password) async => _key;
}

class _SeededAccountsNotifier extends AccountManagerNotifier {
  _SeededAccountsNotifier(this._accounts);

  final List<SavedAccount> _accounts;

  @override
  AccountManagerState build() => AccountManagerState(accounts: _accounts);
}

class _SignedInAliceAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(
    status: AuthStatus.authenticated,
    accountId: 'acc-a',
    displayName: 'Alice',
    subscriptionInfo: {'tier': 3},
  );
}

class _UnauthenticatedAuth extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.unauthenticated);
}
