import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/constants/nai_model_source_fingerprints.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_fts_index.dart';
import 'package:nai_launcher/core/database/datasources/gallery_model_source_backfill.dart';
import 'package:nai_launcher/core/database/datasources/gallery_tables.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../helpers/gallery_database_sandbox.dart';

const _fullWithReference = 'NovelAI Diffusion V5 81E2A1BD';
const _curatedWithReference = 'NovelAI Diffusion V5 AD5A716B';
const _curated = 'NovelAI Diffusion V5 DB276663';
const _unknownV5 = 'NovelAI Diffusion V5 00000000';
const _fullModel = ImageModels.animeDiffusionV5Full;
const _curatedModel = ImageModels.animeDiffusionV5Curated;

/// 官网图片的 Comment：角色提示词只在 v4_prompt 里，也不记录模型。
String _naiComment(String prompt, {List<String> characters = const []}) {
  List<Map<String, Object>> captions(String Function(String) text) => [
    for (final character in characters)
      {
        'char_caption': text(character),
        'centers': [
          {'x': 0.5, 'y': 0.5},
        ],
      },
  ];
  return jsonEncode({
    'prompt': prompt,
    'uc': 'lowres',
    'steps': 28,
    'sampler': 'k_euler_ancestral',
    'v4_prompt': {
      'caption': {
        'base_caption': prompt,
        'char_captions': captions((character) => character),
      },
    },
    'v4_negative_prompt': {
      'caption': {
        'base_caption': 'lowres',
        'char_captions': captions((character) => 'bad hands $character'),
      },
    },
  });
}

/// 当前版本解析 PNG 文本块得到、交给入库的元数据。
NaiImageMetadata _parsed(String source, String comment) =>
    NaiImageMetadata.fromNaiComment({
      'Comment': comment,
      'Software': 'NovelAI',
      'Source': source,
    }, rawJson: comment);

class _PoolGateway implements GalleryDatabaseGateway {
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

/// 记下经过它的每一次数据库操作名。
class _RecordingGateway extends _PoolGateway {
  final operations = <String>[];

  @override
  Future<T> execute<T>(
    String operationName,
    Future<T> Function(Database db) operation, {
    Duration? timeout,
    int? maxRetries,
  }) {
    operations.add(operationName);
    return super.execute(operationName, operation);
  }
}

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_model_backfill_');

  Future<T> withConnection<T>(Future<T> Function(Database db) action) =>
      _PoolGateway().execute('test', action);

  Future<int> addImage(
    String name,
    NaiImageMetadata metadata, {
    DateTime? modifiedAt,
  }) async {
    final imageId = await sandbox.dataSource.upsertImage(
      filePath: 'G:/gallery/$name.png',
      fileName: '$name.png',
      fileSize: 1,
      createdAt: DateTime(2026),
      modifiedAt: modifiedAt ?? DateTime(2026),
    );
    await sandbox.dataSource.upsertMetadata(imageId, metadata);
    return imageId;
  }

  /// 指纹表补全之前的版本把 V5 Full 精准参考图认成家族默认 Curated 后入库。
  Future<int> addMisreadImage(
    String name,
    String prompt, {
    List<String> characters = const [],
    DateTime? modifiedAt,
  }) => addImage(
    name,
    _parsed(
      _fullWithReference,
      _naiComment(prompt, characters: characters),
    ).copyWith(model: _curatedModel),
    modifiedAt: modifiedAt,
  );

  /// 回到升级前的数据库：还没有回填状态表。
  Future<void> forgetBackfill() => withConnection(
    (db) => db.execute(
      'DROP TABLE IF EXISTS ${GalleryTables.modelSourceBackfill}',
    ),
  );

  Future<void> relaunch() async {
    await sandbox.dataSource.dispose();
    await sandbox.dataSource.initialize();
    await sandbox.dataSource.whenFtsIndexSettled();
    await sandbox.dataSource.whenModelBackfillSettled();
  }

