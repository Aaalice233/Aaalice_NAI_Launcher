import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/gallery_album_cloud_sync_adapter.dart';

import '../../core/cloud_sync/record_review.dart';
import 'library_test_device.dart';

typedef _Change = ({
  void Function(LibraryTestDevice device) fill,
  void Function(LibraryTestDevice device) edit,
});

void main() {
  late LibraryTestCloud cloud;

  setUp(() async {
    cloud = LibraryTestCloud(
      await Directory.systemTemp.createTemp('partial-change-sync-'),
    );
  });
  tearDown(() => cloud.root.delete(recursive: true));

  void nestedAlbums(LibraryTestDevice device) => device
    ..putAlbum('parent')
    ..putAlbum('child', parent: 'parent');

  final changes = <String, _Change>{
    'a nested album was renamed': (
      fill: nestedAlbums,
      edit: (device) =>
          device.putAlbum('child', name: 'renamed', parent: 'parent'),
    ),
    'a nested album moved into a new album': (
      fill: nestedAlbums,
      edit: (device) => device
        ..putAlbum('new')
        ..putAlbum('child', parent: 'new'),
    ),
    'a Skill was edited': (
      fill: (device) => device.writeSkill('demo', 'v1'),
      edit: (device) => device.writeSkill('demo', 'v2 is longer'),
    ),
    'a Skill was edited without changing its size': (
      fill: (device) => device.writeSkill('demo', 'v1'),
      edit: (device) => device.writeSkill('demo', 'v2'),
    ),
    'another Skill was backed up': (
      fill: (device) => device.writeSkill('demo', 'v1'),
      edit: (device) => device.writeSkill('extra', 'v1'),
    ),
    'one Skill is no longer backed up': (
      fill: (device) => device
        ..writeSkill('demo', 'v1')
        ..writeSkill('extra', 'v1'),
      edit: (device) => device.backedUpSkills.remove('extra'),
    ),
    'Skills are no longer backed up': (
      fill: (device) => device.writeSkill('demo', 'v1'),
      edit: (device) => device.excluded.add('agent-skills'),
    ),
  };

  for (final MapEntry(key: name, value: change) in changes.entries) {
    group('when only $name', () {
      test('a pull takes it over', () async {
        final (here, there) = await cloud.syncedDevices(change.fill);
        change.edit(there);
        await there.coordinator.uploadLocal();

        await here.coordinator.pullEverything();

        expect(here.content, there.content);
        expect(await here.pendingPhase, isNull);
      });

      test('a merge combines it with local edits', () async {
        final (here, there) = await cloud.syncedDevices(change.fill);
        change.edit(there);
        await there.coordinator.uploadLocal();
        here.notes['mine'] = 'here';

        await here.coordinator.synchronize();

        expect(here.content, {
          ...there.content,
          'notes': {'mine': 'here'},
        });
        expect((await cloud.download())['notes'], {'mine': 'here'});
        expect(await here.pendingPhase, isNull);
      });

      test('restoring the version before it works', () async {
        final here = cloud.device('here');
        change.fill(here);
        final before = here.content;
        final first = await here.coordinator.uploadLocal();
        change.edit(here);
        final after = here.content;
        await here.coordinator.uploadLocal();

        await here.coordinator.restoreEverything(first.snapshotId);

        expect(here.content, {
          ...before,
          // Neither a pull nor a restore ever deletes an installed Skill.
          'skills': {...after['skills']!, ...before['skills']!},
        });
        expect(await here.pendingPhase, isNull);
      });
    });
  }

  for (final name in changes.keys.take(4)) {
    test('a pull is undone completely when only $name', () async {
      final change = changes[name]!;
      final (here, there) = await cloud.syncedDevices(change.fill);
      change.edit(there);
      await there.coordinator.uploadLocal();
      final before = here.content;
      var written = false;
      here.onWritten = () async => written = true;
      // Another device publishes right after the first local write.
      cloud
        ..failure = CloudBackendErrorKind.conflict
        ..offline = () => written;

      await expectLater(
        here.coordinator.pullEverything(),
        throwsA(isA<CloudBackendException>()),
      );

      expect(here.content, before);
      expect(await here.pendingPhase, isNull);
    });
  }

  group('a backup that contradicts itself', () {
    final broken = <String, _Change>{
      'a missing parent album': (
        fill: nestedAlbums,
        edit: (device) => device.putAlbum('orphan', parent: 'missing'),
      ),
      'a cycle of albums': (
        fill: nestedAlbums,
        edit: (device) => device.putAlbum('parent', parent: 'child'),
      ),
      'a selected Skill without its archive': (
        fill: (device) => device
          ..writeSkill('demo', 'v1')
          ..writeSkill('extra', 'v1'),
        edit: (device) => (device as _FaultyDevice).withheldSkill = 'extra',
      ),
    };

    /// Everything is in sync until a faulty installation publishes [change].
    Future<(LibraryTestDevice, String)> publish(_Change change) async {
      final here = cloud.device('here');
      final faulty = _FaultyDevice(
        cloud,
        Directory('${cloud.root.path}/faulty'),
      );
      change.fill(here);
      change.fill(faulty);
      await here.coordinator.uploadLocal();
      await faulty.coordinator.pullEverything();
      change.edit(faulty);
      return (here, (await faulty.coordinator.uploadLocal()).snapshotId);
    }

    Future<void> expectRejected(
      LibraryTestDevice here,
      Future<Object?> Function() operation,
    ) async {
      final content = here.content;
      final head = cloud.head!.revision;
      final stored = cloud.objects.keys.toSet();

      await expectLater(
        operation(),
        throwsA(isA<CloudSyncPreflightException>()),
      );

      expect(here.content, content);
      expect(cloud.head!.revision, head);
      expect(cloud.objects.keys, unorderedEquals(stored));
      expect(await here.pendingPhase, isNull);

      here.notes['later'] = 'kept';
      await here.coordinator.uploadLocal();
      expect(here.notes, {...content['notes']!, 'later': 'kept'});
    }

    for (final MapEntry(key: name, value: change) in broken.entries) {
      test('is not merged: $name', () async {
        final (here, _) = await publish(change);
        here.notes['mine'] = 'here';

        await expectRejected(here, here.coordinator.synchronize);
      });

      Future<void> expectStraightened(LibraryTestDevice here) async {
        final expected = cloud.device('expected');
        change.fill(expected);
        if (change == broken['a missing parent album']) {
          expected.putAlbum('orphan');
        }
        expect(here.content, expected.content);
        expect(await here.pendingPhase, isNull);

        await here.coordinator.uploadLocal();
        expect(await cloud.download(), expected.content);
      }

      test('is straightened out by a pull: $name', () async {
        final (here, _) = await publish(change);

        await here.coordinator.pullEverything();

        await expectStraightened(here);
      });

      test('is straightened out by a restore: $name', () async {
        final (here, snapshotId) = await publish(change);
        await here.coordinator.uploadLocal();

        await here.coordinator.restoreEverything(snapshotId);

        await expectStraightened(here);
      });
    }
  });

  test('a pull that cannot be written completely writes nothing', () async {
    final (here, there) = await cloud.syncedDevices(nestedAlbums);
    there
      ..notes['theirs'] = 'there'
      ..putAlbum('new')
      ..writeSkill('demo', 'v1');
    await there.coordinator.uploadLocal();
    final obstacle = await File(
      '${here.skillFolder.path}/demo',
    ).create(recursive: true);
    final before = here.content;

    await expectLater(
      here.coordinator.pullEverything(),
      throwsA(isA<CloudSyncPreflightException>()),
    );
    expect(here.content, before);
    expect(await here.pendingPhase, isNull);

    await obstacle.delete();
    await here.coordinator.pullEverything();
    expect(here.content, there.content);
  });

  group('when local data stops accepting a merge during its upload', () {
    /// The merge is published, but `demo` cannot be installed any more.
    Future<LibraryTestDevice> rejectAfterUpload() async {
      final (here, there) = await cloud.syncedDevices((_) {});
      there.writeSkill('demo', 'v1');
      await there.coordinator.uploadLocal();
      here.notes['mine'] = 'here';
      final obstacle = File('${here.skillFolder.path}/demo');
      cloud.duringUpload = () => obstacle.create(recursive: true);

      await expectLater(
        here.coordinator.synchronize(),
        throwsA(isA<CloudSyncPreflightException>()),
      );

      expect(here.notes, {'mine': 'here'});
      expect(await here.pendingPhase, isNull);
      expect((await cloud.download())['notes'], {'mine': 'here'});
      await obstacle.delete();
      return here;
    }

    test('the next merge finishes it', () async {
      final here = await rejectAfterUpload();

      await here.coordinator.synchronize();

      expect(here.notes, {'mine': 'here'});
      expect(here.readSkill('demo'), 'v1');
    });

    test('items deleted since then stay deleted', () async {
      final here = await rejectAfterUpload();
      here.notes.remove('mine');

      await here.coordinator.synchronize();

      expect(here.notes, isEmpty);
      expect((await cloud.download())['notes'], isEmpty);
    });
  });
}

