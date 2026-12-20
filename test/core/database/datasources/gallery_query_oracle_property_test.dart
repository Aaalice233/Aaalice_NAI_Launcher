import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart'
    hide GalleryQuery, SqliteGalleryQuery;
import 'package:nai_launcher/core/database/datasources/gallery_fts_index.dart';
import 'package:nai_launcher/core/database/datasources/gallery_query.dart';
import 'package:nai_launcher/core/database/datasources/gallery_tables.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/core/utils/tag_normalizer.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../../helpers/pbt/pbt.dart';

final class _SyntheticRow {
  const _SyntheticRow({
    required this.fileName,
    required this.filePath,
    required this.modifiedAtMs,
    required this.isDeleted,
    required this.hasMetadata,
    this.prompt = '',
    this.negativePrompt = '',
    this.model,
    this.sampler,
    this.software,
    this.source,
    this.version,
    this.overrideFullPromptText,
    this.tags = const [],
  });

  final String fileName;
  final String filePath;
  final int modifiedAtMs;
  final bool isDeleted;
  final bool hasMetadata;
  final String prompt;
  final String negativePrompt;
  final String? model;
  final String? sampler;
  final String? software;
  final String? source;
  final String? version;

  /// When non-null, overwrites `gallery_metadata.full_prompt_text` via raw SQL
  /// to exercise empty/stale derived text rows.
  final String? overrideFullPromptText;
  final List<String> tags;

  String get effectiveFullPromptText {
    if (!hasMetadata) return '';
    if (overrideFullPromptText != null) return overrideFullPromptText!;
    final parts = <String>[];
    void add(String? v) {
      final t = v?.trim();
      if (t != null && t.isNotEmpty) parts.add(t);
    }

    add(prompt);
    add(negativePrompt);
    add(model);
    add(sampler);
    add(software);
    add(source);
    add(version);
    return parts.join(' ');
  }

  /// Independent 10-field infix haystack specification (SQLite ASCII lower).
  String get tenFieldHaystack => _sqliteAsciiLower([
    fileName,
    filePath,
    hasMetadata ? effectiveFullPromptText : '',
    hasMetadata ? prompt : '',
    hasMetadata ? negativePrompt : '',
    hasMetadata ? (model ?? '') : '',
    hasMetadata ? (sampler ?? '') : '',
    hasMetadata ? (software ?? '') : '',
    hasMetadata ? (source ?? '') : '',
    hasMetadata ? (version ?? '') : '',
  ].join(' '));

  @override
  String toString() =>
      'Row(name=$fileName, del=$isDeleted, meta=$hasMetadata, '
      'prompt="$prompt", fullOverride=$overrideFullPromptText, tags=$tags)';
}

typedef _DelimitedScenario = ({
  List<_SyntheticRow> rows,
  List<String> segments,
  List<String>? candidatePaths,
  int limit,
});

typedef _TagFilterScenario = ({
  List<_SyntheticRow> rows,
  List<String> selectedTags,
  List<int> inputOrder,
});

typedef _FtsScenario = ({
  List<_SyntheticRow> rows,
  List<String> queryTerms,
  int limit,
  int? overwriteIndex,
  String? overwritePrompt,
  int? restoreDeletedIndex,
});

/// Matches SQLite's built-in ASCII-only `LOWER(x)` semantics.
String _sqliteAsciiLower(String value) {
  final buffer = StringBuffer();
  for (final code in value.codeUnits) {
    if (code >= 0x41 && code <= 0x5A) {
      buffer.writeCharCode(code + 32);
    } else {
      buffer.writeCharCode(code);
    }
  }
  return buffer.toString();
}

const _vocabTokens = [
  'red',
  'cat',
  'owl',
  'blue_eyes',
  'long hair',
  '1girl',
  'solo',
  'v1',
  'v4',
  '桜',
  '星空',
  '100%_real',
  r'slash\path',
  'Euler_A',
  'NAI_V4',
  'artist:foo',
];

const _ftsTokens = [
  'amber',
  'beacon',
  'cobalt',
  'harbor',
  'lantern',
  'meadow',
  'orchard',
  'scarlet',
  'starlight',
  'violet',
];

String _pickToken(Random rng) => _vocabTokens[rng.nextInt(_vocabTokens.length)];

