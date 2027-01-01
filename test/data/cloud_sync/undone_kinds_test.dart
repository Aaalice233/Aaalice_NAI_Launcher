import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/agent/skill_catalog.dart';
import 'package:nai_launcher/core/cloud_sync/content_selection.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/merge.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/core/utils/novelai_vibe_codec.dart';
import 'package:nai_launcher/core/utils/vibe_library_path_helper.dart';
import 'package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/compressed_preview_cache.dart';
import 'package:nai_launcher/data/cloud_sync/review/review_section.dart';
import 'package:nai_launcher/data/cloud_sync/verified_blob_store.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_link.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/online_gallery/gallery_item.dart';
import 'package:nai_launcher/data/models/online_gallery/online_gallery_favorite_record.dart';
import 'package:nai_launcher/data/models/precise_ref/precise_ref_type_codec.dart';
import 'package:nai_launcher/data/models/prompt/prompt_tag.dart';
import 'package:nai_launcher/data/models/prompt/random_preset.dart';
import 'package:nai_launcher/data/models/prompt/tag_favorite.dart';
import 'package:nai_launcher/data/models/prompt/tag_template.dart';
import 'package:nai_launcher/data/models/prompt_assistant/prompt_assistant_models.dart';
import 'package:nai_launcher/data/models/tag_library/tag_library_category.dart';
import 'package:nai_launcher/data/models/tag_library/tag_library_entry.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/repositories/online_gallery_local_favorites_repository.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:nai_launcher/data/services/tag_library_io_service.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/cloud_sync/coordinator_test_backend.dart';
import '../../core/cloud_sync/record_review.dart';
import '../../helpers/gallery_database_sandbox.dart';
import 'review/review_test_device.dart' show MemorySettings;
import 'review/stored_records.dart';
import 'saved_image.dart';

