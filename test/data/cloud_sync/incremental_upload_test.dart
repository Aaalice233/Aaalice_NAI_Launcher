import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_entry.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_prompt_type.dart';
import 'package:nai_launcher/data/models/fixed_tag/fixed_tag_usage_snapshot.dart';
import 'package:nai_launcher/data/services/fixed_tag/fixed_tag_usage_record_store.dart';

import '../../core/cloud_sync/coordinator_test_backend.dart';
import '../../core/cloud_sync/record_review.dart';
import 'review/review_test_device.dart';

const _usage = '"adapterId":"fixed-tag-usage"';
const _entry = '"kind":"entry"';
const _preview = 'small original';

void main() {
  late Directory root;
  late CoordinatorTestBackend cloud;
  late ReviewTestDevice desktop;
  late ReviewTestDevice phone;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('incremental-upload-');
    cloud = CoordinatorTestBackend();
    desktop = ReviewTestDevice(
      cloud,
      Directory('${root.path}/desktop'),
      usageRecords: _UsageRecords()..add(200),
    );
    phone = ReviewTestDevice(
      cloud,
      Directory('${root.path}/phone'),
      usageRecords: _UsageRecords(),
    );
    for (var index = 0; index < 20; index++) {
      desktop
        ..previewFiles['originals/$index.png'] = 'original $index'
        ..put(libraryEntries, 'entry-$index', {
          'thumbnail': 'originals/$index.png',
        });
    }
  });
  tearDown(() => root.delete(recursive: true));

  /// What [push] stores in the cloud apart from the manifest.
  Future<String> upload(Future<void> Function() push) async {
    final before = cloud.objects.keys.toSet();
    await push();
    return [
      for (final MapEntry(key: id, value: object) in cloud.objects.entries)
        if (!before.contains(id) && !id.startsWith('snapshot.'))
          utf8.decode(object.bytes),
    ].join();
  }

  test('an edited entry travels without anything of another kind', () async {
    final everything = await upload(desktop.push);
    for (final kind in [_usage, _entry, _preview]) {
      expect(everything, contains(kind));
    }

    desktop.put(libraryEntries, 'entry-3', {'content': 'edited here'});
    final edit = await upload(desktop.push);

    expect(edit, contains('edited here'));
    expect(edit, isNot(contains(_usage)));
    expect(edit, isNot(contains(_preview)));
  });

  test('new usage records travel without entries and previews', () async {
    await desktop.push();
    (desktop.usageRecords! as _UsageRecords).add(5);

    final added = await upload(desktop.push);

    expect(added, contains(_usage));
    expect(added, isNot(contains(_entry)));
    expect(added, isNot(contains(_preview)));
  });

  test('a device that has just pulled has nothing to send', () async {
    await desktop.push();
    await phone.coordinator.pullEverything();
    expect(phone.models(libraryEntries), hasLength(20));
    expect(phone.usageRecords!.exportUsage(), hasLength(200));

    expect(await upload(phone.push), isEmpty);

    phone.restart();
    expect(await upload(phone.push), isEmpty);
    expect(phone.compressions, 0);
  });
}

/// The real store is a single box for the whole process.
class _UsageRecords extends Fake implements FixedTagUsageRecordStore {
  final Map<String, FixedTagUsageRecord> _records = {};
  final Map<String, Map<String, dynamic>> _snapshots = {};

  /// Saves so many images, two with every combination of fixed tags.
  void add(int count) {
    final first = _records.length;
    for (var index = first; index < first + count; index++) {
      final snapshot = FixedTagUsageSnapshot(
        entries: [
          FixedTagUsageEntry(
            fixedTagId: 'fixed-${index ~/ 2}',
            name: 'Fixed tag',
            content: 'content',
            weight: 1,
            renderedContent: 'content',
            position: FixedTagPosition.prefix,
            promptType: FixedTagPromptType.positive,
            order: 0,
          ),
        ],
      );
      final hash = '${sha256.convert(utf8.encode('image $index'))}';
      _snapshots[snapshot.fingerprint] = snapshot.toJson();
      _records[hash] = FixedTagUsageRecord(
        contentHash: hash,
        fingerprint: snapshot.fingerprint,
        recordedAt: DateTime.utc(2026, 1, 1, 0, index),
      );
    }
  }

  @override
  Future<void> initialize() async {}

  @override
  List<FixedTagUsageRecord> exportUsage() => _records.values.toList();

  @override
  Map<String, Map<String, dynamic>> exportSnapshots() => {..._snapshots};

  @override
  FixedTagUsageSnapshot? snapshotOf(String fingerprint) =>
      switch (_snapshots[fingerprint]) {
        final json? => FixedTagUsageSnapshot.fromJson(json),
        null => null,
      };

  @override
  Future<void> applySync({
    Map<String, Map<String, dynamic>> snapshots = const {},
    Iterable<FixedTagUsageRecord> usage = const [],
  }) async {
    _snapshots.addAll(snapshots);
    for (final record in usage) {
      _records[record.contentHash] = record;
    }
  }

  @override
  Future<void> removeUsage(Iterable<String> contentHashes) async =>
      contentHashes.forEach(_records.remove);
}
