import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';

import '../../../helpers/gallery_database_sandbox.dart';

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_image_relocation_');
  late GalleryDataSource dataSource;

  setUp(() => dataSource = sandbox.dataSource);

  Future<int> index(String name) => dataSource.upsertImage(
    filePath: 'gallery/$name',
    fileName: name,
    fileSize: 1,
    createdAt: DateTime(2026),
    modifiedAt: DateTime(2026),
  );

  Future<int?> idOf(String name) =>
      dataSource.getImageIdByPath('gallery/$name');

  test('已标记删除的记录改路径后恢复可见，文件名一起更新', () async {
    final id = await index('a.png');
    await dataSource.toggleFavorite(id);
    await dataSource.markAsDeleted('gallery/a.png');

    await dataSource.relocateImages([
      (imageId: id, filePath: 'gallery/folder/b.png'),
    ]);

    expect(await idOf('folder/b.png'), id);
    expect((await dataSource.getImageById(id))?.fileName, 'b.png');
    expect(await dataSource.isFavorite(id), isTrue);
  });

  for (final deleted in [true, false]) {
    test('新路径上${deleted ? '已标记删除' : '仍有效'}的旧记录连同收藏、标签和相簿成员一起删除', () async {
      final id = await index('a.png');
      final staleId = await index('b.png');
      final albumId = await dataSource.albums.createAlbum(name: '相簿');
      await dataSource.albums.addImagesToAlbum(albumId, [id, staleId]);
      await dataSource.toggleFavorite(staleId);
      await dataSource.addTag(staleId, '旧标签');
      // 缓存里也不能留下旧记录
      expect(await dataSource.getImageById(staleId), isNotNull);
      if (deleted) await dataSource.markAsDeleted('gallery/b.png');

      await dataSource.relocateImages([
        (imageId: id, filePath: 'gallery/b.png'),
      ]);

      expect(await idOf('b.png'), id);
      expect(await dataSource.getImageById(staleId), isNull);
      expect(await dataSource.isFavorite(staleId), isFalse);
      expect(await dataSource.getImageTags(staleId), isEmpty);
      expect(await dataSource.albums.getAlbumImageIdsWithDescendants(albumId), {
        id,
      });
      expect(await dataSource.countImages(includeDeleted: true), 1);
    });
  }

  test('按顺序腾出位置的连号改名在同一批里完成', () async {
    final ids = [
      for (final name in ['1.png', '2.png', '3.png']) await index(name),
    ];

    await dataSource.relocateImages([
      (imageId: ids[2], filePath: 'gallery/4.png'),
      (imageId: ids[1], filePath: 'gallery/3.png'),
      (imageId: ids[0], filePath: 'gallery/2.png'),
    ]);

    expect(
      [
        for (final name in ['1.png', '2.png', '3.png', '4.png'])
          await idOf(name),
      ],
      [null, ...ids],
    );
  });
}