/// Writes every kind of record into the storage of the app. What an adapter
/// stores in another way than it says would look edited, and never be undone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final sandbox = useGalleryDatabaseSandbox('undone-kinds-');

  late String root;
  late CloudSyncDataAdapterRegistry registry;
  late CoordinatorTestBackend cloud;
  late StoredRecordsDevice there;
  late Completer<void> isWritten;
  late MemorySettings settings;
  late VibeLibraryStorageService vibes;
  late PreciseRefLibraryStorageService references;
  final documents = PathProviderPlatform.instance;

  SyncCoordinator here() => SyncCoordinator(
    backend: cloud,
    dataSource: AppCloudSyncDataSource(
      registry: registry,
      root: Directory('$root/here'),
    ),
    journalStore: JournalStore(File('$root/here/journal.json')),
  );

  /// What the next backup would hold, and the question that a pull can ask.
  Future<Map<(String, String), Object?>> content() async => {
    await for (final record in registry.exportRecords())
      (_kindOf(record), record.id): {
        ...record.data,
        if (record.resource case final file?)
          'file': '${await sha256.bind(file.openRead()).first}',
      },
    ('ffdkj-install-intent intent', 'install'):
        settings.values[StorageKeys.cloudSyncPendingFfdkjInstall],
  };

  Future<void> push(int version) async {
    for (final adapter in there.adapters) {
      adapter.records.clear();
    }
    for (final record in await _records(root, version)) {
      there.adapters
              .singleWhere((adapter) => adapter.id == record.adapterId)
              .records[record.id] =
          record;
    }
    await there.coordinator.uploadLocal();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = sandbox.root.path.replaceAll(r'\', '/');
    PathProviderPlatform.instance = _Documents(root);
    await Hive.openBox<dynamic>(StorageKeys.settingsBox);
    await VibeLibraryPathHelper.instance.setPath('$root/vibes');
    settings = MemorySettings();
    vibes = VibeLibraryStorageService();
    references = PreciseRefLibraryStorageService(
      overrideDirectory: '$root/references',
    );
    final blobs = VerifiedBlobStore(Directory('$root/blobs'));
    final app = createAppCloudSyncAdapterRegistry(
      localStorage: settings,
      vibeLibrary: vibes,
      preciseRefLibrary: references,
      onlineFavorites: OnlineGalleryLocalFavoritesRepository(
        box: await Hive.openBox<dynamic>(StorageKeys.localFavoritesBox),
        legacyStorage: settings,
      ),
      tagLibraryIO: TagLibraryIOService(),
      tagPreviewCache: CompressedPreviewCache(
        Directory('$root/previews'),
        blobs,
      ),
      isFfdkjInstalled: () => false,
      contentSelection: const CloudSyncContentSelection(),
      agentSkills: _skillsIn('$root/skills'),
    );
    _writeSkill('$root/skills', 1);
    isWritten = Completer<void>()..complete();
    registry = CloudSyncDataAdapterRegistry(
      app.adapters,
      afterApply: (_) async {
        if (isWritten.isCompleted) return;
        isWritten.complete();
        await Completer<void>().future;
      },
    );
    cloud = CoordinatorTestBackend();
    there = StoredRecordsDevice(cloud, Directory('$root/there'), [
      for (final adapter in registry.adapters)
        StoredRecords(
          adapter.id,
          (adapter as CloudSyncReviewableAdapter).reviewSections,
        ),
    ]);
  });
  tearDown(() async {
    await references.close();
    await vibes.close();
    await VibeLibraryPathHelper.instance.resetToDefault();
    PathProviderPlatform.instance = documents;
  });

  for (final (operation, pull) in [
    ('pull', (SyncCoordinator it) => it.pullEverything()),
    (
      'merge',
      (SyncCoordinator it) =>
          it.synchronize(resolve: (_) => ConflictChoice.remote),
    ),
  ]) {
    test('a killed $operation is undone for every kind of record', () async {
      await push(1);
      await here().pullEverything();
      final before = await content();
      await push(2);
      for (final adapter in there.adapters) {
        expect(adapter.records, isNotEmpty, reason: '${adapter.id} is missing');
      }
      isWritten = Completer<void>();
      unawaited(pull(here()));
      await isWritten.future;
      final after = await content();
      await push(3);

      await here().recoverPending();

      final written = {
        for (final MapEntry(key: (kind, id), value: record) in after.entries)
          if (!equals(before[(kind, id)]).matches(record, {})) kind,
      };
      expect(written, {
        for (final record in await _records(root, 2))
          // Only lists the Skills that this device backs up.
          if (record.kind != 'selection') _kindOf(record),
      });
      expect(await content(), before);
    });
  }
}

String _kindOf(PortableSyncRecord record) =>
    '${record.adapterId} ${record.kind}';

const _id = '6f1d2c3b-4a59-4e67-8b21-0c9d8e7f6a5b';
const _otherId = '0a1b2c3d-4e5f-4a6b-9c7d-8e9fa0b1c2d3';

