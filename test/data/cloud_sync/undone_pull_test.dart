import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';

import 'undo_test_device.dart';

/// Records do not hold everything that a pull changes: that a Skill was not
/// there, the image a preview was made from, or that nobody was asked to
/// install the dictionary.
void main() {
  late OutdatedDevice outdated;
  late UndoTestDevice here;

  setUpAll(() async {
    outdated = await OutdatedDevice.prepare();
    here = outdated.here;
  });
  tearDownAll(() => outdated.dispose());
  setUp(() => outdated.startOver());

  Future<void> expectUndone(Map<String, Object?> before, String reason) async {
    expect(here.state, before, reason: reason);
    expect(await here.pendingPhase, isNull, reason: reason);
    expect(here.undoNotes, isEmpty, reason: reason);
  }

  for (final previews in [true, false]) {
    final option = previews ? 'backed up' : 'not backed up';

    test('a pull that fails is undone where previews are $option', () async {
      here.backsUpPreviews = previews;
      final before = here.state;
      var written = false;
      here.onWritten = () async => written = true;
      outdated.cloud
        ..failure = CloudBackendErrorKind.conflict
        ..offline = () => written;

      await expectLater(outdated.pull(), throwsA(isA<CloudBackendException>()));

      await expectUndone(before, option);
    });
  }

  test('a killed pull is undone where previews are not backed up', () async {
    here.backsUpPreviews = false;
    final before = here.state;
    final count = await here.countWrites(outdated.pull);
    outdated.startOver();
    here.backsUpPreviews = false;
    await outdated.killPull(writes: count);

    await outdated.settle();

    await expectUndone(before, 'killed after its last write');
  });

  test('a killed restore is undone', () async {
    final before = here.state;
    final count = await here.countWrites(outdated.restore);
    expect(here.state, isNot(before));
    outdated.startOver();
    await here.killAfterWrites(count, outdated.restore);
    outdated.isBackupLatest = false;

    await outdated.settle();

    await expectUndone(before, 'killed after its last write');
  });

  // All writes in one test would take too long on a slow machine.
  for (final (which, first) in [('odd', 1), ('even', 2)]) {
    test('a killed pull is undone after any of its $which writes', () async {
      final before = here.state;
      for (var writes = first; writes <= outdated.writesOfPull; writes += 2) {
        outdated.startOver();
        await outdated.killPull(writes: writes);
        expect(here.state, isNot(before));

        await outdated.settle();

        await expectUndone(before, 'killed after $writes writes');
      }
    });
  }

  for (final isLatest in [false, true]) {
    final what = isLatest ? 'goes on' : 'is undone';
    test('a killed pull over previews nobody can read $what', () async {
      void damagePreviews() =>
          ['replaced', 'deleted', 'untouched'].forEach(here.damagePreview);

      damagePreviews();
      final before = here.state;
      await outdated.pull();
      final pulled = here.state;
      expect(pulled, isNot(before));
      for (final (moment, kill) in [
        ('before the entries show others', outdated.killPullWithoutPreviews),
        ('once they do', outdated.killPull),
      ]) {
        outdated.startOver();
        damagePreviews();
        await kill();
        outdated.isBackupLatest = isLatest;

        await outdated.settle();

        await expectUndone(isLatest ? pulled : before, 'killed $moment');
      }
    });
  }

  for (final (what, damaged) in [
    ('previews', <String>[]),
    ('previews nobody can read', ['replaced', 'deleted', 'downloaded']),
  ]) {
    test(
      'a killed pull over $what is undone even if that is killed as well',
      () async {
        damaged.forEach(here.damagePreview);
        final before = here.state;
        await outdated.killPull();
        final killed = here.remember();
        final count = await here.countWrites(outdated.settle);
        for (var writes = 1; writes <= count; writes++) {
          killed();
          await here.killAfterWrites(writes, outdated.settle);

          await outdated.settle();

          await expectUndone(before, 'killed again after $writes writes');
        }
      },
    );
  }

  test('a killed pull goes on if its backup is still the latest', () async {
    await outdated.pull();
    final pulled = here.state;
    outdated.startOver();
    await outdated.killPull(writes: 4);
    outdated.isBackupLatest = true;

    await outdated.settle();

    await expectUndone(pulled, 'pulled completely');
  });

  test('a pull that is killed once it is over stays', () async {
    await outdated.pull();
    final pulled = here.state;
    outdated.startOver();
    await here.killAt((hang) => here.onDiscarding = hang, outdated.pull);
    expect(here.keptPreviews, hasLength(3));
    outdated.isBackupLatest = false;

    await outdated.settle();

    await expectUndone(pulled, 'pulled completely');
    expect(here.previewOf('replaced'), 'small their photo');
    expect(here.previewOf('downloaded'), 'small their new sketch');
  });

  test('a pull that is killed twice is undone as well', () async {
    final before = here.state;
    await outdated.killPull();
    outdated.isBackupLatest = true;
    final killed = here.remember();
    final count = await here.countWrites(outdated.settle);
    expect(count, greaterThan(outdated.writesOfPull));
    killed();
    await here.killAfterWrites(count, outdated.settle);
    outdated.isBackupLatest = false;

    await outdated.settle();

    await expectUndone(before, 'killed twice');
  });
}
