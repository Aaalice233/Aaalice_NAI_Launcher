import 'dart:math';

import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../data/models/gallery/gallery_dashboard_snapshot.dart';
import '../../../data/models/gallery/gallery_parameter.dart';
import '../../../data/models/gallery/local_image_record.dart'
    show MetadataStatus;
import '../../utils/app_logger.dart';
import '../../utils/tag_normalizer.dart';
import '../single_message_transaction.dart';
import 'gallery_data_source.dart' show GalleryDataSource;
import 'gallery_database_gateway.dart';
import 'gallery_fts_index.dart';
import 'gallery_records.dart';
import 'gallery_store_context.dart';
import 'gallery_tables.dart';

abstract interface class GalleryQuery {
  Future<List<int>> searchFullText(String query, {int limit = 100});
  Future<List<int>> searchByFileName(String query, {int limit = 100});
  Future<List<int>> searchByMetadataText(String query, {int limit = 100});
  Future<List<int>> searchByDelimitedTextSegments(
    List<String> segments, {
    int limit = 100,
    List<String>? candidatePaths,
  });
  Future<Set<String>> searchFilePathsByDelimitedTextSegments(
    List<String> segments, {
    List<String>? candidatePaths,
  });
  Future<Set<String>> filterFilePathsByTags(
    List<String> tags, {
    List<String>? candidatePaths,
  });
  Future<List<int>> advancedSearch({
    String? textQuery,
    DateTime? dateStart,
    DateTime? dateEnd,
    bool favoritesOnly = false,
    int? minWidth,
    int? minHeight,
    int? maxWidth,
    int? maxHeight,
    int? minFileSize,
    int? maxFileSize,
    List<String>? metadataStatuses,
    String? model,
    String? sampler,
    int? minSteps,
    int? maxSteps,
    double? minCfgScale,
    double? maxCfgScale,
    String? resolution,
    int limit = 100,
  });
  Future<List<GalleryImageRecord>> getAllImages();
  Future<List<Map<String, dynamic>>> getModelDistribution();
  Future<List<Map<String, dynamic>>> getSamplerDistribution();
  Future<GalleryDashboardSnapshot> getDashboardStatistics();
}

class SqliteGalleryQuery implements GalleryQuery {
  SqliteGalleryQuery({
    required this.gateway,
    required this.context,
    required this.ftsIndex,
  });

  final GalleryDatabaseGateway gateway;
  final GalleryStoreContext context;
  final GalleryFtsIndex ftsIndex;
  List<String> _extractSearchTerms(String query) {
    return query
        .toLowerCase()
        .trim()
        .split(RegExp(r'[\s,]+'))
        .map((term) => term.trim())
        .where((term) => term.isNotEmpty)
        .toList(growable: false);
  }

