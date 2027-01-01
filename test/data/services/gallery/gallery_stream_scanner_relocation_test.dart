import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/data/services/gallery/gallery_image_files.dart';
import 'package:nai_launcher/data/services/gallery/gallery_stream_scanner.dart';
import 'package:nai_launcher/data/services/metadata/isolate_metadata_service.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/gallery_database_sandbox.dart';

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_scanner_relocation_');
  late GalleryDataSource dataSource;
  late IsolateMetadataService metadataService;
  late GalleryStreamScanner scanner;
  late Directory gallery;
  late Set<String> unreadable;
  late String albumId;
  var writtenImages = 0;

  setUp(() async {
    dataSource = sandbox.dataSource;
    gallery = await Directory(p.join(sandbox.root.path, 'gallery')).create();
    unreadable = {};
    albumId = await dataSource.albums.createAlbum(name: '相簿');
    metadataService = IsolateMetadataService.forTesting();
    scanner = GalleryStreamScanner.forTesting(
      dataSource: dataSource,
      metadataService: metadataService,
      images: GalleryImageFiles(
        listDirectory: (directory) => unreadable.contains(directory.path)
            ? Stream.error(FileSystemException('denied', directory.path))
            : directory.list(followLinks: false),
      ),
    );
  });

  tearDown(() async {
    await scanner.dispose();
    metadataService.dispose();
  });

  String pathOf(String name) => p.join(gallery.path, name);

  // 小图的字节数常常相同，每张图用不同的修改时间才有各自的签名
  Future<File> writePng(String path, {int size = 2}) async {
    final file = File(path);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(
      img.encodePng(img.Image(width: size, height: size)),
      flush: true,
    );
    await file.setLastModified(
      DateTime(2026).add(Duration(minutes: writtenImages++)),
    );
    return file;
  }

  // Windows 复制文件会保留修改时间，其他平台不会
  Future<File> copyKeepingTime(File file, String path) async {
    await File(path).parent.create(recursive: true);
    final copy = await file.copy(path);
    await copy.setLastModified(await file.lastModified());
    return copy;
  }

  Future<Map<String, FileProcessingStage>> scan({
    List<File>? files,
    Directory? root,
    void Function(String name)? afterFile,
  }) async {
    final stages = <String, FileProcessingStage>{};
    await scanner.startScanning(
      root ?? gallery,
      fileSnapshot: files,
      onFileProcessed: (result, _) {
        final name = p.basename(result.path);
        stages[name] = result.stage;
        afterFile?.call(name);
      },
    );
    return stages;
  }

  Future<int?> idOf(File file) => dataSource.getImageIdByPath(file.path);

  /// 收藏、打标签并加入相簿，返回图片编号。
  Future<int> curate(File file) async {
    final id = (await idOf(file))!;
    expect(await dataSource.toggleFavorite(id), isTrue);
    await dataSource.addTag(id, '标签');
    await dataSource.albums.addImagesToAlbum(albumId, [id]);
    return id;
  }

  Future<void> expectCurated(File file, int id) async {
    expect(await idOf(file), id, reason: '${file.path} 应沿用原来的编号');
    expect(await dataSource.isFavorite(id), isTrue);
    expect(await dataSource.getImageTags(id), ['标签']);
    expect(
      await dataSource.albums.getAlbumImageIdsWithDescendants(albumId),
      contains(id),
    );
  }

  Future<void> expectPlain(File file) async {
    final id = await idOf(file);
    expect(id, isNotNull, reason: '${file.path} 应已入库');
    expect(await dataSource.isFavorite(id!), isFalse);
    expect(await dataSource.getImageTags(id), isEmpty);
  }

  group('复制', () {
    test('副本先于原图扫描时，收藏、标签和相簿仍留在原图', () async {
      final original = await writePng(pathOf('a.png'));
      await scan();
      final id = await curate(original);
      final copy = await copyKeepingTime(original, pathOf('copy.png'));

      await scan(files: [copy, original]);

      await expectCurated(original, id);
      await expectPlain(copy);
    });

    test('原图没被列出来但仍在磁盘上时，收藏留在原图', () async {
      final original = await writePng(pathOf('a.png'));
      await scan();
      final id = await curate(original);
      final copy = await copyKeepingTime(original, pathOf('copy.png'));

      await scan(files: [copy]);

      await expectCurated(original, id);
      await expectPlain(copy);
    });

    test('同签名的两张图都已入库后，重扫全部跳过', () async {
      final original = await writePng(pathOf('a.png'));
      await copyKeepingTime(original, pathOf('copy.png'));
      await scan();

      expect((await scan()).values, everyElement(FileProcessingStage.skipped));
      expect((await scan()).values, everyElement(FileProcessingStage.skipped));
    });

    test('原图原地改过、备份保留旧内容时，收藏留在原图', () async {
      final original = await writePng(pathOf('a.png'));
      final removed = await writePng(pathOf('removed.png'));
      await scan();
      final id = await curate(original);
      final backup = await copyKeepingTime(original, pathOf('backup.png'));
      await writePng(original.path, size: 90);
      await removed.delete();

      await scan(files: [backup, original]);

      await expectCurated(original, id);
      await expectPlain(backup);
    });
  });

  group('移动与重命名', () {
    test('重命名后一轮扫描就接上，不重新解析', () async {
      final original = await writePng(pathOf('a.png'));
      final other = await writePng(pathOf('other.png'));
      await scan();
      final id = await curate(original);
      final renamed = await original.rename(pathOf('b.png'));

      final stages = await scan();

      await expectCurated(renamed, id);
      expect(await idOf(original), isNull);
      expect(await idOf(other), isNotNull);
      expect(stages.values, everyElement(FileProcessingStage.skipped));
      expect((await dataSource.getImageById(id))?.fileName, 'b.png');
    });

    test('文件夹改名后，同签名的图按文件名各归各位', () async {
      final folder = pathOf('old');
      final first = await writePng(p.join(folder, 'a.png'));
      final second = await copyKeepingTime(first, p.join(folder, 'b.png'));
      await scan();
      final id = await curate(first);
      final secondId = await idOf(second);
      await Directory(folder).rename(pathOf('new'));

      await scan();

      await expectCurated(File(p.join(pathOf('new'), 'a.png')), id);
      expect(await idOf(File(p.join(pathOf('new'), 'b.png'))), secondId);
    });

    test('分不清来自哪张同签名的图时按新图入库', () async {
      final first = await writePng(pathOf('a.png'));
      final second = await copyKeepingTime(first, pathOf('b.png'));
      await scan();
      final id = await curate(first);
      final secondId = await idOf(second);
      final moved = await first.rename(pathOf('c.png'));
      await second.delete();

      await scan();

      expect(await idOf(moved), isNot(anyOf(isNull, id, secondId)));
    });

    test('重命名后又复制一份时，同名的那张接上收藏', () async {
      final original = await writePng(pathOf('a.png'));
      await scan();
      final id = await curate(original);
      final copy = await copyKeepingTime(original, pathOf('copy.png'));
      await Directory(pathOf('sub')).create();
      final moved = await original.rename(p.join(pathOf('sub'), 'a.png'));

      await scan(files: [copy, moved]);

      await expectCurated(moved, id);
      await expectPlain(copy);
    });

    test('重命名到以前删过图的路径时接上收藏，旧图的收藏不留下', () async {
      final original = await writePng(pathOf('a.png'));
      final deleted = await writePng(pathOf('b.png'));
      await scan();
      final id = await curate(original);
      final deletedId = await curate(deleted);
      await deleted.delete();
      await scan();
      final renamed = await original.rename(deleted.path);

      await scan();

      await expectCurated(renamed, id);
      expect(await dataSource.isFavorite(deletedId), isFalse);
      expect(await dataSource.albums.getAlbumImageIdsWithDescendants(albumId), {
        id,
      });
    });

    test('重命名后的第一轮扫描中途取消，下一轮仍能接上', () async {
      final first = await writePng(pathOf('first.png'));
      final original = await writePng(pathOf('a.png'));
      await scan();
      final id = await curate(original);
      final renamed = await original.rename(pathOf('b.png'));

      await scan(files: [first, renamed], afterFile: (_) => scanner.cancel());
      await scan();

      await expectCurated(renamed, id);
    });

    test('改路径写库失败时不标记删除，下一轮仍能接上', () async {
      final original = await writePng(pathOf('a.png'));
      await scan();
      final id = await curate(original);
      final renamed = await original.rename(pathOf('b.png'));

      await sandbox.rejectRelocations();
      await scan();
      await sandbox.allowRelocations();
      await scan();

      await expectCurated(renamed, id);
    });

    test('只改大小写的重命名沿用原来的编号', () async {
      final original = await writePng(pathOf('a.png'));
      await scan();
      final id = await curate(original);
      final renamed = await original.rename(pathOf('A.png'));

      await scan();

      await expectCurated(renamed, id);
      expect(await idOf(original), isNull);
    });

    for (final newestFirst in [true, false]) {
      test('序号整体后移时收藏跟着图走（${newestFirst ? '新' : '旧'}图在前）', () async {
        final files = [
          for (var number = 1; number <= 4; number++)
            await writePng(pathOf('$number.png')),
        ];
        await scan();
        final ids = [for (final file in files) (await idOf(file))!];
        await curate(files[1]);
        for (var number = 4; number >= 1; number--) {
          await File(pathOf('$number.png')).rename(pathOf('${number + 1}.png'));
        }
        final renamed = [
          for (var number = 2; number <= 5; number++)
            File(pathOf('$number.png')),
        ];

        final stages = await scan(
          files: newestFirst ? renamed.reversed.toList() : renamed,
        );

        expect([for (final file in renamed) await idOf(file)], ids);
        await expectCurated(renamed[1], ids[1]);
        expect(await idOf(files.first), isNull);
        expect(stages.values, everyElement(FileProcessingStage.skipped));
      });
    }

    test('图库复制到新目录并换过去后，收藏跟到新目录', () async {
      final original = await writePng(pathOf('a.png'));
      await scan();
      final id = await curate(original);
      final newRoot = Directory(p.join(sandbox.root.path, 'new_gallery'));
      final copied = await copyKeepingTime(
        original,
        p.join(newRoot.path, 'a.png'),
      );

      await scan(root: newRoot);

      await expectCurated(copied, id);
    });
  });

  group('读不了的目录', () {
    // 目录读不了时，里面的文件也读不到属性
    Future<T> whileUnreadable<T>(Directory folder, Future<T> Function() run) {
      unreadable.add(folder.path);
      return IOOverrides.runZoned(
        run,
        stat: (path) => Zone.root.run(
          () => FileStat.stat(
            p.isWithin(folder.path, path) ? '$path.unreadable' : path,
          ),
        ),
      ).whenComplete(() => unreadable.remove(folder.path));
    }

    test('里面的图不标记删除，恢复后不用重新解析', () async {
      final top = await writePng(pathOf('top.png'));
      final folder = Directory(pathOf('sub'));
      final inner = await writePng(p.join(folder.path, 'deep', 'inner.png'));
      await scan();
      final id = await curate(inner);
      await top.delete();

      await whileUnreadable(folder, scan);

      await expectCurated(inner, id);
      expect(await idOf(top), isNull, reason: '读得到的目录照常标记删除');
      expect((await scan()).values, [FileProcessingStage.skipped]);
    });

    test('里面的图不会被当成移动来源', () async {
      final folder = Directory(pathOf('sub'));
      final inner = await writePng(p.join(folder.path, 'inner.png'));
      await scan();
      final id = await curate(inner);
      final copy = await copyKeepingTime(inner, pathOf('copy.png'));

      await whileUnreadable(folder, scan);

      await expectCurated(inner, id);
      await expectPlain(copy);
    });

    test('调用方传入快照时按它报告的目录处理', () async {
      final folder = Directory(pathOf('sub'));
      final inner = await writePng(p.join(folder.path, 'inner.png'));
      await scan();
      final id = await curate(inner);

      await whileUnreadable(
        folder,
        () => scanner.startScanning(
          gallery,
          fileSnapshot: [],
          unreadDirectories: [folder],
        ),
      );

      await expectCurated(inner, id);
    });
  });
}
