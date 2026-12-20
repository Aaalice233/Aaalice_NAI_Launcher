import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/connection_pool.dart';
import 'package:nai_launcher/core/database/single_message_transaction.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/log_capture.dart';

// 撞上外部连接持有的写锁立刻报 SQLITE_BUSY，不等满连接池配置的 5 秒
Future<void> _failFastOnWriteLock(Database db) =>
    db.execute('PRAGMA busy_timeout = 0');

void main() {
  late Directory tempDir;
  late String dbPath;
  late ConnectionPool pool;
  late Database writer;
  late Database shared;
  late Database external;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await AppLogger.initialize(isTestEnvironment: true);
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('single_message_txn_');
    dbPath = p.join(tempDir.path, 'probe.db');
    pool = ConnectionPool(dbPath: dbPath, maxConnections: 2);
    await pool.initialize();
    writer = await pool.acquire();
    shared = await pool.acquire();
    await writer.execute(
      'CREATE TABLE probe (id INTEGER PRIMARY KEY, value INTEGER '
      'CHECK (value >= 0))',
    );
    external = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
  });

  tearDown(() async {
    if (external.isOpen) {
      await external.close();
    }
    await pool.release(shared);
    await pool.release(writer);
    await pool.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<int> rowCount(Database db) async {
    final rows = await db.rawQuery('SELECT COUNT(*) AS count FROM probe');
    return rows.single['count']! as int;
  }

  group('applyAtomically', () {
    test('连接池始终只打开单个 WAL 句柄供并发许可共享', () {
      expect(pool.openConnectionCount, 1);
      expect(identical(writer, shared), isTrue);
    });

    test('一次提交全部语句，只返回调用方语句的结果', () async {
      final results = await writer.applyAtomically((batch) {
        batch
          ..insert('probe', {'value': 1})
          ..insert('probe', {'value': 2})
          ..rawUpdate('UPDATE probe SET value = value + 10')
          ..rawQuery('SELECT value FROM probe ORDER BY value');
      });

      expect(results, hasLength(4));
      expect(results[0], 1);
      expect(results[1], 2);
      expect(results[2], 2);
      expect(batchQueryRows(results[3]), [
        {'value': 11},
        {'value': 12},
      ]);
      expect(await rowCount(external), 2);
    });

    test('noResult 照常提交并返回空列表', () async {
      final results = await writer.applyAtomically(
        (batch) => batch.insert('probe', {'value': 1}),
        noResult: true,
      );

      expect(results, isEmpty);
      expect(await rowCount(external), 1);
    });

    test('语句失败时整批回滚，连接上不残留事务和写锁', () async {
      final logs = await captureLogs(
        () => expectLater(
          writer.applyAtomically((batch) {
            batch
              ..insert('probe', {'value': 1})
              ..insert('probe', {'value': -1});
          }),
          throwsA(isA<DatabaseException>()),
        ),
      );

      expect(await rowCount(external), 0);
      expect(logs.where((line) => line.contains('Rollback')), isEmpty);

      await _failFastOnWriteLock(external);
      await external.insert('probe', {'value': 2});

      await writer.applyAtomically(
        (batch) => batch.insert('probe', {'value': 3}),
      );
      expect(await rowCount(external), 2);
    });

    test('BEGIN 本身拿不到外部写锁时原样抛出，回滚无事务可回不记日志', () async {
      await _failFastOnWriteLock(writer);
      await external.execute('BEGIN IMMEDIATE');
      try {
        final logs = await captureLogs(
          () => expectLater(
            writer.applyAtomically(
              (batch) => batch.insert('probe', {'value': 1}),
            ),
            throwsA(
              isA<DatabaseException>().having(
                (error) => error.getResultCode(),
                'resultCode',
                5,
              ),
            ),
          ),
        );
        expect(logs.where((line) => line.contains('Rollback')), isEmpty);
      } finally {
        await external.execute('ROLLBACK');
      }

      expect(await rowCount(writer), 0);
    });

    test('readOnly 提供一致读快照且退出时回滚，不提交意外写入、失败不留事务', () async {
      await writer.insert('probe', {'value': 7});

      final results = await writer.applyAtomically((batch) {
        batch
          ..insert('probe', {'value': 99})
          ..rawQuery('SELECT value FROM probe ORDER BY value');
      }, readOnly: true);

      // 快照内可见该语句结果，但退出 readTransaction 后回滚，外部与后续查询均不可见
      expect(batchQueryRows(results[1]), [
        {'value': 7},
        {'value': 99},
      ]);
      expect(await rowCount(writer), 1);
      expect(await rowCount(external), 1);

      // readOnly 批次内语句失败时也干净回滚，不影响后续事务
      await expectLater(
        writer.applyAtomically((batch) {
          batch.rawQuery('SELECT * FROM nonexistent_probe_table');
        }, readOnly: true),
        throwsA(isA<DatabaseException>()),
      );
      await writer.applyAtomically(
        (batch) => batch.insert('probe', {'value': 8}),
      );
      expect(await rowCount(external), 2);
    });

    test('单 WAL 句柄上的批量写入与并发单条写入自动排队，零 SQLITE_BUSY', () async {
      await _failFastOnWriteLock(writer);
      await Future.wait([
        () async {
          for (var round = 0; round < 5; round++) {
            await writer.applyAtomically((batch) {
              for (var i = 0; i < 50; i++) {
                batch.insert('probe', {'value': i});
              }
            }, noResult: true);
          }
        }(),
        () async {
          for (var i = 0; i < 30; i++) {
            await shared.insert('probe', {'value': i});
          }
        }(),
      ]);

      expect(await rowCount(external), 5 * 50 + 30);
    });
  });

  // 数据库层的事务与批处理统一经 SingleMessageTransaction（applyAtomically /
  // runInTransaction）走驱动原生事务生命周期，避免散落裸 BEGIN 或非事务 batch.apply。
  test('数据库层的事务与批处理只经 applyAtomically', () {
    final forbidden = RegExp(
      r'''\.transaction\(|executeTransaction|\.commit\(|\.apply\(|['"]BEGIN''',
    );
    final offenders = [
      for (final file
          in Directory('lib/core/database')
              .listSync(recursive: true)
              .whereType<File>()
              .where((file) => file.path.endsWith('.dart'))
              .where((file) => !file.path.endsWith('.g.dart'))
              .where(
                (file) =>
                    p.basename(file.path) != 'single_message_transaction.dart',
              ))
        for (final (index, line) in file.readAsLinesSync().indexed)
          if (forbidden.hasMatch(line)) '${file.path}:${index + 1}: $line',
    ];

    expect(offenders, isEmpty);
  });
}
