import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_manifest_encoder.dart';

void main() {
  test('published schema 2 remains readable without a packs field', () {
    const json =
        '{"version":2,"snapshotId":"legacy","createdAt":"2025-01-01T00:00:00.000Z","records":[]}';
    final manifest =
        SnapshotManifestDocument.decode(utf8.encode(json)) as SnapshotManifest;
    expect(manifest.version, 2);
    expect(manifest.packs, isEmpty);
    expect(manifest.toJson().containsKey('packs'), isFalse);
    final head = SnapshotHead.decode(
      utf8.encode(
        '{"version":2,"snapshotId":"legacy","manifestSha256":"${'a' * 64}","updatedAt":"2025-01-01T00:00:00.000Z"}',
      ),
    );
    expect(head.version, 2);
  });

  test(
    'pack schema rejects unknown members, duplicates, overlap and oversize',
    () {
      final first = 'a' * 64;
      final second = 'b' * 64;
      final pack = 'c' * 64;
      List<SnapshotRecordRef> records({int size = 1}) => [
        SnapshotRecordRef(
          recordId: 'a',
          kind: 'metadata',
          binary: false,
          deleted: false,
          objectId: first,
          size: size,
        ),
        SnapshotRecordRef(
          recordId: 'b',
          kind: 'metadata',
          binary: false,
          deleted: false,
          objectId: second,
          size: size,
        ),
      ];
      for (final packs in [
        {
          pack: [first, 'd' * 64],
        },
        {
          pack: [first, first],
        },
        {
          first: [first, second],
        },
        {
          pack: [first, second],
          'd' * 64: [first, second],
        },
        {
          pack: [first],
        },
      ]) {
        expect(
          () => SnapshotManifest(
            snapshotId: 'invalid',
            createdAt: DateTime.utc(2026),
            records: records(),
            packs: packs,
          ),
          throwsA(isA<CloudFormatException>()),
        );
      }
      expect(
        () => SnapshotManifest(
          snapshotId: 'oversize',
          createdAt: DateTime.utc(2026),
          records: records(size: maxCloudObjectBytes),
          packs: {
            pack: [first, second],
          },
        ),
        throwsA(isA<CloudFormatException>()),
      );
      final legacy = SnapshotManifest(
        version: 2,
        snapshotId: 'legacy',
        createdAt: DateTime.utc(2026),
        records: records(),
      ).toJson();
      expect(
        () => SnapshotManifest.fromJson({...legacy, 'packs': {}}),
        throwsA(isA<CloudFormatException>()),
      );
    },
  );

  test('manifest is canonical plaintext and describes raw objects', () {
    final payload = utf8.encode('{not-an-envelope: true}');
    final objectId = sha256.convert(payload).toString();
    final manifest = SnapshotManifest(
      snapshotId: 'snapshot-1',
      createdAt: DateTime.utc(2026),
      records: [
        SnapshotRecordRef(
          recordId: 'live',
          kind: 'resource',
          binary: true,
          deleted: false,
          objectId: objectId,
          size: payload.length,
        ),
        SnapshotRecordRef(
          recordId: 'tombstone',
          kind: 'metadata',
          binary: false,
          deleted: true,
        ),
      ],
    );
    final encoded = manifest.encode();
    final json = jsonDecode(utf8.decode(encoded)) as Map<String, dynamic>;

    expect(json['version'], cloudSyncSchemaVersion);
    expect(json.keys, [
      'version',
      'snapshotId',
      'createdAt',
      'records',
      'packs',
    ]);
    expect(
      SnapshotManifestDocument.decode(encoded).snapshotId,
      manifest.snapshotId,
    );
    expect(jsonEncode(json), isNot(contains(base64Encode(payload))));
  });

  test('manifest requires canonical record order and tombstone shape', () {
    expect(
      () => SnapshotManifest(
        snapshotId: 'snapshot-1',
        createdAt: DateTime.utc(2026),
        records: [
          SnapshotRecordRef(
            recordId: 'z',
            kind: 'metadata',
            binary: false,
            deleted: true,
          ),
          SnapshotRecordRef(
            recordId: 'a',
            kind: 'metadata',
            binary: false,
            deleted: true,
          ),
        ],
      ),
      throwsA(isA<CloudFormatException>()),
    );
    expect(
      () => SnapshotRecordRef(
        recordId: 'deleted',
        kind: 'metadata',
        binary: false,
        deleted: true,
        objectId: List.filled(64, '0').join(),
        size: 0,
      ),
      throwsA(isA<CloudFormatException>()),
    );
  });

  test(
    'only manifests above the document limit are split into pages',
    () async {
      final largest = _manifestOfSize(maxCloudManifestBytes);
      final inline = SnapshotManifestEncoder.encode(largest);
      expect(inline.version, cloudSyncSchemaVersion);
      expect(inline.bytes, largest.encode());
      expect(inline.pages, isEmpty);

      final oversized = _manifestOfSize(maxCloudManifestBytes + 1);
      final paged = SnapshotManifestEncoder.encode(oversized);
      expect(paged.version, cloudSyncPagedSchemaVersion);
      expect(
        paged.pages.values.map((page) => page.length),
        everyElement(lessThanOrEqualTo(maxCloudManifestBytes)),
      );
      final index = SnapshotManifestDocument.decode(paged.bytes);
      expect(index.version, cloudSyncPagedSchemaVersion);
      expect(index.liveRecordCount, 2);
      final restored = await index.resolve(
        (pages) async => [
          for (final page in pages) paged.pages[page.objectId]!,
        ],
      );
      expect(restored.encode(), oversized.encode());
    },
  );

  test('inline manifests of published releases stay readable', () {
    final published = _manifestOfSize(maxCloudManifestBytes + 64).encode();
    expect(SnapshotManifestDocument.decode(published).snapshotId, 'sized');
    expect(
      () => SnapshotManifestDocument.decode([...published, 0x20]),
      _rejected('manifest is too large'),
    );
  });

  test('pages may group records in any order', () async {
    final manifest = await _readPages([
      SnapshotManifestPage.records([_live('c', 2)]),
      SnapshotManifestPage.packs({
        'f' * 64: [_objectId(1), _objectId(2)],
      }),
      SnapshotManifestPage.records([_deleted('b'), _live('a', 1)]),
    ]);
    expect(manifest.records.map((record) => record.recordId), ['a', 'b', 'c']);
    expect(manifest.packs, {
      'f' * 64: [_objectId(1), _objectId(2)],
    });
  });

  test('damaged or contradictory pages are rejected', () async {
    final live = SnapshotManifestPage.records([_live('a', 1), _live('b', 2)]);
    final pack = SnapshotManifestPage.packs({
      'f' * 64: [_objectId(1), _objectId(2)],
    });
    Future<void> expectRejected(
      List<SnapshotManifestPage> pages,
      String message, {
      int liveRecordCount = 2,
      Uint8List Function(Uint8List bytes)? damage,
    }) => expectLater(
      _readPages(pages, liveRecordCount: liveRecordCount, damage: damage),
      _rejected(message),
    );

    await expectRejected([live, pack], 'do not match', liveRecordCount: 3);
    await expectRejected(
      [live],
      'SHA-256 mismatch',
      damage: (bytes) => Uint8List.fromList(bytes)..last ^= 1,
    );
    await expectRejected(
      [live],
      'size mismatch',
      damage: (bytes) => Uint8List.sublistView(bytes, 1),
    );
    await expectRejected([live, live], 'duplicate manifest page');
    await expectRejected([], 'missing or duplicate manifest page');
    await expectRejected([
      live,
      SnapshotManifestPage.records([_live('a', 1)]),
    ], 'duplicate record id');
    await expectRejected([
      live,
      pack,
      SnapshotManifestPage.packs({
        'f' * 64: [_objectId(2), _objectId(1)],
      }),
    ], 'duplicate pack across pages');
  });

  test('unknown page kinds, fields and versions are rejected', () {
    for (final page in const [
      '{"version":4,"kind":"index","index":[]}',
      '{"version":4,"kind":"records","packs":{}}',
      '{"version":4,"kind":"records","records":[],"extra":1}',
      '{"version":5,"kind":"records","records":[]}',
      '{"kind":"records","records":[]}',
      '[]',
      'not json',
    ]) {
      expect(
        () => SnapshotManifestPage.decode(utf8.encode(page)),
        throwsA(isA<CloudFormatException>()),
        reason: page,
      );
    }
    for (final size in [0, maxCloudManifestBytes + 1]) {
      expect(
        () => SnapshotManifestPageRef(objectId: _objectId(1), size: size),
        _rejected('page size'),
      );
    }
    expect(
      () => SnapshotManifestDocument.decode(
        utf8.encode(
          '{"version":5,"snapshotId":"newer","createdAt":"2026-01-01T00:00:00.000Z","liveRecordCount":0,"pages":[]}',
        ),
      ),
      throwsA(isA<CloudFormatException>()),
    );
    expect(
      () => SnapshotHead(
        version: cloudSyncPagedSchemaVersion + 1,
        snapshotId: 'newer',
        manifestSha256: 'a' * 64,
        updatedAt: DateTime.utc(2026),
      ),
      _rejected('unsupported head version'),
    );
  });
}