  Future<Map<int, Map<String, Object?>>> metadataRows() =>
      withConnection((db) async {
        final rows = await db.rawQuery(
          'SELECT * FROM ${GalleryTables.metadata} ORDER BY image_id',
        );
        return {
          for (final row in rows)
            (row['image_id']! as num).toInt(): Map<String, Object?>.of(row),
        };
      });

  Future<Map<int, String>> indexedTexts() => withConnection((db) async {
    final rows = await db.rawQuery(
      'SELECT rowid, prompt_text FROM ${GalleryTables.ftsIndex}',
    );
    return {
      for (final row in rows)
        (row['rowid']! as num).toInt(): row['prompt_text']! as String,
    };
  });

  Future<({String digest, int? nextImageId})> backfillState() =>
      withConnection((db) async {
        final row = (await db.rawQuery(
          'SELECT fingerprint_digest, next_image_id '
          'FROM ${GalleryTables.modelSourceBackfill} WHERE id = 0',
        )).single;
        return (
          digest: row['fingerprint_digest']! as String,
          nextImageId: (row['next_image_id'] as num?)?.toInt(),
        );
      });

  Future<void> setBackfillCursor(int nextImageId) => withConnection(
    (db) => db.rawUpdate(
      'UPDATE ${GalleryTables.modelSourceBackfill} SET next_image_id = ?',
      [nextImageId],
    ),
  );

  /// 之后对元数据表与回填状态表的每一次写入都记一行“表名 操作”。
  Future<void> recordWrites() => withConnection((db) async {
    await db.execute('CREATE TABLE test_write_log (target TEXT NOT NULL)');
    for (final table in [
      GalleryTables.metadata,
      GalleryTables.modelSourceBackfill,
    ]) {
      for (final event in ['INSERT', 'UPDATE', 'DELETE']) {
        await db.execute('''
          CREATE TRIGGER test_log_${table}_$event AFTER $event ON $table
          BEGIN
            INSERT INTO test_write_log (target) VALUES ('$table $event');
          END
        ''');
      }
    }
  });

  Future<List<String>> loggedWrites() => withConnection((db) async {
    final rows = await db.rawQuery(
      'SELECT target FROM test_write_log ORDER BY rowid',
    );
    return [for (final row in rows) row['target']! as String];
  });

  /// 在写入日志里插一条分隔，用来按提交切分日志。
  Future<void> logMarker(String marker) => withConnection(
    (db) => db.rawInsert('INSERT INTO test_write_log (target) VALUES (?)', [
      marker,
    ]),
  );

  const metadataUpdate = '${GalleryTables.metadata} UPDATE';
  const stateUpdate = '${GalleryTables.modelSourceBackfill} UPDATE';

  /// 直接驱动回填：批间不停顿，批大小等参数可调，查询缓存的失效次数记在 [context] 上。
  ({GalleryModelSourceBackfill backfill, GalleryStoreContext context})
  directBackfill({
    int batchSize = 500,
    int maxCorrectionsPerBatch = 50,
    int cursorFlushBatches = 20,
    Future<void> Function()? onRowsCorrected,
    GalleryDatabaseGateway? gateway,
  }) {
    gateway ??= _PoolGateway();
    final context = GalleryStoreContext();
    return (
      backfill: GalleryModelSourceBackfill(
        gateway: gateway,
        context: context,
        ftsIndex: GalleryFtsIndex(gateway: gateway, context: context),
        onRowsCorrected: onRowsCorrected,
        batchSize: batchSize,
        batchPause: Duration.zero,
        maxCorrectionsPerBatch: maxCorrectionsPerBatch,
        cursorFlushBatches: cursorFlushBatches,
      ),
      context: context,
    );
  }

  Future<void> runToEnd(GalleryModelSourceBackfill backfill) async {
    await backfill.prepare();
    await backfill.resumePending();
  }

