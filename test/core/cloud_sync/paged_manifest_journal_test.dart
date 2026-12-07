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
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_transfer.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_upload_plan.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_uploader.dart';

import 'coordinator_test_backend.dart';

const _oneMiB = 1024 * 1024;
const _boundarySizes = <int>[
  _oneMiB - 1,
  _oneMiB,
  _oneMiB + 1,
  _oneMiB + 64,
  _oneMiB + 65,
];

void main() {
  test(
    'backend manifest limit matches decoder limit with zero unreadable 64-byte window',
    () {
      expect(maxCloudManifestResponseBytes, _oneMiB);
      expect(maxCloudManifestBytes, _oneMiB);
    },
  );

  test('SnapshotManifest.encode rejects oversized inline manifests symmetrically', () {
    final built = _buildSnapshotWithExactInlineManifestBytes(_oneMiB + 1);
    final manifest = SnapshotManifest(
      snapshotId: 'snapshot-1767225600000000-AAAAAAAAAAA',
      createdAt: built.createdAt,
      records: [
        for (final record in built.snapshot.records.values)
          SnapshotRecordRef(
            recordId: record.id,
            kind: record.kind,
            binary: record.binary,
            deleted: record.deleted,
            objectId: record.payload?.sha256,
            size: record.payload?.length,
          ),
      ]..sort((a, b) => a.recordId.compareTo(b.recordId)),
    );
    expect(manifest.encode, throwsA(isA<CloudFormatException>()));
  });

  for (final targetBytes in _boundarySizes) {
    test(
      'manifest round-trips cleanly at exact logical inline size $targetBytes bytes',
      () async {
        final built = _buildSnapshotWithExactInlineManifestBytes(targetBytes);
        expect(built.inlineEncodedBytes.length, targetBytes);

        final directory = await Directory.systemTemp.createTemp(
          'cloud-sync-manifest-boundary-',
        );
        addTearDown(() => directory.delete(recursive: true));

        final backend = _SizeEnforcingBackend();
        final source = _InMemoryDataSource(built.snapshot);
        final journal = JournalStore(File('${directory.path}/journal.json'));
        final coordinator = SyncCoordinator(
          backend: backend,
          dataSource: source,
          journalStore: journal,
          now: () => built.createdAt,
        );

        final uploaded = await coordinator.uploadLocal();
        final headRead = await backend.readHead();
        expect(headRead, isNotNull);
        final head = SnapshotHead.decode(headRead!.bytes);
        final expectedVersion = targetBytes <= _oneMiB
            ? cloudSyncSchemaVersion
            : cloudSyncPagedSchemaVersion;
        expect(head.version, expectedVersion);

        final manifestRead = await backend.readSnapshotManifest(
          uploaded.snapshotId,
        );
        expect(manifestRead, isNotNull);
        expect(manifestRead!.bytes.length, lessThanOrEqualTo(_oneMiB));
        head.verifyManifest(manifestRead.bytes);
        final decodedRoot = SnapshotManifest.decode(manifestRead.bytes);
        expect(decodedRoot.version, expectedVersion);
        expect(decodedRoot.isPaged, targetBytes > _oneMiB);

        final downloaded =
            await CloudSnapshotTransfer(
              backend: backend,
              dataSource: source,
            ).downloadHead(head, OperationToken(), null);
        expect(downloaded.records, built.snapshot.records);

        final history = await coordinator.history();
        expect(history, hasLength(1));
        expect(history.single.id, uploaded.snapshotId);
        expect(history.single.objectCount, built.snapshot.records.length);
      },
    );
  }

  test(
    'logical manifest > 2 MiB uploads, resumes after restart, downloads, and lists history',
    () async {
      final built = _buildSnapshotWithExactInlineManifestBytes(
        2 * _oneMiB + 128 * 1024,
      );
      expect(built.inlineEncodedBytes.length, greaterThan(2 * _oneMiB));

      final directory = await Directory.systemTemp.createTemp(
        'cloud-sync-manifest-2mib-',
      );
      addTearDown(() => directory.delete(recursive: true));

      final backend = _SizeEnforcingBackend()..loseFirstObjectResponse = true;
      final source = _InMemoryDataSource(built.snapshot);
      final journalFile = File('${directory.path}/journal.json');
      final firstCoordinator = SyncCoordinator(
        backend: backend,
        dataSource: source,
        journalStore: JournalStore(journalFile),
        now: () => built.createdAt,
      );

      // Fail mid-upload, then simulate cold restart with fresh coordinator & journal store.
      await expectLater(
        firstCoordinator.uploadLocal(),
        throwsA(isA<CloudBackendException>()),
      );
      expect(await backend.readHead(), isNull);

      final restartedCoordinator = SyncCoordinator(
        backend: backend,
        dataSource: source,
        journalStore: JournalStore(journalFile),
        now: () => built.createdAt,
      );
      await restartedCoordinator.recoverPending();

      final head = SnapshotHead.decode((await backend.readHead())!.bytes);
      expect(head.version, cloudSyncPagedSchemaVersion);
      final manifestRead = await backend.readSnapshotManifest(head.snapshotId);
      expect(manifestRead!.bytes.length, lessThanOrEqualTo(_oneMiB));
      final root = SnapshotManifest.decode(manifestRead.bytes);
      expect(root.isPaged, isTrue);
      expect(root.pages.length, greaterThanOrEqualTo(3));

      final downloaded =
          await CloudSnapshotTransfer(
            backend: backend,
            dataSource: source,
          ).downloadHead(head, OperationToken(), null);
      expect(downloaded.records, built.snapshot.records);

      final history = await restartedCoordinator.history();
      expect(history.single.objectCount, built.snapshot.records.length);
    },
  );

  for (final targetBytes in _boundarySizes) {
    test(
      'journal round-trips cleanly across restart at exact logical size $targetBytes bytes',
      () async {
        final built = _buildJournalWithExactInlineBytes(targetBytes);
        expect(built.inlineEncodedBytes.length, targetBytes);

        final directory = await Directory.systemTemp.createTemp(
          'cloud-sync-journal-boundary-',
        );
        addTearDown(() => directory.delete(recursive: true));

        final journalFile = File('${directory.path}/journal.json');
        await JournalStore(journalFile).write(built.journal);
        expect(await journalFile.length(), lessThanOrEqualTo(_oneMiB));

        final pagesDir = Directory('${journalFile.path}.pages');
        if (targetBytes > _oneMiB) {
          expect(await pagesDir.exists(), isTrue);
          await for (final entity in pagesDir.list()) {
            if (entity is File) {
              expect(await entity.length(), lessThanOrEqualTo(_oneMiB));
            }
          }
        }

        final restartedReader = JournalStore(journalFile);
        final recovered = await restartedReader.read();
        expect(recovered, isNotNull);
        expect(
          recovered!.completedObjectIds,
          built.journal.completedObjectIds,
        );
        expect(recovered.error, built.journal.error);
        expect(recovered.operationId, built.journal.operationId);
      },
    );
  }

  test(
    'logical journal > 2 MiB round-trips across restart with all files <= 1 MiB',
    () async {
      final built = _buildJournalWithExactInlineBytes(2 * _oneMiB + 128 * 1024);
      expect(built.inlineEncodedBytes.length, greaterThan(2 * _oneMiB));

      final directory = await Directory.systemTemp.createTemp(
        'cloud-sync-journal-2mib-',
      );
      addTearDown(() => directory.delete(recursive: true));

      final journalFile = File('${directory.path}/journal.json');
      final store = JournalStore(journalFile);
      await store.write(built.journal);
      expect(await journalFile.length(), lessThanOrEqualTo(_oneMiB));

      final pagesDir = Directory('${journalFile.path}.pages');
      expect(await pagesDir.exists(), isTrue);
      var pageFiles = 0;
      await for (final entity in pagesDir.list()) {
        if (entity is File) {
          pageFiles++;
          expect(await entity.length(), lessThanOrEqualTo(_oneMiB));
        }
      }
      expect(pageFiles, greaterThanOrEqualTo(3));

      final recovered = await JournalStore(journalFile).read();
      expect(recovered, isNotNull);
      expect(recovered!.version, pagedSyncJournalVersion);
      expect(recovered.completedObjectIds, built.journal.completedObjectIds);

      await store.delete();
      expect(await journalFile.exists(), isFalse);
      expect(await pagesDir.exists(), isFalse);
    },
  );

  test(
    'restart with already-written oversized legacy manifest artifact upgrades safely when unpinned and fails closed when pinned',
    () async {
      for (final targetBytes in <int>[
        _oneMiB + 1,
        _oneMiB + 64,
        _oneMiB + 65,
        2 * _oneMiB + 32 * 1024,
      ]) {
        final built = _buildSnapshotWithExactInlineManifestBytes(targetBytes);
        final directory = await Directory.systemTemp.createTemp(
          'cloud-sync-legacy-oversized-manifest-',
        );
        addTearDown(() => directory.delete(recursive: true));

        // Case A: unpinned (phase = prepared, manifestSha256 == null) -> upgrades to v4 paged!
        final backend = _SizeEnforcingBackend();
        final source = _InMemoryDataSource(built.snapshot);
        const opId = 'op-oversized-legacy';
        const snapshotId = 'snapshot-1767225600000000-AAAAAAAAAAA';
        await source.stage(opId, built.snapshot);
        await source.writeUploadArtifact(
          opId,
          'manifest.json',
          built.inlineEncodedBytes,
        );
        final journalFile = File('${directory.path}/journal.json');
        await JournalStore(journalFile).write(
          SyncJournal(
            operationId: opId,
            operation: JournalOperation.uploadLocal,
            phase: JournalPhase.prepared,
            updatedAt: built.createdAt,
            snapshotId: snapshotId,
            targetFingerprint: await source.stagedFingerprint(opId),
            expectedRevision: null,
            uploadRequired: true,
          ),
        );

        final restarted = SyncCoordinator(
          backend: backend,
          dataSource: source,
          journalStore: JournalStore(journalFile),
          now: () => built.createdAt,
        );
        await restarted.recoverPending();

        final head = SnapshotHead.decode((await backend.readHead())!.bytes);
        expect(head.version, cloudSyncPagedSchemaVersion);
        final downloaded =
            await CloudSnapshotTransfer(
              backend: backend,
              dataSource: source,
            ).downloadHead(head, OperationToken(), null);
        expect(downloaded.records, built.snapshot.records);

        // Case B: already pinned to oversized manifestSha256 -> MUST refuse to publish HEAD!
        final pinnedBackend = _SizeEnforcingBackend();
        final pinnedSource = _InMemoryDataSource(built.snapshot);
        const pinnedOp = 'op-pinned-oversized';
        await pinnedSource.stage(pinnedOp, built.snapshot);
        await pinnedSource.writeUploadArtifact(
          pinnedOp,
          'manifest.json',
          built.inlineEncodedBytes,
        );
        final oversizedSha = hashes.sha256
            .convert(built.inlineEncodedBytes)
            .toString();
        final pinnedJournalFile = File('${directory.path}/pinned-journal.json');
        await JournalStore(pinnedJournalFile).write(
          SyncJournal(
            operationId: pinnedOp,
            operation: JournalOperation.uploadLocal,
            phase: JournalPhase.uploadingManifest,
            updatedAt: built.createdAt,
            snapshotId: snapshotId,
            targetFingerprint: await pinnedSource.stagedFingerprint(pinnedOp),
            expectedRevision: null,
            uploadRequired: true,
            manifestSha256: oversizedSha,
          ),
        );
        final pinnedCoordinator = SyncCoordinator(
          backend: pinnedBackend,
          dataSource: pinnedSource,
          journalStore: JournalStore(pinnedJournalFile),
          now: () => built.createdAt,
        );
        await expectLater(
          pinnedCoordinator.recoverPending(),
          throwsA(isA<CloudFormatException>()),
        );
        expect(await pinnedBackend.readHead(), isNull);
        expect(pinnedBackend.events, isEmpty);
        await pinnedCoordinator.discardPending();
        expect(await JournalStore(pinnedJournalFile).read(), isNull);
      }
    },
  );

  test(
    'restart with already-written oversized legacy v3 journal artifact recovers cleanly and rewrites bounded v4 pages',
    () async {
      for (final targetBytes in <int>[
        _oneMiB + 1,
        _oneMiB + 64,
        _oneMiB + 65,
        2 * _oneMiB + 32 * 1024,
      ]) {
        final built = _buildJournalWithExactInlineBytes(targetBytes);
        final directory = await Directory.systemTemp.createTemp(
          'cloud-sync-legacy-oversized-journal-',
        );
        addTearDown(() => directory.delete(recursive: true));

        final journalFile = File('${directory.path}/journal.json');
        // Write raw oversized legacy v3 journal directly to disk (simulating pre-upgrade crash).
        await journalFile.writeAsBytes(built.inlineEncodedBytes, flush: true);
        expect(await journalFile.length(), targetBytes);

        final store = JournalStore(journalFile);
        final recovered = await store.read();
        expect(recovered, isNotNull);
        expect(recovered!.completedObjectIds, built.journal.completedObjectIds);

        // Next write migrates to bounded v4 paged files <= 1 MiB.
        await store.write(recovered);
        expect(await journalFile.length(), lessThanOrEqualTo(_oneMiB));
        expect(
          (await JournalStore(journalFile).read())!.completedObjectIds,
          built.journal.completedObjectIds,
        );
      }

      // Corrupt oversized non-v3 journal is still rejected.
      final corruptDir = await Directory.systemTemp.createTemp(
        'cloud-sync-corrupt-journal-',
      );
      addTearDown(() => corruptDir.delete(recursive: true));
      final corruptFile = File('${corruptDir.path}/journal.json');
      await corruptFile.writeAsBytes(
        utf8.encode('{"version":4,"junk":"${'x' * (_oneMiB + 100)}"}'),
        flush: true,
      );
      await expectLater(
        JournalStore(corruptFile).read(),
        throwsA(isA<CloudFormatException>()),
      );
    },
  );

  test(
    'older v3 client encountering v4 paged HEAD fails cleanly and leaves namespace intact; new client rejects unsupported future v5 HEAD cleanly',
    () async {
      final built = _buildSnapshotWithExactInlineManifestBytes(_oneMiB + 65);
      final directory = await Directory.systemTemp.createTemp(
        'cloud-sync-version-compat-',
      );
      addTearDown(() => directory.delete(recursive: true));

      final backend = _SizeEnforcingBackend();
      final source = _InMemoryDataSource(built.snapshot);
      final coordinator = SyncCoordinator(
        backend: backend,
        dataSource: source,
        journalStore: JournalStore(File('${directory.path}/journal.json')),
        now: () => built.createdAt,
      );
      await coordinator.uploadLocal();

      final headBefore = Uint8List.fromList(backend.head!.bytes);
      final revisionBefore = backend.head!.revision;
      final objectKeysBefore = backend.objects.keys.toSet();
      final eventsBefore = backend.events.length;

      // Simulate legacy v3-only client HEAD decode rule (versions 2 and 3 only).
      expect(
        () => _decodeLegacyV3HeadOnly(backend.head!.bytes),
        throwsA(
          isA<CloudFormatException>().having(
            (error) => error.message,
            'message',
            contains('unsupported head version'),
          ),
        ),
      );
      expect(backend.head!.bytes, headBefore);
      expect(backend.head!.revision, revisionBefore);
      expect(backend.objects.keys.toSet(), objectKeysBefore);
      expect(backend.events.length, eventsBefore);

      // Simulate new client encountering an unsupported future v5 HEAD.
      final futureHeadBytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode({
            'version': 5,
            'snapshotId': 'future-snap',
            'manifestSha256': 'a' * 64,
            'updatedAt': '2027-01-01T00:00:00.000Z',
          }),
        ),
      );
      backend.head = CloudHeadRead(bytes: futureHeadBytes, revision: 'r-v5');
      final futureEventsBefore = backend.events.length;

      await expectLater(
        coordinator.preview(),
        throwsA(isA<CloudFormatException>()),
      );
      await expectLater(
        coordinator.synchronize(),
        throwsA(isA<CloudFormatException>()),
      );
      expect(backend.head!.bytes, futureHeadBytes);
      expect(backend.head!.revision, 'r-v5');
      expect(backend.events.length, futureEventsBefore);
    },
  );

  test(
    'pre-HEAD validation rejects corrupt proposed HEAD or missing referenced page before HEAD publication',
    () async {
      final built = _buildSnapshotWithExactInlineManifestBytes(_oneMiB + 65);
      final backend = _SizeEnforcingBackend();
      final source = _InMemoryDataSource(built.snapshot);
      const opId = 'op-bad-head';
      const snapshotId = 'snapshot-1767225600000000-AAAAAAAAAAA';
      await source.stage(opId, built.snapshot);

      // Tamper head.json artifact to claim wrong manifest version (3 instead of 4).
      final plan = await SnapshotUploadPlan.prepare(
        dataSource: source,
        snapshot: built.snapshot,
        operationId: opId,
        snapshotId: snapshotId,
        now: () => built.createdAt,
        token: OperationToken(),
      );
      expect(plan.manifestVersion, cloudSyncPagedSchemaVersion);
      final manifestSha = hashes.sha256.convert(plan.manifestBytes).toString();
      await source.writeUploadArtifact(
        opId,
        'head.json',
        SnapshotHead(
          version: cloudSyncSchemaVersion, // wrong version for paged manifest!
          snapshotId: snapshotId,
          manifestSha256: manifestSha,
          updatedAt: built.createdAt,
        ).encode(),
      );

      await expectLater(
        ResumableSnapshotUploader(
          backend: backend,
          dataSource: source,
          now: () => built.createdAt,
        ).resume(
          journal: SyncJournal(
            operationId: opId,
            operation: JournalOperation.uploadLocal,
            phase: JournalPhase.prepared,
            updatedAt: built.createdAt,
            snapshotId: snapshotId,
            targetFingerprint: await source.stagedFingerprint(opId),
            expectedRevision: null,
            uploadRequired: true,
          ),
          snapshot: built.snapshot,
          token: OperationToken(),
          checkpoint: (_) async {},
        ),
        throwsA(isA<CloudFormatException>()),
      );
      expect(await backend.readHead(), isNull);
      expect(backend.events, isNot(contains('head')));
    },
  );

  test(
    'multi-level index paging handles recursive manifest and journal index trees',
    () async {
      final payloadBytes = Uint8List.fromList(const [7]);
      final payloadSha = hashes.sha256.convert(payloadBytes).toString();
      final refs = [
        for (var i = 0; i < 400; i++)
          SnapshotRecordRef(
            recordId: 'item-${i.toString().padLeft(4, '0')}',
            kind: 'resource',
            binary: true,
            deleted: false,
            objectId: payloadSha,
            size: payloadBytes.length,
          ),
      ];
      // Small page budget forces multi-level 'index' pages above 'records' pages.
      final encoded = PagedSnapshotManifestCodec.encodePaged(
        snapshotId: 'deep-paged',
        createdAt: DateTime.utc(2026, 1, 1),
        records: refs,
        maxPageBytes: 2048,
      );
      expect(encoded.rootBytes.length, lessThanOrEqualTo(2048));
      expect(
        encoded.pages.values.every((bytes) => bytes.length <= 2048),
        isTrue,
      );
      final hasIndexPage = encoded.pages.values.any(
        (bytes) =>
            SnapshotManifestPage.decode(bytes, maxBytes: 2048).kind ==
            SnapshotManifestPageKind.pageIndex,
      );
      expect(hasIndexPage, isTrue);

      final assembled = await PagedSnapshotManifestCodec.assembleFromPages(
        root: encoded.root,
        maxPageBytes: 2048,
        loadPage: (ref) async => encoded.pages[ref.objectId]!,
      );
      expect(assembled.records.length, refs.length);
      expect(assembled.liveRecordCount, refs.length);

      // Same recursive index paging for JournalStore with small page budget.
      final directory = await Directory.systemTemp.createTemp(
        'cloud-sync-journal-index-tree-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final journalFile = File('${directory.path}/journal.json');
      final store = JournalStore(journalFile, maxPageBytes: 2048);
      final ids = List<String>.generate(
        600,
        (i) => i.toRadixString(16).padLeft(64, '0'),
      );
      final journal = SyncJournal(
        operationId: 'op-deep',
        operation: JournalOperation.uploadLocal,
        phase: JournalPhase.uploadingObjects,
        updatedAt: DateTime.utc(2026, 1, 1),
        snapshotId: 'snap-deep',
        targetFingerprint: 'a' * 64,
        expectedRevision: null,
        uploadRequired: true,
        completedObjectIds: ids,
      );
      await store.write(journal);
      expect(await journalFile.length(), lessThanOrEqualTo(2048));
      final recovered = await store.read();
      expect(recovered!.completedObjectIds, ids);
    },
  );
}

