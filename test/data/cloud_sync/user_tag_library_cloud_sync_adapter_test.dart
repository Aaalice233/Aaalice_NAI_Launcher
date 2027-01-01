import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/compressed_preview_cache.dart';
import 'package:nai_launcher/data/cloud_sync/verified_blob_store.dart';
import 'package:nai_launcher/data/services/tag_library_io_service.dart';
import 'package:nai_launcher/data/services/tag_library_portable_thumbnail_store.dart';

import '../../helpers/damaged_jpeg.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('user-tag-library-');
  });
  tearDown(() => root.delete(recursive: true));

  UserTagLibraryCloudSyncAdapter open(
    LocalStorageService storage,
    TagLibraryIOService io, {
    bool includeThumbnails = true,
  }) => UserTagLibraryCloudSyncAdapter(
    storage,
    io,
    previewCache: CompressedPreviewCache(root, VerifiedBlobStore(root)),
    includeThumbnails: includeThumbnails,
  );

  test(
    'thumbnail option can export tag metadata without image resources',
    () async {
      final storage = _FailingStorage(
        entries: jsonEncode([
          {'id': 'tag-1', 'name': 'Portrait', 'thumbnail': 'portrait.png'},
        ]),
        categories: '[]',
      );
      final io = _TrackingIo(_TrackingMutation());
      final records = await open(
        storage,
        io,
        includeThumbnails: false,
      ).exportRecords().toList();

      expect(records, hasLength(1));
      expect(records.single.resource, isNull);
      expect(records.single.data, {
        'entry': {'id': 'tag-1', 'name': 'Portrait'},
      });
      expect(io.thumbnailReads, 0);
    },
  );

  test(
    'exports only a bounded compressed preview instead of the original',
    () async {
      final source = img.Image(width: 1200, height: 800, numChannels: 4);
      img.fill(source, color: img.ColorRgba8(220, 80, 40, 120));
      final original = File('${root.path}/source.png');
      await original.writeAsBytes(img.encodePng(source));
      final storage = _FailingStorage(
        entries: jsonEncode([
          {'id': 'tag-1', 'name': 'Portrait', 'thumbnail': original.path},
        ]),
        categories: '[]',
      );

      final records = await open(
        storage,
        TagLibraryIOService(),
      ).exportRecords().toList();

      final resource = records.single.resource!;
      final bytes = await resource.openRead().expand((chunk) => chunk).toList();
      final decoded = img.decodeJpg(Uint8List.fromList(bytes))!;
      expect(resource.relativePath, endsWith('/thumbnail.jpg'));
      expect(resource.length, lessThanOrEqualTo(256 * 1024));
      expect(decoded.width, 512);
      expect(decoded.height, 341);
      expect(records.single.data['entry'], isNot(contains('thumbnail')));
    },
  );

  test('pictures nobody can decode leave the others in the export', () async {
    final photo = img.Image(width: 40, height: 30);
    final png = img.encodePng(photo);
    final pictures = {
      'intact': png,
      'empty': Uint8List(0),
      'text': utf8.encode('no picture at all'),
      'cut': png.sublist(0, png.length ~/ 2),
      'scrambled': damagedJpeg(
        File('test/fixtures/tag_previews/exported.jpg').readAsBytesSync(),
      ),
      'gif': img.encodeGif(photo).sublist(0, 40),
    };
    for (final MapEntry(key: id, value: bytes) in pictures.entries) {
      await File('${root.path}/$id.png').writeAsBytes(bytes);
    }

    final records = await open(
      _FailingStorage(
        entries: jsonEncode([
          for (final id in [...pictures.keys, 'gone'])
            {'id': id, 'name': id, 'thumbnail': '${root.path}/$id.png'},
        ]),
        categories: '[]',
      ),
      TagLibraryIOService(),
    ).exportRecords().toList();

    expect(
      [for (final record in records) (record.data['entry']! as Map)['name']],
      [...pictures.keys, 'gone'],
    );
    expect(
      {
        for (final record in records)
          if (record.resource != null) record.id,
      },
      {'entry:intact'},
    );
    expect(
      {
        for (final record in records)
          if (record.resourceIsDamaged) record.id,
      },
      {for (final id in pictures.keys.skip(1)) 'entry:$id'},
    );
    for (final MapEntry(key: id, value: bytes) in pictures.entries) {
      expect(await File('${root.path}/$id.png').readAsBytes(), bytes);
    }
  });

  test('a damaged preview in the backup is not the same as any here', () async {
    final exported = File(
      'test/fixtures/tag_previews/exported.jpg',
    ).readAsBytesSync();
    final adapter = open(
      _FailingStorage(entries: '[]', categories: '[]'),
      TagLibraryIOService(),
    );
    PortableSyncResource preview(Uint8List bytes) => PortableSyncResource(
      relativePath: 'tag-library/tag-1/thumbnail.jpg',
      length: bytes.length,
      openRead: () => Stream.value(bytes),
    );

    final same = await adapter.findSameContent({
      for (final (id, backup) in [
        ('entry:same', exported),
        ('entry:damaged', damagedJpeg(exported)),
      ])
        id: (exported: preview(exported), backup: preview(backup)),
    });

    expect(same, {'entry:same'});
  });

  test(
    'restoring a compressed thumbnail replaces the device-local preview',
    () async {
      final storage = _FailingStorage(
        entries: jsonEncode([
          {'id': 'tag-1', 'name': 'Old', 'thumbnail': 'local.png'},
        ]),
        categories: '[]',
      )..failNextCategoryWrite = false;
      final io = _TrackingIo(_TrackingMutation());
      final adapter = open(storage, io);

      await adapter.apply([
        PortableSyncRecord(
          adapterId: adapter.id,
          id: 'entry:tag-1',
          kind: 'entry',
          data: {
            'entry': {'id': 'tag-1', 'name': 'Updated'},
            'thumbnailExtension': '.png',
          },
          resource: PortableSyncResource(
            relativePath: 'tag-library/tag-1/thumbnail.png',
            length: 3,
            openRead: () => Stream.value([1, 2, 3]),
          ),
        ),
      ]);

      expect(jsonDecode(storage.entries), [
        {'id': 'tag-1', 'name': 'Updated', 'thumbnail': 'portable.jpg'},
      ]);
      expect(io.stageCalls, 1);
    },
  );

  test('notes only previews that a write changes', () async {
    PortableSyncRecord entry(String id, {bool preview = false}) =>
        PortableSyncRecord(
          adapterId: UserTagLibraryCloudSyncAdapter.adapterId,
          id: 'entry:$id',
          kind: 'entry',
          data: {
            'entry': {'id': id, 'name': id},
            if (preview) 'thumbnailExtension': '.jpg',
          },
          resource: preview
              ? PortableSyncResource(
                  relativePath: 'tag-library/$id/thumbnail.jpg',
                  length: 1,
                  openRead: () => Stream.value(const [1]),
                )
              : null,
        );
    PortableSyncRecord deleted(String id) => PortableSyncRecord(
      adapterId: UserTagLibraryCloudSyncAdapter.adapterId,
      id: 'entry:$id',
      kind: 'entry',
      deleted: true,
    );
    final storage = _FailingStorage(
      entries: jsonEncode([
        for (final id in ['shown', 'renamed', 'deleted'])
          {'id': id, 'name': id, 'thumbnail': '$id.png'},
        for (final id in ['bare', 'gone']) {'id': id, 'name': id},
      ]),
      categories: '[]',
    );
    final incoming = [
      entry('shown', preview: true),
      entry('bare', preview: true),
      entry('new', preview: true),
      entry('renamed'),
      deleted('deleted'),
      deleted('gone'),
      deleted('unknown'),
    ];
    Future<List<String>> noted({required bool includeThumbnails}) async {
      final notes = await open(
        storage,
        _TrackingIo(_TrackingMutation()),
        includeThumbnails: includeThumbnails,
      ).takeUndoNotes(incoming);
      return [for (final id in notes.keys) id.split(':').last];
    }

    expect(await noted(includeThumbnails: true), [
      'shown',
      'bare',
      'new',
      'deleted',
    ]);
    expect(await noted(includeThumbnails: false), ['bare', 'new', 'deleted']);
  });

  test('cleans up after all previews that its notes describe', () async {
    final storage = _FailingStorage(
      entries: jsonEncode([
        {
          'id': 'shown',
          'name': 'shown',
          'thumbnail': 'tag_library_thumbnails/shown.jpg',
        },
      ]),
      categories: '[]',
    )..failNextCategoryWrite = false;
    final io = _TrackingIo(_TrackingMutation());
    final adapter = open(storage, io, includeThumbnails: true);
    const notes = {
      'entry:replaced': {'path': 'replaced.png', 'hadFile': true},
      'entry:bare': {'path': null, 'hadFile': false},
      'entry:unreadable': {'path': 5},
    };

    await adapter.undo(const [], notes);
    await adapter.discardKept(notes);

    expect(io.cleanups, [
      for (var i = 0; i < 2; i++)
        {
          'paths': ['replaced.png'],
          'shown': ['tag_library_thumbnails/shown.jpg'],
        },
    ]);
  });

  test('metadata failure rolls back a tombstoned thumbnail', () async {
    final storage = _FailingStorage(
      entries: jsonEncode([
        {'id': 'old', 'name': 'Old', 'thumbnail': 'old.png'},
      ]),
      categories: '[]',
    );
    final mutation = _TrackingMutation();
    final io = _TrackingIo(mutation);
    final adapter = open(storage, io);
    final tombstone = PortableSyncRecord(
      adapterId: adapter.id,
      id: 'entry:old',
      kind: 'entry',
      deleted: true,
    );

    await expectLater(adapter.apply([tombstone]), throwsStateError);

    expect(jsonDecode(storage.entries), hasLength(1));
    expect(mutation.rolledBack, isTrue);
    expect(mutation.committed, isFalse);
    expect(io.existingPath, 'old.png');
  });
}

