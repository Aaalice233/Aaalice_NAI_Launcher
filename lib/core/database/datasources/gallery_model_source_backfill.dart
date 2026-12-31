import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../data/models/gallery/nai_image_metadata.dart';
import '../../constants/nai_model_source_fingerprints.dart';
import '../../utils/app_logger.dart';
import '../database_error_summary.dart';
import '../single_message_transaction.dart';
import 'gallery_database_gateway.dart';
import 'gallery_fts_index.dart';
import 'gallery_metadata_repository.dart';
import 'gallery_store_context.dart';
import 'gallery_tables.dart';

/// 按已存的 Source 重算入库时写下的模型。
///
/// 指纹表补全后，之前入库的记录里 model、full_prompt_text 与全文索引仍是当时
/// 认错的值，而扫描器对未变化的文件永久跳过。这里只认官网指纹表精确命中的
/// Source，其余行一律不动：EXIF 的相机或软件名也会落进 source 列，文字兜底规则
/// 会把它们认成 NAI 模型，而回填是不可逆的改写。
///
/// 每份指纹表只完整走一遍，状态表记下指纹表摘要与游标，中断后从游标续跑。
/// 所有写入都是单消息事务：池内连接共用一个 sqflite isolate，跨消息持写锁会让
/// 其他连接干等满 busy_timeout。降级到旧版本期间入库的坏行，升级回同一份指纹表
/// 时不会再被检查，要等指纹表下次变化。
class GalleryModelSourceBackfill {
  GalleryModelSourceBackfill({
    required this.gateway,
    required this.context,
    required this.ftsIndex,
    this.onRowsCorrected,
    this.batchSize = _defaultBatchSize,
    this.batchPause = _defaultBatchPause,
    this.maxCorrectionsPerBatch = _defaultMaxCorrectionsPerBatch,
    this.cursorFlushBatches = _defaultCursorFlushBatches,
  });

  final GalleryDatabaseGateway gateway;
  final GalleryStoreContext context;
  final GalleryFtsIndex ftsIndex;

  /// 一轮回填改写过记录时在结束后调用一次，让依赖已入库模型的上层缓存失效。
  final Future<void> Function()? onRowsCorrected;

  /// 每批读出检查的行数。
  final int batchSize;

  /// 批与批之间让出 sqflite isolate 的时长。
  final Duration batchPause;

  /// 一批最多改写的行数：每份 raw_json 都要在主 isolate 解码，也决定单个写事务的大小。
  final int maxCorrectionsPerBatch;

  /// 连续这么多批没有改写时才把游标落盘一次，其余时候游标只在内存里推进。
  final int cursorFlushBatches;

  /// 测试用：本批扫描完、读取待改写行的 raw_json 之前调用。
  @visibleForTesting
  Future<void> Function()? afterScanForTesting;

  /// 测试用：本批改写提交之前调用。
  @visibleForTesting
  Future<void> Function()? beforeCommitForTesting;

  // 与全文索引回填相同：每批只读三个短列，期间其他数据库操作在 isolate 里排队
  static const _defaultBatchSize = 500;
  static const _defaultBatchPause = Duration(milliseconds: 50);
  static const _defaultMaxCorrectionsPerBatch = 50;
  // 无改写时约每一万行落盘一次游标；中途被杀只多读一段，改写条件保证重做幂等
  static const _defaultCursorFlushBatches = 20;

  // 回填自身的判定逻辑改变时加一，让已回填过的库再走一遍
  static const _ruleRevision = 1;

  /// 当前指纹表的摘要；状态表里的摘要与它不同就要从头回填。
  static final String fingerprintDigest = digestOf(
    NaiModelSourceFingerprints.knownSources,
  );

  bool _pending = false;
  bool _stopRequested = false;
  Future<void>? _run;

  /// [sources] 这份指纹表连同回填判定规则版本的摘要，与条目顺序无关。
  @visibleForTesting
  static String digestOf(Map<String, String> sources) {
    final entries = sources.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    final text = StringBuffer('rule:$_ruleRevision\n');
    for (final MapEntry(key: source, value: model) in entries) {
      text.writeln('$source=$model');
    }
    return sha256.convert(utf8.encode(text.toString())).toString();
  }

  /// 读状态表判断是否要回填；从未回填或指纹表变过时游标归零，空库直接记为完成。
  ///
  /// 失败只记日志，本次不回填，下次启动再判断。
  Future<void> prepare() async {
    try {
      _pending = await gateway.execute(
        'prepareModelSourceBackfill',
        _prepare,
        timeout: const Duration(seconds: 10),
        maxRetries: 1,
      );
    } catch (e) {
      _pending = false;
      AppLogger.w(
        'Indexed model backfill check skipped, retries on next launch: '
            '${databaseErrorSummary(e)}',
        'GalleryDS',
      );
    }
  }

