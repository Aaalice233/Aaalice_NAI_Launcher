import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_layout.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_object_packer.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_uploader.dart';

import 'coordinator_test_backend.dart';
import 'memory_sync_device.dart';
import 'packed_snapshot_contract.dart';

/// About three packs.
const _imageCount = 100;
const _imageBytes = 30 * 1024;

void main() {
  late Directory root;
  late _DisconnectingBackend backend;
  late MemorySyncDevice desktop;
  late MemorySyncDevice phone;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-layout-');
    backend = _DisconnectingBackend();
    desktop = MemorySyncDevice(root, 'desktop', () async => backend)
      ..put([configRecord('setting', 0), ..._images()]);
    phone = MemorySyncDevice(root, 'phone', () async => backend);
  });
  tearDown(() => root.delete(recursive: true));

  Future<List<int>> uploadedSizes(Future<void> Function() push) async {
    final before = backend.objects.keys.toSet();
    await push();
    return [
      for (final MapEntry(key: id, value: object) in backend.objects.entries)
        if (!before.contains(id) && !id.startsWith('snapshot.'))
          object.bytes.length,
    ];
  }

  test('an edit only uploads the pack that holds it', () async {
    expect(await uploadedSizes(desktop.push), hasLength(4));
    final packs = (await backend.publishedManifest()).packs;
    expect(packs, hasLength(3));

    desktop.put([configRecord('setting', 1)]);
    final setting = desktop.records['setting']!.payload!.length;
    expect(await uploadedSizes(desktop.push), [setting]);

    desktop.put([_image(5, revision: 1)]);
    final replaced = await uploadedSizes(desktop.push);
    expect(replaced, hasLength(1));
    expect(
      replaced.single,
      lessThanOrEqualTo(SnapshotObjectPacker.targetBytes),
    );
    final kept = (await backend.publishedManifest()).packs.keys.where(
      packs.containsKey,
    );
    expect(kept, hasLength(packs.length - 1));

    await phone.pull();
    expect(phone.records, desktop.records);
  });

  test('unchanged packs are not read again', () async {
    await desktop.push();
    var reads = 0;
    desktop.storage.local = CloudSyncSnapshotData([
      for (final record in desktop.records.values)
        CloudSyncRecord(
          id: record.id,
          kind: record.kind,
          binary: record.binary,
          deleted: false,
          payload: CloudSyncPayload(
            length: record.payload!.length,
            sha256: record.payload!.sha256,
            openRead: () {
              reads++;
              return Stream.value(record.bytes!);
            },
          ),
        ),
      _image(_imageCount),
    ]);

    await desktop.push();

    expect(reads, 0);
    await phone.pull();
    expect(phone.records, desktop.records);
  });

  test('a device that only pulled so far keeps the packs too', () async {
    await desktop.push();
    await phone.pull();

    phone.put([_image(_imageCount)]);

    expect(await uploadedSizes(phone.push), [_imageBytes]);
    await desktop.pull();
    expect(desktop.records, phone.records);
  });

  test('a device adopts the packs of the backup it pulls', () async {
    await desktop.push();
    await phone.pull();
    for (final first in [_imageCount, _imageCount + 20]) {
      phone.put([
        for (var index = first; index < first + 20; index++) _image(index),
      ]);
      expect(await uploadedSizes(phone.push), [20 * _imageBytes]);
    }

    await desktop.pull();
    desktop.put([configRecord('setting', 1)]);

    final setting = desktop.records['setting']!.payload!.length;
    expect(await uploadedSizes(desktop.push), [setting]);
  });

  test('images that an earlier release stored one by one stay', () async {
    await _publishUnpacked(backend, desktop.records.values);

    expect(await uploadedSizes(desktop.push), isEmpty);
    expect((await backend.publishedManifest()).packs, isEmpty);

    desktop.put([_image(5, revision: 1), _image(_imageCount)]);
    expect(await uploadedSizes(desktop.push), [2 * _imageBytes]);
    await phone.pull();
    expect(phone.records, desktop.records);
  });

  test('images added one at a time beside them are packed', () async {
    await _publishUnpacked(backend, desktop.records.values);
    await desktop.push();

    for (var index = 0; index < 5; index++) {
      desktop.put([_image(_imageCount + index)]);
      await desktop.push();
    }

    expect((await backend.publishedManifest()).packs.values, [hasLength(5)]);
    await phone.pull();
    expect(phone.records, desktop.records);
  });

  test('a few images stored one by one are packed', () async {
    desktop.storage.local = CloudSyncSnapshotData([
      for (var index = 0; index < 10; index++) _image(index),
    ]);
    await _publishUnpacked(backend, desktop.records.values);

    expect(await uploadedSizes(desktop.push), [10 * _imageBytes]);
  });

  test('a cloud without a backup receives packs', () async {
    await _publishUnpacked(backend, desktop.records.values);
    await desktop.push();
    await backend.deleteNamespace();

    expect(await uploadedSizes(desktop.push), hasLength(4));
    expect((await backend.publishedManifest()).packs, hasLength(3));
  });

  for (final (reason, error) in const [
    ('is missing', null),
    ('is not readable', CloudFormatException('invalid manifest JSON')),
    (
      'has other content than its name says',
      CloudBackendException(CloudBackendErrorKind.conflict, 'mismatch'),
    ),
    (
      'is too large to be one',
      CloudBackendException(CloudBackendErrorKind.payloadTooLarge, 'too large'),
    ),
    (
      'the service fails to hand out',
      CloudBackendException(
        CloudBackendErrorKind.network,
        'internal error',
        statusCode: 500,
      ),
    ),
  ]) {
    test('a published manifest that $reason can be replaced', () async {
      await _publishUnpacked(backend, desktop.records.values);
      desktop.storage.verifiedObjects = backend.verifiedObjectProofs(
        backend.objects.keys,
      );
      backend.unreadableManifest = 'earlier-release';
      backend.manifestError = error;

      expect(await uploadedSizes(desktop.push), isEmpty);

      await phone.pull();
      expect(phone.records, desktop.records);
    });
  }

  test('images are packed while nothing tells how they are stored', () async {
    await _publishUnpacked(backend, desktop.records.values);
    backend.unreadableManifest = 'earlier-release';

    expect(await uploadedSizes(desktop.push), hasLength(3));
    expect((await backend.publishedManifest()).packs, hasLength(3));
  });

  test('packs are only adopted from the manifest that HEAD names', () async {
    await desktop.push();
    await phone.pull();
    final head = SnapshotHead.decode(backend.head!.bytes);
    final manifestId = 'snapshot.${head.snapshotId}';
    final published = utf8.decode(backend.objects[manifestId]!.bytes);
    final pack = (await backend.publishedManifest()).packs.keys.first;
    backend.objects[manifestId] = CloudObjectRead(
      bytes: utf8.encode(published.replaceFirst(pack, 'a' * 64)),
      revision: 'altered',
    );
    phone.storage.layout = null;

    await phone.push();

    expect((await backend.publishedManifest()).packs, contains(pack));
    await desktop.pull();
    expect(desktop.records, phone.records);
  });

  test('an outage is not taken for a damaged backup', () async {
    await _publishUnpacked(backend, desktop.records.values);
    final stored = backend.objects.length;
    backend.unreadableManifest = 'earlier-release';
    for (final error in const <Exception>[
      CloudBackendException(CloudBackendErrorKind.network, 'no connection'),
      CloudBackendException(CloudBackendErrorKind.rateLimited, 'too fast'),
      CloudBackendException(CloudBackendErrorKind.authentication, 'expired'),
      CloudBackendException(
        CloudBackendErrorKind.invalidResponse,
        'unavailable',
        statusCode: 503,
      ),
      OperationCancelledException(),
    ]) {
      backend.manifestError = error;
      await expectLater(desktop.push(), throwsA(same(error)));
    }

    expect(desktop.storage.layout, isNull);
    expect(backend.objects, hasLength(stored));
  });

  test('an interrupted upload is used by a push of changed data', () async {
    backend.remaining = 2;
    await expectLater(desktop.push(), throwsA(isA<CloudBackendException>()));
    final stored = backend.objects.keys.toSet();
    expect(stored, hasLength(2));

    desktop.put([configRecord('setting', 1)]);
    await desktop.push();

    expect(backend.putAttempts.values, everyElement(hasLength(1)));
    final manifest = await backend.publishedManifest();
    expect(
      stored.difference({
        ...manifest.packs.keys,
        configRecord('setting', 0).payload!.sha256,
      }),
      isEmpty,
    );
    await phone.pull();
    expect(phone.records, desktop.records);
  });

  test('an upload that starts over finds the packs already stored', () async {
    Future<void> upload(
      String operationId,
      Iterable<CloudSyncRecord> records,
    ) =>
        SnapshotUploader(
          backend: backend,
          dataSource: desktop.storage,
          now: () => DateTime.utc(2026),
        ).upload(
          journal: uploadJournal(operationId: operationId),
          snapshot: CloudSyncSnapshotData(records),
          token: OperationToken(),
          checkpoint: (_) async {},
        );
    final images = _images();
    backend.remaining = 2;
    await expectLater(
      upload('interrupted', images),
      throwsA(isA<CloudBackendException>()),
    );
    final stored = backend.objects.keys.toSet();
    expect(stored, hasLength(2));

    // Among the first ids, it would shift every pack put together anew.
    final ids = [for (final image in images) image.payload!.sha256]..sort();
    final added = Iterable.generate(
      1000,
      (index) => _image(1000 + index),
    ).firstWhere((image) => image.payload!.sha256.compareTo(ids[20]) < 0);
    await upload('restarted', [...images, added]);

    expect(
      (await backend.publishedManifest()).packs.keys.toSet(),
      containsAll(stored),
    );
  });

  group('a layout that does not fit the data still leads to a backup', () {
    final images = _images().toList();
    final setting = configRecord('setting', 0);
    final layouts = {
      'unknown objects': SnapshotLayout(
        packs: _packs([
          [...images.take(30), _image(_imageCount)],
        ]),
        singles: {'b' * 64},
        pageStarts: {'missing'},
      ),
      'overlapping packs': SnapshotLayout(
        packs: _packs([images.sublist(0, 30), images.sublist(20, 50)]),
      ),
      'a pack above the limit': SnapshotLayout(packs: _packs([images])),
      'settings between images': SnapshotLayout(
        packs: _packs([
          [setting, ...images.take(30)],
        ]),
      ),
      'everything on its own': SnapshotLayout(
        singles: {
          for (final record in [setting, ...images]) record.payload!.sha256,
        },
        pageStarts: {
          for (final record in [setting, ...images]) record.id,
        },
      ),
    };
    for (final MapEntry(key: description, value: layout) in layouts.entries) {
      test(description, () async {
        desktop.storage.layout = layout;

        final sizes = await uploadedSizes(desktop.push);

        expect(
          sizes,
          everyElement(lessThanOrEqualTo(SnapshotObjectPacker.targetBytes)),
        );
        await phone.pull();
        expect(phone.records, desktop.records);
      });
    }
  });
}

