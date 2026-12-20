import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/merge.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/record_merge.dart';

CloudSyncRecord _meta(String id, int value, {bool binary = false}) =>
    CloudSyncRecord(
      id: id,
      kind: 'metadata',
      binary: binary,
      deleted: false,
      bytes: Uint8List.fromList([value]),
    );

CloudSyncRecord _resource(String id, int value) => CloudSyncRecord(
  id: id,
  kind: 'resource',
  binary: true,
  deleted: false,
  bytes: Uint8List.fromList([value]),
);

void main() {
  test(
    'metadata records containing .c or .c<n> are never hijacked by another metadata record choice',
    () async {
      final base = CloudSyncSnapshotData([
        _meta('album', 1),
        _meta('album.config', 10),
        _meta('album.c0', 20),
      ]);
      final local = CloudSyncSnapshotData([
        _meta('album', 2),
        _meta('album.config', 11),
        _meta('album.c0', 21),
      ]);
      final remote = CloudSyncSnapshotData([
        _meta('album', 3),
        _meta('album.config', 12),
        _meta('album.c0', 22),
      ]);

      final resolvedIds = <String>[];
      final result = await const CloudRecordMerger().merge(
        base: base,
        local: local,
        remote: remote,
        resolve: (conflict) {
          resolvedIds.add(conflict.id);
          return conflict.id == 'album'
              ? ConflictChoice.local
              : ConflictChoice.remote;
        },
      );

      expect(resolvedIds, ['album', 'album.c0', 'album.config']);
      expect(await result.snapshot.records['album']!.readBytes(), [2]);
      expect(await result.snapshot.records['album.config']!.readBytes(), [12]);
      expect(await result.snapshot.records['album.c0']!.readBytes(), [22]);
    },
  );

  test(
    'only canonical resource chunks (<owner>.c<canonicalIndex>) inherit owning metadata choice',
    () async {
      final base = CloudSyncSnapshotData([
        _meta('r-owner', 1, binary: true),
        _resource('r-owner.c0', 10),
        _resource('r-owner.c01', 20),
        _resource('r-owner.config', 30),
      ]);
      final local = CloudSyncSnapshotData([
        _meta('r-owner', 2, binary: true),
        _resource('r-owner.c0', 11),
        _resource('r-owner.c01', 21),
        _resource('r-owner.config', 31),
      ]);
      final remote = CloudSyncSnapshotData([
        _meta('r-owner', 3, binary: true),
        _resource('r-owner.c0', 12),
        _resource('r-owner.c01', 22),
        _resource('r-owner.config', 32),
      ]);

      final resolvedIds = <String>[];
      final result = await const CloudRecordMerger().merge(
        base: base,
        local: local,
        remote: remote,
        resolve: (conflict) {
          resolvedIds.add(conflict.id);
          return conflict.id == 'r-owner'
              ? ConflictChoice.local
              : ConflictChoice.remote;
        },
      );

      // Canonical chunk r-owner.c0 inherits r-owner's local choice; non-canonical
      // ids r-owner.c01 and r-owner.config are resolved independently.
      expect(resolvedIds, ['r-owner', 'r-owner.c01', 'r-owner.config']);
      expect(await result.snapshot.records['r-owner']!.readBytes(), [2]);
      expect(await result.snapshot.records['r-owner.c0']!.readBytes(), [11]);
      expect(await result.snapshot.records['r-owner.c01']!.readBytes(), [22]);
      expect(await result.snapshot.records['r-owner.config']!.readBytes(), [32]);
    },
  );

  test(
    'mixing metadata and resource kinds under the same record id throws CloudFormatException',
    () async {
      final base = CloudSyncSnapshotData([_meta('r-conflict', 1)]);
      final local = CloudSyncSnapshotData([_meta('r-conflict', 2)]);
      final remote = CloudSyncSnapshotData([_resource('r-conflict', 3)]);

      await expectLater(
        const CloudRecordMerger().merge(
          base: base,
          local: local,
          remote: remote,
          resolve: (_) => ConflictChoice.remote,
        ),
        throwsA(isA<CloudFormatException>()),
      );
    },
  );

  test(
    'deletion-by-absence conflict chosen in favor of absent side emits non-binary metadata tombstone',
    () async {
      final base = CloudSyncSnapshotData([_meta('r-doc', 1, binary: true)]);
      const local = CloudSyncSnapshotData.empty();
      final remote = CloudSyncSnapshotData([_meta('r-doc', 2, binary: true)]);

      final result = await const CloudRecordMerger().merge(
        base: base,
        local: local,
        remote: remote,
        resolve: (_) => ConflictChoice.local,
      );

      final record = result.snapshot.records['r-doc']!;
      expect(record.deleted, isTrue);
      expect(record.kind, 'metadata');
      expect(record.binary, isFalse);
    },
  );
}
