import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:synchronized/synchronized.dart';

import '../../utils/app_logger.dart';
import '../../utils/tag_normalizer.dart';
import '../bound_value_list.dart';
import '../like_pattern.dart';
import 'gallery_database_gateway.dart';
import 'gallery_fts_index.dart';
import 'gallery_records.dart';
import 'gallery_store_context.dart';
import 'gallery_tables.dart';

/// 图库文字搜索：全文索引、文件名、元数据文本，以及逗号分段匹配。
///
/// 传入的 `isCancelled` 返回 true 后，尚未开始的查询不再执行，搜索返回空列表。
class GalleryTextSearch {
  GalleryTextSearch({
    required this.gateway,
    required this.context,
    required this.ftsIndex,
  });

  final GalleryDatabaseGateway gateway;
  final GalleryStoreContext context;
  final GalleryFtsIndex ftsIndex;

  // 冷缓存下读完大图库的文本要数秒，超时重试只会让同一条语句再排一次队
  static const _timeout = Duration(seconds: 60);

  static final _termSeparator = RegExp(r'[\s,]+');

  // 数据库查询在同一个 isolate 里逐条执行，发出后撤不回；先在这里排队，轮到时再决定发不发
  final Lock _queue = Lock();

  /// 按空格分词，返回任一词命中索引、文件名或元数据文本的图片 id。
  Future<Set<int>> searchAnyTerm(
    String query, {
    required int limit,
    bool Function()? isCancelled,
  }) async => {
    ...await searchFullText(query, limit: limit, isCancelled: isCancelled),
    ...await searchByFileName(query, limit: limit, isCancelled: isCancelled),
    ...await searchByMetadataText(
      query,
      limit: limit,
      isCancelled: isCancelled,
    ),
  };

