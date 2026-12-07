import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/database/connection_pool_holder.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_tables.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart'
    show MetadataStatus;
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/metadata/hash_calculator.dart';
import 'package:nai_launcher/data/services/metadata/image_metadata_container_codec.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/gallery_database_sandbox.dart';

Uint8List _pngWithPrompt(String prompt, {int width = 8, int height = 8}) {
  final base = Uint8List.fromList(
    img.encodePng(img.Image(width: width, height: height, numChannels: 3)),
  );
  return ImageMetadataContainerCodec.embedTextChunkOnly(
    base,
    'Comment',
    jsonEncode({
      'prompt': prompt,
      'uc': 'lowres',
      'steps': 28,
      'scale': 5.5,
      'seed': prompt.hashCode.abs(),
    }),
  );
}

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_wave2a_sql_pk_');

  group('PK-first getMetadataByImageId', () {
    test(
      'hits SQLite PK directly without SHA-256 when file identity matches freshly',
      () async {
        final ds = sandbox.dataSource;
        final file = File(p.join(sandbox.root.path, 'fresh.png'))
          ..writeAsBytesSync(_pngWithPrompt('pk_fresh_prompt'), flush: true);
        final stat = file.statSync();

        final imageId = await ds.upsertImage(
          filePath: file.path,
          fileName: 'fresh.png',
          fileSize: stat.size,
          modifiedAt: stat.modified,
          createdAt: stat.modified,
          metadataStatus: MetadataStatus.success,
        );
        await ds.upsertMetadata(
          imageId,
          const NaiImageMetadata(
            prompt: 'pk_fresh_prompt',
            negativePrompt: 'lowres',
            seed: 42,
            steps: 28,
            scale: 5.5,
          ),
        );

        final hashCalc = FileHashCalculator();
        hashCalc.clearCache();
        hashCalc.resetStatistics();
        final beforeHashes = hashCalc.hashComputeCount;

        final record = await ds.getMetadataByImageId(imageId);

        expect(record, isNotNull);
        expect(record!.prompt, 'pk_fresh_prompt');
        expect(record.seed, 42);
        expect(
          hashCalc.hashComputeCount - beforeHashes,
          0,
          reason: 'PK hit must not hash file bytes when (size, mtime) matches',
        );
      },
    );

    test(
      'falls back to file parsing when file on disk changed after indexing',
      () async {
        final ds = sandbox.dataSource;
        final file = File(p.join(sandbox.root.path, 'changed.png'))
          ..writeAsBytesSync(_pngWithPrompt('old_prompt'), flush: true);
        final oldTime = DateTime(2026, 4, 1, 12, 0, 0);
        await file.setLastModified(oldTime);
        final oldStat = file.statSync();

        final imageId = await ds.upsertImage(
          filePath: file.path,
          fileName: 'changed.png',
          fileSize: oldStat.size,
          modifiedAt: oldStat.modified,
          createdAt: oldStat.modified,
          metadataStatus: MetadataStatus.success,
        );
        await ds.upsertMetadata(
          imageId,
          const NaiImageMetadata(prompt: 'old_prompt', seed: 1, steps: 20),
        );

        // Overwrite file on disk with updated metadata and a newer mtime.
        await file.writeAsBytes(
          _pngWithPrompt('updated_prompt_after_edit'),
          flush: true,
        );
        await file.setLastModified(DateTime(2026, 4, 2, 12, 0, 0));

        final record = await ds.getMetadataByImageId(imageId);

        expect(record, isNotNull);
        expect(record!.prompt, 'updated_prompt_after_edit');
      },
    );

    test(
      'returns SQLite record cleanly when file is missing on disk',
      () async {
        final ds = sandbox.dataSource;
        final missingPath = p.join(sandbox.root.path, 'missing_on_disk.png');
        final ts = DateTime(2026, 4, 3);
        final imageId = await ds.upsertImage(
          filePath: missingPath,
          fileName: 'missing_on_disk.png',
          fileSize: 123,
          modifiedAt: ts,
          createdAt: ts,
          metadataStatus: MetadataStatus.success,
        );
        await ds.upsertMetadata(
          imageId,
          const NaiImageMetadata(prompt: 'db_only_prompt', seed: 9),
        );

        final record = await ds.getMetadataByImageId(imageId);
        expect(record, isNotNull);
        expect(record!.prompt, 'db_only_prompt');
      },
    );
  });

  group('Infix-safe delimited path membership & SQL tag pushdown', () {
    test(
      'preserves 10-field infix semantics (v1 red & stale derived text) without CASE shortcut',
      () async {
        final ds = sandbox.dataSource;
        final ts = DateTime(2026, 5, 1);

        final p1 = p.join(sandbox.root.path, 'v1_red.png');
        final p2 = p.join(sandbox.root.path, 'stale_owl.png');
        final p3 = p.join(sandbox.root.path, 'other_root.png');
        final pDel = p.join(sandbox.root.path, 'deleted_red.png');

        final id1 = await ds.upsertImage(
          filePath: p1,
          fileName: 'v1_red.png',
          fileSize: 100,
          modifiedAt: ts,
          createdAt: ts,
        );
        await ds.upsertMetadata(
          id1,
          const NaiImageMetadata(prompt: 'red cat', version: 'v1'),
        );

        final id2 = await ds.upsertImage(
          filePath: p2,
          fileName: 'stale_owl.png',
          fileSize: 100,
          modifiedAt: ts,
          createdAt: ts,
        );
        await ds.upsertMetadata(
          id2,
          const NaiImageMetadata(prompt: 'owl', negativePrompt: 'blurry'),
        );
        // Simulate partially-populated/stale full_prompt_text.
        final pool = ConnectionPoolHolder.instance;
        final db = await pool.acquire();
        try {
          await db.rawUpdate(
            'UPDATE ${GalleryTables.metadata} SET full_prompt_text = ? WHERE image_id = ?',
            ['stale_derived_only', id2],
          );
        } finally {
          await pool.release(db);
        }

        final id3 = await ds.upsertImage(
          filePath: p3,
          fileName: 'other_root.png',
          fileSize: 100,
          modifiedAt: ts,
          createdAt: ts,
        );
        await ds.upsertMetadata(
          id3,
          const NaiImageMetadata(prompt: 'red cat', version: 'v1'),
        );

        final idDel = await ds.upsertImage(
          filePath: pDel,
          fileName: 'deleted_red.png',
          fileSize: 100,
          modifiedAt: ts,
          createdAt: ts,
        );
        await ds.upsertMetadata(
          idDel,
          const NaiImageMetadata(prompt: 'red cat', version: 'v1'),
        );
        await ds.batchMarkAsDeleted([pDel]);

        // Cross-field `v1 red` spans full_prompt_text ('red cat v1') + prompt ('red cat').
        final v1Red = await ds.searchFilePathsByDelimitedTextSegments(
          const ['v1 red'],
          candidatePaths: [p1, p2, pDel],
        );
        expect(v1Red, equals({p1}));

        // Stale full_prompt_text must still match raw prompt 'owl'.
        final staleOwl = await ds.searchFilePathsByDelimitedTextSegments(
          const ['owl'],
          candidatePaths: [p1, p2],
        );
        expect(staleOwl, equals({p2}));

        // Candidate membership excludes other_root even when >800 candidates trigger single scan.
        final manyCandidates = <String>[
          p1,
          p2,
          for (var i = 0; i < 850; i++)
            p.join(sandbox.root.path, 'extra_candidate_$i.png'),
        ];
        final largeCandidateMatch = await ds
            .searchFilePathsByDelimitedTextSegments(
              const ['v1 red'],
              candidatePaths: manyCandidates,
            );
        expect(largeCandidateMatch, equals({p1}));
      },
    );

    test(
      'SQL tag pushdown matches explicit tags (including metadata-less rows) OR exact prompt tokens',
      () async {
        final ds = sandbox.dataSource;
        final ts = DateTime(2026, 5, 2);

        final explicitNoMeta = p.join(sandbox.root.path, 'explicit_nometa.png');
        final tokenMatch = p.join(sandbox.root.path, 'token_match.png');
        final substringOnly = p.join(sandbox.root.path, 'substring_only.png');
        final cjkMatch = p.join(sandbox.root.path, 'cjk_match.png');

        final idExp = await ds.upsertImage(
          filePath: explicitNoMeta,
          fileName: 'explicit_nometa.png',
          fileSize: 10,
          modifiedAt: ts,
          createdAt: ts,
        );
        await ds.setImageTags(idExp, ['Blue_Eyes', '1girl']);

        final idTok = await ds.upsertImage(
          filePath: tokenMatch,
          fileName: 'token_match.png',
          fileSize: 10,
          modifiedAt: ts,
          createdAt: ts,
        );
        await ds.upsertMetadata(
          idTok,
          const NaiImageMetadata(prompt: '1.2::(blue_eyes), [1girl], solo'),
        );

        final idSub = await ds.upsertImage(
          filePath: substringOnly,
          fileName: 'substring_only.png',
          fileSize: 10,
          modifiedAt: ts,
          createdAt: ts,
        );
        await ds.upsertMetadata(
          idSub,
          const NaiImageMetadata(prompt: 'darkblue_eyes_extra, 21girl'),
        );

        final idCjk = await ds.upsertImage(
          filePath: cjkMatch,
          fileName: 'cjk_match.png',
          fileSize: 10,
          modifiedAt: ts,
          createdAt: ts,
        );
        await ds.upsertMetadata(
          idCjk,
          const NaiImageMetadata(prompt: '1girl, 桜, 星空'),
        );

        final filterService = GalleryFilterService(
          ds,
          getRootPath: () async => sandbox.root.path,
        );
        final allFiles = [
          File(explicitNoMeta),
          File(tokenMatch),
          File(substringOnly),
          File(cjkMatch),
        ];

        final res = await filterService.applyFilters(
          allFiles,
          const FilterCriteria(selectedTags: ['blue eyes', '1girl']),
        );
        expect(
          res.files.map((f) => f.path).toList(),
          equals([explicitNoMeta, tokenMatch]),
        );

        final cjkRes = await filterService.applyFilters(
          allFiles,
          const FilterCriteria(selectedTags: ['桜']),
        );
        expect(cjkRes.files.map((f) => f.path).toList(), equals([cjkMatch]));
      },
    );

    test(
      'EXPLAIN QUERY PLAN confirms no ORDER BY temp B-tree sort for path-membership pushdown queries',
      () async {
        final pool = ConnectionPoolHolder.instance;
        final db = await pool.acquire();
        try {
          final delimitedPlan = await db.rawQuery('''
            EXPLAIN QUERY PLAN
            SELECT i.file_path
            FROM ${GalleryTables.images} i
            LEFT JOIN ${GalleryTables.metadata} m ON m.image_id = i.id
            WHERE i.is_deleted = 0
              AND (INSTR(LOWER(COALESCE(i.file_name, '') || ' ' || COALESCE(m.full_prompt_text, '')), '1girl') > 0)
          ''');
          final delimitedDetails = [
            for (final r in delimitedPlan) '${r['detail']}',
          ];
          expect(
            delimitedDetails.any((d) => d.contains('USE TEMP B-TREE FOR ORDER BY')),
            isFalse,
            reason: 'Path-membership delimited query must omit SQL sorting: $delimitedDetails',
          );

          final tagPlan = await db.rawQuery('''
            EXPLAIN QUERY PLAN
            SELECT
              i.file_path,
              (EXISTS (SELECT 1 FROM ${GalleryTables.imageTags} it WHERE it.image_id = i.id AND it.tag_id IN ('t1'))) AS _exp_0
            FROM ${GalleryTables.images} i
            LEFT JOIN ${GalleryTables.metadata} m ON m.image_id = i.id
            WHERE i.is_deleted = 0
              AND ((EXISTS (SELECT 1 FROM ${GalleryTables.imageTags} it WHERE it.image_id = i.id AND it.tag_id IN ('t1')))
                OR (m.full_prompt_text IS NOT NULL AND m.full_prompt_text != '' AND INSTR(LOWER(m.full_prompt_text), '1girl') > 0))
          ''');
          final tagDetails = [for (final r in tagPlan) '${r['detail']}'];
          expect(
            tagDetails.any((d) => d.contains('USE TEMP B-TREE FOR ORDER BY')),
            isFalse,
            reason: 'SQL tag pushdown must omit SQL sorting: $tagDetails',
          );
        } finally {
          await pool.release(db);
        }
      },
    );
  });
}
