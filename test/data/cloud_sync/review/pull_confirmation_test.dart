import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';

import '../../../core/cloud_sync/sync_test_device.dart';
import 'review_test_device.dart';

void main() {
  late Directory root;
  late UnreliableHeadBackend backend;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('pull-confirmation-');
    backend = UnreliableHeadBackend();
  });
  tearDown(() => root.delete(recursive: true));

  ReviewTestDevice device(
    String name, {
    bool appSettings = true,
    bool prompts = true,
    bool previews = true,
  }) => ReviewTestDevice(
    backend,
    Directory('${root.path}/$name'),
    appSettings: appSettings,
    prompts: prompts,
    previews: previews,
  );

  /// Two devices holding the same tags, library and categories.
  Future<(ReviewTestDevice, ReviewTestDevice)> syncedDevices() async {
    final here = device('here');
    for (final id in ['a', 'b', 'c']) {
      here
        ..put(fixedTags, id)
        ..put(libraryEntries, 'entry-$id');
    }
    here
      ..put(libraryCategories, 'styles')
      ..put(libraryEntries, 'entry-c', {'categoryId': 'styles'});
    final there = device('there');
    await here.push();
    await there.pullDefaults();
    return (here, there);
  }

  group('a pull', () {
    test('that only adds goes ahead on its own', () async {
      final (here, there) = await syncedDevices();
      there
        ..put(fixedTags, 'new')
        ..put(libraryEntries, 'new-entry');
      await there.push();

      final result = await here.coordinator.pull();

      expect(result.outcome, isNotNull);
      expect(here.models(fixedTags), there.models(fixedTags));
      expect(here.models(libraryEntries), there.models(libraryEntries));
    });

    test('to a new device goes ahead on its own', () async {
      final (_, there) = await syncedDevices();
      final fresh = device('fresh');

      final result = await fresh.coordinator.pull();

      expect(result.outcome, isNotNull);
      expect(fresh.models(fixedTags), there.models(fixedTags));
      expect(fresh.models(libraryEntries), there.models(libraryEntries));
    });

    test('that finds nothing new changes nothing', () async {
      final (here, _) = await syncedDevices();
      final before = here.data;

      final result = await here.coordinator.pull();

      expect(result.review.changes, isEmpty);
      expect(result.outcome, isNotNull);
      expect(here.data, before);
    });

    test('writes nothing before it is confirmed', () async {
      final (here, there) = await syncedDevices();
      there
        ..put(fixedTags, 'a', {'content': 'there'})
        ..remove(libraryEntries, 'entry-b');
      await there.push();
      final before = here.data;

      expect(await here.review(), hasLength(2));
      expect(here.data, before);
      await here.coordinator.discardReviews();

      expect(here.data, before);
      expect(await here.journal.read(), isNull);
      await expectLater(
        here.coordinator.confirmPull(const {}),
        throwsA(isA<CloudPreviewStaleException>()),
      );
    });
  });

  group('the first selection', () {
    test('takes what only changed in the cloud', () async {
      final (here, there) = await syncedDevices();
      there
        ..put(fixedTags, 'a', {'content': 'there'})
        ..put(libraryEntries, 'entry-a', {'content': 'there'});
      await there.push();

      expect((await here.review()).kinds, {
        'a': 'modified cloud ticked',
        'entry-a': 'modified cloud ticked',
      });
    });

    test('keeps what was edited here', () async {
      final (here, there) = await syncedDevices();
      there
        ..put(fixedTags, 'a', {'content': 'there'})
        ..put(fixedTags, 'b', {'content': 'there'});
      await there.push();
      here
        ..put(fixedTags, 'b', {'content': 'here'})
        ..put(libraryEntries, 'entry-c', {'content': 'here'});

      expect((await here.review()).kinds, {
        'a': 'modified cloud ticked',
        'b': 'modified both',
        'entry-c': 'modified local',
      });
      await here.coordinator.confirmPull({'fixed-tag/a'});

      expect(here.field(fixedTags, 'a', 'content'), 'there');
      expect(here.field(fixedTags, 'b', 'content'), 'here');
      expect(here.field(libraryEntries, 'entry-c', 'content'), 'here');
    });

    test('never deletes anything', () async {
      final (here, there) = await syncedDevices();
      there
        ..remove(fixedTags, 'a')
        ..remove(libraryEntries, 'entry-a')
        ..remove(libraryCategories, 'styles');
      await there.push();
      here.put(libraryEntries, 'only-here');
      final before = here.data;

      expect((await here.review()).kinds, {
        'a': 'deleted cloud',
        'entry-a': 'deleted cloud',
        'styles': 'deleted cloud',
        'only-here': 'deleted local',
      });
      await here.coordinator.confirmPull(const {});

      expect(here.data, before);
    });

    test('does not bring back what was removed here', () async {
      final (here, there) = await syncedDevices();
      here.remove(libraryEntries, 'entry-a');
      there.put(libraryEntries, 'entry-b', {'content': 'there'});
      await there.push();

      expect((await here.review()).kinds, {
        'entry-b': 'modified cloud ticked',
        'entry-a': 'added local',
      });
    });

    test('is careful with data that was never synced here', () async {
      final (_, there) = await syncedDevices();
      final other = device('other')
        ..put(fixedTags, 'a', {'content': 'here'})
        ..put(fixedTags, 'mine');

      expect((await other.review()).kinds, {
        'a': 'modified unknown',
        'mine': 'deleted unknown',
        for (final id in ['b', 'c']) id: 'added unknown ticked',
        for (final id in ['a', 'b', 'c']) 'entry-$id': 'added unknown ticked',
        'styles': 'added unknown ticked',
      });
      await other.coordinator.confirmPull({'fixed-tag/b'});
      expect(other.models(fixedTags).keys, ['a', 'mine', 'b']);
      expect(there.models(fixedTags).keys, ['a', 'b', 'c']);
    });
  });

  group('content missing in the backup', () {
    test('is left alone when it was never backed up there', () async {
      final there = device('there', prompts: false)
        ..settings.values[StorageKeys.fontFamily] = 'there';
      await there.push();
      final here = device('here')
        ..put(fixedTags, 'a')
        ..put(libraryEntries, 'entry-a')
        ..settings.values[StorageKeys.fontScale] = 1.5;
      final before = here.data;

      final result = await here.coordinator.pull();

      expect(result.review.changes.kinds, {'font': 'added unknown ticked'});
      expect(result.outcome, isNotNull);
      expect(here.data, {...before, StorageKeys.fontFamily: 'there'});
    });

    test('is left alone after its backup was switched off', () async {
      final (here, there) = await syncedDevices();
      there
        ..prompts = false
        ..restart();
      await there.push();
      final before = here.data;

      final result = await here.coordinator.pull();

      expect(result.review.changes, isEmpty);
      expect(here.data, before);
    });

    test('is left alone when an older backup is restored', () async {
      final here = device('here')
        ..settings.values[StorageKeys.fontFamily] = 'old';
      final old = (await here.coordinator.uploadLocal()).snapshotId;
      here
        ..settings.values[StorageKeys.fontFamily] = 'new'
        ..put(fixedTags, 'a')
        ..put(libraryEntries, 'entry-a');
      await here.push();

      final review = await here.coordinator.previewRestore(old);

      expect(review.changes.kinds, {'font': 'modified cloud ticked'});
    });
  });

  test('settings are taken together with those that belong to them', () async {
    final here = device('here')
      ..settings.values.addAll({
        StorageKeys.defaultWidth: 832,
        StorageKeys.defaultHeight: 1216,
        StorageKeys.fontScale: 1.0,
      });
    final there = device('there');
    await here.push();
    await there.pullDefaults();
    there.settings.values.addAll({
      StorageKeys.defaultWidth: 1024,
      StorageKeys.defaultHeight: 1024,
      StorageKeys.fontScale: 1.2,
    });
    await there.push();

    final changes = await here.review();

    expect(changes.kinds, {
      'fontScale': 'modified cloud ticked',
      'generationDefaults': 'modified cloud ticked',
    });
    expect(changes.last.details.map((detail) => detail.settingKey), [
      StorageKeys.defaultWidth,
      StorageKeys.defaultHeight,
    ]);
    await here.coordinator.confirmPull({'setting/generationDefaults'});
    expect(here.settings.values, {
      StorageKeys.defaultWidth: 1024,
      StorageKeys.defaultHeight: 1024,
      StorageKeys.fontScale: 1.0,
    });
  });

  test('counters stay as they are here and are never asked about', () async {
    final (here, there) = await syncedDevices();
    there
      ..put(libraryEntries, 'entry-a', {'useCount': 3})
      ..put(libraryEntries, 'entry-b', {'useCount': 3, 'content': 'there'});
    await there.push();
    here
      ..put(libraryEntries, 'entry-a', {'useCount': 50})
      ..put(libraryEntries, 'entry-b', {'useCount': 50});

    expect((await here.review()).kinds, {'entry-b': 'modified cloud ticked'});
    await here.pullDefaults();

    expect(here.field(libraryEntries, 'entry-a', 'useCount'), 50);
    expect(here.field(libraryEntries, 'entry-b', 'useCount'), 50);
    expect(here.field(libraryEntries, 'entry-b', 'content'), 'there');
  });

  group('kept items', () {
    test('still count as edits in later syncs', () async {
      final (here, there) = await syncedDevices();
      here.put(fixedTags, 'a', {'content': 'here'});
      there.put(fixedTags, 'b', {'content': 'there'});
      await there.push();
      await here.pullDefaults();
      expect(here.field(fixedTags, 'a', 'content'), 'here');

      there.put(libraryEntries, 'entry-a', {'content': 'later'});
      await there.push();
      expect((await here.review()).kinds, {
        'a': 'modified local',
        'entry-a': 'modified cloud ticked',
      });

      await here.pullDefaults();
      expect(here.field(fixedTags, 'a', 'content'), 'here');
      final merged = await here.coordinator.preview();
      expect(merged.conflicts, isEmpty);
      await here.push();
      expect((await there.review()).kinds, {'a': 'modified cloud ticked'});
    });

    test('include those edited while the review was open', () async {
      final (here, there) = await syncedDevices();
      there
        ..put(fixedTags, 'a', {'content': 'there'})
        ..put(fixedTags, 'b', {'content': 'there'})
        ..put(libraryEntries, 'entry-a', {'content': 'there'});
      await there.push();
      final changes = await here.review();
      here
        ..put(fixedTags, 'a', {'content': 'just now'})
        ..put(fixedTags, 'just now');

      final outcome = await here.coordinator.confirmPull({
        for (final change in changes) change.id,
      });

      expect(outcome.keptIds, {'fixed-tag/a'});
      expect(here.field(fixedTags, 'a', 'content'), 'just now');
      expect(here.field(fixedTags, 'b', 'content'), 'there');
      expect(here.field(libraryEntries, 'entry-a', 'content'), 'there');
      expect(here.models(fixedTags), contains('just now'));
    });
  });

  group('an edit made after local data was read for the last time', () {
    /// Runs [edit] shortly before each of the next [times] local writes.
    void editBeforeWriting(
      ReviewTestDevice device,
      void Function() edit, {
      int times = 1,
    }) {
      final operations = <String>{};
      backend.offline = () async {
        final journal = await device.journal.read();
        if (journal != null &&
            journal.phase.index < JournalPhase.applyStarted.index &&
            operations.length < times &&
            operations.add(journal.operationId)) {
          edit();
        }
        return false;
      };
    }

    test('stays while the rest is taken', () async {
      final (here, there) = await syncedDevices();
      there
        ..put(fixedTags, 'a', {'content': 'there'})
        ..put(fixedTags, 'b', {'content': 'there'})
        ..put(libraryEntries, 'entry-a', {'content': 'there'});
      await there.push();
      final changes = await here.review();
      editBeforeWriting(
        here,
        () => here
          ..put(fixedTags, 'b', {'content': 'just now'})
          ..put(fixedTags, 'just now'),
      );

      final outcome = await here.coordinator.confirmPull({
        for (final change in changes) change.id,
      });

      expect(outcome.keptIds, {'fixed-tag/b'});
      expect(here.field(fixedTags, 'a', 'content'), 'there');
      expect(here.field(fixedTags, 'b', 'content'), 'just now');
      expect(here.models(fixedTags), contains('just now'));
      expect(here.field(libraryEntries, 'entry-a', 'content'), 'there');
      expect(await here.journal.read(), isNull);
    });

    test('may be a deletion', () async {
      final (here, there) = await syncedDevices();
      there
        ..put(libraryEntries, 'entry-a', {'content': 'there'})
        ..put(fixedTags, 'a', {'content': 'there'});
      await there.push();
      final changes = await here.review();
      editBeforeWriting(here, () => here.remove(libraryEntries, 'entry-a'));

      final outcome = await here.coordinator.confirmPull({
        for (final change in changes) change.id,
      });

      expect(outcome.keptIds, {changes.named('entry-a').id});
      expect(here.models(libraryEntries), isNot(contains('entry-a')));
      expect(here.field(fixedTags, 'a', 'content'), 'there');
    });

    test('may be a mere counter', () async {
      final (here, there) = await syncedDevices();
      there.put(libraryEntries, 'entry-a', {'content': 'there'});
      await there.push();
      final changes = await here.review();
      here.put(libraryEntries, 'entry-a', {'useCount': 7});
      editBeforeWriting(
        here,
        () => here.put(libraryEntries, 'entry-a', {'useCount': 8}),
      );

      final outcome = await here.coordinator.confirmPull({changes.single.id});

      expect(outcome.keptIds, isEmpty);
      expect(here.field(libraryEntries, 'entry-a', 'content'), 'there');
      expect(here.field(libraryEntries, 'entry-a', 'useCount'), 8);
    });

    test('stays when a pull goes ahead on its own', () async {
      final (here, there) = await syncedDevices();
      there.put(fixedTags, 'new');
      await there.push();
      editBeforeWriting(
        here,
        () => here.put(fixedTags, 'a', {'content': 'just now'}),
      );

      final result = await here.coordinator.pull();

      expect(result.outcome, isNotNull);
      expect(here.field(fixedTags, 'a', 'content'), 'just now');
      expect(here.models(fixedTags), contains('new'));
    });

    test('ends the pull when there is no end to it', () async {
      final (here, there) = await syncedDevices();
      there.put(fixedTags, 'a', {'content': 'there'});
      await there.push();
      await here.review();
      var edits = 0;
      editBeforeWriting(
        here,
        () => here.put(fixedTags, 'b', {'content': 'edit ${++edits}'}),
        times: 100,
      );

      await expectLater(
        here.coordinator.confirmPull({'fixed-tag/a'}),
        throwsA(isA<CloudSyncLocalDataChangedException>()),
      );

      expect(here.field(fixedTags, 'a', 'content'), 'a content');
      expect(here.field(fixedTags, 'b', 'content'), 'edit $edits');
      expect(await here.journal.read(), isNull);
      backend.offline = null;
      await here.coordinator.confirmPull({'fixed-tag/a'});
      expect(here.field(fixedTags, 'a', 'content'), 'there');
      expect(here.field(fixedTags, 'b', 'content'), 'edit $edits');
    });

    test('stays when it happens during the upload of a restore', () async {
      final (here, _) = await syncedDevices();
      final old = (await here.coordinator.uploadLocal()).snapshotId;
      here
        ..put(fixedTags, 'a', {'content': 'newer'})
        ..put(fixedTags, 'b', {'content': 'newer'});
      await here.push();
      final review = await here.coordinator.previewRestore(old);
      editBeforeWriting(
        here,
        () => here.put(fixedTags, 'a', {'content': 'just now'}),
      );

      final outcome = await here.coordinator.restore(
        old,
        accepted: review.everyId,
      );

      expect(outcome.keptIds, {'fixed-tag/a'});
      expect(here.field(fixedTags, 'a', 'content'), 'just now');
      expect(here.field(fixedTags, 'b', 'content'), 'b content');
      expect(await here.journal.read(), isNull);
      final published = await here.coordinator.pull();
      expect(published.review.changes.kinds, {'a': 'modified local'});
      expect(
        published.review.changes.single.details.single.remote,
        'a content',
      );
    });
  });

  test('a pull killed while writing goes on with the selection', () async {
    final (here, there) = await syncedDevices();
    there
      ..put(fixedTags, 'a', {'content': 'there'})
      ..put(fixedTags, 'b', {'content': 'there'})
      ..remove(libraryEntries, 'entry-a');
    await there.push();
    here.put(fixedTags, 'b', {'content': 'here'});
    await here.review();

    await here.crashWhileWriting(
      () => here.coordinator.confirmPull({'fixed-tag/a'}),
    );
    expect((await here.journal.read())!.phase, JournalPhase.applyStarted);
    await here.coordinator.recoverPending();

    expect(here.field(fixedTags, 'a', 'content'), 'there');
    expect(here.field(fixedTags, 'b', 'content'), 'here');
    expect(here.models(libraryEntries), contains('entry-a'));
    expect((await here.review()).kinds, {
      'b': 'modified local',
      'entry-a': 'deleted local',
    });
  });

  group('after a pull was killed while writing', () {
    late ReviewTestDevice here;

    /// Kills a pull that replaces `a` and `entry-a` after so many [writes].
    Future<void> killPull({required int writes}) async {
      final ReviewTestDevice there;
      (here, there) = await syncedDevices();
      there
        ..put(fixedTags, 'a', {'content': 'there'})
        ..put(libraryEntries, 'entry-a', {'content': 'there'});
      await there.push();
      final changes = await here.review();
      await here.crashWhileWriting(
        () => here.coordinator.confirmPull({
          for (final change in changes) change.id,
        }),
        writes: writes,
      );
    }

    for (final writes in [0, 1, 2]) {
      test('edits of other items stay, $writes writes in', () async {
        await killPull(writes: writes);
        here
          ..put(fixedTags, 'b', {'content': 'later'})
          ..put(libraryEntries, 'entry-b', {'content': 'later'});

        await here.push();

        expect(here.field(fixedTags, 'b', 'content'), 'later');
        expect(here.field(libraryEntries, 'entry-b', 'content'), 'later');
        expect(await here.journal.read(), isNull);
      });
    }

    test('edits of what it wrote stay, and nothing else does', () async {
      await killPull(writes: 2);
      expect(here.field(libraryEntries, 'entry-a', 'content'), 'there');
      here.put(fixedTags, 'a', {'content': 'later'});

      await here.push();

      expect(here.field(fixedTags, 'a', 'content'), 'later');
      expect(
        here.field(libraryEntries, 'entry-a', 'content'),
        'entry-a content',
      );
    });

    test('entries that the app only saved again are no edits', () async {
      await killPull(writes: 2);
      here
        ..put(libraryEntries, 'entry-b', {'useCount': 1})
        ..saveAgain(libraryEntries);

      await here.push();

      expect(
        here.field(libraryEntries, 'entry-a', 'content'),
        'entry-a content',
      );
      expect(here.field(libraryEntries, 'entry-b', 'useCount'), 1);
    });

    test('what was deleted since does not come back', () async {
      await killPull(writes: 2);
      here.remove(libraryEntries, 'entry-a');

      await here.push();

      expect(here.models(libraryEntries), isNot(contains('entry-a')));
      expect(here.field(fixedTags, 'a', 'content'), 'a content');
    });
  });

  test('a confirmation is refused once the backup has moved on', () async {
    final (here, there) = await syncedDevices();
    there.put(fixedTags, 'a', {'content': 'there'});
    await there.push();
    await here.review();
    there.put(fixedTags, 'a', {'content': 'there again'});
    await there.push();
    final before = here.data;

    await expectLater(
      here.coordinator.confirmPull({'fixed-tag/a'}),
      throwsA(isA<CloudPreviewStaleException>()),
    );

    expect(here.data, before);
  });

  test('a restore publishes what this device ends up with', () async {
    final (here, there) = await syncedDevices();
    final old = (await here.coordinator.uploadLocal()).snapshotId;
    here
      ..put(fixedTags, 'a', {'content': 'newer'})
      ..put(fixedTags, 'b', {'content': 'newer'})
      ..put(libraryEntries, 'added-later');
    await here.push();

    final review = await here.coordinator.previewRestore(old);
    expect(review.changes.kinds, {
      'a': 'modified cloud ticked',
      'b': 'modified cloud ticked',
      'added-later': 'deleted cloud',
    });
    await here.coordinator.restore(old, accepted: {'fixed-tag/a'});

    expect(here.field(fixedTags, 'a', 'content'), 'a content');
    expect(here.field(fixedTags, 'b', 'content'), 'newer');
    expect(here.models(libraryEntries), contains('added-later'));
    await there.pullDefaults();
    expect(there.models(fixedTags).keys, here.models(fixedTags).keys);
    expect(there.field(fixedTags, 'b', 'content'), 'newer');
    expect(there.models(libraryEntries), contains('added-later'));
  });

  test('a restore keeps what this device does not back up', () async {
    final there = device('there')
      ..settings.values[StorageKeys.fontFamily] = 'old'
      ..put(libraryEntries, 'entry');
    final old = (await there.coordinator.uploadLocal()).snapshotId;
    final here = device('here', prompts: false);
    await here.pullDefaults();
    here.settings.values[StorageKeys.fontFamily] = 'new';
    await here.push();

    final review = await here.coordinator.previewRestore(old);
    expect(review.changes.kinds, {'font': 'modified cloud ticked'});
    await here.coordinator.restore(old, accepted: review.everyId);

    final fresh = device('fresh');
    await fresh.pullDefaults();
    expect(fresh.settings.values[StorageKeys.fontFamily], 'old');
    expect(fresh.models(libraryEntries), contains('entry'));
  });

  test('a restore keeps what was edited while it was reviewed', () async {
    final (here, _) = await syncedDevices();
    final old = (await here.coordinator.uploadLocal()).snapshotId;
    here
      ..put(fixedTags, 'a', {'content': 'newer'})
      ..put(fixedTags, 'b', {'content': 'newer'});
    await here.push();
    final review = await here.coordinator.previewRestore(old);
    here.put(fixedTags, 'a', {'content': 'just now'});

    final outcome = await here.coordinator.restore(
      old,
      accepted: review.everyId,
    );

    expect(outcome.keptIds, {'fixed-tag/a'});
    expect(here.field(fixedTags, 'a', 'content'), 'just now');
    expect(here.field(fixedTags, 'b', 'content'), 'b content');
    final published = await here.coordinator.pull();
    expect(published.review.changes, isEmpty);
  });
}
