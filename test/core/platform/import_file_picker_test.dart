import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/platform/import_file_picker.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';

import '../../helpers/fake_open_file_picker.dart';
import '../../helpers/fake_save_file_picker.dart';

const _mobile = [TargetPlatform.android, TargetPlatform.iOS];
const _desktop = [
  TargetPlatform.windows,
  TargetPlatform.macOS,
  TargetPlatform.linux,
];

void main() {
  tearDown(() => PlatformCapabilities.debugOverride = null);

  Future<OpenFileRequest> request(
    TargetPlatform platform,
    List<String> extensions,
  ) async {
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      platform,
    );
    final picker = FakeOpenFilePicker();
    useFakeFilePicker(picker);
    expect(await pickImportFiles(extensions: extensions), isNull);
    return picker.requests.single;
  }

  test('移动端遇到应用自有格式时列出全部文件', () async {
    for (final platform in _mobile) {
      for (final extension in [
        'naiv4vibe',
        'naiv4vibebundle',
        'naipreciseref',
      ]) {
        final result = await request(platform, ['png', extension]);
        expect(result.type, FileType.any, reason: '$platform $extension');
        expect(result.allowedExtensions, isNull);
      }
    }
  });

  test('移动端只选图片时仍按扩展名筛选', () async {
    for (final platform in _mobile) {
      final result = await request(platform, ['png', 'webp']);
      expect(result.type, FileType.custom, reason: '$platform');
      expect(result.allowedExtensions, ['png', 'webp']);
    }
  });

  test('桌面端始终按扩展名筛选', () async {
    for (final platform in _desktop) {
      final result = await request(platform, ['png', 'naiv4vibe']);
      expect(result.type, FileType.custom, reason: '$platform');
      expect(result.allowedExtensions, ['png', 'naiv4vibe']);
    }
  });

  test('手机导出时被系统补了后缀的文件，仍按原格式识别', () async {
    const names = {
      'spring.naiv4vibe.json': 'spring.naiv4vibe',
      'spring.naiv4vibe (1).json': 'spring.naiv4vibe',
      'pack.NAIV4VIBEBUNDLE.json': 'pack.NAIV4VIBEBUNDLE',
      'references.naipreciseref.zip': 'references.naipreciseref',
      'references.naipreciseref (12).zip': 'references.naipreciseref',
      'plain.naiv4vibe': 'plain.naiv4vibe',
      'profile.json': 'profile.json',
      'photo.png.zip': 'photo.png.zip',
      'naiv4vibe.json': 'naiv4vibe.json',
    };
    for (final platform in _mobile) {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        platform,
      );
      useFakeFilePicker(
        FakeOpenFilePicker([
          for (final name in names.keys)
            PlatformFile(name: name, size: 7, path: '/cache/$name'),
        ]),
      );

      final files = await pickImportFiles(
        extensions: ['png', 'naiv4vibe', 'naiv4vibebundle', 'naipreciseref'],
      );

      expect(files!.map((file) => file.name), names.values);
      expect(files.map((file) => file.path), [
        for (final name in names.keys) '/cache/$name',
      ]);
      expect(files.map((file) => file.size).toSet(), {7});
    }
  });

  test('多选且不预读内容，返回选中的文件', () async {
    final picker = FakeOpenFilePicker([
      PlatformFile(name: 'spring.naiv4vibe', size: 0, path: '/tmp/spring'),
    ]);
    useFakeFilePicker(picker);

    expect(
      await pickImportFiles(extensions: ['naiv4vibe']),
      picker.result!.files,
    );
    expect(picker.requests.single.allowMultiple, isTrue);
    expect(picker.requests.single.withData, isFalse);
  });
}