Iterable<CloudSyncRecord> _images() => [
  for (var index = 0; index < _imageCount; index++) _image(index),
];

CloudSyncRecord _image(int index, {int revision = 0}) => CloudSyncRecord(
  id: 'image-$index',
  kind: 'resource',
  binary: true,
  deleted: false,
  bytes: Uint8List(_imageBytes)
    ..buffer.asByteData().setUint32(0, index)
    ..buffer.asByteData().setUint32(4, revision),
);

Map<String, List<String>> _packs(List<List<CloudSyncRecord>> groups) => {
  for (final records in groups)
    '${hashes.sha256.convert([for (final record in records) ...record.bytes!])}':
        [for (final record in records) record.payload!.sha256],
};

/// Publishes [records] the way releases without packs did.
Future<void> _publishUnpacked(
  CloudSyncBackend backend,
  Iterable<CloudSyncRecord> records,
) async {
  for (final record in records) {
    final payload = record.payload!;
    await backend.putObject(
      payload.sha256,
      await payload.readBytes(),
      sha256: payload.sha256,
    );
  }
  final manifest = Uint8List.fromList(
    SnapshotManifest(
      version: 2,
      snapshotId: 'earlier-release',
      createdAt: DateTime.utc(2025),
      records: records.map(recordRef).toList()
        ..sort((left, right) => left.recordId.compareTo(right.recordId)),
    ).encode(),
  );
  final manifestSha256 = '${hashes.sha256.convert(manifest)}';
  await backend.putSnapshotManifest(
    'earlier-release',
    manifest,
    sha256: manifestSha256,
  );
  await backend.commitHead(
    Uint8List.fromList(
      SnapshotHead(
        version: 2,
        snapshotId: 'earlier-release',
        manifestSha256: manifestSha256,
        updatedAt: DateTime.utc(2025),
      ).encode(),
    ),
    expectedRevision: null,
  );
}

/// Loses the connection once [remaining] more objects are stored, and fails to
/// read [unreadableManifest] with [manifestError] or as if it did not exist.
class _DisconnectingBackend extends CoordinatorTestBackend {
  int? remaining;
  String? unreadableManifest;
  Exception? manifestError;

  @override
  Future<CloudObjectRead?> readSnapshotManifest(String snapshotId) async {
    if (snapshotId != unreadableManifest) {
      return super.readSnapshotManifest(snapshotId);
    }
    if (manifestError case final error?) throw error;
    return null;
  }

  @override
  Future<CloudCommitResult> putObject(
    String objectId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    if (remaining case final left?) {
      if (left == 0) {
        remaining = null;
        throw const CloudBackendException(
          CloudBackendErrorKind.network,
          'simulated disconnect',
        );
      }
      remaining = left - 1;
    }
    return super.putObject(
      objectId,
      bytes,
      sha256: sha256,
      payloadVerified: payloadVerified,
    );
  }
}
