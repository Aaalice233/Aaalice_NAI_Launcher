import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';

import 'undo_test_device.dart';

/// A killed pull is only undone by the next sync, and by then the device may
/// hold more than what that pull wrote.
void main() {
  late OutdatedDevice outdated;
  late UndoTestDevice here;

  setUpAll(() async {
    outdated = await OutdatedDevice.prepare();
    here = outdated.here;
  });
  tearDownAll(() => outdated.dispose());
  setUp(() => outdated.startOver());

  File manifest() => File('${here.skillFolder.path}/added/SKILL.md');

  /// Expects everything but the Skill `added` to be as it was [before].
  void expectOnlySkillLeft(Map<String, Object?> before) {
    manifest().parent.deleteSync(recursive: true);
    expect(here.state, before);
  }

  group('a Skill that was pulled stays', () {
    final edits = <String, void Function()>{
      'if it was edited': () =>
          here.writeSkill('added', 'mine', backedUp: false),
      'if a file was added to it': () =>
          File('${manifest().parent.path}/notes.md').writeAsStringSync('mine'),
      'if the user installed the same one again': () {
        manifest().parent.deleteSync(recursive: true);
        here.writeSkill('added', 'v1', backedUp: false);
      },
    };
    for (final MapEntry(key: reason, value: edit) in edits.entries) {
      test(reason, () async {
        final before = here.state;
        await outdated.killPull();
        edit();
        final edited = here.readSkill('added');

        await outdated.settle();

        expect(here.readSkill('added'), edited);
        expect(await here.pendingPhase, isNull);
        expectOnlySkillLeft(before);
      });
    }

    test('if it is part of the backup by now', () async {
      await outdated.killPull();
      here.backedUpSkills.add('added');

      await here.coordinator.uploadLocal();

      const skills = {'edited': 'v1', 'added': 'v1'};
      expect(here.content['skills'], skills);
      expect((await outdated.cloud.download())['skills'], skills);
    });

    test('if the user installed it before the pull came to it', () async {
      final before = here.state;
      await outdated.killPull(writes: 1);
      expect(manifest().existsSync(), isFalse);
      here.writeSkill('added', 'v1', backedUp: false);

      await outdated.settle();

      expect(here.readSkill('added'), 'v1');
      expectOnlySkillLeft(before);
    });
  });

  test('a Skill that was there before the pull stays', () async {
    for (final body in ['v1', 'mine']) {
      outdated.startOver();
      here.writeSkill('added', body, backedUp: false);
      manifest().setLastModifiedSync(DateTime(2020));
      final before = here.state;
      // The same Skill is not installed again.
      final isSame = body == 'v1';
      await outdated.killPull(writes: outdated.writesOfPull - (isSame ? 1 : 0));

      await outdated.settle();

      expect(here.state, before);
      if (isSame) expect(manifest().lastModifiedSync(), DateTime(2020));
    }
  });

  test('a preview chosen since stays, and the others return', () async {
    await outdated.killPull();
    here
      ..putEntry('replaced', preview: 'my new photo')
      ..putEntry('bare', preview: 'my first');

    await outdated.settle();

    expect(here.previewOf('replaced'), 'my new photo');
    expect(here.previewOf('bare'), 'my first');
    expect(here.previewOf('deleted'), 'my drawing');
    expect(here.previewOf('untouched'), 'my sketch');
    expect(here.previewOf('downloaded'), 'small their sketch');
    expect(here.previews, hasLength(5));
  });

  test('a preview chosen since stays even if none are backed up', () async {
    here.backsUpPreviews = false;
    final writes = await here.countWrites(outdated.pull);
    outdated.startOver();
    here.backsUpPreviews = false;
    await outdated.killPull(writes: writes);
    expect(here.previewOf('bare'), 'small their first');
    here.putEntry('bare', preview: 'my first');

    await outdated.settle();

    expect(await here.pendingPhase, isNull);
    expect(here.previewOf('bare'), 'my first');
  });

  test('a preview removed since does not return', () async {
    await outdated.killPull();
    here.putEntry('replaced', bare: true);

    await outdated.settle();

    expect(here.entries['replaced'], isNot(contains('thumbnail')));
    expect(here.previews, hasLength(3));
  });

  test('entries renamed since keep the previews that were pulled', () async {
    await outdated.killPull();
    here
      ..putEntry('replaced', name: 'mine')
      ..putEntry('downloaded', name: 'mine');

    await outdated.settle();

    expect(here.previewOf('replaced'), 'small their photo');
    expect(here.previewOf('downloaded'), 'small their new sketch');
    expect(here.keptPreviews, isEmpty);
  });

  test('an entry renamed since gets back the preview it lost', () async {
    final before = here.previews;
    await outdated.killPullWithoutPreviews();
    expect(here.previews, isNot(before));
    here
      ..putEntry('replaced', name: 'mine')
      ..putEntry('bare', name: 'mine');

    await outdated.settle();

    expect(here.entries['replaced']!['name'], 'mine');
    expect(here.previewOf('replaced'), 'my photo');
    expect(here.entries['bare'], isNot(contains('thumbnail')));
    expect(here.previews, before);
  });

  // All writes in one test would take too long on a slow machine.
  for (final (which, first) in [('odd', 1), ('even', 2)]) {
    test('entries renamed after an undo that was killed after any of its '
        '$which writes keep a preview', () async {
      here
        ..putEntry('lost', preview: 'my draft')
        ..movePreview('replaced', here.formerLibrary);
      await outdated.killPull();
      final killed = here.remember();
      final count = await here.countWrites(outdated.settle);
      for (var writes = first; writes <= count; writes += 2) {
        final reason = 'killed after $writes writes';
        killed();
        await here.killAfterWrites(writes, outdated.settle);
        final ids = here.entries.keys;
        for (final id in ids) {
          here.putEntry(id, name: 'mine');
        }

        await outdated.settle();

        expect(await here.pendingPhase, isNull);
        final entries = here.entries;
        final shown = {
          for (final id in entries.keys)
            if (entries[id]!.containsKey('thumbnail')) id,
        };
        expect(shown, containsAll(['replaced', 'lost', 'downloaded']));
        for (final id in ids) {
          expect(entries[id]!['name'], 'mine', reason: reason);
        }
        for (final id in shown) {
          expect(here.previewOf(id), isNotNull, reason: '$id, $reason');
        }
        expect(here.images, hasLength(shown.length), reason: reason);
      }
    });
  }

  test('a preview chosen since is not joined by the one it kept out', () async {
    final before = here.previews;
    await outdated.killPullWithoutPreviews();
    here.putEntry('bare', preview: 'my first');

    await outdated.settle();

    expect(here.previewOf('bare'), 'my first');
    expect(here.previews, hasLength(before.length + 1));
  });

  test('an edit made while the pull takes its notes stays', () async {
    here.onNoting = () {
      here.onNoting = null;
      here.putEntry('replaced', name: 'mine');
    };

    await outdated.pull();

    expect(here.onNoting, isNull);
    expect(here.entries['replaced']!['name'], 'mine');
    expect(here.previewOf('replaced'), 'my photo');
    expect(here.notes, {'shared': 'v2'});
  });

  test('a preview returns compressed if its original was lost', () async {
    final before = here.state;
    await outdated.killPull();
    here.keptPreviews
        .singleWhere((file) => file.readAsStringSync() == 'my drawing')
        .deleteSync();

    await outdated.settle();

    expect(here.previewOf('deleted'), 'small my drawing');
    here.putEntry('deleted', preview: 'my drawing');
    expect(here.state['skills'], before['skills']);
    expect(here.previewOf('replaced'), 'my photo');
    expect(here.previews.values.toSet(), {
      'my photo',
      'my drawing',
      'my sketch',
      'small their sketch',
    });
  });

  test('a question that was there before the pull stays', () async {
    here.isAsking = true;
    await outdated.killPull();

    await outdated.settle();

    expect(here.isAsking, isTrue);
  });

  group('a pull is undone as far as its records go', () {
    final losses = <String, void Function()>{
      'if an earlier version took no notes': () {
        Directory('${here.root.path}/undo').deleteSync(recursive: true);
        for (final file in here.keptPreviews) {
          file.deleteSync();
        }
      },
      'if its notes were cut off': () =>
          here.undoNotes.single.writeAsBytesSync(const []),
      // Such a file is not even text.
      'if a disk damaged its notes': () =>
          here.undoNotes.single.writeAsBytesSync(const [0xff, 0xfe, 0x00]),
      for (final (index, notes) in const <Object>[
        [],
        {'version': 2, 'notes': <String, Object?>{}},
        {'user-tag-library': []},
        {
          'user-tag-library': {'entry:replaced': 'picked.png'},
        },
      ].indexed)
        'if another app version took notes $index': () =>
            _writeNotes(here.undoNotes.single, notes),
    };
    for (final MapEntry(key: reason, value: lose) in losses.entries) {
      test(reason, () async {
        await outdated.killPull();
        lose();

        await outdated.settle();

        expect(await here.pendingPhase, isNull);
        expect(here.undoNotes, isEmpty);
        expect(here.keptPreviews, isEmpty);
        expect(here.notes, {'shared': 'v1'});
        expect(here.content['skills'], {'edited': 'v1', 'added': 'v1'});
        expect(here.entries.keys.toSet(), {
          'replaced',
          'deleted',
          'untouched',
          'lost',
          'renamed',
          'bare',
          'downloaded',
        });
        expect(here.entries['renamed']!['name'], 'renamed');
        expect(here.previewOf('replaced'), 'small my photo');
        expect(here.previewOf('deleted'), 'small my drawing');
        expect(here.previewOf('untouched'), 'my sketch');
        expect(here.previewOf('downloaded'), 'small their sketch');
        expect(here.isAsking, isTrue);
      });
    }

    test('if only some fields of its notes can be read', () async {
      const unreadable = <String, Map<String, Object?>>{
        'entry:replaced': {'path': 5, 'hadFile': true, 'replacedBy': null},
        'entry:deleted': {'path': null, 'hadFile': true, 'replacedBy': null},
        'entry:downloaded': {'path': 'picked.png'},
      };
      await outdated.killPull();
      _writeNotes(here.undoNotes.single, {
        'user-tag-library': unreadable,
        'agent-skills': {
          'workspace:added': {'contentHash': 5, 'installedAt': 'today'},
          'selection': {'contentHash': 5, 'installedAt': 'today'},
        },
      });

      await outdated.settle();

      expect(await here.pendingPhase, isNull);
      expect(here.keptPreviews, isEmpty);
      expect(here.content['skills'], {'edited': 'v1', 'added': 'v1'});
      expect(here.previewOf('replaced'), 'small my photo');
      expect(here.previewOf('deleted'), 'small my drawing');
      expect(here.previewOf('downloaded'), 'small their sketch');
    });

    test('but not while another program has its notes open', () async {
      final before = here.state;
      await outdated.killPull();
      final notes = here.undoNotes.single.openSync(mode: FileMode.append)
        ..lockSync();

      await expectLater(outdated.settle(), throwsA(isA<FileSystemException>()));
      notes.closeSync();
      expect(await here.pendingPhase, JournalPhase.applyStarted);

      await outdated.settle();
      expect(here.state, before);
    }, skip: Platform.isWindows ? false : 'Locks do not keep readers out');
  });
}

void _writeNotes(File file, Object notes) => file.writeAsStringSync(
  jsonEncode({
    'sha256': '${sha256.convert(utf8.encode(jsonEncode(notes)))}',
    'content': notes,
  }),
);
