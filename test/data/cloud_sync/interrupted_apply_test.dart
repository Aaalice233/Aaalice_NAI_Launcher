import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';

import '../../core/cloud_sync/record_review.dart';
import 'library_test_device.dart';

void main() {
  late LibraryTestCloud cloud;

  setUp(() async {
    cloud = LibraryTestCloud(
      await Directory.systemTemp.createTemp('interrupted-apply-'),
    );
  });
  tearDown(() => cloud.root.delete(recursive: true));

  /// Kills [operation] at its last HEAD check before it touches local data,
  /// which it makes in [phase].
  Future<void> killBeforeWriting(
    LibraryTestDevice device,
    JournalPhase phase,
    Future<Object?> Function() operation,
  ) async {
    final published = cloud.head!.revision;
    final reached = Completer<void>();
    cloud.offline = () async {
      if (await device.pendingPhase != phase ||
          (phase == JournalPhase.committingHead &&
              cloud.head!.revision == published)) {
        return false;
      }
      reached.complete();
      return Completer<bool>().future;
    };
    unawaited(operation());
    await reached.future;
    cloud.offline = null;
  }

  test('a pull killed during its checks leaves later edits alone', () async {
    final (here, there) = await cloud.syncedDevices((device) {
      device.notes['shared'] = 'v1';
    });
    there.notes['shared'] = 'v2';
    await there.coordinator.uploadLocal();
    await here.killWhileChecking(here.coordinator.pullEverything);

    here.notes['shared'] = 'edited';
    await here.coordinator.uploadLocal();

    expect(here.notes, {'shared': 'edited'});
    expect((await cloud.download())['notes'], {'shared': 'edited'});
  });

  test(
    'a killed pull goes on when albums only list images differently',
    () async {
      final (here, there) = await cloud.syncedDevices(
        (device) => device
          ..putAlbum('shared', images: ['a.png', 'b.png'])
          ..writeSkill('demo', 'v1'),
      );
      here.listsImagesBackwards = true;
      there
        ..putAlbum('shared', images: ['b.png', 'c.png'])
        ..writeSkill('demo', 'v2');
      await there.coordinator.uploadLocal();
      await here.killWhileWriting(here.coordinator.pullEverything);
      expect(here.albums['shared']!.pendingPaths, ['b.png', 'c.png']);
      expect(here.readSkill('demo'), 'v1');

      await here.coordinator.recoverPending();

      expect(here.albums['shared']!.pendingPaths, ['b.png', 'c.png']);
      expect(here.readSkill('demo'), 'v2');
      expect(await here.pendingPhase, isNull);
    },
  );

  test('content selected after a crash is not touched by its pull', () async {
    final here = cloud.device('here')
      ..putAlbum('mine')
      ..excluded.add('notes');
    final there = cloud.device('there')
      ..putAlbum('theirs')
      ..notes['shared'] = 'there'
      ..notes['added'] = 'there';
    await there.coordinator.uploadLocal();
    await here.killWhileWriting(here.coordinator.pullEverything);

    here
      ..excluded.clear()
      ..notes['shared'] = 'here';
    await here.coordinator.recoverPending();

    expect(here.notes, {'shared': 'here'});
    expect(here.albums.keys, ['theirs']);
  });

  group('an installation that a published release left stuck', () {
    Future<void> markStuck(LibraryTestDevice device, String stackTrace) async {
      final journal = (await device.journal.read())!;
      await device.journal.write(
        journal.copyWith(
          phase: JournalPhase.rollbackStarted,
          error: const CloudSyncPreflightException('rejected'),
          stackTrace: StackTrace.fromString(stackTrace),
        ),
      );
    }

    /// Elsewhere `child` moved from `parent` into a new album.
    Future<LibraryTestDevice> outdatedDevice() async {
      final (here, there) = await cloud.syncedDevices(
        (device) => device
          ..putAlbum('parent')
          ..putAlbum('child', parent: 'parent'),
      );
      there
        ..putAlbum('new')
        ..putAlbum('child', parent: 'new');
      await there.coordinator.uploadLocal();
      return here;
    }

    test('keeps edits made since a pull was rejected', () async {
      final here = await outdatedDevice();
      await killBeforeWriting(
        here,
        JournalPhase.prepared,
        here.coordinator.pullEverything,
      );
      await markStuck(here, _rejectedBeforeWriting);

      here.putAlbum('child', name: 'edited', parent: 'parent');
      final edited = here.content;
      await here.coordinator.uploadLocal();

      expect(here.content, edited);
      expect((await cloud.download())['albums'], edited['albums']);
      expect(await here.pendingPhase, isNull);
    });

    test('keeps deletions made since a merge was rejected', () async {
      final (here, there) = await cloud.syncedDevices((_) {});
      there.notes['theirs'] = 'there';
      await there.coordinator.uploadLocal();
      here.notes['mine'] = 'here';
      await killBeforeWriting(
        here,
        JournalPhase.committingHead,
        here.coordinator.synchronize,
      );
      await markStuck(here, _rejectedBeforeWriting);

      here.notes.remove('mine');
      await here.coordinator.synchronize();

      expect(here.notes, {'theirs': 'there'});
      expect((await cloud.download())['notes'], {'theirs': 'there'});
    });

    for (final MapEntry(key: reason, value: trace) in const {
      'its rollback was rejected': _rejectedRollback,
      'it was rejected while writing': _rejectedWhileWriting,
      'nobody knows whether it wrote anything': '',
    }.entries) {
      test('is put back to its old state when $reason', () async {
        final here = await outdatedDevice();
        final before = here.content;
        await here.killWhileWriting(here.coordinator.pullEverything);
        expect(here.content, isNot(before));
        await markStuck(here, trace);

        await here.coordinator.uploadLocal();

        expect(here.content, before);
        expect((await cloud.download())['albums'], before['albums']);
        expect(await here.pendingPhase, isNull);
      });
    }

    test('recovers although the old parent album was deleted since', () async {
      final here = await outdatedDevice();
      await here.killWhileWriting(here.coordinator.pullEverything);
      await markStuck(here, _rejectedRollback);

      here.deleteAlbum('parent');
      await here.coordinator.uploadLocal();

      expect(here.content['albums'], {'child': 'child in root'});
    });

    test('recovers although the old parent is below its child now', () async {
      final here = await outdatedDevice();
      await here.killWhileWriting(here.coordinator.pullEverything);
      await markStuck(here, _rejectedRollback);

      here.putAlbum('parent', parent: 'child');
      await here.coordinator.uploadLocal();

      expect(here.content['albums'], {
        'parent': 'parent in child',
        'child': 'child in root',
      });
    });
  });

  group('an interrupted Skill install', () {
    /// Killed after `demo` was moved away, before its new version was in place.
    void interruptInstall(LibraryTestDevice device) {
      final pending = '${device.skillFolder.path}/.skill-import-1';
      Directory('$pending/staged/demo').createSync(recursive: true);
      Directory('$pending/backups').createSync();
      File(
        '$pending/transaction.json',
      ).writeAsStringSync('{"names":["demo"],"backedUpNames":["demo"]}');
      Directory(
        '${device.skillFolder.path}/demo',
      ).renameSync('$pending/backups/demo');
    }

    test('does not block the next push', () async {
      final here = cloud.device('here')..writeSkill('demo', 'v1');
      interruptInstall(here);

      await here.coordinator.uploadLocal();

      expect(here.readSkill('demo'), 'v1');
      expect((await cloud.download())['skills'], {'demo': 'v1'});
    });

    test('does not block the next pull', () async {
      final (here, there) = await cloud.syncedDevices(
        (device) => device.writeSkill('demo', 'v1'),
      );
      there.writeSkill('demo', 'v2 is longer');
      await there.coordinator.uploadLocal();
      interruptInstall(here);

      await here.coordinator.pullEverything();

      expect(here.content, there.content);
    });

    test('is cleaned up before the killed pull is undone', () async {
      final (here, there) = await cloud.syncedDevices(
        (device) => device.writeSkill('demo', 'v1'),
      );
      there.writeSkill('demo', 'v2 is longer');
      await there.coordinator.uploadLocal();
      await here.killWhileWriting(here.coordinator.pullEverything);
      interruptInstall(here);

      await here.coordinator.recoverPending();

      expect(here.content, there.content);
      expect(here.skillFolder.listSync(), hasLength(1));
    });
  });
}

