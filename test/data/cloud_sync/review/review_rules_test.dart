import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/change_review.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';

import '../../../core/cloud_sync/coordinator_test_backend.dart';
import '../../../core/cloud_sync/record_review.dart';
import 'review_test_device.dart';
import 'stored_records.dart';

void main() {
  late Directory root;
  late CoordinatorTestBackend backend;
  late ReviewTestDevice here;
  late ReviewTestDevice there;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('review-rules-');
    backend = CoordinatorTestBackend();
    here = ReviewTestDevice(backend, Directory('${root.path}/here'));
    there = ReviewTestDevice(backend, Directory('${root.path}/there'));
  });
  tearDown(() => root.delete(recursive: true));

  /// Brings both devices to what [prepare] sets up.
  Future<void> syncBoth(void Function(ReviewTestDevice device) prepare) async {
    prepare(here);
    await here.push();
    await there.pullDefaults();
  }

  List<String> inOrder(ReviewTestDevice device, String key) {
    final models = device.models(key).values.toList()
      ..sort(
        (a, b) => (a['sortOrder']! as int).compareTo(b['sortOrder']! as int),
      );
    return [for (final model in models) model['id']! as String];
  }

  group('the order of a list', () {
    setUp(
      () => syncBoth((device) {
        for (final id in ['a', 'b', 'c']) {
          device.put(fixedTags, id);
        }
      }),
    );

    void swapFirstTwo(ReviewTestDevice device) => device
      ..put(fixedTags, 'a', {'sortOrder': 1})
      ..put(fixedTags, 'b', {'sortOrder': 0});

    test('is one item, not one for every moved entry', () async {
      swapFirstTwo(there);
      await there.push();

      expect((await here.review()).kinds, {'order': 'modified cloud ticked'});
      await here.pullDefaults();

      expect(inOrder(here, fixedTags), ['b', 'a', 'c']);
    });

    test('stays when it was changed here, whatever else is taken', () async {
      swapFirstTwo(here);
      there.put(fixedTags, 'a', {'content': 'there', 'sortOrder': 7});
      await there.push();

      expect((await here.review()).kinds, {
        'a': 'modified cloud ticked',
        'order': 'modified both',
      });
      await here.pullDefaults();

      expect(here.field(fixedTags, 'a', 'content'), 'there');
      expect(inOrder(here, fixedTags), ['b', 'a', 'c']);
    });

    test('is no question when entries only made room for a new one', () async {
      there
        ..put(fixedTags, 'first', {'sortOrder': 0})
        ..put(fixedTags, 'a', {'sortOrder': 1})
        ..put(fixedTags, 'b', {'sortOrder': 2})
        ..put(fixedTags, 'c', {'sortOrder': 3});
      await there.push();

      final result = await here.coordinator.pull();

      expect(result.review.changes.kinds, {'first': 'added cloud ticked'});
      expect(inOrder(here, fixedTags), ['first', 'a', 'b', 'c']);
    });

    test('keeps the place of an entry inserted here', () async {
      here
        ..put(fixedTags, 'mine', {'sortOrder': 1})
        ..put(fixedTags, 'b', {'sortOrder': 2})
        ..put(fixedTags, 'c', {'sortOrder': 3});
      there.put(fixedTags, 'a', {'content': 'there'});
      await there.push();

      expect((await here.review()).kinds, {
        'a': 'modified cloud ticked',
        'mine': 'deleted local',
      });
      await here.pullDefaults();

      expect(inOrder(here, fixedTags), ['a', 'mine', 'b', 'c']);
    });

    test('is kept apart for positive and negative tags', () async {
      here
        ..put(fixedTags, 'n', {'promptType': 'negative', 'sortOrder': 0})
        ..put(fixedTags, 'm', {'promptType': 'negative', 'sortOrder': 1});
      await here.push();
      await there.pullDefaults();
      there.put(fixedTags, 'n', {'sortOrder': 2});
      await there.push();

      expect((await here.review()).kinds, {'order': 'modified cloud ticked'});
    });
  });

  group('categories', () {
    setUp(
      () => syncBoth(
        (device) => device
          ..put(libraryCategories, 'styles')
          ..put(libraryCategories, 'poses')
          ..put(libraryEntries, 'entry', {'categoryId': 'styles'}),
      ),
    );

    test('come along with the entries filed under them', () async {
      there
        ..put(libraryCategories, 'new')
        ..put(libraryEntries, 'entry', {'categoryId': 'new'});
      await there.push();

      final changes = await here.review();
      final entry = changes.named('entry');
      expect(entry.details.single.local, 'styles');
      expect(entry.details.single.remote, 'new');
      expect(entry.requires, {changes.named('new').id});
      await here.coordinator.confirmPull({entry.id});

      expect(here.models(libraryCategories), contains('new'));
      expect(here.field(libraryEntries, 'entry', 'categoryId'), 'new');
    });

    test('leave their entries at the top level when deleted', () async {
      there
        ..remove(libraryCategories, 'styles')
        ..remove(libraryEntries, 'entry');
      await there.push();

      final changes = await here.review();
      await here.coordinator.confirmPull({changes.named('styles').id});

      expect(here.models(libraryCategories).keys, ['poses']);
      expect(here.field(libraryEntries, 'entry', 'categoryId'), isNull);
    });

    test('leave fixed tags changed elsewhere at the top level', () async {
      await syncBoth(
        (device) => device
          ..put(fixedTags, 'moved', {'categoryId': 'styles'})
          ..put(fixedTags, 'same', {'categoryId': 'styles'}),
      );
      there
        ..remove(libraryCategories, 'styles')
        ..put(libraryEntries, 'entry', {'categoryId': null})
        ..put(fixedTags, 'moved', {'categoryId': null, 'content': 'there'});
      await there.push();

      final changes = await here.review();
      await here.coordinator.confirmPull({changes.named('styles').id});

      expect(here.field(fixedTags, 'moved', 'categoryId'), isNull);
      expect(here.field(fixedTags, 'moved', 'content'), 'moved content');
      expect((await here.review()).map((change) => change.title), {'moved'});
    });

    test(
      'that exist on neither device leave their entries at the top',
      () async {
        there.put(libraryEntries, 'entry', {'categoryId': 'lost'});
        await there.push();

        expect((await here.review()).kinds, {'entry': 'modified cloud ticked'});
        await here.pullDefaults();

        expect(here.field(libraryEntries, 'entry', 'categoryId'), isNull);
      },
    );

    test('never end up inside each other', () async {
      here.put(libraryCategories, 'styles', {'parentId': 'poses'});
      there.put(libraryCategories, 'poses', {'parentId': 'styles'});
      await there.push();

      final changes = await here.review();
      expect(changes.kinds, {
        'styles': 'modified local',
        'poses': 'modified cloud ticked',
      });
      await here.pullDefaults();

      expect(here.field(libraryCategories, 'styles', 'parentId'), 'poses');
      expect(here.field(libraryCategories, 'poses', 'parentId'), isNull);
    });
  });

  group('links between fixed tags', () {
    void link(ReviewTestDevice device, String id) =>
        device.settings.values[fixedTagLinks] = jsonEncode([
          {'id': id, 'positiveEntryId': 'p', 'negativeEntryId': 'n'},
        ]);

    setUp(
      () => syncBoth(
        (device) => device
          ..put(fixedTags, 'p')
          ..put(fixedTags, 'n', {'promptType': 'negative'}),
      ),
    );

    test('are the same however they were made', () async {
      link(here, 'made here');
      link(there, 'made there');
      await there.push();

      final result = await here.coordinator.pull();

      expect(result.review.changes, isEmpty);
    });

    test('name both ends', () async {
      link(there, 'made there');
      await there.push();

      final result = await here.coordinator.pull();

      expect(result.review.changes.kinds, {'p ↔ n': 'added cloud ticked'});
      expect(here.models(fixedTagLinks), contains('made there'));
    });

    test('go away with either end', () async {
      link(here, 'link');
      await here.push();
      await there.pullDefaults();
      there.remove(fixedTags, 'n');
      await there.push();

      final changes = await here.review();
      await here.coordinator.confirmPull({changes.named('n').id});

      expect(here.models(fixedTagLinks), isEmpty);
    });
  });

  test(
    'previews are not uploaded again by a device that pulled them',
    () async {
      await syncBoth(
        (device) => device
          ..previewFiles['original.png'] = 'photo'
          ..put(libraryEntries, 'entry', {'thumbnail': 'original.png'}),
      );
      final before = backend.objects.keys.toSet();

      await there.push();
      await here.push();

      expect(
        backend.objects.keys.toSet().difference(before),
        everyElement(startsWith('snapshot.')),
      );
    },
  );

  for (final (title, recompresses) in [
    ('keeps them as they are', false),
    ('compresses them again, like version 4.4.2', true),
  ]) {
    group('previews beside a device that $title', () {
      setUp(() async {
        there
          ..recompressesPreviews = recompresses
          ..restart();
        await syncBoth(
          (device) => device
            ..previewFiles['original.png'] = 'photo'
            ..put(libraryEntries, 'entry', {'thumbnail': 'original.png'}),
        );
      });

      test('are no difference after a trip through another device', () async {
        await there.push();

        final result = await here.coordinator.pull();
        expect(result.review.changes, isEmpty);
        expect(here.previewFiles, {'original.png': 'photo'});

        await here.push();
        final back = await there.coordinator.pull();
        expect(back.review.changes, isEmpty);
        expect(there.previewFiles.values, ['small photo']);
      });

      test('are not replaced by their compressed copy', () async {
        there.put(libraryEntries, 'entry', {'content': 'there'});
        await there.push();

        final change = (await here.review()).single;
        expect(change.selectedByDefault, isTrue);
        expect(change.details.map((detail) => detail.field), [
          CloudSyncDetailField.content,
        ]);
        await here.pullDefaults();

        expect(here.field(libraryEntries, 'entry', 'content'), 'there');
        expect(
          here.field(libraryEntries, 'entry', 'thumbnail'),
          'original.png',
        );
        expect(here.previewFiles, {'original.png': 'photo'});
      });

      test('are shown and taken when they really differ', () async {
        there.previewFiles.updateAll((_, _) => 'another photo');
        await there.push();

        final change = (await here.review()).single;
        expect(change.details.single.field, CloudSyncDetailField.preview);
        await here.coordinator.confirmPull({change.id});

        expect(here.previewFiles.values, ['small another photo']);
      });

      test('keep their own format when an older backup had another', () async {
        final legacy = StoredRecords('user-tag-library', const []);
        final folder = Directory('${root.path}/legacy');
        legacy.put(
          'entry:old',
          'entry',
          {
            'entry': {'id': 'old', 'name': 'old', 'content': 'older'},
            'thumbnailExtension': '.png',
          },
          content: 'photo',
          path: 'tag-library/old/thumbnail.png',
        );
        final backup = await SyncCoordinator(
          backend: backend,
          dataSource: AppCloudSyncDataSource(
            registry: CloudSyncDataAdapterRegistry([legacy]),
            root: folder,
          ),
          journalStore: JournalStore(File('${folder.path}/journal.json')),
        ).uploadLocal();
        here
          ..previewFiles['old.png'] = 'photo'
          ..put(libraryEntries, 'old', {
            'content': 'newer',
            'thumbnail': 'old.png',
          });
        await here.push();

        final review = await here.coordinator.previewRestore(backup.snapshotId);
        final change = review.changes.named('old');
        expect(change.details.map((detail) => detail.field), [
          CloudSyncDetailField.content,
        ]);
        await here.coordinator.restore(
          backup.snapshotId,
          accepted: {change.id},
        );
        await there.coordinator.pullEverything();

        for (final device in [here, there]) {
          expect(device.field(libraryEntries, 'old', 'content'), 'older');
        }
        expect(here.previewFiles['old.png'], 'photo');
        expect(there.previewFiles['synced/old.jpg'], 'small photo');
      });

      test('are compressed once for a pull and its confirmation', () async {
        there
          ..put(fixedTags, 'a')
          ..put(libraryEntries, 'entry', {'content': 'there'});
        await there.push();
        final changes = await here.review();
        here
          ..compressions = 0
          ..put(fixedTags, 'just now');

        await here.coordinator.confirmPull({
          for (final change in changes) change.id,
        });

        expect(here.models(fixedTags).keys, containsAll(['a', 'just now']));
        expect(here.field(libraryEntries, 'entry', 'content'), 'there');
        expect(here.compressions, 0);
      });

      test('are not compressed again after the library was edited', () async {
        there.put(libraryEntries, 'entry', {'content': 'there'});
        await there.push();
        final change = (await here.review()).single;
        here
          ..compressions = 0
          ..put(libraryEntries, 'just-now');

        await here.coordinator.confirmPull({change.id});

        expect(here.models(libraryEntries), contains('just-now'));
        expect(here.field(libraryEntries, 'entry', 'content'), 'there');
        expect(here.compressions, 0);
      });

      test('stay when they are replaced while the table is open', () async {
        there.put(libraryEntries, 'entry', {'content': 'there'});
        await there.push();
        final change = (await here.review()).single;
        here.previewFiles['original.png'] = 'just now';

        final outcome = await here.coordinator.confirmPull({change.id});

        expect(outcome.keptIds, {change.id});
        expect(here.previewFiles, {'original.png': 'just now'});
        expect(here.field(libraryEntries, 'entry', 'content'), 'entry content');
      });

      test('leave time to edit other entries while they are stored', () async {
        there.previewFiles.updateAll((_, _) => 'another photo');
        await there.push();
        final change = (await here.review()).single;
        here.whileStoringPreview = () => here.put(libraryEntries, 'just now');

        await here.coordinator.confirmPull({change.id});

        expect(here.previewFiles.values, ['small another photo']);
        expect(here.models(libraryEntries), contains('just now'));
      });

      for (final writes in [0, 1]) {
        test(
          'arrive after all when a pull was killed after $writes writes',
          () async {
            there
              ..previewFiles.updateAll((_, _) => 'another photo')
              ..put(libraryEntries, 'entry', {'content': 'there'});
            await there.push();
            final change = (await here.review()).single;
            await here.crashWhileWriting(
              () => here.coordinator.confirmPull({change.id}),
              writes: writes,
            );

            await here.coordinator.recoverPending();

            expect(here.field(libraryEntries, 'entry', 'content'), 'there');
            expect(here.previewFiles.values, ['small another photo']);
            expect(await here.journal.read(), isNull);
          },
        );

        test(
          'come back when a pull killed after $writes writes is undone',
          () async {
            there
              ..previewFiles.updateAll((_, _) => 'another photo')
              ..put(libraryEntries, 'entry', {'content': 'there'});
            await there.push();
            final change = (await here.review()).single;
            await here.crashWhileWriting(
              () => here.coordinator.confirmPull({change.id}),
              writes: writes,
            );
            expect(here.previewFiles.values, contains('small another photo'));
            here.put(libraryEntries, 'later');

            await here.push();

            expect(
              here.field(libraryEntries, 'entry', 'content'),
              'entry content',
            );
            expect(here.previewFiles, {'original.png': 'photo'});
            expect(here.models(libraryEntries), contains('later'));
          },
        );
      }

      test('stay when the other device leaves them out', () async {
        there
          ..previews = false
          ..restart()
          ..put(libraryEntries, 'entry', {'content': 'there'});
        await there.push();

        await here.pullDefaults();

        expect(here.field(libraryEntries, 'entry', 'content'), 'there');
        expect(here.previewFiles, {'original.png': 'photo'});
      });

      test('stay when this device leaves them out', () async {
        here
          ..previews = false
          ..restart();
        there
          ..previewFiles.updateAll((_, _) => 'another photo')
          ..put(libraryEntries, 'entry', {'content': 'there'});
        await there.push();

        final change = (await here.review()).single;
        expect(change.details.map((detail) => detail.field), [
          CloudSyncDetailField.content,
        ]);
        await here.coordinator.confirmPull({change.id});

        expect(here.field(libraryEntries, 'entry', 'content'), 'there');
        expect(here.previewFiles, {'original.png': 'photo'});
      });
    });
  }

  group('content that always exists', () {
    void setPrompt(ReviewTestDevice device, String prompt) =>
        device.settings.values[StorageKeys.agentSettingsJson] = jsonEncode({
          'chat': {'customSystemPrompt': prompt},
        });
    String promptOf(ReviewTestDevice device) =>
        ((jsonDecode(
                      device.settings.values[StorageKeys.agentSettingsJson]!
                          as String,
                    )
                    as Map)['chat']
                as Map)['customSystemPrompt']
            as String;

    test('is filled in without asking while it is empty', () async {
      setPrompt(there, 'be brief');
      await there.push();

      final result = await here.coordinator.pull();

      expect(result.review.changes.kinds, {
        'agentPrompt': 'added unknown ticked',
      });
      expect(promptOf(here), 'be brief');
    });

    test('is not emptied without asking', () async {
      await syncBoth((device) => setPrompt(device, 'be brief'));
      setPrompt(there, '');
      await there.push();

      final change = (await here.review()).single;
      expect(change.kind, CloudSyncItemChangeKind.deleted);
      await here.coordinator.confirmPull(const {});
      expect(promptOf(here), 'be brief');

      await here.review();
      await here.coordinator.confirmPull({change.id});
      expect(promptOf(here), '');
    });
  });

  test('taking everything leaves nothing to push', () async {
    await syncBoth(
      (device) => device
        ..put(fixedTags, 'a')
        ..put(fixedTags, 'b'),
    );
    there
      ..remove(fixedTags, 'a')
      ..put(fixedTags, 'a', {'content': 'there', 'sortOrder': 0});
    await there.push();

    await here.pullDefaults();

    expect(here.settings.values, there.settings.values);
  });

  test('a field this version does not know is shown as a difference', () async {
    await syncBoth((device) => device.put(libraryEntries, 'entry'));
    there.put(libraryEntries, 'entry', {'rating': 5});
    await there.push();

    final change = (await here.review()).single;

    expect(change.details.single.field, CloudSyncDetailField.other);
  });

  test('what the app only saved again is no difference', () async {
    await syncBoth((device) {
      for (final id in ['same', 'other']) {
        device
          ..put(libraryEntries, 'entry-$id')
          ..put(fixedTags, 'tag-$id', {'promptType': null});
      }
    });
    for (final key in [libraryEntries, fixedTags]) {
      here.saveAgain(key);
    }
    there
      ..put(libraryEntries, 'entry-other', {'content': 'there'})
      ..put(fixedTags, 'tag-other', {'content': 'there'})
      ..put(libraryEntries, 'entry-new')
      ..saveAgain(libraryEntries);
    await there.push();

    final changes = await here.review();

    expect(changes.kinds, {
      'entry-other': 'modified cloud ticked',
      'tag-other': 'modified cloud ticked',
      'entry-new': 'added cloud ticked',
    });
    for (final change in changes) {
      expect(change.details.single.field, CloudSyncDetailField.content);
    }
  });

  test('differences are named and hold both versions', () async {
    await syncBoth(
      (device) => device.put(libraryEntries, 'entry', {
        'tags': ['old'],
      }),
    );
    there.put(libraryEntries, 'entry', {
      'name': 'renamed',
      'content': 'new content',
      'tags': ['old', 'new'],
      'isFavorite': true,
    });
    await there.push();

    final change = (await here.review()).single;

    expect(change.title, 'entry');
    expect(
      [
        for (final detail in change.details)
          (detail.field, detail.local, detail.remote),
      ],
      [
        (CloudSyncDetailField.name, 'entry', 'renamed'),
        (CloudSyncDetailField.content, 'entry content', 'new content'),
        (CloudSyncDetailField.tags, 'old', 'old, new'),
        (CloudSyncDetailField.favorite, false, true),
      ],
    );
  });
}
