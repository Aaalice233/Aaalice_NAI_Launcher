import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/gallery/gallery_image_files.dart';
import 'package:nai_launcher/data/services/gallery/gallery_scan_coordinator.dart';
import 'package:nai_launcher/data/services/gallery/gallery_stream_scanner.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_query.dart';
import 'package:nai_launcher/data/services/gallery/local_gallery_repository.dart';
import 'package:nai_launcher/data/services/gallery/scan_state_manager.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/gallery_database_sandbox.dart';

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_coordinator_unread_');

  setUp(GalleryStreamScanner.resetInstance);
  tearDown(GalleryStreamScanner.resetInstance);

  test('刷新时读不了的目录里的记录不标记删除', () async {
    final dataSource = sandbox.dataSource;
    final gallery = Directory(p.join(sandbox.root.path, 'gallery'));
    final locked = await Directory(
      p.join(gallery.path, 'locked'),
    ).create(recursive: true);
    final settings = await Hive.openBox(StorageKeys.settingsBox);
    await settings.put(StorageKeys.imageSavePath, gallery.path);
    // 扫描结束后才打开会赶不上收尾时的关闭，一直占着临时目录
    await ScanStateManager.instance.initialize();
    final query = LocalGalleryQuery(
      repository: LocalGalleryRepository(
        dataSource: dataSource,
        images: GalleryImageFiles(
          listDirectory: (directory) => p.equals(directory.path, locked.path)
              ? Stream.error(FileSystemException('denied', directory.path))
              : directory.list(followLinks: false),
        ),
      ),
      filterService: GalleryFilterService(dataSource),
    );
    final coordinator = GalleryScanCoordinator(
      dataSource: dataSource,
      loadFiles: query.reloadFiles,
    );
    // 两个文件都不在磁盘上，区别只在所在目录是否读得了
    final hidden = p.join(locked.path, 'hidden.png');
    final gone = p.join(gallery.path, 'gone.png');
    for (final path in [hidden, gone]) {
      await dataSource.upsertImage(
        filePath: path,
        fileName: p.basename(path),
        fileSize: 1,
        createdAt: DateTime(2026),
        modifiedAt: DateTime(2026),
      );
    }

    await coordinator.refresh(
      scan: true,
      previousCount: 0,
      onFilesLoaded: (_) async {},
    );

    expect(await dataSource.getImageIdByPath(hidden), isNotNull);
    expect(await dataSource.getImageIdByPath(gone), isNull);
  });
}