void _decodeLegacyV3HeadOnly(List<int> bytes) {
  final decoded = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
  final version = decoded['version'];
  if (version != 2 && version != 3) {
    throw const CloudFormatException('unsupported head version');
  }
}

final class _BuiltSnapshot {
  const _BuiltSnapshot({
    required this.snapshot,
    required this.createdAt,
    required this.inlineEncodedBytes,
  });

  final CloudSyncSnapshotData snapshot;
  final DateTime createdAt;
  final List<int> inlineEncodedBytes;
}

_BuiltSnapshot _buildSnapshotWithExactInlineManifestBytes(int targetBytes) {
  final createdAt = DateTime.utc(2026, 1, 1);
  const snapshotId = 'snapshot-1767225600000000-AAAAAAAAAAA';
  final payloadBytes = Uint8List.fromList(const [42]);
  final payloadSha = hashes.sha256.convert(payloadBytes).toString();

  List<int> encodeInline(List<CloudSyncRecord> items) {
    final refs = [
      for (final record in items)
        SnapshotRecordRef(
          recordId: record.id,
          kind: record.kind,
          binary: record.binary,
          deleted: record.deleted,
          objectId: payloadSha,
          size: payloadBytes.length,
        ),
    ];
    return utf8.encode(
      jsonEncode({
        'version': 3,
        'snapshotId': snapshotId,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'records': refs.map((r) => r.toJson()).toList(),
        'packs': const <String, List<String>>{},
      }),
    );
  }

  final sampleRecord = CloudSyncRecord(
    id: 'a000000',
    kind: 'resource',
    binary: true,
    deleted: false,
    bytes: payloadBytes,
  );
  final probeRecord = CloudSyncRecord(
    id: 'z',
    kind: 'resource',
    binary: true,
    deleted: false,
    bytes: payloadBytes,
  );
  final oneRefLen =
      utf8
          .encode(
            jsonEncode(
              SnapshotRecordRef(
                recordId: sampleRecord.id,
                kind: sampleRecord.kind,
                binary: sampleRecord.binary,
                deleted: sampleRecord.deleted,
                objectId: payloadSha,
                size: payloadBytes.length,
              ).toJson(),
            ),
          )
          .length +
      1; // comma
  final baseWithProbe = encodeInline([probeRecord]).length;
  final count = ((targetBytes - baseWithProbe) ~/ oneRefLen).clamp(1, 500000);

  final records = <CloudSyncRecord>[
    for (var i = 0; i < count; i++)
      CloudSyncRecord(
        id: 'a${i.toString().padLeft(6, '0')}',
        kind: 'resource',
        binary: true,
        deleted: false,
        bytes: payloadBytes,
      ),
  ];

  var withProbeLen = encodeInline([...records, probeRecord]).length;
  while (withProbeLen > targetBytes) {
    records.removeLast();
    withProbeLen -= oneRefLen;
  }
  final padLength = targetBytes - withProbeLen;
  assert(padLength >= 0 && padLength <= 65000);
  records.add(
    CloudSyncRecord(
      id: 'z${'x' * padLength}',
      kind: 'resource',
      binary: true,
      deleted: false,
      bytes: payloadBytes,
    ),
  );
  final inlineBytes = encodeInline(records);
  return _BuiltSnapshot(
    snapshot: CloudSyncSnapshotData(records),
    createdAt: createdAt,
    inlineEncodedBytes: inlineBytes,
  );
}

