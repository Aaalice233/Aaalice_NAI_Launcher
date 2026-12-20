import 'dart:async';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../utils/app_logger.dart';

/// Single-WAL-handle manager for the mutable application SQLite database.
///
/// `sqflite_common_ffi` funnels all handles through a single worker isolate, so
/// opening 20 handles creates zero real query parallelism while multiplying
/// SQLite page-cache RAM and cross-handle `SQLITE_BUSY` risk. This class opens
/// **one** physical WAL handle per instance while preserving lease permits,
/// asynchronous closed-handle replacement, and real in-flight operation drain
/// on close/reset.
class ConnectionPool {
  final String dbPath;
  final int maxConnections;
  final Future<Database> Function()? _connectionFactory;

  Database? _connection;
  int _activeLeases = 0;
  int _activeOperations = 0;
  final Map<Database, int> _evictingLeaseCounts = <Database, int>{};
  final Map<Database, DateTime> _evictingStartTimes = <Database, DateTime>{};
  final _lock = Mutex();

  final List<Completer<void>> _waiters = <Completer<void>>[];
  final List<Completer<void>> _drainWaiters = <Completer<void>>[];

  static const Duration _evictionTimeout = Duration(seconds: 30);
  static const Duration _defaultOperationDrainTimeout = Duration(seconds: 5);
  static const Duration _defaultIdleLeaseDrainTimeout = Duration(
    milliseconds: 250,
  );
  Timer? _evictionTimer;

  bool _initialized = false;
  bool _draining = false;
  bool _disposed = false;
  bool _replenishing = false;
  Future<void>? _disposeFuture;

  /// 是否已初始化
  bool get isInitialized => _initialized;

  /// 是否正在排空等待关闭
  bool get isDraining => _draining;

  /// 是否已释放
  bool get isDisposed => _disposed;

  /// 当前打开的物理 SQLite 句柄数（单 WAL 句柄模式下稳态最多为 1）。
  int get openConnectionCount {
    var count = (_connection != null && _connection!.isOpen) ? 1 : 0;
    for (final db in _evictingLeaseCounts.keys) {
      if (db.isOpen) count++;
    }
    return count;
  }

  /// 当前正在执行的真实在途操作数（通过 [beginOperation]/[endOperation] 追踪）。
  int get inFlightOperationCount => _activeOperations;

  ConnectionPool({
    required this.dbPath,
    int maxConnections = 1,
    Future<Database> Function()? connectionFactory,
  }) : maxConnections = maxConnections < 1 ? 1 : maxConnections,
       _connectionFactory = connectionFactory;

  /// 初始化单 WAL 句柄
  Future<void> initialize() async {
    if (_initialized) return;
    if (_disposed || _draining) {
      throw StateError('ConnectionPool has been disposed');
    }

    _connection = await _createConnection();
    _initialized = true;
    AppLogger.i(
      'Initialized single WAL database handle (permits: $maxConnections)',
      'ConnectionPool',
    );
  }

