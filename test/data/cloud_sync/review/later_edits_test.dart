import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/content_selection.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/compressed_preview_cache.dart';
import 'package:nai_launcher/data/cloud_sync/review/review_section.dart';
import 'package:nai_launcher/data/cloud_sync/review/snapshot_reviewer.dart';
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
import 'package:nai_launcher/data/repositories/online_gallery_local_favorites_repository.dart';
import 'package:nai_launcher/data/services/precise_ref_library_storage_service.dart';
import 'package:nai_launcher/data/services/tag_library_io_service.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/presentation/providers/fixed_tags_provider.dart';

import '../../../core/cloud_sync/coordinator_test_backend.dart';
import '../../../core/cloud_sync/record_review.dart';
import '../../../core/cloud_sync/sync_test_device.dart';
import 'review_test_device.dart';
import 'stored_records.dart';

typedef _Record = ({String id, String kind, Map<String, Object?> data});

/// What a pull made of a record, and what a later sync finds.
typedef _Case = ({_Record? before, _Record pulled, _Record now});

/// What is in place of [field], which is a path into the data of a record.
typedef _Variant<T> = ({String field, T value});

/// The sync after a pull that was killed undoes what that wrote, but leaves
/// alone what was edited since.
void main() {
  late Directory root;
  late CloudSyncDataAdapterRegistry registry;
  late Map<String, List<ReviewSection>> sections;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('later-edits-');
    registry = createAppCloudSyncAdapterRegistry(
      localStorage: MemorySettings(),
      vibeLibrary: VibeLibraryStorageService(),
      preciseRefLibrary: PreciseRefLibraryStorageService(),
      onlineFavorites: _NoFavorites(),
      tagLibraryIO: TagLibraryIOService(),
      tagPreviewCache: CompressedPreviewCache(root, VerifiedBlobStore(root)),
      isFfdkjInstalled: () => false,
      contentSelection: const CloudSyncContentSelection(),
      agentSkills: AgentSkillsCloudSyncAdapter(
        roots: const [],
        selectedSkillIds: const {},
      ),
    );
    sections = {
      for (final adapter in registry.adapters)
        adapter.id: (adapter as CloudSyncReviewableAdapter).reviewSections,
    };
  });
  tearDown(() => root.delete(recursive: true));

  /// The names of those [cases] that the next sync takes for edited.
  Future<Set<String>> findEdited(
    String adapterId,
    Map<String, _Case> cases, {
    Map<_Record, String> files = const {},
    Future<void> Function(SyncCoordinator coordinator)? pull,
  }) async {
    // Many cases are about the same record, so each has an adapter of its own.
    List<StoredRecords> adapters() => [
      for (var index = 0; index < cases.length; index++)
        StoredRecords('$adapterId-$index', sections[adapterId]!),
    ];
    final backend = CoordinatorTestBackend();
    final directory = await root.createTemp();
    final here = StoredRecordsDevice(
      backend,
      Directory('${directory.path}/here'),
      [...adapters(), StoredRecords('other', const [])],
    );
    final there = StoredRecordsDevice(
      backend,
      Directory('${directory.path}/there'),
      [...adapters(), StoredRecords('other', const [])],
    );
    Map<String, _Record> around(_Record? record) => {
      for (final it in [...?_surroundings[adapterId], ?record]) it.id: it,
    };
    void fill(StoredRecordsDevice device, _Record? Function(_Case) choose) {
      for (final (index, it) in cases.values.indexed) {
        final records = device.adapters[index]..records.clear();
        for (final record in around(choose(it)).values) {
          records.put(
            record.id,
            record.kind,
            record.data,
            content: files[record],
          );
        }
      }
    }

    Future<void> push(String other) async {
      there.adapters.last.put('other', 'other', {'text': other});
      await there.coordinator.uploadLocal();
    }

    fill(there, (it) => it.before);
    await push('before');
    await here.coordinator.pullEverything();
    fill(there, (it) => it.pulled);
    await push('pulled');
    await here.killAfterWriting(
      () => (pull ?? (it) => it.pullEverything())(here.coordinator),
    );
    // Otherwise the pull would go on.
    await push('later');
    fill(here, (it) => it.now);

    await here.coordinator.recoverPending();

    final edited = <String>{};
    for (final (index, MapEntry(key: name, value: it))
        in cases.entries.indexed) {
      final left = here.adapters[index].records[it.now.id];
      final file = left?.resource?.openRead();
      final content = (
        data: left?.data,
        file: file == null ? null : await utf8.decodeStream(file),
      );
      final before = around(it.before)[it.now.id];
      if (equals(it.now.data).matches(content.data, {}) &&
          content.file == files[it.now]) {
        edited.add(name);
      } else {
        expect(content.data, before?.data, reason: name);
        expect(content.file, files[before], reason: name);
      }
    }
    return edited;
  }

  /// Whether a record is taken for edited. To sync it like [findEdited] would
  /// take too long for every field of everything.
  Future<bool> isEdited(String adapterId, _Case it) async {
    ReviewSide having(_Record? record) => ReviewSide(
      const CloudSyncSnapshotData.empty(),
      DecodedPortableSnapshot(
        {
          if (record != null)
            record.id: PortableSyncRecord(
              adapterId: adapterId,
              id: record.id,
              kind: record.kind,
              data: jsonDecode(jsonEncode(record.data)) as Map<String, Object?>,
            ),
        },
        {if (record != null) record.id: const []},
        const {},
      ),
    );
    final edited = await SnapshotReviewer(registry).editedApartFrom(
      having(it.before),
      having(it.now),
      target: having(it.pulled),
      adapterIds: {adapterId},
      filesMayBeLost: true,
    );
    return edited.isNotEmpty;
  }

  /// The fields of those [variants] of any sample that are not taken for
  /// edited, by adapter.
  Future<Map<String, Set<String>>> findMissed(
    Iterable<_Variant<_Case>> Function(_Record sample) variants,
  ) async {
    final missed = <String, Set<String>>{};
    for (final MapEntry(key: adapterId, value: samples) in _samples.entries) {
      for (final (index, sample) in samples.indexed) {
        for (final (:field, :value) in variants(sample)) {
          if (await isEdited(adapterId, value)) continue;
          (missed[adapterId] ??= {}).add('$index: $field');
        }
      }
    }
    return missed;
  }

  /// Whether a pull would show no difference between the two either.
  bool looksTheSame(String adapterId, _Record one, _Record other) {
    ReviewItem read(_Record record) => sections[adapterId]!.first.items([
      ReviewRecord(
        record.id,
        PortableSyncRecord(
          adapterId: adapterId,
          id: record.id,
          kind: record.kind,
          data: record.data,
        ),
      ),
    ]).single;
    return ReviewItem.same(read(one), read(other));
  }

  test('there is a sample of everything the app syncs', () {
    expect(_samples.keys.toSet(), sections.keys.toSet());
  });

  test('nothing that stayed as it was is edited', () async {
    for (final MapEntry(key: adapterId, value: samples) in _samples.entries) {
      for (final sample in samples) {
        final before = _unlikeRecord(sample);
        for (final it in <_Case>[
          (before: before, pulled: sample, now: before),
          (before: null, pulled: sample, now: sample),
        ]) {
          expect(await isEdited(adapterId, it), isFalse, reason: '${it.now}');
        }
      }
    }
  });

  test('no change to a field is missed', () async {
    final missed = await findMissed((sample) sync* {
      for (final (:field, :value) in _changes(sample.data)) {
        yield (
          field: field,
          value: (
            before: null,
            pulled: sample,
            now: (id: sample.id, kind: sample.kind, data: value),
          ),
        );
      }
    });

    expect(missed, _notCompared);
  });

  // All of a record is stored at once, so only the user can mix two versions.
  for (final isPulled in [true, false]) {
    final (rest, other) = isPulled
        ? ('the pull', 'before it')
        : ('before a pull', 'the pull');
    test('a record from $rest with a field from $other is edited', () async {
      final missed = await findMissed((sample) sync* {
        final before = _unlikeRecord(sample);
        final mixtures = isPulled
            ? _mixtures(sample.data, before.data)
            : _mixtures(before.data, sample.data);
        for (final (:field, :value) in mixtures) {
          yield (
            field: field,
            value: (
              before: before,
              pulled: sample,
              now: (id: sample.id, kind: sample.kind, data: value),
            ),
          );
        }
      });

      expect(missed, {..._notCompared, if (isPulled) ..._keptWhenWritten});
    });
  }

  group('a precise reference', () {
    _Case change(Map<String, Object?> from, Map<String, Object?> to) => (
      before: _reference({...from, 'name': 'before'}),
      pulled: _reference(from),
      now: _reference(to),
    );

    test('shows that its outfit preference or type was changed', () async {
      final outfit = encodePreciseRefType(PreciseRefType.costume);
      final cases = {
        'turned off where it was on without being stored': change(
          encodePreciseRefType(PreciseRefType.characterAndStyle),
          encodePreciseRefType(
            PreciseRefType.characterAndStyle,
            preferSameOutfit: false,
          ),
        ),
        'turned on where it was off without being stored': change(
          encodePreciseRefType(PreciseRefType.character),
          encodePreciseRefType(
            PreciseRefType.character,
            preferSameOutfit: true,
          ),
        ),
        'forgotten when the type changed twice': change(
          encodePreciseRefType(
            PreciseRefType.character,
            preferSameOutfit: true,
          ),
          encodePreciseRefType(PreciseRefType.character),
        ),
        'no outfit anymore': change(
          outfit,
          encodePreciseRefType(PreciseRefType.character),
        ),
        'an outfit now': change(
          encodePreciseRefType(PreciseRefType.character),
          outfit,
        ),
        'turned off for a type that was not there before the pull': (
          before: _reference(encodePreciseRefType(PreciseRefType.style)),
          pulled: _reference(
            encodePreciseRefType(
              PreciseRefType.character,
              preferSameOutfit: true,
            ),
          ),
          now: _reference(
            encodePreciseRefType(
              PreciseRefType.character,
              preferSameOutfit: false,
            ),
          ),
        ),
      };

      expect(
        await findEdited('precise-ref-library', cases),
        cases.keys.toSet(),
      );
    });

    test('is the same whether its preference is stored or not', () async {
      final cases = {
        for (final type in PreciseRefType.values)
          for (final isStored in [true, false])
            '$type, $isStored': change(
              encodePreciseRefType(
                type,
                preferSameOutfit: isStored
                    ? type.effectiveSameOutfitPreference(null) ?? true
                    : null,
              ),
              encodePreciseRefType(
                type,
                preferSameOutfit: isStored
                    ? null
                    : type.effectiveSameOutfitPreference(null) ?? true,
              ),
            ),
      };

      expect(await findEdited('precise-ref-library', cases), isEmpty);
    });

    test('that is changed while a pull is prepared stays', () async {
      final type = encodePreciseRefType(PreciseRefType.characterAndStyle);
      final changed = _reference(
        encodePreciseRefType(
          PreciseRefType.characterAndStyle,
          preferSameOutfit: false,
        ),
      );
      final backend = UnreliableHeadBackend();
      StoredRecordsDevice device(String name) =>
          StoredRecordsDevice(backend, Directory('${root.path}/$name'), [
            StoredRecords(
              'precise-ref-library',
              sections['precise-ref-library']!,
            ),
          ]);
      final here = device('here');
      final there = device('there');
      void put(StoredRecordsDevice device, _Record record) =>
          device.adapters.single.put(record.id, record.kind, record.data);
      put(here, _reference(type));
      await here.coordinator.uploadLocal();
      await there.coordinator.pullEverything();
      put(there, _reference({...type, 'name': 'theirs'}));
      await there.coordinator.uploadLocal();
      final coordinator = here.coordinator;
      final changes = (await coordinator.pull()).review.changes;
      // The pull asks for HEAD again right before it writes.
      backend.offline = () async {
        if (await here.journal.read() != null) put(here, changed);
        return false;
      };

      final outcome = await coordinator.confirmPull({changes.single.id});

      expect(outcome.keptIds, {changes.single.id});
      final left = here.adapters.single.records.values.single;
      expect(left.data, changed.data);
    });
  });

  for (final (adapterId, mixes) in [
    // The entry names the file, so storing it replaces both.
    ('vibe-library', false),
    // These put the file in its place first, and store the rest after that.
    ('precise-ref-library', true),
    ('user-tag-library', true),
  ]) {
    test('a write ${mixes ? 'can leave' : 'never leaves'} the file of one '
        'version of $adapterId with the fields of another', () async {
      final pulled = _samples[adapterId]!.first;
      final before = _unlikeRecord(pulled);
      _Record copyOf(_Record record) =>
          (id: record.id, kind: record.kind, data: {...record.data});
      final withNewFile = copyOf(before);
      final withOldFile = copyOf(pulled);
      final withMyFile = copyOf(pulled);
      final cases = <String, _Case>{
        'the new file': (before: before, pulled: pulled, now: withNewFile),
        'the old file': (before: before, pulled: pulled, now: withOldFile),
        'my file': (before: before, pulled: pulled, now: withMyFile),
      };

      final edited = await findEdited(
        adapterId,
        cases,
        files: {
          before: 'before',
          pulled: 'pulled',
          withNewFile: 'pulled',
          withOldFile: 'before',
          withMyFile: 'mine',
        },
        pull: _merge,
      );

      expect(edited, mixes ? {'my file'} : cases.keys.toSet());
    });
  }

  test('an album keeps the time at which it was created', () async {
    final album = _samples['gallery-albums']!.single;
    _Record having(String name, int createdAt) => (
      id: album.id,
      kind: album.kind,
      data: {...album.data, 'name': name, 'createdAt': createdAt},
    );
    final cases = <String, _Case>{
      'as it was written': (
        before: having('before', 1),
        pulled: having('pulled', 2),
        now: having('pulled', 1),
      ),
      'edited since': (
        before: having('before', 1),
        pulled: having('pulled', 2),
        now: having('mine', 1),
      ),
    };

    expect(await findEdited('gallery-albums', cases), {'edited since'});
  });

  test('a backup that says no prompt mode leaves the one here', () async {
    _Record having(String prompt, String? mode) => (
      id: 'custom',
      kind: 'configuration',
      data: {
        'version': 1,
        'customSystemPrompt': prompt,
        'systemPromptMode': mode,
      },
    );
    _Case change({required String? from, required String? to}) => (
      before: having('before', from),
      pulled: having('pulled', null),
      now: having('pulled', to),
    );
    final edited = await findEdited('agent-system-prompt', {
      'left as it was': change(from: 'override', to: 'override'),
      'there still is none': change(from: null, to: null),
      'switched since': change(from: 'override', to: 'append'),
      'switched where there was none': change(from: null, to: 'override'),
      // It is what the app does without any.
      'saved by the app': change(from: null, to: 'append'),
    });

    expect(edited, {'switched since', 'switched where there was none'});
    expect(
      looksTheSame(
        'agent-system-prompt',
        having('prompt', null),
        having('prompt', 'append'),
      ),
      isTrue,
    );
  });

  test('all fixed tags are from one version, as they are one list', () async {
    _Record having({required List<String> order, required String content}) =>
        _setting(
          StorageKeys.fixedTagsData,
          jsonEncode([
            for (final (index, id) in order.indexed)
              _fixedTag.copyWith(id: id, sortOrder: index).toJson(),
            _fixedTag.copyWith(id: 'other', content: content).toJson(),
          ]),
        );
    final cases = <String, _Case>{
      // Dragging them does not change when they were updated.
      'put in order again': (
        before: having(order: ['a', 'b'], content: 'before'),
        pulled: having(order: ['b', 'a'], content: 'pulled'),
        now: having(order: ['a', 'b'], content: 'pulled'),
      ),
    };

    expect(await findEdited('portable-settings', cases), cases.keys.toSet());
  });

  group('what the app writes by itself is no edit:', () {
    test('the library is saved as a whole when an entry is used', () async {
      const entry = {
        'id': 'id',
        'name': 'name',
        'content': 'content',
        'createdAt': '2026-01-01T00:00:00.000',
        'updatedAt': '2026-01-02T00:00:00.000',
      };
      const category = {
        'id': 'id',
        'name': 'name',
        'createdAt': '2026-01-01T00:00:00.000',
      };
      _Case saveAgain(
        String kind,
        Map<String, Object?> model, [
        Map<String, Object?> unknown = const {},
      ]) => (
        before: null,
        pulled: (
          id: '$kind:id',
          kind: kind,
          data: {
            kind: {...model, ...unknown},
          },
        ),
        now: (
          id: '$kind:id',
          kind: kind,
          data: {
            kind: kind == 'entry'
                ? (TagLibraryEntry.fromJson(model).toJson()
                    ..remove('thumbnail'))
                : TagLibraryCategory.fromJson(model).toJson(),
          },
        ),
      );
      final cases = {
        'fields that an older version did not know': saveAgain('entry', entry),
        'fields that only a newer one knows': saveAgain('entry', entry, {
          'rating': 5,
        }),
        'a category': saveAgain('category', category, {'color': 'red'}),
      };

      expect(await findEdited('user-tag-library', cases), isEmpty);
    });

    test('previews are compressed though older versions did not', () async {
      final backend = CoordinatorTestBackend();
      final here = ReviewTestDevice(backend, Directory('${root.path}/here'));
      final there = StoredRecordsDevice(
        backend,
        Directory('${root.path}/there'),
        [StoredRecords('user-tag-library', sections['user-tag-library']!)],
      );
      final library = there.adapters.single;
      final entry = _samples['user-tag-library']!.first;
      library.put(
        entry.id,
        entry.kind,
        {...entry.data, 'thumbnailExtension': '.png'},
        content: 'picture',
        path: 'tag-library/id/thumbnail.png',
      );
      await there.coordinator.uploadLocal();
      await here.crashWhileWriting(here.coordinator.pullEverything, writes: 1);
      expect(here.models(libraryEntries), contains('id'));
      final later = _surroundings['user-tag-library']!.first;
      library.put(later.id, later.kind, later.data);
      await there.coordinator.uploadLocal();

      await here.coordinator.recoverPending();

      expect(here.models(libraryEntries), isEmpty);
    });

    test('fields that only a newer version knows are not stored', () async {
      for (final adapterId in ['precise-ref-library', 'vibe-library']) {
        final sample = _samples[adapterId]!.first;
        final cases = <String, _Case>{
          'a record with more in it': (
            before: null,
            pulled: (
              id: sample.id,
              kind: sample.kind,
              data: {...sample.data, 'rating': 5},
            ),
            now: sample,
          ),
        };

        expect(await findEdited(adapterId, cases), isEmpty, reason: adapterId);
      }
    });

    test('shortcuts that a newer version comes with are added', () async {
      final bindings = ShortcutConfig.createDefault().bindings;
      final [added, adjusted, ...] = bindings.keys.toList();
      final pulled = ShortcutConfig(
        bindings: {
          ...bindings,
          adjusted: bindings[adjusted]!.copyWith(customShortcut: 'ctrl+f9'),
        }..remove(added),
      );
      final started = pulled.mergedWithDefaults();
      expect(started.bindings, contains(added));
      _Case change(ShortcutConfig now) =>
          (before: null, pulled: _stored(pulled), now: _stored(now));

      final edited = await findEdited('shortcuts', {
        'only started': change(started),
        'one of them was changed': change(
          started.setCustomShortcut(added, 'ctrl+f10'),
        ),
        'one of them was turned off': change(started.setEnabled(added, false)),
        'another one was reset': change(started.resetToDefault(adjusted)),
      });

      expect(edited, {
        'one of them was changed',
        'one of them was turned off',
        'another one was reset',
      });
      expect(
        looksTheSame('shortcuts', _stored(pulled), _stored(started)),
        isTrue,
      );
    });

    test('a favorite keeps less than older versions backed up', () async {
      final record = OnlineGalleryFavoriteRecord.fromDetail(
        _favoriteDetail,
        savedAt: _time,
      );
      final adapter = OnlineFavoritesCloudSyncAdapter(_Favorite(record));
      final exported = await adapter.exportRecords().single;
      final full = {
        'record': jsonDecode(jsonEncode(record.toMap())),
        'stableKey': record.stableKey,
      };
      expect(exported.data, isNot(full));
      _Record having(Map<String, Object?> data) =>
          (id: exported.id, kind: exported.kind, data: data);
      _Case change(Map<String, Object?> now) =>
          (before: null, pulled: having(full), now: having(now));

      final edited = await findEdited('online-gallery-favorites', {
        'as it was pulled': change(exported.data),
        'fetched again since': change({
          ...exported.data,
          'record': {
            ...exported.data['record']! as Map<String, Object?>,
            'detail': {
              ...(exported.data['record']! as Map)['detail']! as Map,
              'prompt': 'another prompt',
            },
          },
        }),
      });

      expect(edited, {'fetched again since'});
      expect(
        looksTheSame(
          'online-gallery-favorites',
          having(full),
          having(exported.data),
        ),
        isTrue,
      );
    });

    test('fixed tags get the category of their library entry', () async {
      final library = [
        TagLibraryEntry.create(
          name: 'name',
          content: 'content',
          categoryId: 'category',
        ).copyWith(id: 'entry'),
      ];
      // In the order in which they were picked from two devices.
      final pulled = [
        {..._fixedTag.toJson(), 'id': 'second', 'sortOrder': 1},
        {
          ..._fixedTag.toJson(),
          'id': 'first',
          'sourceEntryId': 'entry',
          'categoryId': null,
          'sortOrder': 0,
        }..remove('promptType'),
      ];
      final saved = [
        for (final tag in inferFixedTagCategories(
          pulled.map(FixedTagEntry.fromJson).toList().sortedByOrder(),
          library,
        ))
          tag.toJson(),
      ];
      expect(saved.first['categoryId'], 'category');
      _Case change(String now) => (
        before: null,
        pulled: _setting(StorageKeys.fixedTagsData, jsonEncode(pulled)),
        now: _setting(StorageKeys.fixedTagsData, now),
      );
      String having(Map<String, Object?> fields) => jsonEncode([
        {...saved.first, ...fields},
        saved.last,
      ]);

      final edited = await findEdited('portable-settings', {
        'only the category was filled in': change(jsonEncode(saved)),
        'the user picked another category': change(
          having({
            'categoryId': 'mine',
            'updatedAt': DateTime(2027).toIso8601String(),
          }),
        ),
        'the user turned it off as well': change(having({'enabled': false})),
        'nobody can read them anymore': change('['),
      });

      expect(edited, {
        'the user picked another category',
        'the user turned it off as well',
        'nobody can read them anymore',
      });
    });
  });
}

