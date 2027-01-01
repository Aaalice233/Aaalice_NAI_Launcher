import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';

import '../../core/cloud_sync/change_review.dart';
import '../../core/cloud_sync/data_source.dart';
import '../../core/cloud_sync/item_batches.dart';
import '../../core/cloud_sync/models.dart';
import '../../core/cloud_sync/operation.dart';
import '../../core/cloud_sync/record_merge.dart';
import '../../core/cloud_sync/snapshot_layout.dart';
import '../../core/cloud_sync/step_progress.dart';
import '../../core/cloud_sync/telemetry_log.dart';
import 'cloud_sync_data_adapter.dart';
import 'cloud_sync_data_adapter_registry.dart';
import 'cloud_sync_operation_storage.dart';
import 'cloud_sync_preview_storage.dart';
import 'cloud_sync_undo_storage.dart';
import 'portable_record_codec.dart';
import 'snapshot_layout_file.dart';
import 'verified_blob_store.dart';
import 'verified_object_cache.dart';
import 'portable_sync_record.dart';
import 'review/review_section.dart';
import 'review/snapshot_reviewer.dart';
import 'unlisted_content.dart';

typedef _LocalExport = ({
  List<CloudSyncRecord> records,
  Map<String, Object?> documents,
  Map<String, String> stamps,

  /// Records whose local file nobody can read, by cloud id.
  Map<String, PortableSyncRecord> damaged,
});

