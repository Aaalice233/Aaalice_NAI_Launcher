import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:nai_launcher/core/database/datasources/gallery_data_source.dart';
import 'package:nai_launcher/core/utils/app_logger.dart';
import 'package:nai_launcher/data/cloud_sync/app_cloud_sync_adapters.dart';
import 'package:nai_launcher/data/cloud_sync/app_cloud_sync_data_source.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync_data_adapter.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync_data_adapter_registry.dart';
import 'package:nai_launcher/data/cloud_sync/gallery_album_cloud_sync_adapter.dart';
import 'package:nai_launcher/data/cloud_sync/portable_sync_record.dart';
import 'package:nai_launcher/data/models/gallery/gallery_album.dart';

GalleryAlbum _album({
  String id = 'a1',
  String? parentId,
  String? coverPath,
  List<String> pendingPaths = const [],
}) {
  return GalleryAlbum(
    id: id,
    name: id,
    parentId: parentId,
    coverPath: coverPath,
    pendingPaths: pendingPaths,
    createdAt: DateTime(2025, 1, 1),
    updatedAt: DateTime(2025, 1, 1),
  );
}

PortableSyncRecord _record({
  required String albumId,
  String? parentId,
  List<String> images = const [],
  bool deleted = false,
}) {
  return PortableSyncRecord(
    adapterId: 'gallery-albums',
    id: 'album-${crypto.sha256.convert(utf8.encode(albumId)).toString()}',
    kind: 'album',
    deleted: deleted,
    data: {
      'albumId': albumId,
      'name': albumId,
      'parentId': parentId,
      'images': images,
    },
  );
}

