import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/change_review.dart';

import '../library_test_device.dart';
import 'review_test_device.dart' show FindChange;

/// Albums and Skills refer to each other and are checked as a whole, so taking
/// only some of them has to leave something both sides accept.
void main() {
  late LibraryTestCloud cloud;

  setUp(() async {
    cloud = LibraryTestCloud(
      await Directory.systemTemp.createTemp('library-selection-'),
    );
  });
  tearDown(() => cloud.root.delete(recursive: true));

  Future<(LibraryTestDevice, LibraryTestDevice)> devices(
    void Function(LibraryTestDevice device) fill, {
    required void Function(LibraryTestDevice device) there,
    void Function(LibraryTestDevice device)? here,
  }) async {
    final (mine, other) = await cloud.syncedDevices(fill);
    there(other);
    await other.coordinator.uploadLocal();
    here?.call(mine);
    return (mine, other);
  }

  /// Pulls and takes only the items called [titles].
  Future<List<CloudSyncItemChange>> take(
    LibraryTestDevice device,
    Set<String> titles,
  ) async {
    final coordinator = device.coordinator;
    final changes = (await coordinator.pull()).review.changes;
    await coordinator.confirmPull({
      for (final title in titles) changes.named(title).id,
    });
    expect(await device.pendingPhase, isNull);
    return changes;
  }

  /// Whatever was left out counts as decided, so the next push publishes it.
  Future<void> expectPublished(LibraryTestDevice device) async {
    final content = device.content;
    await device.coordinator.uploadLocal();
    expect(device.content, content);
    final published = await cloud.download();
    expect(published['albums'], content['albums']);
    expect(published['skills'], {
      for (final name in device.backedUpSkills) name: device.readSkill(name),
    });
  }

  void nestedAlbums(LibraryTestDevice device) => device
    ..putAlbum('parent')
    ..putAlbum('child', parent: 'parent');

  test('one of two renamed albums', () async {
    final (here, _) = await devices(
      nestedAlbums,
      there: (device) => device
        ..putAlbum('parent', name: 'other parent')
        ..putAlbum('child', name: 'other child', parent: 'parent'),
    );

    await take(here, {'child'});

    expect(here.content['albums'], {
      'parent': 'parent in root',
      'child': 'other child in parent',
    });
    await expectPublished(here);
  });

  test('an album brings along the new one it moved into', () async {
    final (here, _) = await devices(
      nestedAlbums,
      there: (device) => device
        ..putAlbum('new')
        ..putAlbum('unrelated')
        ..putAlbum('child', parent: 'new'),
    );

    await take(here, {'child'});

    expect(here.content['albums'], {
      'parent': 'parent in root',
      'new': 'new in root',
      'child': 'child in new',
    });
    await expectPublished(here);
  });

  test('deleting an album keeps the one edited inside it', () async {
    final (here, _) = await devices(
      (device) => nestedAlbums(device..putAlbum('other')),
      there: (device) => device.writeAlbums(const [], {'parent', 'child'}),
      here: (device) =>
          device.putAlbum('child', name: 'edited', parent: 'parent'),
    );

    final changes = await take(here, {'parent'});

    expect(changes.kinds, {
      'parent': 'deleted cloud',
      'edited': 'deleted both',
    });
    expect(here.content['albums'], {
      'other': 'other in root',
      'child': 'edited in root',
    });
    await expectPublished(here);
  });

  test('deleting an album keeps the one moved out of it', () async {
    final (here, _) = await devices(
      (device) => nestedAlbums(device..putAlbum('other')),
      there: (device) => device
        ..deleteAlbum('parent')
        ..putAlbum('child', name: 'renamed'),
    );

    await take(here, {'parent'});

    expect(here.content['albums'], {
      'other': 'other in root',
      'child': 'child in root',
    });
    await expectPublished(here);
  });

  test('restoring publishes no album below a deleted one', () async {
    final here = cloud.device('here')..putAlbum('other');
    final older = await here.coordinator.uploadLocal();
    nestedAlbums(here);
    await here.coordinator.uploadLocal();
    final coordinator = here.coordinator;
    final review = await coordinator.previewRestore(older.snapshotId);

    final outcome = await coordinator.restore(
      older.snapshotId,
      accepted: {review.changes.named('parent').id},
    );

    expect(here.content['albums'], {
      'other': 'other in root',
      'child': 'child in root',
    });
    // Reading it back would repair the parent, so look at what was stored.
    final published = [
      for (final record in outcome.snapshot.records.values)
        if (await record.readBytes() case final bytes?) utf8.decode(bytes),
    ];
    expect(
      published.singleWhere((album) => album.contains('"albumId":"child"')),
      contains('"parentId":null'),
    );
  });

  test('albums stay when the backup has none left', () async {
    final (here, _) = await devices(
      nestedAlbums,
      there: (device) => device
        ..albums.clear()
        ..notes['theirs'] = 'there',
    );

    final result = await here.coordinator.pull();

    expect(result.review.changes.kinds, {'theirs': 'added unknown ticked'});
    expect(here.content['albums'], {
      'parent': 'parent in root',
      'child': 'child in parent',
    });
    await expectPublished(here);
  });

  test('albums moved into each other never end up in a cycle', () async {
    final (here, _) = await devices(
      (device) => device
        ..putAlbum('a')
        ..putAlbum('b'),
      there: (device) => device.putAlbum('a', parent: 'b'),
      here: (device) => device.putAlbum('b', parent: 'a'),
    );

    await take(here, {'a'});

    expect(here.content['albums'], {'a': 'a in root', 'b': 'b in a'});
    await expectPublished(here);
  });

  test('one of several Skills', () async {
    final (here, _) = await devices(
      (device) => device
        ..writeSkill('one', 'v1')
        ..writeSkill('two', 'v1'),
      there: (device) => device
        ..writeSkill('one', 'v2 one')
        ..writeSkill('two', 'v2 two')
        ..writeSkill('three', 'v1')
        ..writeSkill('four', 'v1'),
    );

    await take(here, {'two', 'three'});

    expect(here.content['skills'], {
      'one': 'v1',
      'two': 'v2 two',
      'three': 'v1',
    });
    here.backedUpSkills.add('three');
    await expectPublished(here);
  });

  test('Skills packed by another app version are the same', () async {
    final (here, _) = await devices(
      (device) => device
        ..writeSkill('one', 'v1')
        ..writeSkill('two', 'v1'),
      there: (device) => device
        ..packsDifferently = true
        ..writeSkill('two', 'v2'),
      here: (device) => device.writeSkill('three', 'mine', backedUp: false),
    );

    final changes = await take(here, {'two'});
    expect(changes.kinds, {'two': 'modified cloud ticked'});
    expect(here.content['skills'], {'one': 'v1', 'two': 'v2', 'three': 'mine'});
    await expectPublished(here);
  });

  test('an app update does not make Skills look edited here', () async {
    final (here, _) = await devices(
      (device) => device
        ..writeSkill('one', 'v1')
        ..writeSkill('two', 'v1'),
      there: (device) => device.writeSkill('two', 'v2'),
      here: (device) => device.packsDifferently = true,
    );

    expect((await take(here, {'two'})).kinds, {'two': 'modified cloud ticked'});
    expect(here.content['skills'], {'one': 'v1', 'two': 'v2'});
  });

  test('a Skill that is not backed up here is shown and kept', () async {
    final (here, _) = await devices(
      (device) => device.writeSkill('one', 'v1'),
      there: (device) => device.writeSkill('two', 'theirs'),
      here: (device) => device.writeSkill('two', 'mine', backedUp: false),
    );

    final changes = await take(here, {});
    expect(changes.kinds, {'two': 'modified both'});
    expect(here.readSkill('two'), 'mine');
    await expectPublished(here);
  });

  test('a Skill that is not backed up here can be replaced', () async {
    final (here, _) = await devices(
      (device) => device.writeSkill('one', 'v1'),
      there: (device) => device.writeSkill('two', 'theirs'),
      here: (device) => device.writeSkill('two', 'mine', backedUp: false),
    );

    await take(here, {'two'});
    expect(here.content['skills'], {'one': 'v1', 'two': 'theirs'});
  });

  test('a Skill removed elsewhere is not offered for deletion', () async {
    final (here, _) = await devices(
      (device) => device
        ..writeSkill('one', 'v1')
        ..writeSkill('two', 'v1'),
      there: (device) => device.backedUpSkills.remove('two'),
    );

    final result = await here.coordinator.pull();
    expect(result.review.changes, isEmpty);
    expect(here.content['skills'], {'one': 'v1', 'two': 'v1'});
  });

  test('a killed pull is finished with the same selection', () async {
    final (here, _) = await devices(
      (device) => nestedAlbums(device..writeSkill('one', 'v1')),
      there: (device) => device
        ..notes['theirs'] = 'there'
        ..putAlbum('parent', name: 'declined')
        ..putAlbum('child', name: 'accepted', parent: 'parent')
        ..writeSkill('one', 'declined')
        ..writeSkill('two', 'accepted'),
    );
    final coordinator = here.coordinator;
    final changes = (await coordinator.pull()).review.changes;
    await here.killWhileWriting(
      () => coordinator.confirmPull({
        changes.named('theirs').id,
        changes.named('child').id,
        changes.named('two').id,
      }),
    );

    await here.coordinator.recoverPending();

    expect(here.content, {
      'notes': {'theirs': 'there'},
      'albums': {'parent': 'parent in root', 'child': 'accepted in parent'},
      'skills': {'one': 'v1', 'two': 'accepted'},
    });
    expect(await here.pendingPhase, isNull);
  });

  test('restoring only some of an older backup', () async {
    final here = cloud.device('here');
    nestedAlbums(here..writeSkill('one', 'v1'));
    final older = await here.coordinator.uploadLocal();
    here
      ..putAlbum('parent', name: 'newer parent')
      ..deleteAlbum('child')
      ..writeSkill('one', 'v2 is newer');
    await here.coordinator.uploadLocal();

    final coordinator = here.coordinator;
    final review = await coordinator.previewRestore(older.snapshotId);
    expect(review.changes.kinds, {
      'newer parent': 'modified cloud ticked',
      'child': 'added cloud ticked',
      'one': 'modified cloud ticked',
    });
    await coordinator.restore(
      older.snapshotId,
      accepted: {review.changes.named('child').id},
    );

    expect(here.content['albums'], {
      'parent': 'newer parent in root',
      'child': 'child in parent',
    });
    expect(here.readSkill('one'), 'v2 is newer');
    expect((await cloud.download())['albums'], here.content['albums']);
  });

  test('a restore edited during its upload still empties a list', () async {
    final here = cloud.device('here')
      ..putAlbum('older')
      ..notes['note'] = 'older';
    final older = await here.coordinator.uploadLocal();
    here
      ..deleteAlbum('older')
      ..putAlbum('newer')
      ..notes['note'] = 'newer';
    await here.coordinator.uploadLocal();
    final coordinator = here.coordinator;
    final changes = (await coordinator.previewRestore(
      older.snapshotId,
    )).changes;
    cloud.duringUpload = () async => here.notes['note'] = 'edited meanwhile';

    final outcome = await coordinator.restore(
      older.snapshotId,
      accepted: {changes.named('newer').id, changes.named('note').id},
    );

    expect(outcome.keptIds, {changes.named('note').id});
    expect(here.notes['note'], 'edited meanwhile');
    expect(here.content['albums'], isEmpty);
  });
}
