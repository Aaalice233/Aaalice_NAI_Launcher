import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:crypto/crypto.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/core/cloud_sync/item_batches.dart';
import 'package:nai_launcher/core/cloud_sync/telemetry.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_transfer.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_uploader.dart';
import 'package:nai_launcher/core/cloud_sync/step_progress.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';

import '../../core/cloud_sync/coordinator_test_backend.dart';
import '../../core/cloud_sync/packed_snapshot_contract.dart';
import '../../core/cloud_sync/record_review.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-data-source-');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test(
    'packed download persists original payloads across reconstruction',
    () async {
      final adapter = _Adapter();
      adapter.exported = [
        for (var index = 0; index < 80; index++)
          PortableSyncRecord(
            adapterId: adapter.id,
            id: 'config-$index',
            kind: 'item',
            data: {'value': index},
          ),
      ];
      final registry = CloudSyncDataAdapterRegistry([adapter]);
      final writer = AppCloudSyncDataSource(
        registry: registry,
        root: Directory('${root.path}/writer'),
      );
      final snapshot = await writer.captureLocal();
      final backend = CoordinatorTestBackend();
      await SnapshotUploader(
        backend: backend,
        dataSource: writer,
        now: () => DateTime.utc(2026),
      ).upload(
        journal: uploadJournal(),
        snapshot: snapshot,
        token: OperationToken(),
        checkpoint: (_) async {},
      );
      final head = SnapshotHead.decode((await backend.readHead())!.bytes);
      final manifest =
          SnapshotManifestDocument.decode(
                (await backend.readSnapshotManifest(head.snapshotId))!.bytes,
              )
              as SnapshotManifest;
      expect(manifest.packs, hasLength(1));
      final readerRoot = Directory('${root.path}/reader');
      final reader = AppCloudSyncDataSource(
        registry: registry,
        root: readerRoot,
      );
      final downloaded = await CloudSnapshotTransfer(
        backend: backend,
        dataSource: reader,
      ).downloadHead(head, OperationToken(), null);
      expect(downloaded.records, snapshot.records);
      expect(
        downloaded.records.values.every((record) => record.bytes == null),
        isTrue,
      );
      await reader.saveBase(downloaded, head.snapshotId);
      final rebuilt = AppCloudSyncDataSource(
        registry: registry,
        root: readerRoot,
      );
      final base = (await rebuilt.readBase())!;
      expect(base.records, snapshot.records);
      for (final record in snapshot.records.values) {
        expect(
          await base.records[record.id]!.readBytes(),
          await record.readBytes(),
        );
      }
    },
  );

  test('a paged upload repeated after a restart reaches a reader', () async {
    final backend = CoordinatorTestBackend();
    final kept = PortableSyncRecord(
      adapterId: 'test-adapter',
      id: 'kept',
      kind: 'item',
    );
    final everything = [
      kept,
      for (var index = 0; index < 30; index++)
        PortableSyncRecord(
          adapterId: 'test-adapter',
          id: 'removed-$index',
          kind: 'item',
          data: {'path': '$index'.padRight(30000, '/')},
        ),
    ];
    final writer = _LargeTombstoneAdapter()..exported = everything;
    final reader = _LargeTombstoneAdapter()..exported = everything;
    // A new source per call, so nothing survives in memory.
    SyncCoordinator device(String name, _Adapter adapter) => SyncCoordinator(
      backend: backend,
      dataSource: AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: Directory('${root.path}/$name'),
      ),
      journalStore: JournalStore(File('${root.path}/$name/journal.json')),
    );

    await device('writer', writer).uploadLocal();
    writer.exported = [kept];
    backend.loseFirstObjectResponse = true;
    await expectLater(
      device('writer', writer).uploadLocal(),
      throwsA(isA<CloudBackendException>()),
    );
    await device('writer', writer).uploadLocal();
    expect(
      SnapshotHead.decode(backend.head!.bytes).version,
      cloudSyncPagedSchemaVersion,
    );

    await device('reader', reader).pullEverything();
    expect(reader.applied, hasLength(30));
    expect(reader.applied.every((record) => record.deleted), isTrue);
  });

  test('an oversized draft left on disk by an earlier release is neither '
      'published nor kept', () async {
    final adapter = _Adapter()
      ..exported = [
        _portable('test-adapter', 'asset', [1]),
      ];
    AppCloudSyncDataSource open() => AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
    );
    final interrupted = open();
    await interrupted.stage('interrupted', await interrupted.captureLocal());
    final draft = File('${root.path}/upload/interrupted/manifest.json');
    final draftBytes = Uint8List(maxCloudManifestReadBytes + 1);
    await draft.writeAsBytes(draftBytes);
    final journal = JournalStore(File('${root.path}/journal.json'));
    await journal.write(
      SyncJournal(
        operationId: 'interrupted',
        operation: JournalOperation.uploadLocal,
        phase: JournalPhase.uploadingManifest,
        updatedAt: DateTime.utc(2025),
        snapshotId: 'interrupted',
        targetFingerprint: await interrupted.stagedFingerprint('interrupted'),
        expectedRevision: null,
        uploadRequired: true,
        manifestSha256: sha256.convert(draftBytes).toString(),
      ),
    );

    adapter.exported = [
      _portable('test-adapter', 'asset', [2]),
    ];
    final backend = CoordinatorTestBackend();
    final outcome = await SyncCoordinator(
      backend: backend,
      dataSource: open(),
      journalStore: journal,
    ).uploadLocal();

    expect(
      SnapshotHead.decode(backend.head!.bytes).snapshotId,
      outcome.snapshotId,
    );
    expect(backend.objects, contains(sha256.convert([2]).toString()));
    expect(backend.objects, isNot(contains(sha256.convert([1]).toString())));
    expect(await journal.read(), isNull);
    expect(await draft.parent.exists(), isFalse);
  });

  test('verified remote object revisions survive reconstruction', () async {
    final registry = CloudSyncDataAdapterRegistry([_Adapter()]);
    final first = AppCloudSyncDataSource(registry: registry, root: root);
    final objectId = List.filled(64, 'a').join();

    await first.writeVerifiedCloudObjects({objectId: 'revision-1'});
    final reconstructed = AppCloudSyncDataSource(
      registry: registry,
      root: root,
    );

    expect(await reconstructed.readVerifiedCloudObjects(), {
      objectId: 'revision-1',
    });
  });

  test('records that are only ever added stay known once removed', () async {
    PortableSyncRecord record(String adapterId, String id) =>
        PortableSyncRecord(adapterId: adapterId, id: id, kind: 'item');
    final usage = _AppendOnlyAdapter('usage')
      ..exported = [record('usage', 'kept'), record('usage', 'removed')];
    final notes = _Adapter('notes')..exported = [record('notes', 'note')];
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([usage, notes]),
      root: root,
    );
    await source.saveBase(await source.captureLocal(), 'base');
    usage.exported = [record('usage', 'kept')];

    final snapshot = await source.captureLocal();

    expect(snapshot.records, hasLength(3));
    expect(await source.appendOnlyRecordIds(snapshot), {
      _stableId('usage', 'kept'),
      _stableId('usage', 'removed'),
    });
  });

  test(
    'capture externalizes every resource chunk instead of retaining library',
    () async {
      final adapter = _Adapter();
      var active = 0;
      var maxActive = 0;
      adapter.exported = [
        PortableSyncRecord(
          adapterId: adapter.id,
          id: 'large',
          kind: 'item',
          resource: PortableSyncResource(
            relativePath: 'large.bin',
            length: 10,
            openRead: () async* {
              active++;
              if (active > maxActive) maxActive = active;
              try {
                yield Uint8List.fromList([1, 2, 3, 4, 5]);
                yield Uint8List.fromList([6, 7, 8, 9, 10]);
              } finally {
                active--;
              }
            },
          ),
        ),
      ];
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
        chunkSize: 4,
      );

      final snapshot = await source.captureLocal();
      final resources = snapshot.records.values
          .where((record) => record.kind == 'resource')
          .toList();
      expect(resources, hasLength(3));
      expect(resources.every((record) => record.bytes == null), isTrue);
      expect(resources.every((record) => record.payload != null), isTrue);
      expect(maxActive, 1);
      expect(await resources.last.readBytes(), [9, 10]);
    },
  );

  test(
    'capture reads source once and stage/base publish refs without payload copies',
    () async {
      final adapter = _Adapter();
      var sourceOpens = 0;
      adapter.exported = [
        PortableSyncRecord(
          adapterId: adapter.id,
          id: 'single-pass',
          kind: 'item',
          resource: PortableSyncResource(
            relativePath: 'single-pass.bin',
            length: 4,
            openRead: () {
              sourceOpens++;
              return Stream.value(const [1, 2, 3, 4]);
            },
          ),
        ),
      ];
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
        chunkSize: 2,
      );

      CloudSyncTelemetrySnapshot? metrics;
      late CloudSyncSnapshotData captured;
      await CloudSyncTelemetry.trace(
        'production-single-pass-capture',
        () async {
          captured = await source.captureLocal();
          await source.stage(
            'single-pass-op',
            captured,
            recoveryPoint: captured,
          );
          await source.saveBase(captured, 'single-pass-base');
        },
        onComplete: (value) => metrics = value,
      );

      expect(sourceOpens, 1);
      expect(
        metrics!.hashPasses,
        captured.records.values
            .where((record) => record.payload != null)
            .length,
      );
      expect(adapter.exportCalls, 1);
      expect(
        Directory('${root.path}/staging/single-pass-op')
            .listSync(recursive: true)
            .whereType<File>()
            .any((file) => file.path.endsWith('.payload')),
        isFalse,
      );
      for (final directory in [
        Directory('${root.path}/staging/single-pass-op'),
        Directory('${root.path}/recovery/single-pass-op'),
        Directory('${root.path}/base'),
      ]) {
        final refs = directory
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('.ref'))
            .toList();
        expect(refs, hasLength(1));
        final ready = directory
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => file.path.endsWith('READY'))
            .toList();
        expect(ready, hasLength(1));
      }
    },
  );

  List<PortableSyncRecord> records(int count) => [
    for (var index = 0; index < count; index++)
      PortableSyncRecord(
        adapterId: 'test-adapter',
        id: 'record-$index',
        kind: 'item',
        data: {'value': index},
      ),
  ];

  test('a capture that was stopped halfway can be started over', () async {
    final adapter = _Adapter()..exported = records(maxBatchItems * 2);
    AppCloudSyncDataSource open() => AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
    );
    final blobs = Directory('${root.path}/blobs');
    final token = OperationToken();
    await expectLater(
      token.runInScope(
        () => StepProgress.listen((_) => token.cancel(), open().captureLocal),
      ),
      throwsA(isA<OperationCancelledException>()),
    );
    expect(blobs.listSync(), hasLength(maxBatchItems));
    // A killed process also leaves the file it was writing.
    File(
      '${root.path}/blob-temporary/unfinished',
    ).writeAsBytesSync(const [123]);

    final snapshot = await open().captureLocal();

    expect(blobs.listSync(), hasLength(maxBatchItems * 2));
    final values = await Future.wait([
      for (final record in snapshot.records.values)
        record.readBytes().then(
          (bytes) => (jsonDecode(utf8.decode(bytes!)) as Map)['data'],
        ),
    ]);
    expect(values, [for (final record in adapter.exported) record.data]);
  });

  test('few files of a library are open at the same time', () async {
    var open = 0;
    var mostOpen = 0;
    Stream<List<int>> read(int index) async* {
      mostOpen = max(mostOpen, ++open);
      await Future<void>.delayed(const Duration(milliseconds: 1));
      yield [index];
      open--;
    }

    final adapter = _Adapter()
      ..exported = [
        for (var index = 0; index < 100; index++)
          PortableSyncRecord(
            adapterId: 'test-adapter',
            id: 'file-$index',
            kind: 'item',
            resource: PortableSyncResource(
              relativePath: '$index.bin',
              length: 1,
              openRead: () => read(index),
            ),
          ),
      ];
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
    );

    await source.captureLocal();

    expect(mostOpen, inInclusiveRange(2, 16));
  });

  test('the count goes on from one type to the next', () async {
    final small = _Adapter('small')
      ..exported = [
        _portable('small', 'one', [1]),
        _portable('small', 'two', [2]),
      ];
    final large = _Adapter()..exported = records(maxBatchItems + 3);
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([small, large]),
      root: root,
    );
    final counts = <int>[];

    await StepProgress.listen(counts.add, source.captureLocal);

    expect(counts, [2, maxBatchItems + 2, maxBatchItems + 5]);
  });

  test('metadata that is no JSON counts as a damaged backup', () async {
    final codec = PortableRecordCodec(stableId: (_, _) => 'record');

    await expectLater(
      codec.decode(
        CloudSyncSnapshotData([
          CloudSyncRecord(
            id: 'record',
            kind: 'metadata',
            binary: false,
            deleted: false,
            bytes: utf8.encode('{"version":2'),
          ),
        ]),
      ),
      throwsA(isA<CloudFormatException>()),
    );
  });

  test('failed blob validation cannot publish a READY descriptor', () async {
    final adapter = _Adapter()
      ..exported = [
        _portable('test-adapter', 'asset', [1, 2, 3]),
      ];
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
      chunkSize: 2,
    );
    final captured = await source.captureLocal();
    await Directory(
      '${root.path}/blobs',
    ).list().first.then((entity) => (entity as File).delete());

    await expectLater(
      source.stage('failed-stage', captured, recoveryPoint: captured),
      throwsA(isA<CloudFormatException>()),
    );
    expect(
      await Directory('${root.path}/staging/failed-stage/refs').exists(),
      isFalse,
    );
  });

  test(
    'downloaded tombstone carries identity without a local common base',
    () async {
      final adapter = _Adapter()
        ..exported = [
          PortableSyncRecord(
            adapterId: 'test-adapter',
            id: 'gone',
            kind: 'item',
          ),
        ];
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
      );
      final tombstone = PortableSyncRecord(
        adapterId: adapter.id,
        id: 'gone',
        kind: 'item',
        deleted: true,
      );
      final remote = CloudSyncSnapshotData([
        CloudSyncRecord(
          id: _stableId(adapter.id, 'gone'),
          kind: 'metadata',
          binary: false,
          deleted: true,
          tombstoneIdentity: PortableRecordCodec.tombstoneIdentity(tombstone),
        ),
      ]);

      final binaryTombstone = CloudSyncSnapshotData([
        CloudSyncRecord(
          id: _stableId(adapter.id, 'gone'),
          kind: 'metadata',
          binary: true,
          deleted: true,
          tombstoneIdentity: PortableRecordCodec.tombstoneIdentity(tombstone),
        ),
      ]);
      await expectLater(
        source.stage('invalid-tombstone', binaryTombstone),
        throwsA(isA<CloudFormatException>()),
      );

      final recovery = await source.buildRecoveryPoint(
        local: await source.captureLocal(),
        target: remote,
      );
      await source.stage('download-op', remote, recoveryPoint: recovery);
      await source.apply('download-op');

      expect(adapter.applied, hasLength(1));
      expect(adapter.applied.single.adapterId, adapter.id);
      expect(adapter.applied.single.id, 'gone');
      expect(adapter.applied.single.deleted, isTrue);
    },
  );

  test('recovery tombstones bound large newly introduced metadata', () async {
    final adapter = _Adapter();
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
    );
    final metadata = utf8.encode(
      jsonEncode({
        'version': 2,
        'adapterId': adapter.id,
        'portableId': 'new-local-record',
        'kind': 'item',
        'data': <String, Object?>{'large': 'x' * 70000},
        'deleted': false,
        'resource': null,
      }),
    );
    final metadataBytes = Uint8List.fromList(metadata);
    final metadataSha = sha256.convert(metadataBytes).toString();
    final target = CloudSyncSnapshotData([
      CloudSyncRecord(
        id: _stableId(adapter.id, 'new-local-record'),
        kind: 'metadata',
        binary: false,
        deleted: false,
        payload: await source.materializeRemotePayload(
          metadataBytes,
          expectedLength: metadataBytes.length,
          expectedSha256: metadataSha,
        ),
      ),
    ]);
    final recovery = await source.buildRecoveryPoint(
      local: await source.captureLocal(),
      target: target,
    );

    await source.stage('partial-apply', target, recoveryPoint: recovery);
    await source.rollbackForRecovery('partial-apply');

    expect(adapter.applied, hasLength(1));
    expect(adapter.applied.single.id, 'new-local-record');
    expect(adapter.applied.single.deleted, isTrue);
    expect(adapter.applied.single.data, isEmpty);
  });

  test('local data that cannot be read gets its recovery point back', () async {
    final adapter = _Adapter()
      ..exported = [
        _portable('test-adapter', 'record', [1]),
      ];
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
    );
    final recovery = await source.captureLocal();
    adapter.exported = [
      _portable('test-adapter', 'record', [2]),
    ];
    final target = await source.captureLocal();
    await source.stage('unreadable', target, recoveryPoint: recovery);
    adapter.exportError = const PathAccessException(
      'note.json',
      OSError('used by another program', 32),
    );
    await expectLater(
      source.rollbackForRecovery('unreadable', keepEdits: true),
      throwsA(isA<PathAccessException>()),
    );
    expect(adapter.applied, isEmpty);

    adapter.exportError = const FileSystemException('half-written file');
    await source.rollbackForRecovery('unreadable', keepEdits: true);

    expect(adapter.applied.single.data, {'revision': 1});
  });

  test('cancelling a rollback does not undo later edits', () async {
    final adapter = _Adapter()
      ..exported = [
        _portable('test-adapter', 'record', [1]),
      ];
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
    );
    final recovery = await source.captureLocal();
    adapter.exported = [
      _portable('test-adapter', 'record', [2]),
    ];
    final target = await source.captureLocal();
    await source.stage('cancelled', target, recoveryPoint: recovery);
    adapter.exported = [
      _portable('test-adapter', 'record', [3]),
    ];
    final token = OperationToken();
    adapter.whileExporting = () {
      token.cancel();
      OperationToken.current?.throwIfCancelled();
    };

    await token.runInScope(
      () => source.rollbackForRecovery('cancelled', keepEdits: true),
    );

    expect(token.isCancelled, isTrue);
    expect(adapter.applied, isEmpty);
  });

  for (final (name, resource) in [('files', true), ('data only', false)]) {
    test('items with $name that are gone after a crash', () async {
      PortableSyncRecord version(int number) => resource
          ? _portable('test-adapter', 'record', [number])
          : PortableSyncRecord(
              adapterId: 'test-adapter',
              id: 'record',
              kind: 'item',
              data: {'revision': number},
            );
      final adapter = _Adapter()..exported = [version(1)];
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
      );
      final recovery = await source.captureLocal();
      adapter.exported = [version(2)];
      final target = await source.captureLocal();
      await source.stage('gone', target, recoveryPoint: recovery);
      adapter.exported = [];

      await source.rollbackForRecovery('gone', keepEdits: true);

      // Without a file only the user can have removed it.
      expect(
        [for (final record in adapter.applied) record.data],
        [
          if (resource) {'revision': 1},
        ],
      );
    });
  }

  test('corrupt staged ref cannot block durable recovery rollback', () async {
    final adapter = _Adapter();
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
    );
    final recovery = await source.captureLocal();
    final target = await source.captureLocal();
    await source.stage('corrupt-ref', target, recoveryPoint: recovery);
    final ref = Directory('${root.path}/staging/corrupt-ref/refs')
        .listSync()
        .whereType<File>()
        .singleWhere((file) => file.path.endsWith('.ref'));
    await ref.writeAsString('{broken', flush: true);

    await source.rollbackForRecovery('corrupt-ref');

    expect(adapter.applied, isEmpty);
  });

  test('resource chunks cannot exceed the plain object payload budget', () {
    final adapter = _Adapter();

    expect(
      () => AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
        chunkSize: maxCloudRecordPayloadBytes + 1,
      ),
      throwsArgumentError,
    );
  });

  test(
    'remote adapters outside local scope remain opaque and are not applied',
    () async {
      final remoteAdapter = _Adapter('remote-adapter')
        ..exported = [
          _portable('remote-adapter', 'remote', [1, 2, 3]),
        ];
      final remoteSource = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([remoteAdapter]),
        root: Directory('${root.path}/remote'),
        chunkSize: 2,
      );
      final remoteCapture = await remoteSource.captureLocal();
      final localAdapter = _Adapter('local-adapter');
      final localSource = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([localAdapter]),
        root: Directory('${root.path}/local'),
        chunkSize: 2,
      );
      final remote = CloudSyncSnapshotData(
        await Future.wait(
          remoteCapture.records.values.map(
            (record) => _materializeRecord(localSource, record),
          ),
        ),
      );

      final recovery = await localSource.buildRecoveryPoint(
        local: await localSource.captureLocal(),
        target: remote,
      );
      await localSource.stage('remote-range', remote, recoveryPoint: recovery);
      await localSource.apply('remote-range');
      await localSource.rollbackForRecovery('remote-range');
      await localSource.saveBase(remote, 'snapshot');
      final next = await localSource.captureLocal();

      expect(localAdapter.applied, isEmpty);
      expect(next.records.keys, unorderedEquals(remote.records.keys));
      expect(next.records.values.every((record) => !record.deleted), isTrue);
    },
  );

  test(
    'deselecting a known adapter tombstones it while unknown adapters stay opaque',
    () async {
      final retained = _Adapter('retained')
        ..exported = [
          _portable('retained', 'one', [1, 2]),
        ];
      final removed = _Adapter('removed')
        ..exported = [
          _portable('removed', 'two', [3, 4]),
        ];
      final initial = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([retained, removed]),
        root: root,
        chunkSize: 2,
      );
      final base = await initial.captureLocal();
      await initial.saveBase(base, 'base');
      retained.exported = [];
      final narrowed = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry(
          [retained, removed],
          activeAdapterIds: {'retained'},
        ),
        root: root,
        chunkSize: 2,
      );

      final captured = await narrowed.captureLocal();
      final decoded = await const PortableRecordCodec(
        stableId: _stableId,
      ).decode(captured);

      expect(
        decoded.records.values
            .singleWhere(
              (record) => record.adapterId == 'retained' && record.id == 'one',
            )
            .deleted,
        isTrue,
      );
      expect(decoded.records[_stableId('removed', 'two')]!.deleted, isTrue);
      expect(decoded.metadataChunks[_stableId('removed', 'two')], isEmpty);
    },
  );

  test(
    'strict metadata rejection occurs before staging or adapter mutation',
    () async {
      final adapter = _Adapter()
        ..exported = [
          _portable('test-adapter', 'bad', [1]),
        ];
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
      );
      final valid = await source.captureLocal();
      final metadata = valid.records.values.singleWhere(
        (record) => record.kind == 'metadata',
      );
      final document =
          jsonDecode(utf8.decode((await metadata.readBytes())!))
              as Map<String, dynamic>;
      final resource = document['resource'] as Map<String, dynamic>;
      final invalidDocuments = <Map<String, dynamic>>[
        {
          ...document,
          'resource': {...resource, 'path': '../escape.bin'},
        },
        {...document, 'unexpected': true},
        {
          ...document,
          'resource': {...resource, 'length': '1'},
        },
        {
          ...document,
          'resource': {
            ...resource,
            'chunks': ['${metadata.id}.c0', '${metadata.id}.c0'],
          },
        },
      ];
      for (var index = 0; index < invalidDocuments.length; index++) {
        await expectLater(
          source.stage(
            'malformed-$index',
            _replaceMetadata(valid, metadata, invalidDocuments[index]),
          ),
          throwsA(isA<CloudFormatException>()),
        );
      }
      final mismatchedMetadata = CloudSyncSnapshotData([
        for (final record in valid.records.values)
          if (record.id == metadata.id)
            CloudSyncRecord(
              id: record.id,
              kind: record.kind,
              binary: !record.binary,
              deleted: false,
              payload: record.payload,
            )
          else
            record,
      ]);
      await expectLater(
        source.stage('mismatched-metadata', mismatchedMetadata),
        throwsA(isA<CloudFormatException>()),
      );
      final resourceChunk = valid.records.values.singleWhere(
        (record) => record.kind == 'resource',
      );
      final nonBinaryResource = CloudSyncSnapshotData([
        for (final record in valid.records.values)
          if (record.id == resourceChunk.id)
            CloudSyncRecord(
              id: record.id,
              kind: record.kind,
              binary: false,
              deleted: false,
              payload: record.payload,
            )
          else
            record,
      ]);
      await expectLater(
        source.stage('non-binary-resource', nonBinaryResource),
        throwsA(isA<CloudFormatException>()),
      );
      final orphan = CloudSyncSnapshotData([
        ...valid.records.values,
        CloudSyncRecord(
          id: 'orphan',
          kind: 'resource',
          binary: true,
          deleted: false,
          bytes: Uint8List.fromList([9]),
        ),
      ]);
      await expectLater(
        source.stage('orphan', orphan),
        throwsA(isA<CloudFormatException>()),
      );
      expect(adapter.applied, isEmpty);
      expect(await Directory('${root.path}/staging').exists(), isFalse);
    },
  );

  test(
    'keepBoth copies metadata and every resource chunk as one record',
    () async {
      final adapter = _Adapter();
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
        chunkSize: 2,
      );
      adapter.exported = [
        _portable(adapter.id, 'asset', [1, 1, 1]),
      ];
      final base = await source.captureLocal();
      adapter.exported = [
        _portable(adapter.id, 'asset', [2, 2, 2]),
      ];
      final local = await source.captureLocal();
      adapter.exported = [
        _portable(adapter.id, 'asset', [3, 3, 3]),
      ];
      final remote = await source.captureLocal();

      final merged = await const CloudRecordMerger().merge(
        base: base,
        local: local,
        remote: remote,
        resolve: (_) => ConflictChoice.keepBoth,
        conflictCopier: source,
      );
      final decoded = await const PortableRecordCodec(
        stableId: _stableId,
      ).decode(merged.snapshot);

      expect(merged.conflicts, isEmpty);
      expect(decoded.records, hasLength(2));
      expect(
        decoded.records.values.map((record) => record.id).toSet(),
        hasLength(2),
      );
      expect(
        decoded.records.values
            .map((record) => record.resource!.relativePath)
            .toSet(),
        hasLength(2),
      );
      expect(
        decoded.metadataChunks.values.expand((ids) => ids).toSet(),
        hasLength(4),
      );
      await source.stage('keep-both', merged.snapshot);
      await source.apply('keep-both');
      expect(adapter.applied, hasLength(2));
      expect(
        await Future.wait(
          adapter.applied.map((record) => _readAll(record.resource!)),
        ),
        containsAll(<List<int>>[
          [2, 2, 2],
          [3, 3, 3],
        ]),
      );
    },
  );

  test(
    'propagated resource deletion leaves only its metadata tombstone',
    () async {
      final adapter = _Adapter();
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
        chunkSize: 2,
      );
      adapter.exported = [
        _portable(adapter.id, 'asset', [1, 2, 3]),
      ];
      final base = await source.captureLocal();
      await source.saveBase(base, 'base');
      adapter.exported = [];
      final local = await source.captureLocal();

      final merged = await const CloudRecordMerger().merge(
        base: base,
        local: local,
        remote: base,
        conflictCopier: source,
      );
      final decoded = await const PortableRecordCodec(
        stableId: _stableId,
      ).decode(merged.snapshot);

      expect(merged.snapshot.records.values, hasLength(1));
      expect(decoded.records.values.single.deleted, isTrue);
      expect(decoded.metadataChunks.values.single, isEmpty);
    },
  );

  test(
    'staged target survives data source reconstruction and cleanup',
    () async {
      final adapter = _Adapter()
        ..exported = [
          _portable('test-adapter', 'asset', [1, 2, 3, 4]),
        ];
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
        chunkSize: 2,
      );
      final target = await source.captureLocal();
      await source.stage('durable-op', target);
      final fingerprint = await source.stagedFingerprint('durable-op');

      final rebuilt = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
        chunkSize: 2,
      );
      final recovered = await rebuilt.readStaged('durable-op');
      expect(await rebuilt.stagedFingerprint('durable-op'), fingerprint);
      expect(recovered.records.keys, unorderedEquals(target.records.keys));

      final applying = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
        chunkSize: 2,
      );
      CloudSyncTelemetrySnapshot? applyMetrics;
      await CloudSyncTelemetry.trace(
        'durable-apply-test',
        () => applying.apply('durable-op'),
        onComplete: (value) => applyMetrics = value,
      );
      expect(
        applyMetrics!.payloadReads,
        target.records.values
            .where((record) => record.kind == 'metadata')
            .length,
      );
      expect(
        applyMetrics!.hashPasses,
        target.records.values.where((record) => record.payload != null).length,
      );

      expect(
        await Directory('${root.path}/upload/durable-op').exists(),
        isTrue,
      );
      await applying.completeOperation('durable-op', appliesLocally: true);
      expect(
        await Directory('${root.path}/staging/durable-op').exists(),
        isFalse,
      );
      expect(
        await Directory('${root.path}/recovery/durable-op').exists(),
        isFalse,
      );
      expect(
        await Directory('${root.path}/upload/durable-op').exists(),
        isFalse,
      );
    },
  );

  test(
    'sync and restore previews survive data source reconstruction',
    () async {
      final adapter = _Adapter()
        ..exported = [
          _portable('test-adapter', 'asset', [1, 2, 3]),
        ];
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
        chunkSize: 2,
      );
      final snapshot = await source.captureLocal();
      final head = SnapshotHead(
        snapshotId: 'snapshot-1',
        manifestSha256: List.filled(64, 'a').join(),
        updatedAt: DateTime.utc(2026),
      );
      await source.saveSyncPreview(
        CloudSyncPreparedPreview(
          local: snapshot,
          base: const CloudSyncSnapshotData.empty(),
          remoteRevision: 'revision-1',
          remoteHead: head,
          remote: snapshot,
        ),
      );
      await source.saveRestorePreview(
        'snapshot-1',
        CloudSyncPreparedRestore(
          local: snapshot,
          target: snapshot,
          remoteRevision: 'remote-revision',
        ),
      );

      final rebuilt = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
        chunkSize: 2,
      );
      final syncPreview = await rebuilt.readSyncPreview();
      final restorePreview = await rebuilt.readRestorePreview('snapshot-1');

      expect(syncPreview!.remoteRevision, 'revision-1');
      expect(syncPreview.remoteHead!.snapshotId, 'snapshot-1');
      expect(
        syncPreview.local.records.keys,
        unorderedEquals(snapshot.records.keys),
      );
      expect(
        restorePreview!.target.records.keys,
        unorderedEquals(snapshot.records.keys),
      );

      await rebuilt.deleteSyncPreview();
      await rebuilt.deleteRestorePreviews();
      expect(await rebuilt.readSyncPreview(), isNull);
      expect(await rebuilt.readRestorePreview('snapshot-1'), isNull);
    },
  );

  test('new previews replace damaged ones', () async {
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([_Adapter()]),
      root: root,
    );
    final snapshot = await source.captureLocal();
    Future<void> save(String revision) async {
      await source.saveSyncPreview(
        CloudSyncPreparedPreview(
          local: snapshot,
          base: snapshot,
          remoteRevision: revision,
          remoteHead: null,
          remote: null,
        ),
      );
      await source.saveRestorePreview(
        'snapshot',
        CloudSyncPreparedRestore(
          local: snapshot,
          target: snapshot,
          remoteRevision: revision,
        ),
      );
    }

    await save('old');
    for (final path in ['sync', 'restore/snapshot']) {
      File('${root.path}/previews/$path/preview.json').writeAsStringSync('{');
    }
    await save('new');

    final merge = await source.readSyncPreview();
    final restore = await source.readRestorePreview('snapshot');
    expect(merge!.remoteRevision, 'new');
    expect(restore!.remoteRevision, 'new');
  });

  test(
    'startup GC preserves blobs referenced only by a durable preview',
    () async {
      final registry = CloudSyncDataAdapterRegistry([_Adapter()]);
      final source = AppCloudSyncDataSource(registry: registry, root: root);
      const bytes = [9, 8, 7];
      final payload = await source.materializeRemotePayload(
        bytes,
        expectedLength: bytes.length,
        expectedSha256: sha256.convert(bytes).toString(),
      );
      final remote = CloudSyncSnapshotData([
        CloudSyncRecord(
          id: 'remote-only',
          kind: 'resource',
          binary: true,
          deleted: false,
          payload: payload,
        ),
      ]);
      await source.saveSyncPreview(
        CloudSyncPreparedPreview(
          local: const CloudSyncSnapshotData.empty(),
          base: const CloudSyncSnapshotData.empty(),
          remoteRevision: 'revision',
          remoteHead: SnapshotHead(
            snapshotId: 'remote-snapshot',
            manifestSha256: List.filled(64, 'a').join(),
            updatedAt: DateTime.utc(2026),
          ),
          remote: remote,
        ),
      );
      final blob = File('${root.path}/blobs/${payload.sha256}');
      await blob.setLastModified(
        DateTime.now().toUtc().subtract(const Duration(days: 8)),
      );

      final rebuilt = AppCloudSyncDataSource(registry: registry, root: root);
      await rebuilt.captureLocal();
      final preview = await rebuilt.readSyncPreview();

      expect(await preview!.remote!.records['remote-only']!.readBytes(), [
        9,
        8,
        7,
      ]);
    },
  );

  test(
    'base recovery survives a crash after publishing the replacement base',
    () async {
      final adapter = _Adapter()
        ..exported = [
          _portable('test-adapter', 'asset', [1]),
        ];
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
      );
      final previous = await source.captureLocal();
      await source.saveBase(previous, 'previous-base');
      adapter.exported = [
        _portable('test-adapter', 'asset', [2]),
      ];
      final target = await source.captureLocal();
      adapter.exported = [
        _portable('test-adapter', 'asset', [1]),
      ];
      await source.stage(
        'base-publication-crash',
        target,
        recoveryPoint: previous,
      );
      await source.apply('base-publication-crash');
      await source.saveBase(target, 'replacement-base');

      final rebuilt = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
      );
      await rebuilt.rollbackForRecovery('base-publication-crash');
      await rebuilt.restoreBaseForRecovery('base-publication-crash');

      final restoredBase = await rebuilt.readBase();
      expect(
        restoredBase!.records.keys,
        unorderedEquals(previous.records.keys),
      );
      for (final entry in previous.records.entries) {
        expect(restoredBase.records[entry.key], entry.value);
      }
      expect(await adapter.applied.last.resource!.openRead().single, [1]);
      await rebuilt.completeOperation(
        'base-publication-crash',
        appliesLocally: true,
      );
      expect(
        await Directory(
          '${root.path}/base-recovery/base-publication-crash',
        ).exists(),
        isFalse,
      );
    },
  );

  test('same-size blob corruption is rejected after reconstruction', () async {
    final adapter = _Adapter()
      ..exported = [
        _portable('test-adapter', 'asset', [1, 2, 3]),
      ];
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
      chunkSize: 2,
    );
    await source.stage('truncated-op', await source.captureLocal());
    final blobs = Directory(
      '${root.path}/blobs',
    ).listSync().whereType<File>().toList();
    final resourceBlob = blobs.singleWhere((blob) => blob.lengthSync() == 2);
    final original = await resourceBlob.readAsBytes();
    original[0] ^= 0xff;
    await resourceBlob.writeAsBytes(original, flush: true);
    final rebuilt = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
      chunkSize: 2,
    );

    await expectLater(
      rebuilt.readStaged('truncated-op'),
      throwsA(isA<CloudDamagedLocalStateException>()),
    );
    expect(adapter.applied, isEmpty);
  });

  test(
    'startup maintenance removes expired orphan and temporary blobs',
    () async {
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([_Adapter()]),
        root: root,
      );
      final bytes = Uint8List.fromList([9, 8, 7]);
      final digest = sha256.convert(bytes).toString();
      await source.materializeRemotePayload(
        bytes,
        expectedLength: bytes.length,
        expectedSha256: digest,
      );
      final old = DateTime.now().subtract(const Duration(days: 8));
      final orphan = File('${root.path}/blobs/$digest');
      await orphan.setLastModified(old);
      final temporary = File('${root.path}/blob-temporary/interrupted');
      await temporary.parent.create(recursive: true);
      await temporary.writeAsBytes([1]);
      await temporary.setLastModified(old);

      final rebuilt = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([_Adapter()]),
        root: root,
      );
      await rebuilt.captureLocal();

      expect(await orphan.exists(), isFalse);
      expect(await temporary.exists(), isFalse);
    },
  );

  test('startup maintenance is repeated after it failed', () async {
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([_Adapter()]),
      root: root,
    );
    final damaged = Directory('${root.path}/base');
    await File('${damaged.path}/refs/1.ref').create(recursive: true);
    await expectLater(source.captureLocal(), throwsA(anything));
    await damaged.delete(recursive: true);

    await expectLater(source.captureLocal(), completes);
  });

  test(
    'startup maintenance never removes a blob reused for a download',
    () async {
      final registry = CloudSyncDataAdapterRegistry([_Adapter()]);
      const bytes = [9, 8, 7];
      final digest = sha256.convert(bytes).toString();
      await AppCloudSyncDataSource(
        registry: registry,
        root: root,
      ).materializeRemotePayload(
        bytes,
        expectedLength: bytes.length,
        expectedSha256: digest,
      );
      await File(
        '${root.path}/blobs/$digest',
      ).setLastModified(DateTime.now().subtract(const Duration(days: 8)));

      final rebuilt = AppCloudSyncDataSource(registry: registry, root: root);
      final reused = await rebuilt.resolveLocalPayload(
        expectedLength: bytes.length,
        expectedSha256: digest,
      );
      await rebuilt.captureLocal();

      // Without a reusable copy the caller downloads the object again.
      expect(await reused?.readBytes() ?? bytes, bytes);
    },
  );

  test(
    'apply skips unchanged live records and sends only changed records',
    () async {
      final adapter = _Adapter();
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
      );
      adapter.exported = [
        _portable(adapter.id, 'unchanged', [1]),
        _portable(adapter.id, 'changed', [2]),
      ];
      final local = await source.captureLocal();
      final equivalentTarget = await source.captureLocal();

      await source.stage(
        'unchanged-op',
        equivalentTarget,
        recoveryPoint: local,
      );
      await source.apply('unchanged-op');
      expect(adapter.applyCalls, 0);

      adapter.exported = [
        _portable(adapter.id, 'unchanged', [1]),
        _portable(adapter.id, 'changed', [3]),
      ];
      final target = await source.captureLocal();
      adapter.exported = [
        _portable(adapter.id, 'unchanged', [1]),
        _portable(adapter.id, 'changed', [2]),
      ];
      await source.stage('changed-op', target, recoveryPoint: local);
      await source.apply('changed-op');

      expect(adapter.applyCalls, 1);
      expect(adapter.applied.map((record) => record.id), ['changed']);
    },
  );

  group('changesBetween', () {
    // Unlike _portable, whose metadata names the content.
    PortableSyncRecord file(String id, List<int> bytes) => PortableSyncRecord(
      adapterId: 'test-adapter',
      id: id,
      kind: 'item',
      resource: PortableSyncResource(
        relativePath: 'files/$id',
        length: bytes.length,
        openRead: () => Stream.value(bytes),
      ),
    );

    Map<String, String> summary(List<PortableRecordChange> changes) => {
      for (final change in changes)
        change.after.id: change.after.deleted
            ? 'deleted'
            : change.before == null
            ? 'added'
            : 'changed',
    };

    test('pairs both states of every record that differs', () async {
      final adapter = _Adapter();
      final hidden = _Adapter('hidden-adapter');
      final everything = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter, hidden]),
        root: root,
        chunkSize: 2,
      );
      adapter.exported = [
        file('same', [1, 1, 1]),
        file('same-size', [1, 1, 1]),
        file('grown', [1]),
        file('gone', [1]),
      ];
      final before = await everything.captureLocal();
      adapter.exported = [
        file('same', [1, 1, 1]),
        file('same-size', [1, 1, 2]),
        file('grown', [1, 1]),
        file('new', [1]),
      ];
      hidden.exported = [
        _portable(hidden.id, 'hidden', [1]),
      ];
      final after = await everything.captureLocal();
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry(
          [adapter, hidden],
          activeAdapterIds: {adapter.id},
        ),
        root: root,
        chunkSize: 2,
      );

      final changes = await source.changesBetween(before, after);

      expect(summary(changes), {
        'same-size': 'changed',
        'grown': 'changed',
        'new': 'added',
        'gone': 'deleted',
      });
      final edited = changes.singleWhere(
        (change) => change.after.id == 'same-size',
      );
      expect(edited.recordId, _stableId(adapter.id, 'same-size'));
      expect(await _readAll(edited.before!.resource!), [1, 1, 1]);
      expect(await _readAll(edited.after.resource!), [1, 1, 2]);
      expect(summary(await source.changesBetween(after, before)), {
        'same-size': 'changed',
        'grown': 'changed',
        'new': 'deleted',
        'gone': 'added',
      });
    });

    test('drops deletions of records that were already missing', () async {
      final adapter = _Adapter();
      final source = AppCloudSyncDataSource(
        registry: CloudSyncDataAdapterRegistry([adapter]),
        root: root,
      );
      final empty = await source.captureLocal();
      adapter.exported = [
        file('gone', [1]),
      ];
      final tombstones = await source.buildRecoveryPoint(
        local: empty,
        target: await source.captureLocal(),
      );

      expect(await source.changesBetween(empty, tombstones), isEmpty);
      expect(await source.changesBetween(tombstones, tombstones), isEmpty);
      expect(summary(await source.changesBetween(null, tombstones)), {
        'gone': 'deleted',
      });
    });
  });

  test('apply deletes a live baseline record omitted by the target', () async {
    final adapter = _Adapter();
    final source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([adapter]),
      root: root,
    );
    adapter.exported = [
      PortableSyncRecord(
        adapterId: adapter.id,
        id: 'removed',
        kind: 'item',
        data: const {'name': 'local'},
      ),
    ];
    final local = await source.captureLocal();
    final target = CloudSyncSnapshotData(const []);
    final recovery = await source.buildRecoveryPoint(
      local: local,
      target: target,
    );

    await source.stage('removed-op', target, recoveryPoint: recovery);
    await source.apply('removed-op');

    expect(adapter.applyCalls, 1);
    expect(adapter.applied, hasLength(1));
    final deletion = adapter.applied.single;
    expect(deletion.adapterId, adapter.id);
    expect(deletion.id, 'removed');
    expect(deletion.kind, 'item');
    expect(deletion.data, isEmpty);
    expect(deletion.deleted, isTrue);
    expect(deletion.resource, isNull);
  });
}

