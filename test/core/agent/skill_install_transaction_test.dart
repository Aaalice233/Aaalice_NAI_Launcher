import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/agent/skill_archive_service.dart';
import 'package:nai_launcher/core/agent/skill_install_transaction.dart';
import 'package:path/path.dart' as p;

import '../../helpers/faulty_disk.dart';

const _names = ['a', 'b', 'c', 'd'];
const _files = ['SKILL.md', 'notes.md'];

/// Before and after an install that replaces `a` and `c`, and adds the others.
const _before = {'a': 'Old', 'c': 'Old'};
const _after = {'a': 'New', 'b': 'New', 'c': 'New', 'd': 'New'};

const _pending = '.skill-import-1';
const _moves = [
  ('a', '$_pending/backups/a'),
  ('$_pending/staged/a', 'a'),
  ('$_pending/staged/b', 'b'),
  ('c', '$_pending/backups/c'),
  ('$_pending/staged/c', 'c'),
  ('$_pending/staged/d', 'd'),
];

void main() {
  const service = SkillArchiveService();
  late Uint8List archive;
  late Directory temp;
  late Directory target;

  Directory folderAt(String path) => Directory(p.join(target.path, path));

  void put(String folder, String text) {
    for (final file in _files) {
      File(p.join(target.path, folder, file))
        ..createSync(recursive: true)
        ..writeAsStringSync(_skill(p.basename(folder), text));
    }
  }

  void putOnly(Map<String, String> texts) {
    if (target.existsSync()) target.deleteSync(recursive: true);
    target.createSync();
    texts.forEach(put);
  }

  /// What is installed, except that [_pending] and the like are left out.
  Map<String, String> installed() => {
    for (final folder in target.listSync())
      if (p.basename(folder.path) case final name when !name.startsWith('.'))
        for (final file in (folder as Directory).listSync(recursive: true))
          if (file is File)
            '$name/${p.basename(file.path)}': file.readAsStringSync(),
  };

  Map<String, String> skills(Map<String, String> texts) => {
    for (final MapEntry(key: name, value: text) in texts.entries)
      for (final file in _files) '$name/$file': _skill(name, text),
  };

  void expectOnly(Map<String, String> texts, {String? reason}) {
    expect(installed(), skills(texts), reason: reason);
    expect(target.listSync(), hasLength(texts.length), reason: reason);
  }

  void expectSuccess(Object? error, bool isExpected, String reason) =>
      expect(error, isExpected ? isNull : isNotNull, reason: reason);

  void remove(String folder) => folderAt(folder).deleteSync(recursive: true);

  Future<void> install() => service.install(
    bytes: archive,
    targetDirectory: target,
    replaceSkillNames: _before.keys.toSet(),
  );

  Future<void> recover() => service.recoverInterruptedInstalls(target);

  String? textOf(String name) =>
      switch (File(p.join(target.path, name, 'SKILL.md'))) {
        final file when file.existsSync() => RegExp(
          'description: (.*)',
        ).firstMatch(file.readAsStringSync())![1],
        _ => null,
      };

  /// Does [change] to all Skills, and returns what is left of them.
  Map<String, String> change(_Change change) {
    for (final name in _names) {
      final isThere = folderAt(name).existsSync();
      switch (change) {
        case _Change.edit when isThere:
        case _Change.reinstall when !isThere:
          put(name, 'Mine');
        case _Change.delete when isThere:
          remove(name);
        case _:
      }
    }
    return {for (final name in _names) name: ?textOf(name)};
  }

  /// Leaves an install that was killed after so many of its [_moves].
  void leaveInstall({required int moves}) {
    putOnly(_before);
    for (final name in _names) {
      put('$_pending/staged/$name', 'New');
    }
    folderAt('$_pending/backups').createSync();
    File(p.join(target.path, _pending, 'transaction.json')).writeAsStringSync(
      jsonEncode({'names': _names, 'backedUpNames': _before.keys.toList()}),
    );
    for (final (from, to) in _moves.take(moves)) {
      folderAt(from).renameSync(folderAt(to).path);
    }
  }

  setUp(() async {
    temp = Directory.systemTemp.createTempSync('skill-install-');
    target = Directory(p.join(temp.path, 'target'));
    putOnly(_after);
    archive = await service.exportSkills([
      for (final name in _names)
        (name: name, manifest: File(p.join(target.path, name, 'SKILL.md'))),
    ]);
  });

  tearDown(() => temp.deleteSync(recursive: true));

  group('an install', () {
    for (final fault in DiskFault.values) {
      test(
        'puts all Skills in place or none if ${fault.label}',
        () => atEveryChange(fault, (disk, reason) async {
          putOnly(_before);

          final error = await disk.run(install);

          final isComplete = _names.every(
            (name) => installed()['$name/SKILL.md'] == _skill(name, 'New'),
          );
          expectSuccess(error, isComplete || fault == DiskFault.kill, reason);
          final isOver = !await service.hasUnfinishedInstall(target);
          if (isOver || fault == DiskFault.failOnce) {
            expect(
              installed(),
              skills(isComplete ? _after : _before),
              reason: reason,
            );
          }
          if (isComplete) {
            put('a', 'Mine');
            remove('c');
          }
          await recover();
          expectOnly(
            isComplete
                ? {'a': 'Mine', 'b': 'New', if (!isOver) 'c': 'Old', 'd': 'New'}
                : _before,
            reason: reason,
          );
          return isComplete;
        }),
      );
    }

    test('can be noticed until it is over', () async {
      for (var at = 1, isOver = false; !isOver; at++) {
        putOnly(_before);
        final disk = FaultyDisk(
          DiskFault.kill,
          at,
          DeletionOrder.firstEntryFirst,
        );

        await disk.run(install);

        isOver = !disk.wasReached;
        final isNoticed = await service.hasUnfinishedInstall(target);
        final isUnpacked = target
            .listSync(recursive: true)
            .any((it) => p.basename(p.dirname(it.path)) == 'staged');
        if (isUnpacked) expect(isNoticed, isTrue, reason: 'Change $at');
        if (isOver) expect(isNoticed, isFalse);
      }
    });

    test('changes nothing while a file that it replaces is open', () async {
      putOnly(_before);
      final file = File(
        p.join(target.path, 'c', 'notes.md'),
      ).openSync(mode: FileMode.append);

      await expectLater(install(), throwsA(isA<FileSystemException>()));
      file.closeSync();

      expectOnly(_before);
    }, skip: Platform.isWindows ? false : 'Open files can be moved elsewhere');
  });

  group('an install that was killed', () {
    for (final fault in DiskFault.values) {
      test(
        'is undone in the end even if ${fault.label}',
        () => atEveryChange(fault, (disk, reason) async {
          leaveInstall(moves: _moves.length - 1);

          final error = await disk.run(recover);

          final isUndone = mapEquals(installed(), skills(_before));
          expectSuccess(error, isUndone || fault == DiskFault.kill, reason);
          if (!await service.hasUnfinishedInstall(target)) {
            expect(isUndone, isTrue, reason: reason);
          }
          if (isUndone) put('b', 'Mine');
          await recover();
          expectOnly({..._before, if (isUndone) 'b': 'Mine'}, reason: reason);
          return isUndone;
        }),
      );
    }

    test('is refused if a link took the place of its parts', () async {
      for (final part in [
        '',
        'staged',
        'staged/d',
        'backups',
        'backups/a',
        'transaction.json',
      ]) {
        leaveInstall(moves: _moves.length - 1);
        final elsewhere = Directory(p.join(temp.path, 'elsewhere'))
          ..createSync();
        final link = Link(p.join(target.path, _pending, part));
        if (FileSystemEntity.typeSync(link.path) !=
            FileSystemEntityType.notFound) {
          Directory(link.path).deleteSync(recursive: true);
        }
        await link.create(elsewhere.path);

        await expectLater(recover(), throwsFormatException, reason: part);

        expect(installed()['a/SKILL.md'], _skill('a', 'New'), reason: part);
        expect(link.existsSync(), isTrue, reason: part);
      }
    });

    test('may hold links to elsewhere', () async {
      for (final moves in [_moves.length - 1, _moves.length]) {
        final elsewhere = File(p.join(temp.path, 'elsewhere', 'file.txt'))
          ..createSync(recursive: true);
        leaveInstall(moves: moves);
        await Link(
          folderAt('$_pending/backups/a/link').path,
        ).create(elsewhere.parent.path);

        await recover();

        expect(
          Link(folderAt('a/link').path).existsSync(),
          moves < _moves.length,
        );
        expect(elsewhere.existsSync(), isTrue);
        expect(folderAt(_pending).existsSync(), isFalse);
      }
    });
  });

  group('what an interrupted install left', () {
    for (final change_ in _Change.values) {
      test(
        'is undone unless it was complete, after ${change_.label}',
        () async {
          for (var moves = 0; moves <= _moves.length; moves++) {
            leaveInstall(moves: moves);
            final left = change(change_);
            if (moves < _moves.length) {
              left.removeWhere(
                (name, _) => !folderAt('$_pending/staged/$name').existsSync(),
              );
            }
            final expected = {
              for (final name in _names)
                if (folderAt('$_pending/backups/$name').existsSync())
                  name: 'Old',
              ...left,
            };

            await recover();

            expectOnly(expected, reason: 'After $moves moves');
          }
        },
      );

      test('stays once 4.4.2 was done with it, after '
          '${change_.label}', () async {
        // That version deletes these in any order, and the marker that it is
        // done as well.
        const parts = ['committed', 'transaction.json', 'backups', 'staged'];
        for (var kept = 0; kept < 1 << parts.length; kept++) {
          leaveInstall(moves: _moves.length);
          File(p.join(target.path, _pending, 'committed')).createSync();
          final missing = [
            for (final (index, part) in parts.indexed)
              if (kept & 1 << index == 0) part,
          ];
          missing.map((part) => '$_pending/$part').forEach(remove);
          final left = change(change_);
          final isOver =
              !missing.contains('committed') ||
              missing.contains('transaction.json');
          expect(
            await service.hasUnfinishedInstall(target),
            !isOver,
            reason: 'Without $missing',
          );

          await recover();

          expectOnly({
            // 4.4.2 undid it if it could not delete all of that, so what is
            // gone may be its doing.
            if (!isOver && !missing.contains('backups')) ..._before,
            ...left,
          }, reason: 'Without $missing');
        }
      });
    }

    test('stays undone once 4.4.2 was done with that', () async {
      const parts = ['transaction.json', 'backups', 'staged'];
      for (var kept = 0; kept < 1 << parts.length; kept++) {
        leaveInstall(moves: 0);
        for (final name in ['a', 'b', 'c']) {
          remove('$_pending/staged/$name');
        }
        for (final (index, part) in parts.indexed) {
          if (kept & 1 << index == 0) remove('$_pending/$part');
        }

        await recover();

        expectOnly(_before, reason: 'Parts kept: $kept');
      }
    });

    test('is undone if 4.4.2 was killed while it did that', () async {
      // It deletes what this version moves back to where it waited.
      leaveInstall(moves: _moves.length - 1);
      remove('c');
      folderAt('$_pending/backups/c').renameSync(folderAt('c').path);
      File(p.join(target.path, 'b', 'SKILL.md')).deleteSync();

      await recover();

      expectOnly(_before);
    });

    for (final fault in DiskFault.values) {
      test(
        'is not lost if 4.4.2 was killed while it undid all of it, even if '
        '${fault.label}',
        () => atEveryChange(fault, (disk, reason) async {
          // After the disk had no room for the marker that it was done.
          leaveInstall(moves: _moves.length);
          remove('d');
          File(p.join(target.path, 'c', 'SKILL.md')).deleteSync();
          put('a', 'Mine');

          final error = await disk.run(recover);

          final isBack = textOf('c') == 'Old';
          expectSuccess(error, isBack || fault == DiskFault.kill, reason);
          if (!isBack && folderAt('c').existsSync()) {
            expect(installed(), contains('c/notes.md'), reason: reason);
          }
          if (isBack) put('c', 'Mine');
          await recover();
          expectOnly({
            'a': 'Mine',
            'b': 'New',
            'c': isBack ? 'Mine' : 'Old',
          }, reason: reason);
          return isBack;
        }),
      );
    }

    test('takes the place of a folder that is not a Skill', () async {
      leaveInstall(moves: 1);
      put('a', 'Mine');
      File(p.join(target.path, 'a', 'SKILL.md')).deleteSync();

      await recover();

      expectOnly(_before);
    });

    test('does not take that place while a file there is open', () async {
      leaveInstall(moves: _moves.length);
      File(
        p.join(target.path, 'c', 'SKILL.md'),
      ).renameSync(p.join(target.path, 'c', 'another.md'));
      final file = File(
        p.join(target.path, 'c', 'notes.md'),
      ).openSync(mode: FileMode.append);
      final left = installed();

      await expectLater(recover(), throwsA(isA<FileSystemException>()));
      expect(installed(), left);
      file.closeSync();
      await recover();

      expectOnly({..._after, 'c': 'Old'});
    }, skip: Platform.isWindows ? false : 'Open files can be moved elsewhere');

    test('does not take the place of what a later one moved away', () async {
      leaveInstall(moves: _moves.length);
      folderAt(_pending).renameSync(folderAt('.skill-import-0').path);
      put('$_pending/staged/c', 'Newer');
      put('$_pending/backups/c', 'Mine');
      File(p.join(target.path, _pending, 'transaction.json')).writeAsStringSync(
        jsonEncode({
          'names': ['c'],
          'backedUpNames': ['c'],
        }),
      );
      remove('c');

      await recover();

      expectOnly({..._after, 'c': 'Mine'});
    });

    test('does not take the place of something else', () async {
      leaveInstall(moves: _moves.length);
      final elsewhere = Directory(p.join(temp.path, 'elsewhere'))..createSync();
      remove('a');
      await Link(folderAt('a').path).create(elsewhere.path);
      remove('c');
      final file = File(folderAt('c').path)..createSync();

      await recover();

      expect(Link(folderAt('a').path).targetSync(), elsewhere.path);
      expect(file.existsSync(), isTrue);
      expect(target.listSync(), hasLength(_names.length));
    });
  });

  group('removing a Skill', () {
    setUp(() => putOnly(_before));

    Future<void> uninstall() =>
        service.uninstall(targetDirectory: target, name: 'a');

    for (final fault in DiskFault.values) {
      test(
        'removes all of it or nothing if ${fault.label}',
        () => atEveryChange(fault, (disk, reason) async {
          putOnly(_before);

          final error = await disk.run(uninstall);

          final isGone = !folderAt('a').existsSync();
          expectSuccess(error, isGone || fault == DiskFault.kill, reason);
          if (fault == DiskFault.failOnce && !isGone) expectOnly(_before);
          await recover();
          expectOnly({if (!isGone) 'a': 'Old', 'c': 'Old'}, reason: reason);
          return isGone;
        }),
      );
    }

    test('changes nothing while one of its files is open', () async {
      final file = File(
        p.join(target.path, 'a', 'notes.md'),
      ).openSync(mode: FileMode.append);

      await expectLater(uninstall(), throwsA(isA<FileSystemException>()));
      file.closeSync();

      expectOnly(_before);
    }, skip: Platform.isWindows ? false : 'Open files can be moved elsewhere');
  });

  test('installs a Skill where modification times cannot be set', () async {
    final file = _FileWithoutTime();

    await const SkillInstallTransactionManager().setModificationTime([
      file,
    ], DateTime(2020));

    expect(file.refusals, 1);
  });
}

String _skill(String name, String text) =>
    '---\nname: $name\ndescription: $text\n---\nInstructions.\n';

/// What a user may do with a Skill before the next start.
enum _Change {
  nothing('nothing else'),
  edit('edits'),
  delete('deletions'),
  reinstall('installs by hand');

  const _Change(this.label);

  final String label;
}

class _FileWithoutTime extends Fake implements File {
  int refusals = 0;

  @override
  Future<void> setLastModified(DateTime time) async {
    refusals++;
    throw const FileSystemException('Cannot set file modification time');
  }
}