final class _BuiltJournal {
  const _BuiltJournal({
    required this.journal,
    required this.inlineEncodedBytes,
  });

  final SyncJournal journal;
  final List<int> inlineEncodedBytes;
}

_BuiltJournal _buildJournalWithExactInlineBytes(int targetBytes) {
  SyncJournal makeJournal(List<String> ids, String? error) => SyncJournal(
    operationId: 'op-boundary',
    operation: JournalOperation.uploadLocal,
    phase: JournalPhase.uploadingObjects,
    updatedAt: DateTime.utc(2026, 1, 1),
    snapshotId: 'snap-boundary',
    targetFingerprint: 'a' * 64,
    expectedRevision: null,
    uploadRequired: true,
    completedObjectIds: ids,
    error: error,
  );

  List<int> encodeV3(SyncJournal j) => utf8.encode(jsonEncode(j.toJson()));

  final emptyOverhead = encodeV3(makeJournal(const [], '')).length;
  const entryLen = 67; // "<64hex>",
  final count = ((targetBytes - emptyOverhead) ~/ entryLen).clamp(1, 500000);
  final objectIds = List<String>.generate(
    count,
    (index) => index.toRadixString(16).padLeft(64, '0'),
  );

  var currentLen = encodeV3(makeJournal(objectIds, '')).length;
  while (currentLen > targetBytes) {
    objectIds.removeLast();
    currentLen -= entryLen;
  }
  final delta = targetBytes - currentLen;
  assert(delta >= 0);
  final journal = makeJournal(objectIds, 'e' * delta);
  final encoded = encodeV3(journal);
  return _BuiltJournal(journal: journal, inlineEncodedBytes: encoded);
}

