import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/data/models/gallery/gallery_category.dart';
import 'package:nai_launcher/data/repositories/gallery_category_repository.dart';
import 'package:path/path.dart' as p;

import '../../helpers/gallery_database_sandbox.dart';

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_category_move_index_');
  late GalleryDataSource dataSource;
  late Directory gallery;

  setUp(() async {
    dataSource = sandbox.dataSource;
    gallery = await Directory(p.join(sandbox.root.path, 'gallery')).create();
    final settings = await Hive.openBox(StorageKeys.settingsBox);
    await settings.put(StorageKeys.imageSavePath, gallery.path);
  });

  Future<int> index(String path) => dataSource.upsertImage(
    filePath: path,
    fileName: p.basename(path),
    fileSize: 1,
    createdAt: DateTime(2026),
    modifiedAt: DateTime(2026),
  );

  for (final deleted in [true, false]) {
    test('移到分类里曾有同名图的路径时保留收藏（旧记录${deleted ? '已' : '未'}标记删除）', () async {
      final image = await File(p.join(gallery.path, 'a.png')).create();
      final id = await index(image.path);
      await dataSource.toggleFavorite(id);
      final target = p.join(gallery.path, 'folder', 'a.png');
      await index(target);
      if (deleted) await dataSource.markAsDeleted(target);

      final moved = await GalleryCategoryRepository.instance
          .moveImageToCategory(
            image.path,
            GalleryCategory.create(name: 'folder', folderPath: 'folder'),
          );

      expect(moved, target);
      expect(await dataSource.getImageIdByPath(target), id);
      expect(await dataSource.isFavorite(id), isTrue);
    });
  }
}
