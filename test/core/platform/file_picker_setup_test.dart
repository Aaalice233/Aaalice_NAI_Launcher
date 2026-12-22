import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/platform/directory_picker.dart';
import 'package:nai_launcher/core/platform/file_picker_setup.dart';
import 'package:nai_launcher/core/platform/image_file_picker.dart';

import '../../helpers/fake_save_file_picker.dart';

const _pluginChannel = MethodChannel('miguelruivo.flutter.plugins.filepicker');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> nativeCalls;

  // 复刻 macOS 插件的权限声明检查：应用签名里没有 user-selected 声明
  setUp(() {
    nativeCalls = [];
    var skipsEntitlementChecks = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pluginChannel, (call) async {
          nativeCalls.add(call.method);
          if (call.method == 'skipEntitlementsChecks') {
            skipsEntitlementChecks = true;
            return null;
          }
          if (!skipsEntitlementChecks) {
            throw PlatformException(
              code: call.method == 'saveFile'
                  ? 'ENTITLEMENT_REQUIRED_WRITE'
                  : 'ENTITLEMENT_NOT_FOUND',
            );
          }
          return switch (call.method) {
            'pickFiles' => ['/Users/me/reference.png'],
            'getDirectoryPath' => '/Users/me/exports',
            'saveFile' => '/Users/me/library.zip',
            _ => null,
          };
        });
    useFakeFilePicker(FilePickerMacOS());
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_pluginChannel, null);
  });

  test('macOS 完成准备后，选文件、选目录与另存为都能打开', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    await expectLater(
      pickImageFiles(),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'ENTITLEMENT_NOT_FOUND',
        ),
      ),
    );

    await prepareFilePicker();

    final picked = await pickImageFiles();
    expect(picked!.files.single.path, '/Users/me/reference.png');
    expect(await pickDirectoryPath(), '/Users/me/exports');
    expect(
      await FilePicker.saveFile(fileName: 'library.zip'),
      '/Users/me/library.zip',
    );
  });

  test('其它平台不改动选择器', () async {
    for (final platform in [
      TargetPlatform.android,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      await prepareFilePicker();
    }

    expect(nativeCalls, isEmpty);
  });

  test('启动时先完成准备，再显示界面', () {
    final source = File('lib/main.dart').readAsStringSync();
    final prepared = source.indexOf('prepareFilePicker');

    expect(prepared, greaterThanOrEqualTo(0));
    expect(prepared, lessThan(source.indexOf('runApp(')));
  });

  // 启用沙盒后系统会真正要求这些声明，届时必须改为补声明，不能再跳过检查
  test('跳过检查的前提是应用未启用沙盒', () {
    for (final name in ['DebugProfile', 'Release']) {
      final source = File('macos/Runner/$name.entitlements').readAsStringSync();
      expect(
        source,
        isNot(contains('com.apple.security.app-sandbox')),
        reason: name,
      );
    }
  });
}
