import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/crypto/nai_crypto_service.dart';
import '../../core/network/nai_api_endpoint.dart';
import '../../core/network/nai_api_endpoint_service.dart';
import '../../core/services/auth_error_service.dart';
import '../../core/storage/secure_storage_service.dart';
import '../../core/storage/secure_storage_unavailable_exception.dart';
import '../../core/utils/app_logger.dart';
import '../../core/utils/log_url_redaction.dart';
import '../datasources/remote/nai_auth_api_service.dart';
import '../models/auth/saved_account.dart';
import 'account_manager_provider.dart';

part 'auth_provider.g.dart';

/// 认证状态
enum AuthStatus { initial, loading, authenticated, unauthenticated, error }

/// 需要认证后才能继续的在线操作。
enum AuthPromptReason {
  imageGeneration,
  queueExecution,
  directorTools,
  novelAiUpscale,
  kritaBridge,
  vibeEncoding,
  sessionExpired,
}

/// 发给主界面的登录提示请求。
///
/// [id] 单调递增，确保连续点击在线操作时 Riverpod 仍会发出新事件。
class AuthPromptRequest {
  const AuthPromptRequest({required this.id, required this.reason});

  final int id;
  final AuthPromptReason reason;
}

class AuthPromptRequestNotifier extends Notifier<AuthPromptRequest?> {
  int _nextId = 0;

  @override
  AuthPromptRequest? build() => null;

  void publish(AuthPromptReason reason) {
    state = AuthPromptRequest(id: ++_nextId, reason: reason);
  }

  void consume(int id) {
    if (state?.id == id) {
      state = null;
    }
  }
}

final authPromptRequestProvider =
    NotifierProvider<AuthPromptRequestNotifier, AuthPromptRequest?>(
      AuthPromptRequestNotifier.new,
    );

void publishAuthPrompt(Ref ref, AuthPromptReason reason) {
  ref.read(authPromptRequestProvider.notifier).publish(reason);
}

bool _requireAuthenticatedAction({
  required AuthState authState,
  required AuthPromptReason reason,
  required void Function(AuthPromptReason reason) publish,
}) {
  if (authState.isAuthenticated) return true;
  publish(reason);
  return false;
}

/// 在线操作的统一认证门禁。
///
/// 返回 false 时只发布登录提示，不修改用户正在编辑的业务状态。
bool requireAuthenticatedAction(Ref ref, AuthPromptReason reason) {
  return _requireAuthenticatedAction(
    authState: ref.read(authNotifierProvider),
    reason: reason,
    publish: (reason) => publishAuthPrompt(ref, reason),
  );
}

bool requireAuthenticatedWidgetAction(WidgetRef ref, AuthPromptReason reason) {
  return _requireAuthenticatedAction(
    authState: ref.read(authNotifierProvider),
    reason: reason,
    publish: ref.read(authPromptRequestProvider.notifier).publish,
  );
}

/// 认证状态模型
class AuthState {
  final AuthStatus status;
  final String? accountId;
  final String? displayName;
  final AuthErrorCode? errorCode;
  final int? httpStatusCode;
  final Map<String, dynamic>? subscriptionInfo;

  /// 当前会话端点不提供 `/user/subscription`（部分第三方站点）。
  ///
  /// 运行时态：每次登录/自动登录由 Token 验证结果重新推导，不落盘。
  final bool subscriptionUnsupported;

  const AuthState({
    this.status = AuthStatus.initial,
    this.accountId,
    this.displayName,
    this.errorCode,
    this.httpStatusCode,
    this.subscriptionInfo,
    this.subscriptionUnsupported = false,
  });

  AuthState copyWith({
    AuthStatus? status,
    String? accountId,
    String? displayName,
    AuthErrorCode? errorCode,
    int? httpStatusCode,
    Map<String, dynamic>? subscriptionInfo,
    bool? subscriptionUnsupported,
    bool clearError = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      accountId: accountId ?? this.accountId,
      displayName: displayName ?? this.displayName,
      errorCode: clearError ? null : (errorCode ?? this.errorCode),
      httpStatusCode: clearError
          ? null
          : (httpStatusCode ?? this.httpStatusCode),
      subscriptionInfo: subscriptionInfo ?? this.subscriptionInfo,
      subscriptionUnsupported:
          subscriptionUnsupported ?? this.subscriptionUnsupported,
    );
  }

  bool get isAuthenticated => status == AuthStatus.authenticated;
  bool get isLoading => status == AuthStatus.loading;

  /// 已登录会话在切换账号或重新登录校验期间的过渡态，校验失败会恢复原会话。
  ///
  /// 只有从已登录状态 copyWith 出的 loading 会带着 accountId；启动与自动重登
  /// 的 loading 从空状态构造，不带账号。
  bool get isRevalidatingSession => isLoading && accountId != null;
  bool get hasError => errorCode != null;

