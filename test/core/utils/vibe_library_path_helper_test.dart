import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/utils/vibe_library_path_helper.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late Directory docsDir;
  late Directory hiveDir;
  late PathProviderPlatform previousPathProvider;

  setUp(() async {
    previousPathProvider = PathProviderPlatform.instance;
    tempDir = await Directory.systemTemp.createTemp(
      'vibe_library_path_helper_test_',
    );
    docsDir = await Directory(
      p.join(tempDir.path, 'docs'),
    ).create(recursive: true);
    hiveDir = await Directory(
      p.join(tempDir.path, 'hive'),
    ).create(recursive: true);
    PathProviderPlatform.instance = _TestPathProviderPlatform(
      documentsPath: docsDir.path,
    );
    Hive.init(hiveDir.path);
    await Hive.openBox(StorageKeys.settingsBox);
    VibeLibraryPathHelper.instance.clearCache();
  });

  tearDown(() async {
    PathProviderPlatform.instance = previousPathProvider;
    VibeLibraryPathHelper.instance.clearCache();
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'short-circuits non-empty destination directory and persists migration marker',
    () async {
      final newVibesDir = await Directory(
        p.join(docsDir.path, 'NAI_Launcher', 'vibes'),
      ).create(recursive: true);
      await File(p.join(newVibesDir.path, 'keep.naiv4vibe')).writeAsString('ok');

      final oldVibesDir = await Directory(
        p.join(docsDir.path, 'vibes'),
      ).create(recursive: true);
      await File(p.join(oldVibesDir.path, 'old.naiv4vibe')).writeAsString('old');

      final resolved = await VibeLibraryPathHelper.instance.getDefaultPath();
      expect(resolved, newVibesDir.path);
      expect(
        await File(p.join(newVibesDir.path, 'old.naiv4vibe')).exists(),
        isFalse,
      );
      expect(
        Hive.box(StorageKeys.settingsBox).get(
          'vibe_library_migration_v1_completed',
        ),
        newVibesDir.path,
      );
    },
  );

  test(
    'does not advance migration marker when target directory cannot be created',
    () async {
      final oldVibesDir = await Directory(
        p.join(docsDir.path, 'vibes'),
      ).create(recursive: true);
      await File(p.join(oldVibesDir.path, 'a.naiv4vibe')).writeAsString('v1');

      // Place a regular file at NAI_Launcher/vibes so ensureDirectory fails.
      final parent = await Directory(
        p.join(docsDir.path, 'NAI_Launcher'),
      ).create(recursive: true);
      await File(p.join(parent.path, 'vibes')).writeAsString('blocker');

      await VibeLibraryPathHelper.instance.getDefaultPath();
      expect(
        Hive.box(StorageKeys.settingsBox).get(
          'vibe_library_migration_v1_completed',
        ),
        isNull,
      );
    },
  );
}

class _TestPathProviderPlatform extends PathProviderPlatform {
  _TestPathProviderPlatform({required this.documentsPath});

  final String documentsPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}
