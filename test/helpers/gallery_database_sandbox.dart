import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_tables.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 每个操作直接用池内的一条连接执行，不重试，数据库错误原样抛出。
class PoolGalleryGateway implements GalleryDatabaseGateway {
  @override
  Future<T> execute<T>(
    String operationName,
    Future<T> Function(Database db) operation, {
    Duration? timeout,
    int? maxRetries,
  }) async {
    final pool = ConnectionPoolHolder.instance;
    final db = await pool.acquire();
    try {
      return await operation(db);
    } finally {
      await pool.release(db);
    }
  }
}

/// 当前用例的临时目录与已初始化的图库数据源。
final class GalleryDatabaseSandbox {
  static const _rejectMetadataTrigger = 'test_reject_gallery_metadata';
  static const _rejectRelocationTrigger = 'test_reject_gallery_relocation';

  late Directory root;
  late GalleryDataSource dataSource;

  /// 元数据表在 SQLite 层拒绝写入，直到 [allowMetadataWrites]。
  Future<void> rejectMetadataWrites() => _execute('''
    CREATE TRIGGER $_rejectMetadataTrigger
    BEFORE INSERT ON ${GalleryTables.metadata}
    BEGIN
      SELECT RAISE(ABORT, 'metadata write rejected');
    END
  ''');

  Future<void> allowMetadataWrites() =>
      _execute('DROP TRIGGER IF EXISTS $_rejectMetadataTrigger');

  /// 图片表拒绝修改路径，直到 [allowRelocations]。
  Future<void> rejectRelocations() => _execute('''
    CREATE TRIGGER $_rejectRelocationTrigger
    BEFORE UPDATE OF file_path ON ${GalleryTables.images}
    BEGIN
      SELECT RAISE(ABORT, 'relocation rejected');
    END
  ''');

  Future<void> allowRelocations() =>
      _execute('DROP TRIGGER IF EXISTS $_rejectRelocationTrigger');

  /// 之后读写 [table] 都在 SQLite 层报错，直到 [restoreTable]。
  Future<void> breakTable(String table) =>
      _execute('ALTER TABLE $table RENAME TO ${table}_broken');

  Future<void> restoreTable(String table) =>
      _execute('ALTER TABLE ${table}_broken RENAME TO $table');

  /// 撞上别的连接持有的写锁立刻报 SQLITE_BUSY，不等满连接池配置的 5 秒。
  Future<void> failFastOnWriteLock() async {
    final pool = ConnectionPoolHolder.instance;
    final connections = [
      for (var index = 0; index < pool.maxConnections; index++)
        await pool.acquire(),
    ];
    for (final db in connections) {
      await db.execute('PRAGMA busy_timeout = 0');
      await pool.release(db);
    }
  }

  Future<void> _execute(String sql) =>
      PoolGalleryGateway().execute('test', (db) => db.execute(sql));
}

/// 每个用例在独立临时目录里准备 SQLite 图库、Hive 与连接池，结束后释放并删除目录。
///
/// 用例自己的 tearDown 先于这里执行，扫描器等依赖数据源的对象应在其中释放。
GalleryDatabaseSandbox useGalleryDatabaseSandbox(String prefix) {
  final sandbox = GalleryDatabaseSandbox();

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await AppLogger.initialize(isTestEnvironment: true);
  });

  setUp(() async {
    sandbox.root = await Directory.systemTemp.createTemp(prefix);
    final hivePath = p.join(sandbox.root.path, 'hive');
    await Directory(hivePath).create(recursive: true);
    Hive.init(hivePath);
    await ConnectionPoolHolder.initialize(
      dbPath: p.join(sandbox.root.path, 'gallery.db'),
      maxConnections: 2,
    );
    sandbox.dataSource = GalleryDataSource();
    await sandbox.dataSource.initialize();
  });

  tearDown(() async {
    await Hive.close();
    await sandbox.dataSource.dispose();
    await ConnectionPoolHolder.dispose();
    await _deleteWithRetry(sandbox.root);
  });

  return sandbox;
}

// Windows 上 SQLite 与 Hive 句柄可能晚一点才释放，删不掉时稍后重试
Future<void> _deleteWithRetry(Directory directory) async {
  for (var attempt = 1; attempt <= 5; attempt++) {
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
      return;
    } on PathAccessException {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}
