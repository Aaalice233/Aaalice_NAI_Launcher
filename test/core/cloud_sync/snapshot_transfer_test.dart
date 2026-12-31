import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/item_batches.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_transfer.dart';

import 'coordinator_test_backend.dart';
import 'coordinator_test_source.dart';
import 'packed_snapshot_contract.dart';

void main() {
  test(
    'unique objects download concurrently and rebuild manifest order',
    () async {
      final backend = _ConcurrentReadBackend();
      final payloads = <Uint8List>[
        Uint8List.fromList([1]),
        Uint8List.fromList([2, 2]),
        Uint8List.fromList([3, 3, 3]),
      ];
      final refs = <SnapshotRecordRef>[];
      for (var index = 0; index < payloads.length; index++) {
        final objectId = sha256.convert(payloads[index]).toString();
        backend.objects[objectId] = CloudObjectRead(
          bytes: payloads[index],
          revision: 'r$index',
        );
        refs.add(
          SnapshotRecordRef(
            recordId: 'record-$index',
            kind: 'resource',
            binary: true,
            deleted: false,
            objectId: objectId,
            size: payloads[index].length,
          ),
        );
      }
      final progressBytes = <int>[];
      final source = _CountingSource();
      final transfer = CloudSnapshotTransfer(
        backend: backend,
        dataSource: source,
      );

      final snapshot = await transfer.downloadManifest(
        SnapshotManifest(
          snapshotId: 'snapshot',
          createdAt: DateTime.utc(2025),
          records: refs,
        ),
        OperationToken(),
        (progress) => progressBytes.add(progress.bytesCompleted),
      );

      expect(backend.maxActiveReads, greaterThan(1));
      expect(backend.readCalls, payloads.length);
      expect(source.materializations, payloads.length);
      expect(
        await Future.wait(
          snapshot.records.values.map((record) => record.readBytes()),
        ),
        payloads,
      );
      expect(progressBytes, orderedEquals([...progressBytes]..sort()));
      expect(
        progressBytes.last,
        payloads.fold<int>(0, (sum, item) => sum + item.length),
      );
    },
  );

  test('verified local objects bypass remote downloads', () async {
    final bytes = Uint8List.fromList([4, 5, 6]);
    final objectId = sha256.convert(bytes).toString();
    final backend = _ConcurrentReadBackend();
    final source = _ResolvingSource({objectId: bytes});

    final snapshot =
        await CloudSnapshotTransfer(
          backend: backend,
          dataSource: source,
        ).downloadManifest(
          SnapshotManifest(
            snapshotId: 'snapshot',
            createdAt: DateTime.utc(2025),
            records: [
              SnapshotRecordRef(
                recordId: 'local',
                kind: 'resource',
                binary: true,
                deleted: false,
                objectId: objectId,
                size: bytes.length,
              ),
            ],
          ),
          OperationToken(),
          null,
        );

    expect(backend.readCalls, 0);
    expect(await snapshot.records['local']!.readBytes(), bytes);
  });

  for (final (local, reads) in const [(1, 1), (2, 0)]) {
    test('a pack with $local of 2 members here takes $reads reads', () async {
      final members = [
        Uint8List.fromList([1, 1]),
        Uint8List.fromList([2, 2, 2]),
      ];
      final ids = [for (final bytes in members) '${sha256.convert(bytes)}'];
      final pack = Uint8List.fromList([...members.first, ...members.last]);
      final packId = '${sha256.convert(pack)}';
      final backend = _ConcurrentReadBackend();
      backend.objects[packId] = CloudObjectRead(bytes: pack, revision: 'r1');
      final source = _ResolvingSource({
        for (var index = 0; index < local; index++) ids[index]: members[index],
      });

      final snapshot =
          await CloudSnapshotTransfer(
            backend: backend,
            dataSource: source,
          ).downloadManifest(
            SnapshotManifest(
              snapshotId: 'snapshot',
              createdAt: DateTime.utc(2025),
              records: [
                for (var index = 0; index < ids.length; index++)
                  SnapshotRecordRef(
                    recordId: 'image-$index',
                    kind: 'resource',
                    binary: true,
                    deleted: false,
                    objectId: ids[index],
                    size: members[index].length,
                  ),
              ],
              packs: {packId: ids},
            ),
            OperationToken(),
            null,
          );

      expect(backend.readCalls, reads);
      for (var index = 0; index < ids.length; index++) {
        final record = snapshot.records['image-$index']!;
        expect(await record.readBytes(), members[index]);
      }
    });
  }

  group('a pack', () {
    late _ConcurrentReadBackend backend;
    late _PackSource source;
    late OperationToken token;

    setUp(() {
      backend = _ConcurrentReadBackend();
      source = _PackSource();
      token = OperationToken();
    });

    Future<CloudSyncSnapshotData> download(int count) {
      final members = [
        for (var index = 0; index < count; index++)
          Uint8List(4)..buffer.asByteData().setUint32(0, index),
      ];
      final ids = [for (final bytes in members) '${sha256.convert(bytes)}'];
      final pack = Uint8List.fromList(members.flattenedToList);
      final packId = '${sha256.convert(pack)}';
      backend.objects[packId] = CloudObjectRead(bytes: pack, revision: 'r1');
      return CloudSnapshotTransfer(
        backend: backend,
        dataSource: source,
      ).downloadManifest(
        SnapshotManifest(
          snapshotId: 'snapshot',
          createdAt: DateTime.utc(2025),
          records: [
            for (final (index, id) in ids.indexed)
              SnapshotRecordRef(
                recordId: 'record-${'$index'.padLeft(5, '0')}',
                kind: 'metadata',
                binary: false,
                deleted: false,
                objectId: id,
                size: 4,
              ),
          ],
          packs: {packId: ids},
        ),
        token,
        null,
      );
    }

    test('is not looked up any further once cancelled', () async {
      source.onLookUp = token.cancel;

      await expectLater(
        download(maxBatchItems * 2),
        throwsA(isA<OperationCancelledException>()),
      );

      expect(source.lookUps, maxBatchItems);
      expect(backend.readCalls, 0);
    });

    test('is not stored any further once cancelled', () async {
      source.onStore = token.cancel;

      await expectLater(
        download(maxBatchItems * 2),
        throwsA(isA<OperationCancelledException>()),
      );

      expect(source.stored, maxBatchItems);
    });

    test('is not downloaded while the operation is paused', () async {
      source.onLookUp = token.pause;

      final snapshot = download(2);
      await pumpEventQueue();
      expect(source.lookUps, 2);
      expect(backend.readCalls, 0);

      token.resume();
      expect((await snapshot).records, hasLength(2));
      expect(backend.readCalls, 1);
    });
  });

  test('a pull that breaks off remembers what it verified', () async {
    final backend = _ConcurrentReadBackend();
    final records = [
      for (var index = 0; index < 6; index++)
        largeResource('image-$index', index),
    ];
    for (final record in records.take(5)) {
      backend.objects[record.payload!.sha256] = CloudObjectRead(
        bytes: record.bytes!,
        revision: 'r1',
      );
    }
    final source = MemorySyncSource(CloudSyncSnapshotData(const []));

    await expectLater(
      CloudSnapshotTransfer(
        backend: backend,
        dataSource: source,
      ).downloadManifest(
        SnapshotManifest(
          snapshotId: 'snapshot',
          createdAt: DateTime.utc(2025),
          records: records.map(recordRef).toList(),
        ),
        OperationToken(),
        null,
      ),
      throwsA(isA<CloudFormatException>()),
    );

    expect(source.verifiedObjects, isNotEmpty);
    expect(
      source.verifiedObjects.keys.toSet().difference(
        backend.objects.keys.toSet(),
      ),
      isEmpty,
    );
  });

  test('one failed object prevents publishing a partial snapshot', () async {
    final backend = _ConcurrentReadBackend();
    final good = Uint8List.fromList([1]);
    final goodId = sha256.convert(good).toString();
    final missingId = sha256.convert([2]).toString();
    backend.objects[goodId] = CloudObjectRead(bytes: good, revision: 'r1');
    final source = _NoopSource();
    final transfer = CloudSnapshotTransfer(
      backend: backend,
      dataSource: source,
    );

    await expectLater(
      transfer.downloadManifest(
        SnapshotManifest(
          snapshotId: 'snapshot',
          createdAt: DateTime.utc(2025),
          records: [
            SnapshotRecordRef(
              recordId: 'a',
              kind: 'resource',
              binary: true,
              deleted: false,
              objectId: goodId,
              size: good.length,
            ),
            SnapshotRecordRef(
              recordId: 'b',
              kind: 'resource',
              binary: true,
              deleted: false,
              objectId: missingId,
              size: 1,
            ),
          ],
        ),
        OperationToken(),
        null,
      ),
      throwsA(isA<CloudFormatException>()),
    );
    expect(source.stageCalls, 0);
  });
}