  Map<String, Object?> withoutCorrectedColumns(Map<String, Object?> row) =>
      Map.of(row)
        ..remove('model')
        ..remove('full_prompt_text');

  test('新库初始化时直接记为已按当前指纹表回填', () async {
    expect(await backfillState(), (
      digest: GalleryModelSourceBackfill.fingerprintDigest,
      nextImageId: null,
    ));
  });

  test('修复前入库的 V5 Full 精准参考图改回 Full，查询与统计随之一致，其余记录不动', () async {
    final comment = _naiComment('aurora lake', characters: ['silver hair']);
    final misread = await addMisreadImage(
      'misread',
      'aurora lake',
      characters: ['silver hair'],
      modifiedAt: DateTime.now(),
    );
    final curatedReference = await addImage(
      'curated_reference',
      _parsed(_curatedWithReference, _naiComment('forest path')),
    );
    final curated = await addImage(
      'curated',
      _parsed(_curated, _naiComment('city night')),
    );
    final thirdParty = await addImage(
      'third_party',
      const NaiImageMetadata(
        prompt: 'webui cat',
        model: 'ponyDiffusionV6XL',
        software: 'Stable Diffusion WebUI',
      ),
    );
    final unknownHash = await addImage(
      'unknown_hash',
      _parsed(_unknownV5, _naiComment('desert dunes')),
    );
    final deleted = await addMisreadImage('deleted', 'snow peak');
    await sandbox.dataSource.batchMarkAsDeleted(['G:/gallery/deleted.png']);

    final expectedText = SqliteGalleryMetadataRepository.fullPromptTextOf(
      _parsed(_fullWithReference, comment),
    );
    final before = await metadataRows();
    final indexedBefore = await indexedTexts();
    expect(before[misread]!['model'], _curatedModel);
    // 坏行与重新入库的结果只差模型这一个词，角色提示词也在里面
    expect(expectedText, contains('silver hair'));
    expect(
      before[misread]!['full_prompt_text'],
      expectedText.replaceFirst(_fullModel, _curatedModel),
    );
    expect(indexedBefore[misread], before[misread]!['full_prompt_text']);
    await forgetBackfill();

    await relaunch();

    final after = await metadataRows();
    final indexedAfter = await indexedTexts();
    for (final imageId in [misread, deleted]) {
      expect(after[imageId]!['model'], _fullModel);
      expect(indexedAfter[imageId], after[imageId]!['full_prompt_text']);
      expect(
        withoutCorrectedColumns(after[imageId]!),
        withoutCorrectedColumns(before[imageId]!),
      );
    }
    expect(after[misread]!['full_prompt_text'], expectedText);
    for (final imageId in [curatedReference, curated, thirdParty, unknownHash]) {
      expect(after[imageId], before[imageId], reason: '$imageId');
      expect(indexedAfter[imageId], indexedBefore[imageId], reason: '$imageId');
    }
    expect(await backfillState(), (
      digest: GalleryModelSourceBackfill.fingerprintDigest,
      nextImageId: null,
    ));

    final dataSource = sandbox.dataSource;
    final curatedImages = [curatedReference, curated, unknownHash];
    expect(await dataSource.advancedSearch(model: _fullModel), [misread]);
    expect(
      await dataSource.advancedSearch(model: _curatedModel),
      unorderedEquals(curatedImages),
    );
    // 全文索引层不过滤软删除，由上层筛选
    expect(
      await dataSource.searchFullText(_fullModel),
      unorderedEquals([misread, deleted]),
    );
    expect(
      await dataSource.searchFullText(_curatedModel),
      unorderedEquals(curatedImages),
    );
    expect(await dataSource.searchByMetadataText(_fullModel), [misread]);
    expect(
      await dataSource.searchByMetadataText(_curatedModel),
      unorderedEquals(curatedImages),
    );
    expect(
      await dataSource.searchByDelimitedTextSegments(['aurora lake', _fullModel]),
      [misread],
    );
    expect(
      await dataSource.searchByDelimitedTextSegments([
        'aurora lake',
        _curatedModel,
      ]),
      isEmpty,
    );

    final dashboard = await dataSource.getDashboardStatistics();
    expect(dashboard.modelCounts, {
      _fullModel: 1,
      _curatedModel: 3,
      'ponyDiffusionV6XL': 1,
    });
    expect(dashboard.recentImages.single.model, _fullModel);
  });

