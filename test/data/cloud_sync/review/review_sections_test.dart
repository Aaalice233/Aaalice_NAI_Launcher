import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/change_review.dart';
import 'package:nai_launcher/core/cloud_sync/content_selection.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/compressed_preview_cache.dart';
import 'package:nai_launcher/data/cloud_sync/gallery_album_cloud_sync_adapter.dart';
import 'package:nai_launcher/data/cloud_sync/review/app_review_sections.dart';
import 'package:nai_launcher/data/cloud_sync/review/review_section.dart';
import 'package:nai_launcher/data/cloud_sync/review/setting_review_section.dart';
import 'package:nai_launcher/data/cloud_sync/review/silent_review_section.dart';
import 'package:nai_launcher/data/cloud_sync/review/skill_review_section.dart';
import 'package:nai_launcher/data/cloud_sync/verified_blob_store.dart';
import 'package:nai_launcher/data/repositories/online_gallery_local_favorites_repository.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:nai_launcher/data/services/tag_library_io_service.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';

import '../../../core/cloud_sync/coordinator_test_backend.dart';
import '../../../core/cloud_sync/record_review.dart';
import 'review_test_device.dart';
import 'stored_records.dart';

void main() {
  late Directory root;
  late CoordinatorTestBackend backend;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('review-sections-');
    backend = CoordinatorTestBackend();
  });
  tearDown(() => root.delete(recursive: true));

  (SyncCoordinator, StoredRecords) device(
    String name,
    String adapterId,
    List<ReviewSection> sections,
  ) {
    final records = StoredRecords(adapterId, sections);
    final directory = Directory('${root.path}/$name');
    return (
      SyncCoordinator(
        backend: backend,
        dataSource: AppCloudSyncDataSource(
          registry: CloudSyncDataAdapterRegistry([records]),
          root: directory,
        ),
        journalStore: JournalStore(File('${directory.path}/journal.json')),
      ),
      records,
    );
  }

  /// Syncs what [before] sets up, pushes [there] from another device after
  /// [here] changed on this one, and returns what a pull has to say.
  Future<(List<CloudSyncItemChange>, SyncCoordinator, StoredRecords)> pull(
    String adapterId,
    List<ReviewSection> sections, {
    required void Function(StoredRecords records) before,
    void Function(StoredRecords records)? here,
    required void Function(StoredRecords records) there,
  }) async {
    final (mine, records) = device('here', adapterId, sections);
    final (other, otherRecords) = device('there', adapterId, sections);
    before(records);
    await mine.uploadLocal();
    await other.pullEverything();
    here?.call(records);
    there(otherRecords);
    await other.uploadLocal();
    final result = await mine.pull();
    return (result.review.changes, mine, records);
  }

  for (final (name, keys, units) in [
    ('app', portableSettingKeys, appSettingUnits),
    (
      'online gallery',
      portableOnlineGallerySettingKeys,
      onlineGallerySettingUnits,
    ),
  ]) {
    test('every synced $name setting belongs to exactly one unit', () {
      final listed = [for (final SettingUnit(:keys) in units) ...keys];
      expect(listed.toSet(), keys);
      expect(listed, hasLength(keys.length));
      expect({for (final unit in units) unit.type}, hasLength(units.length));
    });
  }

  test('albums compare their members and stay below their parents', () async {
    final albums = GalleryAlbumCloudSyncAdapter(
      readAlbums: () async => const [],
      readMemberPaths: () async => const {},
      applyAlbums: (_, _) async {},
      getRootPath: () async => null,
    );
    void put(
      StoredRecords records,
      String id, {
      List<String> images = const [],
      String? parentId,
      String? cover,
      int order = 0,
    }) => records.put(albumRecordId(id), 'album', {
      'albumId': id,
      'name': id,
      'description': null,
      'parentId': parentId,
      'sortOrder': order,
      'coverPath': cover,
      'createdAt': 1,
      'updatedAt': DateTime.now().microsecondsSinceEpoch,
      'images': images,
    });

    final (changes, mine, records) = await pull(
      albums.id,
      albums.reviewSections,
      before: (records) {
        put(records, 'same', images: ['1', '2'], cover: '1');
        put(records, 'grows', images: ['1'], cover: '1', order: 1);
      },
      there: (records) {
        put(records, 'same', images: ['2', '1']);
        put(records, 'grows', images: ['1', '2'], parentId: 'new', order: 1);
        put(records, 'new', order: 2);
      },
    );

    expect(changes.kinds, {
      'grows': 'modified cloud ticked',
      'new': 'added cloud ticked',
    });
    expect(
      [
        for (final detail in changes.named('grows').details)
          (detail.field, detail.local, detail.remote),
      ],
      [
        (CloudSyncDetailField.category, null, 'new'),
        (CloudSyncDetailField.images, 1, 2),
      ],
    );
    await mine.confirmPull({changes.named('grows').id});
    expect(records.records.keys, [
      albumRecordId('same'),
      albumRecordId('grows'),
      albumRecordId('new'),
    ]);
    for (final id in ['same', 'grows']) {
      expect(records.records[albumRecordId(id)]!.data['coverPath'], '1');
    }
  });

  test('Vibe and precise references compare files, not counters', () async {
    final vibes = VibeLibraryCloudSyncAdapter(VibeLibraryStorageService());
    void put(StoredRecords records, String id, String file, int used) =>
        records.put('entry:$id', 'entry', {
          'entryId': id,
          'name': id,
          'categoryId': null,
          'tags': <String>[],
          'isFavorite': false,
          'usedCount': used,
          'lastUsedAt': null,
          'createdAt': '2026-01-01T00:00:00.000Z',
          'fileName': '$id.naiv4vibe',
        }, content: file);

    final (changes, mine, records) = await pull(
      vibes.id,
      vibes.reviewSections,
      before: (records) {
        put(records, 'used', 'file', 0);
        put(records, 'encoded', 'file', 0);
      },
      there: (records) {
        put(records, 'used', 'file', 9);
        put(records, 'encoded', 'elif', 9);
      },
    );

    expect(changes.kinds, {'encoded': 'modified cloud ticked'});
    expect(changes.single.details.single.field, CloudSyncDetailField.file);
    await mine.confirmPull({changes.single.id});
    expect(records.records['entry:used']!.data['usedCount'], 0);
    expect(records.records['entry:encoded']!.data['usedCount'], 0);
    expect(
      await records.records['entry:encoded']!.resource!
          .openRead()
          .expand((part) => part)
          .toList(),
      'elif'.codeUnits,
    );
  });

  test('Vibes stay when the category they were moved out of goes', () async {
    final vibes = VibeLibraryCloudSyncAdapter(VibeLibraryStorageService());
    void category(StoredRecords records, String id, String? parent) =>
        records.put('category:$id', 'category', {
          'categoryId': id,
          'name': id,
          'parentId': parent,
          'sortOrder': 0,
        });
    void vibe(StoredRecords records, String? category) => records.put(
      'entry:vibe',
      'entry',
      {'entryId': 'vibe', 'name': 'vibe', 'categoryId': category},
      content: 'file',
    );

    final (changes, mine, records) = await pull(
      vibes.id,
      vibes.reviewSections,
      before: (records) {
        category(records, 'parent', null);
        category(records, 'child', 'parent');
        vibe(records, 'parent');
      },
      there: (records) {
        records.remove('category:parent');
        category(records, 'child', null);
        vibe(records, null);
      },
    );
    await mine.confirmPull({changes.named('parent').id});

    expect(records.records, isNot(contains('category:parent')));
    expect(records.records['category:child']!.data['parentId'], isNull);
    expect(records.records['entry:vibe']!.data['categoryId'], isNull);
    expect((await mine.pull()).review.changes, isEmpty);
  });

  group('the outfit preference of a precise reference', () {
    final references = PreciseRefCloudSyncAdapter(
      PreciseRefLibraryStorageService(),
    );
    void put(
      StoredRecords records, {
      String name = 'reference',
      String type = 'characterAndStyle',
      bool? sameOutfit,
    }) => records.put('reference', 'entry', {
      'name': name,
      'type': type,
      'preferSameOutfit': ?sameOutfit,
    }, content: 'image');

    test('is shown when it was turned off elsewhere', () async {
      final (changes, mine, records) = await pull(
        references.id,
        references.reviewSections,
        before: put,
        there: (records) => put(records, sameOutfit: false),
      );

      expect(changes.kinds, {'reference': 'modified cloud ticked'});
      final detail = changes.single.details.single;
      expect(
        (detail.field, detail.local, detail.remote),
        (CloudSyncDetailField.sameOutfit, true, false),
      );
      await mine.confirmPull({changes.single.id});
      expect(records.records['reference']!.data['preferSameOutfit'], false);
    });

    test('counts as an edit when it was turned off here', () async {
      final (changes, _, _) = await pull(
        references.id,
        references.reviewSections,
        before: put,
        here: (records) => put(records, sameOutfit: false),
        there: (records) => put(records, name: 'renamed'),
      );

      expect(changes.single.origin, CloudSyncChangeOrigin.both);
      expect(changes.single.selectedByDefault, isFalse);
    });

    test('is the same whether it is stored or follows from the type', () async {
      for (final (type, preference) in [
        ('characterAndStyle', true),
        ('character', false),
        ('style', false),
      ]) {
        final (changes, _, _) = await pull(
          references.id,
          references.reviewSections,
          before: (records) => put(records, type: type),
          there: (records) => put(records, type: type, sameOutfit: preference),
        );
        expect(changes, isEmpty, reason: type);
      }
    });
  });

  group('random presets', () {
    void preset(StoredRecords records, String id, Object? categories) =>
        records.put(id, 'item', {
          'storage': 'json',
          'value': {'id': id, 'name': id, 'categories': categories},
        });
    void select(StoredRecords records, String id) => records.put(
      'selected_preset_id',
      'item',
      {'storage': 'string', 'value': id},
    );
    void ownPreset(StoredRecords records) {
      preset(records, 'default', ['here']);
      preset(records, 'mine', ['here']);
      select(records, 'mine');
    }

    test('come along when they are selected', () async {
      final (changes, mine, records) = await pull(
        'random-presets',
        randomPresetSections('random-presets'),
        before: ownPreset,
        there: (records) {
          preset(records, 'default', ['there']);
          preset(records, 'other', ['there']);
          select(records, 'other');
        },
      );

      expect(changes.kinds, {
        'selectedRandomPreset': 'modified cloud ticked',
        'other': 'added cloud ticked',
      });
      final selected = changes.first;
      expect(selected.details.single.local, 'mine');
      expect(selected.details.single.remote, 'other');
      await mine.confirmPull({selected.id});
      expect(records.records['selected_preset_id']!.data['value'], 'other');
      expect(records.records.keys, contains('other'));
      expect(
        (records.records['default']!.data['value']! as Map)['categories'],
        ['here'],
      );
    });

    test('stay selected when it is the built-in one', () async {
      final (changes, mine, records) = await pull(
        'random-presets',
        randomPresetSections('random-presets'),
        before: ownPreset,
        there: (records) => select(records, 'default'),
      );

      expect(changes.kinds, {'selectedRandomPreset': 'modified cloud ticked'});
      await mine.confirmPull({changes.single.id});
      expect(records.records['selected_preset_id']!.data['value'], 'default');
    });
  });

  test('tags are compared by what they say, not by their ids', () async {
    void put(StoredRecords records, String text, String tagId) =>
        records.put('template', 'item', {
          'storage': 'map',
          'value': {
            'id': 'template',
            'name': 'template',
            'tags': [
              {'id': tagId, 'text': text, 'weight': 1.0},
            ],
          },
        });

    final (same, _, _) = await pull(
      'tag-templates',
      tagTemplateSections('tag-templates'),
      before: (records) => put(records, '1girl', 'one'),
      there: (records) => put(records, '1girl', 'two'),
    );
    expect(same, isEmpty);
  });

  test('taking one Skill lists it with those already here', () async {
    void put(StoredRecords records, Map<String, String> skills) {
      records.records.clear();
      records.put('selection', 'selection', {
        'version': 1,
        'skillIds': skills.keys.toList(),
      });
      for (final MapEntry(key: id, value: content) in skills.entries) {
        records.put(id, 'skill', {
          'version': 1,
          'skillId': id,
          'name': id.split(':').last,
          'source': id.split(':').first,
        }, content: content);
      }
    }

    final (changes, mine, records) = await pull(
      'agent-skills',
      const [SkillReviewSection('agent-skills')],
      before: (records) =>
          put(records, {'workspace:a': 'a', 'workspace:b': 'b'}),
      there: (records) => put(records, {
        'workspace:a': 'changed',
        'workspace:c': 'c',
        'workspace:d': 'd',
      }),
    );

    expect(changes.kinds, {
      'a': 'modified cloud ticked',
      'c': 'added cloud ticked',
      'd': 'added cloud ticked',
    });
    await mine.confirmPull({changes.named('c').id});
    expect(records.records['selection']!.data['skillIds'], [
      'workspace:a',
      'workspace:b',
      'workspace:c',
    ]);
    expect(records.records.keys, isNot(contains('workspace:d')));
  });

  test('bookkeeping is joined without asking', () async {
    final (changes, _, records) = await pull(
      'usage',
      [
        SilentReviewSection(
          CloudSyncItemCategory.fixedTags,
          returnsOnceRemoved: (record) => record.kind == 'snapshot',
        ),
      ],
      before: (records) => records
        ..put('kept', 'usage', {'by': 'both'})
        ..put('removed-here', 'usage', {'by': 'both'})
        ..put('shared', 'snapshot', {'by': 'both'}),
      here: (records) => records
        ..put('kept', 'usage', {'by': 'here'})
        ..put('only-here', 'usage', {'by': 'here'})
        ..remove('removed-here')
        ..remove('shared'),
      there: (records) => records
        ..put('new', 'usage', {'by': 'there'})
        ..remove('kept'),
    );

    expect(changes, isEmpty);
    expect(records.records.keys, {'kept', 'only-here', 'shared', 'new'});
    expect(records.records['kept']!.data, {'by': 'here'});
  });

  for (final (what, edit) in <(String, void Function(StoredRecords))>[
    ('edits', (records) => records.put('a', 'file', {}, content: 'just now')),
    ('deletions', (records) => records.remove('a')),
  ]) {
    test('$what of files stay when the adapter describes nothing', () async {
      final (changes, coordinator, records) = await pull(
        'files',
        const [],
        before: (records) => records
          ..put('a', 'file', {}, content: 'old')
          ..put('b', 'file', {}, content: 'old'),
        there: (records) => records
          ..put('a', 'file', {}, content: 'new')
          ..put('b', 'file', {}, content: 'new'),
      );
      edit(records);
      final kept = records.records['a'];

      final outcome = await coordinator.confirmPull({
        for (final change in changes) change.id,
      });

      expect(outcome.keptIds, {'files/a'});
      expect(records.records['a'], same(kept));
      final taken = records.records['b']!.resource!.openRead();
      expect(await utf8.decodeStream(taken), 'new');
    });
  }

  test('bookkeeping that grows all the time does not hold up a pull', () async {
    var added = 0;
    final (_, _, records) = await pull(
      'usage',
      const [SilentReviewSection(CloudSyncItemCategory.fixedTags)],
      before: (records) => records.put('first', 'usage', {}),
      here: (records) =>
          records.beforeExport = () =>
              records.put('here-${added++}', 'usage', {}),
      there: (records) => records.put('there', 'usage', {}),
    );

    expect(records.records.keys, {
      'first',
      'there',
      for (var index = 0; index < added; index++) 'here-$index',
    });
  });

  test('records an adapter forgot to describe are never dropped', () async {
    void put(StoredRecords records, String key, int value) =>
        records.put(key, 'setting', {'value': value});
    final (changes, mine, records) = await pull(
      'settings',
      const [
        SettingReviewSection(
          CloudSyncItemCategory.settings,
          keys: {'known'},
          units: [],
        ),
      ],
      before: (records) {
        for (final key in ['known', 'edited', 'removed']) {
          put(records, key, 1);
        }
      },
      there: (records) {
        put(records, 'known', 2);
        put(records, 'edited', 2);
        records.remove('removed');
        put(records, 'only-there', 2);
      },
    );

    expect(changes.kinds, {
      'known': 'modified cloud ticked',
      'edited': 'modified cloud ticked',
      'removed': 'deleted cloud',
    });
    await mine.confirmPull({changes.named('known').id});
    expect(
      {for (final record in records.records.values) record.id: record.data},
      {
        'known': {'value': 2},
        'edited': {'value': 1},
        'removed': {'value': 1},
      },
    );
  });

  test('an adapter that describes nothing is still asked about', () async {
    final (changes, _, _) = await pull(
      'later',
      const [],
      before: (_) {},
      there: (_) {},
    );
    expect(changes, isEmpty);

    final adapter = _Undescribed();
    final mine = SyncCoordinator(
      backend: backend,
      dataSource: AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: Directory('${root.path}/undescribed'),
      ),
      journalStore: JournalStore(File('${root.path}/undescribed/journal.json')),
    );
    await mine.uploadLocal();
    adapter.text = 'edited';
    final result = await mine.pull();
    expect(result.review.changes.kinds, {'note': 'modified local'});
  });

  test('every adapter of the app describes its records', () {
    final registry = createAppCloudSyncAdapterRegistry(
      localStorage: MemorySettings(),
      vibeLibrary: VibeLibraryStorageService(),
      preciseRefLibrary: PreciseRefLibraryStorageService(),
      onlineFavorites: _NoFavorites(),
      tagLibraryIO: TagLibraryIOService(),
      tagPreviewCache: CompressedPreviewCache(root, VerifiedBlobStore(root)),
      isFfdkjInstalled: () => false,
      recordPendingFfdkjInstallIntent: () async {},
      contentSelection: const CloudSyncContentSelection(),
      agentSkills: AgentSkillsCloudSyncAdapter(
        roots: const [],
        selectedSkillIds: const {},
      ),
    );

    expect(registry.adapters, hasLength(16));
    for (final adapter in registry.adapters) {
      expect(adapter, isA<CloudSyncReviewableAdapter>(), reason: adapter.id);
      expect(
        (adapter as CloudSyncReviewableAdapter).reviewSections,
        isNotEmpty,
        reason: adapter.id,
      );
    }
  });
}

String albumRecordId(String albumId) =>
    'album-${sha256.convert(utf8.encode(albumId))}';

class _NoFavorites extends Fake
    implements OnlineGalleryLocalFavoritesRepository {}

class _Undescribed extends ValidatingCloudSyncDataAdapter {
  String text = 'original';

  @override
  String get id => 'undescribed';
  @override
  Set<String> get allowedKinds => const {'note'};
  @override
  Stream<PortableSyncRecord> exportRecords() => Stream.value(
    PortableSyncRecord(
      adapterId: id,
      id: 'note',
      kind: 'note',
      data: {'text': text},
    ),
  );
  @override
  Future<void> apply(List<PortableSyncRecord> records) async {}
}