class AppCloudSyncDataSource
    implements
        CloudSyncReviewableDataSource,
        CloudSyncPayloadMaterializer,
        CloudSyncLocalPayloadResolver,
        CloudSyncPreviewStore,
        CloudObjectVerificationDataSource,
        CloudSyncLayoutStore,
        CloudSyncAppendOnlyRecords,
        CloudSyncStateRepairer,
        CloudSyncLeftoverCleaner,
        CloudSyncRecoveryPointBuilder,
        CloudSyncConflictRecordCopier {
  /// [blobs] is shared with adapters that keep content there themselves.
  AppCloudSyncDataSource({
    required CloudSyncDataAdapterRegistry registry,
    required Directory root,
    VerifiedBlobStore? blobs,
    this.chunkSize = maxCloudRecordPayloadBytes,
  }) : _registry = registry,
       _root = root,
       _blobs = blobs ?? VerifiedBlobStore(root) {
    if (chunkSize <= 0 || chunkSize > maxCloudRecordPayloadBytes) {
      throw ArgumentError.value(
        chunkSize,
        'chunkSize',
        'Must fit inside one cloud object',
      );
    }
    _operations = CloudSyncOperationStorage(root, _blobs);
  }

  final CloudSyncDataAdapterRegistry _registry;
  final Directory _root;
  final int chunkSize;
  final VerifiedBlobStore _blobs;
  late final CloudSyncOperationStorage _operations;
  late final CloudSyncPreviewStorage _previews = CloudSyncPreviewStorage(
    _root,
    _operations,
  );
  late final CloudSyncUndoStorage _undoNotes = CloudSyncUndoStorage(
    _operations,
  );
  late final SnapshotReviewer _reviewer = SnapshotReviewer(_registry);
  late final UnlistedContent _unlisted = UnlistedContent(
    _registry,
    decode: _decodeSnapshot,
    encode: _encodePortable,
  );
  final Expando<bool> _preparedSnapshots = Expando<bool>();
  final Expando<Future<DecodedPortableSnapshot>> _decodedSnapshots =
      Expando<Future<DecodedPortableSnapshot>>();

  /// What the adapters returned before a snapshot was read from them.
  final Expando<Map<String, String>> _changeStamps =
      Expando<Map<String, String>>();

  /// The [_LocalExport.damaged] records of a snapshot made from local data, as
  /// far as it leaves their files alone. It may hold them with the file of the
  /// last sync, which stands in for what is here.
  final Expando<Map<String, PortableSyncRecord>> _damagedRecords =
      Expando<Map<String, PortableSyncRecord>>();
  final Map<String, CloudSyncSnapshotData> _stagedSnapshots = {};
  final Map<String, CloudSyncSnapshotData> _stagedBases = {};
  final Map<String, CloudSyncSnapshotData> _recoverySnapshots = {};
  late final VerifiedObjectCache _verifiedObjects = VerifiedObjectCache(_root);
  late final SnapshotLayoutFile _layout = SnapshotLayoutFile(
    File('${_root.path}/snapshot-layout.json'),
  );
  Future<void>? _startupMaintenance;

  PortableRecordCodec get _codec => PortableRecordCodec(stableId: _stableId);

  Future<DecodedPortableSnapshot> _decodeSnapshot(
    CloudSyncSnapshotData snapshot, {
    Iterable<Map<String, Object?>> known = const [],
  }) => _decodedSnapshots[snapshot] ??= _codec.decode(snapshot, known: known);

  Directory get _base => _operations.base;

  /// Marks operations whose next base differs from their target.
  static const _ownBase = 'own-base';

  /// Exists from the loss of the base until the next one is saved.
  File get _lostBase => File('${_root.path}/base-lost');
  Directory _stage(String id) => _operations.stage(id);
  Directory _nextBase(String id) => _operations.nextBase(id);
  Directory _recovery(String id) => _operations.recovery(id);
  Directory _baseRecovery(String id) => _operations.baseRecovery(id);
  @override
  Future<void> saveSyncPreview(CloudSyncPreparedPreview preview) =>
      _previews.saveSyncPreview(preview);

  @override
  Future<CloudSyncPreparedPreview?> readSyncPreview() =>
      _previews.readSyncPreview();

  @override
  Future<void> deleteSyncPreview() => _previews.deleteSyncPreview();

  @override
  Future<void> saveRestorePreview(
    String snapshotId,
    CloudSyncPreparedRestore preview,
  ) => _previews.saveRestorePreview(
    snapshotId,
    preview,
    damaged: _damagedRecords[preview.local] ?? const {},
  );

  @override
  Future<CloudSyncPreparedRestore?> readRestorePreview(
    String snapshotId,
  ) async {
    final preview = await _previews.readRestorePreview(snapshotId);
    if (preview != null) {
      _unlisted.markComplete(preview.local);
      _damagedRecords[preview.local] = await _previews.readDamagedRecords(
        snapshotId,
      );
    }
    return preview;
  }

  @override
  Future<void> deleteRestorePreviews() => _previews.deleteRestorePreviews();

  @override
  Future<CloudSyncSnapshotData> captureLocal() => _capture();

  Future<CloudSyncSnapshotData> _capture({
    CloudSyncSnapshotData? earlier,
  }) async {
    await _ensureStartupMaintenance();
    final (:records, :documents, :stamps, :damaged) = await _export(
      earlier: earlier,
    );
    final base = await readBase();
    if (base != null) {
      final intact = await _resourcesFromBase(damaged, base, documents);
      records
        ..removeWhere((record) => intact.containsKey(record.id))
        ..addAll(intact.values.expand((group) => group));
      final currentIds = {for (final record in records) record.id};
      final decodedBase = await _codec.decode(
        CloudSyncSnapshotData([
          for (final record in base.records.values)
            if (!currentIds.contains(record.id)) record,
        ]),
        rejectOrphans: false,
      );
      documents.addAll(decodedBase.documents);
      for (final MapEntry(key: id, value: portable)
          in decodedBase.records.entries) {
        if (!_registry.knownAdapterIds.contains(portable.adapterId)) {
          records.add(base.records[id]!);
          for (final chunkId in decodedBase.metadataChunks[id]!) {
            records.add(base.records[chunkId]!);
          }
          continue;
        }
        records.add(_encodeTombstone(_tombstoneFor(portable)));
      }
    }
    final snapshot = CloudSyncSnapshotData(records);
    await _decodeSnapshot(snapshot, known: [documents]);
    _preparedSnapshots[snapshot] = true;
    _changeStamps[snapshot] = stamps;
    _damagedRecords[snapshot] = damaged;
    return snapshot;
  }

  /// The [damaged] records with the files that [base] has of them. Publishing
  /// them without would delete the last intact copy from the backup.
  Future<Map<String, List<CloudSyncRecord>>> _resourcesFromBase(
    Map<String, PortableSyncRecord> damaged,
    CloudSyncSnapshotData base,
    Map<String, Object?> documents,
  ) async {
    if (damaged.isEmpty) return const {};
    final decoded = await _codec.decode(
      CloudSyncSnapshotData([
        for (final record in base.records.values)
          if (record.kind == 'resource' || damaged.containsKey(record.id))
            record,
      ]),
      rejectOrphans: false,
    );
    final backups = decoded.records.entries.where(
      (backup) => backup.value.resource != null,
    );
    return Map.fromEntries(
      await mapInBatches(backups, (backup) async {
        final MapEntry(key: id, :value) = backup;
        final record = damaged[id]!;
        final adapter =
            _registry.adapter(record.adapterId)!
                as CloudSyncDamagedResourceAdapter;
        final chunkIds = decoded.metadataChunks[id]!;
        return MapEntry(id, [
          await _encodeMetadata(
            adapter.withResourceOf(record, value),
            chunkIds,
            documents,
          ),
          for (final chunkId in chunkIds) base.records[chunkId]!,
        ]);
      }),
    );
  }

  /// Takes over from [earlier] what provably has not changed since.
  Future<_LocalExport> _export({
    Set<String>? adapterIds,
    CloudSyncSnapshotData? earlier,
  }) async {
    final ids = adapterIds ?? _registry.adapterIds;
    final stamps = await _readChangeStamps(ids);
    final known = earlier == null ? null : _changeStamps[earlier];
    final unchanged = {
      for (final MapEntry(key: id, value: stamp) in stamps.entries)
        if (stamp == known?[id]) id,
    };
    final records = <CloudSyncRecord>[];
    final documents = <String, Object?>{};
    final damaged = <String, PortableSyncRecord>{};
    for (final CloudSyncDataAdapter(:id) in _registry.adapters) {
      if (!ids.contains(id) || unchanged.contains(id)) continue;
      // One type at a time: a file listed now may be gone a while later.
      final exported = await _registry.exportRecords(adapterIds: {id}).toList();
      final encoded = await mapInBatches(
        exported,
        (portable) => _encodePortable(portable, documents),
        // Weighing small files more heavily limits how many are open at once.
        bytesOf: (portable) => switch (portable.resource) {
          null => 0,
          final resource => max(resource.length, maxBatchBytes ~/ 16),
        },
        token: OperationToken.current,
        onBatch: StepProgress.add,
      );
      encoded.forEach(records.addAll);
      for (final portable in exported) {
        if (portable.resourceIsDamaged) {
          damaged[_stableId(portable.adapterId, portable.id)] = portable;
        }
      }
    }
    if (unchanged.isNotEmpty) {
      final stillDamaged = {...?_damagedRecords[earlier!]}
        ..removeWhere((_, it) => !unchanged.contains(it.adapterId));
      records.addAll(
        await _liveRecords(earlier, unchanged, except: stillDamaged.keys),
      );
      documents.addAll((await _decodeSnapshot(earlier)).documents);
      records.addAll(
        await mapInBatches(
          stillDamaged.values,
          (portable) => _encodeMetadata(portable, const [], documents),
        ),
      );
      damaged.addAll(stillDamaged);
    }
    return (
      records: records,
      documents: documents,
      stamps: stamps,
      damaged: damaged,
    );
  }

  Future<Map<String, String>> _readChangeStamps(
    Set<String> adapterIds,
  ) async => {
    for (final id in adapterIds)
      if (_registry.adapter(id) case final CloudSyncChangeStampAdapter adapter)
        id: await adapter.changeStamp(),
  };

  Future<List<CloudSyncRecord>> _liveRecords(
    CloudSyncSnapshotData snapshot,
    Set<String> adapterIds, {
    required Iterable<String> except,
  }) async {
    final decoded = await _decodeSnapshot(snapshot);
    final excluded = except.toSet();
    return [
      for (final MapEntry(key: id, value: portable) in decoded.records.entries)
        if (!portable.deleted &&
            adapterIds.contains(portable.adapterId) &&
            !excluded.contains(id))
          for (final recordId in [id, ...decoded.metadataChunks[id]!])
            snapshot.records[recordId]!,
    ];
  }

  @override
  Future<CloudSyncChangeReview> reviewChanges({
    required CloudSyncSnapshotData local,
    required CloudSyncSnapshotData target,
    required CloudSyncSnapshotData? base,
    bool targetIsComplete = false,
  }) async {
    final here = await _withUnlisted(local, [target]);
    return CloudSyncChangeReview(
      local: here,
      target: target,
      base: base,
      isBaseLost: base == null && await _lostBase.exists(),
      changes: await _reviewer.compare(
        local: await _reviewSide(here),
        remote: await _reviewSide(target, like: [here]),
        base: base == null
            ? null
            : await _reviewSide(base, like: [here, target]),
        remoteIsComplete: targetIsComplete,
      ),
    );
  }

  @override
  Future<CloudSyncChangeSelection> selectChanges(
    CloudSyncChangeReview review, {
    required Set<String> accepted,
    required bool reread,
  }) async {
    final CloudSyncChangeReview(:local, :target, :base) = review;
    final current = reread
        ? await _withUnlisted(await _capture(earlier: local), [target])
        : local;
    final reviewed = await _reviewSide(local);
    final resolution = await _reviewer.resolve(
      reviewed: reviewed,
      current: reread ? await _reviewSide(current) : reviewed,
      remote: await _reviewSide(target, like: [local]),
      base: base == null
          ? null
          : await _reviewSide(base, like: [local, target]),
      accepted: CloudSyncSelectionRules(
        review.changes,
      ).select(const {}, accepted),
    );
    final result = await _assemble(resolution.records, current, target);
    final damaged = _damagedRecords[current] ?? const {};
    final standIns = _damagedRecords[target] ?? const {};
    assert(
      resolution.records.every(
        (record) =>
            !record.fromRemote ||
            !standIns.containsKey(record.cloudId) ||
            damaged.containsKey(record.cloudId),
      ),
      'A stand-in must not be written where the damaged file is gone',
    );
    _damagedRecords[result] = {
      for (final ReviewedRecord(cloudId: id, :fromRemote) in resolution.records)
        if (!fromRemote || standIns.containsKey(id)) id: ?damaged[id],
    };
    return CloudSyncChangeSelection(
      local: current,
      result: result,
      keptIds: resolution.keptIds,
    );
  }

  Future<CloudSyncSnapshotData> _withUnlisted(
    CloudSyncSnapshotData local,
    List<CloudSyncSnapshotData> others,
  ) async {
    final snapshot = await _unlisted.addTo(local, others);
    _changeStamps[snapshot] = _changeStamps[local];
    _damagedRecords[snapshot] = _damagedRecords[local];
    return snapshot;
  }

  /// [local] in which damaged files are missing, except for those that [keep]
  /// their stand-in.
  Future<CloudSyncSnapshotData> _withoutStandIns(
    CloudSyncSnapshotData local, {
    required bool Function(String id) keep,
  }) async {
    final bare = {...?_damagedRecords[local]}
      ..removeWhere((id, _) => keep(id));
    if (bare.isEmpty) return local;
    final decoded = await _decodeSnapshot(local);
    final documents = <String, Object?>{};
    final records = {...local.records};
    for (final id in bare.keys) {
      decoded.metadataChunks[id]!.forEach(records.remove);
    }
    for (final record in await mapInBatches(
      bare.values,
      (portable) => _encodeMetadata(portable, const [], documents),
    )) {
      records[record.id] = record;
    }
    final snapshot = CloudSyncSnapshotData(records.values);
    await _decodeSnapshot(snapshot, known: [documents, decoded.documents]);
    _unlisted.markComplete(snapshot);
    _changeStamps[snapshot] = _changeStamps[local];
    return snapshot;
  }

  Future<ReviewSide> _reviewSide(
    CloudSyncSnapshotData snapshot, {
    List<CloudSyncSnapshotData> like = const [],
  }) async => ReviewSide(
    snapshot,
    await _decodeSnapshot(
      snapshot,
      known: [
        for (final other in like) (await _decodeSnapshot(other)).documents,
      ],
    ),
    damaged: _damagedRecords[snapshot] ?? const {},
  );

  /// Local data with the resolved [records]. What this device does not manage
  /// is carried over from [target].
  Future<CloudSyncSnapshotData> _assemble(
    List<ReviewedRecord> records,
    CloudSyncSnapshotData local,
    CloudSyncSnapshotData target,
  ) async {
    final decodedLocal = await _decodeSnapshot(local);
    final decodedTarget = await _decodeSnapshot(target);
    final documents = <String, Object?>{};
    Future<List<CloudSyncRecord>> assemble(ReviewedRecord record) async {
      final id = record.cloudId;
      final takesContent = record.fromRemote && !record.keepsLocalResource;
      final portable =
          (record.fromRemote ? decodedTarget : decodedLocal).records[id]!;
      final content = takesContent ? decodedTarget : decodedLocal;
      final chunkIds = content.metadataChunks[id]!;
      return [
        record.data == null && !record.keepsLocalResource
            ? (record.fromRemote ? target : local).records[id]!
            : await _encodeMetadata(
                PortableSyncRecord(
                  adapterId: portable.adapterId,
                  id: portable.id,
                  kind: portable.kind,
                  data: record.data ?? portable.data,
                  resource: content.records[id]!.resource,
                ),
                chunkIds,
                documents,
              ),
        for (final chunkId in chunkIds)
          (takesContent ? target : local).records[chunkId]!,
      ];
    }

    final assembled = await mapInBatches([
      ...records,
      for (final MapEntry(key: id, value: portable)
          in decodedTarget.records.entries)
        if (!_registry.adapterIds.contains(portable.adapterId))
          ReviewedRecord.remote(id),
    ], assemble);
    final snapshot = CloudSyncSnapshotData([
      for (final group in assembled) ...group,
    ]);
    await _decodeSnapshot(
      snapshot,
      known: [documents, decodedLocal.documents, decodedTarget.documents],
    );
    _preparedSnapshots[snapshot] = true;
    return snapshot;
  }

  /// The metadata of [record], followed by the chunks of its resource.
  Future<List<CloudSyncRecord>> _encodePortable(
    PortableSyncRecord record, [
    Map<String, Object?>? documents,
  ]) async {
    if (record.deleted) return [_encodeTombstone(record)];
    final chunks = await _encodeResource(record);
    return [
      await _encodeMetadata(record, [
        for (final chunk in chunks) chunk.id,
      ], documents),
      ...chunks,
    ];
  }

  CloudSyncRecord _encodeTombstone(PortableSyncRecord record) =>
      CloudSyncRecord(
        id: _stableId(record.adapterId, record.id),
        kind: 'metadata',
        binary: false,
        deleted: true,
        tombstoneIdentity: PortableRecordCodec.tombstoneIdentity(record),
      );

  Future<List<CloudSyncRecord>> _encodeResource(
    PortableSyncRecord record,
  ) async {
    final resource = record.resource;
    if (resource == null) return const [];
    final stableId = _stableId(record.adapterId, record.id);
    final chunks = <CloudSyncRecord>[];
    Future<void> store(Uint8List bytes) async => chunks.add(
      CloudSyncRecord(
        id: '$stableId.c${chunks.length}',
        kind: 'resource',
        binary: true,
        deleted: false,
        payload: await _blobs.putBytes(bytes),
      ),
    );
    final pending = BytesBuilder(copy: false);
    var length = 0;
    await for (final input in resource.openRead()) {
      var offset = 0;
      while (offset < input.length) {
        final take = min(chunkSize - pending.length, input.length - offset);
        pending.add(input.sublist(offset, offset + take));
        offset += take;
        length += take;
        if (pending.length == chunkSize) await store(pending.takeBytes());
      }
    }
    if (pending.isNotEmpty) await store(pending.takeBytes());
    if (length != resource.length) {
      throw const CloudFormatException('portable resource length mismatch');
    }
    return chunks;
  }

  Future<CloudSyncRecord> _encodeMetadata(
    PortableSyncRecord record,
    List<String> chunkIds,
    Map<String, Object?>? documents,
  ) async {
    final metadata = jsonEncode({
      'version': 2,
      'adapterId': record.adapterId,
      'portableId': record.id,
      'kind': record.kind,
      'data': record.data,
      'deleted': false,
      'resource': record.resource == null
          ? null
          : {
              'path': record.resource!.relativePath,
              'mediaType': record.resource!.mediaType,
              'length': record.resource!.length,
              'chunks': chunkIds,
            },
    });
    final payload = await _blobs.putBytes(utf8.encode(metadata));
    documents?[payload.sha256] = jsonDecode(metadata);
    return CloudSyncRecord(
      id: _stableId(record.adapterId, record.id),
      kind: 'metadata',
      binary: record.resource != null,
      deleted: false,
      payload: payload,
    );
  }

  @override
  Future<CloudSyncSnapshotData?> readBase() => _operations.readSnapshot(_base);

  @override
  Future<CloudSyncPayload> materializeRemotePayload(
    List<int> bytes, {
    required int expectedLength,
    required String expectedSha256,
  }) async {
    if (bytes.length != expectedLength) {
      throw const CloudFormatException('record payload length mismatch');
    }
    return _blobs.putBytes(bytes, expectedSha256: expectedSha256);
  }

  @override
  Future<CloudSyncPayload?> resolveLocalPayload({
    required int expectedLength,
    required String expectedSha256,
  }) async {
    // Cleanup must not run between reusing an expired blob and staging it.
    await _ensureStartupMaintenance();
    return _blobs.tryOpen((length: expectedLength, sha256: expectedSha256));
  }

  @override
  Future<CloudSyncSnapshotData> buildRecoveryPoint({
    required CloudSyncSnapshotData local,
    required CloudSyncSnapshotData target,
  }) async {
    final known = [(await _decodeSnapshot(local)).documents];
    final decodedTarget = await _decodeSnapshot(target, known: known);
    final complete = await _withUnlisted(local, [target]);
    final decodedComplete = await _decodeSnapshot(complete);
    final untouched = _damagedRecords[target];
    // A stand-in tells that the file stays. Anywhere else it would pass for
    // what is here already, or replace what is here once this is undone.
    final here = await _withoutStandIns(
      complete,
      keep: (id) =>
          untouched?.containsKey(id) ??
          _hasSameChunks(
            (complete, decodedComplete.metadataChunks[id]),
            (target, decodedTarget.metadataChunks[id]),
          ),
    );
    known.add((await _decodeSnapshot(here)).documents);
    final recovery = await _unlisted.coveredBy(target, here);
    for (final targetRecord in target.records.values) {
      if (targetRecord.kind != 'metadata' ||
          here.records.containsKey(targetRecord.id)) {
        continue;
      }
      final portable = decodedTarget.records[targetRecord.id]!;
      // Unknown/opaque adapters are preserved in merged snapshots but must
      // never be interpreted as locally owned records during rollback.
      if (!_registry.adapterIds.contains(portable.adapterId)) continue;
      recovery.add(_encodeTombstone(_tombstoneFor(portable)));
    }
    final snapshot = CloudSyncSnapshotData(recovery);
    await _decodeSnapshot(snapshot, known: known);
    _preparedSnapshots[target] = true;
    _preparedSnapshots[snapshot] = true;
    _changeStamps[snapshot] = _changeStamps[local];
    return snapshot;
  }

  static bool _hasSameChunks(
    (CloudSyncSnapshotData, List<String>?) one,
    (CloudSyncSnapshotData, List<String>?) other,
  ) => const IterableEquality<CloudSyncRecord?>().equals(
    one.$2?.map((id) => one.$1.records[id]),
    other.$2?.map((id) => other.$1.records[id]),
  );

  @override
  Future<void> stage(
    String operationId,
    CloudSyncSnapshotData snapshot, {
    CloudSyncSnapshotData? recoveryPoint,
    CloudSyncSnapshotData? base,
  }) async {
    if (_preparedSnapshots[snapshot] != true ||
        (recoveryPoint != null && _preparedSnapshots[recoveryPoint] != true)) {
      throw const CloudFormatException('snapshot was not prepared');
    }
    await _decodeSnapshot(snapshot);
    if (recoveryPoint != null) await _decodeSnapshot(recoveryPoint);
    try {
      final previousBase = await _operations.readStoredSnapshot(_base);
      if (previousBase == null) {
        await _operations.writeArtifact(operationId, 'base-absent', const [1]);
      } else if (previousBase.id == null) {
        throw const CloudFormatException('base snapshot id is missing');
      }
      if (base != null) {
        await _operations.writeArtifact(operationId, _ownBase, const [1]);
      }
      await _operations.writeSnapshots([
        if (previousBase != null) (_baseRecovery(operationId), previousBase),
        if (base != null) (_nextBase(operationId), (id: null, data: base)),
        if (recoveryPoint != null)
          (_recovery(operationId), (id: null, data: recoveryPoint)),
        // The target ref is the operation's final publication point. A failed
        // recovery descriptor can therefore never make staging appear READY.
        (_stage(operationId), (id: null, data: snapshot)),
      ]);
      _stagedSnapshots[operationId] = snapshot;
      _stagedBases[operationId] = base ?? snapshot;
      if (recoveryPoint != null) {
        _recoverySnapshots[operationId] = recoveryPoint;
      }
    } catch (error, stackTrace) {
      _forgetOperation(operationId);
      await _operations.deleteOperation(operationId);
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  @override
  Future<CloudSyncSnapshotData> readStaged(String operationId) async {
    final cached = _stagedSnapshots[operationId];
    if (cached != null) return cached;
    final snapshot = await _operations.readSnapshot(_stage(operationId));
    if (snapshot == null) {
      throw const CloudDamagedLocalStateException('staged target is missing');
    }
    await _decodeSnapshot(snapshot);
    _stagedSnapshots[operationId] = snapshot;
    return snapshot;
  }

  @override
  Future<CloudSyncSnapshotData> readStagedBase(String operationId) async =>
      _stagedBases[operationId] ??=
          await _operations.readSnapshot(_nextBase(operationId)) ??
          await _stagedAsBase(operationId);

  /// Taking the target for a base that was lost would hide what the user chose
  /// not to pull.
  Future<CloudSyncSnapshotData> _stagedAsBase(String operationId) async {
    if (await _operations.readArtifact(operationId, _ownBase) != null) {
      throw const CloudDamagedLocalStateException('staged base is missing');
    }
    return readStaged(operationId);
  }

  @override
  Future<String> stagedFingerprint(String operationId) async {
    await readStaged(operationId);
    return _operations.fingerprint(operationId);
  }

  @override
  Future<void> preflight(String operationId) async =>
      _registry.preflight(await _incomingRecords(operationId));

  @override
  Future<void> apply(
    String operationId, {
    Future<void> Function()? beforeWriting,
  }) async {
    final incoming = await _incomingRecords(operationId);
    await _registry.apply(
      incoming,
      beforeWriting: (undoNotes) async {
        // Taking and saving them leaves time for edits. If there are any, what
        // an interrupted attempt noted is still needed.
        final replaceNotes = await _undoNotes.prepare(operationId, undoNotes);
        await _requireUnchanged(operationId, {
          for (final record in incoming) record.adapterId,
        });
        await replaceNotes();
        await beforeWriting?.call();
      },
    );
  }

  /// One record can hold many items, so writing it would also undo edits to
  /// items that nobody selected.
  Future<void> _requireUnchanged(
    String operationId,
    Set<String> writtenAdapterIds,
  ) async {
    final recovery = await readRecoveryPoint(operationId);
    final adapterIds = _reviewer.withItems(writtenAdapterIds);
    if (recovery == null || adapterIds.isEmpty) return;
    // Only known until the app is closed.
    if (_changeStamps[recovery] case final before?) {
      final now = await _readChangeStamps(adapterIds);
      if (now.entries.any((stamp) => stamp.value != before[stamp.key])) {
        throw const CloudSyncLocalDataChangedException();
      }
      adapterIds.removeAll(now.keys);
    }
    final edited = await _editedApartFrom(
      recovery,
      adapterIds,
      filesMayBeLost: false,
    );
    if (edited.isNotEmpty) throw const CloudSyncLocalDataChangedException();
  }

  /// The records to write for the staged target, which has to be consistent as
  /// a whole even though only some of it changes local data.
  Future<List<PortableSyncRecord>> _incomingRecords(String operationId) async {
    final target = await readStaged(operationId);
    final decoded = await _decodeSnapshot(target);
    final activeIds = _registry.adapterIds;
    await _registry.validateSnapshot(
      decoded.records.values.where(
        (record) => activeIds.contains(record.adapterId),
      ),
    );
    final recovery = await readRecoveryPoint(operationId);
    return _restorableWrites(await changesBetween(recovery, target), recovery);
  }

  /// Drops what the recovery point does not cover: content that was not
  /// selected when the operation was staged, and that nothing could restore.
  List<PortableSyncRecord> _restorableWrites(
    List<PortableRecordChange> changes,
    CloudSyncSnapshotData? recovery,
  ) => [
    for (final change in changes)
      if (recovery?.records.containsKey(change.recordId) ?? true)
        _leavesOutResource(change)
            ? PortableSyncRecord(
                adapterId: change.after.adapterId,
                id: change.after.id,
                kind: change.after.kind,
                data: change.after.data,
              )
            : change.after,
  ];

  bool _leavesOutResource(PortableRecordChange change) =>
      change.sameResource &&
      change.after.resource != null &&
      _registry.adapter(change.after.adapterId)
          is CloudSyncOptionalResourceAdapter;

  /// Lists what turning [before] into [after] changes for the active adapters.
  /// Without [before] every record of [after] counts as changed.
  Future<List<PortableRecordChange>> changesBetween(
    CloudSyncSnapshotData? before,
    CloudSyncSnapshotData after,
  ) async {
    final activeIds = _registry.adapterIds;
    final decodedAfter = await _decodeSnapshot(after);
    final decodedBefore = before == null ? null : await _decodeSnapshot(before);
    final changes = <PortableRecordChange>[];
    for (final id in {
      ...decodedAfter.records.keys,
      ...?decodedBefore?.records.keys,
    }) {
      final known = decodedBefore?.records[id];
      final next = decodedAfter.records[id];
      if (!activeIds.contains((next ?? known)!.adapterId)) continue;
      final previous = known == null || known.deleted ? null : known;
      // Metadata only names its chunks; their content may differ on its own.
      final sameResource =
          before != null &&
          (decodedAfter.metadataChunks[id] ?? const []).every(
            (it) => before.records[it] == after.records[it],
          );
      if (before != null) {
        if (previous == null && (next == null || next.deleted)) continue;
        if (sameResource && before.records[id] == after.records[id]) continue;
      }
      changes.add(
        PortableRecordChange(
          recordId: id,
          before: previous,
          after: next ?? _tombstoneFor(previous!),
          sameResource: sameResource,
        ),
      );
    }
    return changes;
  }

  PortableSyncRecord _tombstoneFor(PortableSyncRecord source) {
    final adapter = _registry.adapter(source.adapterId);
    if (adapter is! ValidatingCloudSyncDataAdapter) {
      throw CloudFormatException(
        'adapter ${source.adapterId} cannot create a tombstone',
      );
    }
    final data = adapter.tombstoneData(source);
    ValidatingCloudSyncDataAdapter.rejectSecrets(data);
    return PortableSyncRecord(
      adapterId: source.adapterId,
      id: source.id,
      kind: source.kind,
      data: data,
      deleted: true,
    );
  }

  @override
  Future<CloudSyncSnapshotData?> readRecoveryPoint(String operationId) async {
    final cached = _recoverySnapshots[operationId];
    if (cached != null) return cached;
    final snapshot = await _operations.readSnapshot(_recovery(operationId));
    if (snapshot == null) return null;
    await _decodeSnapshot(snapshot);
    _recoverySnapshots[operationId] = snapshot;
    return snapshot;
  }

  @override
  Future<List<CloudSyncRecord>> copyConflictRecord({
    required CloudSyncRecord source,
    required String requestedId,
    required CloudSyncSnapshotData sourceSnapshot,
  }) async {
    if (source.kind != 'metadata') {
      throw const CloudFormatException('only metadata can own a conflict copy');
    }
    final decoded = await _decodeSnapshot(sourceSnapshot);
    final portable = decoded.records[source.id];
    if (portable == null) {
      throw const CloudFormatException('conflict metadata is missing');
    }
    final registeredAdapter = _registry.adapter(portable.adapterId);
    if (registeredAdapter is! CloudSyncConflictCopyAdapter) {
      throw CloudFormatException(
        'adapter ${portable.adapterId} cannot keep both records',
      );
    }
    final adapter = registeredAdapter as CloudSyncConflictCopyAdapter;
    final suffix = sha256
        .convert(utf8.encode(requestedId))
        .toString()
        .substring(0, 12);
    final reserve = '-copy-$suffix'.length;
    final prefix = portable.id.length > 191 - reserve
        ? portable.id.substring(0, 191 - reserve)
        : portable.id;
    final copy = adapter.copyForConflict(
      portable,
      newPortableId: '$prefix-copy-$suffix',
    );
    return _encodePortable(copy);
  }

  @override
  Future<CloudSyncSnapshotData> finalizeMergedSnapshot(
    CloudSyncSnapshotData snapshot,
  ) async {
    final decoded = await _codec.decode(snapshot, rejectOrphans: false);
    final records = <String, CloudSyncRecord>{};
    for (final entry in decoded.records.entries) {
      final portable = entry.value;
      if (portable.deleted) {
        final encoded = _encodeTombstone(portable);
        records[encoded.id] = encoded;
        continue;
      }
      final metadata = snapshot.records[entry.key]!;
      records[metadata.id] = metadata;
      for (final chunkId in decoded.metadataChunks[entry.key]!) {
        records[chunkId] = snapshot.records[chunkId]!;
      }
    }
    final finalized = CloudSyncSnapshotData(records.values);
    _preparedSnapshots[finalized] = true;
    return finalized;
  }

  @override
  Future<void> rollback(String operationId) =>
      completeOperation(operationId, appliesLocally: true);

  @override
  Future<void> rollbackForRecovery(
    String operationId, {
    bool keepEdits = false,
  }) => OperationToken.runUninterrupted(
    () => _rollbackForRecovery(operationId, keepEdits: keepEdits),
  );

  Future<void> _rollbackForRecovery(
    String operationId, {
    required bool keepEdits,
  }) async {
    final recovery = await readRecoveryPoint(operationId);
    if (recovery != null) {
      CloudSyncSnapshotData? failedTarget;
      try {
        failedTarget = await readStaged(operationId);
      } on CloudFormatException catch (error) {
        // Without the target, later edits look like an interrupted write.
        if (keepEdits) throw CloudDamagedLocalStateException(error.message);
      } on FileSystemException {
        // Recovery has its own verified descriptor and does not depend on the
        // failed target remaining readable.
        if (keepEdits) rethrow;
      }
      final changes = await changesBetween(failedTarget, recovery);
      var edited = const <String>{};
      if (keepEdits && failedTarget != null) {
        try {
          edited = await _editedApartFrom(
            recovery,
            {for (final change in changes) change.after.adapterId},
            target: failedTarget,
            filesMayBeLost: true,
          );
        } on PathAccessException {
          rethrow;
        } catch (error) {
          // Data that cannot even be read needs its recovery point.
          logCloudSyncMetrics(
            'Cloud sync cannot tell later edits from an interrupted write: '
            'type=${error.runtimeType}',
          );
        }
      }
      await _registry.rollback(
        _restorableWrites([
          for (final change in changes)
            if (!edited.contains(change.recordId)) change,
        ], recovery),
        undoNotes: await _undoNotes.read(operationId),
      );
    }
  }

  /// Local records that are neither as they were [before] a write nor as
  /// writing [target] leaves them.
  Future<Set<String>> _editedApartFrom(
    CloudSyncSnapshotData before,
    Set<String> adapterIds, {
    CloudSyncSnapshotData? target,
    required bool filesMayBeLost,
  }) async {
    if (adapterIds.isEmpty) return const {};
    final export = await _export(adapterIds: adapterIds);
    final exported = CloudSyncSnapshotData(export.records);
    await _decodeSnapshot(exported, known: [export.documents]);
    final current = await _unlisted.addTo(exported, [
      before,
      ?target,
    ], adapterIds: adapterIds);
    _damagedRecords[current] = export.damaged;
    return _reviewer.editedApartFrom(
      await _reviewSide(before, like: [current]),
      await _reviewSide(current),
      target: target == null
          ? null
          : await _reviewSide(target, like: [current]),
      adapterIds: adapterIds,
      filesMayBeLost: filesMayBeLost,
    );
  }

  @override
  Future<void> restoreBaseForRecovery(String operationId) async {
    final previous = await _operations.readStoredSnapshot(
      _baseRecovery(operationId),
    );
    if (previous != null) {
      final snapshotId = previous.id;
      if (snapshotId == null) {
        throw const CloudFormatException(
          'base recovery snapshot id is missing',
        );
      }
      await saveBase(previous.data, snapshotId);
      return;
    }
    final absentMarker = await _operations.readArtifact(
      operationId,
      'base-absent',
    );
    if (absentMarker == null ||
        absentMarker.length != 1 ||
        absentMarker.single != 1) {
      throw const CloudFormatException('base recovery state is missing');
    }
    await _operations.deleteSnapshot(_base);
  }

  @override
  Future<Map<String, String>> readVerifiedCloudObjects() =>
      _verifiedObjects.read();

  @override
  Future<void> appendVerifiedCloudObjects(Map<String, String> revisions) =>
      _verifiedObjects.append(revisions);

  @override
  Future<void> writeVerifiedCloudObjects(Map<String, String> revisions) =>
      _verifiedObjects.replace(revisions);

  @override
  Future<Set<String>> appendOnlyRecordIds(
    CloudSyncSnapshotData snapshot,
  ) async {
    final DecodedPortableSnapshot(:records) = await _decodeSnapshot(snapshot);
    return {
      for (final MapEntry(key: id, value: portable) in records.entries)
        if (_registry.adapter(portable.adapterId) is CloudSyncAppendOnlyAdapter)
          id,
    };
  }

  @override
  Future<SnapshotLayout?> readLayout() => _layout.read();

  @override
  Future<void> writeLayout(SnapshotLayout layout) => _layout.write(layout);

  @override
  Future<void> saveBase(
    CloudSyncSnapshotData snapshot,
    String snapshotId,
  ) async {
    await _decodeSnapshot(snapshot);
    await _operations.writeSnapshot(_base, snapshot, snapshotId: snapshotId);
    if (await _lostBase.exists()) await _lostBase.delete();
  }

  @override
  Future<String?> readBaseSnapshotId() => _operations.readSnapshotId(_base);

  @override
  Future<void> forgetBase() async {
    await _lostBase.create(recursive: true);
    await _operations.deleteSnapshot(_base);
  }

  @override
  Future<void> discardOperations() async {
    await _discardKept(_unknownOperation);
    await _operations.deleteOperations();
    _stagedSnapshots.clear();
    _stagedBases.clear();
    _recoverySnapshots.clear();
  }

  Future<void> _ensureStartupMaintenance() async {
    final maintenance = _startupMaintenance ??= _operations
        .collectUnreferencedBlobs();
    try {
      await maintenance;
    } catch (_) {
      // A file held by another program must not fail the rest of the session.
      if (identical(_startupMaintenance, maintenance)) {
        _startupMaintenance = null;
      }
      rethrow;
    }
  }

  @override
  Future<void> completeOperation(
    String operationId, {
    required bool appliesLocally,
  }) async {
    if (appliesLocally) await _discardKept(operationId);
    await _operations.deleteOperation(operationId);
    _forgetOperation(operationId);
  }

  /// App versions that know no undo notes leave them behind as well.
  @override
  Future<void> clearUp() async {
    for (final id in await _operations.undoIds()) {
      await _discardKept(id);
    }
  }

  /// Stands for the operation whose journal was lost.
  static const _unknownOperation = 'unknown';

  /// Leaves the undo folder of the operation for [clearUp] if this fails.
  Future<void> _discardKept(String operationId) async {
    final folder = _operations.undo(operationId);
    try {
      if (!await _registry.discardKept(await _undoNotes.read(operationId))) {
        await folder.create(recursive: true);
      } else if (await folder.exists()) {
        await folder.delete(recursive: true);
      }
    } on FileSystemException catch (error) {
      logCloudSyncMetrics('Cloud sync cannot clear up yet: ${error.message}');
    }
  }

  void _forgetOperation(String operationId) {
    _stagedSnapshots.remove(operationId);
    _stagedBases.remove(operationId);
    _recoverySnapshots.remove(operationId);
  }

  String _stableId(String adapterId, String id) =>
      'r-${sha256.convert(utf8.encode('$adapterId\u0000$id'))}';
}