Matcher _rejected(String message) => throwsA(
  isA<CloudFormatException>().having(
    (error) => error.message,
    'message',
    contains(message),
  ),
);

String _objectId(int value) => sha256.convert([value]).toString();

SnapshotRecordRef _live(String id, int value) => SnapshotRecordRef(
  recordId: id,
  kind: 'metadata',
  binary: false,
  deleted: false,
  objectId: _objectId(value),
  size: 1,
);

SnapshotRecordRef _deleted(String id, {String? identity}) => SnapshotRecordRef(
  recordId: id,
  kind: 'metadata',
  binary: false,
  deleted: true,
  tombstoneIdentity: identity,
);

/// Manifest that takes exactly [length] bytes as one document.
SnapshotManifest _manifestOfSize(int length) {
  SnapshotManifest build(int padding) => SnapshotManifest(
    snapshotId: 'sized',
    createdAt: DateTime.utc(2026),
    records: [
      for (var index = 10; index < 30; index++)
        _deleted(
          'deleted-$index',
          identity: 'x' * (index == 10 ? padding : 52000),
        ),
      _live('live-a', 1),
      _live('live-b', 2),
    ],
    packs: {
      'f' * 64: [_objectId(1), _objectId(2)],
    },
  );
  return build(1 + length - build(1).encode().length);
}

/// Reads [pages] the way a client reads them from the cloud.
Future<SnapshotManifest> _readPages(
  List<SnapshotManifestPage> pages, {
  int liveRecordCount = 2,
  Uint8List Function(Uint8List bytes)? damage,
}) async {
  final encoded = [for (final page in pages) page.encode()];
  final index = PagedSnapshotManifest(
    snapshotId: 'paged',
    createdAt: DateTime.utc(2026),
    liveRecordCount: liveRecordCount,
    pages: [
      for (final bytes in encoded)
        SnapshotManifestPageRef(
          objectId: sha256.convert(bytes).toString(),
          size: bytes.length,
        ),
    ],
  );
  return SnapshotManifestDocument.decode(index.encode()).resolve(
    (_) async => [
      for (final bytes in encoded) damage == null ? bytes : damage(bytes),
    ],
  );
}
