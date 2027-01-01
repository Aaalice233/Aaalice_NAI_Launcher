import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/utils/vibe_library_path_helper.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_category.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/vibe_file_storage_service.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/cloud_sync/coordinator_test_backend.dart';
import '../../core/cloud_sync/record_review.dart';
import 'review/stored_records.dart';

/// Pulls into the real library while another device deletes categories. What is
/// in them then moves, which must not look like the user had moved it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late CoordinatorTestBackend backend;
  late _Library library;
  late StoredRecords there;
  late StoredRecordsDevice other;
  late SyncCoordinator Function() here;
  late CloudHeadRead pulledBackup;
  late CloudHeadRead laterBackup;
  late Map<String, String> ids;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('killed-vibe-pull-');
    Hive.init('${root.path}/hive');
    await Hive.openBox<dynamic>(StorageKeys.settingsBox);
    await VibeLibraryPathHelper.instance.setPath('${root.path}/vibes');
    backend = CoordinatorTestBackend();
    library = _Library();
    final adapter = VibeLibraryCloudSyncAdapter(library);
    here = () => SyncCoordinator(
      backend: backend,
      dataSource: AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: Directory('${root.path}/here'),
      ),
      journalStore: JournalStore(File('${root.path}/here/journal.json')),
    );
    there = StoredRecords(adapter.id, adapter.reviewSections);
    other = StoredRecordsDevice(backend, Directory('${root.path}/there'), [
      there,
    ]);

    for (final (id, parent) in [
      ('styles', null),
      ('deleted', 'styles'),
      ('deleted-2', 'deleted'),
      ('deleted-3', 'deleted-2'),
      ('inner', 'deleted'),
    ]) {
      await library.saveCategory(
        VibeLibraryCategory(
          id: id,
          name: id,
          parentId: parent,
          createdAt: DateTime.utc(2026),
        ),
      );
    }
    ids = {
      for (final name in ['moved', 'kept'])
        name: await library.add(name, category: 'deleted'),
    };
    await here().uploadLocal();
    await other.coordinator.pullEverything();
    void edit(String id, Map<String, Object?> fields) {
      final record = there.records[id]!;
      there.records[id] = PortableSyncRecord(
        adapterId: record.adapterId,
        id: id,
        kind: record.kind,
        data: {...record.data, ...fields},
        resource: record.resource,
      );
    }

    for (final (id, parent) in [
      ('new', null),
      ('new-2', 'new'),
      ('new-3', 'new-2'),
    ]) {
      there.put('category:$id', 'category', {
        'categoryId': id,
        'name': id,
        'parentId': parent,
        'sortOrder': 1,
        'createdAt': '2026-01-01T00:00:00.000Z',
      });
    }
    there.remove('category:deleted');
    there.remove('category:deleted-2');
    there.remove('category:deleted-3');
    edit('category:inner', {'parentId': 'new'});
    edit('entry:${ids['moved']}', {'categoryId': 'new'});
    edit('entry:${ids['kept']}', {'categoryId': 'styles', 'isFavorite': true});
    await other.coordinator.uploadLocal();
    pulledBackup = backend.head!;
    edit('category:styles', {'sortOrder': 1});
    await other.coordinator.uploadLocal();
    laterBackup = backend.head!;
    backend.head = pulledBackup;
  });
  tearDown(() async {
    await library.close();
    await VibeLibraryPathHelper.instance.resetToDefault();
    await Hive.close();
    await root.delete(recursive: true);
  });

  const pulled = {
    'categories': {
      'styles': null,
      'inner': 'new',
      'new': null,
      'new-2': 'new',
      'new-3': 'new-2',
    },
    'vibes': {'moved': 'new', 'kept': 'styles'},
  };

  test('a killed pull leaves no vibe or category where it was not', () async {
    final before = await library.content;
    final killedAt = <String>[];
    while (true) {
      backend.head = pulledBackup;
      final step = await library.killAfter(
        killedAt.length,
        () => here().pullEverything(),
      );
      if (step == null) break;
      killedAt.add(step);
      // Otherwise the next sync would only go on with the pull.
      backend.head = laterBackup;
      await here().recoverPending();
      expect(await library.content, before, reason: 'killed at $killedAt');
    }

    expect(killedAt, containsAll(['save', 'import', 'commit', 'delete']));
    expect(await library.content, pulled);
  });

  test('nor does undoing it, if that is killed as well', () async {
    final before = await library.content;
    final killedAt = <String>[];
    while (true) {
      backend.head = pulledBackup;
      await library.killWhen(
        (step) => step == 'delete',
        () => here().pullEverything(),
      );
      expect((await library.content)['vibes'], pulled['vibes']);
      backend.head = laterBackup;
      final step = await library.killAfter(
        killedAt.length,
        () => here().recoverPending(),
      );
      if (step != null) await here().recoverPending();
      expect(await library.content, before, reason: 'killed at $killedAt');
      if (step == null) break;
      killedAt.add(step);
    }

    expect(killedAt, containsAll(['save', 'import', 'commit', 'delete']));
  });

  test('a vibe that was partly changed back since stays as it is', () async {
    final before = await library.content;
    await library.killWhen(
      (step) => step == 'delete',
      () => here().pullEverything(),
    );
    final changed = (await library.toggleFavorite(ids['kept']!))!;
    expect(changed.isFavorite, isFalse, reason: 'as it was before the pull');
    backend.head = laterBackup;

    await here().recoverPending();

    expect(await library.content, {
      'categories': before['categories'],
      'vibes': {...before['vibes']!, 'kept': 'styles'},
    });
    expect((await library.getEntry(changed.id))!.isFavorite, isFalse);
  });

  test('edits stay although the pull was killed deleting a vibe', () async {
    there.remove('entry:${ids['kept']}');
    await other.coordinator.uploadLocal();
    pulledBackup = backend.head!;
    for (final step in ['before the file', 'after the file']) {
      backend.head = pulledBackup;
      await library.killWhen((it) => it == step, () => here().pullEverything());
      await library.updateEntryTags(ids['moved']!, ['mine', step]);
      backend.head = laterBackup;

      await here().recoverPending();

      final edited = (await library.getEntry(ids['moved']!))!;
      expect(edited.tags, ['mine', step]);
      expect((await library.content)['vibes'], contains('kept'));
    }
  });
}