  Future<List<int>> searchFullText(
    String query, {
    required int limit,
    bool Function()? isCancelled,
  }) {
    final terms = _extractTerms(query);
    final matchExpression = terms
        .map((term) => '"${term.replaceAll('"', '""')}"*')
        .join(' OR ');

    return _search(
      operation: 'searchFullText',
      failureMessage: 'Failed to search full text',
      cacheFields: {'query': terms.join(' '), 'limit': limit},
      details: 'query="$query"',
      isEmpty: terms.isEmpty,
      isCancelled: isCancelled,
      run: (db) => ftsIndex.matchImageIds(db, matchExpression, limit: limit),
    );
  }

  Future<List<int>> searchByFileName(
    String query, {
    required int limit,
    bool Function()? isCancelled,
  }) {
    final terms = _extractTerms(query);
    final condition = _anyOf([
      for (final term in terms)
        _containsFolded('i.file_name', TagNormalizer.toDisplay(term)),
    ]);

    return _search(
      operation: 'searchByFileName',
      failureMessage: 'Failed to search by file name',
      cacheFields: {'query': terms.join(' '), 'limit': limit},
      details: 'query="$query"',
      isEmpty: terms.isEmpty,
      isCancelled: isCancelled,
      run: (db) => _selectNewest(db, condition, limit: limit),
    );
  }

  Future<List<int>> searchByMetadataText(
    String query, {
    required int limit,
    bool Function()? isCancelled,
  }) {
    final terms = _extractTerms(query);
    final condition = _anyOf([
      for (final term in terms)
        _metadataContains(TagNormalizer.toDisplay(term)),
    ]);

    return _search(
      operation: 'searchByMetadataText',
      failureMessage: 'Failed to search by metadata text',
      cacheFields: {'query': terms.join(' '), 'limit': limit},
      details: 'query="$query"',
      isEmpty: terms.isEmpty,
      isCancelled: isCancelled,
      run: (db) => _selectNewest(
        db,
        condition,
        join: GalleryFtsIndex.promptTextJoin,
        limit: limit,
      ),
    );
  }

  /// 返回每一段都出现在提示词、文件名或路径里的图片 id。
  Future<List<int>> searchByDelimitedTextSegments(
    List<String> segments, {
    required int limit,
    List<String>? candidatePaths,
    bool Function()? isCancelled,
  }) {
    final searchSegments = segments
        .map(TagNormalizer.normalizeDelimitedSearchSegment)
        .where((segment) => segment.isNotEmpty)
        .toSet();
    final candidates = candidatePaths?.where((path) => path.isNotEmpty).toSet();
    final condition = _allOf([
      for (final segment in searchSegments)
        _anyOf([
          for (final column in const [
            GalleryFtsIndex.promptText,
            'i.file_name',
            'i.file_path',
          ])
            _containsSegment(column, segment),
        ]),
    ]);

    return _search(
      operation: 'searchByDelimitedTextSegments',
      failureMessage: 'Failed to search by delimited text segments',
      cacheFields: {
        'segments': searchSegments.join(','),
        'limit': limit,
        if (candidates != null) 'candidateCount': candidates.length,
        if (candidates != null) 'candidateHash': Object.hashAll(candidates),
      },
      details: 'segments="${searchSegments.join(",")}"',
      isEmpty: searchSegments.isEmpty || (candidates?.isEmpty ?? false),
      isCancelled: isCancelled,
      run: (db) => _selectNewest(
        db,
        condition,
        join: GalleryFtsIndex.promptTextJoin,
        candidatePaths: candidates,
        limit: limit,
      ),
    );
  }

  Future<List<int>> _search({
    required String operation,
    required String failureMessage,
    required Map<String, dynamic> cacheFields,
    required String details,
    required bool isEmpty,
    required bool Function()? isCancelled,
    required Future<List<int>> Function(Database db) run,
  }) async {
    if (isEmpty) return const [];

    final cacheKey = GalleryQueryCacheKey(operation, cacheFields);
    final cached = context.getQuery<int>(cacheKey);
    if (cached != null) return cached;

    try {
      return await _queue.synchronized(() async {
        if (isCancelled?.call() ?? false) return const [];

        final ids = await context.trackQuery(
          operation,
          () =>
              gateway.execute(operation, run, timeout: _timeout, maxRetries: 3),
          details: details,
        );
        context.putQuery(cacheKey, ids);
        return ids;
      });
    } catch (e, stack) {
      AppLogger.e(failureMessage, e, stack, 'GalleryDS');
      return const [];
    }
  }

  /// 按修改时间从新到旧返回满足 [condition] 的图片 id；图片表的别名是 `i`。
  Future<List<int>> _selectNewest(
    Database db,
    _SqlCondition condition, {
    String join = '',
    Set<String>? candidatePaths,
    required int limit,
  }) async {
    // CROSS JOIN 固定由候选路径驱动，候选少时不必读完整张图片表
    final source = candidatePaths == null
        ? '${GalleryTables.images} i'
        : 'json_each(?) candidate CROSS JOIN ${GalleryTables.images} i '
              'ON i.file_path = candidate.value';
    final rows = await db.rawQuery(
      '''
      SELECT i.id FROM $source
      $join
      WHERE i.is_deleted = 0 AND ${condition.sql}
      ORDER BY i.modified_at DESC
      LIMIT ?
      ''',
      [
        if (candidatePaths != null) boundValueList(candidatePaths),
        ...condition.arguments,
        limit,
      ],
    );
    return [for (final row in rows) (row['id'] as num).toInt()];
  }

  static List<String> _extractTerms(String query) => query
      .toLowerCase()
      .split(_termSeparator)
      .map((term) => term.trim())
      .where((term) => term.isNotEmpty)
      .toList(growable: false);

  static _SqlCondition _metadataContains(String folded) {
    const promptText = GalleryFtsIndex.promptText;
    final inPromptText = _containsFolded(promptText, folded);
    final core = folded.trim();
    if (core == folded) return inPromptText;

    // 各字段去掉首尾空白后以单个空格相连：词首尾只有一个空格时，只有整段的两端会漏掉
    final hasWideEdge = folded.startsWith('  ') || folded.endsWith('  ');
    final mayBeTrimmed = _anyOf([
      if (hasWideEdge) _containsFolded(promptText, core),
      if (folded.startsWith(' ')) _containsFolded(promptText, core, before: ''),
      if (folded.endsWith(' ')) _containsFolded(promptText, core, after: ''),
    ]);
    final inOriginalFields = _anyOf([
      for (final column in GalleryFtsIndex.promptTextFields)
        _containsFolded('m.$column', folded),
    ]);
    return _anyOf([
      inPromptText,
      _allOf([
        mayBeTrimmed,
        _SqlCondition(
          'EXISTS (SELECT 1 FROM ${GalleryTables.metadata} m '
          'WHERE m.image_id = i.id AND ${inOriginalFields.sql})',
          inOriginalFields.arguments,
        ),
      ]),
    ]);
  }

  /// [folded] 里的空格同时匹配下划线；[before] 或 [after] 为空时只匹配开头或结尾。
  static _SqlCondition _containsFolded(
    String expression,
    String folded, {
    String before = '%',
    String after = '%',
  }) {
    final pattern = '$before${escapeLikePattern(folded)}$after';
    if (!folded.contains(' ')) return _like(expression, pattern);
    return _allOf([
      _like(expression, '$before${_loosePattern(folded)}$after'),
      _like("REPLACE($expression, '_', ' ')", pattern),
    ]);
  }

  /// 整段按原样、全用空格或全用下划线匹配，不接受两种写法混用。
  static _SqlCondition _containsSegment(String expression, String segment) {
    final spellings = {
      segment,
      segment.replaceAll(' ', '_'),
      segment.replaceAll('_', ' '),
    };
    final exact = _anyOf([
      for (final spelling in spellings)
        _like(expression, '%${escapeLikePattern(spelling)}%'),
    ]);
    if (spellings.length == 1) return exact;
    return _allOf([_like(expression, '%${_loosePattern(segment)}%'), exact]);
  }

  /// 空格与下划线都放宽成任意单个字符，只扫一遍文本就排除绝大多数行。
  static String _loosePattern(String text) =>
      escapeLikePattern(TagNormalizer.toDisplay(text)).replaceAll(' ', '_');

  // LIKE 本身不区分 ASCII 大小写，不必再逐行 LOWER
  static _SqlCondition _like(String expression, String pattern) =>
      _SqlCondition("$expression LIKE ? ESCAPE '\\'", [pattern]);

  static _SqlCondition _anyOf(List<_SqlCondition> conditions) =>
      _SqlCondition.joined(conditions, 'OR');

  static _SqlCondition _allOf(List<_SqlCondition> conditions) =>
      _SqlCondition.joined(conditions, 'AND');
}

class _SqlCondition {
  const _SqlCondition(this.sql, this.arguments);

  _SqlCondition.joined(List<_SqlCondition> conditions, String operator)
    : this(
        '(${conditions.map((condition) => condition.sql).join(' $operator ')})',
        [for (final condition in conditions) ...condition.arguments],
      );

  final String sql;
  final List<String> arguments;
}
