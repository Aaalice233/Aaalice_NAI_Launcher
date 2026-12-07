import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/asset_database_manager.dart';
import 'package:nai_launcher/core/database/base_data_source.dart';
import 'package:nai_launcher/core/database/connection_lease.dart';
import 'package:nai_launcher/core/database/connection_pool.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/data_source.dart';
import 'package:nai_launcher/core/database/database_manager.dart';
import 'package:nai_launcher/core/database/single_message_transaction.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _TestDataSource extends EnhancedBaseDataSource {
  @override
  String get name => 'singleHandleTest';

  @override
  DataSourceType get type => DataSourceType.gallery;

  @override
  Set<String> get dependencies => const {};

  @override
  Future<void> doInitialize() async {
    await execute('createTable', (db) async {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS items (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          tag TEXT NOT NULL,
          val INTEGER NOT NULL CHECK (val >= 0)
        )
      ''');
    });
  }

  @override
  Future<DataSourceHealth> doCheckHealth() async => DataSourceHealth(
    status: HealthStatus.healthy,
    message: 'ok',
    timestamp: DateTime.now(),
  );

  @override
  Future<void> doClear() async {}

  @override
  Future<void> doRestore() async {}

  @override
  Future<void> doDispose() async {}
}

class _TestPathProviderPlatform extends PathProviderPlatform {
  _TestPathProviderPlatform({required this.appSupportPath});

  final String appSupportPath;

  @override
  Future<String?> getApplicationSupportPath() async => appSupportPath;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await AppLogger.initialize(isTestEnvironment: true);
  });

  setUp(() async {
    try {
      await DatabaseManager.instance.dispose();
    } catch (_) {}
    if (ConnectionPoolHolder.isInitialized) {
      await ConnectionPoolHolder.dispose();
    }
    AssetDatabaseManager.resetForTesting();
    tempDir = await Directory.systemTemp.createTemp(
      'single_handle_concurrency_test_',
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', null);
    try {
      await DatabaseManager.instance.dispose();
    } catch (_) {}
    if (ConnectionPoolHolder.isInitialized) {
      await ConnectionPoolHolder.dispose();
    }
    await _deleteDirectoryWithRetry(tempDir);
  });

  group('Wave 2B single WAL handle concurrency & safety gates', () {
    test(
      'failed transaction rollback under concurrent interleaved ordinary reads '
      'never exposes partial/uncommitted rows or nested transaction errors',
      () async {
        final dbPath = p.join(tempDir.path, 'rollback_interleave.db');
        final pool = ConnectionPool(dbPath: dbPath, maxConnections: 4);
        addTearDown(pool.dispose);
        await pool.initialize();
        expect(pool.openConnectionCount, 1);

        final db = await pool.acquire();
        addTearDown(() => pool.release(db));

        await db.execute('''
          CREATE TABLE ledger (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            batch_tag TEXT NOT NULL,
            amount INTEGER NOT NULL CHECK (amount >= 0)
          )
        ''');

        final observedPartialReads = <int>[];
        final nestedTransactionErrors = <Object>[];
        var completedReads = 0;
        var failedTxns = 0;

        // 1. Interleave failing `applyAtomically` batches with ordinary reads
        //    AND read-only snapshots on the exact same WAL handle.
        final batchPhaseFutures = <Future<void>>[];
        for (var round = 0; round < 20; round++) {
          batchPhaseFutures.add(() async {
            try {
              await db.applyAtomically((batch) {
                batch
                  ..insert('ledger', {'batch_tag': 'bad_$round', 'amount': 100})
                  ..insert('ledger', {'batch_tag': 'bad_$round', 'amount': 200})
                  // Violates CHECK (amount >= 0) -> must roll back entire batch
                  ..insert('ledger', {'batch_tag': 'bad_$round', 'amount': -1});
              });
              fail('Expected CHECK constraint DatabaseException');
            } on DatabaseException catch (error) {
              if (error.toString().toLowerCase().contains(
                'cannot start a transaction within a transaction',
              )) {
                nestedTransactionErrors.add(error);
              }
              failedTxns++;
            }
          }());

          // Fire multiple concurrent ordinary reads on `db` directly
          for (var r = 0; r < 3; r++) {
            batchPhaseFutures.add(() async {
              final rows = await db.rawQuery(
                "SELECT COUNT(*) AS n FROM ledger WHERE batch_tag LIKE 'bad_%'",
              );
              final n = (rows.single['n']! as num).toInt();
              if (n != 0) observedPartialReads.add(n);
              completedReads++;
            }());
          }
        }

        // 2. Interleave multi-step async `runInTransaction((txn) ...)` with an
        //    explicit `await` yield between write #1 and failing write #2,
        //    bombarded by ordinary `db.rawQuery` reads on the SAME handle.
        for (var round = 0; round < 10; round++) {
          batchPhaseFutures.add(() async {
            try {
              await db.runInTransaction((txn) async {
                await txn.insert('ledger', {
                  'batch_tag': 'async_bad_$round',
                  'amount': 42,
                });
                // Yield to event loop so concurrent ordinary reads queue behind
                // the active transaction instead of interleaving with rollback.
                await Future<void>.delayed(const Duration(milliseconds: 2));
                await txn.insert('ledger', {
                  'batch_tag': 'async_bad_$round',
                  'amount': -5,
                });
              });
              fail('Expected CHECK constraint DatabaseException');
            } on DatabaseException catch (error) {
              if (error.toString().toLowerCase().contains(
                'cannot start a transaction within a transaction',
              )) {
                nestedTransactionErrors.add(error);
              }
              failedTxns++;
            }
          }());

          for (var r = 0; r < 3; r++) {
            batchPhaseFutures.add(() async {
              final rows = await db.rawQuery(
                "SELECT COUNT(*) AS n FROM ledger "
                "WHERE batch_tag LIKE 'async_bad_%'",
              );
              final n = (rows.single['n']! as num).toInt();
              if (n != 0) observedPartialReads.add(n);
              completedReads++;
            }());
          }
        }

        await Future.wait(batchPhaseFutures).timeout(
          const Duration(seconds: 15),
        );

        expect(failedTxns, 30);
        expect(completedReads, 90);
        expect(
          observedPartialReads,
          isEmpty,
          reason: 'Ordinary reads must never see uncommitted rows before ROLLBACK',
        );
        expect(
          nestedTransactionErrors,
          isEmpty,
          reason: 'Must never hit cannot start a transaction within a transaction',
        );

        // Verify the handle remains completely healthy for subsequent writes
        await db.applyAtomically((batch) {
          batch.insert('ledger', {'batch_tag': 'good', 'amount': 777});
        });
        final finalRows = await db.rawQuery('SELECT batch_tag, amount FROM ledger');
        expect(finalRows, [
          {'batch_tag': 'good', 'amount': 777},
        ]);
      },
    );

    test(
      'concurrent writers queue cleanly on the single WAL handle with zero SQLITE_BUSY',
      () async {
        final dbPath = p.join(tempDir.path, 'concurrent_writers.db');
        final pool = await ConnectionPoolHolder.initialize(
          dbPath: dbPath,
          maxConnections: 4,
        );
        expect(pool.openConnectionCount, 1);

        final ds = _TestDataSource();
        await ds.initialize();

        // Set busy_timeout = 0 to prove serialization happens cleanly without
        // ever relying on SQLite busy-retry loops between competing handles.
        await ds.execute('zeroBusyTimeout', (db) async {
          await db.execute('PRAGMA busy_timeout = 0');
        });

        const writerCount = 16;
        const rowsPerWriter = 10;
        final busyErrors = <Object>[];

        await Future.wait([
          for (var w = 0; w < writerCount; w++)
            () async {
              try {
                await ds.execute('writer_$w', (db) async {
                  if (w.isEven) {
                    await db.applyAtomically((batch) {
                      for (var i = 0; i < rowsPerWriter; i++) {
                        batch.insert('items', {'tag': 'w${w}_$i', 'val': i});
                      }
                    }, noResult: true);
                  } else {
                    await db.runInTransaction((txn) async {
                      for (var i = 0; i < rowsPerWriter; i++) {
                        await txn.insert('items', {'tag': 'w${w}_$i', 'val': i});
                      }
                    });
                  }
                });
              } catch (e) {
                busyErrors.add(e);
                rethrow;
              }
            }(),
        ]);

        expect(busyErrors, isEmpty);
        expect(pool.openConnectionCount, 1);

        final count = await ds.execute('countRows', (db) async {
          final rows = await db.rawQuery('SELECT COUNT(*) AS n FROM items');
          return (rows.single['n']! as num).toInt();
        });
        expect(count, writerCount * rowsPerWriter);
      },
    );

    test(
      'close and reset drain real in-flight queries cleanly before reopening',
      () async {
        final dbPath = p.join(tempDir.path, 'drain_reset.db');
        final oldPool = await ConnectionPoolHolder.initialize(
          dbPath: dbPath,
          maxConnections: 1,
        );
        final ds = _TestDataSource();
        await ds.initialize();

        final enteredOperation = Completer<void>();
        final allowOperationToFinish = Completer<void>();

        // Start a real in-flight write operation through EnhancedBaseDataSource
        final inFlightWrite = ds.execute('slowWrite', (db) async {
          enteredOperation.complete();
          await allowOperationToFinish.future;
          await db.applyAtomically((batch) {
            batch.insert('items', {'tag': 'drained_write', 'val': 99});
          }, noResult: true);
          return 'committed';
        });

        await enteredOperation.future.timeout(const Duration(seconds: 2));
        expect(oldPool.inFlightOperationCount, 1);
        expect(oldPool.inUseCount, 1);

        // Trigger reset while the real operation is actively in flight
        var resetCompleted = false;
        final resetFuture = ConnectionPoolHolder.reset(
          dbPath: dbPath,
          maxConnections: 1,
          drainTimeout: const Duration(seconds: 5),
        ).then((newPool) {
          resetCompleted = true;
          return newPool;
        });

        // Verify reset genuinely waits for the real in-flight operation rather
        // than closing prematurely or returning immediately
        await Future<void>.delayed(const Duration(milliseconds: 80));
        expect(resetCompleted, isFalse);
        expect(oldPool.isDraining, isTrue);
        await expectLater(oldPool.acquire(), throwsA(isA<StateError>()));

        // Let the in-flight write finish on the still-open old handle
        allowOperationToFinish.complete();
        expect(await inFlightWrite, 'committed');

        final newPool = await resetFuture.timeout(const Duration(seconds: 3));
        expect(resetCompleted, isTrue);
        expect(oldPool.isDisposed, isTrue);
        expect(oldPool.inFlightOperationCount, 0);
        expect(oldPool.inUseCount, 0);
        expect(oldPool.openConnectionCount, 0);
        expect(newPool.openConnectionCount, 1);

        // Verify the reopened single WAL handle sees the drained write cleanly
        final rows = await ds.execute('verifyDrainedWrite', (db) {
          return db.rawQuery('SELECT tag, val FROM items');
        });
        expect(rows, [
          {'tag': 'drained_write', 'val': 99},
        ]);
      },
    );

    test(
      'timed-out non-idempotent execute does not retry and duplicate mutations, '
      'and reset waits for the underlying operation to settle',
      () async {
        final dbPath = p.join(tempDir.path, 'timeout_idempotency.db');
        final pool = await ConnectionPoolHolder.initialize(
          dbPath: dbPath,
          maxConnections: 1,
        );
        final ds = _TestDataSource();
        await ds.initialize();

        final started = Completer<void>();
        final releaseSlowMutation = Completer<void>();
        var invocations = 0;

        // Default retryOnTimeout: false MUST NOT re-execute on timeout
        final timedOutCall = ds.execute(
          'nonIdempotentInsert',
          (db) async {
            invocations++;
            if (!started.isCompleted) started.complete();
            await releaseSlowMutation.future;
            await db.insert('items', {'tag': 'once_only', 'val': 1});
          },
          timeout: const Duration(milliseconds: 60),
          maxRetries: 3,
        );

        await started.future.timeout(const Duration(seconds: 2));
        await expectLater(
          timedOutCall,
          throwsA(
            isA<DataSourceOperationException>().having(
              (e) => e.originalError,
              'originalError',
              isA<TimeoutException>(),
            ),
          ),
        );

        // Underlying operation is still tracked as in-flight until it settles
        expect(pool.inFlightOperationCount, 1);
        var resetDone = false;
        final resetFuture = ConnectionPoolHolder.reset(
          dbPath: dbPath,
          maxConnections: 1,
          drainTimeout: const Duration(seconds: 5),
        ).then((newPool) {
          resetDone = true;
          return newPool;
        });

        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(resetDone, isFalse);

        // Settle the timed-out mutation; reset drains cleanly and row exists ONCE
        releaseSlowMutation.complete();
        await resetFuture.timeout(const Duration(seconds: 3));
        expect(resetDone, isTrue);
        expect(invocations, 1);

        final rows = await ds.execute('checkSingleRow', (db) {
          return db.rawQuery("SELECT tag FROM items WHERE tag = 'once_only'");
        });
        expect(rows, hasLength(1));

        // Explicit retryOnTimeout: true still works for strictly idempotent ops
        var idempotentAttempts = 0;
        final retried = await ds.execute<String>(
          'idempotentRead',
          (db) async {
            idempotentAttempts++;
            if (idempotentAttempts == 1) {
              await Future<void>.delayed(const Duration(milliseconds: 120));
            }
            return 'ok';
          },
          timeout: const Duration(milliseconds: 40),
          maxRetries: 3,
          retryOnTimeout: true,
        );
        expect(retried, 'ok');
        expect(idempotentAttempts, 2);
      },
    );

    test(
      'steady-state lease acquisition performs zero SELECT 1 health probes '
      'while still rejecting closed handles synchronously',
      () async {
        final dbPath = p.join(tempDir.path, 'no_select_1.db');
        final realDb = await databaseFactoryFfi.openDatabase(
          dbPath,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        addTearDown(() async {
          if (realDb.isOpen) await realDb.close();
        });

        final queries = <String>[];
        final spyDb = _QuerySpyDatabase(realDb, queries);

        await ConnectionPoolHolder.initialize(
          dbPath: dbPath,
          maxConnections: 1,
          connectionFactory: () async => spyDb,
        );

        // Run 25 consecutive acquireLease() + validate() + execute() cycles:
        // neither acquireLease() nor validate() may issue a `SELECT 1` probe.
        for (var i = 0; i < 25; i++) {
          final lease = await acquireLease(operationId: 'probe_$i');
          try {
            await lease.execute((db) async {
              await db.rawQuery('SELECT 42 AS answer');
            }, validateBefore: true);
          } finally {
            await lease.dispose();
          }
        }

        expect(
          queries.where((q) => q.trim().toUpperCase() == 'SELECT 1'),
          isEmpty,
        );
        expect(queries, hasLength(25));

        // Closing the underlying handle is caught synchronously without SELECT 1
        final lease = await acquireLease(operationId: 'closed_handle_check');
        await realDb.close();
        try {
          await expectLater(
            lease.execute(
              (db) async => db.rawQuery('SELECT 42'),
              validateBefore: true,
            ),
            throwsA(isA<ConnectionInvalidException>()),
          );
          expect(lease.isValid, isFalse);
        } finally {
          await lease.dispose();
        }
      },
    );

    test(
      'read-only asset DB handles remain independent across mutable WAL reset and dispose',
      () async {
        final appSupportDir = await Directory(
          p.join(tempDir.path, 'app_support'),
        ).create(recursive: true);
        PathProviderPlatform.instance = _TestPathProviderPlatform(
          appSupportPath: appSupportDir.path,
        );

        final assetBytes = <String, Uint8List>{
          'assets/databases/manifest.json': await File(
            'assets/databases/manifest.json',
          ).readAsBytes(),
          'assets/databases/tag_catalog.db': await File(
            'assets/databases/tag_catalog.db',
          ).readAsBytes(),
        };
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMessageHandler('flutter/assets', (message) async {
              final key = utf8.decode(
                message!.buffer.asUint8List(
                  message.offsetInBytes,
                  message.lengthInBytes,
                ),
              );
              final bytes = assetBytes[key];
              if (bytes == null) {
                throw StateError('Unexpected asset request: $key');
              }
              return ByteData.sublistView(bytes);
            });

        final manager = await DatabaseManager.initialize();
        final stats = await manager.getStatistics();
        final poolStats = stats['connectionPool'] as Map<String, dynamic>;
        expect(poolStats['maxConnections'], 1);
        expect(poolStats['openConnections'], 1);

        // Open independent read-only tag_catalog.db handle
        final tagCatalogDb = await AssetDatabaseManager.instance
            .openTagCatalogDatabase();
        addTearDown(() async {
          if (tagCatalogDb.isOpen) await tagCatalogDb.close();
        });

        final beforeCount = (await tagCatalogDb.rawQuery(
          'SELECT COUNT(*) AS n FROM tags',
        )).single['n']! as int;
        expect(beforeCount, greaterThan(0));

        // Recover (drain + reset) the mutable application DB
        await manager.recover();
        expect(tagCatalogDb.isOpen, isTrue);
        final afterRecoverCount = (await tagCatalogDb.rawQuery(
          'SELECT COUNT(*) AS n FROM tags',
        )).single['n']! as int;
        expect(afterRecoverCount, beforeCount);

        // Dispose the mutable DatabaseManager completely
        await manager.dispose();
        expect(ConnectionPoolHolder.isInitialized, isFalse);

        // Read-only asset DB handle MUST remain open and queryable
        expect(tagCatalogDb.isOpen, isTrue);
        final afterDisposeCount = (await tagCatalogDb.rawQuery(
          'SELECT COUNT(*) AS n FROM tags',
        )).single['n']! as int;
        expect(afterDisposeCount, beforeCount);
      },
    );
  });
}

class _QuerySpyDatabase implements Database {
  _QuerySpyDatabase(this._inner, this._queries);

  final Database _inner;
  final List<String> _queries;

  @override
  bool get isOpen => _inner.isOpen;

  @override
  String get path => _inner.path;

  @override
  Database get database => _inner.database;

  @override
  Future<void> close() => _inner.close();

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) {
    _queries.add(sql);
    return _inner.rawQuery(sql, arguments);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} not stubbed');
}

Future<void> _deleteDirectoryWithRetry(Directory directory) async {
  for (var attempt = 1; attempt <= 20; attempt++) {
    if (!await directory.exists()) return;
    try {
      await directory.delete(recursive: true);
      return;
    } on FileSystemException {
      if (attempt == 20) return;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}
