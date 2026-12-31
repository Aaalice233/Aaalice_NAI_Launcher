import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';

import '../../../core/cloud_sync/record_review.dart';
import '../library_test_device.dart';
import 'review_test_device.dart' show FindChange;

/// A pull can replace Skills that are not part of the backup, and they come and
/// go while the app stays connected.
void main() {
  late LibraryTestCloud cloud;
  late LibraryTestDevice here;
  late LibraryTestDevice there;
  late SyncCoordinator connected;

  setUp(() async {
    cloud = LibraryTestCloud(
      await Directory.systemTemp.createTemp('unlisted-skills-'),
    );
    (here, there) = await cloud.syncedDevices(
      (device) => device.writeSkill('one', 'v1'),
    );
    there.writeSkill('two', 'theirs');
    await there.coordinator.uploadLocal();
    connected = here.coordinator;
  });
  tearDown(() => cloud.root.delete(recursive: true));

  void install(String body) => here.writeSkill('two', body, backedUp: false);

  Directory folder() => Directory('${here.skillFolder.path}/two');

  test(
    'one installed after connecting is shown before it is replaced',
    () async {
      install('mine');

      final result = await connected.pull();

      expect(result.outcome, isNull);
      expect(result.review.changes.kinds, {'two': 'modified both'});
      expect(here.readSkill('two'), 'mine');
    },
  );

  test('one deleted after connecting does not stand in the way', () async {
    install('mine');
    await connected.pull();
    folder().deleteSync(recursive: true);

    await connected.pullEverything();

    expect(here.readSkill('two'), 'theirs');
  });

  test('one edited or installed while the list is open stays', () async {
    for (final before in ['mine', null]) {
      if (before != null) install(before);
      final change = (await connected.pull()).review.changes.named('two');
      install('edited meanwhile');

      final outcome = await connected.confirmPull({change.id});

      expect(outcome.keptIds, {change.id});
      expect(here.readSkill('two'), 'edited meanwhile');
      folder().deleteSync(recursive: true);
    }
  });

  test('one edited right before the write stays', () async {
    install('mine');
    // Notes are what runs [LibraryTestDevice.onChecking].
    there.notes['note'] = 'theirs';
    await there.coordinator.uploadLocal();
    final review = (await connected.pull()).review;
    here.onChecking = () async {
      if (await here.pendingPhase == null) return;
      here.onChecking = null;
      install('edited meanwhile');
    };

    final outcome = await connected.confirmPull(review.everyId);

    expect(outcome.keptIds, {review.changes.named('two').id});
    expect(here.readSkill('two'), 'edited meanwhile');
    expect(here.notes, {'note': 'theirs'});
  });

  test(
    'one installed after the last look at local data stops the write',
    () async {
      final source = connected.dataSource as AppCloudSyncDataSource;
      final review = (await connected.pull()).review;
      // An addition alone is taken without asking.
      folder().deleteSync(recursive: true);
      final selection = await source.selectChanges(
        review,
        accepted: review.everyId,
        reread: true,
      );
      install('mine');
      await source.stage(
        'late',
        selection.result,
        recoveryPoint: await source.buildRecoveryPoint(
          local: selection.local,
          target: selection.result,
        ),
      );

      await expectLater(
        source.apply('late'),
        throwsA(isA<CloudSyncLocalDataChangedException>()),
      );
      expect(here.readSkill('two'), 'mine');
    },
  );

  test('one installed after a restore was reviewed stays', () async {
    final snapshotId = (await there.coordinator.uploadLocal()).snapshotId;
    final review = await connected.previewRestore(snapshotId);
    install('mine');

    final outcome = await here.coordinator.restore(
      snapshotId,
      accepted: review.everyId,
    );

    expect(outcome.keptIds, {review.changes.named('two').id});
    expect(here.readSkill('two'), 'mine');
  });

  test('one that is left as it is does not get into the backup', () async {
    install('mine');
    final snapshotId = (await there.coordinator.uploadLocal()).snapshotId;
    await connected.previewRestore(snapshotId);

    await connected.restore(snapshotId, accepted: const {});

    expect(here.readSkill('two'), 'mine');
    expect((await cloud.download())['skills'], {'one': 'v1'});
  });

  test('one that is left as it is does not count as deleted', () async {
    install('mine');
    final source = connected.dataSource as AppCloudSyncDataSource;
    final selection = await source.selectChanges(
      (await connected.pull()).review,
      accepted: const {},
      reread: true,
    );

    final writes = await source.changesBetween(
      await source.buildRecoveryPoint(
        local: selection.local,
        target: selection.result,
      ),
      selection.result,
    );

    expect(writes, isEmpty);
  });

  test('one that was just pulled is no difference any more', () async {
    await connected.pullEverything();

    expect((await connected.pull()).review.changes, isEmpty);
  });

  test('one that was replaced comes back when the pull fails', () async {
    install('mine');
    final change = (await connected.pull()).review.changes.named('two');
    here.onWritten = () async {
      here.onWritten = null;
      expect(here.readSkill('two'), 'theirs');
      throw const FileSystemException('disk full');
    };

    await expectLater(
      connected.confirmPull({change.id}),
      throwsA(isA<FileSystemException>()),
    );

    expect(here.readSkill('two'), 'mine');
    expect(await here.pendingPhase, isNull);
  });

  test('a folder that is no readable Skill is never replaced', () async {
    File('${folder().path}/notes.txt')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('mine');

    await expectLater(
      connected.pullEverything(),
      throwsA(isA<CloudSyncPreflightException>()),
    );

    expect(folder().listSync(), hasLength(1));
    expect(await here.pendingPhase, isNull);
  });
}