  static String _escapeLikePattern(String input) {
    return input
        .replaceAll('\\', '\\\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
  }

  static String _searchTermCondition(String column) =>
      "LOWER(REPLACE($column, '_', ' ')) LIKE ? ESCAPE '\\'";

  static String _searchTermPattern(String term) =>
      '%${_escapeLikePattern(TagNormalizer.toDisplay(term))}%';

  @override
  Future<List<int>> searchFullText(String query, {int limit = 100}) async {
    final searchTerms = _extractSearchTerms(query);
    if (searchTerms.isEmpty) return [];

    // 缓存键
    final cacheKey = GalleryQueryCacheKey('searchFullText', {
      'query': searchTerms.join(' '),
      'limit': limit,
    });

    // 检查缓存
    final cached = context.getQuery<dynamic>(cacheKey);
    if (cached != null) {
      return cached.cast<int>();
    }

    return context.trackQuery('searchFullText', () async {
      try {
        String escapeFts5(String input) => input.replaceAll('"', '""');

        final searchQuery = searchTerms
            .map((term) => '"${escapeFts5(term)}"*')
            .join(' OR ');

        final results = await gateway.execute(
          'searchFullText',
          (db) => ftsIndex.matchImageIds(db, searchQuery, limit: limit),
          timeout: const Duration(seconds: 10),
          maxRetries: 3,
        );

        // 更新缓存
        context.putQuery(cacheKey, results);

        return results;
      } catch (e, stack) {
        AppLogger.e(
          'Failed to search full text',
          e,
          stack,
          'GalleryDS',
        );
        return [];
      }
    }, details: 'query="$query"');
  }

  @override
  Future<List<int>> searchByFileName(String query, {int limit = 100}) async {
    final searchTerms = _extractSearchTerms(query);
    if (searchTerms.isEmpty) return [];

    final cacheKey = GalleryQueryCacheKey('searchByFileName', {
      'query': searchTerms.join(' '),
      'limit': limit,
    });

    final cached = context.getQuery<dynamic>(cacheKey);
    if (cached != null) {
      return cached.cast<int>();
    }

    return context.trackQuery('searchByFileName', () async {
      try {
        final likeConditions = List.filled(
          searchTerms.length,
          _searchTermCondition('file_name'),
        ).join(' OR ');
        final likeArgs = searchTerms
            .map(_searchTermPattern)
            .toList(growable: false);

        final results = await gateway.execute(
          'searchByFileName',
          (db) async {
            final dbResults = await db.rawQuery(
              '''
                SELECT id FROM ${GalleryTables.images}
                WHERE is_deleted = 0 AND ($likeConditions)
                ORDER BY modified_at DESC
                LIMIT ?
                ''',
              [...likeArgs, limit],
            );

            return dbResults.map((row) => (row['id'] as num).toInt()).toList();
          },
          timeout: const Duration(seconds: 10),
          maxRetries: 3,
        );

        context.putQuery(cacheKey, results);
        return results;
      } catch (e, stack) {
        AppLogger.e(
          'Failed to search by file name',
          e,
          stack,
          'GalleryDS',
        );
        return [];
      }
    }, details: 'query="$query"');
  }

  @override
  Future<List<int>> searchByMetadataText(
    String query, {
    int limit = 100,
  }) async {
    final searchTerms = _extractSearchTerms(query);
    if (searchTerms.isEmpty) return [];

    final cacheKey = GalleryQueryCacheKey('searchByMetadataText', {
      'query': searchTerms.join(' '),
      'limit': limit,
    });

    final cached = context.getQuery<dynamic>(cacheKey);
    if (cached != null) {
      return cached.cast<int>();
    }

    return context.trackQuery('searchByMetadataText', () async {
      try {
        const searchableColumns = [
          'm.full_prompt_text',
          'm.prompt',
          'm.negative_prompt',
          'm.model',
          'm.sampler',
          'm.software',
          'm.source',
          'm.version',
        ];

        final termConditions = <String>[];
        final likeArgs = <String>[];

        for (final term in searchTerms) {
          termConditions.add(
            searchableColumns.map(_searchTermCondition).join(' OR '),
          );

          final pattern = _searchTermPattern(term);
          for (var i = 0; i < searchableColumns.length; i++) {
            likeArgs.add(pattern);
          }
        }

        final whereClause = termConditions
            .map((condition) => '($condition)')
            .join(' OR ');

        final results = await gateway.execute(
          'searchByMetadataText',
          (db) async {
            final dbResults = await db.rawQuery(
              '''
                SELECT m.image_id FROM ${GalleryTables.metadata} m
                INNER JOIN ${GalleryTables.images} i ON i.id = m.image_id
                WHERE i.is_deleted = 0 AND ($whereClause)
                ORDER BY i.modified_at DESC
                LIMIT ?
                ''',
              [...likeArgs, limit],
            );

            return dbResults
                .map((row) => (row['image_id'] as num).toInt())
                .toList();
          },
          timeout: const Duration(seconds: 10),
          maxRetries: 3,
        );

        context.putQuery(cacheKey, results);
        return results;
      } catch (e, stack) {
        AppLogger.e(
          'Failed to search by metadata text',
          e,
          stack,
          'GalleryDS',
        );
        return [];
      }
    }, details: 'query="$query"');
  }

  static const String _tenFieldSearchableTextExpression = '''
    LOWER(
      COALESCE(i.file_name, '') || ' ' ||
      COALESCE(i.file_path, '') || ' ' ||
      COALESCE(m.full_prompt_text, '') || ' ' ||
      COALESCE(m.prompt, '') || ' ' ||
      COALESCE(m.negative_prompt, '') || ' ' ||
      COALESCE(m.model, '') || ' ' ||
      COALESCE(m.sampler, '') || ' ' ||
      COALESCE(m.software, '') || ' ' ||
      COALESCE(m.source, '') || ' ' ||
      COALESCE(m.version, '')
    )
  ''';

  static const int _candidatePathChunkSize = 800;

  @override
  Future<List<int>> searchByDelimitedTextSegments(
    List<String> segments, {
    int limit = 100,
    List<String>? candidatePaths,
  }) async {
    final searchSegments = _normalizeDelimitedSegments(segments);
    if (searchSegments.isEmpty) return [];

    final candidatePathList = candidatePaths
        ?.where((path) => path.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (candidatePaths != null && candidatePathList!.isEmpty) return [];

    final cacheKey = GalleryQueryCacheKey('searchByDelimitedTextSegments', {
      'segments': searchSegments.join(','),
      'limit': limit,
      if (candidatePathList != null) 'candidateCount': candidatePathList.length,
      if (candidatePathList != null)
        'candidateHash': Object.hashAll(candidatePathList),
    });

    final cached = context.getQuery<dynamic>(cacheKey);
    if (cached != null) {
      return cached.cast<int>();
    }

    return context.trackQuery(
      'searchByDelimitedTextSegments',
      () async {
        try {
          final (:whereClause, :args) = _buildDelimitedWhereClause(
            searchSegments,
          );

          final results = await gateway.execute(
            'searchByDelimitedTextSegments',
            (db) async {
              final dbResults = <Map<String, Object?>>[];

              if (candidatePathList == null) {
                dbResults.addAll(
                  await db.rawQuery(
                    '''
                    SELECT i.id, i.modified_at
                    FROM ${GalleryTables.images} i
                    LEFT JOIN ${GalleryTables.metadata} m ON m.image_id = i.id
                    WHERE i.is_deleted = 0 AND $whereClause
                    ORDER BY i.modified_at DESC
                    LIMIT ?
                    ''',
                    [...args, limit],
                  ),
                );
              } else {
                for (
                  var i = 0;
                  i < candidatePathList.length;
                  i += _candidatePathChunkSize
                ) {
                  final end = min(
                    i + _candidatePathChunkSize,
                    candidatePathList.length,
                  );
                  final pathChunk = candidatePathList.sublist(i, end);
                  final pathPlaceholders = List.filled(
                    pathChunk.length,
                    '?',
                  ).join(',');

                  dbResults.addAll(
                    await db.rawQuery(
                      '''
                      SELECT i.id, i.modified_at
                      FROM ${GalleryTables.images} i
                      LEFT JOIN ${GalleryTables.metadata} m ON m.image_id = i.id
                      WHERE i.is_deleted = 0
                        AND i.file_path IN ($pathPlaceholders)
                        AND $whereClause
                      ORDER BY i.modified_at DESC
                      ''',
                      [...pathChunk, ...args],
                    ),
                  );
                }
              }

              dbResults.sort((a, b) {
                final aModified = (a['modified_at'] as num?)?.toInt() ?? 0;
                final bModified = (b['modified_at'] as num?)?.toInt() ?? 0;
                return bModified.compareTo(aModified);
              });

              return dbResults
                  .take(limit)
                  .map((row) => (row['id'] as num).toInt())
                  .toList();
            },
            timeout: const Duration(seconds: 10),
            maxRetries: 3,
          );

          context.putQuery(cacheKey, results);
          return results;
        } catch (e, stack) {
          AppLogger.e(
            'Failed to search by delimited text segments',
            e,
            stack,
            'GalleryDS',
          );
          return [];
        }
      },
      details: 'segments="${searchSegments.join(",")}"',
    );
  }

  /// Dedicated path-membership delimited search for [GalleryFilterService].
  ///
  /// Preserves the exact 10-field literal infix semantics (no `CASE` shortcut)
  /// while returning `i.file_path` directly without SQL `ORDER BY`, Dart sort,
  /// or a second `getImagesByIds` round-trip. Omits chunked `IN (?x800)` only
  /// when scanning active rows and intersecting with [candidatePaths] is
  /// provably equivalent and cheaper.
  @override
  Future<Set<String>> searchFilePathsByDelimitedTextSegments(
    List<String> segments, {
    List<String>? candidatePaths,
  }) async {
    final searchSegments = _normalizeDelimitedSegments(segments);
    if (searchSegments.isEmpty) return const <String>{};

    final candidatePathSet = candidatePaths
        ?.where((path) => path.isNotEmpty)
        .toSet();
    if (candidatePaths != null && candidatePathSet!.isEmpty) {
      return const <String>{};
    }

    final cacheKey = GalleryQueryCacheKey(
      'searchFilePathsByDelimitedTextSegments',
      {
        'segments': searchSegments.join(','),
        if (candidatePathSet != null)
          'candidateCount': candidatePathSet.length,
        if (candidatePathSet != null)
          'candidateHash': Object.hashAllUnordered(candidatePathSet),
      },
    );

    final cached = context.getQuery<dynamic>(cacheKey);
    if (cached != null) {
      return cached.cast<String>().toSet();
    }

    return context.trackQuery(
      'searchFilePathsByDelimitedTextSegments',
      () async {
        final matched = await executeSearchFilePathsByDelimitedTextSegments(
          gateway,
          searchSegments,
          candidatePaths: candidatePathSet,
        );
        context.putQuery(cacheKey, matched.toList(growable: false));
        return matched;
      },
      details: 'segments="${searchSegments.join(",")}"',
    );
  }

  /// SQL tag pushdown preserving exact normalized explicit tags OR exact
  /// space-delimited token matches in `full_prompt_text` for every requested
  /// tag without hydrating non-matching rows or `raw_json`.
  @override
  Future<Set<String>> filterFilePathsByTags(
    List<String> tags, {
    List<String>? candidatePaths,
  }) async {
    final requiredTags = _normalizeRequiredTags(tags);
    if (requiredTags.isEmpty) return const <String>{};

    final candidatePathSet = candidatePaths
        ?.where((path) => path.isNotEmpty)
        .toSet();
    if (candidatePaths != null && candidatePathSet!.isEmpty) {
      return const <String>{};
    }

    final cacheKey = GalleryQueryCacheKey('filterFilePathsByTags', {
      'tags': requiredTags.join(','),
      if (candidatePathSet != null) 'candidateCount': candidatePathSet.length,
      if (candidatePathSet != null)
        'candidateHash': Object.hashAllUnordered(candidatePathSet),
    });

    final cached = context.getQuery<dynamic>(cacheKey);
    if (cached != null) {
      return cached.cast<String>().toSet();
    }

    return context.trackQuery(
      'filterFilePathsByTags',
      () async {
        final matched = await executeFilterFilePathsByTags(
          gateway,
          requiredTags,
          candidatePaths: candidatePathSet,
        );
        context.putQuery(cacheKey, matched.toList(growable: false));
        return matched;
      },
      details: 'tags="${requiredTags.join(",")}"',
    );
  }

  static Future<Set<String>> executeSearchFilePathsByDelimitedTextSegments(
    GalleryDatabaseGateway gateway,
    List<String> segments, {
    Iterable<String>? candidatePaths,
  }) async {
    final searchSegments = _normalizeDelimitedSegments(segments);
    if (searchSegments.isEmpty) return const <String>{};

    final candidatePathSet = candidatePaths == null
        ? null
        : {
            for (final path in candidatePaths)
              if (path.isNotEmpty) path,
          };
    if (candidatePaths != null && candidatePathSet!.isEmpty) {
      return const <String>{};
    }

    final (:whereClause, :args) = _buildDelimitedWhereClause(searchSegments);

    return gateway.execute(
      'searchFilePathsByDelimitedTextSegments',
      (db) async {
        final matchedPaths = <String>{};

        Future<void> runSingleScan({Set<String>? allowedPaths}) async {
          final rows = await db.rawQuery('''
            SELECT i.file_path
            FROM ${GalleryTables.images} i
            LEFT JOIN ${GalleryTables.metadata} m ON m.image_id = i.id
            WHERE i.is_deleted = 0 AND $whereClause
          ''', args);
          for (final row in rows) {
            final path = row['file_path'] as String?;
            if (path != null &&
                (allowedPaths == null || allowedPaths.contains(path))) {
              matchedPaths.add(path);
            }
          }
        }

        if (candidatePathSet == null) {
          await runSingleScan();
          return matchedPaths;
        }

        if (candidatePathSet.length > _candidatePathChunkSize) {
          final countRows = await db.rawQuery(
            'SELECT COUNT(*) AS cnt FROM ${GalleryTables.images} WHERE is_deleted = 0',
          );
          final activeCount = (countRows.first['cnt'] as num?)?.toInt() ?? 0;
          if (activeCount <= candidatePathSet.length * 2) {
            // Active table scan + exact candidate set intersection avoids
            // N/800 chunked IN round-trips while keeping membership 100%
            // identical even if unrelated/stale roots exist in SQLite.
            await runSingleScan(allowedPaths: candidatePathSet);
            return matchedPaths;
          }
        }

        final candidateList = candidatePathSet.toList(growable: false);
        for (
          var i = 0;
          i < candidateList.length;
          i += _candidatePathChunkSize
        ) {
          final end = min(i + _candidatePathChunkSize, candidateList.length);
          final chunk = candidateList.sublist(i, end);
          final placeholders = List.filled(chunk.length, '?').join(',');
          final rows = await db.rawQuery(
            '''
            SELECT i.file_path
            FROM ${GalleryTables.images} i
            LEFT JOIN ${GalleryTables.metadata} m ON m.image_id = i.id
            WHERE i.is_deleted = 0
              AND i.file_path IN ($placeholders)
              AND $whereClause
            ''',
            [...chunk, ...args],
          );
          for (final row in rows) {
            final path = row['file_path'] as String?;
            if (path != null) matchedPaths.add(path);
          }
        }

        return matchedPaths;
      },
      timeout: const Duration(seconds: 10),
      maxRetries: 3,
    );
  }

  static Future<Set<String>> executeFilterFilePathsByTags(
    GalleryDatabaseGateway gateway,
    List<String> tags, {
    Iterable<String>? candidatePaths,
  }) async {
    final requiredTags = _normalizeRequiredTags(tags);
    if (requiredTags.isEmpty) return const <String>{};

    final candidatePathSet = candidatePaths == null
        ? null
        : {
            for (final path in candidatePaths)
              if (path.isNotEmpty) path,
          };
    if (candidatePaths != null && candidatePathSet!.isEmpty) {
      return const <String>{};
    }

    return gateway.execute(
      'filterFilePathsByTags',
      (db) async {
        // 1. Resolve all tag IDs whose normalized name matches a requested tag.
        final tagRows = await db.rawQuery(
          'SELECT id, name FROM ${GalleryTables.tags}',
        );
        final tagIdsByRequired = <String, List<String>>{
          for (final tag in requiredTags) tag: <String>[],
        };
        for (final row in tagRows) {
          final id = row['id'] as String?;
          final name = row['name'] as String?;
          if (id == null || name == null) continue;
          final normalized = TagNormalizer.normalizeTagForMatch(name);
          tagIdsByRequired[normalized]?.add(id);
        }

        // 2. Build per-tag explicit EXISTS + sound SQL word prefilter.
        final explicitExprs = <String>[];
        final explicitArgGroups = <List<Object?>>[];
        final combinedConditions = <String>[];
        final whereArgs = <Object?>[];

        for (var j = 0; j < requiredTags.length; j++) {
          final tag = requiredTags[j];
          final matchingIds = tagIdsByRequired[tag]!;
          final String explicitExpr;
          final List<Object?> explicitArgs;
          if (matchingIds.isNotEmpty) {
            final placeholders = List.filled(matchingIds.length, '?').join(',');
            explicitExpr =
                'EXISTS (SELECT 1 FROM ${GalleryTables.imageTags} it '
                'WHERE it.image_id = i.id AND it.tag_id IN ($placeholders))';
            explicitArgs = List<Object?>.unmodifiable(matchingIds);
          } else {
            explicitExpr = '0';
            explicitArgs = const [];
          }
          explicitExprs.add(explicitExpr);
          explicitArgGroups.add(explicitArgs);

          final textChecks = <String>[
            "m.full_prompt_text IS NOT NULL AND m.full_prompt_text != ''",
          ];
          final textArgs = <Object?>[];
          for (final word in tag.split(' ')) {
            if (word.isEmpty) continue;
            if (_isPureAscii(word)) {
              textChecks.add('INSTR(LOWER(m.full_prompt_text), ?) > 0');
              textArgs.add(word);
            } else if (_isCaseInvariantUnicode(word)) {
              textChecks.add('INSTR(m.full_prompt_text, ?) > 0');
              textArgs.add(word);
            }
            // Cased non-ASCII words intentionally omit SQL prefiltering so
            // SQLite's ASCII-only LOWER() can never cause false negatives.
          }

          combinedConditions.add(
            '(($explicitExpr) OR (${textChecks.join(' AND ')}))',
          );
          whereArgs
            ..addAll(explicitArgs)
            ..addAll(textArgs);
        }

        // Select explicit flags + full_prompt_text ONLY when at least one tag
        // was not already satisfied explicitly.
        final selectColumns = <String>['i.file_path'];
        final selectArgs = <Object?>[];
        for (var j = 0; j < requiredTags.length; j++) {
          selectColumns.add('(${explicitExprs[j]}) AS _exp_$j');
          selectArgs.addAll(explicitArgGroups[j]);
        }
        final allExplicitExpr = explicitExprs.map((e) => '($e)').join(' AND ');
        selectColumns.add(
          'CASE WHEN $allExplicitExpr THEN NULL ELSE m.full_prompt_text END AS full_prompt_text',
        );
        for (final argGroup in explicitArgGroups) {
          selectArgs.addAll(argGroup);
        }

        final selectClause = selectColumns.join(', ');
        final tagWhereClause = combinedConditions.join(' AND ');
        final matchedPaths = <String>{};

        void collectVerified(
          List<Map<String, Object?>> rows, {
          Set<String>? allowedPaths,
        }) {
          for (final row in rows) {
            final path = row['file_path'] as String?;
            if (path == null) continue;
            if (allowedPaths != null && !allowedPaths.contains(path)) continue;

            var allMatched = true;
            String? normalizedPrompt;
            for (var j = 0; j < requiredTags.length; j++) {
              final isExplicit = (row['_exp_$j'] as num?)?.toInt() == 1;
              if (isExplicit) continue;
              normalizedPrompt ??= TagNormalizer.normalizeTagForMatch(
                row['full_prompt_text'] as String? ?? '',
              );
              if (normalizedPrompt.isEmpty ||
                  !' $normalizedPrompt '.contains(' ${requiredTags[j]} ')) {
                allMatched = false;
                break;
              }
            }
            if (allMatched) matchedPaths.add(path);
          }
        }

        var useSingleScan = candidatePathSet == null;
        if (!useSingleScan &&
            candidatePathSet.length > _candidatePathChunkSize) {
          final countRows = await db.rawQuery(
            'SELECT COUNT(*) AS cnt FROM ${GalleryTables.images} WHERE is_deleted = 0',
          );
          final activeCount = (countRows.first['cnt'] as num?)?.toInt() ?? 0;
          useSingleScan = activeCount <= candidatePathSet.length * 2;
        }

        if (useSingleScan) {
          final rows = await db.rawQuery(
            '''
            SELECT $selectClause
            FROM ${GalleryTables.images} i
            LEFT JOIN ${GalleryTables.metadata} m ON m.image_id = i.id
            WHERE i.is_deleted = 0 AND $tagWhereClause
            ''',
            [...selectArgs, ...whereArgs],
          );
          collectVerified(rows, allowedPaths: candidatePathSet);
          return matchedPaths;
        }

        final candidateList = candidatePathSet!.toList(growable: false);
        for (
          var i = 0;
          i < candidateList.length;
          i += _candidatePathChunkSize
        ) {
          final end = min(i + _candidatePathChunkSize, candidateList.length);
          final chunk = candidateList.sublist(i, end);
          final placeholders = List.filled(chunk.length, '?').join(',');
          final rows = await db.rawQuery(
            '''
            SELECT $selectClause
            FROM ${GalleryTables.images} i
            LEFT JOIN ${GalleryTables.metadata} m ON m.image_id = i.id
            WHERE i.is_deleted = 0
              AND i.file_path IN ($placeholders)
              AND $tagWhereClause
            ''',
            [...selectArgs, ...chunk, ...whereArgs],
          );
          collectVerified(rows);
        }

        return matchedPaths;
      },
      timeout: const Duration(seconds: 10),
      maxRetries: 3,
    );
  }

  static List<String> _normalizeDelimitedSegments(List<String> segments) {
    return segments
        .map(TagNormalizer.normalizeDelimitedSearchSegment)
        .where((segment) => segment.isNotEmpty)
        .toSet()
        .toList(growable: false);
  }

  static List<String> _normalizeRequiredTags(List<String> tags) {
    return tags
        .map(TagNormalizer.normalizeTagForMatch)
        .where((tag) => tag.isNotEmpty)
        .toSet()
        .toList(growable: false);
  }

  static ({String whereClause, List<String> args}) _buildDelimitedWhereClause(
    List<String> searchSegments,
  ) {
    final segmentConditions = <String>[];
    final args = <String>[];

    for (final segment in searchSegments) {
      final variants = _buildDelimitedSearchVariantsStatic(segment);
      final variantConditions = <String>[];

      for (final variant in variants) {
        variantConditions.add('INSTR($_tenFieldSearchableTextExpression, ?) > 0');
        args.add(variant);
      }

      segmentConditions.add('(${variantConditions.join(' OR ')})');
    }

    return (whereClause: segmentConditions.join(' AND '), args: args);
  }

  static Set<String> _buildDelimitedSearchVariantsStatic(String segment) {
    final normalized = TagNormalizer.normalizeDelimitedSearchSegment(segment);
    final variants = <String>{};

    final original = segment.toLowerCase().trim();
    if (original.isNotEmpty) {
      variants.add(original);
    }
    if (normalized.isNotEmpty) {
      variants.add(normalized);
      variants.add(normalized.replaceAll(' ', '_'));
      variants.add(normalized.replaceAll('_', ' '));
    }

    return variants.where((variant) => variant.isNotEmpty).toSet();
  }

  static bool _isPureAscii(String value) {
    for (final unit in value.codeUnits) {
      if (unit >= 0x80) return false;
    }
    return true;
  }

  static bool _isCaseInvariantUnicode(String value) =>
      value.toUpperCase() == value && value.toLowerCase() == value;

  /// 高级搜索 - 支持多条件组合查询
  @override
  Future<List<int>> advancedSearch({
    String? textQuery,
    DateTime? dateStart,
    DateTime? dateEnd,
    bool favoritesOnly = false,
    int? minWidth,
    int? minHeight,
    int? maxWidth,
    int? maxHeight,
    int? minFileSize,
    int? maxFileSize,
    List<String>? metadataStatuses,
    String? model,
    String? sampler,
    int? minSteps,
    int? maxSteps,
    double? minCfgScale,
    double? maxCfgScale,
    String? resolution,
    int limit = 100,
  }) async {
    final criteria = _AdvancedSearchCriteria(
      dateStart: dateStart,
      dateEnd: dateEnd,
      favoritesOnly: favoritesOnly,
      minWidth: minWidth,
      minHeight: minHeight,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      minFileSize: minFileSize,
      maxFileSize: maxFileSize,
      metadataStatuses: metadataStatuses,
      model: model,
      sampler: sampler,
      minSteps: minSteps,
      maxSteps: maxSteps,
      minCfgScale: minCfgScale,
      maxCfgScale: maxCfgScale,
      resolution: resolution,
    );

    // 缓存键
    final cacheKey = GalleryQueryCacheKey('advancedSearch', {
      'textQuery': textQuery,
      ...criteria.cacheFields,
      'limit': limit,
    });

    // 检查缓存
    final cached = context.getQuery<dynamic>(cacheKey);
    if (cached != null) {
      return cached.cast<int>();
    }

    return context.trackQuery(
      'advancedSearch',
      () async {
        // 1. 预取搜索候选，兼容 prompt 与文件名两条搜索链路
        List<int>? textSearchIds;
        if (textQuery != null && textQuery.trim().isNotEmpty) {
          final fullTextIds = await searchFullText(textQuery, limit: limit * 2);
          final fileNameIds = await searchByFileName(
            textQuery,
            limit: limit * 2,
          );
          final metadataTextIds = await searchByMetadataText(
            textQuery,
            limit: limit * 2,
          );
          textSearchIds = {
            ...fullTextIds,
            ...fileNameIds,
            ...metadataTextIds,
          }.toList();
          if (textSearchIds.isEmpty) {
            return <int>[];
          }
        }

        return await gateway.execute('advancedSearch', (db) async {
          final statement = criteria.buildStatement(
            textSearchIds: textSearchIds,
            limit: limit,
          );

          final results = await db.rawQuery(
            statement.sql,
            statement.arguments,
          );

          final ids = results.map((row) => (row['id'] as num).toInt()).toList();

          // 更新缓存
          context.putQuery(cacheKey, ids);

          return ids;
        });
      },
      details: 'text=${textQuery != null}, favorites=$favoritesOnly',
    );
  }

  @override
  Future<List<GalleryImageRecord>> getAllImages() async {
    return context.trackQuery('getAllImages', () async {
      try {
        return await gateway.execute(
          'getAllImages',
          (db) async {
            final results = await db.rawQuery('''
                SELECT * FROM ${GalleryTables.images}
                WHERE is_deleted = 0
                ORDER BY modified_at DESC
                ''');

            return results
                .map((row) => GalleryImageRecord.fromMap(row))
                .toList();
          },
          timeout: const Duration(seconds: 60),
          maxRetries: 3,
        );
      } catch (e, stack) {
        AppLogger.e('Failed to get all images', e, stack, 'GalleryDS');
        return [];
      }
    });
  }

  @override
  Future<List<Map<String, dynamic>>> getModelDistribution() async {
    try {
      return await gateway.execute(
        'getModelDistribution',
        (db) async {
          final results = await db.rawQuery('''
            SELECT
              model,
              COUNT(*) as count
            FROM ${GalleryTables.metadata}
            WHERE model IS NOT NULL AND model != ''
            GROUP BY model
            ORDER BY count DESC
            ''');

          final total = results.fold<int>(
            0,
            (sum, row) => sum + (row['count'] as int),
          );

          return results.map((row) {
            final count = row['count'] as int;
            return {
              'model': row['model'] as String,
              'count': count,
              'percentage': total > 0 ? (count / total * 100) : 0.0,
            };
          }).toList();
        },
        timeout: const Duration(seconds: 30),
        maxRetries: 3,
      );
    } catch (e, stack) {
      AppLogger.e('Failed to get model distribution', e, stack, 'GalleryDS');
      return [];
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getSamplerDistribution() async {
    try {
      return await gateway.execute(
        'getSamplerDistribution',
        (db) async {
          final results = await db.rawQuery('''
            SELECT
              sampler,
              COUNT(*) as count
            FROM ${GalleryTables.metadata}
            WHERE sampler IS NOT NULL AND sampler != ''
            GROUP BY sampler
            ORDER BY count DESC
            ''');

          final total = results.fold<int>(
            0,
            (sum, row) => sum + (row['count'] as int),
          );

          return results.map((row) {
            final count = row['count'] as int;
            return {
              'sampler': row['sampler'] as String,
              'count': count,
              'percentage': total > 0 ? (count / total * 100) : 0.0,
            };
          }).toList();
        },
        timeout: const Duration(seconds: 30),
        maxRetries: 3,
      );
    } catch (e, stack) {
      AppLogger.e('Failed to get sampler distribution', e, stack, 'GalleryDS');
      return [];
    }
  }

  @override
  Future<GalleryDashboardSnapshot> getDashboardStatistics() {
    return context.trackQuery('getDashboardStatistics', () async {
      return gateway.execute(
        'getDashboardStatistics',
        (db) async {
          final recentSince = DateTime.now()
              .subtract(_recentActivityWindow)
              .millisecondsSinceEpoch;
          final results = await db.applyAtomically(
            (batch) => _queueDashboardQueries(batch, recentSince),
            readOnly: true,
          );
          return _dashboardSnapshot(results.map(batchQueryRows).toList());
        },
        timeout: const Duration(seconds: 30),
        maxRetries: 2,
      );
    });
  }

  // 各项聚合同一读快照、一条消息执行完；顺序须与 _dashboardSnapshot 的解构一致
  void _queueDashboardQueries(Batch batch, int recentSince) {
    batch
      ..rawQuery(_dashboardOverviewSql)
      ..rawQuery(_dashboardResolutionSql)
      ..rawQuery(_dashboardModelSql)
      ..rawQuery(_dashboardSizeSql)
      ..rawQuery(_dashboardTopTagsSql)
      ..rawQuery(_dashboardDailySql)
      ..rawQuery(_dashboardHourlySql)
      ..rawQuery(_dashboardWeekdaySql)
      ..rawQuery(_dashboardRecentImagesSql, [recentSince])
      ..rawQuery(_dashboardRecentTagsSql, [recentSince]);
    for (final parameter in GalleryParameter.values) {
      batch.rawQuery(_parameterCountsSql(parameter));
    }
  }

  GalleryDashboardSnapshot _dashboardSnapshot(
    List<List<Map<String, Object?>>> results,
  ) {
    final [
      baseRows,
      resolutionRows,
      modelRows,
      sizeRows,
      tagRows,
      dailyRows,
      hourlyRows,
      weekdayRows,
      recentRows,
      recentTagRows,
      ...parameterRows,
    ] = results;

    // 采样器分布与参数分布的采样器一档共用这一次聚合，数字天然一致
    final parameterCounts = {
      for (final (index, parameter) in GalleryParameter.values.indexed)
        parameter: _statisticsValueCounts(parameterRows[index]),
    };

    final base = baseRows.first;
    final weekdayCounts = <int, int>{};
    for (final row in weekdayRows) {
      final sqliteWeekday = _statisticsInt(row['bucket']);
      final dartWeekday = sqliteWeekday == 0
          ? DateTime.sunday
          : sqliteWeekday;
      weekdayCounts[dartWeekday] = _statisticsInt(row['item_count']);
    }

    return GalleryDashboardSnapshot(
      totalImages: _statisticsInt(base['total_images']),
      totalSizeBytes: _statisticsInt(base['total_size']),
      favoriteCount: _statisticsInt(base['favorite_count']),
      taggedImageCount: _statisticsInt(base['tagged_image_count']),
      imagesWithMetadata: _statisticsInt(base['images_with_metadata']),
      resolutionCounts: {
        for (final row in resolutionRows)
          '${_statisticsInt(row['width'])}x${_statisticsInt(row['height'])}':
              _statisticsInt(row['item_count']),
      },
      modelCounts: _statisticsValueCounts(modelRows),
      samplerCounts: parameterCounts[GalleryParameter.sampler]!,
      sizeCounts: _statisticsValueCounts(sizeRows),
      tagCounts: _statisticsValueCounts(tagRows),
      dailyCounts: _statisticsIntCounts(dailyRows),
      hourlyCounts: _statisticsIntCounts(hourlyRows),
      weekdayCounts: weekdayCounts,
      parameterCounts: parameterCounts,
      recentImages: _recentImages(recentRows, recentTagRows),
    );
  }

  static const _dashboardOverviewSql = '''
    SELECT
      COUNT(*) AS total_images,
      COALESCE(SUM(i.file_size), 0) AS total_size,
      (
        SELECT COUNT(*)
        FROM ${GalleryTables.favorites} f
        INNER JOIN ${GalleryTables.images} fi
          ON fi.id = f.image_id
        WHERE fi.is_deleted = 0
      ) AS favorite_count,
      (
        SELECT COUNT(DISTINCT it.image_id)
        FROM ${GalleryTables.imageTags} it
        INNER JOIN ${GalleryTables.images} ti
          ON ti.id = it.image_id
        WHERE ti.is_deleted = 0
      ) AS tagged_image_count,
      (
        SELECT COUNT(*)
        FROM ${GalleryTables.metadata} mm
        INNER JOIN ${GalleryTables.images} mi
          ON mi.id = mm.image_id
        WHERE mi.is_deleted = 0 AND mm.has_metadata = 1
      ) AS images_with_metadata
    FROM ${GalleryTables.images} i
    WHERE i.is_deleted = 0
  ''';

  static const _dashboardResolutionSql = '''
    SELECT
      COALESCE(NULLIF(m.width, 0), NULLIF(i.width, 0)) AS width,
      COALESCE(NULLIF(m.height, 0), NULLIF(i.height, 0)) AS height,
      COUNT(*) AS item_count
    FROM ${GalleryTables.images} i
    LEFT JOIN ${GalleryTables.metadata} m
      ON m.image_id = i.id
    WHERE i.is_deleted = 0
      AND COALESCE(NULLIF(m.width, 0), NULLIF(i.width, 0)) > 0
      AND COALESCE(NULLIF(m.height, 0), NULLIF(i.height, 0)) > 0
    GROUP BY 1, 2
    ORDER BY item_count DESC
  ''';

  static const _dashboardModelSql = '''
    SELECT m.model AS label, COUNT(*) AS item_count
    FROM ${GalleryTables.metadata} m
    INNER JOIN ${GalleryTables.images} i
      ON i.id = m.image_id
    WHERE i.is_deleted = 0
      AND m.model IS NOT NULL
      AND m.model != ''
    GROUP BY m.model
    ORDER BY item_count DESC
  ''';

  static const _dashboardSizeSql = '''
    SELECT
      CASE
        WHEN file_size < 1048576 THEN '< 1 MB'
        WHEN file_size < 2097152 THEN '1-2 MB'
        WHEN file_size < 5242880 THEN '2-5 MB'
        WHEN file_size < 10485760 THEN '5-10 MB'
        ELSE '> 10 MB'
      END AS label,
      CASE
        WHEN file_size < 1048576 THEN 0
        WHEN file_size < 2097152 THEN 1
        WHEN file_size < 5242880 THEN 2
        WHEN file_size < 10485760 THEN 3
        ELSE 4
      END AS sort_order,
      COUNT(*) AS item_count
    FROM ${GalleryTables.images}
    WHERE is_deleted = 0
    GROUP BY label, sort_order
    ORDER BY sort_order
  ''';

  static const _dashboardTopTagsSql = '''
    SELECT t.name AS label, COUNT(DISTINCT it.image_id) AS item_count
    FROM ${GalleryTables.tags} t
    INNER JOIN ${GalleryTables.imageTags} it
      ON it.tag_id = t.id
    INNER JOIN ${GalleryTables.images} i
      ON i.id = it.image_id
    WHERE i.is_deleted = 0
    GROUP BY t.id, t.name
    ORDER BY item_count DESC
    LIMIT 20
  ''';

  static const _dashboardDailySql = '''
    SELECT
      CASE
        WHEN date_ymd IS NOT NULL AND date_ymd > 0 THEN date_ymd
        ELSE CAST(
          strftime(
            '%Y%m%d',
            modified_at / 1000.0,
            'unixepoch',
            'localtime'
          ) AS INTEGER
        )
      END AS bucket,
      COUNT(*) AS item_count
    FROM ${GalleryTables.images}
    WHERE is_deleted = 0
    GROUP BY bucket
    ORDER BY bucket
  ''';

  static const _dashboardHourlySql = '''
    SELECT
      CAST(
        strftime(
          '%H',
          modified_at / 1000.0,
          'unixepoch',
          'localtime'
        ) AS INTEGER
      ) AS bucket,
      COUNT(*) AS item_count
    FROM ${GalleryTables.images}
    WHERE is_deleted = 0
    GROUP BY bucket
    ORDER BY bucket
  ''';

  static const _dashboardWeekdaySql = '''
    SELECT
      CAST(
        strftime(
          '%w',
          modified_at / 1000.0,
          'unixepoch',
          'localtime'
        ) AS INTEGER
      ) AS bucket,
      COUNT(*) AS item_count
    FROM ${GalleryTables.images}
    WHERE is_deleted = 0
    GROUP BY bucket
    ORDER BY bucket
  ''';

  static const _dashboardRecentImagesSql = '''
    SELECT
      i.id AS id,
      i.file_path AS file_path,
      i.file_size AS file_size,
      i.modified_at AS modified_at,
      EXISTS (
        SELECT 1 FROM ${GalleryTables.favorites} f
        WHERE f.image_id = i.id
      ) AS is_favorite,
      COALESCE(m.has_metadata, 0) AS has_metadata,
      m.width AS width,
      m.height AS height,
      m.model AS model,
      m.sampler AS sampler,
      m.steps AS steps,
      m.cfg_scale AS cfg_scale
    FROM ${GalleryTables.images} i
    LEFT JOIN ${GalleryTables.metadata} m
      ON m.image_id = i.id
    WHERE i.is_deleted = 0
      AND i.modified_at > ?
    ORDER BY i.modified_at DESC, i.id DESC
  ''';

  static const _dashboardRecentTagsSql = '''
    SELECT it.image_id AS image_id, t.name AS name
    FROM ${GalleryTables.imageTags} it
    INNER JOIN ${GalleryTables.tags} t
      ON t.id = it.tag_id
    INNER JOIN ${GalleryTables.images} i
      ON i.id = it.image_id
    WHERE i.is_deleted = 0
      AND i.modified_at > ?
    ORDER BY it.image_id, t.name
  ''';

  static const Duration _recentActivityWindow = Duration(days: 30);

  String _parameterCountsSql(GalleryParameter parameter) {
    final column = switch (parameter) {
      GalleryParameter.sampler => 'sampler',
      GalleryParameter.steps => 'steps',
      GalleryParameter.scale => 'cfg_scale',
      GalleryParameter.noiseSchedule => 'noise_schedule',
      GalleryParameter.cfgRescale => 'cfg_rescale',
    };
    return '''
      SELECT m.$column AS label, COUNT(*) AS item_count
      FROM ${GalleryTables.metadata} m
      INNER JOIN ${GalleryTables.images} i
        ON i.id = m.image_id
      WHERE i.is_deleted = 0
        AND m.$column IS NOT NULL
        AND m.$column != ''
      GROUP BY m.$column
      ORDER BY item_count DESC
    ''';
  }

  /// 数值列按 Dart 的 toString 成文，与元数据里的取值写法一致（如 28、5.0）
  Map<String, int> _statisticsValueCounts(List<Map<String, Object?>> rows) {
    final counts = <String, int>{};
    for (final row in rows) {
      final label = switch (row['label']) {
        final String text => text,
        final num number => number.toString(),
        _ => null,
      };
      if (label == null || label.isEmpty) continue;
      counts[label] = _statisticsInt(row['item_count']);
    }
    return counts;
  }

  List<GalleryRecentImage> _recentImages(
    List<Map<String, Object?>> rows,
    List<Map<String, Object?>> tagRows,
  ) {
    final tagsByImage = <int, List<String>>{};
    for (final row in tagRows) {
      tagsByImage
          .putIfAbsent(_statisticsInt(row['image_id']), () => [])
          .add(row['name'] as String);
    }
    return [
      for (final row in rows)
        GalleryRecentImage(
          path: row['file_path'] as String,
          size: _statisticsInt(row['file_size']),
          modifiedAt: DateTime.fromMillisecondsSinceEpoch(
            _statisticsInt(row['modified_at']),
          ),
          isFavorite: _statisticsInt(row['is_favorite']) == 1,
          tags: tagsByImage[_statisticsInt(row['id'])] ?? const [],
          hasMetadata: _statisticsInt(row['has_metadata']) == 1,
          width: (row['width'] as num?)?.toInt(),
          height: (row['height'] as num?)?.toInt(),
          model: row['model'] as String?,
          sampler: row['sampler'] as String?,
          steps: (row['steps'] as num?)?.toInt(),
          scale: (row['cfg_scale'] as num?)?.toDouble(),
        ),
    ];
  }

  int _statisticsInt(Object? value) => (value as num?)?.toInt() ?? 0;

  Map<int, int> _statisticsIntCounts(List<Map<String, Object?>> rows) {
    final counts = <int, int>{};
    for (final row in rows) {
      final bucket = _statisticsInt(row['bucket']);
      counts[bucket] = _statisticsInt(row['item_count']);
    }
    return counts;
  }
}

/// advancedSearch 的非文本条件及其 SQL 展开。
class _AdvancedSearchCriteria {
  const _AdvancedSearchCriteria({
    this.dateStart,
    this.dateEnd,
    this.favoritesOnly = false,
    this.minWidth,
    this.minHeight,
    this.maxWidth,
    this.maxHeight,
    this.minFileSize,
    this.maxFileSize,
    this.metadataStatuses,
    this.model,
    this.sampler,
    this.minSteps,
    this.maxSteps,
    this.minCfgScale,
    this.maxCfgScale,
    this.resolution,
  });

  final DateTime? dateStart;
  final DateTime? dateEnd;
  final bool favoritesOnly;
  final int? minWidth;
  final int? minHeight;
  final int? maxWidth;
  final int? maxHeight;
  final int? minFileSize;
  final int? maxFileSize;
  final List<String>? metadataStatuses;
  final String? model;
  final String? sampler;
  final int? minSteps;
  final int? maxSteps;
  final double? minCfgScale;
  final double? maxCfgScale;
  final String? resolution;

  // 扫描时宽高同时写入 images 与 metadata，旧记录可能只落其中一处。
  static const String _widthExpression =
      'COALESCE(NULLIF(m.width, 0), NULLIF(i.width, 0))';
  static const String _heightExpression =
      'COALESCE(NULLIF(m.height, 0), NULLIF(i.height, 0))';

  static final RegExp _resolutionPattern = RegExp(
    r'^(\d{1,6})\s*[x×*]\s*(\d{1,6})$',
    caseSensitive: false,
  );

  Map<String, dynamic> get cacheFields => {
    'dateStart': dateStart?.millisecondsSinceEpoch,
    'dateEnd': dateEnd?.millisecondsSinceEpoch,
    'favoritesOnly': favoritesOnly,
    'minWidth': minWidth,
    'minHeight': minHeight,
    'maxWidth': maxWidth,
    'maxHeight': maxHeight,
    'minFileSize': minFileSize,
    'maxFileSize': maxFileSize,
    'metadataStatuses': metadataStatuses?.join(','),
    'model': _normalizedText(model),
    'sampler': _normalizedText(sampler),
    'minSteps': minSteps,
    'maxSteps': maxSteps,
    'minCfgScale': minCfgScale,
    'maxCfgScale': maxCfgScale,
    'resolution': _normalizedText(resolution),
  };

  _AdvancedSearchStatement buildStatement({
    required List<int>? textSearchIds,
    required int limit,
  }) {
    final conditions = <String>['i.is_deleted = 0'];
    final arguments = <Object?>[];

    if (favoritesOnly) {
      conditions.add('f.image_id IS NOT NULL');
    }

    void addComparison(String expression, Object? value) {
      if (value == null) return;
      conditions.add(expression);
      arguments.add(value);
    }

    addComparison('i.modified_at >= ?', dateStart?.millisecondsSinceEpoch);
    addComparison('i.modified_at <= ?', dateEnd?.millisecondsSinceEpoch);
    addComparison('$_widthExpression >= ?', minWidth);
    addComparison('$_heightExpression >= ?', minHeight);
    addComparison('$_widthExpression <= ?', maxWidth);
    addComparison('$_heightExpression <= ?', maxHeight);
    addComparison('i.file_size >= ?', minFileSize);
    addComparison('i.file_size <= ?', maxFileSize);
    addComparison('m.steps >= ?', minSteps);
    addComparison('m.steps <= ?', maxSteps);
    addComparison('m.cfg_scale >= ?', minCfgScale);
    addComparison('m.cfg_scale <= ?', maxCfgScale);

    _addStatusCondition(conditions, arguments);
    _addContainsCondition(conditions, arguments, 'm.model', model);
    _addContainsCondition(conditions, arguments, 'm.sampler', sampler);
    _addResolutionCondition(conditions, arguments);

    if (textSearchIds != null && textSearchIds.isNotEmpty) {
      final placeholders = List.filled(textSearchIds.length, '?').join(',');
      conditions.add('i.id IN ($placeholders)');
      arguments.addAll(textSearchIds);
    }

    final favoritesJoin = favoritesOnly
        ? 'INNER JOIN ${GalleryTables.favorites} f ON i.id = f.image_id'
        : 'LEFT JOIN ${GalleryTables.favorites} f ON i.id = f.image_id';
    final metadataJoin = _requiresMetadataJoin
        ? 'LEFT JOIN ${GalleryTables.metadata} m ON m.image_id = i.id'
        : '';

    return _AdvancedSearchStatement(
      sql:
          '''
            SELECT i.id FROM ${GalleryTables.images} i
            $favoritesJoin
            $metadataJoin
            WHERE ${conditions.join(' AND ')}
            ORDER BY i.modified_at DESC
            LIMIT ?
            ''',
      arguments: [...arguments, limit],
    );
  }

  bool get _requiresMetadataJoin =>
      minWidth != null ||
      minHeight != null ||
      maxWidth != null ||
      maxHeight != null ||
      minSteps != null ||
      maxSteps != null ||
      minCfgScale != null ||
      maxCfgScale != null ||
      _normalizedText(model) != null ||
      _normalizedText(sampler) != null ||
      _normalizedText(resolution) != null;

  void _addStatusCondition(List<String> conditions, List<Object?> arguments) {
    final statuses = metadataStatuses;
    if (statuses == null || statuses.isEmpty) return;

    final statusIndices = statuses
        .map((status) => MetadataStatus.values.indexWhere((v) => v.name == status))
        .where((index) => index >= 0)
        .toList();
    if (statusIndices.isEmpty) return;

    final placeholders = List.filled(statusIndices.length, '?').join(',');
    conditions.add('i.metadata_status IN ($placeholders)');
    arguments.addAll(statusIndices);
  }

  void _addContainsCondition(
    List<String> conditions,
    List<Object?> arguments,
    String column,
    String? value,
  ) {
    final normalized = _normalizedText(value);
    if (normalized == null) return;

    conditions.add("LOWER($column) LIKE ? ESCAPE '\\'");
    arguments.add('%${SqliteGalleryQuery._escapeLikePattern(normalized)}%');
  }

  void _addResolutionCondition(
    List<String> conditions,
    List<Object?> arguments,
  ) {
    final normalized = _normalizedText(resolution);
    if (normalized == null) return;

    final match = _resolutionPattern.firstMatch(normalized);
    final width = match == null ? null : int.tryParse(match.group(1)!);
    final height = match == null ? null : int.tryParse(match.group(2)!);

    if (width != null && width > 0 && height != null && height > 0) {
      conditions.add('$_widthExpression = ?');
      conditions.add('$_heightExpression = ?');
      arguments.add(width);
      arguments.add(height);
      return;
    }

    // 面板允许自由输入，无法读成 宽x高 时退化为分辨率文本包含匹配。
    conditions.add(
      "(CAST($_widthExpression AS TEXT) || 'x' || "
      "CAST($_heightExpression AS TEXT)) LIKE ? ESCAPE '\\'",
    );
    arguments.add('%${SqliteGalleryQuery._escapeLikePattern(normalized)}%');
  }

  static String? _normalizedText(String? value) {
    final trimmed = value?.trim().toLowerCase();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }
}

class _AdvancedSearchStatement {
  const _AdvancedSearchStatement({required this.sql, required this.arguments});

  final String sql;
  final List<Object?> arguments;
}

/// Exposes path-membership SQL pushdown queries directly on [GalleryDataSource]
/// so [GalleryFilterService] can omit SQL sorting and second `getImagesByIds`
/// round-trips while keeping the facade surface backward-compatible.
extension GalleryDataSourceQueryPushdown on GalleryDataSource {
  Future<Set<String>> searchFilePathsByDelimitedTextSegments(
    List<String> segments, {
    List<String>? candidatePaths,
  }) => SqliteGalleryQuery.executeSearchFilePathsByDelimitedTextSegments(
    EnhancedGalleryDatabaseGateway(this),
    segments,
    candidatePaths: candidatePaths,
  );

  Future<Set<String>> filterFilePathsByTags(
    List<String> tags, {
    List<String>? candidatePaths,
  }) => SqliteGalleryQuery.executeFilterFilePathsByTags(
    EnhancedGalleryDatabaseGateway(this),
    tags,
    candidatePaths: candidatePaths,
  );
}