  /// 创建单个独立的 WAL SQLite 句柄
  Future<Database> _createConnection() async {
    final connectionFactory = _connectionFactory;
    if (connectionFactory != null) {
      return connectionFactory();
    }

    return await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        singleInstance: false,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          await db.execute('PRAGMA journal_mode = WAL');
          await db.execute('PRAGMA busy_timeout = 5000');
        },
      ),
    );
  }

  /// 标记一个真实在途数据库操作开始（由租约执行边界或直连统计/健康检查调用）。
  void beginOperation() {
    _activeOperations++;
  }

  /// 标记一个真实在途数据库操作结束，并在排空归零时唤醒关闭等待者。
  void endOperation() {
    if (_activeOperations > 0) {
      _activeOperations--;
    }
    _notifyDrainWaitersIfIdle();
  }

  /// 获取共享 WAL 数据库句柄的租借许可
  Future<Database> acquire({Duration? timeout}) async {
    if (_disposed || _draining) {
      throw StateError('ConnectionPool has been disposed');
    }
    if (!_initialized) {
      throw StateError('ConnectionPool not initialized');
    }

    final stopwatch = Stopwatch()..start();

    await _lock.acquire();
    try {
      while (!_disposed &&
          !_draining &&
          (_activeLeases >= maxConnections ||
              (_connection == null && _replenishing))) {
        final completer = Completer<void>();
        _waiters.add(completer);
        _lock.release();

        try {
          if (timeout != null) {
            final remaining = timeout - stopwatch.elapsed;
            if (remaining <= Duration.zero) {
              throw TimeoutException(
                'Timed out waiting for database handle',
                timeout,
              );
            }
            await completer.future.timeout(remaining);
          } else {
            await completer.future;
          }
        } finally {
          _waiters.remove(completer);
          await _lock.acquire();
        }
      }

      if (_disposed || _draining) {
        throw StateError('ConnectionPool has been disposed');
      }

      var db = _connection;
      if (db != null && !db.isOpen) {
        AppLogger.d(
          'Database handle is closed, reopening single WAL handle',
          'ConnectionPool',
        );
        if (_activeLeases == 0) {
          _connection = null;
          _lock.release();
          try {
            await db.close();
          } catch (_) {
            // 忽略关闭错误
          } finally {
            await _lock.acquire();
          }
        }
        db = _connection;
      }

      if (db == null) {
        if (_disposed || _draining) {
          throw StateError('ConnectionPool has been disposed');
        }
        db = await _reopenSingleHandleLocked();
      }

      _activeLeases++;
      stopwatch.stop();
      _logSlowAcquisition(stopwatch.elapsedMilliseconds);
      return db;
    } finally {
      _lock.release();
    }
  }

  Future<Database> _reopenSingleHandleLocked() async {
    _replenishing = true;
    _lock.release();
    Database created;
    try {
      created = await _createConnection();
    } catch (_) {
      await _lock.acquire();
      _replenishing = false;
      _notifyWaiters();
      rethrow;
    }

    await _lock.acquire();
    _replenishing = false;
    if (_disposed || _draining) {
      _lock.release();
      try {
        if (created.isOpen) {
          await created.close();
        }
      } catch (_) {}
      await _lock.acquire();
      throw StateError('ConnectionPool has been disposed');
    }

    if (_connection != null && _connection!.isOpen) {
      final existing = _connection!;
      _lock.release();
      try {
        if (created.isOpen) {
          await created.close();
        }
      } catch (_) {}
      await _lock.acquire();
      _notifyWaiters();
      return existing;
    }

    _connection = created;
    _notifyWaiters();
    return created;
  }

  void _logSlowAcquisition(int acquisitionTimeMs) {
    if (acquisitionTimeMs > 1000) {
      AppLogger.w(
        'Slow connection acquisition: ${acquisitionTimeMs}ms '
        '(available: $availableCount, in-use: $inUseCount, '
        'in-flight: $_activeOperations)',
        'ConnectionPool',
      );
    }
  }

  /// 释放句柄许可
  Future<void> release(Database db) async {
    var shouldReplenishClosedConnection = false;
    Database? dbToClose;

    await _lock.acquire();
    try {
      final evictingCount = _evictingLeaseCounts[db];
      if (evictingCount != null) {
        final nextCount = evictingCount - 1;
        if (nextCount <= 0) {
          _evictingLeaseCounts.remove(db);
          _evictingStartTimes.remove(db);
          if (_evictingLeaseCounts.isEmpty) {
            _evictionTimer?.cancel();
            _evictionTimer = null;
          }
          if (db.isOpen) {
            dbToClose = db;
          }
        } else {
          _evictingLeaseCounts[db] = nextCount;
        }
        _notifyDrainWaitersIfIdle();
      } else if (identical(db, _connection)) {
        if (_activeLeases > 0) {
          _activeLeases--;
        }

        if (_disposed) {
          if (_activeLeases == 0) {
            _connection = null;
            if (db.isOpen) {
              dbToClose = db;
            }
          }
          _notifyDrainWaitersIfIdle();
        } else if (_draining) {
          _notifyDrainWaitersIfIdle();
        } else if (!db.isOpen) {
          if (_activeLeases == 0) {
            _connection = null;
            if (!_replenishing) {
              _replenishing = true;
              shouldReplenishClosedConnection = true;
            }
          }
        } else {
          _notifyWaiters();
        }
      } else {
        if (db.isOpen) {
          dbToClose = db;
        }
      }
    } finally {
      _lock.release();
    }

    if (dbToClose != null) {
      try {
        await dbToClose.close();
        AppLogger.d('Closed detached database handle on release', 'ConnectionPool');
      } catch (e) {
        AppLogger.w(
          'Failed to close detached database handle: $e',
          'ConnectionPool',
        );
      }
    }

    if (shouldReplenishClosedConnection) {
      scheduleMicrotask(() {
        unawaited(_replenishClosedConnection());
      });
    }
  }

  Future<void> _replenishClosedConnection() async {
    Database replacement;
    try {
      replacement = await _createConnection();
    } catch (e) {
      await _lock.acquire();
      try {
        _replenishing = false;
        _notifyWaiters();
      } finally {
        _lock.release();
      }
      AppLogger.w(
        'Failed to replenish closed database handle: $e',
        'ConnectionPool',
      );
      return;
    }

    var closeReplacement = false;
    await _lock.acquire();
    try {
      _replenishing = false;
      if (!_disposed && !_draining && _connection == null) {
        _connection = replacement;
        AppLogger.d(
          'Replenished closed database handle (available: $availableCount, in-use: $inUseCount)',
          'ConnectionPool',
        );
        _notifyWaiters();
      } else {
        closeReplacement = true;
      }
    } finally {
      _lock.release();
    }

    if (closeReplacement && replacement.isOpen) {
      try {
        await replacement.close();
      } catch (e) {
        AppLogger.w(
          'Failed to close unneeded replenished connection: $e',
          'ConnectionPool',
        );
      }
    }
  }

  /// 等待所有真实在途操作和活动租借排空，超时返回 `false`。
  Future<bool> drain({Duration timeout = _defaultOperationDrainTimeout}) {
    return _waitForDrain(timeout);
  }

  Future<bool> _waitForDrain(Duration timeout) async {
    if (_isIdleForClose) return true;
    final stopwatch = Stopwatch()..start();
    while (!_isIdleForClose) {
      final remaining = timeout - stopwatch.elapsed;
      if (remaining <= Duration.zero) {
        return false;
      }
      final completer = Completer<void>();
      _drainWaiters.add(completer);
      try {
        await completer.future.timeout(remaining);
      } on TimeoutException {
        return _isIdleForClose;
      } finally {
        _drainWaiters.remove(completer);
      }
    }
    return true;
  }

  bool get _isIdleForClose =>
      _activeOperations == 0 &&
      _activeLeases == 0 &&
      _evictingLeaseCounts.isEmpty;

  void _notifyDrainWaitersIfIdle() {
    if (!_isIdleForClose) return;
    for (final completer in _drainWaiters.toList()) {
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
    _drainWaiters.clear();
  }

  void _notifyWaiters() {
    for (final completer in _waiters.toList()) {
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
    _waiters.clear();
  }

  /// 优雅关闭单 WAL 句柄：先阻止新获取并真实排空在途操作，再关闭底层句柄。
  ///
  /// 若在 [drainTimeout] 后仍有未归还的泄漏/长驻租借，将其移入驱逐表并由
  /// [release] 或兜底超时定时器收尾关闭，避免阻塞调用方或丢失释放追踪。
  Future<void> dispose({Duration? drainTimeout}) {
    if (_disposed) return Future.value();
    final existing = _disposeFuture;
    if (existing != null) return existing;

    final future = _doDispose(drainTimeout: drainTimeout);
    _disposeFuture = future;
    return future.whenComplete(() {
      if (identical(_disposeFuture, future)) {
        _disposeFuture = null;
      }
    });
  }

  Future<void> _doDispose({Duration? drainTimeout}) async {
    _draining = true;

    if (_activeOperations > 0 || _activeLeases > 0) {
      final initialTimeout =
          drainTimeout ??
          (_activeOperations > 0
              ? _defaultOperationDrainTimeout
              : _defaultIdleLeaseDrainTimeout);
      await _waitForDrain(initialTimeout);

      // 若在短宽限窗口期间有已借出句柄真正启动了操作，给予完整操作排空窗口
      if (drainTimeout == null && _activeOperations > 0) {
        await _waitForDrain(_defaultOperationDrainTimeout);
      }
    }

    Database? handleToClose;
    await _lock.acquire();
    try {
      _disposed = true;

      final current = _connection;
      _connection = null;

      if (current != null) {
        if (_activeLeases == 0) {
          if (current.isOpen) {
            handleToClose = current;
          }
        } else {
          _evictingLeaseCounts[current] = _activeLeases;
          _evictingStartTimes[current] = DateTime.now();
          _activeLeases = 0;

          AppLogger.w(
            'ConnectionPool graceful shutdown: $inUseCount lease(s) still in use '
            '(in-flight ops: $_activeOperations), marked for eviction '
            '(timeout: ${_evictionTimeout.inSeconds}s)',
            'ConnectionPool',
          );
          _startEvictionTimer();
        }
      }
    } finally {
      _lock.release();
    }

    if (handleToClose != null) {
      try {
        await handleToClose.close();
      } catch (e) {
        AppLogger.w(
          'Error closing database handle during dispose: $e',
          'ConnectionPool',
        );
      }
    }

    // 在排空与关闭之后再通知排队的 acquire() 失败，避免调用方尚未挂接错误监听时
    // 在排空 await 期间触发未处理异步异常。
    _notifyWaitersWithError(StateError('ConnectionPool has been disposed'));
    _notifyDrainWaitersIfIdle();

    AppLogger.i('ConnectionPool disposed (graceful)', 'ConnectionPool');
  }

  void _startEvictionTimer() {
    _evictionTimer?.cancel();
    _evictionTimer = Timer.periodic(const Duration(seconds: 5), (timer) async {
      if (_evictingLeaseCounts.isEmpty) {
        timer.cancel();
        _evictionTimer = null;
        return;
      }

      final toForceClose = <Database>[];
      await _lock.acquire();
      try {
        final now = DateTime.now();
        for (final entry in _evictingStartTimes.entries) {
          if (now.difference(entry.value) > _evictionTimeout) {
            toForceClose.add(entry.key);
          }
        }

        for (final db in toForceClose) {
          _evictingLeaseCounts.remove(db);
          _evictingStartTimes.remove(db);
        }

        if (_evictingLeaseCounts.isEmpty) {
          timer.cancel();
          _evictionTimer = null;
        }
      } finally {
        _lock.release();
      }

      for (final db in toForceClose) {
        if (db.isOpen) {
          try {
            await db.close();
            AppLogger.w(
              'Force-closed evicted database handle after timeout',
              'ConnectionPool',
            );
          } catch (e) {
            AppLogger.w(
              'Error force-closing evicted database handle: $e',
              'ConnectionPool',
            );
          }
        }
      }

      _notifyDrainWaitersIfIdle();
    });
  }

  void _notifyWaitersWithError(Error error) {
    for (final completer in _waiters.toList()) {
      if (!completer.isCompleted) {
        completer.completeError(error);
      }
    }
    _waiters.clear();
  }

  /// 获取可用租借许可数
  int get availableCount {
    if (_disposed || _draining || _connection == null) return 0;
    final remaining = maxConnections - _activeLeases;
    return remaining > 0 ? remaining : 0;
  }

  /// 获取当前已借出（含驱逐中）许可数
  int get inUseCount {
    var evicting = 0;
    for (final count in _evictingLeaseCounts.values) {
      evicting += count;
    }
    return _activeLeases + evicting;
  }
}

/// 简单的互斥锁实现
class Mutex {
  Completer<void>? _completer;

  Future<void> acquire() async {
    while (true) {
      final current = _completer;
      if (current == null) {
        _completer = Completer<void>();
        return;
      }
      await current.future;
    }
  }

  void release() {
    final current = _completer;
    if (current != null) {
      _completer = null;
      current.complete();
    }
  }
}
