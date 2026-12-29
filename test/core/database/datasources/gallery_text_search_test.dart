import 'dart:async';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_fts_index.dart';
import 'package:nai_launcher/core/database/datasources/gallery_schema.dart';
import 'package:nai_launcher/core/database/datasources/gallery_tables.dart';
import 'package:nai_launcher/core/database/datasources/gallery_text_search.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/core/utils/tag_normalizer.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late _HoldableGateway gateway;
  late GalleryStoreContext context;
  late GalleryImageRepository images;
  late GalleryMetadataRepository metadata;
  late GalleryTextSearch search;

  setUpAll(() async {
    sqfliteFfiInit();
    await AppLogger.initialize(isTestEnvironment: true);
  });

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    gateway = _HoldableGateway(db);
    context = GalleryStoreContext();
    final ftsIndex = GalleryFtsIndex(gateway: gateway, context: context);
    await GallerySchema(
      gateway: gateway,
      context: context,
      ftsIndex: ftsIndex,
    ).initialize();
    images = SqliteGalleryImageRepository(gateway: gateway, context: context);
    metadata = SqliteGalleryMetadataRepository(
      gateway: gateway,
      context: context,
      images: images,
      ftsIndex: ftsIndex,
    );
    search = GalleryTextSearch(
      gateway: gateway,
      context: context,
      ftsIndex: ftsIndex,
    );
    gateway.started.clear();
  });

  tearDown(() => db.close());

  var minutes = 0;
  Future<int> addImage(String name, [NaiImageMetadata? parsed]) async {
    final modifiedAt = DateTime.utc(2026).add(Duration(minutes: minutes++));
    final id = await images.upsertImage(
      filePath: '/gallery/$name.png',
      fileName: '$name.png',
      fileSize: 1,
      createdAt: modifiedAt,
      modifiedAt: modifiedAt,
    );
    if (parsed != null) await metadata.upsertMetadata(id, parsed);
    return id;
  }

  Future<void> dropFromIndex(int imageId) => db.rawDelete(
    'DELETE FROM ${GalleryTables.ftsIndex} WHERE rowid = ?',
    [imageId],
  );

  test(
    'metadata text matches exactly what each stored field contains',
    () async {
      final random = Random(20261229);
      String text(String alphabet, int maxLength) => String.fromCharCodes([
        for (var i = random.nextInt(maxLength + 1); i > 0; i--)
          alphabet.codeUnitAt(random.nextInt(alphabet.length)),
      ]);

      const fieldAlphabet = 'aAb _ _%\\,é蓝';
      final stored = <int, List<String>>{};
      for (var i = 0; i < 160; i++) {
        final parsed = NaiImageMetadata(
          prompt: text(fieldAlphabet, 7),
          negativePrompt: text(fieldAlphabet, 5),
          characterPrompts: [text(fieldAlphabet, 4)],
          model: text(fieldAlphabet, 3),
          version: text(fieldAlphabet, 3),
        );
        final id = await addImage('$i', parsed);
        if (i % 5 == 0) await dropFromIndex(id);
        stored[id] = [
          SqliteGalleryMetadataRepository.fullPromptTextOf(parsed),
          parsed.prompt,
          parsed.negativePrompt,
          parsed.model!,
          parsed.version!,
        ];
      }

      final terms = {for (var i = 0; i < 400; i++) text('ab__%\\é蓝', 4)}
        ..remove('');
      expect(terms.where((term) => term.startsWith('_')), isNotEmpty);
      expect(terms.where((term) => term.endsWith('__')), isNotEmpty);
      for (final term in terms) {
        final folded = TagNormalizer.toDisplay(term);
        expect(
          await search.searchByMetadataText(term, limit: 1000),
          [
            for (final MapEntry(key: id, value: fields) in stored.entries)
              if (fields.any(
                (field) => TagNormalizer.toDisplay(
                  _lowerAscii(field),
                ).contains(folded),
              ))
                id,
          ].reversed,
          reason: 'term "$term"',
        );
      }
    },
  );

  test(
    'images missing from the index are searched by their metadata',
    () async {
      const parsed = NaiImageMetadata(prompt: 'silver_hair, sitting');
      final indexed = await addImage('indexed', parsed);
      final missing = await addImage('missing', parsed);
      await addImage('without metadata');
      await dropFromIndex(missing);

      expect(await search.searchByMetadataText('silver_hair', limit: 10), [
        missing,
        indexed,
      ]);
      expect(
        await search.searchByDelimitedTextSegments([
          'silver hair',
          'sitting',
        ], limit: 10),
        [missing, indexed],
      );
    },
  );

  test('blank edges trimmed inside the combined text still match', () async {
    final trimmed = await addImage(
      'trimmed',
      const NaiImageMetadata(
        prompt: ' solo',
        negativePrompt: '  hair  ',
        model: 'nai',
      ),
    );
    await addImage(
      'plain',
      const NaiImageMetadata(
        prompt: 'solo',
        negativePrompt: 'hair',
        model: 'nai',
      ),
    );

    for (final term in ['_solo', '__hair', 'hair__', '__hair__']) {
      expect(await search.searchByMetadataText(term, limit: 10), [
        trimmed,
      ], reason: 'term "$term"');
    }
  });

  group('delimited segments', () {
    test('match one spelling at a time in the prompt, name or path', () async {
      final spaced = await addImage(
        'spaced',
        const NaiImageMetadata(prompt: 'Long Blonde Hair'),
      );
      final underscored = await addImage(
        'underscored',
        const NaiImageMetadata(prompt: 'long_blonde_hair'),
      );
      await addImage(
        'mixed',
        const NaiImageMetadata(prompt: 'long_blonde hair'),
      );
      await addImage(
        'other',
        const NaiImageMetadata(prompt: 'long-blonde-hair'),
      );
      final named = await addImage('long blonde hair 100%');

      Future<List<int>> find(List<String> segments) =>
          search.searchByDelimitedTextSegments(segments, limit: 10);

      expect(await find(['long blonde hair']), [named, underscored, spaced]);
      expect(await find(['long blonde hair', '100%']), [named]);
      expect(await find(['100%', 'gallery']), [named]);
      expect(await find(['100%', 'spaced']), isEmpty);
    });

    test('stay within the candidate paths and keep the newest first', () async {
      const parsed = NaiImageMetadata(prompt: 'solo');
      final ids = [
        for (final name in ['a', 'b', 'c']) await addImage(name, parsed),
      ];

      Future<List<int>> find(List<String>? paths, {int limit = 10}) =>
          search.searchByDelimitedTextSegments(
            ['solo'],
            limit: limit,
            candidatePaths: paths,
          );

      expect(await find(null), ids.reversed);
      expect(
        await find(['/gallery/a.png', '/gallery/c.png', '/gallery/a.png']),
        [ids[2], ids[0]],
      );
      expect(await find(['/gallery/a.png', '/gallery/c.png'], limit: 1), [
        ids[2],
      ]);
      expect(await find(['/gallery/missing.png']), isEmpty);
      expect(await find(const []), isEmpty);
    });
  });

  group('cancellation', () {
    test(
      'drops queued searches and the remaining steps of a running one',
      () async {
        await addImage('kimono', const NaiImageMetadata(prompt: 'kimono'));
        gateway
          ..started.clear()
          ..hold();

        final cancelled = <String>{};
        Future<Set<int>> type(String query) => search.searchAnyTerm(
          query,
          limit: 10,
          isCancelled: () => cancelled.contains(query),
        );

        final first = type('k');
        await pumpEventQueue();
        final second = type('kim');
        final delimited = search.searchByDelimitedTextSegments(
          ['kimono'],
          limit: 10,
          isCancelled: () => true,
        );
        final last = type('kimono');
        cancelled.addAll({'k', 'kim'});
        gateway.release();

        expect(await first, hasLength(1));
        expect(await second, isEmpty);
        expect(await delimited, isEmpty);
        expect(await last, hasLength(1));
        expect(gateway.started, [
          'searchFullText',
          'searchFullText',
          'searchByFileName',
          'searchByMetadataText',
        ]);
      },
    );

    test('does not cache the empty result of a cancelled search', () async {
      final id = await addImage('a', const NaiImageMetadata(prompt: 'kimono'));

      expect(
        await search.searchByMetadataText(
          'kimono',
          limit: 10,
          isCancelled: () => true,
        ),
        isEmpty,
      );
      expect(await search.searchByMetadataText('kimono', limit: 10), [id]);
    });
  });

  test('path lookup skips deleted images', () async {
    final kept = await addImage('kept');
    final deleted = await addImage('deleted');
    await images.markAsDeleted('/gallery/deleted.png');

    expect(await images.getFilePathsByIds([kept, deleted, 9999]), [
      '/gallery/kept.png',
    ]);
    expect(await images.getFilePathsByIds(const []), isEmpty);
  });
}

// SQLite 的 LIKE 只对 ASCII 字母不区分大小写
String _lowerAscii(String text) =>
    text.replaceAllMapped(RegExp('[A-Z]'), (match) => match[0]!.toLowerCase());

/// 直接在同一连接上执行并记下操作名；[hold] 之后的操作等到 [release] 才返回。
class _HoldableGateway implements GalleryDatabaseGateway {
  _HoldableGateway(this.db);

  final Database db;
  final started = <String>[];
  Completer<void>? _held;

  void hold() => _held = Completer<void>();

  void release() {
    _held?.complete();
    _held = null;
  }

  @override
  Future<T> execute<T>(
    String operationName,
    Future<T> Function(Database db) operation, {
    Duration? timeout,
    int? maxRetries,
  }) async {
    started.add(operationName);
    await _held?.future;
    return operation(db);
  }
}
