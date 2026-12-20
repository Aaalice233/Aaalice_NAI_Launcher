import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/autocomplete/cooccurrence_manifest_codec.dart';
import 'package:nai_launcher/core/autocomplete/cooccurrence_sqlite_repository.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/sqlite3.dart' as native;

import '../../helpers/log_capture.dart';

void main() {
  test('query failures never quote the prompt tag into the log', () async {
    sqfliteFfiInit();
    final repository = CooccurrenceSqliteRepository(databaseFactoryFfiNoIsolate);
    addTearDown(repository.close);
    await repository.replaceWith(
      await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath),
    );

    late List<Map<String, Object?>> related;
    final logs = await captureLogs(() async {
      related = await repository.queryRelatedTags(
        'lighthouse',
        limit: 5,
        minCount: 1,
      );
    });

    expect(related, isEmpty);
    expect(
      logs.where((line) => line.contains('Co-occurrence query failed')),
      hasLength(1),
    );
    expect(logs.where((line) => line.contains('lighthouse')), isEmpty);
  });

  group('persisted validation fingerprint', () {
    late Directory tempDir;

    setUpAll(sqfliteFfiInit);

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp(
        'cooccurrence_sqlite_repo_test_',
      );
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<(File, CooccurrenceDataPackManifest)> createInstalledDb() async {
      const sourceRevision = '0123456789012345678901234567890123456789';
      const sourceUrl =
          'https://huggingface.co/datasets/example/data/resolve/'
          '$sourceRevision/source.csv';
      const sourceSha256 =
          'cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc';
      final dbFile = File(p.join(tempDir.path, 'cooccurrence-v2.db'));
      final db = native.sqlite3.open(dbFile.path);
      db.execute('''
        CREATE TABLE metadata(key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL);
        CREATE TABLE tags(id INTEGER PRIMARY KEY, name TEXT NOT NULL COLLATE NOCASE UNIQUE);
        CREATE TABLE edges(
          source_tag_id INTEGER NOT NULL,
          target_tag_id INTEGER NOT NULL,
          count INTEGER NOT NULL CHECK(count > 0),
          PRIMARY KEY(source_tag_id, count DESC, target_tag_id)
        ) WITHOUT ROWID;
        INSERT INTO metadata VALUES
          ('schema_version', '2'),
          ('data_version', 'fixture-v2'),
          ('source_revision', '$sourceRevision'),
          ('source_url', '$sourceUrl'),
          ('source_sha256', '$sourceSha256'),
          ('source_pair_count', '1'),
          ('self_relation_count', '0'),
          ('tag_count', '2'),
          ('directed_edge_count', '2');
        INSERT INTO tags VALUES (1, 'alpha'), (2, 'beta');
        INSERT INTO edges VALUES (1, 2, 42), (2, 1, 42);
      ''');
      db.dispose();
      final bytes = await dbFile.readAsBytes();
      final manifest = CooccurrenceDataPackManifest(
        dataVersion: 'fixture-v2',
        schemaVersion: 2,
        releaseTag: 'autocomplete-data-cooccurrence-fixture-v2',
        archiveName: 'cooccurrence-v2.db.gz',
        downloadUri: Uri.parse('https://github.com/fixture/archive.gz'),
        archiveSize: 100,
        archiveSha256: 'a' * 64,
        databaseName: 'cooccurrence-v2.db',
        databaseSize: bytes.length,
        databaseSha256: sha256.convert(bytes).toString(),
        sourcePairCount: 1,
        selfRelationCount: 0,
        directedEdgeCount: 2,
        tagCount: 2,
        sourceRevision: sourceRevision,
        sourceUrl: sourceUrl,
        sourceSha256: sourceSha256,
      );
      await File(p.join(tempDir.path, 'install.json')).writeAsString('{}');
      return (dbFile, manifest);
    }

    test(
      'uses fast metadata validation on warm launch and full validation on mtime/recovery/replacement/corruption',
      () async {
        final (dbFile, manifest) = await createInstalledDb();
        final repo1 = CooccurrenceSqliteRepository(databaseFactoryFfiNoIsolate);
        addTearDown(repo1.close);

        // First open: no fingerprint yet -> full validation.
        final db1 = await repo1.validateAndOpen(dbFile, manifest);
        await repo1.replaceWith(db1);
        expect(repo1.debugFullValidationCount, 1);
        expect(repo1.debugFastValidationCount, 0);
        expect(await File('${dbFile.path}.validated.json').exists(), isTrue);
        await repo1.close();

        // Warm launch with unchanged file -> fast validation skips SHA-256/quick_check/COUNT(*).
        final repo2 = CooccurrenceSqliteRepository(databaseFactoryFfiNoIsolate);
        addTearDown(repo2.close);
        final db2 = await repo2.validateAndOpen(dbFile, manifest);
        await repo2.replaceWith(db2);
        expect(repo2.debugFullValidationCount, 0);
        expect(repo2.debugFastValidationCount, 1);
        expect(await repo2.queryPairCooccurrence('alpha', 'beta'), 42);
        await repo2.close();

        // Presence of .backup (recovery) -> forces full validation.
        final backupFile = File('${dbFile.path}.backup');
        await backupFile.writeAsString('backup');
        final repo3 = CooccurrenceSqliteRepository(databaseFactoryFfiNoIsolate);
        addTearDown(repo3.close);
        final db3 = await repo3.validateAndOpen(dbFile, manifest);
        await db3.close();
        expect(repo3.debugFullValidationCount, 1);
        expect(repo3.debugFastValidationCount, 0);
        await backupFile.delete();

        // mtime change -> forces full validation and refreshes fingerprint.
        final stat = await dbFile.stat();
        await dbFile.setLastModified(
          stat.modified.add(const Duration(seconds: 3)),
        );
        final repo4 = CooccurrenceSqliteRepository(databaseFactoryFfiNoIsolate);
        addTearDown(repo4.close);
        final db4 = await repo4.validateAndOpen(dbFile, manifest);
        await db4.close();
        expect(repo4.debugFullValidationCount, 1);
        expect(repo4.debugFastValidationCount, 0);

        // Replacement inside switchDatabase -> forces full validation.
        final repo5 = CooccurrenceSqliteRepository(databaseFactoryFfiNoIsolate);
        addTearDown(repo5.close);
        await repo5.switchDatabase(() => repo5.validateAndOpen(dbFile, manifest));
        expect(repo5.debugFullValidationCount, 1);
        expect(repo5.debugFastValidationCount, 0);

        // Deleting database inside switchDatabase cleans up .validated.json.
        await repo5.switchDatabase(() async {
          await dbFile.delete();
          return null;
        });
        expect(await File('${dbFile.path}.validated.json').exists(), isFalse);
      },
    );

    test(
      'corrupted header with stale fingerprint falls back to full validation and fails',
      () async {
        final (dbFile, manifest) = await createInstalledDb();
        final repo = CooccurrenceSqliteRepository(databaseFactoryFfiNoIsolate);
        addTearDown(repo.close);

        final db = await repo.validateAndOpen(dbFile, manifest);
        await db.close();
        expect(await File('${dbFile.path}.validated.json').exists(), isTrue);

        // Corrupt SQLite header while preserving exact size & original mtime.
        final originalMtime = (await dbFile.stat()).modified;
        final bytes = await dbFile.readAsBytes();
        bytes[0] ^= 0xff;
        await dbFile.writeAsBytes(bytes, flush: true);
        await dbFile.setLastModified(originalMtime);

        await expectLater(
          repo.validateAndOpen(dbFile, manifest),
          throwsA(isA<FormatException>()),
        );
        expect(await File('${dbFile.path}.validated.json').exists(), isFalse);
      },
    );
  });
}
