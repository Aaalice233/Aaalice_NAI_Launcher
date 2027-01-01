import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/change_review.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';

import '../../core/cloud_sync/record_review.dart';
import '../../core/cloud_sync/sync_test_device.dart';
import 'review/review_test_device.dart';

void main() {
  late Directory root;
  late UnreliableHeadBackend cloud;
  late ReviewTestDevice here;
  late ReviewTestDevice there;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('damaged-preview-');
    cloud = UnreliableHeadBackend();
    here = ReviewTestDevice(cloud, Directory('${root.path}/here'));
    there = ReviewTestDevice(cloud, Directory('${root.path}/there'));
    for (final id in ['a', 'b']) {
      here
        ..previewFiles['$id.png'] = 'photo $id'
        ..put(libraryEntries, id, {'thumbnail': '$id.png'});
    }
  });
  tearDown(() => root.delete(recursive: true));

  void damage([String path = 'a.png']) => here.previewFiles[path] = 'broken';

  /// Both devices have the previews, then one breaks here.
  Future<void> syncAndDamage() async {
    await here.push();
    await there.pullDefaults();
    damage();
  }

  /// What the backup holds, as a new device gets it.
  Future<ReviewTestDevice> download() async {
    final device = ReviewTestDevice(
      cloud,
      await root.createTemp('new-device-'),
    );
    await device.coordinator.pullEverything();
    return device;
  }

  /// The objects that [operation] stores apart from the manifest.
  Future<Set<String>> uploads(Future<Object?> Function() operation) async {
    final before = cloud.objects.keys.toSet();
    await operation();
    return {
      for (final id in cloud.objects.keys)
        if (!before.contains(id) && !id.startsWith('snapshot.')) id,
    };
  }

  test('a preview that was never readable does not stop a push', () async {
    damage();
    here.put(libraryEntries, 'a', {'content': 'text'});

    await here.push();

    final backup = await download();
    expect(backup.field(libraryEntries, 'a', 'content'), 'text');
    expect(backup.previewFiles.values, ['small photo b']);
    expect(here.previewFiles, {'a.png': 'broken', 'b.png': 'photo b'});
    expect(await uploads(here.push), isEmpty);
    here.restart();
    expect(await uploads(here.push), isEmpty);
  });

  test('the readable copy stays in the backup, along with new text', () async {
    await syncAndDamage();
    here.put(libraryEntries, 'a', {'content': 'edited'});

    await here.push();

    final backup = await download();
    expect(backup.field(libraryEntries, 'a', 'content'), 'edited');
    expect(
      backup.previewFiles.values,
      unorderedEquals(['small photo a', 'small photo b']),
    );
    expect(here.previewFiles['a.png'], 'broken');
  });

  test('two devices do not send it back and forth', () async {
    await syncAndDamage();

    for (var round = 0; round < 2; round++) {
      expect(await uploads(here.push), isEmpty);
      expect((await there.coordinator.pull()).review.changes, isEmpty);
      expect(await uploads(there.push), isEmpty);
      expect((await here.review()).kinds, {'a': 'modified local'});
      await here.coordinator.confirmPull(const {});
      here.restart();
    }

    expect(there.previewFiles.values, contains('small photo a'));
    expect(here.previewFiles['a.png'], 'broken');
  });

  test('a pull offers the readable copy and only takes it if asked', () async {
    await syncAndDamage();

    final change = (await here.review()).single;
    expect(change.title, 'a');
    expect(change.selectedByDefault, isFalse);
    expect(change.details.single.field, CloudSyncDetailField.preview);
    await here.pullDefaults();
    expect(here.previewFiles['a.png'], 'broken');

    await here.coordinator.pullEverything();

    expect(here.previewFiles, {
      'synced/a.jpg': 'small photo a',
      'b.png': 'photo b',
    });
    expect(await here.review(), isEmpty);
    expect(await uploads(here.push), isEmpty);
  });

  test('a device that was never synced can take it as well', () async {
    await here.push();
    there
      ..previewFiles['own.png'] = 'broken'
      ..put(libraryEntries, 'a', {'thumbnail': 'own.png'});

    final changes = await there.review();
    expect(changes.named('a').kind, CloudSyncItemChangeKind.modified);
    await there.coordinator.confirmPull({changes.named('a').id});

    expect(there.previewFiles.values, contains('small photo a'));
  });

  test('a preview set elsewhere repairs one that has no copy yet', () async {
    damage();
    await here.push();
    await there.pullDefaults();
    there
      ..previewFiles['new.png'] = 'new photo'
      ..put(libraryEntries, 'a', {'thumbnail': 'new.png'});
    await there.push();

    // It may well be a picture that only the backup cannot read.
    final change = (await here.review()).single;
    expect(change.selectedByDefault, isFalse);
    await here.pullDefaults();
    expect(here.previewFiles['a.png'], 'broken');

    await here.review();
    await here.coordinator.confirmPull({change.id});

    expect(here.previewFiles['synced/a.jpg'], 'small new photo');
  });

  test('new text alone is taken like for any other entry', () async {
    damage();
    await here.push();
    await there.pullDefaults();
    there.put(libraryEntries, 'a', {'content': 'there'});
    await there.push();

    expect((await here.review()).kinds, {'a': 'modified cloud ticked'});
    await here.pullDefaults();

    expect(here.field(libraryEntries, 'a', 'content'), 'there');
    expect(here.previewFiles['a.png'], 'broken');
  });

  group('the crop of a picture nobody can read', () {
    const crop = 'thumbnailOffsetX';

    /// The entry gets another picture, along with a crop made for it.
    Future<void> replaceUnreadably() async {
      here.put(libraryEntries, 'a', {crop: 0.25});
      await here.push();
      await there.pullDefaults();
      here
        ..previewFiles.remove('a.png')
        ..previewFiles['new.png'] = 'broken'
        ..put(libraryEntries, 'a', {
          'thumbnail': 'new.png',
          'content': 'edited',
          crop: 0.75,
        });
    }

    test('is not combined with the picture in the backup', () async {
      await replaceUnreadably();

      await here.push();

      final backup = await download();
      expect(backup.field(libraryEntries, 'a', 'content'), 'edited');
      expect(backup.field(libraryEntries, 'a', crop), 0.25);
      expect(backup.previewFiles.values, contains('small photo a'));
      expect(await uploads(here.push), isEmpty);
    });

    test('is no difference of its own', () async {
      await replaceUnreadably();
      await here.push();

      final change = (await here.review()).single;

      final detail = change.details.single;
      expect(detail.field, CloudSyncDetailField.preview);
      // The crop would be listed under the same name, but as present here.
      expect(detail.local, isNull);
      expect(detail.remote, isA<CloudSyncUnreadableValue>());
      await here.coordinator.confirmPull(const {});
      expect(here.field(libraryEntries, 'a', crop), 0.75);
    });

    for (final (what, change) in <(String, void Function())>[
      (
        'a replacement',
        () => there.put(libraryEntries, 'a', {'content': 'there'}),
      ),
      ('a deletion', () => there.remove(libraryEntries, 'a')),
    ]) {
      test('is an edit when made while $what is confirmed', () async {
        await replaceUnreadably();
        await here.push();
        await there.pullDefaults();
        change();
        await there.push();
        final id = (await here.review()).single.id;
        here.put(libraryEntries, 'a', {crop: 0.9});

        final outcome = await here.coordinator.confirmPull({id});

        expect(outcome.keptIds, {id});
        expect(here.field(libraryEntries, 'a', crop), 0.9);
        expect(here.field(libraryEntries, 'a', 'content'), 'edited');
        expect(here.previewFiles['new.png'], 'broken');
      });
    }

    for (final (state, stored) in const [
      ('missing', <String, Object?>{}),
      ('a whole number', {crop: 1, 'thumbnailScale': 2}),
    ]) {
      test('is no edit if it was $state until the app saved it', () async {
        for (final id in ['a', 'b']) {
          here.put(libraryEntries, id, stored);
        }
        await syncAndDamage();
        damage('b.png');
        there.remove(libraryEntries, 'b');
        await there.push();
        final ids = {for (final change in await here.review()) change.id};
        here.saveAgain(libraryEntries);

        final outcome = await here.coordinator.confirmPull(ids);

        expect(outcome.keptIds, isEmpty);
        expect(here.models(libraryEntries).keys, ['a']);
        expect(here.previewFiles, {'synced/a.jpg': 'small photo a'});
      });
    }

    for (final (reason, content) in [
      ('it is damaged', 'broken'),
      ('memory ran out', 'huge'),
    ]) {
      test('stays when the rest is written, because $reason', () async {
        await replaceUnreadably();
        here.previewFiles['new.png'] = content;
        await here.push();
        await there.pullDefaults();
        there.put(libraryEntries, 'a', {'content': 'there'});
        await there.push();

        await here.coordinator.synchronize();

        expect(here.field(libraryEntries, 'a', 'content'), 'there');
        expect(here.field(libraryEntries, 'a', 'thumbnail'), 'new.png');
        expect(here.field(libraryEntries, 'a', crop), 0.75);
        expect(await uploads(here.push), isEmpty);
      });
    }

    test('stays when a killed merge is undone', () async {
      await replaceUnreadably();
      await here.push();
      await there.pullDefaults();
      there.put(libraryEntries, 'a', {'content': 'there'});
      await there.push();
      final before = here.models(libraryEntries);
      await here.crashWhileWriting(here.coordinator.synchronize, writes: 1);
      expect(here.models(libraryEntries), isNot(before));
      await there.pullDefaults();
      there.put(libraryEntries, 'b', {'content': 'later'});
      await there.push();

      await here.coordinator.recoverPending();

      expect(await here.journal.read(), isNull);
      expect(here.models(libraryEntries), before);
      expect(here.previewFiles['new.png'], 'broken');
    });

    group('after a killed pull of new text', () {
      late Map<String, Map<String, Object?>> before;

      setUp(() async {
        damage();
        await here.push();
        await there.pullDefaults();
        for (final id in ['a', 'b']) {
          there.put(libraryEntries, id, {'content': 'there'});
        }
        await there.push();
        here.put(libraryEntries, 'a', {crop: 0.75});
        before = here.models(libraryEntries);
        await here.crashWhileWriting(
          here.coordinator.pullEverything,
          writes: 1,
        );
        expect(here.field(libraryEntries, 'a', 'content'), 'there');
      });

      /// Settles the pull after a later backup, so that it is not tried again.
      Future<void> undo() async {
        there.put(libraryEntries, 'later');
        await there.push();
        await here.coordinator.recoverPending();
        expect(await here.journal.read(), isNull);
      }

      test('does not keep it from going on', () async {
        final pulled = here.models(libraryEntries);

        await here.coordinator.recoverPending();

        expect(await here.journal.read(), isNull);
        expect(here.models(libraryEntries), pulled);
        expect(pulled['a']![crop], 0.75);
      });

      test('does not keep it from being undone', () async {
        await undo();

        expect(here.models(libraryEntries), before);
      });

      test('is an edit if it was changed since', () async {
        here.put(libraryEntries, 'a', {crop: 0.9});

        await undo();

        expect(here.field(libraryEntries, 'a', 'content'), 'there');
        expect(here.field(libraryEntries, 'a', crop), 0.9);
        expect(here.field(libraryEntries, 'b', 'content'), 'b content');
      });
    });

    test('is no edit once a restore goes on after a restart', () async {
      await here.push();
      final old = (await here.coordinator.uploadLocal()).snapshotId;
      await replaceUnreadably();
      await here.push();
      final review = await here.coordinator.previewRestore(old);
      here.restart();

      final outcome = await here.coordinator.restore(
        old,
        accepted: {review.changes.named('a').id},
      );

      expect(outcome.keptIds, isEmpty);
      expect(here.previewFiles['synced/a.jpg'], 'small photo a');
      expect(here.field(libraryEntries, 'a', crop), isNull);
    });

    test('comes with the picture that replaces it', () async {
      await replaceUnreadably();
      await here.push();

      await here.coordinator.pullEverything();

      expect(here.field(libraryEntries, 'a', crop), 0.25);
      expect(await here.review(), isEmpty);
    });

    test('is no later edit once a killed pull goes on', () async {
      await replaceUnreadably();
      await here.push();
      await there.pullDefaults();
      there.put(libraryEntries, 'b', {'content': 'there'});
      await there.push();
      final changes = await here.review();
      await here.crashWhileWriting(
        () => here.coordinator.confirmPull({changes.named('b').id}),
      );

      await here.coordinator.recoverPending();

      expect(here.field(libraryEntries, 'b', 'content'), 'there');
      expect(here.field(libraryEntries, 'a', crop), 0.75);
    });
  });

  group('an unreadable picture chosen while the table is open', () {
    void choose(String path) {
      here.previewFiles[path] = 'broken';
      here.put(libraryEntries, 'a', {'thumbnail': path});
    }

    void removePicture() {
      here.previewFiles.remove('a.png');
      here.put(libraryEntries, 'a', {'thumbnail': null});
    }

    Future<void> confirm() async {
      final change = (await here.review()).named('a');
      choose('chosen.png');

      final outcome = await here.coordinator.confirmPull({change.id});

      expect(outcome.keptIds, {change.id});
      expect(here.field(libraryEntries, 'a', 'thumbnail'), 'chosen.png');
      expect(here.previewFiles['chosen.png'], 'broken');
    }

    test('is not replaced', () async {
      removePicture();
      await here.push();
      await there.pullDefaults();
      there
        ..previewFiles['new.png'] = 'new photo'
        ..put(libraryEntries, 'a', {'thumbnail': 'new.png'});
      await there.push();

      await confirm();
    });

    test('is not deleted along with its entry', () async {
      removePicture();
      await here.push();
      await there.pullDefaults();
      there.remove(libraryEntries, 'a');
      await there.push();

      await confirm();
    });

    test('is not taken for the damaged one before it', () async {
      await syncAndDamage();

      await confirm();
    });
  });

  group('a file that an undone write never reached', () {
    /// Another device publishes [change], and [write] ends before the preview
    /// is touched. The backup has moved on by the time this device recovers.
    Future<void> undo(
      void Function() change,
      Future<void> Function() write,
    ) async {
      here.put(fixedTags, 'tag');
      await syncAndDamage();
      change();
      there.put(fixedTags, 'tag', {'content': 'there'});
      await there.push();
      await write();
      there.put(fixedTags, 'other');
      await there.push();

      await here.coordinator.recoverPending();

      expect(here.field(fixedTags, 'tag', 'content'), 'tag content');
      expect(here.field(libraryEntries, 'a', 'thumbnail'), 'a.png');
      expect(here.previewFiles, {'a.png': 'broken', 'b.png': 'photo b'});
    }

    void replaceThere() {
      there.previewFiles['new.png'] = 'new photo';
      there.put(libraryEntries, 'a', {'thumbnail': 'new.png'});
    }

    Future<void> killPull() =>
        here.crashWhileWriting(here.coordinator.pullEverything);

    Future<void> failMerge() async {
      here.whileStoringPreview = () {
        here.whileStoringPreview = null;
        throw const FileSystemException('Disk is full');
      };
      await expectLater(
        here.coordinator.synchronize(),
        throwsA(isA<FileSystemException>()),
      );
      expect(here.whileStoringPreview, isNull);
    }

    test('stays after a pull with a replacement', () async {
      await undo(replaceThere, killPull);
    });

    test('stays after a pull with a deletion', () async {
      await undo(() => there.remove(libraryEntries, 'a'), killPull);
    });

    test('stays after a merge with a replacement', () async {
      await undo(replaceThere, failMerge);
    });

    test('stays after a merge with a deletion', () async {
      await undo(() => there.remove(libraryEntries, 'a'), failMerge);
    });
  });

  test('a merge takes new text and leaves the file alone', () async {
    await syncAndDamage();
    there.put(libraryEntries, 'a', {'content': 'there'});
    await there.push();

    await here.coordinator.synchronize();

    expect(here.field(libraryEntries, 'a', 'content'), 'there');
    expect(here.field(libraryEntries, 'a', 'thumbnail'), 'a.png');
    expect(here.previewFiles['a.png'], 'broken');
  });

  test('new text from elsewhere is not taken over unasked', () async {
    await syncAndDamage();
    there.put(libraryEntries, 'a', {'content': 'there'});
    await there.push();

    expect((await here.review()).kinds, {'a': 'modified both'});
  });

  test('a replacement is backed up like any other preview', () async {
    await syncAndDamage();
    await here.push();
    here.previewFiles['a.png'] = 'repaired';

    expect(await uploads(here.push), isNotEmpty);

    expect(
      (await download()).previewFiles.values,
      unorderedEquals(['small repaired', 'small photo b']),
    );
  });

  test('a preview removed here is removed from the backup', () async {
    await syncAndDamage();
    here.put(libraryEntries, 'a', {'thumbnail': null});

    await here.push();

    expect((await download()).previewFiles.values, ['small photo b']);
  });

  group('restoring an older backup', () {
    late String old;

    setUp(() async {
      old = (await here.coordinator.uploadLocal()).snapshotId;
      here.put(libraryEntries, 'b', {'content': 'newer'});
      await here.push();
      damage();
    });

    test('publishes the readable copy that was not taken', () async {
      final review = await here.coordinator.previewRestore(old);
      expect(review.changes.kinds.keys, {'a', 'b'});

      await here.coordinator.restore(
        old,
        accepted: {review.changes.named('b').id},
      );

      expect(here.previewFiles['a.png'], 'broken');
      expect(
        (await download()).previewFiles.values,
        unorderedEquals(['small photo a', 'small photo b']),
      );
    });

    test('takes the copy, even after a restart', () async {
      final review = await here.coordinator.previewRestore(old);
      here.restart();

      final outcome = await here.coordinator.restore(
        old,
        accepted: review.everyId,
      );

      expect(outcome.keptIds, isEmpty);
      expect(here.previewFiles['synced/a.jpg'], 'small photo a');
    });

    test('replaces nothing if it is lost which files are damaged', () async {
      final review = await here.coordinator.previewRestore(old);
      here.restart();
      File('${here.root.path}/previews/restore/$old/damaged.json').deleteSync();

      await here.coordinator.restore(old, accepted: review.everyId);

      expect(here.previewFiles['a.png'], 'broken');
      expect(here.field(libraryEntries, 'b', 'content'), 'b content');
    });

    test('keeps a picture chosen after a restart', () async {
      final review = await here.coordinator.previewRestore(old);
      here
        ..restart()
        ..previewFiles['chosen.png'] = 'broken'
        ..put(libraryEntries, 'a', {'thumbnail': 'chosen.png'});

      final outcome = await here.coordinator.restore(
        old,
        accepted: review.everyId,
      );

      expect(outcome.keptIds, {review.changes.named('a').id});
      expect(here.previewFiles['chosen.png'], 'broken');
    });

    /// Makes an [edit] right before local data is written.
    void editDuringUpload([void Function()? edit]) {
      var edited = false;
      cloud.offline = () async {
        final phase = (await here.journal.read())?.phase;
        if (!edited && phase != null && phase != JournalPhase.applyStarted) {
          edited = true;
          (edit ??
              () => here.put(libraryEntries, 'new', {'content': 'meanwhile'}))();
        }
        return false;
      };
    }

    test('does not take it unasked after an edit during the upload', () async {
      final review = await here.coordinator.previewRestore(old);
      editDuringUpload();

      await here.coordinator.restore(
        old,
        accepted: {review.changes.named('b').id},
      );

      expect(here.models(libraryEntries), contains('new'));
      expect(here.field(libraryEntries, 'b', 'content'), 'b content');
      expect(here.previewFiles['a.png'], 'broken');
    });

    test('deletes such an entry despite an edit during the upload', () async {
      here
        ..previewFiles['later.png'] = 'later photo'
        ..put(libraryEntries, 'later', {'thumbnail': 'later.png'});
      await here.push();
      damage('later.png');
      final review = await here.coordinator.previewRestore(old);
      editDuringUpload();

      final outcome = await here.coordinator.restore(
        old,
        accepted: {review.changes.named('later').id},
      );

      expect(outcome.keptIds, isEmpty);
      expect(
        here.models(libraryEntries).keys,
        unorderedEquals(['a', 'b', 'new']),
      );
    });

    test('keeps such an entry if it is cropped during the upload', () async {
      here
        ..previewFiles['later.png'] = 'later photo'
        ..put(libraryEntries, 'later', {'thumbnail': 'later.png'});
      await here.push();
      damage('later.png');
      final review = await here.coordinator.previewRestore(old);
      final id = review.changes.named('later').id;
      editDuringUpload(
        () => here.put(libraryEntries, 'later', {'thumbnailScale': 2.0}),
      );

      final outcome = await here.coordinator.restore(old, accepted: {id});

      expect(outcome.keptIds, {id});
      expect(here.field(libraryEntries, 'later', 'thumbnailScale'), 2.0);
      expect(here.previewFiles['later.png'], 'broken');
    });

    test('does not bring back a preview removed during the upload', () async {
      here
        ..put(libraryCategories, 'later')
        ..put(libraryEntries, 'a', {'categoryId': 'later'});
      await here.push();
      final review = await here.coordinator.previewRestore(old);
      editDuringUpload(() {
        here
          ..previewFiles.remove('a.png')
          ..put(libraryEntries, 'a', {'thumbnail': null});
      });

      await here.coordinator.restore(
        old,
        accepted: {review.changes.named('later').id},
      );

      expect(here.models(libraryCategories), isEmpty);
      expect(here.field(libraryEntries, 'a', 'categoryId'), isNull);
      expect(here.field(libraryEntries, 'a', 'thumbnail'), isNull);
      expect(here.previewFiles, {'b.png': 'photo b'});
      await here.push();
      expect((await download()).previewFiles.values, ['small photo b']);
    });

    test('moves such an entry out of a category that is deleted', () async {
      here
        ..put(libraryCategories, 'later')
        ..put(libraryEntries, 'a', {'categoryId': 'later'});
      await here.push();
      final review = await here.coordinator.previewRestore(old);
      editDuringUpload();

      final outcome = await here.coordinator.restore(
        old,
        accepted: {review.changes.named('later').id},
      );

      expect(outcome.keptIds, isEmpty);
      expect(here.models(libraryCategories), isEmpty);
      expect(here.field(libraryEntries, 'a', 'categoryId'), isNull);
      expect(here.field(libraryEntries, 'a', 'thumbnail'), 'a.png');
      expect(here.previewFiles['a.png'], 'broken');
    });
  });

  test('a killed pull of the readable copy goes on before a push', () async {
    await syncAndDamage();
    there.put(libraryEntries, 'b', {'content': 'there'});
    await there.push();
    final changes = await here.review();
    await here.crashWhileWriting(
      () => here.coordinator.confirmPull({
        for (final change in changes) change.id,
      }),
      writes: 1,
    );

    await here.push();

    expect(await here.journal.read(), isNull);
    expect(here.field(libraryEntries, 'b', 'content'), 'there');
    expect(
      (await download()).previewFiles.values,
      unorderedEquals(['small photo a', 'small photo b']),
    );
  });

  for (final taken in [false, true]) {
    final what = taken ? 'the readable copy' : 'another entry';
    test('a killed pull of $what is finished after a restart', () async {
      await syncAndDamage();
      there.put(libraryEntries, 'b', {'content': 'there'});
      await there.push();
      final changes = await here.review();
      await here.crashWhileWriting(
        () => here.coordinator.confirmPull({
          changes.named('b').id,
          if (taken) changes.named('a').id,
        }),
      );
      expect((await here.journal.read())!.phase, JournalPhase.applyStarted);

      await here.coordinator.recoverPending();

      expect(await here.journal.read(), isNull);
      expect(here.field(libraryEntries, 'b', 'content'), 'there');
      expect(
        here.previewFiles[here.field(libraryEntries, 'a', 'thumbnail')],
        taken ? 'small photo a' : 'broken',
      );
    });
  }
}