  /// 从异常解析错误码
  static (AuthErrorCode, int?) parseError(Object e) {
    if (e is SecureStorageUnavailableException) {
      return (AuthErrorCode.secureStorageUnavailable, null);
    }

    if (e is NaiEndpointIncompatibleException) {
      return (AuthErrorCode.endpointIncompatible, e.statusCode);
    }

    if (e is DioException) {
      final statusCode = e.response?.statusCode;

      // 超时错误
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        return (AuthErrorCode.networkTimeout, statusCode);
      }

      // 网络连接错误
      if (e.type == DioExceptionType.connectionError ||
          e.error is SocketException ||
          e.error is HandshakeException) {
        return (AuthErrorCode.networkError, statusCode);
      }

      // HTTP 状态码错误
      if (statusCode != null) {
        if (statusCode == 401) {
          return (AuthErrorCode.authFailed, statusCode);
        }
        if (statusCode == 400) {
          // 检查是否是 Authorization header 相关的错误
          final responseData = e.response?.data;
          final message = switch (responseData) {
            final Map data => data['message']?.toString(),
            final String text => text,
            _ => null,
          };
          if (message?.contains('Please refresh NovelAI.net') ?? false) {
            return (AuthErrorCode.credentialsLoginUnavailable, statusCode);
          }
          if (message?.contains('Authorization') ?? false) {
            return (AuthErrorCode.tokenInvalid, statusCode);
          }
        }
        if (statusCode >= 500) {
          return (AuthErrorCode.serverError, statusCode);
        }
      }

      return (AuthErrorCode.unknown, statusCode);
    }

    // Token 格式无效
    if (e.toString().contains('pst-')) {
      return (AuthErrorCode.tokenInvalid, null);
    }

    return (AuthErrorCode.unknown, null);
  }

  /// 获取 Anlas 余额
  int get anlasBalance {
    if (subscriptionInfo == null) return 0;
    final trainingStepsLeft = subscriptionInfo!['trainingStepsLeft'];
    if (trainingStepsLeft is Map) {
      return (trainingStepsLeft['fixedTrainingStepsLeft'] ?? 0) +
          (trainingStepsLeft['purchasedTrainingSteps'] ?? 0);
    }
    return 0;
  }
}

/// 把自动登录失败保留成可恢复状态，供主界面显示原因和重试入口。
AuthState autoLoginFailureState(Object error) {
  final (errorCode, httpStatusCode) = AuthState.parseError(error);
  return AuthState(
    status: AuthStatus.error,
    errorCode: errorCode,
    httpStatusCode: httpStatusCode,
  );
}

/// 添加账号结果
class AddAccountResult {
  final bool success;
  final AuthErrorCode? errorCode;
  final int? httpStatusCode;

  const AddAccountResult({
    required this.success,
    this.errorCode,
    this.httpStatusCode,
  });

  factory AddAccountResult.ok() => const AddAccountResult(success: true);

  factory AddAccountResult.failed(
    AuthErrorCode errorCode,
    int? httpStatusCode,
  ) {
    return AddAccountResult(
      success: false,
      errorCode: errorCode,
      httpStatusCode: httpStatusCode,
    );
  }
}

/// 认证状态 Notifier
@Riverpod(keepAlive: true)
class AuthNotifier extends _$AuthNotifier {
  static const String _autoLoginKey = 'auto_login';
  late Future<void> _initialization;

  @override
  AuthState build() {
    _initialization = _checkExistingAuth();
    return const AuthState(status: AuthStatus.loading);
  }

  Future<void> get whenInitialized => _initialization;

  /// 检查已存储的认证状态
  Future<void> _checkExistingAuth() async {
    try {
      await _restoreStoredSession();
    } on SecureStorageUnavailableException catch (error) {
      if (!ref.mounted) return;
      // 凭据读不到不等于已登出，保留为可重试的失败状态，避免清掉仍然有效的会话
      AppLogger.w('Auto-login paused: $error', 'Auth');
      state = autoLoginFailureState(error);
    } on MissingPluginException catch (error) {
      if (!ref.mounted) return;
      AppLogger.w('Auto-login skipped without platform storage plugin: $error', 'Auth');
      state = const AuthState(status: AuthStatus.unauthenticated);
    }
  }