class _Adapter extends ValidatingCloudSyncDataAdapter
    implements CloudSyncConflictCopyAdapter {
  _Adapter([this.id = 'test-adapter']);

  List<PortableSyncRecord> exported = [];
  List<PortableSyncRecord> applied = [];
  Exception? exportError;
  void Function()? whileExporting;
  int exportCalls = 0;
  int applyCalls = 0;

  @override
  final String id;

  @override
  Set<String> get allowedKinds => const {'item'};

  @override
  Stream<PortableSyncRecord> exportRecords() async* {
    exportCalls++;
    whileExporting?.call();
    if (exportError case final error?) throw error;
    yield* Stream.fromIterable(exported);
  }

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    applyCalls++;
    applied = records;
  }

  @override
  PortableSyncRecord copyForConflict(
    PortableSyncRecord source, {
    required String newPortableId,
  }) => PortableSyncRecord(
    adapterId: id,
    id: newPortableId,
    kind: source.kind,
    data: source.data,
    resource: source.resource == null
        ? null
        : PortableSyncResource(
            relativePath: '$id/$newPortableId.bin',
            length: source.resource!.length,
            openRead: source.resource!.openRead,
          ),
  );
}

class _AppendOnlyAdapter extends _Adapter
    implements CloudSyncAppendOnlyAdapter {
  _AppendOnlyAdapter(super.id);
}

