import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/services/data_migration_service.dart';
import 'package:nai_launcher/core/utils/vibe_library_path_helper.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Directory docsDir;
  late Directory supportDir;
  late Directory hiveDir;
  late PathProviderPlatform previousPathProvider;

  setUp(() async {
    previousPathProvider = PathProviderPlatform.instance;
    tempDir = await Directory.systemTemp.createTemp(
      'data_migration_service_test_',
    );
    docsDir = await Directory(
      p.join(tempDir.path, 'docs'),
    ).create(recursive: true);
    supportDir = await Directory(
      p.join(tempDir.path, 'support'),
    ).create(recursive: true);
    hiveDir = await Directory(
      p.join(tempDir.path, 'hive'),
    ).create(recursive: true);

    PathProviderPlatform.instance = _TestPathProviderPlatform(
      documentsPath: docsDir.path,
      supportPath: supportDir.path,
    );

    Hive.init(hiveDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    DataMigrationService.instance.resetForTesting();
    VibeLibraryPathHelper.instance.clearCache();
  });

  tearDown(() async {
    PathProviderPlatform.instance = previousPathProvider;
    DataMigrationService.instance.resetForTesting();
    VibeLibraryPathHelper.instance.clearCache();
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'short-circuits non-empty destination and advances migration marker durably',
    () async {
      final newImagesDir = await Directory(
        p.join(docsDir.path, 'NAI_Launcher', 'images'),
      ).create(recursive: true);
      for (var i = 0; i < 5; i++) {
        await File(p.join(newImagesDir.path, 'img_$i.png')).writeAsString('ok');
      }

      final result = await DataMigrationService.instance.migrateAll();
      expect(result.isSuccess, isTrue);

      final box = Hive.box(StorageKeys.settingsBox);
      expect(
        box.get('image_storage_migration_v1_completed'),
        equals(newImagesDir.path),
      );

      // Re-running after session reset reuses the persisted marker cleanly.
      DataMigrationService.instance.resetForTesting();
      final second = await DataMigrationService.instance.migrateAll();
      expect(second.isSuccess, isTrue);
    },
  );

  test(
    'migrates legacy vibes and creates images directory with durable markers',
    () async {
      final oldVibesDir = await Directory(
        p.join(docsDir.path, 'vibes'),
      ).create(recursive: true);
      await File(
        p.join(oldVibesDir.path, 'style.naiv4vibe'),
      ).writeAsString('vibe');

      final result = await DataMigrationService.instance.migrateAll();
      expect(result.isSuccess, isTrue);

      final newImagesPath = p.join(docsDir.path, 'NAI_Launcher', 'images');
      final newVibesPath = p.join(docsDir.path, 'NAI_Launcher', 'vibes');
      expect(await Directory(newImagesPath).exists(), isTrue);
      expect(
        await File(p.join(newVibesPath, 'style.naiv4vibe')).readAsString(),
        'vibe',
      );

      final box = Hive.box(StorageKeys.settingsBox);
      expect(box.get('image_storage_migration_v1_completed'), newImagesPath);
      expect(box.get('vibe_library_migration_v1_completed'), newVibesPath);
    },
  );

  test(
    'does not advance image migration marker when target directory creation fails',
    () async {
      final parent = await Directory(
        p.join(docsDir.path, 'NAI_Launcher'),
      ).create(recursive: true);
      // Block creating NAI_Launcher/images with a regular file.
      await File(p.join(parent.path, 'images')).writeAsString('blocker');

      final result = await DataMigrationService.instance.migrateAll();
      expect(result.isSuccess, isFalse);
      expect(result.error, isNotNull);

      final box = Hive.box(StorageKeys.settingsBox);
      expect(box.get('image_storage_migration_v1_completed'), isNull);
    },
  );
}

class _TestPathProviderPlatform extends PathProviderPlatform {
  _TestPathProviderPlatform({
    required this.documentsPath,
    required this.supportPath,
  });

  final String documentsPath;
  final String supportPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;

  @override
  Future<String?> getApplicationSupportPath() async => supportPath;
}
