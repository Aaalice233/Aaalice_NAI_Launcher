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