List<_SyntheticRow> _genRows(Random rng, int count) {
  final rows = <_SyntheticRow>[];
  final baseMs = DateTime.utc(2026, 6, 1).millisecondsSinceEpoch;
  for (var i = 0; i < count; i++) {
    final nameToken = _pickToken(rng).replaceAll(RegExp(r'[/\\]'), '_');
    final fileName = 'img_${i}_$nameToken.png';
    final subDir = rng.nextBool() ? 'sub_${i % 3}' : 'root';
    final filePath = '/gallery/$subDir/$fileName';
    final hasMeta = rng.nextInt(5) != 0; // 20% metadata-less
    final promptParts = [
      for (var k = 0; k < 1 + rng.nextInt(3); k++) _pickToken(rng),
    ];
    final negParts = rng.nextBool() ? [_pickToken(rng)] : const <String>[];
    final version = rng.nextBool() ? 'v${1 + rng.nextInt(4)}' : null;
    final model = rng.nextBool() ? 'NAI_V${3 + rng.nextInt(2)}' : null;
    final sampler = rng.nextBool() ? 'Euler_A' : null;
    final software = rng.nextBool() ? 'NovelAI' : null;
    final source = rng.nextBool() ? 'Stable Diffusion' : null;

    String? fullOverride;
    if (hasMeta) {
      final staleMode = rng.nextInt(6);
      if (staleMode == 0) {
        fullOverride = ''; // empty derived text
      } else if (staleMode == 1) {
        fullOverride = 'stale_derived_${rng.nextInt(5)}'; // stale derived text
      }
    }

    final tags = <String>[
      for (var t = 0; t < rng.nextInt(3); t++) _pickToken(rng),
    ];

    rows.add(
      _SyntheticRow(
        fileName: fileName,
        filePath: filePath,
        // Strictly distinct modifiedAtMs so SQL/oracle ordering is unique.
        modifiedAtMs: baseMs + (i * 1000) + rng.nextInt(500),
        isDeleted: rng.nextInt(4) == 0,
        hasMetadata: hasMeta,
        prompt: promptParts.join(', '),
        negativePrompt: negParts.join(', '),
        model: model,
        sampler: sampler,
        software: software,
        source: source,
        version: version,
        overrideFullPromptText: fullOverride,
        tags: tags,
      ),
    );
  }
  return rows;
}

/// Independent pure-Dart oracle for 10-field delimited infix search.
List<int> _oracleDelimitedSearch({
  required List<({int id, _SyntheticRow row})> inserted,
  required List<String> segments,
  required List<String>? candidatePaths,
  required int limit,
}) {
  final normalizedSegments = segments
      .map(TagNormalizer.normalizeDelimitedSearchSegment)
      .where((s) => s.isNotEmpty)
      .toSet()
      .toList(growable: false);
  if (normalizedSegments.isEmpty) return const [];

  final candidateSet = candidatePaths
      ?.where((path) => path.isNotEmpty)
      .toSet();
  if (candidatePaths != null && candidateSet!.isEmpty) return const [];

  final matched = <({int id, int modifiedAtMs})>[];
  for (final entry in inserted) {
    final row = entry.row;
    if (row.isDeleted) continue;
    if (candidateSet != null && !candidateSet.contains(row.filePath)) continue;
    final haystack = row.tenFieldHaystack;
    final allSegmentsMatch = normalizedSegments.every((seg) {
      final variants = <String>{
        seg,
        seg.replaceAll(' ', '_'),
        seg.replaceAll('_', ' '),
      }..removeWhere((v) => v.isEmpty);
      return variants.any((variant) => haystack.contains(variant));
    });
    if (allSegmentsMatch) {
      matched.add((id: entry.id, modifiedAtMs: row.modifiedAtMs));
    }
  }

  matched.sort((a, b) => b.modifiedAtMs.compareTo(a.modifiedAtMs));
  return matched.take(limit).map((e) => e.id).toList();
}