class _FailingStorage extends LocalStorageService {
  _FailingStorage({required this.entries, required this.categories});

  String entries;
  String categories;
  bool failNextCategoryWrite = true;

  @override
  String? getTagLibraryEntriesJson() => entries;

  @override
  String? getTagLibraryCategoriesJson() => categories;

  @override
  Future<void> setTagLibraryEntriesJson(String json) async {
    entries = json;
  }

  @override
  Future<void> setTagLibraryCategoriesJson(String json) async {
    if (failNextCategoryWrite) {
      failNextCategoryWrite = false;
      throw StateError('injected JSON failure');
    }
    categories = json;
  }
}

class _TrackingIo extends TagLibraryIOService {
  _TrackingIo(this.mutation);

  final PortableThumbnailMutation mutation;
  String? existingPath;
  var stageCalls = 0;
  var thumbnailReads = 0;
  final cleanups = <Map<String, List<String>>>[];

  @override
  Future<void> deleteInterruptedThumbnails(
    Set<String> entryIds, {
    required Iterable<String> paths,
    required TagLibraryThumbnailLinks links,
  }) async => _addCleanup(paths, links);

  @override
  Future<bool> discardKeptThumbnails(
    Iterable<String> paths, {
    required TagLibraryThumbnailLinks links,
  }) async {
    _addCleanup(paths, links);
    return true;
  }

  void _addCleanup(Iterable<String> paths, TagLibraryThumbnailLinks links) =>
      cleanups.add({
        'paths': [...paths],
        'shown': [...links.paths],
      });

  @override
  Future<int?> thumbnailLength(String? filePath) async {
    thumbnailReads++;
    return 3;
  }

  @override
  Future<PortableThumbnailMutation> stagePortableThumbnail(
    String entryId, {
    required String? extension,
    required Stream<List<int>>? bytes,
    String? existingPath,
    bool keepsExisting = false,
    TagLibraryThumbnailLinks? links,
  }) async {
    stageCalls++;
    this.existingPath = existingPath;
    return mutation;
  }
}

class _TrackingMutation extends PortableThumbnailMutation {
  _TrackingMutation() : super('portable.jpg', null, {});

  bool committed = false;
  bool rolledBack = false;

  @override
  Future<void> commit() async {
    committed = true;
  }

  @override
  Future<void> rollback() async {
    rolledBack = true;
  }
}