/// Publishes its library without checking it.
class _FaultyDevice extends LibraryTestDevice {
  _FaultyDevice(super.backend, super.root);

  String? withheldSkill;

  @override
  List<CloudSyncDataAdapter> buildAdapters() => [
    for (final adapter in super.buildAdapters())
      switch (adapter) {
        GalleryAlbumCloudSyncAdapter() => _UncheckedAlbums(adapter),
        AgentSkillsCloudSyncAdapter() => _UncheckedSkills(this),
        _ => adapter,
      },
  ];
}

class _UncheckedAlbums extends GalleryAlbumCloudSyncAdapter {
  _UncheckedAlbums(GalleryAlbumCloudSyncAdapter checked)
    : super(
        readAlbums: checked.readAlbums,
        readMemberPaths: checked.readMemberPaths,
        applyAlbums: checked.applyAlbums,
        getRootPath: checked.getRootPath,
      );

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {}
}

class _UncheckedSkills extends AgentSkillsCloudSyncAdapter {
  _UncheckedSkills(this.device)
    : super(
        roots: device.skillRoots,
        localEntries: device.skillEntries,
        selectedSkillIds: device.selectedSkillIds,
      );

  final _FaultyDevice device;

  @override
  Stream<PortableSyncRecord> exportRecords() => super.exportRecords().where(
    (record) => record.id != 'workspace:${device.withheldSkill}',
  );

  @override
  Future<void> validateSnapshot(List<PortableSyncRecord> records) async {}

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {}
}
