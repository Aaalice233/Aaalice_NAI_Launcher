import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_ce_flutter.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/utils/vibe_library_path_helper.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/services/gallery/gallery_filter_service.dart';
import 'package:nai_launcher/data/services/metadata/hash_calculator.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:nai_launcher/data/services/vibe_display_cache_repository.dart';
import 'package:nai_launcher/data/services/vibe_library_hive_repository.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/app_bootstrap_effects_harness.dart';

Uint8List _testPngBytes() {
  final image = img.Image(width: 8, height: 8);
  img.fill(image, color: img.ColorRgb8(80, 120, 200));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('app_memory_pressure_test_');
    Hive.init(p.join(tempDir.path, 'hive'));
    await Hive.openBox<dynamic>(StorageKeys.settingsBox);
    await VibeLibraryPathHelper.instance.setPath(p.join(tempDir.path, 'vibes'));
  });

  tearDown(() async {
    await VibeLibraryPathHelper.instance.resetToDefault();
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'didHaveMemoryPressure does not instantiate uncreated thumbnail providers',
    (tester) async {
      var preciseRefCreations = 0;
      var vibeStorageCreations = 0;

      final container = await pumpAppBootstrapEffects(
        tester,
        overrides: [
          preciseRefLibraryStorageServiceProvider.overrideWith((ref) {
            preciseRefCreations++;
            return PreciseRefLibraryStorageService(
              overrideDirectory: p.join(tempDir.path, 'precise_ref'),
            );
          }),
          vibeLibraryStorageServiceProvider.overrideWith((ref) {
            vibeStorageCreations++;
            return VibeLibraryStorageService();
          }),
        ],
      );
      await tester.pump();

      expect(
        container.read(preciseRefLibraryStorageServiceProvider.exists),
        isFalse,
      );
      expect(
        container.read(vibeLibraryStorageServiceProvider.exists),
        isFalse,
      );

      tester.binding.handleMemoryPressure();
      await tester.pump();

      expect(preciseRefCreations, 0);
      expect(vibeStorageCreations, 0);
      expect(
        container.read(preciseRefLibraryStorageServiceProvider.exists),
        isFalse,
      );
      expect(
        container.read(vibeLibraryStorageServiceProvider.exists),
        isFalse,
      );
    },
  );

  testWidgets(
    'didHaveMemoryPressure evicts active PreciseRef, Vibe, filter, and hash caches while keeping disk recovery intact',
    (tester) async {
      final png = _testPngBytes();
      final vibeEntry = VibeLibraryEntry(
        id: 'vibe-pressure-1',
        name: 'vibe-pressure-1',
        vibeDisplayName: 'Pressure Vibe',
        vibeEncoding: 'encoding-1',
        thumbnail: png,
        createdAt: DateTime.utc(2026, 8, 26),
      );

      late final PreciseRefLibraryStorageService preciseRef;
      late final HiveVibeLibraryRepository vibeRepo;
      late final VibeLibraryStorageService vibeStorage;
      late final GalleryFilterService filterService;
      late final FileHashCalculator hashCalculator;
      late final String preciseId;

      await tester.runAsync(() async {
        preciseRef = PreciseRefLibraryStorageService(
          overrideDirectory: p.join(tempDir.path, 'precise_ref_images'),
        );
        vibeRepo = HiveVibeLibraryRepository();
        vibeStorage = VibeLibraryStorageService(repository: vibeRepo);
        filterService = GalleryFilterService(
          GalleryDataSource(),
          getRootPath: () async => tempDir.path,
        );
        hashCalculator = FileHashCalculator()..clearCache();

        final preciseEntry = await preciseRef.importFromBytes(
          png,
          name: 'Hero Ref',
        );
        preciseId = preciseEntry.id;

        await vibeStorage.init();
        await vibeStorage.saveEntry(vibeEntry);
        final vibeThumb = await vibeStorage.getDisplayThumbnail(vibeEntry.id);
        expect(vibeThumb, isNotNull);

        final trackedFile = File(p.join(tempDir.path, 'cat', 'a.png'));
        await trackedFile.parent.create(recursive: true);
        await trackedFile.writeAsBytes(png);
        await filterService.applyFilters(
          [trackedFile],
          const FilterCriteria(categoryFolderPath: 'cat'),
        );
        await hashCalculator.snapshot(trackedFile.path);
      });

      expect(preciseRef.peekDisplayThumbnail(preciseId), isNotNull);
      expect(vibeStorage.peekDisplayThumbnail(vibeEntry.id), isNotNull);
      expect(filterService.cacheStatistics['size'], 1);
      expect(hashCalculator.getStatistics()['pathMappings'], 1);

      await pumpAppBootstrapEffects(tester);
      await tester.pump();

      tester.binding.handleMemoryPressure();
      await tester.pump();

      // Both 256-entry thumbnail byte LRUs + filter + hash caches evicted.
      expect(preciseRef.peekDisplayThumbnail(preciseId), isNull);
      expect(vibeStorage.peekDisplayThumbnail(vibeEntry.id), isNull);
      expect(filterService.cacheStatistics['size'], 0);
      expect(hashCalculator.getStatistics()['pathMappings'], 0);

      // Disk-backed LazyBox thumbnails recover cleanly on demand.
      late final VibeDisplayCacheRepository standalone;
      await tester.runAsync(() async {
        expect(await preciseRef.getDisplayThumbnail(preciseId), isNotNull);
        expect(await vibeStorage.getDisplayThumbnail(vibeEntry.id), isNotNull);
        standalone = VibeDisplayCacheRepository(vibeRepo);
        expect(await standalone.getThumbnail(vibeEntry.id), isNotNull);
      });

      expect(standalone.peekThumbnail(vibeEntry.id), isNotNull);
      tester.binding.handleMemoryPressure();
      await tester.pump();
      expect(standalone.peekThumbnail(vibeEntry.id), isNull);

      await tester.runAsync(() async {
        await preciseRef.close();
        await vibeStorage.close();
      });
    },
  );
}
