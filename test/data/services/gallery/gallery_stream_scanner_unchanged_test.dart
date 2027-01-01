import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/services/gallery/gallery_stream_scanner.dart';
import 'package:nai_launcher/data/services/metadata/isolate_metadata_service.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/gallery_database_sandbox.dart';

class _WatchedDirectory extends Fake implements Directory {
  _WatchedDirectory(this.path);

  @override
  final String path;
  int listCount = 0;

  @override
  Directory get absolute => this;

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) {
    listCount++;
    return const Stream.empty();
  }
}

/// 执行 [body]，期间每次读取磁盘属性都先调用 [onStat]。
Future<T> _observeStats<T>(
  Future<T> Function() body,
  void Function(String path) onStat,
) => IOOverrides.runZoned(
  body,
  stat: (path) {
    onStat(path);
    return Zone.root.run(() => FileStat.stat(path));
  },
);

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_stream_scanner_skip_');
  late IsolateMetadataService metadataService;
  late GalleryStreamScanner scanner;
  late Directory gallery;
  late DateTime lastModified;

  setUp(() async {
    lastModified = DateTime(2026);
    gallery = await Directory(p.join(sandbox.root.path, 'gallery')).create();
    metadataService = IsolateMetadataService.forTesting();
    scanner = GalleryStreamScanner.forTesting(
      dataSource: sandbox.dataSource,
      metadataService: metadataService,
    );
  });

  tearDown(() async {
    await scanner.dispose();
    metadataService.dispose();
  });

  Future<File> writePng(String name, {required int size}) async {
    final file = await File(p.join(gallery.path, name)).writeAsBytes(
      img.encodePng(img.Image(width: size, height: size)),
      flush: true,
    );
    // 小图的字节数常相同，修改时间再相同就会被扫描器当成移动过的图
    lastModified = lastModified.add(const Duration(seconds: 1));
    await file.setLastModified(lastModified);
    return file;
  }

  Future<Map<String, FileProcessingStage>> scan({
    List<File>? files,
    Future<void> Function(String name)? afterFile,
  }) async {
    final stages = <String, FileProcessingStage>{};
    await scanner.startScanning(
      gallery,
      fileSnapshot: files,
      onFileProcessed: (result, _) {
        final name = p.basename(result.path);
        stages[name] = result.stage;
        afterFile?.call(name);
      },
    );
    return stages;
  }

  test('没变的图只读一次属性就跳过且不改记录，改过的图重新入库', () async {
    // 超过一个批次，覆盖批次边界
    for (var index = 0; index < 70; index++) {
      await writePng('$index.png', size: index + 1);
    }
    await scan();
    final keptId = (await sandbox.dataSource.getImageIdByPath(
      p.join(gallery.path, '68.png'),
    ))!;
    final before = await sandbox.dataSource.getImageById(keptId);
    final changed = await writePng('69.png', size: 200);

    final statted = <String>[];
    final stages = await _observeStats(scan, statted.add);

    expect(statted.where((path) => path != changed.path), hasLength(69));
    expect(stages, hasLength(70));
    expect(
      stages.entries
          .where((entry) => entry.value != FileProcessingStage.skipped)
          .map((entry) => entry.key),
      ['69.png'],
    );
    final after = await sandbox.dataSource.getImageById(keptId);
    expect(after?.lastScannedAt, before?.lastScannedAt);
    expect(after?.indexedAt, before?.indexedAt);
    final changedId = (await sandbox.dataSource.getImageIdByPath(
      changed.path,
    ))!;
    expect(
      (await sandbox.dataSource.getImageById(changedId))?.fileSize,
      await changed.length(),
    );
  });

  test('只变大小或只变修改时间的图都会重新处理', () async {
    final resized = await writePng('resized.png', size: 2);
    final touched = await writePng('touched.png', size: 3);
    final modified = DateTime(2026, 1, 2, 3, 4, 5);
    await resized.setLastModified(modified);
    await scan();
    await writePng('resized.png', size: 100);
    await resized.setLastModified(modified);
    await touched.setLastModified(DateTime(2026, 2));

    final stages = await scan();

    expect(stages, {
      'resized.png': FileProcessingStage.completed,
      'touched.png': FileProcessingStage.completed,
    });
  });

  test('快照漏掉但仍在磁盘上的图不会被标记删除', () async {
    final listed = await writePng('listed.png', size: 2);
    final unlisted = await writePng('unlisted.png', size: 3);
    final gone = await writePng('gone.png', size: 4);
    await scan();
    await gone.delete();

    await scan(files: [listed]);

    final dataSource = sandbox.dataSource;
    expect(await dataSource.getImageIdByPath(listed.path), isNotNull);
    expect(await dataSource.getImageIdByPath(unlisted.path), isNotNull);
    expect(await dataSource.getImageIdByPath(gone.path), isNull);
  });

  group('一致性检查时取消', () {
    const indexedCount = 200;

    // 索引里的图都已不在磁盘上，没有取消时会全部标记删除
    Future<List<String>> scanCancelledBy(
      void Function(int statCount) onStat, {
      bool cancelUpFront = false,
    }) async {
      for (var index = 0; index < indexedCount; index++) {
        final path = p.join(gallery.path, 'gone_$index.png');
        await sandbox.dataSource.upsertImage(
          filePath: path,
          fileName: p.basename(path),
          fileSize: 1,
          createdAt: DateTime(2026),
          modifiedAt: DateTime(2026),
        );
      }
      final statted = <String>[];
      await _observeStats(
        () {
          final scanning = scanner.startScanning(gallery, fileSnapshot: []);
          if (cancelUpFront) scanner.cancel();
          return scanning;
        },
        (path) {
          statted.add(path);
          onStat(statted.length);
        },
      );
      return statted;
    }

    test('开始前已取消时不读磁盘', () async {
      final statted = await scanCancelledBy((_) {}, cancelUpFront: true);

      expect(statted, isEmpty);
      expect(await sandbox.dataSource.countImages(), indexedCount);
    });

    test('途中取消时最多读完当前一批，不标记删除', () async {
      final statted = await scanCancelledBy((statCount) {
        if (statCount == 1) scanner.cancel();
      });

      expect(statted.length, lessThan(indexedCount));
      expect(await sandbox.dataSource.countImages(), indexedCount);
    });
  });

  test('读索引期间取消时不再枚举目录', () async {
    final root = _WatchedDirectory(gallery.path);
    await scanner.startScanning(root);
    expect(root.listCount, 1);

    final scanning = scanner.startScanning(root);
    scanner.cancel();
    await scanning;

    expect(root.listCount, 1);
  });

  test('读取一批属性期间取消时，这一批一张也不处理', () async {
    final files = [
      for (var index = 0; index < 3; index++)
        await writePng('$index.png', size: index + 1),
    ];

    final stages = await _observeStats(
      () => scan(files: files),
      (_) => scanner.cancel(),
    );

    expect(stages, isEmpty);
    expect(await sandbox.dataSource.countImages(), 0);
  });

  test('排队期间被替换的新图按写库时的属性入库', () async {
    final first = await writePng('a.png', size: 2);
    final replaced = await writePng('b.png', size: 3);

    await scan(
      files: [first, replaced],
      afterFile: (name) async {
        if (name == 'a.png') {
          replaced.writeAsBytesSync(
            img.encodePng(img.Image(width: 90, height: 90)),
            flush: true,
          );
        }
      },
    );

    final id = (await sandbox.dataSource.getImageIdByPath(replaced.path))!;
    expect(
      (await sandbox.dataSource.getImageById(id))?.fileSize,
      await replaced.length(),
    );
  });

  test('移动过来的图在扫描途中又被覆盖时，下一轮按原地改过处理', () async {
    final first = await writePng('a.png', size: 2);
    final original = await writePng('original.png', size: 3);
    await scan();
    final originalId = await sandbox.dataSource.getImageIdByPath(original.path);
    final moved = await original.rename(p.join(gallery.path, 'moved.png'));
    final trigger = await writePng('0.png', size: 5);

    await scan(
      files: [trigger, moved, first],
      afterFile: (name) async {
        if (name == '0.png') {
          moved.writeAsBytesSync(
            img.encodePng(img.Image(width: 80, height: 80)),
            flush: true,
          );
        }
      },
    );

    await scan();

    final movedId = await sandbox.dataSource.getImageIdByPath(moved.path);
    expect(movedId, originalId);
    expect(
      (await sandbox.dataSource.getImageById(movedId!))?.fileSize,
      await moved.length(),
    );
  });

  test('枚举后被删的图不写入失败记录', () async {
    final first = await writePng('a.png', size: 2);
    final deleted = await writePng('b.png', size: 3);

    final stages = await scan(
      files: [first, deleted],
      afterFile: (name) async {
        if (name == 'a.png') deleted.deleteSync();
      },
    );

    expect(stages['b.png'], FileProcessingStage.skipped);
    expect(await sandbox.dataSource.getImageIdByPath(deleted.path), isNull);
  });
}
