import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../utils/app_logger.dart';
import 'asset_database_manager.dart';
import 'connection_pool_holder.dart';
import 'data_source.dart' show HealthStatus;
import 'data_source_types.dart' show HealthCheckResult;
import 'datasources/danbooru_tag_data_source.dart';
import 'datasources/gallery_data_source.dart';

/// 数据库初始化状态
enum DatabaseInitState { uninitialized, initializing, initialized, error }

/// 数据库管理器
class DatabaseManager {
  DatabaseManager._();

  static DatabaseManager? _instance;
  static Future<DatabaseManager>? _initialization;

  /// 获取单例实例
  static DatabaseManager get instance {
    if (_instance == null) {
      throw StateError(
        'DatabaseManager not initialized. Call initialize() first.',
      );
    }
    return _instance!;
  }

  /// 初始化数据库管理器。并发调用共享同一次初始化，成功后才发布单例。
  static Future<DatabaseManager> initialize({int? maxConnections}) async {
    final existing = _instance;
    final pool = ConnectionPoolHolder.getInstanceOrNull();
    if (existing != null &&
        existing.isInitialized &&
        pool != null &&
        !pool.isDisposed) {
      AppLogger.d('DatabaseManager already initialized', 'DatabaseManager');
      return existing;
    }

    final inFlight = _initialization;
    if (inFlight != null) return inFlight;

    final connectionLimit = maxConnections ?? _defaultMaxConnections;
    final attempt = _initializeNew(maxConnections: connectionLimit);
    _initialization = attempt;
    try {
      return await attempt;
    } finally {
      if (identical(_initialization, attempt)) {
        _initialization = null;
      }
    }
  }

