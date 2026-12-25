import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_layout.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_object_packer.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_uploader.dart';
import 'package:nai_launcher/core/cloud_sync/verified_object_log.dart';

import 'coordinator_test_backend.dart';
import 'coordinator_test_source.dart';
import 'packed_snapshot_contract.dart';

void main() {
  late _RecordingSource source;
  late CoordinatorTestBackend backend;
  late VerifiedObjectLog log;

  setUp(() {
    source = _RecordingSource();
    backend = CoordinatorTestBackend();
    log = VerifiedObjectLog.connect(backend, source)!;
  });

  void store(String objectId, {String revision = 'r1'}) =>
      backend.objects[objectId] = CloudObjectRead(
        bytes: Uint8List(0),
        revision: revision,
      );

  Future<void> check(CloudSyncBackend backend, {required int objects}) {
    final records = [
      for (var index = 0; index < objects; index++)
        CloudSyncRecord(
          id: 'image-$index',
          kind: 'resource',
          binary: true,
          deleted: false,
          bytes: Uint8List(SnapshotObjectPacker.targetBytes ~/ objects)
            ..buffer.asByteData().setUint16(0, index),
        ),
    ];
    // Images that are stored one by one stay objects of their own.
    source.layout = SnapshotLayout(
      singles: {for (final record in records) record.payload!.sha256},
    );
    return SnapshotUploader(
      backend: backend,
      dataSource: source,
      now: () => DateTime.utc(2026),
    ).upload(
      journal: uploadJournal(expectedRevision: 'published'),
      snapshot: CloudSyncSnapshotData(records),
      token: OperationToken(),
      checkpoint: (_) async {},
    );
  }

  test('proofs are saved in batches while an upload is running', () async {
    for (var index = 0; index < 300; index++) {
      store('object-$index');
      await log.add('object-$index');
    }
    expect(source.appended.map((proofs) => proofs.length), [128, 128]);

    await log.flush();
    expect(source.appended.last, hasLength(300 - 256));
    expect(source.verifiedObjects, hasLength(300));
  });

  test('only new or changed proofs are saved', () async {
    source.verifiedObjects = {'known': 'r1', 'changed': 'r1'};
    store('known');
    store('changed', revision: 'r2');
    store('new');
    await log.load();

    await log.addAll(['known', 'changed', 'new', 'never stored']);
    await log.addAll(['known', 'changed', 'new']);

    expect(source.appended, [
      {'changed': 'r2', 'new': 'r1'},
    ]);
  });

  test('proofs of older backups are dropped once they prevail', () async {
    Map<String, String> proofs(int count) => {
      for (var index = 0; index < count; index++) 'object-$index': 'r1',
    };
    const current = {'object-0', 'object-1', 'unverified'};

    source.verifiedObjects = proofs(10000);
    await log.load();
    await log.compact(current);
    expect(source.verifiedObjects, hasLength(10000));

    source.verifiedObjects = proofs(10100);
    await log.load();
    await log.compact(current);
    expect(source.verifiedObjects, {'object-0': 'r1', 'object-1': 'r1'});
  });

  test('a check of many objects is saved in larger steps', () async {
    final ids = [for (var index = 0; index < 20000; index++) 'object-$index'];
    store(ids.first);

    for (var checked = 1; checked < 400; checked++) {
      log.checkIn(ids);
    }
    await pumpEventQueue();
    expect(source.appended, isEmpty);

    log.checkIn(ids);
    await log.flush();
    expect(source.appended, [
      {ids.first: 'r1'},
    ]);
  });

  test('proofs are saved while a check is still running', () async {
    final backend = _InterruptedCheckBackend(
      onInterrupted: () => expect(source.verifiedObjects, hasLength(128)),
    );

    await expectLater(
      check(backend, objects: 300),
      throwsA(isA<CloudBackendException>()),
    );

    expect(source.verifiedObjects, hasLength(150));
  });

  test('a check that breaks off keeps the proofs it already has', () async {
    final backend = _InterruptedCheckBackend();

    await expectLater(
      check(backend, objects: 6),
      throwsA(isA<CloudBackendException>()),
    );

    expect(source.verifiedObjects.keys.toSet(), backend.verified);
    expect(backend.verified, hasLength(3));
  });

  test('sources and backends without proofs are left alone', () {
    expect(VerifiedObjectLog.connect(backend, _PlainSource()), isNull);
    expect(VerifiedObjectLog.connect(_PlainBackend(), source), isNull);
  });
}

class _RecordingSource extends MemorySyncSource {
  _RecordingSource() : super(CloudSyncSnapshotData(const []));

  final List<Map<String, String>> appended = [];

  @override
  Future<void> appendVerifiedCloudObjects(Map<String, String> revisions) {
    appended.add(revisions);
    return super.appendVerifiedCloudObjects(revisions);
  }
}

/// Loses the connection after verifying half of the objects.
class _InterruptedCheckBackend extends CoordinatorTestBackend {
  _InterruptedCheckBackend({this.onInterrupted});

  final void Function()? onInterrupted;
  final Set<String> verified = {};

  @override
  Future<CloudObjectInventoryResult> findExistingObjects(
    Map<String, int> expectedObjects, {
    Map<String, String> trustedRevisions = const {},
    OperationToken? token,
    CloudObjectInventoryProgressCallback? onProgress,
  }) async {
    for (final id in expectedObjects.keys.take(expectedObjects.length ~/ 2)) {
      verified.add(id);
      onProgress!(
        CloudObjectInventoryProgress(
          objectsCompleted: verified.length,
          objectsTotal: expectedObjects.length,
          bytesCompleted: 0,
          bytesTotal: 0,
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }
    onInterrupted?.call();
    throw const CloudBackendException(
      CloudBackendErrorKind.network,
      'simulated disconnect',
    );
  }

  @override
  Map<String, String> verifiedObjectProofs(Iterable<String> objectIds) => {
    for (final id in objectIds)
      if (verified.contains(id)) id: 'proof',
  };
}

class _PlainSource extends Fake implements CloudSyncDataSource {}

class _PlainBackend extends Fake implements CloudSyncBackend {}
