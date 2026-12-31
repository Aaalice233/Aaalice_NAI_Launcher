import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/agent/skill_catalog.dart';
import 'package:nai_launcher/core/cloud_sync/content_selection.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/item_batches.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/compressed_preview_cache.dart';
import 'package:nai_launcher/data/cloud_sync/gallery_album_cloud_sync_adapter.dart';
import 'package:nai_launcher/data/cloud_sync/verified_blob_store.dart';
import 'package:nai_launcher/data/repositories/online_gallery_local_favorites_repository.dart';
import 'package:nai_launcher/data/services/fixed_tag/fixed_tag_usage_record_store.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:nai_launcher/data/services/tag_library_io_service.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_progress_mapper.dart';

import '../../core/cloud_sync/coordinator_test_backend.dart';
import 'review/review_test_device.dart';
import 'saved_image.dart';

// More than one batch of each.
const _skills = 20;
const _entries = 20;
const _originals = 18;
const _usageRecords = maxBatchItems + 20;

/// Pushes with the adapters of the app, in their order and over real files.
void main() {
  late Directory root;
  late MemorySettings settings;
  late _Originals originals;
  late CoordinatorTestBackend cloud;
  late SyncCoordinator coordinator;

  String originalPath(int index) => '${root.path}/originals/$index.png';

  void writeOriginal(String path, int shade) {
    final picture = img.Image(width: 40, height: 30);
    img.fill(picture, color: img.ColorRgb8(shade, 80, 40));
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(img.encodePng(picture));
  }

  void putEntries({Map<int, String> images = const {}}) =>
      settings.values[StorageKeys.tagLibraryEntriesData] = jsonEncode([
        for (var index = 0; index < _entries; index++)
          {
            'id': 'entry-$index',
            'name': 'Entry $index',
            'content': 'content $index',
            if (index < _originals)
              'thumbnail': images[index] ?? originalPath(index),
          },
      ]);

  Future<void> saveImages() async {
    final images = List.generate(_usageRecords, savedImage);
    await FixedTagUsageRecordStore().applySync(
      snapshots: {
        for (final (record: _, :snapshot) in images)
          snapshot.fingerprint: snapshot.toJson(),
      },
      usage: [for (final (:record, snapshot: _) in images) record],
    );
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('app-adapters-push-');
    Hive.init('${root.path}/hive');
    settings = MemorySettings();
    originals = _Originals();
    for (var index = 0; index < _originals; index++) {
      writeOriginal(originalPath(index), index);
    }
    putEntries();
    await saveImages();
    for (var index = 0; index < _skills; index++) {
      File('${root.path}/skills/skill-$index/SKILL.md')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '---\nname: skill-$index\ndescription: Test\n---\nBody $index',
        );
    }

    final blobs = VerifiedBlobStore(root);
    final app = createAppCloudSyncAdapterRegistry(
      localStorage: settings,
      vibeLibrary: VibeLibraryStorageService(),
      preciseRefLibrary: PreciseRefLibraryStorageService(),
      onlineFavorites: _NoFavorites(),
      tagLibraryIO: originals,
      tagPreviewCache: CompressedPreviewCache(root, blobs),
      isFfdkjInstalled: () => false,
      recordPendingFfdkjInstallIntent: () async {},
      contentSelection: const CloudSyncContentSelection(),
      agentSkills: AgentSkillsCloudSyncAdapter(
        roots: [
          SkillRoot(source: SkillSource.workspace, path: '${root.path}/skills'),
        ],
        selectedSkillIds: {
          for (var index = 0; index < _skills; index++)
            'workspace:skill-$index',
        },
      ),
    );
    cloud = CoordinatorTestBackend();
    coordinator = SyncCoordinator(
      backend: cloud,
      dataSource: AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry(
          // These need the databases of the app.
          app.adapters.whereNot(
            (adapter) =>
                adapter is GalleryAlbumCloudSyncAdapter ||
                adapter is OnlineFavoritesCloudSyncAdapter ||
                adapter is PreciseRefCloudSyncAdapter ||
                adapter is VibeLibraryCloudSyncAdapter,
          ),
        ),
        root: root,
        blobs: blobs,
      ),
      journalStore: JournalStore(File('${root.path}/journal.json')),
    );
  });

  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  Future<int> previewsInCloud() async => (await cloud.publishedManifest())
      .records
      .where((record) => record.kind == 'resource')
      .length;

  test('what is done only goes up while local data is read', () async {
    final shown = <(int, double?)>[];

    await coordinator.uploadLocal(
      onProgress: (progress) {
        if (progress.phase != SyncPhase.hashing) return;
        final view = mapCloudSyncProgress(progress);
        shown.add((view.completedObjects, view.fraction));
      },
    );

    final counts = [for (final (count, _) in shown) count];
    expect(counts, counts.sorted(Comparable.compare));
    expect(
      counts.last,
      greaterThan(_skills + _originals + _entries + _usageRecords),
    );
    expect(counts.toSet().length, greaterThan(_originals));
    expect({for (final (_, fraction) in shown) fraction}, {null});
  });

  test('an entry can get another image while others are compressed', () async {
    originals.onFirstRead = () {
      // The last one still has to wait for its turn.
      const last = _originals - 1;
      final replacement = originalPath(1000);
      File(originalPath(last)).deleteSync();
      writeOriginal(replacement, 200);
      putEntries(images: {last: replacement});
    };

    await coordinator.uploadLocal();
    expect(await previewsInCloud(), _skills + _originals - 1);

    await coordinator.uploadLocal();
    expect(await previewsInCloud(), _skills + _originals);
  });
}

class _Originals extends TagLibraryIOService {
  void Function()? onFirstRead;

  @override
  Future<Uint8List?> readThumbnail(String filePath) {
    onFirstRead?.call();
    onFirstRead = null;
    return super.readThumbnail(filePath);
  }
}

class _NoFavorites extends Fake
    implements OnlineGalleryLocalFavoritesRepository {}