class _ConcurrentReadBackend extends CoordinatorTestBackend {
  var activeReads = 0;
  var maxActiveReads = 0;
  var readCalls = 0;

  @override
  Future<CloudObjectRead?> readObject(String objectId) async {
    readCalls++;
    activeReads++;
    if (activeReads > maxActiveReads) maxActiveReads = activeReads;
    try {
      await Future<void>.delayed(const Duration(milliseconds: 5));
      return await super.readObject(objectId);
    } finally {
      activeReads--;
    }
  }
}

class _CountingSource extends _NoopSource
    implements CloudSyncPayloadMaterializer {
  var materializations = 0;

  @override
  Future<CloudSyncPayload> materializeRemotePayload(
    List<int> bytes, {
    required int expectedLength,
    required String expectedSha256,
  }) async {
    materializations++;
    final actual = Uint8List.fromList(bytes);
    expect(actual, hasLength(expectedLength));
    expect(sha256.convert(actual).toString(), expectedSha256);
    return CloudSyncPayload(
      length: actual.length,
      sha256: expectedSha256,
      openRead: () => Stream.value(actual),
    );
  }
}

class _ResolvingSource extends _NoopSource
    implements CloudSyncLocalPayloadResolver {
  _ResolvingSource(this.objects);

  final Map<String, Uint8List> objects;

  @override
  Future<CloudSyncPayload?> resolveLocalPayload({
    required int expectedLength,
    required String expectedSha256,
  }) async => switch (objects[expectedSha256]) {
    final bytes? when bytes.length == expectedLength => CloudSyncPayload(
      length: bytes.length,
      sha256: expectedSha256,
      openRead: () => Stream.value(bytes),
    ),
    _ => null,
  };
}

/// Has nothing yet and counts what it is asked for and given.
class _PackSource extends _CountingSource
    implements CloudSyncLocalPayloadResolver {
  void Function()? onLookUp;
  void Function()? onStore;
  var lookUps = 0;

  int get stored => materializations;

  @override
  Future<CloudSyncPayload?> resolveLocalPayload({
    required int expectedLength,
    required String expectedSha256,
  }) async {
    lookUps++;
    onLookUp?.call();
    return null;
  }

  @override
  Future<CloudSyncPayload> materializeRemotePayload(
    List<int> bytes, {
    required int expectedLength,
    required String expectedSha256,
  }) {
    onStore?.call();
    return super.materializeRemotePayload(
      bytes,
      expectedLength: expectedLength,
      expectedSha256: expectedSha256,
    );
  }
}

class _NoopSource implements CloudSyncDataSource {
  var stageCalls = 0;

  @override
  Future<void> stage(
    String operationId,
    CloudSyncSnapshotData snapshot, {
    CloudSyncSnapshotData? recoveryPoint,
    CloudSyncSnapshotData? base,
  }) async {
    stageCalls++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
