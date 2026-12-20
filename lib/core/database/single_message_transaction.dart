import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../utils/app_logger.dart';
import 'database_error_summary.dart';

/// [SingleMessageTransaction.applyAtomically] 结果中一条 rawQuery 的行。
List<Map<String, Object?>> batchQueryRows(Object? result) =>
    result! as List<Map<String, Object?>>;

/// 单 WAL 句柄事务执行辅助扩展。
///
/// 使用 SQLite 驱动原生的 `transaction()` / `readTransaction()`，将 `Transaction`
/// 执行器穿透所有嵌套语句，并由驱动在 `BEGIN` → 语句/批处理 → `COMMIT`/`ROLLBACK`
/// 全周期持有连接锁与事务 ID。同一句柄上的无关普通读/写会自动排队，直到事务提交或
/// 回滚彻底结束，杜绝失败回滚前读到未提交脏数据或 `cannot start a transaction within a transaction`。
extension SingleMessageTransaction on Database {
  /// 在驱动原生事务中执行 [build] 入队的全部语句，只返回调用方语句的结果。
  ///
  /// [readOnly] 为 `true` 时使用 [readTransaction]，在一致读快照内执行并在退出时回滚，
  /// 不会误提交任何写操作；[noResult] 与 sqflite 一致，返回空列表。
  Future<List<Object?>> applyAtomically(
    void Function(Batch batch) build, {
    bool readOnly = false,
    bool noResult = false,
  }) async {
    Future<List<Object?>> runBatch(Transaction txn) {
      final batch = txn.batch();
      build(batch);
      return batch.commit(noResult: noResult);
    }

    try {
      return readOnly
          ? await readTransaction<List<Object?>>(runBatch)
          : await transaction<List<Object?>>(runBatch);
    } on UnimplementedError {
      // 仅对测试用 SQL 录制替身（`database != this` 且未实现 `transaction()`）回退；
      // 所有真实 sqflite 句柄均满足 `identical(this, database)`，始终走原生事务。
      if (identical(this, database)) rethrow;
      return _applyFallbackBatch(
        build,
        readOnly: readOnly,
        noResult: noResult,
      );
    }
  }

  /// 在驱动原生事务内运行多步嵌套回调，调用方必须在回调内始终使用传入的 [txn]。
  ///
  /// 在 [action] 执行及失败回滚期间，直接发起在 `this` 上的普通读写会自动排队，
  /// 不会交错执行；切勿在 [action] 内部回调 `this`（否则会导致自锁）。
  Future<T> runInTransaction<T>(
    Future<T> Function(Transaction txn) action, {
    bool readOnly = false,
  }) {
    return readOnly ? readTransaction<T>(action) : transaction<T>(action);
  }

  Future<List<Object?>> _applyFallbackBatch(
    void Function(Batch batch) build, {
    required bool readOnly,
    required bool noResult,
  }) async {
    final batch = this.batch()
      ..execute(readOnly ? 'BEGIN DEFERRED' : 'BEGIN IMMEDIATE');
    build(batch);
    final statementCount = batch.length - 1;
    batch.execute('COMMIT');

    final List<Object?> results;
    try {
      results = await batch.apply(noResult: noResult);
    } catch (_) {
      await _rollbackInterruptedFallbackBatch();
      rethrow;
    }
    if (noResult) return const [];
    return results.sublist(1, statementCount + 1);
  }

  Future<void> _rollbackInterruptedFallbackBatch() async {
    try {
      await execute('ROLLBACK');
    } on DatabaseException catch (error) {
      if (error.toString().contains('no transaction is active')) return;
      AppLogger.w(
        'Rollback after failed batch failed: ${databaseErrorSummary(error)}',
        'Database',
      );
    }
  }
}
