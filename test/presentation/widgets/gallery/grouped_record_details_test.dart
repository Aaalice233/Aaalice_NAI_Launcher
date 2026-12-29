import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cache/gallery_aspect_ratio_cache.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/presentation/widgets/gallery/grouped_gallery_card.dart';
import 'package:nai_launcher/presentation/widgets/gallery/grouped_record_details.dart';

LocalImageRecord _summary(
  String path, {
  int size = 1,
  bool isFavorite = false,
  MetadataStatus status = MetadataStatus.none,
}) => LocalImageRecord(
  path: path,
  size: size,
  modifiedAt: DateTime(2026),
  isFavorite: isFavorite,
  metadata: const NaiImageMetadata(width: 100, height: 200),
  metadataStatus: status,
);

LocalImageRecord _full(String path) => _summary(path).copyWith(
  metadata: NaiImageMetadata(prompt: 'prompt of $path', seed: 1),
  metadataStatus: MetadataStatus.success,
  tags: const ['tag'],
);

void main() {
  setUpAll(() => AppLogger.initialize(isTestEnvironment: true));

  group('GroupedRecordDetails', () {
    test('同一帧挂载的卡片合成一次读取', () async {
      final batches = <List<String>>[];
      final details = GroupedRecordDetails(
        load: (paths) async {
          batches.add(paths);
          return paths.map(_full).toList();
        },
      );

      final results = await Future.wait([
        for (final path in ['a', 'b', 'c']) details.resolve(_summary(path)),
      ]);

      expect(batches, [
        ['a', 'b', 'c'],
      ]);
      expect(results.map((record) => record?.metadata?.prompt), [
        'prompt of a',
        'prompt of b',
        'prompt of c',
      ]);
    });

    test('读取期间积压的请求合并到下一批，已取消的不再读取', () async {
      final batches = <List<String>>[];
      final gates = <Completer<void>>[];
      final details = GroupedRecordDetails(
        load: (paths) async {
          batches.add(paths);
          final gate = Completer<void>();
          gates.add(gate);
          await gate.future;
          return paths.map(_full).toList();
        },
      );
      final first = details.resolve(_summary('a'));
      await pumpEventQueue();
      final scrolledPast = _summary('b');
      final cancelled = details.resolve(scrolledPast);
      final kept = [
        details.resolve(_summary('c')),
        details.resolve(_summary('d')),
      ];
      details.cancel(scrolledPast);

      expect(await cancelled, isNull);
      gates.single.complete();
      expect((await first)?.path, 'a');
      await pumpEventQueue();
      gates.last.complete();

      expect((await Future.wait(kept)).map((record) => record?.path), [
        'c',
        'd',
      ]);
      expect(batches, [
        ['a'],
        ['c', 'd'],
      ]);
    });

    test('读过的摘要直接复用，列表重载后的新实例重新读取', () async {
      final batches = <List<String>>[];
      final details = GroupedRecordDetails(
        load: (paths) async {
          batches.add(paths);
          return paths.map(_full).toList();
        },
      );
      final summary = _summary('a');
      await details.resolve(summary);
      await details.resolve(summary);
      expect(batches, hasLength(1));

      await details.resolve(_summary('a'));
      expect(batches, hasLength(2));
    });

    test('内容相同的两份摘要各自拿到结果', () async {
      final details = GroupedRecordDetails(
        load: (paths) async => paths.map(_full).toList(),
      );

      final results = await Future.wait([
        details.resolve(_summary('a')),
        details.resolve(_summary('a')),
      ]).timeout(const Duration(seconds: 1));

      expect(results.map((record) => record?.path), ['a', 'a']);
    });

    test('只保留最近使用的若干条完整记录', () async {
      final batches = <List<String>>[];
      final details = GroupedRecordDetails(
        capacity: 2,
        load: (paths) async {
          batches.add(paths);
          return paths.map(_full).toList();
        },
      );
      final [a, b, c] = ['a', 'b', 'c'].map(_summary).toList();
      await details.resolve(a);
      await details.resolve(b);
      await details.resolve(a);
      await details.resolve(c);
      batches.clear();

      await details.resolve(a);
      expect(batches, isEmpty);
      await details.resolve(b);
      expect(batches, [
        ['b'],
      ]);
    });

    test('读取失败不留缓存，下次重新读取', () async {
      var fail = true;
      final details = GroupedRecordDetails(
        load: (paths) async {
          if (fail) throw StateError('database busy');
          return paths.map(_full).toList();
        },
      );
      final summary = _summary('a');
      expect(await details.resolve(summary), isNull);

      fail = false;
      expect((await details.resolve(summary))?.path, 'a');
    });

    test('索引里有元数据却没读到时不当成没有，下次重新读取', () async {
      var databaseBusy = true;
      final details = GroupedRecordDetails(
        load: (paths) async => [
          for (final path in paths)
            databaseBusy
                ? _full(path).copyWith(
                    metadata: null,
                    metadataStatus: MetadataStatus.none,
                  )
                : _full(path),
        ],
      );
      final summary = _summary('a', status: MetadataStatus.success);
      expect((await details.resolve(summary))?.metadata, isNull);

      databaseBusy = false;
      expect((await details.resolve(summary))?.metadata?.seed, 1);
    });

    test('索引里本来就没有元数据的图只读一次', () async {
      var reads = 0;
      final details = GroupedRecordDetails(
        load: (paths) async {
          reads++;
          return [
            for (final path in paths) _full(path).copyWith(metadata: null),
          ];
        },
      );
      final summary = _summary('a', status: MetadataStatus.failed);

      await details.resolve(summary);
      await details.resolve(summary);

      expect(reads, 1);
    });

    test('合并后收藏以摘要为准，其余以完整记录为准', () {
      final summary = _summary('a', isFavorite: true);
      final details = _full(
        'a',
      ).copyWith(size: 99, modifiedAt: DateTime(2026, 2));

      final merged = GroupedRecordDetails.merge(summary, details);

      expect(merged, details.copyWith(isFavorite: true));
      expect(GroupedRecordDetails.merge(summary, null), same(summary));
    });
  });

  group('GroupedGalleryCard', () {
    final built = <(LocalImageRecord, double)>[];
    setUp(built.clear);

    Future<void> pumpCard(
      WidgetTester tester,
      LocalImageRecord record,
      GroupedRecordDetails details,
      GalleryAspectRatioCache aspectRatios,
    ) => tester.pumpWidget(
      GroupedGalleryCard(
        key: ValueKey(record.path),
        record: record,
        aspectRatios: aspectRatios,
        details: details,
        builder: (_, record, aspectRatio) {
          built.add((record, aspectRatio));
          return const SizedBox();
        },
      ),
    );

    testWidgets('先用摘要显示，读到完整记录后补上元数据且比例不变', (tester) async {
      final gate = Completer<void>();
      final details = GroupedRecordDetails(
        load: (paths) async {
          await gate.future;
          return paths.map(_full).toList();
        },
      );
      final aspectRatios = GalleryAspectRatioCache(
        readFile: (_) => fail('摘要已有尺寸，不该读文件'),
      );

      await pumpCard(
        tester,
        _summary('a', isFavorite: true),
        details,
        aspectRatios,
      );
      expect(built.single.$1.isFavorite, isTrue);
      expect(built.single.$1.hasMetadata, isFalse);
      expect(built.single.$2, 0.5);

      gate.complete();
      await tester.pump();
      await tester.pump();
      expect(built, hasLength(2));
      expect(built.last.$1.metadata?.prompt, 'prompt of a');
      expect(built.last.$1.isFavorite, isTrue);
      expect(built.last.$2, 0.5);
    });

    testWidgets('切换收藏立刻生效，重新读取期间不丢已有元数据', (tester) async {
      var gate = Completer<void>()..complete();
      final details = GroupedRecordDetails(
        load: (paths) async {
          await gate.future;
          return paths.map(_full).toList();
        },
      );
      final aspectRatios = GalleryAspectRatioCache();
      final summary = _summary('a');
      await pumpCard(tester, summary, details, aspectRatios);
      await tester.pump();
      await tester.pump();
      gate = Completer<void>();

      await pumpCard(
        tester,
        summary.copyWith(isFavorite: true),
        details,
        aspectRatios,
      );

      expect(built.last.$1.isFavorite, isTrue);
      expect(built.last.$1.metadata?.prompt, 'prompt of a');
    });

    testWidgets('图片换了内容后不再套用旧的完整记录', (tester) async {
      var gate = Completer<void>()..complete();
      final details = GroupedRecordDetails(
        load: (paths) async {
          await gate.future;
          return paths.map(_full).toList();
        },
      );
      final aspectRatios = GalleryAspectRatioCache();
      await pumpCard(tester, _summary('a'), details, aspectRatios);
      await tester.pump();
      await tester.pump();
      expect(built.last.$1.metadata?.prompt, 'prompt of a');
      gate = Completer<void>();

      await pumpCard(tester, _summary('a', size: 2), details, aspectRatios);

      expect(built.last.$1.size, 2);
      expect(built.last.$1.hasMetadata, isFalse);
    });

    testWidgets('卡片移除后迟到的结果不再触发重建', (tester) async {
      final gate = Completer<void>();
      final details = GroupedRecordDetails(
        load: (paths) async {
          await gate.future;
          return paths.map(_full).toList();
        },
      );
      await pumpCard(tester, _summary('a'), details, GalleryAspectRatioCache());
      await tester.pumpWidget(const SizedBox());

      gate.complete();
      await tester.pump();

      expect(built, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  });
}