  test('改写过记录时通知上层缓存一次，没有要改的记录时不通知', () async {
    var notifications = 0;
    sandbox.dataSource.onIndexedModelsCorrected = () async => notifications++;
    addTearDown(() => sandbox.dataSource.onIndexedModelsCorrected = null);
    await addMisreadImage('misread', 'aurora lake');
    await addImage('curated', _parsed(_curated, _naiComment('city night')));
    await forgetBackfill();
    final revision = sandbox.dataSource.dataRevision;

    await relaunch();

    expect(notifications, 1);
    expect(sandbox.dataSource.dataRevision, greaterThan(revision));

    await forgetBackfill();
    await relaunch();

    expect(notifications, 1);
  });

  test('按当前指纹表回填过后再启动，既不扫描也不写入', () async {
    await addMisreadImage('first', 'aurora lake');
    await forgetBackfill();
    await relaunch();
    // 探针：回填之后才出现的坏行，只有重新扫描才会被改写
    final probe = await addMisreadImage('probe', 'snow peak');
    final before = await metadataRows();
    final indexedBefore = await indexedTexts();
    await recordWrites();

    await relaunch();

    expect(await loggedWrites(), isEmpty);
    expect(await metadataRows(), before);
    expect(await indexedTexts(), indexedBefore);
    expect(before[probe]!['model'], _curatedModel);
  });

  test('指纹表变化后从头再查一遍，结果不变且不改写已正确的记录', () async {
    await addMisreadImage('misread', 'aurora lake', characters: ['silver hair']);
    await addImage('curated', _parsed(_curated, _naiComment('city night')));
    await forgetBackfill();
    await relaunch();
    final settled = await metadataRows();
    final indexedSettled = await indexedTexts();
    await withConnection(
      (db) => db.rawUpdate(
        'UPDATE ${GalleryTables.modelSourceBackfill} '
        "SET fingerprint_digest = 'older fingerprint table'",
      ),
    );
    await recordWrites();

    await relaunch();

    expect(await metadataRows(), settled);
    expect(await indexedTexts(), indexedSettled);
    final writes = await loggedWrites();
    expect(writes, isNotEmpty);
    expect(
      writes.where((write) => write.startsWith('${GalleryTables.metadata} ')),
      isEmpty,
    );
    expect(await backfillState(), (
      digest: GalleryModelSourceBackfill.fingerprintDigest,
      nextImageId: null,
    ));
  });

  test('中断后从游标续跑，游标之前的记录不再检查', () async {
    final ids = [
      for (final name in ['one', 'two', 'three', 'four'])
        await addMisreadImage(name, '$name prompt'),
    ];
    await setBackfillCursor(ids[1]);

    await relaunch();

    final rows = await metadataRows();
    expect([for (final id in ids) rows[id]!['model']], [
      _curatedModel,
      _curatedModel,
      _fullModel,
      _fullModel,
    ]);
    expect((await backfillState()).nextImageId, isNull);
  });