/// Unlike a pull, this also replaces what the user is not asked about.
Future<void> _merge(SyncCoordinator coordinator) => coordinator.synchronize();

/// Every way to change a single field of [data], also to nothing.
Iterable<_Variant<Map<String, Object?>>> _changes(
  Map<String, Object?> data,
) sync* {
  for (final MapEntry(:key, :value) in data.entries) {
    for (final other in _othersThan(value)) {
      yield (field: '$key${other.field}', value: {...data, key: other.value});
    }
  }
}

Iterable<_Variant<Object?>> _othersThan(Object? value) sync* {
  switch (value) {
    case bool():
      yield (field: '', value: !value);
    case num():
      yield (field: '', value: value + 1);
      if (value != 0) yield (field: '', value: 0);
    case String() when value.startsWith('['):
      for (final (:field, :value) in _othersThan(jsonDecode(value))) {
        yield (field: field, value: jsonEncode(value));
      }
    case String():
      yield (field: '', value: 'another');
      if (value.isNotEmpty) yield (field: '', value: '');
    case [final Map<String, Object?> model, ...final others]:
      yield (field: '', value: const <Object>[]);
      yield (
        field: '',
        value: [
          ...value,
          {...model, 'id': 'another'},
        ],
      );
      for (final (:field, :value) in _changes(model)) {
        yield (field: '[0].$field', value: [value, ...others]);
      }
    case List():
      yield (field: '', value: [...value, 'another']);
      if (value.isNotEmpty) yield (field: '', value: const <Object>[]);
    case Map<String, Object?>():
      if (value.isNotEmpty) yield (field: '', value: const <String, Object?>{});
      for (final (:field, :value) in _changes(value)) {
        yield (field: '.$field', value: value);
      }
  }
}