  Future<bool> _prepare(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${GalleryTables.modelSourceBackfill} (
        id INTEGER PRIMARY KEY CHECK (id = 0),
        fingerprint_digest TEXT NOT NULL,
        next_image_id INTEGER
      )
    ''');
    final rows = await db.rawQuery(
      'SELECT fingerprint_digest, next_image_id '
      'FROM ${GalleryTables.modelSourceBackfill} WHERE id = 0',
    );
    if (rows.isNotEmpty &&
        rows.first['fingerprint_digest'] == fingerprintDigest) {
      return rows.first['next_image_id'] != null;
    }

    final hasMetadata = (await db.rawQuery(
      'SELECT 1 FROM ${GalleryTables.metadata} LIMIT 1',
    )).isNotEmpty;
    await db.rawInsert(
      'INSERT OR REPLACE INTO ${GalleryTables.modelSourceBackfill} '
      '(id, fingerprint_digest, next_image_id) VALUES (0, ?, ?)',
      [fingerprintDigest, hasMetadata ? 0 : null],
    );
    return hasMetadata;
  }

  /// 有待回填时在后台分批执行；回填期间查询只是暂时还看得到旧值。
  Future<void> resumePending() {
    if (!_pending) return Future<void>.value();
    return _run ??= _runBackfill().whenComplete(() => _run = null);
  }

  /// 当前回填结束（完成、中断或失败）后完成；没有回填时立即完成。
  Future<void> whenSettled() => _run ?? Future<void>.value();

  /// 停在当前批次之后，未回填的部分下次启动接着做。
  Future<void> stop() async {
    _stopRequested = true;
    await _run;
  }

  Future<void> _runBackfill() async {
    _stopRequested = false;
    final stopwatch = Stopwatch()..start();
    var scannedRows = 0;
    var correctedRows = 0;
    try {
      final start = await gateway.execute(
        'readModelSourceBackfillCursor',
        _readCursor,
        timeout: const Duration(seconds: 10),
      );
      // 状态表已记为完成（例如别处刚跑完），这次什么都不用查
      if (start == null) {
        _pending = false;
        return;
      }
      var cursor = start;
      var batchesSinceFlush = 0;
      while (!_stopRequested) {
        final from = cursor;
        final flushCursor = batchesSinceFlush + 1 >= cursorFlushBatches;
        final batch = await gateway.execute(
          'backfillIndexedModels',
          (db) => _backfillNextBatch(db, from, flushCursor: flushCursor),
          timeout: const Duration(seconds: 30),
        );
        if (batch == null) {
          _pending = false;
          AppLogger.i(
            'Indexed models rechecked against Source: $correctedRows of '
                '$scannedRows rows corrected in '
                '${stopwatch.elapsedMilliseconds}ms',
            'GalleryDS',
          );
          return;
        }
        cursor = batch.nextCursor;
        batchesSinceFlush = batch.cursorPersisted ? 0 : batchesSinceFlush + 1;
        scannedRows += batch.scannedRows;
        if (batch.correctedRows > 0) {
          correctedRows += batch.correctedRows;
          context.markDataChanged();
        }
        await Future<void>.delayed(batchPause);
      }
    } catch (e) {
      AppLogger.w(
        'Indexed model backfill paused after $scannedRows rows, resumes on '
            'next launch: ${databaseErrorSummary(e)}',
        'GalleryDS',
      );
    } finally {
      if (correctedRows > 0) await _notifyRowsCorrected();
    }
  }

  Future<void> _notifyRowsCorrected() async {
    try {
      await onRowsCorrected?.call();
    } catch (e) {
      AppLogger.w(
        'Cache invalidation after indexed model backfill failed: '
            '${databaseErrorSummary(e)}',
        'GalleryDS',
      );
    }
  }

  /// 检查游标之后的下一批，返回新游标与本批检查、改写的行数；检查到底时记为完成并返回 null。
  ///
  /// 有改写时改写、索引覆盖与游标推进在同一个事务里提交，中断后重做这一批结果不变；
  /// 没有改写时不开写事务，只在 [flushCursor] 时单独把游标落盘。
  Future<_BatchResult?> _backfillNextBatch(
    Database db,
    int cursor, {
    required bool flushCursor,
  }) async {
    final rows = await db.rawQuery(
      'SELECT image_id, model, source FROM ${GalleryTables.metadata} '
      'WHERE image_id > ? ORDER BY image_id LIMIT ?',
      [cursor, batchSize],
    );
    if (rows.isEmpty) {
      await db.rawUpdate(
        'UPDATE ${GalleryTables.modelSourceBackfill} '
        'SET next_image_id = NULL WHERE id = 0',
      );
      return null;
    }

    final corrections = <int, _ModelCorrection>{};
    var lastChecked = cursor;
    var scannedRows = 0;
    for (final row in rows) {
      final imageId = (row['image_id'] as num).toInt();
      lastChecked = imageId;
      scannedRows++;
      final source = row['source'] as String?;
      final model = source == null
          ? null
          : NaiModelSourceFingerprints.modelOf(source);
      final storedModel = row['model'] as String?;
      if (model == null || model == storedModel) continue;
      corrections[imageId] = _ModelCorrection(
        source: source!,
        storedModel: storedModel,
        model: model,
      );
      // 余下的行留给下一批，游标只推进到已检查的这一行
      if (corrections.length >= maxCorrectionsPerBatch) break;
    }

    if (corrections.isEmpty) {
      if (flushCursor) {
        await db.rawUpdate(
          'UPDATE ${GalleryTables.modelSourceBackfill} '
          'SET next_image_id = ? WHERE id = 0',
          [lastChecked],
        );
      }
      return _BatchResult(
        nextCursor: lastChecked,
        scannedRows: scannedRows,
        correctedRows: 0,
        cursorPersisted: flushCursor,
      );
    }

    await afterScanForTesting?.call();
    await _loadCorrectedPromptTexts(db, corrections);
    await beforeCommitForTesting?.call();

    final imageIds = [
      for (final MapEntry(key: imageId, value: correction)
          in corrections.entries)
        if (correction.fullPromptText != null) imageId,
    ];
    final results = await db.applyAtomically((batch) {
      for (final imageId in imageIds) {
        final correction = corrections[imageId]!;
        // 读出之后被重新入库的行 model 已经变了，不拿旧列拼出的文本覆盖它
        batch.rawUpdate(
          'UPDATE ${GalleryTables.metadata} '
          'SET model = ?, full_prompt_text = ? '
          'WHERE image_id = ? AND model IS ? AND source = ?',
          [
            correction.model,
            correction.fullPromptText,
            imageId,
            correction.storedModel,
            correction.source,
          ],
        );
      }
      ftsIndex.addRowsFromMetadata(batch, imageIds);
      batch.rawUpdate(
        'UPDATE ${GalleryTables.modelSourceBackfill} '
        'SET next_image_id = ? WHERE id = 0',
        [lastChecked],
      );
    });
    var correctedRows = 0;
    for (final result in results.take(imageIds.length)) {
      correctedRows += (result as num?)?.toInt() ?? 0;
    }
    return _BatchResult(
      nextCursor: lastChecked,
      scannedRows: scannedRows,
      correctedRows: correctedRows,
      cursorPersisted: true,
    );
  }

  /// 按应用读取图库记录的同一方式还原元数据（角色提示词只存在 raw_json 里），
  /// 换上重算的模型后用入库时的同一函数重建 full_prompt_text。
  Future<void> _loadCorrectedPromptTexts(
    Database db,
    Map<int, _ModelCorrection> corrections,
  ) async {
    final placeholders = List.filled(corrections.length, '?').join(',');
    final rows = await db.rawQuery(
      'SELECT image_id, prompt, negative_prompt, sampler, software, source, '
      'version, raw_json FROM ${GalleryTables.metadata} '
      'WHERE image_id IN ($placeholders)',
      corrections.keys.toList(growable: false),
    );
    for (final row in rows) {
      final correction = corrections[(row['image_id'] as num).toInt()]!;
      final metadata = NaiImageMetadata(
        prompt: row['prompt'] as String? ?? '',
        negativePrompt: row['negative_prompt'] as String? ?? '',
        sampler: row['sampler'] as String?,
        model: correction.model,
        software: row['software'] as String?,
        source: row['source'] as String?,
        version: row['version'] as String?,
        rawJson: row['raw_json'] as String?,
      ).upgradeFromRawJsonIfNeeded();
      correction.fullPromptText =
          SqliteGalleryMetadataRepository.fullPromptTextOf(metadata);
    }
  }

  Future<int?> _readCursor(Database db) async {
    final rows = await db.rawQuery(
      'SELECT next_image_id FROM ${GalleryTables.modelSourceBackfill} '
      'WHERE id = 0',
    );
    return rows.isEmpty ? null : (rows.first['next_image_id'] as num?)?.toInt();
  }
}

class _BatchResult {
  const _BatchResult({
    required this.nextCursor,
    required this.scannedRows,
    required this.correctedRows,
    required this.cursorPersisted,
  });

  final int nextCursor;
  final int scannedRows;
  final int correctedRows;
  final bool cursorPersisted;
}

class _ModelCorrection {
  _ModelCorrection({
    required this.source,
    required this.storedModel,
    required this.model,
  });

  final String source;
  final String? storedModel;
  final String model;

  // 元数据行在两次查询之间被删掉时保持 null，这一行跳过
  String? fullPromptText;
}
