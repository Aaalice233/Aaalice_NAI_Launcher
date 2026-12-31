import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';

import 'coordinator_test_backend.dart';
import 'coordinator_test_source.dart';
import 'packed_snapshot_contract.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-paged-');
  });
  tearDown(() => root.delete(recursive: true));

  test('20,000 usage records push, pull and merge between devices', () async {
    final backend = CoordinatorTestBackend();
    final desktop = _Device(root, 'desktop', backend, [
      for (var index = 0; index < 20000; index++) _usage(index),
    ]);
    final phone = _Device(root, 'phone', backend, const []);

    await desktop.coordinator.uploadLocal();
    expect(_head(backend).version, cloudSyncPagedSchemaVersion);
    await phone.coordinator.downloadRemote();
    expect(phone.records, desktop.records);

    desktop.put(_usage(20000));
    phone
      ..put(_usage(20001))
      ..put(_removedUsage(0));
    await desktop.coordinator.uploadLocal();
    final merged = await phone.coordinator.synchronize();

    expect(merged.uploaded, isTrue);
    expect(phone.records, hasLength(20002));
    expect(phone.records, {
      ...desktop.records,
      for (final record in [_usage(20001), _removedUsage(0)]) record.id: record,
    });
    await desktop.coordinator.downloadRemote();
    expect(desktop.records, phone.records);
  });

  test('history counts and restores paged snapshots', () async {
    final backend = CoordinatorTestBackend();
    final original = [configRecord('kept', 1), ..._oversizedDeletions()];
    final device = _Device(root, 'device', backend, original);
    final first = await device.coordinator.uploadLocal();
    device.put(configRecord('kept', 2));
    await device.coordinator.uploadLocal();

    backend.objectReads = 0;
    final history = await device.coordinator.history();
    expect(history.map((entry) => entry.objectCount), [1, 1]);
    expect(backend.objectReads, 0);

    await device.coordinator.restore(first.snapshotId);
    expect(device.records, CloudSyncSnapshotData(original).records);
  });

  test('a backup that shrinks returns to the inline manifest', () async {
    final backend = CoordinatorTestBackend();
    final device = _Device(root, 'device', backend, _oversizedDeletions());
    await device.coordinator.uploadLocal();
    expect(_head(backend).version, cloudSyncPagedSchemaVersion);

    device.source.local = CloudSyncSnapshotData([configRecord('only', 1)]);
    await device.coordinator.uploadLocal();
    expect(_head(backend).version, cloudSyncSchemaVersion);
  });

  test('a missing manifest page fails the pull and keeps local data', () async {
    final backend = CoordinatorTestBackend();
    await _Device(
      root,
      'writer',
      backend,
      _oversizedDeletions(),
    ).coordinator.uploadLocal();
    final page = backend.objects.keys.firstWhere(
      (id) => !id.startsWith('snapshot.'),
    );
    backend.objects.remove(page);
    final reader = _Device(root, 'reader', backend, [configRecord('mine', 1)]);

    await expectLater(
      reader.coordinator.downloadRemote(),
      throwsA(
        isA<CloudFormatException>().having(
          (error) => error.message,
          'message',
          'manifest page $page is missing',
        ),
      ),
    );
    expect(reader.records.keys, ['mine']);
    expect(await reader.journal.read(), isNull);
  });

  test('an interrupted paged upload continues from its saved pages', () async {
    final backend = CoordinatorTestBackend()..loseFirstObjectResponse = true;
    final device = _Device(root, 'device', backend, _oversizedDeletions());
    await expectLater(
      device.coordinatorAt(DateTime.utc(2026)).uploadLocal(),
      throwsA(_networkFailure),
    );
    expect(backend.objects, hasLength(1));

    await device.coordinatorAt(DateTime.utc(2027)).recoverPending();

    expect(backend.putAttempts.values, everyElement(hasLength(1)));
    final manifest = await backend.publishedManifest();
    expect(manifest.createdAt, DateTime.utc(2026));
    expect(manifest.records, hasLength(device.records.length));
    expect(await device.journal.read(), isNull);
    expect(device.source.artifacts, isEmpty);
  });

  test('a pending upload whose saved page is lost is discarded', () async {
    final backend = CoordinatorTestBackend()..loseFirstObjectResponse = true;
    final device = _Device(root, 'device', backend, _oversizedDeletions());
    await expectLater(
      device.coordinator.uploadLocal(),
      throwsA(_networkFailure),
    );
    device.source.artifacts.remove(
      device.source.artifacts.keys.firstWhere((name) => name.contains('page-')),
    );

    await expectLater(
      device.coordinator.recoverPending(),
      throwsA(isA<CloudFormatException>()),
    );
    expect(await device.journal.read(), isNull);
    expect(backend.head, isNull);

    await device.coordinator.uploadLocal();
    expect(_head(backend).version, cloudSyncPagedSchemaVersion);
  });

  for (final (operation, phase) in [
    (JournalOperation.uploadLocal, JournalPhase.uploadingObjects),
    (JournalOperation.synchronize, JournalPhase.uploadingManifest),
  ]) {
    test('an oversized ${operation.name} left in ${phase.name} by an earlier '
        'release gives way to current data', () async {
      final backend = CoordinatorTestBackend();
      final image = CloudSyncRecord(
        id: 'image',
        kind: 'resource',
        binary: true,
        deleted: false,
        bytes: utf8.encode('uploaded before the interruption'),
      );
      final imageId = image.payload!.sha256;
      await backend.putObject(imageId, image.bytes!, sha256: imageId);
      final staged = CloudSyncSnapshotData([
        image,
        configRecord('template', 1),
        ..._oversizedDeletions(),
      ]);
      final draft = SnapshotManifest(
        snapshotId: 'interrupted',
        createdAt: DateTime.utc(2025),
        records: staged.records.values.map(recordRef).toList()
          ..sort((left, right) => left.recordId.compareTo(right.recordId)),
      ).encode();
      expect(draft.length, greaterThan(maxCloudManifestReadBytes));

      final edited = configRecord('template', 2);
      final device = _Device(root, 'device', backend, staged.records.values)
        ..put(edited);
      await device.source.stage('pending', staged, recoveryPoint: staged);
      await device.source.writeUploadArtifact(
        'pending',
        'manifest.json',
        draft,
      );
      await device.journal.write(
        SyncJournal(
          operationId: 'pending',
          operation: operation,
          phase: phase,
          updatedAt: DateTime.utc(2025),
          snapshotId: 'interrupted',
          targetFingerprint: await device.source.stagedFingerprint('pending'),
          expectedRevision: null,
          uploadRequired: true,
          completedObjectIds: [imageId],
          manifestSha256: phase == JournalPhase.uploadingManifest
              ? hashes.sha256.convert(draft).toString()
              : null,
        ),
      );

      final outcome = await device.coordinator.uploadLocal();

      expect(device.records['template'], edited);
      expect(_head(backend).snapshotId, outcome.snapshotId);
      final published = await backend.publishedManifest();
      expect(
        published.records
            .singleWhere((record) => record.recordId == 'template')
            .objectId,
        edited.payload!.sha256,
      );
      expect(backend.objects, isNot(contains('snapshot.interrupted')));
      expect(backend.putAttempts[imageId], hasLength(1));
      expect(await device.journal.read(), isNull);
      expect(device.source.stages, isEmpty);
    });
  }

  test('uploads beyond the journal checkpoint limit stay resumable', () async {
    const stored = maxJournalCheckpointObjects + 200;
    final backend = _DisconnectingBackend(stored);
    final device = _Device(root, 'device', backend, [
      for (var index = 0; index < stored + 10; index++)
        CloudSyncRecord(
          id: 'image-$index',
          kind: 'resource',
          binary: true,
          deleted: false,
          bytes: utf8.encode('$index'),
        ),
    ]);
    await expectLater(
      device.coordinator.uploadLocal(),
      throwsA(_networkFailure),
    );
    expect(
      (await device.journal.read())!.completedObjectIds,
      hasLength(maxJournalCheckpointObjects),
    );

    await device.coordinator.recoverPending();

    expect(backend.putAttempts.values, everyElement(hasLength(1)));
    expect(
      (await backend.publishedManifest()).records,
      hasLength(device.records.length),
    );
    expect(await device.journal.read(), isNull);
  });
}

