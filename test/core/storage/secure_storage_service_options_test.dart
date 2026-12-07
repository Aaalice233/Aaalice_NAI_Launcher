import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';

void main() {
  late FlutterSecureStoragePlatform previousPlatform;

  setUp(() {
    previousPlatform = FlutterSecureStoragePlatform.instance;
    addTearDown(() {
      FlutterSecureStoragePlatform.instance = previousPlatform;
      debugDefaultTargetPlatformOverride = null;
    });
  });

  test(
    'SecureStorageService 默认 AndroidOptions 启用 v10 迁移桥且关闭 resetOnError',
    () async {
      final platform = _CapturingSecureStoragePlatform();
      FlutterSecureStoragePlatform.instance = platform;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;

      final service = SecureStorageService();
      await service.read('test_key');

      expect(platform.lastReadOptions, isNotNull);
      expect(platform.lastReadOptions!['encryptedSharedPreferences'], 'false');
      expect(platform.lastReadOptions!['resetOnError'], 'false');
      expect(platform.lastReadOptions!['migrateOnAlgorithmChange'], 'true');
      expect(platform.lastReadOptions!['migrateWithBackup'], 'true');
    },
  );

  test(
    'SecureStorageService 默认 MacOsOptions 关闭 Data Protection Keychain',
    () async {
      final platform = _CapturingSecureStoragePlatform();
      FlutterSecureStoragePlatform.instance = platform;
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;

      final service = SecureStorageService();
      await service.read('test_key');

      expect(platform.lastReadOptions, isNotNull);
      expect(platform.lastReadOptions!['usesDataProtectionKeychain'], 'false');
    },
  );
}

class _CapturingSecureStoragePlatform extends FlutterSecureStoragePlatform {
  Map<String, String>? lastReadOptions;

  @override
  Future<bool> containsKey({
    required String key,
    required Map<String, String> options,
  }) async => false;

  @override
  Future<void> delete({
    required String key,
    required Map<String, String> options,
  }) async {}

  @override
  Future<void> deleteAll({required Map<String, String> options}) async {}

  @override
  Future<String?> read({
    required String key,
    required Map<String, String> options,
  }) async {
    lastReadOptions = Map<String, String>.from(options);
    return null;
  }

  @override
  Future<Map<String, String>> readAll({
    required Map<String, String> options,
  }) async => const {};

  @override
  Future<void> write({
    required String key,
    required String value,
    required Map<String, String> options,
  }) async {}
}