class _Files extends VibeFileStorageService {
  late final Future<void> Function(String step) _step;

  @override
  Future<bool> deleteVibeFile(String filePath) async {
    await _step('before the file');
    final isDeleted = await super.deleteVibeFile(filePath);
    await _step('after the file');
    return isDeleted;
  }
}

class _Library extends VibeLibraryStorageService {
  _Library() : this._(_Files());
  _Library._(_Files files) : super(fileStorage: files) {
    files._step = _step;
  }

  Future<void> Function(String step)? _beforeStep;

  /// Runs [operation] and never lets it continue from the first step for which
  /// [isReached] holds. Returns that one, or null if there was none.
  Future<String?> killWhen(
    bool Function(String step) isReached,
    Future<Object?> Function() operation,
  ) async {
    final killed = Completer<String?>();
    _beforeStep = (step) async {
      if (!isReached(step)) return;
      killed.complete(step);
      await Completer<void>().future;
    };
    final step = await Future.any([
      killed.future,
      operation().then((_) => null),
    ]);
    _beforeStep = null;
    return step;
  }

  Future<String?> killAfter(int steps, Future<Object?> Function() operation) {
    var left = steps;
    return killWhen((_) => left-- == 0, operation);
  }

  Future<void> _step(String name) async => _beforeStep?.call(name);

  Future<String> add(String name, {required String category}) async {
    const vibe = VibeReference(
      displayName: 'vibe',
      vibeEncoding: 'encoding',
      sourceType: VibeSourceType.naiv4vibebundle,
    );
    final entry = await saveBundleEntry(
      const [vibe, vibe],
      name: name,
      categoryId: category,
    );
    return entry.id;
  }

  /// What every category and vibe is filed under, by name.
  Future<Map<String, Map<String, String?>>> get content async => {
    'categories': {
      for (final category in await getAllCategories())
        category.name: category.parentId,
    },
    'vibes': {
      for (final entry in await getAllEntries()) entry.name: entry.categoryId,
    },
  };

  @override
  Future<VibeLibraryCategory> saveCategory(VibeLibraryCategory category) async {
    await _step('save');
    return super.saveCategory(category);
  }

  @override
  Future<bool> deleteCategory(
    String id, {
    bool moveEntriesToParent = true,
  }) async {
    await _step('delete');
    return super.deleteCategory(id, moveEntriesToParent: moveEntriesToParent);
  }

  @override
  Future<VibeLibraryEntry?> updateEntryCategory(
    String id,
    String? categoryId,
  ) async {
    await _step('move');
    return super.updateEntryCategory(id, categoryId);
  }

  @override
  Future<String> importPortableFile(
    Stream<List<int>> bytes, {
    required String fileName,
  }) async {
    await _step('import');
    return super.importPortableFile(bytes, fileName: fileName);
  }

  @override
  Future<VibeLibraryEntry> commitPortableEntry(VibeLibraryEntry entry) async {
    await _step('commit');
    return super.commitPortableEntry(entry);
  }
}