class _SizeEnforcingBackend extends CoordinatorTestBackend {
  @override
  Future<CloudCommitResult> putSnapshotManifest(
    String snapshotId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    if (bytes.length > maxCloudManifestResponseBytes) {
      throw const CloudBackendException(
        CloudBackendErrorKind.quota,
        'manifest exceeds backend size limit',
      );
    }
    return super.putSnapshotManifest(
      snapshotId,
      bytes,
      sha256: sha256,
      payloadVerified: payloadVerified,
    );
  }

  @override
  Future<CloudCommitResult> putObject(
    String objectId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    if (bytes.length > maxCloudObjectResponseBytes) {
      throw const CloudBackendException(
        CloudBackendErrorKind.quota,
        'object exceeds backend size limit',
      );
    }
    return super.putObject(
      objectId,
      bytes,
      sha256: sha256,
      payloadVerified: payloadVerified,
    );
  }
}

class _InMemoryDataSource implements CloudSyncDataSource {
  _InMemoryDataSource(this.local);

  CloudSyncSnapshotData local;
  CloudSyncSnapshotData? base;
  final Map<String, CloudSyncSnapshotData> stages = {};
  final Map<String, CloudSyncSnapshotData?> recovery = {};
  final Map<String, CloudSyncSnapshotData?> baseRecovery = {};
  final Map<String, Uint8List> artifacts = {};

