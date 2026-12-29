import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/base_data_source.dart';
import 'package:nai_launcher/core/database/datasources/gallery_tables.dart';
import 'package:nai_launcher/data/models/gallery/local_image_record.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_query.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_repository.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/gallery_database_sandbox.dart';

void main() {
  final sandbox = useGalleryDatabaseSandbox('local_gallery_summaries_');
  late LocalGalleryRepository repository;
  late LocalGalleryQuery query;

  setUp(() {
    repository = LocalGalleryRepository(dataSource: sandbox.dataSource);
    query = LocalGalleryQuery(
      repository: repository,
      filterService: GalleryFilterService(
        sandbox.dataSource,
        getRootPath: () async => sandbox.root.path,
      ),
    );
  });

  Future<File> writeFile(String name, {int bytes = 8}) => File(
    p.join(sandbox.root.path, name),
  ).writeAsBytes(List.filled(bytes, 1), flush: true);

  Future<int> index(File file, {NaiImageMetadata? metadata}) async {
    final stat = await file.stat();
    return sandbox.dataSource.upsertImageWithMetadata(
      filePath: file.path,
      fileName: p.basename(file.path),
      fileSize: stat.size,
      createdAt: stat.modified,
      modifiedAt: stat.modified,
      metadata: metadata,
      statusWithoutMetadata: MetadataStatus.failed,
      lastScannedAt: DateTime(2026),
    );
  }

  const parsed = NaiImageMetadata(
    prompt: '1girl',
    seed: 7,
    width: 832,
    height: 1216,
    rawJson: '{"prompt":"1girl"}',
  );

  group('摘要', () {
    test('保持请求顺序，带尺寸与收藏，不带提示词和原始 JSON', () async {
      final favorite = await writeFile('favorite.png', bytes: 10);
      final plain = await writeFile('plain.png', bytes: 20);
      final id = await index(favorite, metadata: parsed);
      await index(plain);
      await sandbox.dataSource.toggleFavorite(id);

      final summaries = await repository.loadSummaries([plain, favorite]);

      expect(summaries.map((record) => record.path), [
        plain.path,
        favorite.path,
      ]);
      expect(summaries.map((record) => record.size), [20, 10]);
      expect(summaries.map((record) => record.isFavorite), [false, true]);
      expect(summaries.first.metadata, isNull);
      final metadata = summaries.last.metadata!;
      expect((metadata.width, metadata.height), (832, 1216));
      expect(metadata.hasData, isFalse);
      expect(metadata.rawJson, isNull);
      expect(summaries.last.modifiedAt, (await favorite.stat()).modified);
    });

    test('还没入库的图从磁盘取属性，已经不在的不进列表', () async {
      final unindexed = await writeFile('new.png', bytes: 33);
      final gone = File(p.join(sandbox.root.path, 'gone.png'));

      final summaries = await repository.loadSummaries([gone, unindexed]);

      expect(summaries.single.path, unindexed.path);
      expect(summaries.single.size, 33);
      expect(summaries.single.isFavorite, isFalse);
    });

    test('已标记删除的记录不再提供收藏状态', () async {
      final file = await writeFile('deleted.png');
      final id = await index(file, metadata: parsed);
      await sandbox.dataSource.toggleFavorite(id);
      await sandbox.dataSource.markAsDeleted(file.path);

      expect(await sandbox.dataSource.getImageSummaries(), isEmpty);
      final summary = (await repository.loadSummaries([file])).single;
      expect(summary.isFavorite, isFalse);
      expect(summary.metadata, isNull);
    });
  });

  group('摘要的大小和修改时间', () {
    // 索引停在旧内容，磁盘上已经换成新内容
    Future<File> writeEditedSinceIndexing(String name) async {
      final file = await writeFile(name, bytes: 10);
      await file.setLastModified(DateTime(2026, 1, 2));
      await index(file, metadata: parsed);
      await writeFile(name, bytes: 30);
      await file.setLastModified(DateTime(2026, 3, 4));
      return file;
    }

    test('索引落后于磁盘时按枚举读到的属性，尺寸仍来自索引', () async {
      final file = await writeEditedSinceIndexing('edited.png');
      await query.reloadFiles(sandbox.root.path);

      final summary = (await query.getFilteredSummaries()).single;

      expect(summary.path, file.path);
      expect(summary.size, 30);
      expect(summary.modifiedAt, DateTime(2026, 3, 4));
      expect(summary.metadata?.width, 832);
    });

    test('枚举过的图不再逐张读磁盘，之后才加入的图现读', () async {
      await writeFile('listed.png');
      await query.reloadFiles(sandbox.root.path);
      final added = await writeEditedSinceIndexing('added.png');
      query.addFirst(added);
      final statted = <String>[];

      final summaries = await IOOverrides.runZoned(
        query.getFilteredSummaries,
        stat: (path) {
          statted.add(path);
          return Zone.root.run(() => FileStat.stat(path));
        },
      );

      expect(statted, [added.path]);
      expect(summaries.map((record) => record.size), [30, 8]);
    });

    test('删掉后同名重建的图不沿用枚举时的属性', () async {
      final file = await writeFile('reused.png', bytes: 10);
      await query.reloadFiles(sandbox.root.path);
      query.removePaths([file.path]);
      await writeFile('reused.png', bytes: 30);
      query.addFirst(file);

      expect((await query.getFilteredSummaries()).single.size, 30);
    });

    test('整表替换后不沿用上一次枚举的属性', () async {
      final file = await writeFile('replaced.png', bytes: 10);
      await query.reloadFiles(sandbox.root.path);
      await writeFile('replaced.png', bytes: 30);
      query.replaceAll([file]);

      expect((await query.getFilteredSummaries()).single.size, 30);
    });
  });

  group('按路径读取', () {
    test('按请求顺序返回完整记录，略过已不存在的文件', () async {
      final a = await writeFile('a.png');
      final b = await writeFile('b.png');
      await index(a, metadata: parsed);
      await index(b, metadata: parsed.copyWith(seed: 8));
      query.replaceAll([a, b]);

      final records = await query.getRecordsByPaths([
        b.path,
        p.join(sandbox.root.path, 'gone.png'),
        a.path,
      ]);

      expect(records.map((record) => record.path), [b.path, a.path]);
      expect(records.map((record) => record.metadata?.seed), [8, 7]);
      expect(records.first.metadata?.rawJson, isNotNull);
    });

    test('分页仍保留文件已消失的卡片', () async {
      final gone = File(p.join(sandbox.root.path, 'gone.png'));
      query.replaceAll([gone]);

      expect((await query.getPage(0)).single.path, gone.path);
      expect(await query.getRecordsByPaths([gone.path]), isEmpty);
    });

    for (final table in [
      GalleryTables.images,
      GalleryTables.favorites,
      GalleryTables.tags,
      GalleryTables.metadata,
    ]) {
      test('$table 读不到时，默认仍返回文件，要求报错时抛出', () async {
        final file = await writeFile('a.png');
        await index(file, metadata: parsed);
        query.replaceAll([file]);
        await sandbox.breakTable(table);

        await expectLater(
          query.getRecordsByPaths([file.path], failOnError: true),
          throwsA(isA<DataSourceOperationException>()),
        );
        final records = await query.getRecordsByPaths([file.path]);
        expect(records.single.path, file.path);
      });
    }
  });

  group('路径查找跟随列表变化', () {
    File tracked(String name) => File(p.join(sandbox.root.path, name));

    test('新增、移除、整表替换和清空后都不返回旧结果', () {
      final a = tracked('a.png');
      final b = tracked('b.png');
      query.replaceAll([a]);
      expect(query.containsPath(a.path), isTrue);
      expect(query.containsPath(b.path), isFalse);

      query.addFirst(b);
      expect(query.containsPath(b.path), isTrue);
      expect(query.allFiles, [b, a]);

      query.removePaths([a.path]);
      expect(query.containsPath(a.path), isFalse);
      expect(query.containsPath(b.path), isTrue);

      query.replaceAll([a]);
      expect(query.containsPath(a.path), isTrue);
      expect(query.containsPath(b.path), isFalse);

      query.clear();
      expect(query.containsPath(a.path), isFalse);
    });

    test('分隔符、大小写和长路径前缀不同时返回列表里的写法', () {
      final file = tracked('Mixed.png');
      query.replaceAll([file]);

      for (final alias in [
        file.path.replaceAll(r'\', '/'),
        file.path.toUpperCase(),
        r'\\?\' + file.path,
      ]) {
        expect(query.resolveTrackedPath(alias), file.path, reason: alias);
      }
    }, skip: Platform.isWindows ? false : '只有 Windows 路径有这些别名');

    test('不在列表里的路径原样返回', () {
      query.replaceAll([tracked('a.png')]);
      final other = tracked('other.png').path;
      expect(query.resolveTrackedPath(other), other);
    });
  });
}