  test('分批回填：每批独立提交并推进游标，批间停顿可以为零', () async {
    final ids = [
      for (var index = 0; index < 5; index++)
        await addMisreadImage('batch$index', 'prompt $index'),
    ];
    await setBackfillCursor(0);
    var notifications = 0;
    final (:backfill, :context) = directBackfill(
      batchSize: 2,
      onRowsCorrected: () async => notifications++,
    );

    await runToEnd(backfill);

    final rows = await metadataRows();
    final indexed = await indexedTexts();
    for (final id in ids) {
      expect(rows[id]!['model'], _fullModel);
      expect(indexed[id], rows[id]!['full_prompt_text']);
    }
    // 2 + 2 + 1 行分三批改写，每批让查询缓存失效一次，结束后通知一次
    expect(context.dataRevision, 3);
    expect(notifications, 1);
    expect((await backfillState()).nextImageId, isNull);
  });

  test('Source 不在官网指纹表里的行一律不动，包括文字兜底能认出的', () async {
    const foreignSources = {
      'RealVisXL v3': 'realvisxlV30',
      'Indigo Furry Mix': null,
      'Stable Diffusion XL custom merge': 'customMerge',
      // 启动器旧版本写的文字名，文字兜底会认成 V5 Full
      'NovelAI Diffusion V5 Full': _curatedModel,
      // EXIF 的相机型号与软件名
      'Canon EOS R5': null,
      'Adobe Photoshop 25.0 (Windows)': 'photoshop',
    };
    for (final (index, MapEntry(key: source, value: model))
        in foreignSources.entries.indexed) {
      await addImage(
        'foreign$index',
        NaiImageMetadata(prompt: 'scene $index', model: model, source: source),
      );
    }
    final before = await metadataRows();
    final indexedBefore = await indexedTexts();
    // 指纹表变过：下次启动要从头检查全部行
    await withConnection(
      (db) => db.rawUpdate(
        'UPDATE ${GalleryTables.modelSourceBackfill} '
        "SET fingerprint_digest = 'older fingerprint table'",
      ),
    );
    await recordWrites();

    await relaunch();

    expect(
      (await loggedWrites()).where((write) => write == metadataUpdate),
      isEmpty,
    );
    expect((await backfillState()).nextImageId, isNull);
    expect(await metadataRows(), before);
    expect(await indexedTexts(), indexedBefore);
  });

  test('没有可改写的行时，状态表只在检查到底时写一次', () async {
    for (var index = 0; index < 5; index++) {
      await addImage(
        'clean$index',
        _parsed(_curated, _naiComment('clean $index')),
      );
    }
    await setBackfillCursor(0);
    await recordWrites();
    final (:backfill, context: _) = directBackfill(batchSize: 2);

    await runToEnd(backfill);

    expect(await loggedWrites(), [stateUpdate]);
    expect((await backfillState()).nextImageId, isNull);
  });

  test('连续多批没有改写时按间隔把游标落盘一次', () async {
    for (var index = 0; index < 5; index++) {
      await addImage(
        'clean$index',
        _parsed(_curated, _naiComment('clean $index')),
      );
    }
    await setBackfillCursor(0);
    await recordWrites();
    final (:backfill, context: _) = directBackfill(
      batchSize: 1,
      cursorFlushBatches: 2,
    );

    await runToEnd(backfill);

    // 第 2、4 批之后各落盘一次，检查到底再写一次完成标记
    expect(await loggedWrites(), [stateUpdate, stateUpdate, stateUpdate]);
    expect((await backfillState()).nextImageId, isNull);
  });

