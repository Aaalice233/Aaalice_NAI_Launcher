import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/services/tag_library_portable_thumbnail_store.dart';
import 'package:path/path.dart' as p;

import 'undo_test_device.dart';

/// An entry can show a file that is not its alone: an image of the user's, or
/// the preview of another entry. A pull that changes the entry must leave that
/// file to the others.
void main() {
  late OutdatedDevice outdated;
  late UndoTestDevice here;

  setUpAll(() async {
    outdated = await OutdatedDevice.prepare();
    here = outdated.here;
  });
  tearDownAll(() => outdated.dispose());
  setUp(() => outdated.startOver());

  test("a pull never touches the user's images", () async {
    here
      ..movePreview('replaced', here.pictures)
      ..movePreview('deleted', here.pictures)
      ..movePreview('downloaded', here.formerLibrary);
    final before = here.state;
    final restart = here.remember();
    Map<String, String> images() => here.imagesIn(here.pictures);
    final untouched = images();
    expect(untouched.values, ['my photo', 'my drawing']);
    for (final (moment, isDue) in [
      (
        'their picture is there',
        () => here.previews.containsKey('replaced.jpg'),
      ),
      ('the entry shows it', () => here.previewOf('replaced') != 'my photo'),
    ]) {
      outdated.startOver();
      restart();
      await here.killWhileWriting(outdated.pull, isDue: isDue);
      outdated.isBackupLatest = false;
      expect(images(), untouched, reason: 'killed once $moment');

      await outdated.settle();

      expect(here.state, before, reason: 'killed once $moment');
    }
    outdated.startOver();
    restart();

    await outdated.pull();

    expect(images(), untouched);
    expect(here.previewOf('replaced'), 'small their photo');
    expect(here.entries, isNot(contains('deleted')));
    expect(here.previewOf('downloaded'), 'small their new sketch');
    expect(here.imagesIn(here.formerLibrary), isEmpty);
  });

  test('an image that the user deleted since comes from the backup', () async {
    here.movePreview('replaced', here.pictures);
    await outdated.killPull();
    here.pictures.deleteSync(recursive: true);

    await outdated.settle();

    expect(here.previewOf('replaced'), 'small my photo');
    expect(here.pictures.existsSync(), isFalse);
  });

  group('two entries never lose their previews', () {
    late UndoTestDevice device;
    late UserTagLibraryCloudSyncAdapter library;
    late Map<String, PortableSyncRecord> before;

    setUp(() async {
      device = UndoTestDevice(
        outdated.cloud,
        await outdated.cloud.root.createTemp('two-entries-'),
      );
    });

    /// Lets both show the file at their path, which holds its name.
    Future<void> show(Map<String, String> paths) async {
      for (final path in paths.values) {
        File(path)
          ..createSync(recursive: true)
          ..writeAsStringSync(p.basename(path));
      }
      device.entries = {
        for (final MapEntry(key: id, value: path) in paths.entries)
          id: {'id': id, 'name': id, 'content': id, 'thumbnail': path},
      };
      library = device
          .buildAdapters()
          .whereType<UserTagLibraryCloudSyncAdapter>()
          .single;
      before = {
        await for (final record in library.exportRecords())
          record.id.split(':').last: record,
      };
    }

    PortableSyncRecord pulled(String id, {required bool deleted}) =>
        PortableSyncRecord(
          adapterId: library.id,
          id: before[id]!.id,
          kind: before[id]!.kind,
          deleted: deleted,
          data: deleted ? const {} : before[id]!.data,
          resource: deleted
              ? null
              : PortableSyncResource(
                  relativePath: before[id]!.resource!.relativePath,
                  length: 'their $id'.length,
                  openRead: () => Stream.value(utf8.encode('their $id')),
                ),
        );

    Map<String, String?> shown() => {
      for (final id in device.entries.keys) id: device.previewOf(id),
    };

    Set<String> canonical(Iterable<String> paths) =>
        paths.map(p.canonicalize).toSet();

    final places = <String, Map<String, String> Function()>{
      for (final MapEntry(key: whose, value: (one, two)) in {
        'if they share one': ('picked.png', 'picked.png'),
        'if they share that of the first': ('one.jpg', 'one.jpg'),
        'if they share that of the second': ('two.jpg', 'two.jpg'),
        'if one has the name of the other': ('picked.png', 'one.jpg'),
        'if both have the name of the other': ('two.jpg', 'one.jpg'),
      }.entries)
        whose: () => {
          for (final (id, name) in [('one', one), ('two', two)])
            id: p.join(device.documents.path, 'tag_library_thumbnails', name),
        },
      'if they share one of a former library': () => {
        for (final id in ['one', 'two'])
          id: p.join(device.formerLibrary.path, 'one.jpg'),
      },
      'if they share an image of the user': () => {
        for (final id in ['one', 'two'])
          id: p.join(device.pictures.path, 'one.jpg'),
      },
    };
    for (final MapEntry(key: place, value: locate) in places.entries) {
      test(place, () async {
        final paths = locate();
        await show(paths);
        final startOver = device.remember();
        for (final (:changes, :applied, :undone) in _combinations) {
          startOver();
          final how = '$changes, applied to $applied, undone for $undone';
          final records = [
            for (final id in applied)
              pulled(id, deleted: changes[id] == 'deleted'),
          ];

          final notes = await library.takeUndoNotes(records);
          await library.apply(records);

          expect(shown(), {
            for (final MapEntry(key: id, value: change) in changes.entries)
              if (change != 'deleted')
                id: change == 'kept' ? p.basename(paths[id]!) : 'their $id',
          }, reason: how);

          Future<void> undo() =>
              library.undo([for (final id in undone) before[id]!], notes);

          Future<void> expectUndone(String how) async {
            await library.discardKept(notes);
            expect(shown(), {
              for (final MapEntry(key: id, value: change) in changes.entries)
                if (change == 'kept' || undone.contains(id))
                  id: p.basename(paths[id]!)
                else if (change == 'replaced')
                  id: 'their $id',
            }, reason: how);
            for (final id in undone) {
              expect(device.entries[id]!['thumbnail'], paths[id], reason: how);
            }
            expect(
              canonical(device.images.map((image) => image.path)),
              canonical([
                for (final entry in device.entries.values)
                  entry['thumbnail']! as String,
                ...paths.values.where((path) => !_isInLibrary(path)),
              ]),
              reason: how,
            );
          }

          final killed = device.remember();
          if (undone.isNotEmpty) await undo();
          await expectUndone(how);
          for (var count = 1; count <= undone.length; count++) {
            killed();
            await device.killAfterWrites(count, undo);
            await undo();
            await expectUndone('$how, but killed after $count of them');
          }
        }
      });
    }
  });
}

bool _isInLibrary(String path) => TagLibraryPortableThumbnailStore.owns(path);

/// Every way to change one or both of two entries, in either order, and then to
/// undo that for all, one or none of them.
Iterable<
  ({Map<String, String> changes, List<String> applied, List<String> undone})
>
get _combinations sync* {
  const kinds = ['kept', 'replaced', 'deleted'];
  for (final one in kinds) {
    for (final two in kinds) {
      final changes = {'one': one, 'two': two};
      final changed = [
        for (final id in changes.keys)
          if (changes[id] != 'kept') id,
      ];
      final orders = [
        changed,
        if (changed.length > 1) changed.reversed.toList(),
      ];
      for (final applied in orders) {
        for (final undone in [
          ...orders,
          if (changed.length > 1)
            for (final id in changed) [id],
          <String>[],
        ]) {
          yield (changes: changes, applied: applied, undone: undone);
        }
      }
    }
  }
}
