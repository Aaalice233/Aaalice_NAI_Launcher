import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/data/services/gallery/gallery_stream_scanner.dart';
import 'package:nai_launcher/data/services/metadata/isolate_metadata_service.dart';
import 'package:path/path.dart' as p;

import '../../../helpers/gallery_database_sandbox.dart';

void main() {
  final sandbox = useGalleryDatabaseSandbox('gallery_stream_scanner_skip_');
  late IsolateMetadataService metadataService;
  late GalleryStreamScanner scanner;
  late Directory gallery;

  setUp(() async {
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

  Future<File> writePng(String name, {required int size}) =>
      File(p.join(gallery.path, name)).writeAsBytes(
        img.encodePng(img.Image(width: size, height: size)),
        flush: true,
      );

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

  test('没变的图跳过且不改记录，改过的图重新入库', () async {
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

    final stages = await scan();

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

  test('疑似移动来的图在处理前被替换时，不继承旧图的身份', () async {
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

    final movedId = await sandbox.dataSource.getImageIdByPath(moved.path);
    expect(movedId, isNotNull);
    expect(movedId, isNot(originalId));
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
