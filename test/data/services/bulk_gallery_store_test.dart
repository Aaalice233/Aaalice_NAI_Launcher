import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/datasources/gallery_tables.dart';
import 'package:nai_launcher/data/services/bulk_gallery_store.dart';
import 'package:nai_launcher/data/services/bulk_image_state_service.dart';
import 'package:path/path.dart' as p;

import '../../helpers/gallery_database_sandbox.dart';

/// 读取原状态期间一张表不可用，写入前已恢复。
class _InterruptedStore extends GalleryDataSourceBulkStore {
  _InterruptedStore(this._sandbox, this._table) : super(_sandbox.dataSource);

  final GalleryDatabaseSandbox _sandbox;
  final String _table;

  Future<T> _interrupted<T>(Future<T> Function() read) async {
    await _sandbox.breakTable(_table);
    try {
      return await read();
    } finally {
      await _sandbox.restoreTable(_table);
    }
  }

  @override
  Future<Map<String, int?>> getImageIdsByPaths(List<String> filePaths) =>
      _interrupted(() => super.getImageIdsByPaths(filePaths));

  @override
  Future<Map<int, List<String>>> getTagsByImageIds(List<int> imageIds) =>
      _interrupted(() => super.getTagsByImageIds(imageIds));

  @override
  Future<Map<int, bool>> getFavoritesByImageIds(List<int> imageIds) =>
      _interrupted(() => super.getFavoritesByImageIds(imageIds));
}

void main() {
  final sandbox = useGalleryDatabaseSandbox('bulk_gallery_store_');
  late String path;
  late int imageId;

  setUp(() async {
    final file = File(p.join(sandbox.root.path, 'a.png'));
    await file.writeAsBytes([1]);
    path = file.path;
    imageId = await sandbox.dataSource.upsertImage(
      filePath: path,
      fileName: 'a.png',
      fileSize: 1,
      createdAt: DateTime(2026),
      modifiedAt: DateTime(2026),
    );
    await sandbox.dataSource.setImageTags(imageId, ['keep']);
    await sandbox.dataSource.toggleFavorite(imageId);
  });

  BulkImageStateService serviceInterruptedAt(String table) =>
      BulkImageStateService(_InterruptedStore(sandbox, table));

  test('读不到原标签时报告失败，不覆盖已有标签', () async {
    final outcome = await serviceInterruptedAt(
      GalleryTables.tags,
    ).editTags([path], tagsToAdd: const ['added'], tagsToRemove: const []);

    expect(outcome.result.failed, 1);
    expect(outcome.previous, isEmpty);
    expect(await sandbox.dataSource.getImageTags(imageId), ['keep']);
  });

  test('读不到收藏状态时报告失败，不取消收藏', () async {
    final outcome = await serviceInterruptedAt(
      GalleryTables.favorites,
    ).setFavorites([path], isFavorite: true);

    expect(outcome.result.failed, 1);
    expect(await sandbox.dataSource.getFavoritesByImageIds([imageId]), {
      imageId: true,
    });
  });

  test('读不到图片编号时重新登记后照常修改，原有标签和收藏都还在', () async {
    final outcome = await serviceInterruptedAt(
      GalleryTables.images,
    ).editTags([path], tagsToAdd: const ['added'], tagsToRemove: const []);

    expect(outcome.result.success, 1);
    expect(outcome.previous.single.tags, ['keep']);
    expect(
      await sandbox.dataSource.getImageTags(imageId),
      unorderedEquals(['keep', 'added']),
    );
    expect(await sandbox.dataSource.getFavoritesByImageIds([imageId]), {
      imageId: true,
    });
  });
}