/// Another version of [record] that has nothing in common with it.
_Record _unlikeRecord(_Record record) => (
  id: record.id,
  kind: record.kind,
  data: _unlike(record.data)! as Map<String, Object?>,
);

Object? _unlike(Object? value) => switch (value) {
  null => null,
  bool() => !value,
  num() => value + 1,
  String() when value.startsWith('[') => jsonEncode(_unlike(jsonDecode(value))),
  String() => 'another-$value',
  List(isEmpty: true) => const ['another'],
  List() => value.map(_unlike).toList(),
  Map(isEmpty: true) => const {'another': 'another'},
  Map<String, Object?>() => value.map(
    (key, value) => MapEntry(key, _unlike(value)),
  ),
  _ => throw ArgumentError.value(value),
};

/// For every field of [one], a version that only differs in having that field
/// from [other].
Iterable<_Variant<Map<String, Object?>>> _mixtures(
  Map<String, Object?> one,
  Map<String, Object?> other,
) sync* {
  for (final MapEntry(:key, :value) in one.entries) {
    for (final mixed in _mixed(value, other[key])) {
      yield (field: '$key${mixed.field}', value: {...one, key: mixed.value});
    }
  }
}

Iterable<_Variant<Object?>> _mixed(Object? one, Object? other) sync* {
  switch ((one, other)) {
    case (final String one, final String other) when one.startsWith('['):
      for (final mixed in _mixed(jsonDecode(one), jsonDecode(other))) {
        yield (field: mixed.field, value: jsonEncode(mixed.value));
      }
    case (
      [Map<String, Object?>(), ...] && final List<Object?> one,
      final List other,
    ):
      for (final (index, model) in one.indexed) {
        for (final mixed in _mixed(model, other[index])) {
          yield (
            field: '[$index]${mixed.field}',
            value: [...one]..[index] = mixed.value,
          );
        }
      }
    case (
      Map<String, Object?>(isNotEmpty: true) && final one,
      final Map<String, Object?> other,
    ):
      for (final mixed in _mixtures(one, other)) {
        yield (field: '.${mixed.field}', value: mixed.value);
      }
    case (_?, _):
      yield (field: '', value: other);
  }
}