  test('一批待改写的行超过上限时分批改完，每次提交不超过上限', () async {
    final misread = <int>[];
    for (var index = 0; index < 12; index++) {
      if (index % 3 == 2) {
        await addImage(
          'clean$index',
          _parsed(_curated, _naiComment('clean $index')),
        );
      } else {
        misread.add(await addMisreadImage('misread$index', 'prompt $index'));
      }
    }
    await setBackfillCursor(0);
    await recordWrites();
    final (:backfill, :context) = directBackfill(
      batchSize: 10,
      maxCorrectionsPerBatch: 3,
    );
    backfill.beforeCommitForTesting = () => logMarker('commit');

    await runToEnd(backfill);

    final commits = <List<String>>[];
    for (final write in await loggedWrites()) {
      if (write == 'commit') {
        commits.add([]);
      } else if (commits.isNotEmpty) {
        commits.last.add(write);
      }
    }
    final updatesPerCommit = [
      for (final commit in commits)
        commit.where((write) => write == metadataUpdate).length,
    ];
    expect(updatesPerCommit, [3, 3, 2]);
    expect(context.dataRevision, 3);
    final rows = await metadataRows();
    final indexed = await indexedTexts();
    for (final id in misread) {
      expect(rows[id]!['model'], _fullModel, reason: '$id');
      expect(indexed[id], rows[id]!['full_prompt_text'], reason: '$id');
    }
  });

  test('开始时状态表已记为完成，就不再待回填，再次调用不碰数据库', () async {
    await addMisreadImage('misread', 'aurora lake');
    await setBackfillCursor(0);
    final gateway = _RecordingGateway();
    final (:backfill, context: _) = directBackfill(gateway: gateway);
    await backfill.prepare();
    // 判定之后、开跑之前，回填已由别处跑完
    await withConnection(
      (db) => db.rawUpdate(
        'UPDATE ${GalleryTables.modelSourceBackfill} SET next_image_id = NULL',
      ),
    );
    gateway.operations.clear();

    await backfill.resumePending();
    await backfill.resumePending();

    expect(gateway.operations, ['readModelSourceBackfillCursor']);
    expect(
      (await metadataRows()).values.single['model'],
      _curatedModel,
      reason: '状态表说已完成时不检查任何行',
    );
  });

  test('stop() 停在当前批次之后，再次 prepare() 与 resumePending() 能续完', () async {
    final ids = [
      for (var index = 0; index < 6; index++)
        await addMisreadImage('resume$index', 'prompt $index'),
    ];
    await setBackfillCursor(0);
    final (:backfill, context: _) = directBackfill(batchSize: 2);
    backfill.beforeCommitForTesting = () async => unawaited(backfill.stop());

    await runToEnd(backfill);

    var rows = await metadataRows();
    expect([for (final id in ids) rows[id]!['model']], [
      _fullModel,
      _fullModel,
      for (var index = 2; index < 6; index++) _curatedModel,
    ]);
    expect((await backfillState()).nextImageId, ids[1]);

    backfill.beforeCommitForTesting = null;
    await runToEnd(backfill);

    rows = await metadataRows();
    expect([for (final id in ids) rows[id]!['model']], everyElement(_fullModel));
    expect((await backfillState()).nextImageId, isNull);
  });

  test('写事务失败时整批回滚，数据与索引不留半截，下次能重做', () async {
    final ids = [
      for (var index = 0; index < 3; index++)
        await addMisreadImage('atomic$index', 'prompt $index'),
    ];
    await setBackfillCursor(0);
    final before = await metadataRows();
    final indexedBefore = await indexedTexts();
    // 只拒绝第二行：第一行的改写已在事务里执行，必须随之回滚
    await withConnection(
      (db) => db.execute('''
        CREATE TRIGGER test_reject_second_update
        BEFORE UPDATE ON ${GalleryTables.metadata}
        WHEN OLD.image_id = ${ids[1]}
        BEGIN
          SELECT RAISE(ABORT, 'rejected');
        END
      '''),
    );
    var notifications = 0;
    final (:backfill, context: _) = directBackfill(
      onRowsCorrected: () async => notifications++,
    );

    await runToEnd(backfill);

    expect(await metadataRows(), before);
    expect(await indexedTexts(), indexedBefore);
    expect((await backfillState()).nextImageId, 0);
    expect(notifications, 0);

    await withConnection(
      (db) => db.execute('DROP TRIGGER test_reject_second_update'),
    );
    await runToEnd(backfill);

    final rows = await metadataRows();
    final indexed = await indexedTexts();
    for (final id in ids) {
      expect(rows[id]!['model'], _fullModel);
      expect(indexed[id], rows[id]!['full_prompt_text']);
    }
    expect(notifications, 1);
  });