  @override
  Future<CloudSyncSnapshotData> captureLocal() async => local;

  @override
  Future<CloudSyncSnapshotData?> readBase() async => base;

  @override
  Future<void> stage(
    String operationId,
    CloudSyncSnapshotData snapshot, {
    CloudSyncSnapshotData? recoveryPoint,
  }) async {
    stages[operationId] = snapshot;
    recovery[operationId] = recoveryPoint;
    baseRecovery[operationId] = base;
  }

  @override
  Future<CloudSyncSnapshotData> readStaged(String operationId) async =>
      stages[operationId]!;

  @override
  Future<String> stagedFingerprint(String operationId) async => 'b' * 64;

  @override
  Future<void> apply(String operationId) async {
    local = stages[operationId]!;
  }

  @override
  Future<void> rollback(String operationId) async =>
      completeOperation(operationId);

  @override
  Future<void> rollbackForRecovery(String operationId) async {
    final point = recovery[operationId];
    if (point != null) local = point;
  }

  @override
  Future<void> restoreBaseForRecovery(String operationId) async {
    base = baseRecovery[operationId];
  }

  @override
  Future<void> saveBase(
    CloudSyncSnapshotData snapshot,
    String snapshotId,
  ) async {
    base = snapshot;
  }

  @override
  Future<void> writeUploadArtifact(
    String operationId,
    String name,
    List<int> bytes,
  ) async {
    artifacts['$operationId/$name'] = Uint8List.fromList(bytes);
  }

  @override
  Future<List<int>?> readUploadArtifact(
    String operationId,
    String name,
  ) async => artifacts['$operationId/$name'];

  @override
  Future<void> deleteUploadArtifact(String operationId, String name) async {
    artifacts.remove('$operationId/$name');
  }

  @override
  Future<void> completeOperation(String operationId) async {
    stages.remove(operationId);
    recovery.remove(operationId);
    baseRecovery.remove(operationId);
    artifacts.removeWhere((key, _) => key.startsWith('$operationId/'));
  }
}