/// Needs only a few deletions to overflow one manifest document.
class _LargeTombstoneAdapter extends _Adapter {
  @override
  Map<String, Object?> tombstoneData(PortableSyncRecord record) => {
    'path': record.data['path'],
  };
}

PortableSyncRecord _portable(String adapterId, String id, List<int> bytes) =>
    PortableSyncRecord(
      adapterId: adapterId,
      id: id,
      kind: 'item',
      data: {'revision': bytes.isEmpty ? 0 : bytes.first},
      resource: PortableSyncResource(
        relativePath: '$adapterId/$id.bin',
        length: bytes.length,
        openRead: () => Stream.value(bytes),
      ),
    );

Future<CloudSyncRecord> _materializeRecord(
  AppCloudSyncDataSource source,
  CloudSyncRecord record,
) async {
  if (record.deleted) return record;
  final bytes = await record.payload!.readBytes();
  return CloudSyncRecord(
    id: record.id,
    kind: record.kind,
    binary: record.binary,
    deleted: false,
    payload: await source.materializeRemotePayload(
      bytes,
      expectedLength: record.payload!.length,
      expectedSha256: record.payload!.sha256,
    ),
  );
}

String _stableId(String adapterId, String id) =>
    'r-${sha256.convert(utf8.encode('$adapterId\u0000$id'))}';

Future<List<int>> _readAll(PortableSyncResource resource) => resource
    .openRead()
    .fold<List<int>>(<int>[], (bytes, chunk) => bytes..addAll(chunk));

CloudSyncSnapshotData _replaceMetadata(
  CloudSyncSnapshotData source,
  CloudSyncRecord metadata,
  Map<String, dynamic> document,
) => CloudSyncSnapshotData([
  for (final record in source.records.values)
    record.id == metadata.id
        ? CloudSyncRecord(
            id: record.id,
            kind: record.kind,
            binary: record.binary,
            deleted: record.deleted,
            bytes: Uint8List.fromList(utf8.encode(jsonEncode(document))),
          )
        : record,
]);