void main() {
  setUpAll(() async {
    await AppLogger.initialize(isTestEnvironment: true);
  });

  GalleryAlbumCloudSyncAdapter build({
    List<GalleryAlbum> albums = const [],
    Map<String, List<String>> memberPaths = const {},
    String? rootPath,
  }) {
    return GalleryAlbumCloudSyncAdapter(
      readAlbums: () async => albums,
      readMemberPaths: () async => memberPaths,
      applyAlbums: (imports, deletedAlbumIds) async {},
      getRootPath: () async => rootPath,
    );
  }

  test('production record mapping preserves pending paths', () {
    final record = GalleryAlbumRecord(
      id: 'pending',
      name: 'pending',
      pendingPaths: const ['waiting.png'],
      createdAt: DateTime(2025),
      updatedAt: DateTime(2025),
    );

    expect(galleryAlbumFromRecord(record).pendingPaths, ['waiting.png']);
  });

  test(
    'export skips paths outside gallery root and never uploads absolutes',
    () async {
      final adapter = build(
        albums: [_album()],
        memberPaths: {
          'a1': [
            'C:\\Users\\someone\\gallery\\leak.png', // 图库外（绝对路径）
            'D:/other/x.png', // 盘符形式
          ],
        },
        rootPath: r'D:\gallery',
      );

      final records = await adapter.exportRecords().toList();
      expect(records, hasLength(1));
      final images = records.single.data['images']! as List;
      // 无法相对化的成员被跳过，绝不回退上传原路径
      expect(images, isEmpty);
    },
  );

  test('export includes pending paths and relativizes cover', () async {
    final adapter = build(
      albums: [
        _album(
          coverPath: r'D:\gallery\covers\c.png',
          pendingPaths: const ['gallery/waiting.png'],
        ),
      ],
      memberPaths: const {
        'a1': [r'D:\gallery\2025\a.png'],
      },
      rootPath: r'D:\gallery',
    );

    final records = await adapter.exportRecords().toList();
    final data = records.single.data;
    expect(records.single.resource, isNull);
    expect(data['images'], ['2025/a.png', 'gallery/waiting.png']);
    expect(data['coverPath'], 'covers/c.png');
  });

  test(
    'validateRecord rejects absolute, traversal and backslash paths',
    () async {
      final adapter = build();

      final portableId =
          'album-${crypto.sha256.convert(utf8.encode('x')).toString()}';
      PortableSyncRecord recordWith(String imagePath) {
        return PortableSyncRecord(
          adapterId: adapter.id,
          id: portableId,
          kind: 'album',
          data: {
            'albumId': 'x',
            'name': 'x',
            'images': [imagePath],
          },
        );
      }

      expect(
        () => adapter.validateRecord(recordWith('/abs/path.png')),
        throwsA(isA<CloudSyncPreflightException>()),
      );
      expect(
        () => adapter.validateRecord(recordWith(r'C:\users\leak.png')),
        throwsA(isA<CloudSyncPreflightException>()),
      );
      expect(
        () => adapter.validateRecord(recordWith('a/../../escape.png')),
        throwsA(isA<CloudSyncPreflightException>()),
      );
      expect(
        () => adapter.validateRecord(recordWith(r'a\b.png')),
        throwsA(isA<CloudSyncPreflightException>()),
      );

      // 合法相对路径通过
      adapter.validateRecord(recordWith('2025/08/img.png'));
    },
  );

  test(
    'preflight validates the complete parent graph independent of order',
    () async {
      final adapter = build();

      await adapter.preflight([
        _record(albumId: 'child', parentId: 'parent'),
        _record(albumId: 'parent'),
      ]);

      await expectLater(
        adapter.preflight([_record(albumId: 'orphan', parentId: 'missing')]),
        throwsA(isA<CloudSyncPreflightException>()),
      );
      await expectLater(
        adapter.preflight([
          _record(albumId: 'a', parentId: 'b'),
          _record(albumId: 'b', parentId: 'a'),
        ]),
        throwsA(isA<CloudSyncPreflightException>()),
      );
    },
  );

  test(
    'apply sends reverse-ordered albums and deletions as one batch',
    () async {
      late List<GalleryAlbumCloudImport> appliedImports;
      late Set<String> appliedDeletes;
      var applyCount = 0;
      final adapter = GalleryAlbumCloudSyncAdapter(
        readAlbums: () async => const [],
        readMemberPaths: () async => const {},
        applyAlbums: (imports, deletedAlbumIds) async {
          applyCount++;
          appliedImports = imports;
          appliedDeletes = deletedAlbumIds;
        },
        getRootPath: () async => null,
      );

      await adapter.apply([
        _record(
          albumId: 'child',
          parentId: 'parent',
          images: const ['waiting.png'],
        ),
        _record(albumId: 'parent'),
        _record(albumId: 'deleted', deleted: true),
      ]);

      expect(applyCount, 1);
      expect(appliedImports.map((entry) => entry.album.id), [
        'child',
        'parent',
      ]);
      expect(appliedImports.first.imagePaths, ['waiting.png']);
      expect(appliedDeletes, {'deleted'});
    },
  );

  test('validateRecord rejects absolute cover path', () {
    final adapter = build();
    final portableId =
        'album-${crypto.sha256.convert(utf8.encode('x')).toString()}';
    final record = PortableSyncRecord(
      adapterId: adapter.id,
      id: portableId,
      kind: 'album',
      data: {
        'albumId': 'x',
        'name': 'x',
        'images': const <String>[],
        'coverPath': '/etc/passwd.png',
      },
    );

    expect(
      () => adapter.validateRecord(record),
      throwsA(isA<CloudSyncPreflightException>()),
    );
  });

  test(
    'preflight and apply reject non-string images, numeric coverPath, invalid metadata fields and binary resources',
    () async {
      final adapter = build();
      final portableId =
          'album-${crypto.sha256.convert(utf8.encode('bad')).toString()}';

      PortableSyncRecord malformed(
        Map<String, Object?> overrides, {
        PortableSyncResource? resource,
      }) => PortableSyncRecord(
        adapterId: adapter.id,
        id: portableId,
        kind: 'album',
        resource: resource,
        data: {
          'albumId': 'bad',
          'name': 'bad',
          'images': const <Object?>[],
          ...overrides,
        },
      );

      final invalidCases = <PortableSyncRecord>[
        malformed({'images': [17]}),
        malformed({'images': ['2025/ok.png', null]}),
        malformed({'coverPath': 123}),
        malformed({'description': 99}),
        malformed({'parentId': ''}),
        malformed({'parentId': 42}),
        malformed({'sortOrder': '1'}),
        malformed({'sortOrder': 1.5}),
        malformed({'createdAt': '2025-01-01'}),
        malformed({'createdAt': 99999999999999999}),
        malformed({'updatedAt': true}),
        malformed({'updatedAt': -99999999999999999}),
        malformed(
          const {},
          resource: PortableSyncResource(
            relativePath: 'bad.png',
            length: 4,
            openRead: () => Stream.value(const [1, 2, 3, 4]),
          ),
        ),
      ];

      for (final invalid in invalidCases) {
        await expectLater(
          adapter.preflight([invalid]),
          throwsA(isA<CloudSyncPreflightException>()),
          reason: 'preflight should reject ${invalid.data}',
        );
        await expectLater(
          adapter.apply([invalid]),
          throwsA(isA<CloudSyncPreflightException>()),
          reason: 'apply should reject ${invalid.data}',
        );
      }
    },
  );

  test(
    'preflight validates projected target graph across unchanged parents, deletions and cross-delta cycles',
    () async {
      final adapter = build(
        albums: [
          _album(id: 'parent'),
          _album(id: 'child', parentId: 'parent'),
        ],
      );

      // Child-only delta edit succeeds because unchanged parent exists in local state.
      await adapter.preflight([
        _record(albumId: 'child', parentId: 'parent', images: const ['a.png']),
      ]);

      // Deleting parent while unchanged child still references it fails preflight.
      await expectLater(
        adapter.preflight([_record(albumId: 'parent', deleted: true)]),
        throwsA(isA<CloudSyncPreflightException>()),
      );

      // Deleting both parent and child succeeds.
      await adapter.preflight([
        _record(albumId: 'parent', deleted: true),
        _record(albumId: 'child', deleted: true),
      ]);

      // Reparenting parent under unchanged child forms a cross-delta cycle -> rejected.
      await expectLater(
        adapter.preflight([_record(albumId: 'parent', parentId: 'child')]),
        throwsA(isA<CloudSyncPreflightException>()),
      );
    },
  );

  test(
    'end-to-end AppCloudSyncDataSource delta apply succeeds for sub-album edit with unchanged parent',
    () async {
      final tempRoot = await Directory.systemTemp.createTemp(
        'album-delta-sync-',
      );
      addTearDown(() => tempRoot.delete(recursive: true));

      var albums = <GalleryAlbum>[
        _album(id: 'p1'),
        _album(id: 'c1', parentId: 'p1'),
      ];
      final memberPaths = <String, List<String>>{
        'p1': const [],
        'c1': const [],
      };
      final galleryRoot = p.join(tempRoot.path, 'gallery');

      final adapter = GalleryAlbumCloudSyncAdapter(
        readAlbums: () async => albums,
        readMemberPaths: () async => memberPaths,
        applyAlbums: (imports, deletedAlbumIds) async {
          final byId = {for (final album in albums) album.id: album};
          for (final deleted in deletedAlbumIds) {
            byId.remove(deleted);
            memberPaths.remove(deleted);
          }
          for (final entry in imports) {
            byId[entry.album.id] = entry.album;
            memberPaths[entry.album.id] = [
              for (final rel in entry.imagePaths)
                p.joinAll([galleryRoot, ...rel.split('/')]),
            ];
          }
          albums = byId.values.toList();
        },
        getRootPath: () async => galleryRoot,
      );

      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: Directory(p.join(tempRoot.path, 'sync')),
      );

      // Initial snapshot has both p1 and c1.
      final localBefore = await source.captureLocal();

      // Remote edits ONLY child album c1 (p1 is byte-for-byte identical).
      albums = [
        _album(id: 'p1'),
        _album(id: 'c1', parentId: 'p1').copyWith(name: 'c1-renamed'),
      ];
      final remoteTarget = await source.captureLocal();

      // Restore device A back to pre-edit state before staging/applying delta.
      albums = [
        _album(id: 'p1'),
        _album(id: 'c1', parentId: 'p1'),
      ];

      await source.stage(
        'sub-album-delta',
        remoteTarget,
        recoveryPoint: localBefore,
      );
      await source.apply('sub-album-delta');

      expect(albums.firstWhere((a) => a.id == 'c1').name, 'c1-renamed');
      expect(albums.firstWhere((a) => a.id == 'c1').parentId, 'p1');
    },
  );

  test(
    'preflight ancestry check scales linearly O(A) on deep 5000-album chain without stack overflow',
    () async {
      final adapter = build();
      const depth = 5000;
      final chain = <PortableSyncRecord>[
        for (var i = 0; i < depth; i++)
          _record(
            albumId: 'album-$i',
            parentId: i == 0 ? null : 'album-${i - 1}',
          ),
      ];
      final watch = Stopwatch()..start();
      await adapter.preflight(chain);
      watch.stop();
      expect(watch.elapsedMilliseconds, lessThan(2000));
    },
  );

  test(
    'album export uploads zero local image bytes and rejects credential-like fields',
    () async {
      final tempRoot = await Directory.systemTemp.createTemp(
        'album-zero-image-bytes-',
      );
      addTearDown(() => tempRoot.delete(recursive: true));

      final galleryRoot = Directory(p.join(tempRoot.path, 'gallery'));
      final imageFile = File(p.join(galleryRoot.path, '2026', 'secret-img.png'));
      await imageFile.parent.create(recursive: true);
      const imageSentinel = 'UNIQUE-LOCAL-GALLERY-IMAGE-BYTES-DO-NOT-UPLOAD';
      await imageFile.writeAsString(imageSentinel, flush: true);

      final adapter = build(
        albums: [
          _album(id: 'a1', coverPath: imageFile.path),
        ],
        memberPaths: {
          'a1': [imageFile.path],
        },
        rootPath: galleryRoot.path,
      );

      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: Directory(p.join(tempRoot.path, 'sync')),
      );
      final snapshot = await source.captureLocal();

      // Zero binary resources created, zero image sentinel bytes in any payload.
      expect(
        snapshot.records.values.where((r) => r.kind == 'resource'),
        isEmpty,
      );
      for (final record in snapshot.records.values) {
        expect(record.binary, isFalse);
        final bytes = await record.readBytes();
        if (bytes != null) {
          expect(utf8.decode(bytes), isNot(contains(imageSentinel)));
          expect(utf8.decode(bytes), isNot(contains(galleryRoot.path)));
        }
      }

      // Credential-like fields are rejected by preflight.
      final secretRecord = PortableSyncRecord(
        adapterId: adapter.id,
        id: 'album-${crypto.sha256.convert(utf8.encode('cred')).toString()}',
        kind: 'album',
        data: const {
          'albumId': 'cred',
          'name': 'cred',
          'images': <String>[],
          'accessToken': 'should-never-sync',
        },
      );
      await expectLater(
        adapter.preflight([secretRecord]),
        throwsA(isA<CloudSyncPreflightException>()),
      );
    },
  );
}