/// Independent pure-Dart oracle for `GalleryFilterService` tag filtering.
List<String> _oracleTagFilter({
  required List<({int id, _SyntheticRow row})> inserted,
  required List<String> inputPaths,
  required List<String> selectedTags,
}) {
  final requiredTags = selectedTags
      .map(TagNormalizer.normalizeTagForMatch)
      .where((t) => t.isNotEmpty)
      .toSet();
  if (requiredTags.isEmpty) return List<String>.from(inputPaths);

  final activeByPath = <String, _SyntheticRow>{
    for (final entry in inserted)
      if (!entry.row.isDeleted) entry.row.filePath: entry.row,
  };

  final result = <String>[];
  for (final path in inputPaths) {
    final row = activeByPath[path];
    if (row == null) continue;
    final explicitTags = row.tags
        .map(TagNormalizer.normalizeTagForMatch)
        .where((t) => t.isNotEmpty)
        .toSet();
    final promptText = TagNormalizer.normalizeTagForMatch(
      row.hasMetadata ? row.effectiveFullPromptText : '',
    );
    final matchesAll = requiredTags.every(
      (tag) =>
          explicitTags.contains(tag) ||
          (promptText.isNotEmpty && ' $promptText '.contains(' $tag ')),
    );
    if (matchesAll) result.add(path);
  }
  return result;
}