/// Everything that is backed up, different in every [version].
Future<List<PortableSyncRecord>> _records(String root, int version) async {
  final time = DateTime.utc(2026, 1, version);
  final timeText = time.toIso8601String();
  PortableSyncRecord record(
    String adapterId,
    String id,
    String kind,
    Map<String, Object?> data, {
    (String, List<int>)? file,
  }) => PortableSyncRecord(
    adapterId: adapterId,
    id: id,
    kind: kind,
    data: jsonDecode(jsonEncode(data)) as Map<String, Object?>,
    resource: switch (file) {
      (final path, final bytes) => PortableSyncResource(
        relativePath: path,
        length: bytes.length,
        openRead: () => Stream.value(bytes),
      ),
      null => null,
    },
  );
  PortableSyncRecord setting(String key, Object value) =>
      record('portable-settings', key, 'setting', {'key': key, 'value': value});
  final fixedTag = FixedTagEntry(
    id: 'positive',
    name: 'name $version',
    content: 'content $version',
    weight: 1 + version / 10,
    categoryId: 'category',
    sortOrder: version,
    createdAt: time,
    updatedAt: time,
  );
  final promptTag = PromptTag(id: 'tag', text: 'text $version');
  final vibe = NovelAiVibeCodec.encodeJson(
    NovelAiVibeCodec.buildSingleMap(
      VibeReference(
        displayName: 'vibe',
        vibeEncoding: base64Encode(utf8.encode('encoding $version')),
        sourceType: VibeSourceType.naiv4vibe,
      ),
      createdAt: time,
    ),
  );
  final favorite = OnlineGalleryFavoriteRecord.fromDetail(
    GalleryDetail(
      item: GalleryItem(
        id: 1,
        title: 'title $version',
        tags: ['tag $version'],
        cover: GalleryMedia(
          id: 'cover',
          previewUrl: 'https://example.com/$version.png',
        ),
      ),
      media: const [
        GalleryMedia(id: 'first', displayUrl: 'https://example.com/1.png'),
      ],
      prompt: 'prompt $version',
      rawTags: ['tag $version'],
    ),
    savedAt: time,
  );
  String hash(String value) => '${sha256.convert(utf8.encode(value))}';
  _writeSkill('$root/their-skills', version);

  return [
    setting(StorageKeys.fontScale, 1 + version / 10),
    setting(
      StorageKeys.fixedTagsData,
      jsonEncode([
        fixedTag,
        fixedTag.copyWith(
          id: 'negative',
          promptType: FixedTagPromptType.negative,
        ),
      ]),
    ),
    setting(
      StorageKeys.fixedTagLinksData,
      jsonEncode([
        FixedTagLink(
          id: 'link $version',
          positiveEntryId: 'positive',
          negativeEntryId: 'negative',
        ).toJson(),
      ]),
    ),
    record('agent-system-prompt', 'custom', 'configuration', {
      'version': 1,
      'customSystemPrompt': 'prompt $version',
      // A backup without one leaves the mode as it is.
      'systemPromptMode': version == 1 ? 'override' : null,
    }),
    ...await _skillsIn('$root/their-skills').exportRecords().toList(),
    record('gallery-blacklist', 'unified', 'rules', {
      'revision': version,
      'desiredTags': ['tag$version'],
      'tombstones': ['removed$version'],
    }),
    for (final id in ['category', 'parent'])
      record('user-tag-library', 'category:$id', 'category', {
        'category': TagLibraryCategory(
          id: id,
          name: '$id $version',
          parentId: id == 'parent' ? null : 'parent',
          sortOrder: version,
          createdAt: time,
        ).toJson(),
      }),
    record('user-tag-library', 'entry:entry', 'entry', {
      'entry': TagLibraryEntry(
        id: 'entry',
        name: 'name $version',
        content: 'content $version',
        tags: ['tag $version'],
        categoryId: version.isOdd ? 'category' : 'parent',
        sortOrder: version,
        useCount: version,
        isFavorite: version.isOdd,
        lastUsedAt: time,
        createdAt: time,
        updatedAt: time,
      ).toJson()..remove('thumbnail'),
    }),
    record('tag-favorites', _id, 'item', {
      'value': TagFavorite(
        id: _id,
        tag: promptTag,
        createdAt: time,
        notes: 'notes $version',
      ).toJson(),
      'storage': 'map',
    }),
    record('tag-templates', _id, 'item', {
      'value': TagTemplate(
        id: _id,
        name: 'name $version',
        description: 'description $version',
        tags: [promptTag],
        createdAt: time,
        updatedAt: time,
      ).toJson(),
      'storage': 'map',
    }),
    for (final id in [_id, _otherId])
      record('random-presets', id, 'item', {
        'value': RandomPreset(
          id: id,
          name: 'name $version',
          description: 'description $version',
          createdAt: time,
          updatedAt: time,
        ).toJson(),
        'storage': 'json',
      }),
    record('random-presets', 'selected_preset_id', 'item', {
      'value': version.isOdd ? _id : _otherId,
      'storage': 'string',
    }),
    record('shortcuts', 'shortcut_config', 'item', {
      'value': ShortcutConfig(
        bindings: {
          'id': ShortcutBinding(
            id: 'id',
            actionKey: 'action',
            defaultShortcut: 'ctrl+a',
            customShortcut: 'ctrl+$version',
          ),
        },
      ).toJson(),
      'storage': 'json',
    }),
    record('prompt-assistant-profile', 'user-rules', 'profile', {
      'rules': [
        PromptRuleTemplate(
          id: 'rule',
          name: 'name $version',
          taskType: AssistantTaskType.translate,
          content: 'content $version',
        ).toJson(),
      ],
    }),
    record(
      'online-gallery-favorites',
      'favorite-${hash(favorite.stableKey)}',
      'favorite',
      {'record': favorite.toMap(), 'stableKey': favorite.stableKey},
    ),
    for (final id in ['album', 'parent'])
      record('gallery-albums', 'album-${hash(id)}', 'album', {
        'albumId': id,
        'name': '$id $version',
        'description': 'description $version',
        'parentId': id == 'parent' || version.isOdd ? null : 'parent',
        'sortOrder': version,
        'coverPath': 'covers/$version.png',
        'createdAt': version,
        'updatedAt': version,
        'images': ['images/$version.png'],
      }),
    for (var index = 0; index < version; index++)
      if (savedImage(index * 2) case (
        record: final image,
        :final snapshot,
      )) ...[
        record('fixed-tag-usage', 'snapshot:${image.fingerprint}', 'snapshot', {
          'fingerprint': image.fingerprint,
          'snapshot': snapshot.toJson(),
        }),
        record('fixed-tag-usage', 'usage:${image.contentHash}', 'usage', {
          'contentHash': image.contentHash,
          'fingerprint': image.fingerprint,
          'recordedAt': image.recordedAt.millisecondsSinceEpoch,
        }),
      ],
    for (final id in ['category', 'parent'])
      record('vibe-library', 'category:$id', 'category', {
        'categoryId': id,
        'name': '$id $version',
        'parentId': id == 'parent' ? null : 'parent',
        'sortOrder': version,
        'createdAt': timeText,
      }),
    record(
      'vibe-library',
      'entry:$_id',
      'entry',
      {
        'entryId': _id,
        'name': 'name $version',
        'categoryId': version.isOdd ? 'category' : 'parent',
        'tags': ['tag $version'],
        'isFavorite': version.isOdd,
        'usedCount': version,
        'lastUsedAt': timeText,
        'createdAt': timeText,
        'fileName': '$_id.naiv4vibe',
      },
      file: ('vibe/$_id/original.naiv4vibe', utf8.encode(vibe)),
    ),
    record(
      'precise-ref-library',
      _id,
      'entry',
      {
        'name': 'name $version',
        ...encodePreciseRefType(
          version.isOdd ? PreciseRefType.costume : PreciseRefType.style,
        ),
        'strength': version / 10,
        'fidelity': version / 20,
        'isFavorite': version.isOdd,
        'usedCount': version,
        'lastUsedAt': timeText,
        'createdAt': timeText,
      },
      file: ('precise-ref/$_id/original', _picture(version)),
    ),
    if (version > 1)
      record('ffdkj-install-intent', 'install', 'intent', {
        'installed': true,
        'requiresConfirmation': true,
      }),
  ];
}

Uint8List _picture(int shade) {
  final picture = img.Image(width: 8, height: 8);
  img.fill(picture, color: img.ColorRgb8(shade, 80, 40));
  return img.encodePng(picture);
}

AgentSkillsCloudSyncAdapter _skillsIn(String folder) =>
    AgentSkillsCloudSyncAdapter(
      roots: [SkillRoot(source: SkillSource.workspace, path: folder)],
      selectedSkillIds: const {'workspace:skill'},
    );

void _writeSkill(String folder, int version) => File('$folder/skill/SKILL.md')
  ..createSync(recursive: true)
  ..writeAsStringSync(
    '---\nname: skill\ndescription: Test\n---\nBody $version',
  );

class _Documents extends PathProviderPlatform {
  _Documents(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}
