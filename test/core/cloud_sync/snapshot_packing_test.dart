import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/item_batches.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_layout.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_object_packer.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_transfer.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_upload_plan.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_uploader.dart';

import 'coordinator_test_backend.dart';
import 'coordinator_test_source.dart';
import 'packed_snapshot_contract.dart';

void main() {
  test(
    '800 configuration records pack without changing legacy restore or identity',
    () async {
      final backend = CoordinatorTestBackend();
      await verifyPackedSnapshotRoundTrip(backend, backend);
    },
  );

  test('a pack whose response was lost is not uploaded again', () async {
    final backend = CoordinatorTestBackend()..loseFirstObjectResponse = true;
    final source = StatelessSyncSource();
    final snapshot = CloudSyncSnapshotData([
      configRecord('a', 1),
      configRecord('b', 2),
    ]);
    Future<void> upload(String operationId) =>
        SnapshotUploader(
          backend: backend,
          dataSource: source,
          now: () => DateTime.utc(2026),
        ).upload(
          journal: uploadJournal(operationId: operationId),
          snapshot: snapshot,
          token: OperationToken(),
          checkpoint: (_) async {},
        );

    await expectLater(
      upload('interrupted'),
      throwsA(isA<CloudBackendException>()),
    );
    await upload('repeated');
    expect(
      backend.putAttempts.values.every((attempts) => attempts.length == 1),
      isTrue,
    );
    final restored =
        await CloudSnapshotTransfer(
          backend: backend,
          dataSource: source,
        ).downloadHead(
          SnapshotHead.decode(backend.head!.bytes),
          OperationToken(),
          null,
        );
    expect(restored.records, snapshot.records);
  });

  test(
    'many small records use bounded packs and binary resources stay independent',
    () async {
      final records = [
        for (var index = 0; index < 40; index++)
          CloudSyncRecord(
            id: 'r$index',
            kind: 'metadata',
            binary: false,
            deleted: false,
            bytes: Uint8List(64 * 1024)..[0] = index,
          ),
        CloudSyncRecord(
          id: 'image',
          kind: 'resource',
          binary: true,
          deleted: false,
          bytes: Uint8List(10),
        ),
      ];
      final plan = await _plan(
        StatelessSyncSource(),
        CloudSyncSnapshotData(records),
      );
      expect(plan.manifest.packs, hasLength(3));
      expect(plan.payloads, hasLength(4));
      expect(
        plan.payloads.values.every((payload) => payload.length <= 1024 * 1024),
        isTrue,
      );
      expect(plan.payloads, contains(records.last.payload!.sha256));
    },
  );

  test('a pack lists no more members than one manifest page holds', () async {
    const maxMembers = SnapshotObjectPacker.maxMembers;
    final plan = await _plan(
      StatelessSyncSource(),
      CloudSyncSnapshotData([
        for (var index = 0; index < maxMembers + 2; index++)
          CloudSyncRecord(
            id: 'r$index',
            kind: 'metadata',
            binary: false,
            deleted: false,
            bytes: Uint8List(4)..buffer.asByteData().setUint32(0, index),
          ),
      ]),
    );
    expect(
      plan.manifest.packs.values.map((members) => members.length),
      unorderedEquals([maxMembers, 2]),
    );
    expect(plan.version, cloudSyncPagedSchemaVersion);
    expect(
      plan.payloads.values.map((payload) => payload.length),
      everyElement(lessThanOrEqualTo(maxCloudManifestBytes)),
    );
  });

  test(
    'corrupt pack and corrupt member identities fail before returning a snapshot',
    () async {
      final source = StatelessSyncSource();
      final snapshot = CloudSyncSnapshotData([
        configRecord('a', 1),
        configRecord('b', 2),
      ]);
      final plan = await _plan(source, snapshot);
      final pack = plan.payloads.entries.single;
      final bytes = await pack.value.readBytes();
      final backend = CoordinatorTestBackend();
      final transfer = CloudSnapshotTransfer(
        backend: backend,
        dataSource: source,
      );
      backend.objects[pack.key] = CloudObjectRead(
        bytes: Uint8List.fromList(bytes)..[0] ^= 1,
        revision: 'bad',
      );
      await expectLater(
        transfer.downloadManifest(plan.manifest, OperationToken(), null),
        throwsA(isA<CloudFormatException>()),
      );
      backend.objects[pack.key] = CloudObjectRead(
        bytes: bytes,
        revision: 'valid-pack',
      );
      final wrongMembers = SnapshotManifest(
        snapshotId: plan.manifest.snapshotId,
        createdAt: plan.manifest.createdAt,
        records: plan.manifest.records,
        packs: {pack.key: plan.manifest.packs[pack.key]!.reversed.toList()},
      );
      await expectLater(
        transfer.downloadManifest(wrongMembers, OperationToken(), null),
        throwsA(isA<CloudFormatException>()),
      );
    },
  );

  test('the members of a pack are not read on once cancelled', () async {
    var reads = 0;
    void Function()? onRead;
    CloudSyncPayload member(int index) {
      final bytes = Uint8List(4)..buffer.asByteData().setUint32(0, index);
      return CloudSyncPayload(
        length: 4,
        sha256: '${sha256.convert(bytes)}',
        openRead: () {
          reads++;
          onRead?.call();
          return Stream.value(bytes);
        },
      );
    }

    final snapshot = CloudSyncSnapshotData([
      for (var index = 0; index < maxBatchItems * 2; index++)
        CloudSyncRecord(
          id: 'r$index',
          kind: 'metadata',
          binary: false,
          deleted: false,
          payload: member(index),
        ),
    ]);
    final plan = await _plan(StatelessSyncSource(), snapshot);
    final pack = plan.payloads.values.single;

    for (final (step, read)
        in <(String, Future<void> Function(OperationToken))>[
          ('naming', (it) => _plan(StatelessSyncSource(), snapshot, token: it)),
          ('uploading', (it) => it.runInScope(pack.readBytes)),
        ]) {
      reads = 0;
      final operation = OperationToken();
      onRead = operation.cancel;

      await expectLater(
        read(operation),
        throwsA(isA<OperationCancelledException>()),
        reason: step,
      );
      expect(reads, maxBatchItems, reason: step);
    }
  });

  test('a cancelled preparation leaves the stored layout alone', () async {
    final source = MemorySyncSource(const CloudSyncSnapshotData.empty());
    final token = OperationToken()..cancel();
    await expectLater(
      _plan(
        source,
        CloudSyncSnapshotData([configRecord('a', 1), configRecord('b', 2)]),
        token: token,
      ),
      throwsA(isA<OperationCancelledException>()),
    );
    expect(source.layout, isNull);
  });
}

Future<SnapshotUploadPlan> _plan(
  CloudSyncDataSource source,
  CloudSyncSnapshotData snapshot, {
  OperationToken? token,
}) => SnapshotUploadPlan.prepare(
  dataSource: source,
  snapshot: snapshot,
  snapshotId: 'packed-snapshot',
  previousLayout: const SnapshotLayout(),
  now: () => DateTime.utc(2026),
  token: token ?? OperationToken(),
);
