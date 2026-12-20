import 'dart:async';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../utils/app_logger.dart';
import 'connection_pool_holder.dart';

/// 连接租借异常
class ConnectionLeaseException implements Exception {
  final String message;
  final String? operationId;

  ConnectionLeaseException(this.message, {this.operationId});

  @override
  String toString() =>
      'ConnectionLeaseException: $message${operationId != null ? ' (operation: $operationId)' : ''}';
}

/// 连接已失效异常
class ConnectionInvalidException extends ConnectionLeaseException {
  ConnectionInvalidException({super.operationId})
    : super('Connection is no longer valid');
}

/// 连接版本不匹配异常
class ConnectionVersionMismatchException extends ConnectionLeaseException {
  final int expectedVersion;
  final int actualVersion;

  ConnectionVersionMismatchException({
    required this.expectedVersion,
    required this.actualVersion,
    super.operationId,
  }) : super(
         'Connection version mismatch: expected $expectedVersion, got $actualVersion',
       );
}

/// 连接租借令牌
///
/// 封装数据库连接及其生命周期管理，确保：
/// 1. 连接在有效期内且处于打开状态
/// 2. 连接版本与 [ConnectionPoolHolder] 一致
/// 3. 真实追踪在途操作，避免超时或重置期间提前释放/关闭句柄
/// 4. 稳态读写不发额外 `SELECT 1` 探活查询，保留失败自动识别与恢复路径
class ConnectionLease {
  final Database connection;
  final int poolVersion;
  final String? operationId;
  final DateTime issuedAt;
  final Stopwatch _usageTimer;
  final Future<void> Function(Database db) _releaseConnection;
  final void Function()? _onOperationStart;
  final void Function()? _onOperationEnd;
  final void Function(ConnectionLease)? onExpired;
  final void Function(ConnectionLease, Duration)? onLongUsage;

  bool _isValid = true;
  bool _isDisposed = false;
  bool _released = false;
  int _inFlightOperations = 0;
  int _validationCount = 0;

  /// 最大有效期
  static const maxAge = Duration(minutes: 5);

  /// 长时间使用阈值
  static const longUsageThreshold = Duration(seconds: 5);

  ConnectionLease({
    required this.connection,
    required this.poolVersion,
    this.operationId,
    Future<void> Function(Database db)? releaseConnection,
    void Function()? onOperationStart,
    void Function()? onOperationEnd,
    this.onExpired,
    this.onLongUsage,
  }) : issuedAt = DateTime.now(),
       _usageTimer = Stopwatch()..start(),
       _releaseConnection =
           releaseConnection ??
           ((db) => ConnectionPoolHolder.instance.release(db)),
       _onOperationStart = onOperationStart,
       _onOperationEnd = onOperationEnd;

  /// 检查租借是否有效
  bool get isValid => _isValid && !_isDisposed;

  /// 检查租借是否已释放
  bool get isDisposed => _isDisposed;

  /// 获取使用时长
  Duration get usageTime => _usageTimer.elapsed;

  /// 获取租借年龄
  Duration get age => DateTime.now().difference(issuedAt);

  /// 验证租借和句柄是否仍然有效（纯本地检查，不向 SQLite 发 `SELECT 1` 往返）。
  Future<bool> validate() async {
    if (!_isValid || _isDisposed) {
      AppLogger.d(
        'Connection lease invalid: valid=$_isValid, disposed=$_isDisposed',
        'ConnectionLease',
      );
      return false;
    }

    if (age > maxAge) {
      AppLogger.w(
        'Connection lease expired after ${age.inSeconds}s',
        'ConnectionLease',
      );
      _isValid = false;
      return false;
    }

    final currentVersion = ConnectionPoolHolder.version;
    if (currentVersion != poolVersion) {
      AppLogger.w(
        'Connection version mismatch: lease=$poolVersion, current=$currentVersion',
        'ConnectionLease',
      );
      _isValid = false;
      throw ConnectionVersionMismatchException(
        expectedVersion: poolVersion,
        actualVersion: currentVersion,
        operationId: operationId,
      );
    }

    _validationCount++;
    if (!connection.isOpen) {
      AppLogger.w('Connection handle is closed', 'ConnectionLease');
      _isValid = false;
      return false;
    }

    return true;
  }

  /// 快速同步验证
  bool validateFast() {
    if (!_isValid || _isDisposed) return false;
    if (age > maxAge) {
      _isValid = false;
      return false;
    }
    if (ConnectionPoolHolder.version != poolVersion) {
      _isValid = false;
      return false;
    }
    if (!connection.isOpen) {
      _isValid = false;
      return false;
    }
    return true;
  }