// Stack traces as 4.4.2 records them, cut off below its runner.
const _rejectedBeforeWriting = '''
#0      GalleryAlbumCloudSyncAdapter.preflight (package:nai_launcher/data/cloud_sync/gallery_album_cloud_sync_adapter.dart:149)
<asynchronous suspension>
#1      CloudSyncDataAdapterRegistry.apply (package:nai_launcher/data/cloud_sync/cloud_sync_data_adapter_registry.dart:69)
<asynchronous suspension>
#2      AppCloudSyncDataSource.apply (package:nai_launcher/data/cloud_sync/app_cloud_sync_data_source.dart:498)
<asynchronous suspension>
#3      SyncOperationRunner.run (package:nai_launcher/core/cloud_sync/sync_operation_runner.dart:112)
<asynchronous suspension>
''';

const _rejectedRollback = '''
#0      GalleryAlbumCloudSyncAdapter.preflight (package:nai_launcher/data/cloud_sync/gallery_album_cloud_sync_adapter.dart:149)
<asynchronous suspension>
#1      CloudSyncDataAdapterRegistry.apply (package:nai_launcher/data/cloud_sync/cloud_sync_data_adapter_registry.dart:69)
<asynchronous suspension>
#2      AppCloudSyncDataSource.rollbackForRecovery (package:nai_launcher/data/cloud_sync/app_cloud_sync_data_source.dart:653)
<asynchronous suspension>
#3      SyncOperationRunner.run (package:nai_launcher/core/cloud_sync/sync_operation_runner.dart:101)
<asynchronous suspension>
''';

const _rejectedWhileWriting = '''
#0      AgentSkillsCloudSyncAdapter._validateSelectionGraph (package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart:230)
#1      AgentSkillsCloudSyncAdapter.apply (package:nai_launcher/data/cloud_sync/agent_cloud_sync_adapters.dart:323)
#2      CloudSyncDataAdapterRegistry.apply (package:nai_launcher/data/cloud_sync/cloud_sync_data_adapter_registry.dart:72)
<asynchronous suspension>
#3      AppCloudSyncDataSource.apply (package:nai_launcher/data/cloud_sync/app_cloud_sync_data_source.dart:498)
<asynchronous suspension>
#4      SyncOperationRunner.run (package:nai_launcher/core/cloud_sync/sync_operation_runner.dart:112)
<asynchronous suspension>
''';
