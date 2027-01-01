import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/services/tag_library_io_service.dart';

void main() {
  final service = TagLibraryIOService();
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tag-library-previews-');
  });
  tearDown(() => root.delete(recursive: true));

  test('已删除的预览图按没有处理，占用中的照常报错', () async {
    final preview = File('${root.path}/preview.png')
      ..writeAsBytesSync(const [1, 2, 3]);
    expect(await service.readThumbnail(preview.path), const [1, 2, 3]);

    await expectLater(
      IOOverrides.runZoned(
        () => service.readThumbnail(preview.path),
        createFile: (_) => _LockedFile(preview),
      ),
      throwsA(isA<FileSystemException>()),
    );

    preview.deleteSync();
    expect(await service.readThumbnail(preview.path), isNull);
    expect(await service.thumbnailStamp(preview.path), isNull);
    expect(await service.thumbnailLength(preview.path), isNull);
  });

  test('同名文件夹不是预览图', () async {
    expect(await service.thumbnailStamp(root.path), isNull);
    expect(await service.readThumbnail(root.path), isNull);
  });

  test('大小和修改时间都相同的两张图仍能分清', () async {
    final stamps = <String?>{};
    for (final name in ['first', 'second']) {
      final preview = File('${root.path}/$name.png')
        ..writeAsBytesSync(const [1, 2, 3])
        ..setLastModifiedSync(DateTime(2026));
      stamps.add(await service.thumbnailStamp(preview.path));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(stamps, hasLength(2));
  });
}

class _LockedFile extends Fake implements File {
  _LockedFile(this._file);

  final File _file;

  @override
  Future<FileStat> stat() => _file.stat();

  @override
  Future<Uint8List> readAsBytes() =>
      throw FileSystemException('in use', _file.path);
}