  /// 使用连接执行操作，并在真实执行期间向所属池上报在途操作计数。
  Future<T> execute<T>(
    Future<T> Function(Database db) operation, {
    bool validateBefore = true,
    bool autoRetry = true,
  }) async {
    if (_isDisposed) {
      throw ConnectionLeaseException(
        'Cannot execute on disposed lease',
        operationId: operationId,
      );
    }

    if (validateBefore) {
      final isValid = await validate();
      if (!isValid) {
        if (autoRetry) {
          AppLogger.d(
            'Connection invalid, requesting retry',
            'ConnectionLease',
          );
        }
        throw ConnectionInvalidException(operationId: operationId);
      }
    }

    _inFlightOperations++;
    _onOperationStart?.call();
    try {
      return await operation(connection);
    } on ConnectionVersionMismatchException {
      _isValid = false;
      rethrow;
    } catch (e) {
      final errorStr = e.toString().toLowerCase();
      if (errorStr.contains('database_closed') ||
          errorStr.contains('database is closed') ||
          errorStr.contains('database has already been closed')) {
        _isValid = false;
        throw ConnectionInvalidException(operationId: operationId);
      }
      rethrow;
    } finally {
      _inFlightOperations--;
      _onOperationEnd?.call();
      if (_isDisposed && _inFlightOperations == 0 && !_released) {
        unawaited(_releaseHandleSafely());
      }
    }
  }

  /// 释放连接租借回所属池；若有已超时但仍在底层执行的在途操作，延后至其结束时归还。
  Future<void> dispose() async {
    if (_isDisposed) return;

    _isDisposed = true;
    _usageTimer.stop();

    if (_usageTimer.elapsed > longUsageThreshold && onLongUsage != null) {
      onLongUsage!(this, _usageTimer.elapsed);
    }

    if (!_isValid && onExpired != null) {
      onExpired!(this);
    }

    if (_inFlightOperations == 0) {
      await _releaseHandleSafely();
    }
  }

  Future<void> _releaseHandleSafely() async {
    if (_released) return;
    _released = true;

    try {
      await _releaseConnection(connection);
    } catch (e) {
      final errorStr = e.toString().toLowerCase();
      if (errorStr.contains('not initialized') ||
          errorStr.contains('database_closed') ||
          errorStr.contains('disposed')) {
        AppLogger.d(
          'Ignoring release error during pool reset: $e',
          'ConnectionLease',
        );
        return;
      }
      rethrow;
    }
  }

  /// 获取诊断信息
  Map<String, dynamic> get diagnostics => {
    'operationId': operationId,
    'poolVersion': poolVersion,
    'currentVersion': ConnectionPoolHolder.version,
    'isValid': _isValid,
    'isDisposed': _isDisposed,
    'inFlightOperations': _inFlightOperations,
    'ageMs': age.inMilliseconds,
    'usageTimeMs': usageTime.inMilliseconds,
    'validationCount': _validationCount,
  };

  @override
  String toString() =>
      'ConnectionLease(operationId: $operationId, version: $poolVersion, age: ${age.inSeconds}s)';
}

/// 获取连接租借（稳态路径不执行 `SELECT 1` 探活查询）。
Future<ConnectionLease> acquireLease({
  String? operationId,
  Duration timeout = const Duration(seconds: 5),
  String dataSource = 'default',
}) async {
  final stopwatch = Stopwatch()..start();

  while (stopwatch.elapsed < timeout) {
    try {
      if (!ConnectionPoolHolder.isInitialized) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        continue;
      }

      final poolVersion = ConnectionPoolHolder.version;
      final pool = ConnectionPoolHolder.instance;
      final remaining = timeout - stopwatch.elapsed;
      if (remaining <= Duration.zero) break;

      final connection = await pool.acquire(timeout: remaining);

      if (!connection.isOpen ||
          !ConnectionPoolHolder.isVersionValid(poolVersion)) {
        try {
          await pool.release(connection);
        } catch (releaseError) {
          AppLogger.w(
            'Failed to release stale connection during lease acquire: $releaseError',
            'ConnectionLease',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
        continue;
      }

      return ConnectionLease(
        connection: connection,
        poolVersion: poolVersion,
        operationId: operationId,
        releaseConnection: pool.release,
        onOperationStart: pool.beginOperation,
        onOperationEnd: pool.endOperation,
        onLongUsage: (lease, duration) {
          AppLogger.w(
            'Long connection usage detected: ${duration.inSeconds}s '
            'for operation ${lease.operationId}',
            'ConnectionLease',
          );
        },
      );
    } on TimeoutException {
      break;
    } catch (e) {
      final errorStr = e.toString().toLowerCase();
      if (errorStr.contains('database_closed') ||
          errorStr.contains('not initialized') ||
          errorStr.contains('disposed')) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        continue;
      }
      rethrow;
    }
  }

  throw ConnectionLeaseException(
    'Timeout acquiring connection lease after ${timeout.inSeconds}s',
    operationId: operationId,
  );
}