/// Fields that do not count, because no user can change them: what goes with
/// the file of the record, what tells two copies of the same tag apart, and
/// what only older versions read.
const _notCompared = {
  'user-tag-library': {'0: thumbnailExtension'},
  'tag-favorites': {'0: value.tag.id', '0: value.tag.selected'},
  'tag-templates': {'0: value.tags[0].id', '0: value.tags[0].selected'},
  'precise-ref-library': {'1: type'},
};

/// Fields that stay as they were when the rest of a record is written.
const _keptWhenWritten = {
  // The database never changes when an album was created.
  'gallery-albums': {'0: createdAt'},
};

/// What the samples are filed under or refer to. A pull would not keep that
/// without these.
final _surroundings = <String, List<_Record>>{
  'user-tag-library': [
    for (final id in _eitherVersion(['category', 'parent']))
      (
        id: 'category:$id',
        kind: 'category',
        data: {
          'category': {'id': id, 'name': id},
        },
      ),
  ],
  'gallery-albums': [
    (
      id: 'album-${sha256.convert(utf8.encode('parent'))}',
      kind: 'album',
      data: {'albumId': 'parent', 'name': 'parent', 'images': const <Object>[]},
    ),
  ],
  'vibe-library': [
    for (final id in _eitherVersion(['category', 'parent']))
      (
        id: 'category:$id',
        kind: 'category',
        data: {'categoryId': id, 'name': id},
      ),
  ],
};