  test('读出到提交之间被重新入库的行不被旧文本覆盖，索引是最新文本', () async {
    final imageId = await addMisreadImage('reingested', 'old words');
    await setBackfillCursor(0);
    final fresh = _parsed(_fullWithReference, _naiComment('new words'));
    var notifications = 0;
    final (:backfill, context: _) = directBackfill(
      onRowsCorrected: () async => notifications++,
    );
    backfill.beforeCommitForTesting = () =>
        sandbox.dataSource.upsertMetadata(imageId, fresh);

    await runToEnd(backfill);

    final expectedText = SqliteGalleryMetadataRepository.fullPromptTextOf(
      fresh,
    );
    final row = (await metadataRows())[imageId]!;
    expect(row['model'], _fullModel);
    expect(row['prompt'], fresh.prompt);
    expect(row['full_prompt_text'], expectedText);
    expect((await indexedTexts())[imageId], expectedText);
    expect(notifications, 0, reason: '改写条件不成立，这一行没有被回填改写');
  });

  test('两次查询之间被删除的行不写回，也不留下索引幽灵行', () async {
    final deleted = await addMisreadImage('deleted', 'gone');
    final kept = await addMisreadImage('kept', 'stays');
    await setBackfillCursor(0);
    final (:backfill, context: _) = directBackfill();
    backfill.afterScanForTesting = () => withConnection((db) async {
      await db.rawDelete(
        'DELETE FROM ${GalleryTables.metadata} WHERE image_id = ?',
        [deleted],
      );
      await db.rawDelete(
        'DELETE FROM ${GalleryTables.ftsIndex} WHERE rowid = ?',
        [deleted],
      );
    });

    await runToEnd(backfill);

    final rows = await metadataRows();
    final indexed = await indexedTexts();
    expect(rows.containsKey(deleted), isFalse);
    expect(indexed.containsKey(deleted), isFalse);
    expect(rows[kept]!['model'], _fullModel);
    expect(indexed[kept], rows[kept]!['full_prompt_text']);
    expect((await backfillState()).nextImageId, isNull);
  });

  test('库里 model 为 NULL 的行同样按 Source 改正', () async {
    final comment = _naiComment('no model', characters: ['red scarf']);
    final imageId = await addImage(
      'null_model',
      _parsed(_fullWithReference, comment).copyWith(model: null),
    );
    expect((await metadataRows())[imageId]!['model'], isNull);
    await setBackfillCursor(0);
    final (:backfill, context: _) = directBackfill();

    await runToEnd(backfill);

    final row = (await metadataRows())[imageId]!;
    expect(row['model'], _fullModel);
    expect(
      row['full_prompt_text'],
      SqliteGalleryMetadataRepository.fullPromptTextOf(
        _parsed(_fullWithReference, comment),
      ),
    );
  });