void main() {
  late Directory tempDir;
  late GalleryDataSource dataSource;
  late GalleryFilterService filterService;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await AppLogger.initialize(isTestEnvironment: true);

    tempDir = await Directory.systemTemp.createTemp('gallery_query_oracle_');
    await ConnectionPoolHolder.initialize(
      dbPath: p.join(tempDir.path, 'oracle.db'),
      maxConnections: 2,
    );
    dataSource = GalleryDataSource();
    await dataSource.initialize();
    filterService = GalleryFilterService(dataSource);
  });

  tearDownAll(() async {
    await dataSource.dispose();
    await ConnectionPoolHolder.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<void> resetDatabase() async {
    final pool = ConnectionPoolHolder.instance;
    final db = await pool.acquire();
    try {
      final batch = db.batch();
      batch.execute('DELETE FROM ${GalleryTables.ftsIndex}');
      batch.execute('DELETE FROM ${GalleryTables.imageTags}');
      batch.execute('DELETE FROM ${GalleryTables.tags}');
      batch.execute('DELETE FROM ${GalleryTables.favorites}');
      batch.execute('DELETE FROM ${GalleryTables.metadata}');
      batch.execute('DELETE FROM ${GalleryTables.images}');
      await batch.commit(noResult: true);
    } finally {
      await pool.release(db);
    }
    dataSource.clearCache();
    filterService.clearCache();
  }

  Future<List<({int id, _SyntheticRow row})>> seedGallery(
    List<_SyntheticRow> rows,
  ) async {
    await resetDatabase();
    if (rows.isEmpty) return const [];

    final imageRecords = [
      for (final row in rows)
        GalleryImageRecord(
          filePath: row.filePath,
          fileName: row.fileName,
          fileSize: 1024,
          createdAt: DateTime.fromMillisecondsSinceEpoch(row.modifiedAtMs),
          modifiedAt: DateTime.fromMillisecondsSinceEpoch(row.modifiedAtMs),
          indexedAt: DateTime.fromMillisecondsSinceEpoch(row.modifiedAtMs),
          dateYmd: 20260601,
        ),
    ];
    final ids = await dataSource.batchUpsertImages(
      imageRecords,
      batchSize: rows.length + 1,
    );
    final inserted = <({int id, _SyntheticRow row})>[
      for (var i = 0; i < rows.length; i++) (id: ids[i], row: rows[i]),
    ];

    final metaEntries = <MapEntry<int, NaiImageMetadata>>[
      for (final entry in inserted)
        if (entry.row.hasMetadata)
          MapEntry(
            entry.id,
            NaiImageMetadata(
              prompt: entry.row.prompt,
              negativePrompt: entry.row.negativePrompt,
              model: entry.row.model,
              sampler: entry.row.sampler,
              software: entry.row.software,
              source: entry.row.source,
              version: entry.row.version,
            ),
          ),
    ];
    if (metaEntries.isNotEmpty) {
      await dataSource.batchUpsertMetadata(
        metaEntries,
        batchSize: metaEntries.length + 1,
      );
    }

    final overrides = [
      for (final entry in inserted)
        if (entry.row.hasMetadata && entry.row.overrideFullPromptText != null)
          entry,
    ];
    if (overrides.isNotEmpty) {
      final pool = ConnectionPoolHolder.instance;
      final db = await pool.acquire();
      try {
        final batch = db.batch();
        for (final entry in overrides) {
          batch.rawUpdate(
            'UPDATE ${GalleryTables.metadata} SET full_prompt_text = ? '
            'WHERE image_id = ?',
            [entry.row.overrideFullPromptText, entry.id],
          );
          batch.rawInsert(
            'INSERT OR REPLACE INTO ${GalleryTables.ftsIndex} '
            '(rowid, prompt_text) VALUES (?, ?)',
            [entry.id, entry.row.overrideFullPromptText],
          );
        }
        await batch.commit(noResult: true);
      } finally {
        await pool.release(db);
      }
      dataSource.clearCache();
    }

    for (final entry in inserted) {
      if (entry.row.tags.isNotEmpty) {
        await dataSource.setImageTags(entry.id, entry.row.tags);
      }
    }

    final deletedPaths = [
      for (final entry in inserted)
        if (entry.row.isDeleted) entry.row.filePath,
    ];
    if (deletedPaths.isNotEmpty) {
      await dataSource.batchMarkAsDeleted(deletedPaths);
    }

    dataSource.clearQueryCache();
    filterService.clearCache();
    return inserted;
  }

  group('Differential SQLite gallery query oracle', () {
    test(
      'searchByDelimitedTextSegments matches independent 10-field infix oracle',
      () async {
        // Explicit reference to GalleryQuery interface for test_affected.ps1 discovery.
        expect(dataSource, isNotNull);
        expect(SqliteGalleryQuery, isNotNull);

        await checkPropertyAsync<_DelimitedScenario>(
          description:
              'searchByDelimitedTextSegments equals 10-field infix Dart oracle',
          pinnedExamples: [
            // Codex Round 2 witness #1: cross-field boundary between full_prompt_text
            // ("red cat v1") and raw prompt ("red cat") -> searching "v1 red" MUST match!
            (
              rows: const [
                _SyntheticRow(
                  fileName: 'a.png',
                  filePath: '/gallery/a.png',
                  modifiedAtMs: 1000,
                  isDeleted: false,
                  hasMetadata: true,
                  prompt: 'red cat',
                  version: 'v1',
                ),
              ],
              segments: const ['v1 red'],
              candidatePaths: null,
              limit: 10,
            ),
            // Codex Round 2 witness #2: stale derived full_prompt_text="stale" with
            // raw prompt="owl" -> searching "owl" MUST match!
            (
              rows: const [
                _SyntheticRow(
                  fileName: 'b.png',
                  filePath: '/gallery/b.png',
                  modifiedAtMs: 2000,
                  isDeleted: false,
                  hasMetadata: true,
                  prompt: 'owl',
                  overrideFullPromptText: 'stale',
                ),
              ],
              segments: const ['owl'],
              candidatePaths: null,
              limit: 10,
            ),
            // LIKE wildcard escaping witness (%, _, \) + soft-deleted exclusion.
            (
              rows: const [
                _SyntheticRow(
                  fileName: r'100%_real\cat.png',
                  filePath: r'/gallery/100%_real\cat.png',
                  modifiedAtMs: 3000,
                  isDeleted: false,
                  hasMetadata: false,
                ),
                _SyntheticRow(
                  fileName: '1000X_real_cat.png',
                  filePath: '/gallery/1000X_real_cat.png',
                  modifiedAtMs: 4000,
                  isDeleted: false,
                  hasMetadata: false,
                ),
                _SyntheticRow(
                  fileName: r'100%_real\deleted.png',
                  filePath: r'/gallery/100%_real\deleted.png',
                  modifiedAtMs: 5000,
                  isDeleted: true,
                  hasMetadata: false,
                ),
              ],
              segments: const ['100%_real'],
              candidatePaths: null,
              limit: 10,
            ),
            // Unicode + mixed weight/delimiter segment normalization.
            (
              rows: const [
                _SyntheticRow(
                  fileName: 'unicode.png',
                  filePath: '/gallery/unicode.png',
                  modifiedAtMs: 6000,
                  isDeleted: false,
                  hasMetadata: true,
                  prompt: '桜, blue_eyes, 星空',
                ),
              ],
              segments: const ['1.2::桜', 'blue eyes'],
              candidatePaths: const ['/gallery/unicode.png', '/gallery/missing.png'],
              limit: 10,
            ),
          ],
          generate: (rng, size) {
            final rowCount = 4 + rng.nextInt(10);
            final rows = _genRows(rng, rowCount);
            final segCount = 1 + rng.nextInt(3);
            final segments = <String>[];
            for (var i = 0; i < segCount; i++) {
              final token = _pickToken(rng);
              final mode = rng.nextInt(5);
              if (mode == 0 && token.length >= 3) {
                // Infix slice to enforce true infix matching!
                final start = rng.nextInt(token.length - 1);
                final end = min(token.length, start + 2 + rng.nextInt(3));
                segments.add(token.substring(start, end));
              } else if (mode == 1) {
                segments.add('1.2::${token.toUpperCase()}');
              } else if (mode == 2) {
                segments.add(token.replaceAll('_', ' '));
              } else if (mode == 3) {
                segments.add('  $token  ');
              } else {
                segments.add(token);
              }
            }

            List<String>? candidatePaths;
            if (rng.nextBool()) {
              candidatePaths = [
                for (final row in rows)
                  if (rng.nextBool()) row.filePath,
                if (rng.nextBool()) '/gallery/does_not_exist.png',
              ];
            }

            final limit = 1 + rng.nextInt(rowCount + 2);
            return (
              rows: rows,
              segments: segments,
              candidatePaths: candidatePaths,
              limit: limit,
            );
          },
          shrink: (s) sync* {
            for (final smallerRows in shrinkList(s.rows)) {
              if (smallerRows.isEmpty) continue;
              yield (
                rows: smallerRows,
                segments: s.segments,
                candidatePaths: s.candidatePaths,
                limit: s.limit,
              );
            }
            for (final smallerSegs in shrinkList(s.segments)) {
              if (smallerSegs.isEmpty) continue;
              yield (
                rows: s.rows,
                segments: smallerSegs,
                candidatePaths: s.candidatePaths,
                limit: s.limit,
              );
            }
          },
          runs: 35,
          property: (scenario) async {
            final inserted = await seedGallery(scenario.rows);
            final expected = _oracleDelimitedSearch(
              inserted: inserted,
              segments: scenario.segments,
              candidatePaths: scenario.candidatePaths,
              limit: scenario.limit,
            );
            final actual = await dataSource.searchByDelimitedTextSegments(
              scenario.segments,
              limit: scenario.limit,
              candidatePaths: scenario.candidatePaths,
            );
            expect(actual, equals(expected));

            // Second call hits query cache and must return identical results.
            final cached = await dataSource.searchByDelimitedTextSegments(
              scenario.segments,
              limit: scenario.limit,
              candidatePaths: scenario.candidatePaths,
            );
            expect(cached, equals(expected));
          },
        );
      },
    );

    test(
      'GalleryFilterService tag filtering matches independent Dart oracle and preserves order',
      () async {
        await checkPropertyAsync<_TagFilterScenario>(
          description: 'GalleryFilterService tag filter equals pure-Dart oracle',
          pinnedExamples: [
            (
              rows: const [
                _SyntheticRow(
                  fileName: 'explicit_tag.png',
                  filePath: '/gallery/explicit_tag.png',
                  modifiedAtMs: 1000,
                  isDeleted: false,
                  hasMetadata: false,
                  tags: ['Blue_Eyes'],
                ),
                _SyntheticRow(
                  fileName: 'prompt_tag.png',
                  filePath: '/gallery/prompt_tag.png',
                  modifiedAtMs: 2000,
                  isDeleted: false,
                  hasMetadata: true,
                  prompt: '1.2::blue_eyes::, solo',
                ),
                _SyntheticRow(
                  fileName: 'partial_not_token.png',
                  filePath: '/gallery/partial_not_token.png',
                  modifiedAtMs: 3000,
                  isDeleted: false,
                  hasMetadata: true,
                  prompt: 'darkblueeyes, solo',
                ),
                _SyntheticRow(
                  fileName: 'deleted_tag.png',
                  filePath: '/gallery/deleted_tag.png',
                  modifiedAtMs: 4000,
                  isDeleted: true,
                  hasMetadata: true,
                  prompt: 'blue_eyes',
                  tags: ['blue_eyes'],
                ),
              ],
              selectedTags: const ['blue eyes'],
              inputOrder: const [2, 1, 3, 0],
            ),
          ],
          generate: (rng, size) {
            final rowCount = 4 + rng.nextInt(8);
            final rows = _genRows(rng, rowCount);
            final tagCount = 1 + rng.nextInt(2);
            final selectedTags = [
              for (var i = 0; i < tagCount; i++)
                rng.nextBool()
                    ? _pickToken(rng).replaceAll('_', ' ')
                    : _pickToken(rng).toUpperCase(),
            ];
            final order = List<int>.generate(rowCount, (i) => i)..shuffle(rng);
            return (
              rows: rows,
              selectedTags: selectedTags,
              inputOrder: order,
            );
          },
          runs: 30,
          property: (scenario) async {
            final inserted = await seedGallery(scenario.rows);
            final inputFiles = [
              for (final idx in scenario.inputOrder)
                File(scenario.rows[idx].filePath),
            ];
            final expectedPaths = _oracleTagFilter(
              inserted: inserted,
              inputPaths: inputFiles.map((f) => f.path).toList(),
              selectedTags: scenario.selectedTags,
            );

            final result = await filterService.applyFilters(
              inputFiles,
              FilterCriteria(selectedTags: scenario.selectedTags),
            );
            expect(
              result.files.map((f) => f.path).toList(),
              equals(expectedPaths),
            );
          },
        );
      },
    );

    test(
      'FTS active-row search never returns soft-deleted rows, never starves limit, '
      'and reflects overwrites and restores',
      () async {
        expect(GalleryFtsIndex, isNotNull);

        await checkPropertyAsync<_FtsScenario>(
          description: 'FTS active-row search oracle and limit non-starvation',
          pinnedExamples: [
            // Wave 0B witness: 6 soft-deleted matches + 2 active matches, limit=2.
            (
              rows: [
                for (var i = 0; i < 6; i++)
                  _SyntheticRow(
                    fileName: 'del_$i.png',
                    filePath: '/gallery/del_$i.png',
                    modifiedAtMs: 1000 + i,
                    isDeleted: true,
                    hasMetadata: true,
                    prompt: 'starlight beacon',
                  ),
                const _SyntheticRow(
                  fileName: 'live_0.png',
                  filePath: '/gallery/live_0.png',
                  modifiedAtMs: 2000,
                  isDeleted: false,
                  hasMetadata: true,
                  prompt: 'starlight beacon',
                ),
                const _SyntheticRow(
                  fileName: 'live_1.png',
                  filePath: '/gallery/live_1.png',
                  modifiedAtMs: 2001,
                  isDeleted: false,
                  hasMetadata: true,
                  prompt: 'starlight orchard',
                ),
              ],
              queryTerms: const ['starlight'],
              limit: 2,
              overwriteIndex: 6,
              overwritePrompt: 'cobalt harbor',
              restoreDeletedIndex: 0,
            ),
          ],
          generate: (rng, size) {
            final rowCount = 6 + rng.nextInt(8);
            final sharedToken = _ftsTokens[rng.nextInt(_ftsTokens.length)];
            final rows = <_SyntheticRow>[];
            for (var i = 0; i < rowCount; i++) {
              final includeShared = rng.nextInt(3) != 0;
              final extra = _ftsTokens[rng.nextInt(_ftsTokens.length)];
              final prompt = includeShared ? '$sharedToken $extra' : extra;
              rows.add(
                _SyntheticRow(
                  fileName: 'fts_$i.png',
                  filePath: '/gallery/fts_$i.png',
                  modifiedAtMs: 10000 + i * 100,
                  // Bias toward ~55% soft-deleted to stress FTS LIMIT starvation!
                  isDeleted: rng.nextInt(100) < 55,
                  hasMetadata: true,
                  prompt: prompt,
                ),
              );
            }
            final queryTerms = [
              sharedToken,
              if (rng.nextBool()) _ftsTokens[rng.nextInt(_ftsTokens.length)],
            ];
            final limit = 1 + rng.nextInt(4);
            final activeIndices = [
              for (var i = 0; i < rows.length; i++)
                if (!rows[i].isDeleted) i,
            ];
            final deletedIndices = [
              for (var i = 0; i < rows.length; i++)
                if (rows[i].isDeleted) i,
            ];
            return (
              rows: rows,
              queryTerms: queryTerms,
              limit: limit,
              overwriteIndex: activeIndices.isEmpty
                  ? null
                  : activeIndices[rng.nextInt(activeIndices.length)],
              overwritePrompt: _ftsTokens[rng.nextInt(_ftsTokens.length)],
              restoreDeletedIndex: deletedIndices.isEmpty
                  ? null
                  : deletedIndices[rng.nextInt(deletedIndices.length)],
            );
          },
          runs: 30,
          property: (scenario) async {
            final inserted = await seedGallery(scenario.rows);
            final query = scenario.queryTerms.join(' ');
            final queryLower = scenario.queryTerms
                .map((t) => t.toLowerCase())
                .toSet();

            Set<int> expectedActiveMatches(
              Map<int, String> promptById,
              Set<int> deletedIds,
            ) {
              final result = <int>{};
              for (final entry in promptById.entries) {
                if (deletedIds.contains(entry.key)) continue;
                final tokens = entry.value.toLowerCase().split(' ').toSet();
                if (queryLower.any(tokens.contains)) {
                  result.add(entry.key);
                }
              }
              return result;
            }

            final promptById = <int, String>{
              for (final e in inserted) e.id: e.row.prompt,
            };
            final deletedIds = <int>{
              for (final e in inserted)
                if (e.row.isDeleted) e.id,
            };

            Future<void> verifyFts() async {
              final expectedAll = expectedActiveMatches(promptById, deletedIds);
              final actual = await dataSource.searchFullText(
                query,
                limit: scenario.limit,
              );
              // Zero soft-deleted IDs ever returned.
              expect(actual.where(deletedIds.contains), isEmpty);
              // Every returned ID is a genuine active match.
              expect(expectedAll.containsAll(actual), isTrue);
              // Soft-deleted rows never starve active rows below limit.
              expect(actual.length, equals(min(scenario.limit, expectedAll.length)));
              // No duplicate IDs.
              expect(actual.toSet().length, equals(actual.length));
            }

            await verifyFts();

            // Mutate #1: overwrite metadata on an active row and re-verify FTS.
            if (scenario.overwriteIndex != null &&
                scenario.overwritePrompt != null) {
              final target = inserted[scenario.overwriteIndex!];
              await dataSource.upsertMetadata(
                target.id,
                NaiImageMetadata(prompt: scenario.overwritePrompt!),
              );
              promptById[target.id] = scenario.overwritePrompt!;
              await verifyFts();
            }

            // Mutate #2: restore a soft-deleted row via updateFilePath (clears is_deleted=0).
            if (scenario.restoreDeletedIndex != null) {
              final target = inserted[scenario.restoreDeletedIndex!];
              await dataSource.updateFilePath(
                target.id,
                '/gallery/restored_${target.id}.png',
                newFileName: 'restored_${target.id}.png',
              );
              deletedIds.remove(target.id);
              await verifyFts();
            }
          },
        );
      },
    );

    test(
      'searchFullText and searchByDelimitedTextSegments never crash on chaotic FTS/SQL syntax fuzz',
      () async {
        await seedGallery(const [
          _SyntheticRow(
            fileName: 'fuzz_target.png',
            filePath: '/gallery/fuzz_target.png',
            modifiedAtMs: 1000,
            isDeleted: false,
            hasMetadata: true,
            prompt: '1girl, solo, blue_eyes',
          ),
        ]);

        const chaosAlphabet = [
          '"',
          "'",
          '*',
          '^',
          '(',
          ')',
          ':',
          '%',
          '_',
          r'\',
          ',',
          '，',
          ';',
          '/',
          '|',
          'AND',
          'OR',
          'NOT',
          'NEAR/',
          '1girl',
          '桜',
          ' ',
          '\n',
          '\t',
        ];

        await checkPropertyAsync<String>(
          description: 'chaotic query strings never throw from FTS or delimited search',
          pinnedExamples: const [
            '"""',
            'AND OR NOT NEAR/3 * ^',
            "'; DROP TABLE gallery_images; --",
            r'\%_\\',
            '   ,  ，  ',
            '((1.2::tag::))',
          ],
          generate: (rng, size) {
            final count = 1 + rng.nextInt(12);
            return List.generate(
              count,
              (_) => chaosAlphabet[rng.nextInt(chaosAlphabet.length)],
            ).join();
          },
          shrink: shrinkString,
          runs: 60,
          property: (rawQuery) async {
            final fts = await dataSource.searchFullText(rawQuery, limit: 10);
            final byName = await dataSource.searchByFileName(rawQuery, limit: 10);
            final byMeta = await dataSource.searchByMetadataText(
              rawQuery,
              limit: 10,
            );
            final byDelim = await dataSource.searchByDelimitedTextSegments(
              [rawQuery],
              limit: 10,
            );
            expect(fts, isA<List<int>>());
            expect(byName, isA<List<int>>());
            expect(byMeta, isA<List<int>>());
            expect(byDelim, isA<List<int>>());
          },
        );
      },
    );
  });
}