Iterable<String> _eitherVersion(List<String> ids) => [
  ...ids,
  for (final id in ids) _unlike(id)! as String,
];

final _time = DateTime.utc(2026);
final _timeText = _time.toIso8601String();

final _fixedTag = FixedTagEntry(
  id: 'tag',
  name: 'name',
  content: 'content',
  weight: 1.5,
  position: FixedTagPosition.suffix,
  promptType: FixedTagPromptType.negative,
  categoryId: 'category',
  importedFromFixedTagId: 'original',
  importedSnapshotFingerprint: 'fingerprint',
  sortOrder: 2,
  createdAt: _time,
  updatedAt: _time,
);

const _promptTag = PromptTag(
  id: 'tag',
  text: 'text',
  weight: 1.5,
  category: 1,
  translation: 'translation',
  rawSyntax: '{text}',
  syntaxType: WeightSyntaxType.bracket,
);

/// What the adapters of the app export, with something in every field.
final _samples = <String, List<_Record>>{
  'portable-settings': [
    _setting(StorageKeys.enableAutocomplete, true),
    _setting(StorageKeys.highlightEmphasis, false),
    _setting(StorageKeys.fontScale, 1.5),
    _setting(StorageKeys.fontFamily, 'font'),
    _setting(StorageKeys.onlineGalleryOutputFilterTags, ['tag']),
    _setting(StorageKeys.fixedTagsData, jsonEncode([_fixedTag])),
    _setting(
      StorageKeys.fixedTagsData,
      jsonEncode([_fixedTag.copyWith(categoryId: null, sourceEntryId: 'id')]),
    ),
    _setting(
      StorageKeys.fixedTagLinksData,
      jsonEncode([
        const FixedTagLink(
          id: 'link',
          positiveEntryId: 'positive',
          negativeEntryId: 'negative',
        ).toJson(),
      ]),
    ),
  ],
  'agent-system-prompt': [
    (
      id: 'custom',
      kind: 'configuration',
      data: {
        'version': 1,
        'customSystemPrompt': 'prompt',
        'systemPromptMode': 'override',
      },
    ),
  ],
  'agent-skills': [
    (
      id: 'workspace:skill',
      kind: 'skill',
      data: {
        'version': 1,
        'skillId': 'workspace:skill',
        'name': 'skill',
        'source': 'workspace',
      },
    ),
  ],
  'gallery-blacklist': [
    (
      id: 'unified',
      kind: 'rules',
      data: {
        'revision': 3,
        'desiredTags': ['tag'],
        'tombstones': ['removed'],
      },
    ),
  ],
  'user-tag-library': [
    (
      id: 'entry:id',
      kind: 'entry',
      data: {
        'entry': TagLibraryEntry(
          id: 'id',
          name: 'name',
          content: 'content',
          thumbnailOffsetX: 0.5,
          thumbnailOffsetY: -0.5,
          thumbnailScale: 2,
          tags: ['tag'],
          categoryId: 'category',
          sortOrder: 2,
          useCount: 3,
          lastUsedAt: _time,
          createdAt: _time,
          updatedAt: _time,
        ).toJson()..remove('thumbnail'),
        'thumbnailExtension': '.webp',
      },
    ),
    (
      id: 'category:id',
      kind: 'category',
      data: {
        'category': TagLibraryCategory(
          id: 'id',
          name: 'name',
          parentId: 'parent',
          sortOrder: 2,
          createdAt: _time,
        ).toJson(),
      },
    ),
  ],
  'tag-favorites': [
    _stored(
      TagFavorite(id: 'id', tag: _promptTag, createdAt: _time, notes: 'notes'),
    ),
  ],
  'tag-templates': [
    _stored(
      TagTemplate(
        id: 'id',
        name: 'name',
        description: 'description',
        tags: [_promptTag],
        createdAt: _time,
        updatedAt: _time,
      ),
    ),
  ],
  'random-presets': [
    _stored(
      RandomPreset(
        id: 'id',
        name: 'name',
        description: 'description',
        createdAt: _time,
        updatedAt: _time,
      ),
    ),
    (
      id: 'selected_preset_id',
      kind: 'item',
      data: {'value': 'id', 'storage': 'string'},
    ),
  ],
  'shortcuts': [
    _stored(
      const ShortcutConfig(
        bindings: {
          'id': ShortcutBinding(
            id: 'id',
            actionKey: 'action',
            defaultShortcut: 'ctrl+a',
            customShortcut: 'ctrl+b',
          ),
        },
      ),
    ),
  ],
  'prompt-assistant-profile': [
    (
      id: 'user-rules',
      kind: 'profile',
      data: {
        'rules': [
          const PromptRuleTemplate(
            id: 'id',
            name: 'name',
            taskType: AssistantTaskType.translate,
            content: 'content',
            order: 2,
          ).toJson(),
        ],
      },
    ),
  ],
  'online-gallery-favorites': [
    (
      id: 'favorite',
      kind: 'favorite',
      data: {
        'stableKey': 'source:1',
        'record': {
          'version': 1,
          'stableKey': 'source:1',
          'sourceId': 'source',
          'sourceWorkId': '1',
          'savedAt': _timeText,
          // Its media are always the cover, and the rest is never filled in.
          'detail': {
            'item': {
              'id': 1,
              'title': 'title',
              'tags': ['tag'],
              'cover': {'id': '1', 'previewUrl': 'https://example.com/1.png'},
            },
            'prompt': 'prompt',
            'negativePrompt': 'negative',
            'categoryPath': ['category'],
            'note': 'note',
            'rawTags': ['tag'],
          },
        },
      },
    ),
  ],
  'gallery-albums': [
    (
      id: 'album',
      kind: 'album',
      data: {
        'albumId': 'id',
        'name': 'name',
        'description': 'description',
        'parentId': 'parent',
        'sortOrder': 2,
        'coverPath': 'cover.png',
        'createdAt': 1,
        'updatedAt': 2,
        'images': ['image.png'],
      },
    ),
  ],
  'fixed-tag-usage': [
    (
      id: 'usage:hash',
      kind: 'usage',
      data: {'contentHash': 'hash', 'fingerprint': 'print', 'recordedAt': 1},
    ),
    (
      id: 'snapshot:print',
      kind: 'snapshot',
      data: {
        'fingerprint': 'print',
        'snapshot': {'version': 1},
      },
    ),
  ],
  'vibe-library': [
    (
      id: 'entry:id',
      kind: 'entry',
      data: {
        'entryId': 'id',
        'name': 'name',
        'categoryId': 'category',
        'tags': ['tag'],
        'isFavorite': false,
        'usedCount': 3,
        'lastUsedAt': _timeText,
        'createdAt': _timeText,
        'fileName': 'id.naiv4vibe',
      },
    ),
    (
      id: 'category:id',
      kind: 'category',
      data: {
        'categoryId': 'id',
        'name': 'name',
        'parentId': 'parent',
        'sortOrder': 2,
        'createdAt': _timeText,
      },
    ),
  ],
  'precise-ref-library': [
    _reference(
      encodePreciseRefType(PreciseRefType.character, preferSameOutfit: true),
    ),
    _reference(encodePreciseRefType(PreciseRefType.costume)),
  ],
  'ffdkj-install-intent': [
    (
      id: 'install',
      kind: 'intent',
      data: {'installed': true, 'requiresConfirmation': true},
    ),
  ],
};

