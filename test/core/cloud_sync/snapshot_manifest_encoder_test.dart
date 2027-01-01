import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_manifest_encoder.dart';

void main() {
  final records = {for (var index = 0; index < 16000; index++) index * 10};

  Future<void> expectReadable(
    EncodedSnapshotManifest encoded,
    SnapshotManifest manifest,
  ) async {
    expect(
      encoded.pages.values.map((page) => page.length),
      everyElement(lessThanOrEqualTo(maxCloudManifestBytes)),
    );
    final restored = await SnapshotManifestDocument.decode(encoded.bytes)
        .resolve(
          (pages) async => [
            for (final page in pages) encoded.pages[page.objectId]!,
          ],
        );
    expect(restored.toJson(), manifest.toJson());
    expect(restored.pageStarts, encoded.pageStarts);
  }

  test('a small change only replaces the page that lists it', () async {
    final before = SnapshotManifestEncoder.encode(_manifest(records));
    expect(before.pages.length, greaterThan(3));

    for (final (change, changed) in [
      ('added', {...records, 60001}),
      ('removed', {...records}..remove(60000)),
    ]) {
      final manifest = _manifest(changed);
      final after = SnapshotManifestEncoder.encode(
        manifest,
        previousPageStarts: before.pageStarts,
      );

      final replaced = after.pages.keys.toSet().difference(
        before.pages.keys.toSet(),
      );
      expect(replaced, hasLength(1), reason: 'record $change');
      await expectReadable(after, manifest);
    }
  });

  test('pages keep their limit while a backup grows and shrinks', () async {
    var starts = const <String>{};
    for (final numbers in [
      records,
      {...records, for (var index = 0; index < 9000; index++) index * 2 + 1},
      {for (var index = 0; index < 5000; index++) index * 30},
    ]) {
      final manifest = _manifest(numbers);
      final encoded = SnapshotManifestEncoder.encode(
        manifest,
        previousPageStarts: starts,
      );
      await expectReadable(encoded, manifest);
      starts = encoded.pageStarts;
    }
  });

  test('unsuitable page starts never lead to tiny pages', () async {
    final manifest = _manifest(records);
    final encoded = SnapshotManifestEncoder.encode(
      manifest,
      previousPageStarts: {
        for (final record in manifest.records) record.recordId,
      },
    );

    final sizes = encoded.pages.values.map((page) => page.length).toList();
    expect(
      sizes.take(sizes.length - 1),
      everyElement(greaterThan(maxCloudManifestBytes ~/ 5)),
    );
    await expectReadable(encoded, manifest);
  });

  test('an empty page of another writer is no obstacle', () async {
    final pages = [
      const SnapshotManifestPage.records([]).encode(),
      SnapshotManifestPage.records(_manifest({1}).records).encode(),
    ];

    final manifest = await PagedSnapshotManifest(
      snapshotId: 'snapshot',
      createdAt: DateTime.utc(2026),
      liveRecordCount: 1,
      pages: [
        for (final page in pages)
          SnapshotManifestPageRef(
            objectId: '${sha256.convert(page)}',
            size: page.length,
          ),
      ],
    ).resolve((_) async => pages);

    expect(manifest.records, hasLength(1));
    expect(manifest.pageStarts, {manifest.records.single.recordId});
  });
}

/// About 190 bytes for each number.
SnapshotManifest _manifest(Set<int> numbers) => SnapshotManifest(
  snapshotId: 'snapshot',
  createdAt: DateTime.utc(2026),
  records: [
    for (final number in numbers.toList()..sort())
      SnapshotRecordRef(
        recordId: 'record-${'$number'.padLeft(8, '0')}',
        kind: 'resource',
        binary: true,
        deleted: false,
        objectId: sha256.convert(utf8.encode('$number')).toString(),
        size: number,
      ),
  ],
);
