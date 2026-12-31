import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_object_packer.dart';

import 'coordinator_test_backend.dart';
import 'memory_sync_device.dart';

const _settingBytes = 20 * 1024;
const _settingCount = 30;

void main() {
  late Directory root;
  late CoordinatorTestBackend backend;
  late MemorySyncDevice desktop;
  late MemorySyncDevice phone;

  bool isUsage(String recordId) => recordId.startsWith('usage-');

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-append-only-');
    backend = CoordinatorTestBackend();
    desktop = MemorySyncDevice(root, 'desktop', () async => backend)
      ..put([
        for (var index = 0; index < _settingCount; index++) _setting(index),
      ])
      ..storage.isAppendOnly = isUsage;
    phone = MemorySyncDevice(root, 'phone', () async => backend)
      ..storage.isAppendOnly = isUsage;
  });
  tearDown(() => root.delete(recursive: true));

  /// The packs and manifest pages that [push] adds to the cloud.
  Future<List<Uint8List>> uploads(Future<void> Function() push) async {
    final before = backend.objects.keys.toSet();
    await push();
    return [
      for (final MapEntry(key: id, value: object) in backend.objects.entries)
        if (!before.contains(id) && !id.startsWith('snapshot.')) object.bytes,
    ];
  }

  int sizeOf(List<Uint8List> objects) =>
      objects.fold(0, (sum, bytes) => sum + bytes.length);

  group('a backup with thousands of records that are only added', () {
    // Their list takes two manifest pages, their content several packs.
    const count = 6000;

    setUp(() async {
      desktop.put([for (var index = 0; index < count; index++) _usage(index)]);
      await desktop.push();
    });

    test('uploads none of them again with an edit', () async {
      desktop.put([_setting(3, revision: 1)]);

      final uploaded = await uploads(desktop.push);

      expect(
        sizeOf(uploaded),
        lessThan(_settingCount * (_settingBytes + 1024)),
      );
      await phone.pull();
      expect(phone.records, desktop.records);
    });

    test('changes one page when more of them are added', () async {
      for (var next = count; next < count + 200; next += 50) {
        final added = [
          for (var index = next; index < next + 50; index++) _usage(index),
        ];
        desktop.put(added);

        final pages = [
          for (final bytes in await uploads(desktop.push))
            if (_recordIdsIn(bytes) case final ids? when ids.isNotEmpty) ids,
        ];

        expect(pages, hasLength(1));
        expect(pages.single, containsAll(added.map((record) => record.id)));
      }
      await phone.pull();
      expect(phone.records, desktop.records);
    });

    test('is not uploaded again by a device that pulled it', () async {
      await phone.pull();
      expect(await uploads(phone.push), isEmpty);

      phone.put([_usage(count)]);
      await phone.push();
      await desktop.pull();
      expect(desktop.records, phone.records);
      expect(await uploads(desktop.push), isEmpty);
    });

    test('lets one of them go', () async {
      desktop.remove(_usage(7).id);
      await desktop.push();

      await phone.pull();
      expect(phone.records, desktop.records);
    });
  });

  group('the packs of a release that mixed all documents', () {
    late Map<String, List<String>> packs;

    setUp(() async {
      desktop
        ..storage.isAppendOnly = ((_) => false)
        ..put([
          for (var index = 0; index < 450; index++) _usage(index, bytes: 3072),
        ]);
      await desktop.push();
      desktop.storage.isAppendOnly = isUsage;
      packs = (await backend.publishedManifest()).packs;
      expect(packs, hasLength(2));
    });

    test('stay as they are', () async {
      expect(await uploads(desktop.push), isEmpty);
      expect((await backend.publishedManifest()).packs, packs);
    });

    test('are divided one by one as their members are edited', () async {
      desktop.put([_setting(3, revision: 1)]);
      final divided = await uploads(desktop.push);
      expect(sizeOf(divided), lessThan(SnapshotObjectPacker.targetBytes));
      final kept = (await backend.publishedManifest()).packs.keys.where(
        packs.containsKey,
      );
      expect(kept, hasLength(1));

      desktop.put([_setting(3, revision: 2)]);
      final documents = desktop.records.values
          .where((record) => !isUsage(record.id))
          .fold(0, (sum, record) => sum + record.payload!.length);
      expect(sizeOf(await uploads(desktop.push)), lessThan(documents));

      await phone.pull();
      expect(phone.records, desktop.records);
    });
  });
}

CloudSyncRecord _setting(int index, {int revision = 0}) =>
    _document('setting-$index', _settingBytes, index, revision + 1);

/// Like the ids of real records, these say nothing about their age.
CloudSyncRecord _usage(int index, {int bytes = 600}) => _document(
  'usage-${sha256.convert(utf8.encode('$index'))}',
  bytes,
  index,
  0,
);

CloudSyncRecord _document(String id, int length, int index, int revision) =>
    CloudSyncRecord(
      id: id,
      kind: 'metadata',
      binary: false,
      deleted: false,
      bytes: Uint8List(length)
        ..buffer.asByteData().setUint32(0, index)
        ..buffer.asByteData().setUint32(4, revision),
    );

/// The records listed on a manifest page, or null for anything else.
List<String>? _recordIdsIn(Uint8List bytes) {
  try {
    final page = SnapshotManifestPage.decode(bytes);
    return [for (final record in page.records) record.recordId];
  } on CloudFormatException {
    return null;
  }
}
