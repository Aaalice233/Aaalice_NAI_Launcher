import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../core/cloud_sync/record_review.dart';
import 'undo_test_device.dart';

/// Previews that a pull replaces are set aside until it is over. However it
/// ends, none of them may be left over, and no entry may lose one.
void main() {
  late OutdatedDevice outdated;
  late UndoTestDevice here;

  setUpAll(() async {
    outdated = await OutdatedDevice.prepare();
    here = outdated.here;
  });
  tearDownAll(() => outdated.dispose());
  setUp(() => outdated.startOver());

  void expectNothingKept() {
    expect(here.keptPreviews, isEmpty);
    expect(
      here.undoFolder.existsSync() ? here.undoFolder.listSync() : const [],
      isEmpty,
    );
  }

  void loseNotes() => here.undoFolder.deleteSync(recursive: true);
  void loseJournal() => here.journal.file.writeAsBytesSync(const []);

  for (final MapEntry(key: loss, value: lose) in <String, void Function()>{
    'the undo notes': loseNotes,
    'the journal': loseJournal,
    'the journal and the undo notes': () {
      loseJournal();
      loseNotes();
    },
    'the recovery point': () => here
        .filesIn('recovery')
        .singleWhere((file) => file.path.endsWith('index.json'))
        .writeAsBytesSync(const []),
    'the recovery point and the undo notes': () {
      Directory('${here.root.path}/recovery').deleteSync(recursive: true);
      loseNotes();
    },
  }.entries) {
    test('an entry gets its preview back without $loss', () async {
      await outdated.killPullWithoutPreviews();
      here.putEntry('replaced', name: 'mine');
      expect(here.previewOf('replaced'), isNull);
      lose();

      await outdated.settle();

      expect(await here.pendingPhase, isNull);
      expect(here.previewOf('replaced'), 'my photo');
      expectNothingKept();
    });
  }

  test('previews that are not backed up return without undo notes', () async {
    here.backsUpPreviews = false;
    await here.killWhileWriting(
      outdated.pull,
      isDue: () => here.previewOf('deleted') == null,
    );
    outdated.isBackupLatest = false;
    loseNotes();

    await outdated.settle();

    expect(here.previewOf('deleted'), 'my drawing');
    expectNothingKept();
  });

  test('previews return after a version without undo notes', () async {
    await outdated.killPullWithoutPreviews();
    // It deletes everything else once it has undone the pull.
    here.journal.file.deleteSync();
    for (final folder in [
      'staging',
      'next-base',
      'recovery',
      'base-recovery',
    ]) {
      Directory('${here.root.path}/$folder').deleteSync(recursive: true);
    }
    expect(here.previewOf('replaced'), isNull);

    await here.coordinator.uploadLocal();

    expect(here.previewOf('replaced'), 'my photo');
    expect(here.previewOf('deleted'), 'my drawing');
    expectNothingKept();
    final reader = UndoTestDevice(
      outdated.cloud,
      Directory('${outdated.cloud.root.path}/reader'),
    );
    await reader.coordinator.pullEverything();
    expect(reader.previewOf('replaced'), 'small my photo');
  });

  group('previews in a former library', () {
    setUp(() {
      for (final id in ['replaced', 'deleted']) {
        here.movePreview(id, here.formerLibrary);
      }
    });

    test('return if the killed pull is tried again after an edit', () async {
      await outdated.killPullWithoutPreviews();
      outdated.isBackupLatest = true;
      here.putEntry('replaced', name: 'mine');
      final notes = here.undoNotes.single.readAsStringSync();
      String? notesInTheEnd;
      here.onDiscarding = () async =>
          notesInTheEnd ??= here.undoNotes.single.readAsStringSync();

      await outdated.settle();

      expect(here.entries['replaced']!['name'], 'mine');
      expect(here.previewOf('replaced'), 'my photo');
      expect(here.previewOf('deleted'), 'my drawing');
      expect(notesInTheEnd, notes);
      expectNothingKept();
    });

    test('return if the undo notes are damaged', () async {
      await outdated.killPullWithoutPreviews();
      here
        ..putEntry('replaced', name: 'mine')
        ..undoNotes.single.writeAsBytesSync(const []);

      await outdated.settle();

      expect(here.previewOf('replaced'), 'my photo');
      expectNothingKept();
    });
  });

  test('an edit made while the pull saves its notes stays', () async {
    final before = here.previewOf('replaced');
    var isEdited = false;

    await IOOverrides.runWithIOOverrides(
      outdated.pull,
      _FileObserver((path) {
        if (isEdited || !path.endsWith('notes.json.tmp')) return;
        isEdited = true;
        here.putEntry('replaced', name: 'mine');
      }),
    );

    expect(isEdited, isTrue);
    expect(here.entries['replaced']!['name'], 'mine');
    expect(here.previewOf('replaced'), before);
    expect(here.notes, {'shared': 'v2'});
    expectNothingKept();
  });

  test('a preview that is open elsewhere is deleted later', () async {
    RandomAccessFile? opened;
    here.onDiscarding = () async =>
        opened ??= here.keptPreviews.first.openSync();

    await outdated.pull();

    expect(await here.pendingPhase, isNull);
    expect(here.keptPreviews, hasLength(1));
    await here.coordinator.uploadLocal();
    expect(here.keptPreviews, hasLength(1));
    opened!.closeSync();

    await here.coordinator.uploadLocal();

    expect(here.previewOf('replaced'), 'small their photo');
    expectNothingKept();
  }, skip: Platform.isWindows ? false : 'Open files can be deleted elsewhere');

  test('so is one whose undo notes are lost', () async {
    await outdated.killPull();
    loseNotes();
    final opened = here.keptPreviews.first.openSync();

    await outdated.settle();

    expect(await here.pendingPhase, isNull);
    expect(here.keptPreviews, hasLength(1));
    opened.closeSync();
    await here.coordinator.uploadLocal();
    expectNothingKept();
  }, skip: Platform.isWindows ? false : 'Open files can be deleted elsewhere');

  test('an upload does not look for any', () async {
    var looks = 0;
    await outdated.pull();
    here.onDiscarding = () async => looks++;

    await here.coordinator.uploadLocal();

    expect(looks, isZero);
  });

  test('undo notes that are open elsewhere are deleted later', () async {
    RandomAccessFile? opened;
    here.onDiscarding = () async => opened ??= here.undoNotes.single.openSync();

    await outdated.pull();

    expect(await here.pendingPhase, isNull);
    expect(here.undoNotes, hasLength(1));
    opened!.closeSync();
    await here.coordinator.uploadLocal();
    expectNothingKept();
  }, skip: Platform.isWindows ? false : 'Open files can be deleted elsewhere');

  test('a preview returns if its undo was killed and it was edited', () async {
    await outdated.killPull();
    final pulled = File(here.entries['replaced']!['thumbnail']! as String);
    // The undo has moved it away, but not yet returned the original.
    pulled.renameSync('${pulled.path}.cloud-backup-1');
    here.putEntry('replaced', name: 'mine');

    await outdated.settle();

    expect(await here.pendingPhase, isNull);
    expect(here.previewOf('replaced'), 'small their photo');
    expectNothingKept();
  });
}

/// Reports every file before anything happens to it.
base class _FileObserver extends IOOverrides {
  _FileObserver(this.onFile);

  final void Function(String path) onFile;

  @override
  File createFile(String path) {
    onFile(path);
    return super.createFile(path);
  }
}
