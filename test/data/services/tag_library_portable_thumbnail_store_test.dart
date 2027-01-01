import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/services/tag_library_portable_thumbnail_store.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late PathProviderPlatform previousPlatform;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('tag-thumbnail-sync-');
    previousPlatform = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _PathProvider(root.path);
  });

  tearDown(() async {
    PathProviderPlatform.instance = previousPlatform;
    await root.delete(recursive: true);
  });

  test(
    'extension replacement removes the old extension after commit',
    () async {
      final directory = Directory(p.join(root.path, 'tag_library_thumbnails'))
        ..createSync(recursive: true);
      final old = File(p.join(directory.path, 'entry.png'))
        ..writeAsBytesSync([1]);
      const store = TagLibraryPortableThumbnailStore();

      final mutation = await store.stage(
        'entry',
        extension: '.webp',
        bytes: Stream.value([2]),
        existingPath: old.path,
      );
      await mutation.commit();

      expect(old.existsSync(), isFalse);
      expect(File(p.join(directory.path, 'entry.webp')).readAsBytesSync(), [2]);
    },
  );

  test('tombstone deletes thumbnail and rollback restores it', () async {
    final directory = Directory(p.join(root.path, 'tag_library_thumbnails'))
      ..createSync(recursive: true);
    final old = File(p.join(directory.path, 'entry.jpg'))
      ..writeAsBytesSync([3]);
    const store = TagLibraryPortableThumbnailStore();

    final mutation = await store.stage(
      'entry',
      extension: null,
      bytes: null,
      existingPath: old.path,
    );
    expect(old.existsSync(), isFalse);
    await mutation.rollback();

    expect(old.readAsBytesSync(), [3]);

    final committedTombstone = await store.stage(
      'entry',
      extension: null,
      bytes: null,
      existingPath: old.path,
    );
    await committedTombstone.commit();
    expect(old.existsSync(), isFalse);
  });

  group('undoing a change', () {
    const store = TagLibraryPortableThumbnailStore();
    late Directory directory;

    setUp(() {
      directory = Directory(p.join(root.path, 'tag_library_thumbnails'))
        ..createSync(recursive: true);
    });

    File file(String name) => File(p.join(directory.path, name));
    Map<String, List<int>> filesIn(Directory folder) => {
      for (final entity in folder.listSync())
        p.basename(entity.path): (entity as File).readAsBytesSync(),
    };
    Map<String, List<int>> files() => filesIn(directory);

    /// What entries show, by their IDs.
    TagLibraryThumbnailLinks links(Map<String, File?> shown) =>
        TagLibraryThumbnailLinks(shown.map((id, it) => MapEntry(id, it?.path)));

    /// Replaces the thumbnail in [original] for as long as it can be undone.
    Future<PortableThumbnailMutation> replace(
      File original, {
      bool keepsExisting = true,
      String entryId = 'entry',
      TagLibraryThumbnailLinks? links,
    }) => store.stage(
      entryId,
      extension: '.jpg',
      bytes: Stream.value([2]),
      existingPath: original.path,
      keepsExisting: keepsExisting,
      links: links,
    );

    Future<PortableThumbnailMutation?> restore(
      File original, {
      bool hadFile = true,
      File? current,
      String entryId = 'entry',
      TagLibraryThumbnailLinks? links,
    }) => store.restore(
      entryId,
      path: original.path,
      hadFile: hadFile,
      existingPath: (current ?? file('entry.jpg')).path,
      links: links,
    );

    test('knows what entries show, and what they did before', () async {
      final former = file('former.png')..writeAsBytesSync([1]);
      final shown = links({'entry': former});
      expect(await shown.isShown(former.path), isTrue);
      expect(await shown.isShown(former.path, exceptBy: 'entry'), isFalse);

      shown.update('entry', file('missing.png').path);

      expect(await shown.isShown(former.path), isFalse);
      expect(shown.isTaken('former.png', exceptBy: 'other'), isTrue);
      expect(shown.isTaken('former.png', exceptBy: 'entry'), isFalse);
    });

    test('knows what entries will show again', () async {
      final pulled = file('entry.jpg')..writeAsBytesSync([2]);
      final original = file('other.jpg')..writeAsBytesSync([1]);
      final shown = TagLibraryThumbnailLinks(
        {'entry': pulled.path},
        returning: {'entry': original.path},
      );
      for (final its in [pulled, original]) {
        expect(await shown.isShown(its.path, exceptBy: 'other'), isTrue);
        expect(await shown.isShown(its.path, exceptBy: 'entry'), isFalse);
      }
      expect(shown.isTaken('other.jpg', exceptBy: 'other'), isTrue);

      shown.update('entry', original.path);

      expect(await shown.isShown(original.path), isTrue);
      expect(await shown.isShown(pulled.path), isFalse);
    });

    for (final name in ['picked.png', 'entry.jpg']) {
      test('returns $name itself', () async {
        final original = file(name)
          ..writeAsBytesSync([1])
          ..setLastModifiedSync(DateTime(2020));
        await (await replace(original)).commit();
        expect(files(), {
          'entry.jpg': [2],
          '$name.cloud-undo': [1],
        });

        final restored = await restore(original);
        await restored!.commit();

        expect(restored.path, original.path);
        expect(original.lastModifiedSync(), DateTime(2020));
        expect(files(), {
          name: [1],
        });
      });

      test('of $name can be undone itself', () async {
        final original = file(name)..writeAsBytesSync([1]);
        await (await replace(original)).rollback();
        expect(files(), {
          name: [1],
        });
        await (await replace(original)).commit();
        final replaced = files();

        await (await restore(original))!.rollback();

        expect(files(), replaced);
      });

      test('changes nothing if $name was lost', () async {
        final original = file(name)..writeAsBytesSync([1]);
        await (await replace(original)).commit();
        file('$name.cloud-undo').deleteSync();

        expect(await restore(original), isNull);

        expect(files(), {
          'entry.jpg': [2],
        });
      });
    }

    test('is not needed for a change that failed', () async {
      for (final name in ['picked.png', 'entry.jpg']) {
        final original = file(name)..writeAsBytesSync([1]);
        final obstacle = Directory('${original.path}.cloud-undo')..createSync();

        await expectLater(
          replace(original),
          throwsA(isA<FileSystemException>()),
        );

        obstacle.deleteSync();
        expect(files(), {
          name: [1],
        });
        original.deleteSync();
      }
    });

    test('goes on if the original has already returned', () async {
      final original = file('picked.png')..writeAsBytesSync([1]);

      final restored = await restore(original);
      await restored!.commit();

      expect(restored.path, original.path);
      expect(files(), {
        'picked.png': [1],
      });
    });

    test('returns only the path of a file that was missing', () async {
      for (final name in ['missing.png', 'entry.jpg']) {
        file('entry.jpg').writeAsBytesSync([2]);

        final restored = await restore(file(name), hadFile: false);
        await restored!.commit();

        expect(restored.path, file(name).path);
        expect(files(), isEmpty);
      }
    });

    test('returns to having no thumbnail', () async {
      final added = file('entry.jpg')..writeAsBytesSync([2]);

      final restored = await store.restore(
        'entry',
        path: null,
        hadFile: false,
        existingPath: added.path,
      );
      await restored!.commit();

      expect(restored.path, isNull);
      expect(files(), isEmpty);
    });

    for (final isReplaced in [true, false]) {
      final state = isReplaced ? 'replaced' : 'untouched';

      test('finds an $state original whose folder was moved', () async {
        final original = file('picked.png')..writeAsBytesSync([1]);
        if (isReplaced) await (await replace(original)).commit();
        final moved = Directory(p.join(root.path, 'moved'))..createSync();
        directory.renameSync(p.join(moved.path, 'tag_library_thumbnails'));
        PathProviderPlatform.instance = _PathProvider(moved.path);
        directory = Directory(p.join(moved.path, 'tag_library_thumbnails'));

        final restored = await restore(original);
        await restored!.commit();

        expect(restored.path, file('picked.png').path);
        expect(files(), {
          'picked.png': [1],
        });
      });
    }

    test('works in a folder that is not the own one anymore', () async {
      final former = Directory(
        p.join(root.path, 'former', 'tag_library_thumbnails'),
      )..createSync(recursive: true);
      final original = File(p.join(former.path, 'picked.png'))
        ..writeAsBytesSync([1]);
      await (await replace(original)).commit();
      expect(original.existsSync(), isFalse);

      await (await restore(original))!.commit();
      expect(original.readAsBytesSync(), [1]);
      expect(files(), isEmpty);

      await (await replace(original)).commit();
      await store.discardKept([
        original.path,
      ], links: links({'entry': file('entry.jpg')}));
      expect(former.listSync(), isEmpty);
    });

    group('where the former folder is a link to the own one', () {
      late File linked;

      setUp(() {
        final documents = Directory(p.join(root.path, 'documents'))
          ..createSync();
        directory = Directory(p.join(documents.path, 'tag_library_thumbnails'))
          ..createSync();
        PathProviderPlatform.instance = _PathProvider(documents.path);
        final former = p.join(root.path, 'former');
        // Dart needs more rights for links than Windows does.
        Platform.isWindows
            ? Process.runSync('cmd', [
                '/c',
                'mklink',
                '/J',
                former,
                documents.path,
              ])
            : Link(former).createSync(documents.path);
        linked = File(p.join(former, 'tag_library_thumbnails', 'entry.jpg'))
          ..writeAsBytesSync([1]);
        expect(file('entry.jpg').readAsBytesSync(), [1]);
      });

      test('leaves a file that another entry shows', () async {
        final shown = links({'entry': linked, 'other': linked});

        final replaced = await replace(linked, links: shown);
        await replaced.commit();
        final current = File(replaced.path!);
        shown.update('entry', current.path);

        expect(linked.readAsBytesSync(), [1]);
        await (await restore(linked, current: current, links: shown))!.commit();
        expect(files(), {
          'entry.jpg': [1],
        });
      });

      test('returns the original unless it was lost', () async {
        await (await replace(linked)).commit();
        await (await restore(linked))!.commit();
        expect(files(), {
          'entry.jpg': [1],
        });
        await (await replace(linked)).commit();
        file('entry.jpg.cloud-undo').deleteSync();

        expect(await restore(linked), isNull);

        expect(files(), {
          'entry.jpg': [2],
        });
      });

      test('returns to a file that only had to stay for another', () async {
        final replaced = await replace(
          linked,
          links: links({'entry': linked, 'other': linked}),
        );
        await replaced.commit();
        final current = File(replaced.path!);

        final restored = await restore(
          linked,
          current: current,
          links: links({'entry': current}),
        );
        await restored!.commit();

        expect(files(), {
          'entry.jpg': [1],
        });
      });
    });

    test('keeps an original whose folder was moved before', () async {
      final stale = File(
        p.join(root.path, 'former', 'tag_library_thumbnails', 'entry.jpg'),
      );
      file('entry.jpg').writeAsBytesSync([1]);

      await (await replace(stale)).commit();
      await (await restore(stale, hadFile: false))!.commit();
      await store.discardKept([], links: links({'entry': stale}));

      expect(files(), {
        'entry.jpg': [1],
      });
    });

    group('leaves an image of the user', () {
      late Directory pictures;
      late File image;
      late Map<String, List<int>> before;

      setUp(() {
        pictures = Directory(p.join(root.path, 'pictures'))..createSync();
        image = File(p.join(pictures.path, 'cover.jpg'))..writeAsBytesSync([1]);
        for (final name in ['cover.jpg.cloud-undo', 'entry.jpg']) {
          File(p.join(pictures.path, name)).writeAsBytesSync([3]);
        }
        before = filesIn(pictures);
      });

      test('where it is when an entry shows another', () async {
        for (final keepsExisting in [true, false]) {
          await (await replace(image, keepsExisting: keepsExisting)).commit();

          expect(filesIn(pictures), before);
          expect(files(), {
            'entry.jpg': [2],
          });
        }
      });

      test('where it is when its entry is deleted', () async {
        final deleted = await store.stage(
          'entry',
          extension: null,
          bytes: null,
          existingPath: image.path,
          keepsExisting: true,
        );
        await deleted.commit();

        expect(filesIn(pictures), before);
        expect(files(), isEmpty);
      });

      test('where it is when the entry returns to it', () async {
        await (await replace(image)).commit();

        final restored = await restore(image);
        await restored!.commit();

        expect(restored.path, image.path);
        expect(filesIn(pictures), before);
        expect(files(), isEmpty);
      });

      test('where it is when everything else is deleted', () async {
        await (await replace(image)).commit();

        await store.discardKept([image.path], links: links({'entry': image}));
        await store.deleteInterrupted(
          {'entry'},
          paths: [image.path],
          links: links({'entry': image}),
        );

        expect(filesIn(pictures), before);
        expect(files(), isEmpty);
      });

      test('without taking one of the library for it', () async {
        for (final suffix in ['', '.cloud-undo']) {
          final other = file('cover.jpg$suffix')..writeAsBytesSync([4]);
          image.deleteSync();

          expect(await restore(image), isNull);

          expect(files(), {
            'cover.jpg$suffix': [4],
          });
          other.deleteSync();
          image.writeAsBytesSync([1]);
        }
      });
    });

    group('leaves a file that another entry shows', () {
      for (final name in ['picked.png', 'entry.jpg']) {
        test('called $name', () async {
          final original = file(name)..writeAsBytesSync([1]);
          final shown = links({'entry': original, 'other': original});

          for (final keepsExisting in [true, false]) {
            final replaced = await replace(
              original,
              keepsExisting: keepsExisting,
              links: shown,
            );
            await replaced.commit();
            final current = File(replaced.path!);
            shown.update('entry', current.path);

            expect(original.readAsBytesSync(), [1]);
            expect(current.readAsBytesSync(), [2]);
            expect(files(), hasLength(2));
            await store.discardKept([], links: shown);
            expect(files(), hasLength(2));

            final restored = await restore(
              original,
              current: current,
              links: shown,
            );
            await restored!.commit();
            shown.update('entry', restored.path);

            expect(restored.path, original.path);
            expect(files(), {
              name: [1],
            });
          }
        });
      }

      test('and returns to it even if that entry is gone by then', () async {
        final original = file('entry.jpg')..writeAsBytesSync([1]);
        final replaced = await replace(
          original,
          links: links({'entry': original, 'other': original}),
        );
        await replaced.commit();
        final current = File(replaced.path!);

        final restored = await restore(
          original,
          current: current,
          links: links({'entry': current}),
        );
        await restored!.commit();

        expect(restored.path, original.path);
        expect(files(), {
          'entry.jpg': [1],
        });
      });

      test('unless that shows a new one by now', () async {
        final original = file('picked.png')..writeAsBytesSync([1]);
        final shown = links({'entry': original, 'other': original});

        for (final id in ['entry', 'other']) {
          final replaced = await replace(original, entryId: id, links: shown);
          await replaced.commit();
          shown.update(id, replaced.path);
        }

        expect(files(), {
          'entry.jpg': [2],
          'other.jpg': [2],
          'picked.png.cloud-undo': [1],
        });
      });

      test('and does not take its name even after that', () async {
        final original = file('entry.jpg')..writeAsBytesSync([1]);
        final shown = links({'entry': original, 'other': original});

        for (final id in ['other', 'entry']) {
          final replaced = await replace(original, entryId: id, links: shown);
          await replaced.commit();
          shown.update(id, replaced.path);
        }

        expect(original.existsSync(), isFalse);
        expect(files(), hasLength(3));
        expect(files()['other.jpg'], [2]);
        expect(files()['entry.jpg.cloud-undo'], [1]);
        for (final (id, current) in [
          ('other', file('other.jpg')),
          ('entry', File(shown.paths.last)),
        ]) {
          final restored = await restore(
            original,
            entryId: id,
            current: current,
            links: shown,
          );
          await restored!.commit();
          shown.update(id, restored.path);
          expect(restored.path, original.path);
        }
        expect(files(), {
          'entry.jpg': [1],
        });
      });
    });

    test('does not replace a file that was put in its place', () async {
      final original = file('picked.png')..writeAsBytesSync([1]);
      await (await replace(original)).commit();
      original.writeAsBytesSync([3]);
      final shown = links({'entry': file('entry.jpg'), 'other': original});
      final replaced = files();

      await (await restore(original, links: shown))!.rollback();
      expect(files(), replaced);
      final restored = (await restore(original, links: shown))!;
      await restored.commit();
      shown.update('entry', restored.path);

      expect(restored.path, isNot(original.path));
      await store.discardKept([], links: shown);
      await store.deleteInterrupted({'entry'}, paths: [], links: shown);
      expect(files(), {
        'picked.png': [3],
        p.basename(restored.path!): [1],
      });
    });

    test('ends when everything that was kept is deleted', () async {
      for (final name in ['picked.png', 'entry.jpg']) {
        final original = file(name)..writeAsBytesSync([1]);
        await (await replace(original)).commit();
        file('forgotten.png.cloud-undo').writeAsBytesSync([3]);

        expect(
          await store.discardKept(
            [],
            links: links({'entry': file('entry.jpg')}),
          ),
          isTrue,
        );

        expect(files(), {
          'entry.jpg': [2],
        });
      }
    });

    test('ends with a file that an entry misses', () async {
      final former = Directory(
        p.join(root.path, 'former', 'tag_library_thumbnails'),
      )..createSync(recursive: true);
      for (final folder in [directory, former]) {
        final original = File(p.join(folder.path, 'picked.png'))
          ..writeAsBytesSync([1]);
        await (await replace(original)).commit();

        final shown = links({'entry': original});
        expect(await store.discardKept([], links: shown), isTrue);

        expect(filesIn(folder)['picked.png'], [1]);
        expect(filesIn(folder), isNot(contains('picked.png.cloud-undo')));
      }
    });

    test('ends without a file if its entry shows a newer one', () async {
      final former = File(
        p.join(root.path, 'former', 'tag_library_thumbnails', 'entry.jpg'),
      );
      former
        ..createSync(recursive: true)
        ..writeAsBytesSync([1]);
      await (await replace(former)).commit();

      await store.discardKept([
        former.path,
      ], links: links({'entry': file('entry.jpg')}));

      expect(former.parent.listSync(), isEmpty);
      expect(files(), {
        'entry.jpg': [2],
      });
    });

    test('works with write-protected files', () async {
      void protect(File file) => Process.runSync('attrib', ['+R', file.path]);
      final original = file('picked.png');
      for (final keepsExisting in [true, false]) {
        original.writeAsBytesSync([1]);
        protect(original);
        // Left behind by an earlier change.
        protect(file('picked.png.cloud-undo')..writeAsBytesSync([3]));
        await (await replace(original, keepsExisting: keepsExisting)).commit();
        if (keepsExisting) {
          await (await restore(original))!.commit();
          await (await replace(original)).commit();
        }

        expect(await store.discardKept([], links: links({})), isTrue);

        expect(files(), {
          'entry.jpg': [2],
        });
      }
    }, skip: Platform.isWindows ? false : 'Only Windows protects files');

    test(
      'leaves files that are open elsewhere for the next time',
      () async {
        final original = file('picked.png')..writeAsBytesSync([1]);
        await (await replace(original)).commit();
        for (final name in ['a', 'z']) {
          file('$name.png.cloud-undo').writeAsBytesSync([3]);
        }
        final opened = file('picked.png.cloud-undo').openSync();

        expect(await store.discardKept([], links: links({})), isFalse);
        expect(files().keys, {'entry.jpg', 'picked.png.cloud-undo'});
        opened.closeSync();
        expect(await store.discardKept([], links: links({})), isTrue);

        expect(files(), {
          'entry.jpg': [2],
        });
      },
      skip: Platform.isWindows ? false : 'Open files can be deleted elsewhere',
    );

    test('goes on after a folder that cannot be read', () async {
      final former = File(
        p.join(root.path, 'former', 'tag_library_thumbnails', 'picked.png'),
      );
      file('picked.png.cloud-undo').writeAsBytesSync([1]);
      final another = Directory(
        p.join(root.path, 'another', 'tag_library_thumbnails'),
      )..createSync(recursive: true);
      final kept = File(p.join(another.path, 'picked.png.cloud-undo'))
        ..writeAsBytesSync([1]);

      final isDone = await IOOverrides.runWithIOOverrides(
        () => store.discardKept([
          former.path,
          p.join(another.path, 'picked.png'),
        ], links: links({})),
        _UnreadableFolder(former.parent.path),
      );

      expect(isDone, isFalse);
      expect(kept.existsSync(), isFalse);
      expect(files(), isEmpty);
    });

    test('deletes only what interrupted changes left of the entries', () async {
      const left = {
        'entry.jpg.cloud-backup-1',
        'entry.jpg.cloud-import-1',
        'entry~1.jpg.cloud-import-1',
        'picked.png.cloud-backup-1',
        'entry.jpg',
        'entry~1.jpg',
        'picked.png',
      };
      const others = {
        'other.jpg.cloud-backup-1',
        'other.jpg',
        'entry.png',
        'entry~2.jpg',
        'entry.txt',
        'shared.png',
        'picked.png.cloud-undo',
      };
      for (final name in {...left, ...others}) {
        file(name).writeAsBytesSync([1]);
      }

      await store.deleteInterrupted(
        {'entry'},
        paths: [file('picked.png').path, file('shared.png').path],
        links: links({
          'entry': file('entry.png'),
          'copy': file('entry~2.jpg'),
          'other': file('shared.png'),
        }),
      );

      expect(files().keys.toSet(), others);
    });

    test('does not look for files of other entries to clear up', () async {
      final former = p.join(root.path, 'former', p.basename(directory.path));
      final shown = links({
        'entry': file('entry.jpg'),
        'other': file('other.jpg'),
        'moved': File(p.join(former, 'moved.jpg')),
      });
      const names = {'entry.jpg', 'other.jpg', 'moved.jpg'};
      for (final name in names) {
        file(name).writeAsBytesSync([1]);
      }
      final paths = [file('picked.png').path];
      final overrides = _OpenedFiles();

      await IOOverrides.runWithIOOverrides(
        () => store.deleteInterrupted({'entry'}, paths: paths, links: shown),
        overrides,
      );

      expect(overrides.paths, isEmpty);
      expect(files().keys.toSet(), names);
    });

    test('returns only a file that an interrupted undo took away', () async {
      Future<void> clearUp() => store.deleteInterrupted(
        {'entry'},
        paths: [],
        links: links({'entry': file('entry.jpg')}),
      );
      file('entry.jpg.cloud-import-1').writeAsBytesSync([3]);

      await clearUp();
      expect(files(), isEmpty);

      file('entry.jpg.cloud-backup-1').writeAsBytesSync([2]);
      await clearUp();
      expect(files(), {
        'entry.jpg': [2],
      });
    });
  });
}

base class _OpenedFiles extends IOOverrides {
  final paths = <String>[];

  @override
  File createFile(String path) {
    paths.add(path);
    return super.createFile(path);
  }
}

base class _UnreadableFolder extends IOOverrides {
  _UnreadableFolder(this.path);

  final String path;

  @override
  Directory createDirectory(String path) =>
      path == this.path ? _UnreadableDirectory() : super.createDirectory(path);
}

class _UnreadableDirectory extends Fake implements Directory {
  @override
  Future<bool> exists() async => true;

  @override
  Stream<FileSystemEntity> list({
    bool recursive = false,
    bool followLinks = true,
  }) => Stream.error(const FileSystemException('Access denied'));
}

class _PathProvider extends PathProviderPlatform {
  _PathProvider(this.path);

  final String path;

  @override
  Future<String?> getApplicationDocumentsPath() async => path;
}