/// One installation; every operation runs on a fresh coordinator, as after an
/// app restart.
class _Device {
  _Device(
    Directory root,
    String name,
    this.backend,
    Iterable<CloudSyncRecord> records,
  ) : source = MemorySyncSource(CloudSyncSnapshotData(records)),
      journal = JournalStore(File('${root.path}/$name.json'));

  final CoordinatorTestBackend backend;
  final MemorySyncSource source;
  final JournalStore journal;

  Map<String, CloudSyncRecord> get records => source.local.records;

  SyncCoordinator get coordinator => coordinatorAt(DateTime.utc(2026));

  SyncCoordinator coordinatorAt(DateTime now) => SyncCoordinator(
    backend: backend,
    dataSource: source,
    journalStore: journal,
    now: () => now,
  );

  void put(CloudSyncRecord record) => source.local = CloudSyncSnapshotData(
    {...records, record.id: record}.values,
  );
}

/// Loses the connection right after storing [remaining] more objects.
class _DisconnectingBackend extends CoordinatorTestBackend {
  _DisconnectingBackend(this.remaining);

  int remaining;

  @override
  Future<CloudCommitResult> putObject(
    String objectId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    final result = await super.putObject(
      objectId,
      bytes,
      sha256: sha256,
      payloadVerified: payloadVerified,
    );
    if (--remaining == 0) {
      throw const CloudBackendException(
        CloudBackendErrorKind.network,
        'simulated disconnect',
      );
    }
    return result;
  }
}

final Matcher _networkFailure = isA<CloudBackendException>().having(
  (error) => error.kind,
  'kind',
  CloudBackendErrorKind.network,
);

SnapshotHead _head(CoordinatorTestBackend backend) =>
    SnapshotHead.decode(backend.head!.bytes);

/// Overflows one manifest document with little data to hash.
List<CloudSyncRecord> _oversizedDeletions() => [
  for (var index = 0; index < 20; index++) largeDeletion(index),
];

/// The same size as the record synced for each image made with fixed tags.
CloudSyncRecord _usage(int index) {
  final contentHash = _usageHash(index);
  return CloudSyncRecord(
    id: 'r-$contentHash',
    kind: 'metadata',
    binary: false,
    deleted: false,
    bytes: utf8.encode(
      jsonEncode({
        'version': 2,
        'adapterId': 'fixed-tag-usage',
        'portableId': 'usage:$contentHash',
        'kind': 'usage',
        'data': {
          'contentHash': contentHash,
          'fingerprint': _usageHash(index ~/ 50),
          'recordedAt': 1700000000000 + index,
        },
        'deleted': false,
        'resource': null,
      }),
    ),
  );
}

CloudSyncRecord _removedUsage(int index) => CloudSyncRecord(
  id: 'r-${_usageHash(index)}',
  kind: 'metadata',
  binary: false,
  deleted: true,
  tombstoneIdentity: jsonEncode({'portableId': 'usage:${_usageHash(index)}'}),
);

String _usageHash(int index) =>
    hashes.sha256.convert(utf8.encode('image-$index')).toString();