  static Future<DatabaseManager> _initializeNew({
    required int maxConnections,
  }) async {
    final stale = _instance;
    if (stale != null) {
      AppLogger.w(
        'Discarding unusable DatabaseManager instance',
        'DatabaseManager',
      );
      await stale.dispose();
    } else if (ConnectionPoolHolder.getInstanceOrNull() != null) {
      await ConnectionPoolHolder.dispose();
    }

    AppLogger.i('Initializing DatabaseManager...', 'DatabaseManager');
    final candidate = DatabaseManager._();
    try {
      await candidate._doInitialize(maxConnections: maxConnections);
      _instance = candidate;
      return candidate;
    } catch (error, stackTrace) {
      try {
        await candidate.dispose();
      } catch (cleanupError, cleanupStackTrace) {
        AppLogger.e(
          'Failed to clean up an unsuccessful DatabaseManager',
          cleanupError,
          cleanupStackTrace,
          'DatabaseManager',
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  // Wave 2B: 可变应用数据库默认单 WAL 句柄，避免多句柄共享单 FFI isolate 造成的
  // 页缓存重复占用和跨句柄 SQLITE_BUSY 风险；只读资产库仍由 AssetDatabaseManager 独立持有。
  static const int _defaultMaxConnections = 1;
  static const String _danbooruDbName = 'danbooru.db';

  int _maxConnections = _defaultMaxConnections;
  DatabaseInitState _state = DatabaseInitState.uninitialized;
  String? _dbPath;
  String? _errorMessage;

  // 数据源
  DanbooruTagDataSource? _danbooruTagDataSource;
  GalleryDataSource? _galleryDataSource;

  /// Danbooru 标签数据源
  DanbooruTagDataSource? get danbooruTagDataSource => _danbooruTagDataSource;

  /// 画廊数据源
  GalleryDataSource? get galleryDataSource => _galleryDataSource;

  T? getDataSource<T>(String name) {
    if (T == DanbooruTagDataSource) {
      return _danbooruTagDataSource as T?;
    }
    if (T == GalleryDataSource) {
      return _galleryDataSource as T?;
    }
    return null;
  }

  /// 获取初始化状态
  DatabaseInitState get state => _state;

  /// 获取数据库路径
  String? get dbPath => _dbPath;

  /// 获取错误信息
  String? get errorMessage => _errorMessage;

  /// 是否已初始化
  bool get isInitialized => _state == DatabaseInitState.initialized;

  /// 是否有错误
  bool get hasError => _state == DatabaseInitState.error;

  /// [initialize] 仅在完成后返回；保留此 Future 作为调用方兼容契约。
  Future<void> get initialized {
    if (_state == DatabaseInitState.initialized) return Future.value();
    if (_state == DatabaseInitState.error) {
      return Future.error(StateError(_errorMessage ?? 'Database init failed'));
    }
    return Future.error(StateError('Database initialization is not complete'));
  }

  /// 执行初始化
  Future<void> _doInitialize({required int maxConnections}) async {
    _state = DatabaseInitState.initializing;
    _maxConnections = maxConnections;

    try {
      await AssetDatabaseManager.initialize();

      _dbPath = await _getDatabasePath(_danbooruDbName);

      await ConnectionPoolHolder.initialize(
        dbPath: _dbPath!,
        maxConnections: maxConnections,
      );

      await _registerRuntimeDataSources();

      _state = DatabaseInitState.initialized;

      AppLogger.i('DatabaseManager initialized', 'DatabaseManager');
    } catch (e, stack) {
      _state = DatabaseInitState.error;
      _errorMessage = e.toString();

      AppLogger.e(
        'DatabaseManager initialization failed',
        e,
        stack,
        'DatabaseManager',
      );
      rethrow;
    }
  }

  /// 获取数据库路径
  Future<String> _getDatabasePath(String dbName) async {
    final appDir = await getApplicationSupportDirectory();
    final dbDir = Directory(p.join(appDir.path, 'databases'));
    if (!await dbDir.exists()) {
      await dbDir.create(recursive: true);
    }
    return p.join(dbDir.path, dbName);
  }

  /// 获取数据库连接（通过 Holder 获取当前有效实例）
  Future<Database> acquireDatabase() async {
    return await ConnectionPoolHolder.instance.acquire();
  }

  /// 释放数据库连接
  Future<void> releaseDatabase(Database db) async {
    await ConnectionPoolHolder.instance.release(db);
  }

  /// 获取数据库统计信息
  Future<Map<String, dynamic>> getStatistics() async {
    final pool = ConnectionPoolHolder.instance;
    final db = await pool.acquire();
    pool.beginOperation();

    try {
      final dbFile = File(_dbPath!);
      final fileSize = await dbFile.exists() ? await dbFile.length() : 0;

      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table'",
      );

      final tableStats = <String, int>{};
      for (final row in tables) {
        final tableName = row['name'] as String;
        final countResult = await db.rawQuery(
          'SELECT COUNT(*) as count FROM "$tableName"',
        );
        tableStats[tableName] = countResult.first['count'] as int? ?? 0;
      }

      return {
        'dbPath': _dbPath,
        'fileSize': fileSize,
        'tables': tableStats,
        'tableCount': tables.length,
        'connectionPool': {
          'maxConnections': _maxConnections,
          'openConnections': pool.openConnectionCount,
          'available': pool.availableCount,
          'inUse': pool.inUseCount,
          'inFlightOperations': pool.inFlightOperationCount,
          'poolVersion': ConnectionPoolHolder.version,
          'resetCount': ConnectionPoolHolder.resetCount,
        },
      };
    } finally {
      pool.endOperation();
      await pool.release(db);
    }
  }

  Future<void> recover({Duration? drainTimeout}) async {
    try {
      await ConnectionPoolHolder.reset(
        dbPath: _dbPath!,
        maxConnections: _maxConnections,
        drainTimeout: drainTimeout,
      );
      AppLogger.i('Database recovery completed', 'DatabaseManager');
    } catch (e, stack) {
      AppLogger.e('Database recovery failed', e, stack, 'DatabaseManager');
      throw StateError('Recovery failed: $e');
    }
  }

  /// 快速健康检查（按需探测资产库与可变应用库）
  Future<HealthCheckResult> quickHealthCheck() async {
    try {
      final assetHealth = await AssetDatabaseManager.instance
          .checkDatabasesExist();
      if (!assetHealth) {
        return HealthCheckResult(
          status: HealthStatus.corrupted,
          message: 'Asset databases missing',
          timestamp: DateTime.now(),
        );
      }

      final pool = ConnectionPoolHolder.instance;
      final db = await pool.acquire();
      pool.beginOperation();

      try {
        final result = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' LIMIT 1",
        );

        return HealthCheckResult(
          status: HealthStatus.healthy,
          message: 'Database is healthy',
          details: {
            'tableCount': result.length,
            'openConnections': pool.openConnectionCount,
            'poolVersion': ConnectionPoolHolder.version,
          },
          timestamp: DateTime.now(),
        );
      } catch (e) {
        return HealthCheckResult(
          status: HealthStatus.corrupted,
          message: 'Database health check failed: $e',
          timestamp: DateTime.now(),
        );
      } finally {
        pool.endOperation();
        await pool.release(db);
      }
    } catch (e) {
      return HealthCheckResult(
        status: HealthStatus.corrupted,
        message: 'Failed to acquire database connection: $e',
        timestamp: DateTime.now(),
      );
    }
  }

  /// 关闭数据库管理器（先停止数据源后台任务，再排空并关闭单 WAL 句柄）
  Future<void> dispose({Duration? drainTimeout}) async {
    try {
      await _danbooruTagDataSource?.dispose();
    } catch (e) {
      AppLogger.d(
        'Failed to dispose Danbooru tag data source: $e',
        'DatabaseManager',
      );
    }

    try {
      await _galleryDataSource?.dispose();
    } catch (e) {
      AppLogger.d(
        'Failed to dispose gallery data source: $e',
        'DatabaseManager',
      );
    }

    await ConnectionPoolHolder.dispose(drainTimeout: drainTimeout);

    _state = DatabaseInitState.uninitialized;
    if (identical(_instance, this)) {
      _instance = null;
    }

    AppLogger.i('DatabaseManager disposed', 'DatabaseManager');
  }

  Future<void> _registerRuntimeDataSources() async {
    _danbooruTagDataSource = DanbooruTagDataSource();
    await _danbooruTagDataSource!.initialize();

    _galleryDataSource = GalleryDataSource();
    await _galleryDataSource!.initialize();
  }
}