  test('raw_json 缺失、为空、损坏或是外层信封时都照样改正，文本与入库同一函数一致', () async {
    const plain = NaiImageMetadata(
      prompt: 'plain prompt',
      negativePrompt: 'lowres',
      sampler: 'k_euler',
      model: _fullModel,
      software: 'NovelAI',
      source: _fullWithReference,
    );
    final comment = _naiComment('wrapped', characters: ['blue coat']);
    final envelope = jsonEncode({
      'Software': 'NovelAI',
      'Source': _fullWithReference,
      'Comment': comment,
    });
    final cases = {
      'raw_null': (stored: plain, expected: plain),
      'raw_empty': (stored: plain.copyWith(rawJson: ''), expected: plain),
      'raw_corrupt': (
        stored: plain.copyWith(rawJson: '{"v4_prompt": '),
        expected: plain,
      ),
      'raw_envelope': (
        stored: _parsed(_fullWithReference, comment).copyWith(rawJson: envelope),
        expected: _parsed(_fullWithReference, comment),
      ),
    };
    final ids = <String, int>{};
    for (final MapEntry(key: name, value: metadata) in cases.entries) {
      ids[name] = await addImage(
        name,
        metadata.stored.copyWith(model: _curatedModel),
      );
    }
    await setBackfillCursor(0);
    final (:backfill, context: _) = directBackfill();

    await runToEnd(backfill);

    final rows = await metadataRows();
    final indexed = await indexedTexts();
    for (final MapEntry(key: name, value: metadata) in cases.entries) {
      final row = rows[ids[name]]!;
      expect(row['model'], _fullModel, reason: name);
      expect(
        row['full_prompt_text'],
        SqliteGalleryMetadataRepository.fullPromptTextOf(metadata.expected),
        reason: name,
      );
      expect(indexed[ids[name]], row['full_prompt_text'], reason: name);
    }
    expect(rows[ids['raw_envelope']]!['full_prompt_text'], contains('blue coat'));
  });

  group('GalleryModelSourceBackfill.digestOf', () {
    const table = {
      'NovelAI Diffusion V5 81E2A1BD': _fullModel,
      'NovelAI Diffusion V5 AD5A716B': _curatedModel,
    };

    test('与条目顺序无关，增删条目或改映射都会变', () {
      final digest = GalleryModelSourceBackfill.digestOf(table);

      expect(
        GalleryModelSourceBackfill.digestOf({
          'NovelAI Diffusion V5 AD5A716B': _curatedModel,
          'NovelAI Diffusion V5 81E2A1BD': _fullModel,
        }),
        digest,
      );
      expect(
        GalleryModelSourceBackfill.digestOf({
          ...table,
          'NovelAI Diffusion V5 0ADF9AB7': _fullModel,
        }),
        isNot(digest),
      );
      expect(
        GalleryModelSourceBackfill.digestOf({
          'NovelAI Diffusion V5 81E2A1BD': _fullModel,
        }),
        isNot(digest),
      );
      expect(
        GalleryModelSourceBackfill.digestOf({
          ...table,
          'NovelAI Diffusion V5 AD5A716B': _fullModel,
        }),
        isNot(digest),
      );
    });

    test('当前摘要按启动器的指纹表计算', () {
      expect(
        GalleryModelSourceBackfill.fingerprintDigest,
        GalleryModelSourceBackfill.digestOf(
          NaiModelSourceFingerprints.knownSources,
        ),
      );
    });
  });

  group('GalleryMetadataRecord.fromMap', () {
    GalleryMetadataRecord record({String? source, String? model}) =>
        GalleryMetadataRecord.fromMap({
          'image_id': 1,
          'prompt': '1girl',
          'model': model,
          'source': source,
        });

    test('Source 能确定模型时纠正库里存的旧模型', () {
      expect(
        record(source: _fullWithReference, model: _curatedModel).model,
        _fullModel,
      );
      expect(
        record(source: _curatedWithReference, model: _curatedModel).model,
        _curatedModel,
      );
    });

    test('Source 认不出或为空时保留库里存的模型', () {
      expect(
        record(source: _unknownV5, model: _curatedModel).model,
        _curatedModel,
      );
      // 只有文字兜底能认出的 Source 不算：旧文字名、含 v3 或 furry 的第三方名称
      expect(
        record(source: 'NovelAI Diffusion V5 Full', model: _curatedModel).model,
        _curatedModel,
      );
      expect(
        record(source: 'RealVisXL v3', model: 'realvisxlV30').model,
        'realvisxlV30',
      );
      expect(record(source: 'Indigo Furry Mix').model, isNull);
      expect(
        record(model: 'ponyDiffusionV6XL').model,
        'ponyDiffusionV6XL',
      );
      expect(record().model, isNull);
    });
  });
}