  Future<void> _restoreStoredSession() async {
    // 0. 检查自动登录设置（默认启用，确保重启后自动恢复登录）
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    final autoLogin = prefs.getBool(_autoLoginKey) ?? true;

    if (!autoLogin) {
      AppLogger.i(
        'Auto-login disabled by preference, showing login page',
        'Auth',
      );
      ref.read(naiApiEndpointServiceProvider).resetToOfficial();
      state = const AuthState(status: AuthStatus.unauthenticated);
      return;
    }

    final storage = ref.read(secureStorageServiceProvider);
    final endpointService = ref.read(naiApiEndpointServiceProvider);

    // 等待 AccountManager 加载完成（最多等待 5 秒）
    final accountManagerNotifier = ref.read(
      accountManagerNotifierProvider.notifier,
    );
    var accountManagerState = ref.read(accountManagerNotifierProvider);
    int waitCount = 0;
    const maxWait = 50; // 50 * 100ms = 5秒
    while (accountManagerState.isLoading && waitCount < maxWait) {
      await Future.delayed(const Duration(milliseconds: 100));
      if (!ref.mounted) return;
      accountManagerState = ref.read(accountManagerNotifierProvider);
      waitCount++;
    }
    if (waitCount > 0) {
      AppLogger.d(
        'Waited ${waitCount * 100}ms for AccountManager to load',
        'Auth',
      );
    }

    // 1. 检查是否有有效的全局 Token

    final token = await storage.getAccessToken();
    if (!ref.mounted) return;
    if (token != null && token.isNotEmpty) {
      try {
        final apiService = ref.read(naiAuthApiServiceProvider);
        final accounts = ref.read(accountManagerNotifierProvider).accounts;
        SavedAccount? matchedAccount;

        for (final account in accounts) {
          final accountToken = await accountManagerNotifier.getAccountToken(
            account.id,
          );
          if (!ref.mounted) return;
          if (accountToken == token) {
            matchedAccount = account;
            break;
          }
        }

        if (matchedAccount != null) {
          final endpoint = accountManagerNotifier.getAccountApiEndpoint(
            matchedAccount.id,
          );
          final validation = await apiService
              .validateToken(
                token,
                endpoint: endpoint,
                allowAnyTokenFormat: endpoint.isThirdParty,
              )
              .timeout(
                const Duration(seconds: 5),
                onTimeout: () {
                  throw DioException(
                    type: DioExceptionType.connectionTimeout,
                    requestOptions: RequestOptions(path: '/user/subscription'),
                  );
                },
              );
          if (!ref.mounted) return;

          endpointService.setCurrent(endpoint);
          accountManagerNotifier.updateLastUsed(matchedAccount.id);
          state = AuthState(
            status: AuthStatus.authenticated,
            accountId: matchedAccount.id,
            displayName: matchedAccount.displayName,
            subscriptionInfo: validation.subscriptionInfo,
            subscriptionUnsupported: validation.subscriptionUnsupported,
          );
          AppLogger.auth(
            'Token validation successful, account: ${matchedAccount.displayName}',
          );
          return; // 已登录，直接返回
        }

        final validation = await apiService
            .validateToken(token)
            .timeout(
              const Duration(seconds: 5),
              onTimeout: () {
                throw DioException(
                  type: DioExceptionType.connectionTimeout,
                  requestOptions: RequestOptions(path: '/user/subscription'),
                );
              },
            );
        if (!ref.mounted) return;

        AppLogger.w(
          'Token valid but no matching account found, clearing and trying auto-login...',
        );
        if (validation.subscriptionInfo?.isNotEmpty ?? false) {
          endpointService.resetToOfficial();
        }
        await storage.clearAuth();
        if (!ref.mounted) return;
      } on SecureStorageUnavailableException {
        rethrow;
      } catch (e) {
        if (!ref.mounted) return;
        // Token 无效，清除后尝试自动登录
        AppLogger.w('Stored token invalid, trying auto-login...');
        await storage.clearAuth();
        if (!ref.mounted) return;
        endpointService.resetToOfficial();
      }
    }

    if (!ref.mounted) return;
    // 2. 尝试使用保存的账号自动登录
    final accountManager = ref.read(accountManagerNotifierProvider.notifier);
    final accounts = accountManager.sortedAccounts;
    // 注意：sortedAccounts 已按 lastUsedAt 排序，第一个就是最近登录的账号

    if (accounts.isNotEmpty) {
      // 使用最近登录的账号（accounts 已按 lastUsedAt 降序排序）
      final lastUsedAccount = accounts.first;
      AppLogger.auth(
        'Attempting auto-login with account: ${lastUsedAccount.displayName}',
      );

      // 获取账号的 Token 和类型
      final accountToken = await accountManager.getAccountToken(
        lastUsedAccount.id,
      );
      if (!ref.mounted) return;
      final accountType = lastUsedAccount.accountType;
      final accountEndpoint = accountManager.getAccountApiEndpoint(
        lastUsedAccount.id,
      );

      if (accountToken != null && accountToken.isNotEmpty) {
        try {
          final apiService = ref.read(naiAuthApiServiceProvider);
          TokenValidationResult validation;

          // 根据账号类型选择验证方式
          // 使用较短超时（5秒），在网络不可用时快速失败
          const validationTimeout = Duration(seconds: 5);
          if (accountType == AccountType.credentials) {
            // Credentials 账号：直接验证 accessToken
            AppLogger.auth(
              'Auto-login: validating access token for credentials account...',
            );
            validation = await apiService
                .validateToken(accountToken, endpoint: accountEndpoint)
                .timeout(
                  validationTimeout,
                  onTimeout: () => throw DioException(
                    type: DioExceptionType.connectionTimeout,
                    requestOptions: RequestOptions(path: '/user/subscription'),
                  ),
                );
          } else {
            // Token 账号：官方端点校验 pst- 格式，第三方端点允许兼容站点自定义 Token。
            AppLogger.auth(
              'Auto-login: validating token format for token account...',
            );
            if (accountEndpoint.isOfficial &&
                !NAIAuthApiService.isValidTokenFormat(accountToken)) {
              throw Exception('Token 格式无效，应以 pst- 开头');
            }
            validation = await apiService
                .validateToken(
                  accountToken,
                  endpoint: accountEndpoint,
                  allowAnyTokenFormat: accountEndpoint.isThirdParty,
                )
                .timeout(
                  validationTimeout,
                  onTimeout: () => throw DioException(
                    type: DioExceptionType.connectionTimeout,
                    requestOptions: RequestOptions(path: '/user/subscription'),
                  ),
                );
          }
          if (!ref.mounted) return;

          // 保存到全局存储
          await storage.saveAuth(
            accessToken: accountToken,
            expiry: DateTime.now().add(const Duration(days: 365 * 10)),
            email: lastUsedAccount.displayName,
          );
          if (!ref.mounted) return;
          endpointService.setCurrent(accountEndpoint);

          state = AuthState(
            status: AuthStatus.authenticated,
            accountId: lastUsedAccount.id,
            displayName: lastUsedAccount.displayName,
            subscriptionInfo: validation.subscriptionInfo,
            subscriptionUnsupported: validation.subscriptionUnsupported,
          );

          // 更新最后使用时间
          accountManager.updateLastUsed(lastUsedAccount.id);

          AppLogger.auth(
            'Auto-login successful with account: ${lastUsedAccount.displayName}',
          );

          return;
        } catch (e) {
          if (!ref.mounted) return;
          AppLogger.w(
            'Auto-login failed for ${lastUsedAccount.displayName}: $e',
          );
          final failedState = autoLoginFailureState(e);
          if (failedState.errorCode == AuthErrorCode.networkTimeout ||
              failedState.errorCode == AuthErrorCode.networkError) {
            AppLogger.w(
              'Auto-login failed due to network error, showing recovery actions',
              'Auth',
            );
          }
          state = failedState;
          return;
        }
      }
    }

    if (!ref.mounted) return;
    // 3. 无法自动登录，显示登录页
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  /// 重新尝试自动登录
  /// 在网络恢复后由外部调用
  Future<void> retryAutoLogin() async {
    // 未认证或上次自动登录失败时均可重试。
    if (state.status == AuthStatus.unauthenticated ||
        state.status == AuthStatus.error) {
      AppLogger.auth('Retrying auto-login...');

      // 短暂延迟，确保之前的请求已经超时完成
      // 避免重复请求问题
      await Future.delayed(const Duration(milliseconds: 500));

      // 再次检查状态，可能延迟期间状态已改变
      if (state.status != AuthStatus.unauthenticated &&
          state.status != AuthStatus.error) {
        AppLogger.auth('Auth status changed during delay, skipping retry');
        return;
      }

      state = const AuthState(status: AuthStatus.loading);
      await _checkExistingAuth();
    }
  }

  /// 使用 Token 登录
  ///
  /// [token] Persistent API Token (格式: pst-xxxx)
  /// [accountId] 账号ID（用于关联存储）
  /// [displayName] 显示名称
  Future<bool> loginWithToken(
    String token, {
    String? accountId,
    String? displayName,
  }) async {
    // 保存当前状态，如果登录失败且之前已登录，可以恢复
    final previousState = state;
    final wasAuthenticated = previousState.isAuthenticated;
    final endpointService = ref.read(naiApiEndpointServiceProvider);
    final previousEndpoint = endpointService.current;

    state = state.copyWith(status: AuthStatus.loading, clearError: true);

    try {
      // 1. 验证 Token 格式
      if (!NAIAuthApiService.isValidTokenFormat(token)) {
        final prefix = token.length > 10 ? token.substring(0, 10) : token;
        AppLogger.w(
          'Invalid token format: length=${token.length}, prefix="$prefix"',
          'Auth',
        );
        throw Exception(
          'Token 格式无效。Persistent Token 应以 pst- 开头，'
          '后跟至少10位字符。请检查输入的 Token 是否正确。',
        );
      }

      final apiService = ref.read(naiAuthApiServiceProvider);
      final storage = ref.read(secureStorageServiceProvider);

      // 2. 验证请求显式携带新 Token，成功前保留当前会话凭据与端点。
      AppLogger.auth('Validating token...');
      final validation = await apiService.validateToken(
        token,
        endpoint: NaiApiEndpointConfig.official,
      );
      AppLogger.auth('Token validation successful');

      // 3. 保存 Token 到全局存储（用于 API 调用）
      // Persistent Token 不会过期，设置一个远期过期时间
      AppLogger.auth('Saving token to storage, length: ${token.length}');
      endpointService.resetToOfficial();
      await storage.saveAuth(
        accessToken: token,
        expiry: DateTime.now().add(const Duration(days: 365 * 10)),
        email: displayName ?? 'Token User',
      );
      // 验证 token 确实被持久化保存
      final savedToken = await storage.getAccessToken();
      if (savedToken == null || savedToken.isEmpty) {
        throw StateError('Active auth session was not persisted');
      }
      AppLogger.auth(
        'Token saved verification: OK, length: ${savedToken.length}',
      );

      // 4. 更新状态
      state = AuthState(
        status: AuthStatus.authenticated,
        accountId: accountId,
        displayName: displayName,
        subscriptionInfo: validation.subscriptionInfo,
        subscriptionUnsupported: validation.subscriptionUnsupported,
      );

      await _enableAutoLoginForSavedSession();
      return true;
    } catch (e) {
      AppLogger.e('Token login failed: $e');
      final (errorCode, httpStatusCode) = AuthState.parseError(e);
      endpointService.setCurrent(previousEndpoint);

      // 如果之前已登录（添加账号场景），或者在登录过程中变为已登录（如自动登录成功）
      // 则保留登录状态，只附加错误信息
      if (state.isAuthenticated) {
        // 当前已登录（可能是并发的自动登录成功了），保留当前状态只添加错误信息
        state = state.copyWith(
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
        AppLogger.w(
          'Token login failed but kept current authenticated state',
          'AUTH',
        );
      } else if (wasAuthenticated) {
        // 之前是登录状态，恢复之前的状态并附加错误信息
        state = previousState.copyWith(
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
        AppLogger.w(
          'Token login failed but restored previous authenticated state',
          'AUTH',
        );
      } else {
        state = AuthState(
          status: AuthStatus.error,
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
      }

      return false;
    }
  }

  /// 使用第三方 NAI-compatible API Token 登录。
  ///
  /// 第三方站点仍使用 Bearer Token 调用 NAI 兼容接口，但 Token 格式不一定是
  /// NovelAI 官方的 `pst-` 前缀，因此只校验非空并通过订阅端点验证可用性。
  Future<bool> loginWithThirdPartyToken(
    String token, {
    required NaiApiEndpointConfig apiEndpoint,
    String? accountId,
    String? displayName,
  }) async {
    final previousState = state;
    final wasAuthenticated = previousState.isAuthenticated;
    final endpointService = ref.read(naiApiEndpointServiceProvider);
    final previousEndpoint = endpointService.current;

    state = state.copyWith(status: AuthStatus.loading, clearError: true);

    try {
      final normalizedToken = token.trim();
      if (normalizedToken.isEmpty) {
        throw ArgumentError('Token 为空，无法验证');
      }

      final apiService = ref.read(naiAuthApiServiceProvider);
      final storage = ref.read(secureStorageServiceProvider);

      AppLogger.auth(
        'Validating third-party token at ${redactUrlsInLogText(apiEndpoint.mainBaseUrl)}...',
      );
      final validation = await apiService.validateToken(
        normalizedToken,
        endpoint: apiEndpoint,
        allowAnyTokenFormat: true,
      );
      AppLogger.auth(
        validation.subscriptionUnsupported
            ? 'Third-party token accepted; site has no /user/subscription'
            : 'Third-party token validation successful',
      );

      await storage.saveAuth(
        accessToken: normalizedToken,
        expiry: DateTime.now().add(const Duration(days: 365 * 10)),
        email: displayName ?? apiEndpoint.mainBaseUrl,
      );

      endpointService.setCurrent(apiEndpoint);

      state = AuthState(
        status: AuthStatus.authenticated,
        accountId: accountId,
        displayName: displayName,
        subscriptionInfo: validation.subscriptionInfo,
        subscriptionUnsupported: validation.subscriptionUnsupported,
      );

      await _enableAutoLoginForSavedSession();
      return true;
    } catch (e) {
      AppLogger.e('Third-party token login failed: $e');
      final (errorCode, httpStatusCode) = AuthState.parseError(e);
      endpointService.setCurrent(previousEndpoint);

      if (state.isAuthenticated) {
        state = state.copyWith(
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
      } else if (wasAuthenticated) {
        state = previousState.copyWith(
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
      } else {
        state = AuthState(
          status: AuthStatus.error,
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
      }

      return false;
    }
  }

  /// 切换账号（使用已保存的 Token）
  ///
  /// [accountId] 账号ID
  /// [token] 已保存的 Token
  /// [displayName] 显示名称
  /// [accountType] 账号类型（决定验证方式）
  Future<bool> switchAccount(
    String accountId,
    String token, {
    String? displayName,
    required AccountType accountType,
  }) async {
    AppLogger.auth('Switching account: $displayName (type: $accountType)');

    final accountManager = ref.read(accountManagerNotifierProvider.notifier);
    final apiEndpoint = accountManager.getAccountApiEndpoint(accountId);

    final success = await (apiEndpoint.isThirdParty
        ? loginWithThirdPartyToken(
            token,
            apiEndpoint: apiEndpoint,
            accountId: accountId,
            displayName: displayName,
          )
        : accountType == AccountType.credentials
        ? _loginWithAccessToken(
            token,
            accountId: accountId,
            displayName: displayName,
          )
        : loginWithToken(
            token,
            accountId: accountId,
            displayName: displayName,
          ));

    // 登录成功后更新最后使用时间，确保下次启动时该账号排在最前
    if (success) {
      await accountManager.updateLastUsed(accountId);
      AppLogger.auth('Updated lastUsed for account: $displayName');
    }

    return success;
  }

  /// 内部方法：使用 accessToken 直接登录（credentials 类型）
  ///
  /// [accessToken] API 返回的 JWT accessToken
  /// [accountId] 账号ID
  /// [displayName] 显示名称
  Future<bool> _loginWithAccessToken(
    String accessToken, {
    String? accountId,
    String? displayName,
  }) async {
    // 保存当前状态
    final previousState = state;
    final wasAuthenticated = previousState.isAuthenticated;
    final endpointService = ref.read(naiApiEndpointServiceProvider);
    final previousEndpoint = endpointService.current;

    state = state.copyWith(status: AuthStatus.loading, clearError: true);

    try {
      final apiService = ref.read(naiAuthApiServiceProvider);
      final storage = ref.read(secureStorageServiceProvider);

      // 直接验证 token（credentials 类型不需要检查 pst- 格式）
      AppLogger.auth('Validating access token for credentials account...');
      final validation = await apiService.validateToken(
        accessToken,
        endpoint: NaiApiEndpointConfig.official,
      );
      AppLogger.auth('Access token validation successful');

      // 保存到全局存储
      endpointService.resetToOfficial();
      await storage.saveAuth(
        accessToken: accessToken,
        expiry: DateTime.now().add(const Duration(days: 30)),
        email: displayName ?? '',
      );

      // 更新状态
      state = AuthState(
        status: AuthStatus.authenticated,
        accountId: accountId,
        displayName: displayName,
        subscriptionInfo: validation.subscriptionInfo,
        subscriptionUnsupported: validation.subscriptionUnsupported,
      );

      AppLogger.auth('Credentials account login successful');
      await _enableAutoLoginForSavedSession();
      return true;
    } catch (e) {
      AppLogger.e('Credentials account login failed: $e');
      final (errorCode, httpStatusCode) = AuthState.parseError(e);
      endpointService.setCurrent(previousEndpoint);

      // 错误处理：保留登录状态
      if (state.isAuthenticated) {
        state = state.copyWith(
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
      } else if (wasAuthenticated) {
        state = previousState.copyWith(
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
      } else {
        state = AuthState(
          status: AuthStatus.error,
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
      }
      return false;
    }
  }

  /// 使用邮箱密码登录
  Future<bool> loginWithCredentials(
    String email,
    String password, {
    String? displayName,
  }) async {
    // 保存当前状态，如果登录失败且之前已登录，可以恢复
    final previousState = state;
    final wasAuthenticated = previousState.isAuthenticated;
    final endpointService = ref.read(naiApiEndpointServiceProvider);
    final previousEndpoint = endpointService.current;

    state = state.copyWith(status: AuthStatus.loading, clearError: true);

    try {
      final apiService = ref.read(naiAuthApiServiceProvider);
      final cryptoService = ref.read(naiCryptoServiceProvider);
      final storage = ref.read(secureStorageServiceProvider);
      final accountNotifier = ref.read(accountManagerNotifierProvider.notifier);

      // 1. 生成 Access Key（Argon2哈希）
      AppLogger.auth('Generating access key for: $email');
      final accessKey = await cryptoService.deriveAccessKey(email, password);
      AppLogger.auth('Access key generated, length: ${accessKey.length}');

      // 2. 使用 Access Key 登录
      AppLogger.auth('Logging in with access key...');
      final loginResponse = await apiService.loginWithKey(
        accessKey,
        endpoint: NaiApiEndpointConfig.official,
      );
      final accessToken = loginResponse['accessToken'] as String;
      AppLogger.auth('Login successful, received access token');

      // 3. 获取订阅信息
      AppLogger.auth('Fetching subscription info...');
      final validation = await apiService.validateToken(
        accessToken,
        endpoint: NaiApiEndpointConfig.official,
      );

      // 4. 获取显示名称
      final effectiveDisplayName = displayName ?? email.split('@').first;

      // 5-7. 持久化账号、刷新密钥与活跃会话；中途失败时回滚新写出的凭据。
      final accountId = await _persistCredentialsAccountAndSession(
        accountNotifier: accountNotifier,
        storage: storage,
        email: email,
        accessToken: accessToken,
        accessKey: accessKey,
        displayName: effectiveDisplayName,
      );
      endpointService.resetToOfficial();

      // 8. 更新状态
      state = AuthState(
        status: AuthStatus.authenticated,
        accountId: accountId,
        displayName: effectiveDisplayName,
        subscriptionInfo: validation.subscriptionInfo,
        subscriptionUnsupported: validation.subscriptionUnsupported,
      );

      AppLogger.auth('Credentials login successful for: $email');
      await _enableAutoLoginForSavedSession();
      return true;
    } catch (e) {
      AppLogger.e('Credentials login failed: $e');
      final (errorCode, httpStatusCode) = AuthState.parseError(e);
      endpointService.setCurrent(previousEndpoint);

      // 如果之前已登录（添加账号场景），或者在登录过程中变为已登录（如自动登录成功）
      // 则保留登录状态，只附加错误信息
      if (state.isAuthenticated) {
        // 当前已登录（可能是并发的自动登录成功了），保留当前状态只添加错误信息
        state = state.copyWith(
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
        AppLogger.w(
          'Login failed but kept current authenticated state (concurrent login detected)',
          'AUTH',
        );
      } else if (wasAuthenticated) {
        // 之前是登录状态，恢复之前的状态并附加错误信息
        state = previousState.copyWith(
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
        AppLogger.w(
          'Login failed but restored previous authenticated state',
          'AUTH',
        );
      } else {
        state = AuthState(
          status: AuthStatus.error,
          errorCode: errorCode,
          httpStatusCode: httpStatusCode,
        );
      }
      return false;
    }
  }

  /// 尝试添加账号（不影响当前登录状态）
  ///
  /// 用于已登录状态下添加新账号，失败时不会改变全局认证状态
  Future<AddAccountResult> tryAddAccount(
    String email,
    String password, {
    String? displayName,
  }) async {
    try {
      final apiService = ref.read(naiAuthApiServiceProvider);
      final cryptoService = ref.read(naiCryptoServiceProvider);
      final storage = ref.read(secureStorageServiceProvider);
      final accountNotifier = ref.read(accountManagerNotifierProvider.notifier);
      final endpointService = ref.read(naiApiEndpointServiceProvider);

      // 1. 生成 Access Key（Argon2哈希）
      AppLogger.auth('tryAddAccount: Generating access key for: $email');
      final accessKey = await cryptoService.deriveAccessKey(email, password);

      // 2. 使用 Access Key 登录
      AppLogger.auth('tryAddAccount: Logging in with access key...');
      final loginResponse = await apiService.loginWithKey(
        accessKey,
        endpoint: NaiApiEndpointConfig.official,
      );
      final accessToken = loginResponse['accessToken'] as String;

      // 3. 获取订阅信息
      final validation = await apiService.validateToken(
        accessToken,
        endpoint: NaiApiEndpointConfig.official,
      );

      // 4. 获取显示名称
      final effectiveDisplayName = displayName ?? email.split('@').first;

      // 5-7. 持久化账号、刷新密钥与活跃会话；中途失败时回滚新写出的凭据。
      final accountId = await _persistCredentialsAccountAndSession(
        accountNotifier: accountNotifier,
        storage: storage,
        email: email,
        accessToken: accessToken,
        accessKey: accessKey,
        displayName: effectiveDisplayName,
      );
      endpointService.resetToOfficial();

      // 8. 更新全局状态（切换到新账号）
      state = AuthState(
        status: AuthStatus.authenticated,
        accountId: accountId,
        displayName: effectiveDisplayName,
        subscriptionInfo: validation.subscriptionInfo,
        subscriptionUnsupported: validation.subscriptionUnsupported,
      );

      await _enableAutoLoginForSavedSession();
      AppLogger.auth('tryAddAccount: Success for: $email');
      return AddAccountResult.ok();
    } catch (e) {
      AppLogger.e('tryAddAccount: Failed: $e');
      final (errorCode, httpStatusCode) = AuthState.parseError(e);
      // 不改变全局状态，只返回错误信息
      return AddAccountResult.failed(errorCode, httpStatusCode);
    }
  }

  /// 登出
  ///
  /// [errorCode] 和 [httpStatusCode] 用于在登出时保留错误信息，以便 UI 显示提示
  Future<void> logout({AuthErrorCode? errorCode, int? httpStatusCode}) async {
    AppLogger.w(
      '[AuthNotifier] logout() called, errorCode=$errorCode, httpStatusCode=$httpStatusCode',
      'AUTH',
    );
    AppLogger.w(
      '[AuthNotifier] current state: status=${state.status}, hasError=${state.hasError}',
      'AUTH',
    );

    final storage = ref.read(secureStorageServiceProvider);
    try {
      await storage.clearAuth();
    } on SecureStorageUnavailableException catch (error) {
      // 内存会话已清除；磁盘残留只影响下次启动的自动登录，不能因此卡住登出
      AppLogger.w('[AuthNotifier] stored auth not cleared: $error', 'AUTH');
    }
    ref.read(naiApiEndpointServiceProvider).resetToOfficial();

    if (errorCode != null) {
      // 保留错误信息，让 UI 可以显示错误提示
      state = AuthState(
        status: AuthStatus.error,
        errorCode: errorCode,
        httpStatusCode: httpStatusCode,
      );
      AppLogger.w(
        '[AuthNotifier] state set to error: errorCode=$errorCode',
        'AUTH',
      );
      if (errorCode == AuthErrorCode.authFailed ||
          errorCode == AuthErrorCode.tokenInvalid ||
          httpStatusCode == 401) {
        publishAuthPrompt(ref, AuthPromptReason.sessionExpired);
      }
    } else {
      state = const AuthState(status: AuthStatus.unauthenticated);
      AppLogger.w('[AuthNotifier] state set to unauthenticated', 'AUTH');
    }
  }

  /// 清除错误状态
  ///
  /// [delayMs] 延迟毫秒数，让 UI 有时间显示错误 Toast
  void clearError({int delayMs = 100}) async {
    AppLogger.w(
      '[AuthNotifier] clearError() called, current state: status=${state.status}, hasError=${state.hasError}',
      'AUTH',
    );

    if (state.hasError || state.status == AuthStatus.error) {
      // 延迟清除，让 UI 有时间显示错误提示
      AppLogger.w(
        '[AuthNotifier] waiting ${delayMs}ms before clearing error...',
        'AUTH',
      );
      await Future.delayed(Duration(milliseconds: delayMs));
      // 等待期间可能已开始新的登录，不能把进行中的 loading 改成未登录
      if (state.isLoading ||
          !(state.hasError || state.status == AuthStatus.error)) {
        return;
      }

      // 如果当前是已登录状态，清除错误但不改变状态
      // 如果当前是错误/未登录状态，重置为未登录
      final nextStatus = state.isAuthenticated
          ? AuthStatus.authenticated
          : AuthStatus.unauthenticated;

      state = state.copyWith(status: nextStatus, clearError: true);
      AppLogger.w(
        '[AuthNotifier] error cleared, state now: status=${state.status}',
        'AUTH',
      );
    }
  }

  Future<String> _persistCredentialsAccountAndSession({
    required AccountManagerNotifier accountNotifier,
    required SecureStorageService storage,
    required String email,
    required String accessToken,
    required String accessKey,
    required String displayName,
  }) async {
    final existingAccount = ref
        .read(accountManagerNotifierProvider)
        .accounts
        .where((account) => account.email == email)
        .firstOrNull;
    String? previousToken;
    String? previousAccessKey;
    if (existingAccount != null) {
      try {
        previousToken = await storage.getAccountToken(existingAccount.id);
        previousAccessKey = await storage.getAccountAccessKey(
          existingAccount.id,
        );
      } catch (_) {
        // 读取旧值失败不影响正常写入，仅无法回滚旧凭据。
      }
    }

    final account = await accountNotifier.addAccount(
      identifier: email,
      token: accessToken,
      nickname: displayName,
      setAsDefault: true,
      accountType: AccountType.credentials,
    );
    final accountId = account.id;
    var savedAccessKey = false;
    try {
      AppLogger.auth('Saving accessKey for token refresh');
      await storage.saveAccountAccessKey(accountId, accessKey);
      savedAccessKey = true;

      await storage.saveAuth(
        accessToken: accessToken,
        expiry: DateTime.now().add(const Duration(days: 30)),
        email: email,
      );
      return accountId;
    } catch (_) {
      try {
        if (existingAccount == null) {
          if (savedAccessKey) {
            await storage.deleteAccountAccessKey(accountId);
          }
          await accountNotifier.removeAccount(accountId);
        } else {
          if (previousToken != null && previousToken.isNotEmpty) {
            await storage.saveAccountToken(existingAccount.id, previousToken);
          }
          if (savedAccessKey) {
            if (previousAccessKey != null && previousAccessKey.isNotEmpty) {
              await storage.saveAccountAccessKey(
                existingAccount.id,
                previousAccessKey,
              );
            } else {
              await storage.deleteAccountAccessKey(existingAccount.id);
            }
          }
        }
      } catch (rollbackError) {
        AppLogger.w(
          'Best-effort credential rollback failed: $rollbackError',
          'Auth',
        );
      }
      rethrow;
    }
  }

  Future<void> _enableAutoLoginForSavedSession() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_autoLoginKey) != true) {
      await prefs.setBool(_autoLoginKey, true);
      AppLogger.i(
        'Auto-login enabled after successful saved session login',
        'Auth',
      );
    }
  }
}

/// 是否已认证 Provider
@riverpod
bool isAuthenticated(Ref ref) {
  return ref.watch(authNotifierProvider).isAuthenticated;
}
