import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/platform/image_file_picker.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';

import '../../helpers/fake_open_file_picker.dart';
import '../../helpers/fake_save_file_picker.dart';

void main() {
  tearDown(() => PlatformCapabilities.debugOverride = null);

  for (final platform in [
    TargetPlatform.windows,
    TargetPlatform.macOS,
    TargetPlatform.linux,
  ]) {
    test('$platform 选图时列出 WebP', () async {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        platform,
      );
      final picker = FakeOpenFilePicker();
      useFakeFilePicker(picker);

      await pickImageFiles();

      final request = picker.requests.single;
      expect(request.type, FileType.custom);
      expect(
        request.allowedExtensions,
        unorderedEquals(['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp']),
      );
    });
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    test('$platform 选图仍打开系统相册', () async {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        platform,
      );
      final picker = FakeOpenFilePicker();
      useFakeFilePicker(picker);

      await pickImageFiles();

      final request = picker.requests.single;
      expect(request.type, FileType.image);
      expect(request.allowedExtensions, isNull);
    });
  }

  test('始终关闭 file_picker 的图片压缩', () async {
    final picker = FakeOpenFilePicker();
    useFakeFilePicker(picker);

    for (final platform in TargetPlatform.values) {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        platform,
      );
      await pickImageFiles();
      await pickImageFiles(allowMultiple: true, withData: true);
    }

    expect(picker.requests, hasLength(TargetPlatform.values.length * 2));
    for (final request in picker.requests) {
      expect(request.allowCompression, isFalse);
      expect(request.compressionQuality, 0);
    }
  });

  test('透传多选与预读字节参数，并原样返回选择结果', () async {
    final picker = FakeOpenFilePicker([
      PlatformFile(name: 'source.png', size: 0, path: '/tmp/source.png'),
    ]);
    useFakeFilePicker(picker);

    expect(await pickImageFiles(), same(picker.result));
    expect(
      await pickImageFiles(allowMultiple: true, withData: true),
      same(picker.result),
    );

    expect(picker.requests[0].allowMultiple, isFalse);
    expect(picker.requests[0].withData, isFalse);
    expect(picker.requests[1].allowMultiple, isTrue);
    expect(picker.requests[1].withData, isTrue);
  });
}