const _favoriteDetail = GalleryDetail(
  item: GalleryItem(
    id: 1,
    title: 'title',
    author: 'author',
    score: 5,
    rating: 's',
    tags: ['tag'],
    cover: GalleryMedia(id: 'cover', previewUrl: 'https://example.com/1.png'),
  ),
  media: [
    GalleryMedia(id: 'first', displayUrl: 'https://example.com/1.png'),
    GalleryMedia(id: 'second', displayUrl: 'https://example.com/2.png'),
  ],
  prompt: 'prompt',
  description: 'description',
  rawTags: ['tag'],
  contributors: [GalleryContributor(name: 'name')],
  sourceUrl: 'https://example.com',
);

_Record _setting(String key, Object value) =>
    (id: key, kind: 'setting', data: {'key': key, 'value': value});

/// A model in one of the boxes that hold nothing but models.
_Record _stored(Object model) => (
  id: 'id',
  kind: 'item',
  data: {'value': jsonDecode(jsonEncode(model)), 'storage': 'json'},
);

_Record _reference(Map<String, Object?> fields) => (
  id: 'reference',
  kind: 'entry',
  data: {
    'name': 'name',
    'type': 'style',
    'strength': 0.5,
    'fidelity': 1.5,
    'isFavorite': false,
    'usedCount': 3,
    'lastUsedAt': _timeText,
    'createdAt': _timeText,
    ...fields,
  },
);

class _NoFavorites extends Fake
    implements OnlineGalleryLocalFavoritesRepository {}

class _Favorite extends Fake implements OnlineGalleryLocalFavoritesRepository {
  _Favorite(this.record);

  final OnlineGalleryFavoriteRecord record;

  @override
  Future<void> ensureInitialized() async {}

  @override
  Set<String> get stableKeys => {record.stableKey};

  @override
  OnlineGalleryFavoriteRecord? getByStableKey(String stableKey) => record;
}
