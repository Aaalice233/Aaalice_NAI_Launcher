import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/data/models/gallery/nai_image_metadata.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';

import '../../../helpers/gallery_database_sandbox.dart';

// SQLite 单条语句最多绑定 32,766 个变量
const _imageCount = 33000;

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_variable_limit_');

  // 修改时间与入库顺序错开，排序依赖编号顺序时断言会失败
  DateTime modifiedAtOf(int index) =>
      DateTime.utc(2026).add(Duration(seconds: index * 7919 % _imageCount));

  Future<List<int>> seedImages({required String namePrefix}) async {
    final indexedAt = DateTime.utc(2026);
    return sandbox.dataSource.batchUpsertImages([
      for (var i = 0; i < _imageCount; i++)
        GalleryImageRecord(
          filePath: '/gallery/${namePrefix}_$i.png',
          fileName: '${namePrefix}_$i.png',
          fileSize: 1000 + i,
          createdAt: indexedAt,
          modifiedAt: modifiedAtOf(i),
          indexedAt: indexedAt,
          dateYmd: 20260101,
        ),
    ], batchSize: _imageCount);
  }

  Future<int> seedImage(String name, {String? prompt}) async {
    final modifiedAt = DateTime.utc(2027);
    final id = await sandbox.dataSource.upsertImage(
      filePath: '/gallery/$name.png',
      fileName: '$name.png',
      fileSize: 1,
      createdAt: modifiedAt,
      modifiedAt: modifiedAt,
    );
    if (prompt != null) {
      await sandbox.dataSource.upsertMetadata(
        id,
        NaiImageMetadata(prompt: prompt, negativePrompt: '', seed: id),
      );
    }
    return id;
  }

  test('text search keeps every match, the order and the limit', () async {
    final dataSource = sandbox.dataSource;
    final ids = await seedImages(namePrefix: 'common');
    final promptMatch = await seedImage('prompt_only', prompt: 'common, solo');
    await seedImage('unrelated', prompt: 'landscape');

    final newestFirst = List.generate(_imageCount, (index) => index)
      ..sort((a, b) => modifiedAtOf(b).compareTo(modifiedAtOf(a)));
    final expected = [promptMatch, for (final i in newestFirst) ids[i]];

    expect(
      await dataSource.advancedSearch(textQuery: 'common', limit: 40000),
      expected,
    );
    expect(
      await dataSource.advancedSearch(textQuery: 'common', limit: 20000),
      expected.take(20000),
    );
    expect(
      await dataSource.advancedSearch(
        textQuery: 'common',
        minFileSize: 1000 + _imageCount - 5,
        limit: 40000,
      ),
      [
        for (final i in newestFirst)
          if (i >= _imageCount - 5) ids[i],
      ],
    );

    final files = [
      File('/gallery/unrelated.png'),
      for (var i = 0; i < _imageCount; i++) File('/gallery/common_$i.png'),
      File('/gallery/prompt_only.png'),
    ];
    final result = await GalleryFilterService(
      dataSource,
    ).applyFilters(files, const FilterCriteria(searchQuery: 'common'));
    expect(
      result.files.map((file) => file.path),
      files.skip(1).map((file) => file.path),
    );
  });

  test('an album accepts more images than a statement can bind', () async {
    final albums = sandbox.dataSource.albums;
    final ids = await seedImages(namePrefix: 'member');
    final parentId = await albums.createAlbum(name: 'parent');
    final albumId = await albums.createAlbum(name: 'child', parentId: parentId);
    expect(await albums.addImagesToAlbum(albumId, ids.take(3).toList()), 3);

    expect(await albums.addImagesToAlbum(albumId, ids), _imageCount - 3);
    expect(await albums.addImagesToAlbum(albumId, ids), 0);

    // 集合匹配器逐对比较，三万多个元素要半分钟，排序后按列表比较
    final memberIds = await albums.getAlbumImageIdsWithDescendants(parentId);
    expect(memberIds.toList()..sort(), [...ids]..sort());
    final memberPaths = await albums.getAlbumFilePathsWithDescendants(parentId);
    expect(
      memberPaths..sort(),
      [for (var i = 0; i < _imageCount; i++) '/gallery/member_$i.png']..sort(),
    );
  });
}
