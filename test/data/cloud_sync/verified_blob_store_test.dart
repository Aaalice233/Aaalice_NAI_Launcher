import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/telemetry.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync_operation_storage.dart';
import 'package:nai_launcher/data/cloud_sync/verified_blob_store.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('verified-blob-store-');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('identical input reuses one immutable content-addressed blob', () async {
    final store = VerifiedBlobStore(root);
    const bytes = [1, 2, 3, 4];
    final digest = sha256.convert(bytes).toString();

    for (var index = 0; index < 2; index++) {
      final handle = await store.putBytes(bytes, expectedSha256: digest);
      expect(handle.sha256, digest);
      expect(handle, isA<VerifiedCloudSyncPayload>());
    }

    expect(Directory('${root.path}/blobs').listSync(), hasLength(1));
  });

  test('content stored at the same time is complete after a restart', () async {
    final contents = [
      for (var index = 0; index < 600; index++) utf8.encode('${index % 500}'),
    ];
    final stored = await Future.wait(
      contents.map(VerifiedBlobStore(root).putBytes),
    );

    expect(Directory('${root.path}/blobs').listSync(), hasLength(500));
    expect(Directory('${root.path}/blob-temporary').listSync(), isEmpty);
    final opened = await VerifiedBlobStore(root).openAll([
      for (final handle in stored)
        (length: handle.length, sha256: handle.sha256),
    ]);
    expect(
      await Future.wait([
        for (final handle in stored) opened[handle.sha256]!.readBytes(),
      ]),
      contents,
    );
  });

  test('content that arrived damaged is not stored', () async {
    final store = VerifiedBlobStore(root);
    final expected = sha256.convert(const [1, 2, 3]).toString();

    await expectLater(
      store.putBytes(const [1, 2, 4], expectedSha256: expected),
      throwsA(isA<CloudFormatException>()),
    );

    expect(Directory('${root.path}/blobs').existsSync(), isFalse);
  });

  test('content can be stored again once an error is gone', () async {
    final store = VerifiedBlobStore(root);
    final obstacle = File('${root.path}/blob-temporary')
      ..writeAsStringSync('not a directory');
    await expectLater(
      Future.wait([
        store.putBytes(const [1]),
        store.putBytes(const [2]),
      ]),
      throwsA(isA<FileSystemException>()),
    );
    obstacle.deleteSync();

    final handle = await store.putBytes(const [1]);

    expect(await handle.readBytes(), const [1]);
  });

  test(
    'a missing or truncated blob is told apart from an intact one',
    () async {
      final store = VerifiedBlobStore(root);
      final intact = await store.putBytes(const [1, 1]);
      final missing = await store.putBytes(const [2, 2]);
      final truncated = await store.putBytes(const [3, 3]);
      File('${root.path}/blobs/${missing.sha256}').deleteSync();
      File(
        '${root.path}/blobs/${truncated.sha256}',
      ).writeAsBytesSync(const [3]);
      BlobIdentity identity(CloudSyncPayload payload) =>
          (length: payload.length, sha256: payload.sha256);

      expect(await store.tryOpen(identity(intact)), isNotNull);
      expect(await store.tryOpen(identity(missing)), isNull);
      expect(await store.tryOpen(identity(truncated)), isNull);
      for (final fails in [
        () => store.open(identity(missing)),
        () => store.open(identity(truncated)),
        () => store.openAll([identity(intact), identity(missing)]),
        () => store.openAll([identity(truncated), identity(intact)]),
        () => store.assertVerifiedHandles([intact, truncated]),
        missing.readBytes,
        truncated.readBytes,
        () => truncated.readStream().toList(),
      ]) {
        await expectLater(fails(), throwsA(isA<CloudFormatException>()));
      }
    },
  );

  test('handles of another store are not taken for verified', () async {
    final store = VerifiedBlobStore(root);
    final other = VerifiedBlobStore(Directory('${root.path}/other'));
    await store.putBytes(const [1]);

    await expectLater(
      store.assertVerifiedHandles([
        await other.putBytes(const [1]),
      ]),
      throwsA(isA<CloudFormatException>()),
    );
  });

  test('verified handle hashes new bytes once across repeated reads', () async {
    final store = VerifiedBlobStore(root);
    CloudSyncTelemetrySnapshot? metrics;

    await CloudSyncTelemetry.trace('verified-blob-single-hash', () async {
      final handle = await store.putBytes(const [1, 2, 3, 4]);
      expect(await handle.readBytes(), const [1, 2, 3, 4]);
      expect(await handle.readBytes(), const [1, 2, 3, 4]);
    }, onComplete: (value) => metrics = value);

    expect(metrics!.hashPasses, 1);
  });

  test('content that many records share is read and hashed once', () async {
    final content = Uint8List(1000);
    Future<CloudSyncTelemetrySnapshot> measure(
      Future<Object?> Function() action,
    ) async {
      late CloudSyncTelemetrySnapshot metrics;
      await CloudSyncTelemetry.trace(
        'shared-content',
        action,
        onComplete: (value) => metrics = value,
      );
      return metrics;
    }

    final store = VerifiedBlobStore(root);
    final stored = await measure(
      () => Future.wait([
        for (var index = 0; index < 3; index++) store.putBytes(content),
      ]),
    );
    expect(stored.localBytesWritten, content.length);
    expect(stored.localBytesRead, 0);

    final blob = (length: 1000, sha256: '${sha256.convert(content)}');
    for (final open in <Future<Object?> Function(VerifiedBlobStore)>[
      (store) => store.openAll(List.filled(50, blob)),
      (store) => Future.wait([
        for (var index = 0; index < 50; index++) store.open(blob),
      ]),
    ]) {
      final opened = await measure(() => open(VerifiedBlobStore(root)));
      expect(opened.hashPasses, 1);
      expect(opened.localBytesRead, content.length);
    }
  });

  test('nothing to open does not take a trip to the background', () async {
    var isDone = false;
    final opened = VerifiedBlobStore(
      root,
    ).openAll(const []).whenComplete(() => isDone = true);

    await Future<void>.delayed(Duration.zero);

    expect(isDone, isTrue);
    expect(await opened, isEmpty);
  });

  test('a corrupted blob is replaced by the intact content', () async {
    final first = VerifiedBlobStore(root);
    const bytes = [1, 2, 3, 4];
    final digest = sha256.convert(bytes).toString();
    await first.putBytes(bytes);
    final blob = File('${root.path}/blobs/$digest');
    await blob.writeAsBytes(const [4, 3, 2, 1], flush: true);

    final rebuilt = VerifiedBlobStore(root);
    final handle = await rebuilt.putBytes(bytes, expectedSha256: digest);

    expect(await handle.readBytes(), bytes);
    expect(await blob.readAsBytes(), bytes);
    expect(Directory('${root.path}/blob-temporary').listSync(), isEmpty);
  });

  test('a corrupted blob that cannot be replaced stays an error', () async {
    const bytes = [1, 2, 3, 4];
    final digest = sha256.convert(bytes).toString();
    await VerifiedBlobStore(root).putBytes(bytes);
    final blob = File('${root.path}/blobs/$digest');
    await blob.writeAsBytes(const [4, 3, 2, 1], flush: true);
    final file = blob.openSync();
    addTearDown(file.closeSync);

    await expectLater(
      VerifiedBlobStore(root).putBytes(bytes),
      throwsA(isA<FileSystemException>()),
    );
  }, skip: Platform.isWindows ? false : 'Open files can be replaced');

  test('same-process cache rejects same-size blob replacement', () async {
    final store = VerifiedBlobStore(root);
    const bytes = [1, 2, 3, 4];
    final digest = sha256.convert(bytes).toString();
    final handle = await store.putBytes(bytes);
    final blob = File('${root.path}/blobs/$digest');
    await blob.writeAsBytes(const [4, 3, 2, 1], flush: true);
    await blob.setLastModified(DateTime.now().add(const Duration(seconds: 1)));

    await expectLater(
      store.assertVerifiedHandles([handle]),
      throwsA(isA<CloudFormatException>()),
    );
  });

  test(
    'published snapshot descriptors expose all reachable blob refs',
    () async {
      final store = VerifiedBlobStore(root);
      final storage = CloudSyncOperationStorage(root, store);
      final first = await store.putBytes(const [1]);
      final second = await store.putBytes(const [2, 3]);
      final snapshot = CloudSyncSnapshotData([
        CloudSyncRecord(
          id: 'first',
          kind: 'item',
          binary: true,
          deleted: false,
          payload: first,
        ),
        CloudSyncRecord(
          id: 'second',
          kind: 'item',
          binary: true,
          deleted: false,
          payload: second,
        ),
      ]);

      await storage.writeSnapshot(storage.stage('op'), snapshot);

      final refs = await storage.descriptorRefs().toList();
      expect(
        refs.map((ref) => '${ref.sha256}:${ref.length}'),
        unorderedEquals(['${first.sha256}:1', '${second.sha256}:2']),
      );
    },
  );

  test('descriptors written together are published together', () async {
    final store = VerifiedBlobStore(root);
    final storage = CloudSyncOperationStorage(root, store);
    CloudSyncStoredSnapshot snapshot(CloudSyncPayload payload) => (
      id: null,
      data: CloudSyncSnapshotData([
        CloudSyncRecord(
          id: 'record',
          kind: 'item',
          binary: true,
          deleted: false,
          payload: payload,
        ),
      ]),
    );
    final intact = snapshot(await store.putBytes(const [1]));
    final lost = await store.putBytes(const [2]);
    File('${root.path}/blobs/${lost.sha256}').deleteSync();
    final [first, second] = [storage.recovery('op'), storage.stage('op')];

    await expectLater(
      storage.writeSnapshots([(first, intact), (second, snapshot(lost))]),
      throwsA(isA<CloudFormatException>()),
    );
    expect(await storage.readSnapshot(first), isNull);

    await storage.writeSnapshots([(first, intact), (second, intact)]);
    expect(await storage.readSnapshot(first), isNotNull);
    expect(await storage.readSnapshot(second), isNotNull);
  });

  test('an operation reads a published descriptor once', () async {
    final store = VerifiedBlobStore(root);
    final storage = CloudSyncOperationStorage(root, store);
    final base = Directory('${root.path}/base');
    CloudSyncSnapshotData snapshot(String id) => CloudSyncSnapshotData([
      CloudSyncRecord(id: id, kind: 'item', binary: false, deleted: true),
    ]);
    Future<CloudSyncSnapshotData?> read() => storage.readSnapshot(base);
    await storage.writeSnapshot(base, snapshot('first'));

    final read1 = await OperationToken().runInScope(read);
    await OperationToken().runInScope(() async {
      final read2 = await read();
      expect(read2, isNot(same(read1)));
      expect(await read(), same(read2));

      await storage.writeSnapshot(base, snapshot('second'));
      expect((await read())!.records.keys, ['second']);
    });
    expect(await read(), isNot(same(await read())));
  });

  test('blob GC preserves shared and pending descriptor references', () async {
    final store = VerifiedBlobStore(root);
    final storage = CloudSyncOperationStorage(root, store);
    final shared = await store.putBytes(const [1, 2, 3]);
    final orphan = await store.putBytes(const [9, 8, 7]);
    CloudSyncSnapshotData snapshot(String id) => CloudSyncSnapshotData([
      CloudSyncRecord(
        id: id,
        kind: 'resource',
        binary: true,
        deleted: false,
        payload: shared,
      ),
    ]);
    await storage.writeSnapshot(storage.stage('pending-a'), snapshot('a'));
    await storage.writeSnapshot(storage.stage('pending-b'), snapshot('b'));
    final part = File('${root.path}/blobs/unfinished.part');
    await part.writeAsBytes(const [4]);
    await _ageBlob(root, orphan.sha256);

    expect(
      await storage.collectUnreferencedBlobs(gracePeriod: Duration.zero),
      1,
    );
    expect(File('${root.path}/blobs/${shared.sha256}').existsSync(), isTrue);
    expect(File('${root.path}/blobs/${orphan.sha256}').existsSync(), isFalse);
    expect(part.existsSync(), isTrue);
  });

  test('snapshot publication is atomic with local blob GC', () async {
    final store = VerifiedBlobStore(root);
    final storage = CloudSyncOperationStorage(root, store);
    final payload = await store.putBytes(const [1, 2, 3]);
    final snapshot = CloudSyncSnapshotData([
      CloudSyncRecord(
        id: 'record',
        kind: 'resource',
        binary: true,
        deleted: false,
        payload: payload,
      ),
    ]);
    final stage = storage.stage('concurrent');

    await Future.wait([
      storage.writeSnapshot(stage, snapshot),
      storage.collectUnreferencedBlobs(gracePeriod: Duration.zero),
    ]);

    expect(await storage.readSnapshot(stage), isNotNull);
    expect(File('${root.path}/blobs/${payload.sha256}').existsSync(), isTrue);
  });

  test('clock rollback cannot hide a newly published generation', () async {
    final store = VerifiedBlobStore(root);
    var now = DateTime.utc(2030);
    final storage = CloudSyncOperationStorage(root, store, now: () => now);
    final first = await store.putBytes(const [1]);
    final second = await store.putBytes(const [2]);
    CloudSyncSnapshotData snapshot(String id, CloudSyncPayload payload) =>
        CloudSyncSnapshotData([
          CloudSyncRecord(
            id: id,
            kind: 'resource',
            binary: true,
            deleted: false,
            payload: payload,
          ),
        ]);
    final base = Directory('${root.path}/base');

    await storage.writeSnapshot(base, snapshot('before', first));
    now = DateTime.utc(2020);
    await storage.writeSnapshot(base, snapshot('after', second));

    final restored = await storage.readSnapshot(base);
    expect(restored?.records.keys, ['after']);
    final refNames =
        Directory('${base.path}/refs')
            .listSync()
            .whereType<File>()
            .map((file) => file.uri.pathSegments.last)
            .toList()
          ..sort();
    expect(refNames, hasLength(2));
    final firstSequence = int.parse(refNames.first.split('.').first);
    final secondSequence = int.parse(refNames.last.split('.').first);
    expect(secondSequence, greaterThan(firstSequence));
  });

  test('blob GC prunes superseded generations and their blobs', () async {
    final store = VerifiedBlobStore(root);
    final storage = CloudSyncOperationStorage(root, store);
    final oldPayload = await store.putBytes(const [1]);
    final currentPayload = await store.putBytes(const [2]);
    CloudSyncSnapshotData snapshot(CloudSyncPayload payload) =>
        CloudSyncSnapshotData([
          CloudSyncRecord(
            id: 'record',
            kind: 'resource',
            binary: true,
            deleted: false,
            payload: payload,
          ),
        ]);

    final base = Directory('${root.path}/base');
    await storage.writeSnapshot(base, snapshot(oldPayload));
    await storage.writeSnapshot(base, snapshot(currentPayload));
    await _ageBlob(root, oldPayload.sha256);

    expect(
      await storage.collectUnreferencedBlobs(gracePeriod: Duration.zero),
      1,
    );
    expect(
      File('${root.path}/blobs/${oldPayload.sha256}').existsSync(),
      isFalse,
    );
    expect(
      File('${root.path}/blobs/${currentPayload.sha256}').existsSync(),
      isTrue,
    );
    expect(Directory('${base.path}/refs').listSync(), hasLength(1));
    expect(Directory('${base.path}/generations').listSync(), hasLength(1));
  });

  test(
    'blob GC prunes aged pending refs and unpublished generations',
    () async {
      final store = VerifiedBlobStore(root);
      var now = DateTime.now();
      final storage = CloudSyncOperationStorage(root, store, now: () => now);
      final owner = storage.stage('interrupted');
      final pending = File('${owner.path}/refs/00000000000000000000.pending');
      final generation = Directory(
        '${owner.path}/generations/00000000000000000000-00000000',
      );
      await pending.parent.create(recursive: true);
      await pending.writeAsString('reserved');
      await generation.create(recursive: true);
      await File('${generation.path}/index.json').writeAsString('{}');

      now = now.add(const Duration(days: 6));
      await storage.collectUnreferencedBlobs();

      expect(pending.existsSync(), isTrue);
      expect(generation.existsSync(), isTrue);

      now = now.add(const Duration(days: 2));
      await storage.collectUnreferencedBlobs();

      expect(pending.existsSync(), isFalse);
      expect(generation.existsSync(), isFalse);
    },
  );

  test('a damaged base makes blob GC delete nothing', () async {
    final store = VerifiedBlobStore(root);
    final storage = CloudSyncOperationStorage(root, store);
    final orphan = await store.putBytes(const [7, 7, 7]);
    final refs = Directory('${storage.base.path}/refs');
    await refs.create(recursive: true);
    await File('${refs.path}/000.ref').writeAsString('{broken');
    await _ageBlob(root, orphan.sha256);

    await expectLater(
      storage.collectUnreferencedBlobs(gracePeriod: Duration.zero),
      throwsA(isA<CloudDamagedLocalStateException>()),
    );
    expect(File('${root.path}/blobs/${orphan.sha256}').existsSync(), isTrue);
  });

  test('blob GC removes a damaged operation and nothing else', () async {
    final store = VerifiedBlobStore(root);
    final storage = CloudSyncOperationStorage(root, store);
    final [kept, orphan] = [
      await store.putBytes(const [1]),
      await store.putBytes(const [2]),
    ];
    final snapshot = CloudSyncSnapshotData([
      CloudSyncRecord(
        id: 'record',
        kind: 'item',
        binary: true,
        deleted: false,
        payload: kept,
      ),
    ]);
    final [damaged, intact] = [storage.stage('damaged'), storage.stage('ok')];
    await storage.writeSnapshots([
      for (final owner in [damaged, intact, storage.base])
        (owner, (id: 'id', data: snapshot)),
    ]);
    for (final file in damaged.listSync(recursive: true)) {
      if (file.path.endsWith('index.json')) {
        (file as File).writeAsBytesSync(const []);
      }
    }
    await _ageBlob(root, kept.sha256);
    await _ageBlob(root, orphan.sha256);

    await storage.collectUnreferencedBlobs(gracePeriod: Duration.zero);

    expect(damaged.existsSync(), isFalse);
    expect((await storage.readSnapshot(intact))!.records.keys, ['record']);
    expect(await storage.readSnapshot(storage.base), isNotNull);
    expect(File('${root.path}/blobs/${orphan.sha256}').existsSync(), isFalse);
  });

  test('blob GC removes all of a damaged preview', () async {
    final storage = CloudSyncOperationStorage(root, VerifiedBlobStore(root));
    Directory preview(String id) =>
        Directory('${root.path}/previews/restore/$id');
    for (final id in ['damaged', 'intact']) {
      await storage.writeSnapshots([
        for (final part in ['local', 'target'])
          (
            Directory('${preview(id).path}/$part'),
            (id: null, data: const CloudSyncSnapshotData.empty()),
          ),
      ]);
      File('${preview(id).path}/preview.json').writeAsStringSync('{}');
    }
    for (final file in Directory(
      '${preview('damaged').path}/local/refs',
    ).listSync()) {
      (file as File).writeAsBytesSync(const []);
    }

    await storage.collectUnreferencedBlobs(gracePeriod: Duration.zero);

    expect(preview('damaged').existsSync(), isFalse);
    expect(File('${preview('intact').path}/preview.json').existsSync(), isTrue);
    for (final part in ['local', 'target']) {
      final kept = Directory('${preview('intact').path}/$part');
      expect(await storage.readSnapshot(kept), isNotNull);
    }
  });
}

// GC keeps files that are not strictly older than now minus the grace period,
// and a freshly written file can share its timestamp tick with the GC call.
Future<void> _ageBlob(Directory root, String sha256) => File(
  '${root.path}/blobs/$sha256',
).setLastModified(DateTime.now().subtract(const Duration(days: 1)));
