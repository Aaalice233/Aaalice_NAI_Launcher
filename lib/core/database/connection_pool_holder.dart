import 'dart:async';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../utils/app_logger.dart';
import 'connection_pool.dart';

/// 连接池预热结果
class WarmupResult {
  final bool success;
  final int validatedConnections;
  final Duration duration;
  final String? error;

  WarmupResult({
    required this.success,
    required this.validatedConnections,
    required this.duration,
    this.error,
  });

  @override
  String toString() =>
      'WarmupResult(success: $success, connections: $validatedConnections, duration: ${duration.inMilliseconds}ms)';
}

/// ConnectionPool 全局持有者
class ConnectionPoolHolder {
  static ConnectionPool? _instance;
  static Future<ConnectionPool>? _initialization;

  /// 连接池版本号，每次初始化或重置时递增，用于检测租借是否已跨代失效
  static int _version = 0;

  /// 累计重置次数（轻量诊断计数）
  static int _resetCount = 0;

  /// 获取当前连接池版本号
  static int get version => _version;

  /// 获取累计重置次数
  static int get resetCount => _resetCount;

  /// 检查版本是否匹配（用于检测重置）
  static bool isVersionValid(int expectedVersion) =>
      _version == expectedVersion;

  /// 获取当前实例
  static ConnectionPool get instance {
    final inst = _instance;
    if (inst == null) {
      throw StateError(
        'ConnectionPool not initialized. Call initialize() first.',
      );
    }
    return inst;
  }

  /// 检查是否已初始化
  static bool get isInitialized => _instance != null;

  /// 初始化（首次启动）
  static Future<ConnectionPool> initialize({
    required String dbPath,
    int maxConnections = 1,
    Future<Database> Function()? connectionFactory,
  }) async {
    if (_instance != null) {
      throw StateError(
        'ConnectionPool already initialized. Use reset() to recreate.',
      );
    }

    final inFlight = _initialization;
    if (inFlight != null) return inFlight;

    final attempt = _initializeNew(
      dbPath: dbPath,
      maxConnections: maxConnections,
      connectionFactory: connectionFactory,
    );
    _initialization = attempt;
    try {
      return await attempt;
    } finally {
      if (identical(_initialization, attempt)) {
        _initialization = null;
      }
    }
  }

  static Future<ConnectionPool> _initializeNew({
    required String dbPath,
    required int maxConnections,
    Future<Database> Function()? connectionFactory,
  }) async {
    _version++;
    final currentVersion = _version;
    final candidate = ConnectionPool(
      dbPath: dbPath,
      maxConnections: maxConnections,
      connectionFactory: connectionFactory,
    );
    try {
      await candidate.initialize();
      _instance = candidate;
    } catch (error, stackTrace) {
      try {
        await candidate.dispose();
      } catch (cleanupError, cleanupStackTrace) {
        AppLogger.e(
          'Failed to clean up an unsuccessful connection pool',
          cleanupError,
          cleanupStackTrace,
          'ConnectionPoolHolder',
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }

    AppLogger.i(
      'ConnectionPool initialized (version: $currentVersion)',
      'ConnectionPoolHolder',
    );
    return candidate;
  }

  /// 排空旧句柄的真实在途操作并关闭后，重新打开新的单 WAL 句柄。
  static Future<ConnectionPool> reset({
    required String dbPath,
    int maxConnections = 1,
    Duration? drainTimeout,
  }) async {
    final oldInstance = _instance;
    _instance = null;
    _version++;
    _resetCount++;
    final currentVersion = _version;

    if (oldInstance != null) {
      await oldInstance.dispose(drainTimeout: drainTimeout);
    }

    final newInstance = ConnectionPool(
      dbPath: dbPath,
      maxConnections: maxConnections,
    );
    try {
      await newInstance.initialize();
      _instance = newInstance;
    } catch (error, stackTrace) {
      try {
        await newInstance.dispose();
      } catch (_) {}
      Error.throwWithStackTrace(error, stackTrace);
    }

    AppLogger.i(
      'ConnectionPool reset (version: $currentVersion, resets: $_resetCount)',
      'ConnectionPoolHolder',
    );
    return newInstance;
  }

  /// 获取当前实例（如果已初始化）
  static ConnectionPool? getInstanceOrNull() {
    return _instance;
  }

  /// 排空并销毁当前句柄（应用退出时）
  static Future<void> dispose({Duration? drainTimeout}) async {
    final inst = _instance;
    _instance = null;
    if (inst != null) {
      await inst.dispose(drainTimeout: drainTimeout);
    }
  }

  /// 按需探活验证（单 WAL 句柄模式下不再在启动路径强制调用）
  static Future<WarmupResult> warmup({
    int connections = 1,
    Duration timeout = const Duration(seconds: 5),
    String validationQuery = 'SELECT 1',
  }) async {
    final stopwatch = Stopwatch()..start();

    if (!isInitialized) {
      return WarmupResult(
        success: false,
        validatedConnections: 0,
        duration: stopwatch.elapsed,
        error: 'Connection pool not initialized',
      );
    }

    final pool = instance;
    var validatedCount = 0;
    String? lastError;

    try {
      final conn = await pool.acquire(timeout: timeout);
      pool.beginOperation();
      try {
        await conn
            .rawQuery(validationQuery)
            .timeout(const Duration(seconds: 2));
        validatedCount = 1;
      } catch (e) {
        lastError = 'Validation failed: $e';
      } finally {
        pool.endOperation();
        try {
          await pool.release(conn);
        } catch (releaseError) {
          AppLogger.d(
            'Failed to release warmup connection: $releaseError',
            'ConnectionPoolHolder',
          );
        }
      }
    } on TimeoutException {
      lastError = 'Connection acquisition timeout';
    } catch (e) {
      lastError = 'Failed to acquire connection: $e';
    }

    stopwatch.stop();
    final success = validatedCount > 0;
    return WarmupResult(
      success: success,
      validatedConnections: validatedCount,
      duration: stopwatch.elapsed,
      error: success ? null : lastError,
    );
  }

  static Future<WarmupResult> resetAndWarmup({
    required String dbPath,
    int maxConnections = 1,
    int warmupConnections = 1,
    Duration warmupTimeout = const Duration(seconds: 5),
    Duration? drainTimeout,
  }) async {
    await reset(
      dbPath: dbPath,
      maxConnections: maxConnections,
      drainTimeout: drainTimeout,
    );

    return await warmup(connections: warmupConnections, timeout: warmupTimeout);
  }
}
