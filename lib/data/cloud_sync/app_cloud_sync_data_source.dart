import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../core/cloud_sync/change_review.dart';
import '../../core/cloud_sync/data_source.dart';
import '../../core/cloud_sync/models.dart';
import '../../core/cloud_sync/record_merge.dart';
import '../../core/cloud_sync/telemetry_log.dart';
import 'cloud_sync_data_adapter.dart';
import 'cloud_sync_data_adapter_registry.dart';
import 'cloud_sync_operation_storage.dart';
import 'cloud_sync_preview_storage.dart';
import 'portable_record_codec.dart';
import 'verified_blob_store.dart';
import 'portable_sync_record.dart';
import 'review/review_section.dart';
import 'review/snapshot_reviewer.dart';
import 'unlisted_content.dart';

typedef _LocalExport = ({
  List<CloudSyncRecord> records,
  Map<String, Object?> documents,
  Map<String, String> stamps,
});

class AppCloudSyncDataSource
    implements
        CloudSyncReviewableDataSource,
        CloudSyncPayloadMaterializer,
        CloudSyncLocalPayloadResolver,
        CloudSyncPreviewStore,
        CloudObjectVerificationDataSource,
        CloudSyncRecoveryPointBuilder,
        CloudSyncConflictRecordCopier {
  AppCloudSyncDataSource({
    required CloudSyncDataAdapterRegistry registry,
    required Directory root,
    this.chunkSize = maxCloudRecordPayloadBytes,
  }) : _registry = registry,
       _root = root,
       _blobs = VerifiedBlobStore(root) {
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
  final Map<String, CloudSyncSnapshotData> _stagedSnapshots = {};
  final Map<String, CloudSyncSnapshotData> _stagedBases = {};
  final Map<String, CloudSyncSnapshotData> _recoverySnapshots = {};
  Future<void>? _startupMaintenance;

  static const _maxVerificationCacheBytes = 16 * 1024 * 1024;
  static const _maxVerificationCacheEntries = 100000;

  PortableRecordCodec get _codec => PortableRecordCodec(stableId: _stableId);

  Future<DecodedPortableSnapshot> _decodeSnapshot(
    CloudSyncSnapshotData snapshot, {
    Iterable<Map<String, Object?>> known = const [],
  }) => _decodedSnapshots[snapshot] ??= _codec.decode(snapshot, known: known);

  Directory get _base => Directory('${_root.path}/base');
  File get _verificationCache =>
      File('${_root.path}/verified-remote-objects.json');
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
  ) => _previews.saveRestorePreview(snapshotId, preview);

  @override
  Future<CloudSyncPreparedRestore?> readRestorePreview(
    String snapshotId,
  ) async {
    final preview = await _previews.readRestorePreview(snapshotId);
    if (preview != null) _unlisted.markComplete(preview.local);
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
    final (:records, :documents, :stamps) = await _export(earlier: earlier);
    final base = await readBase();
    if (base != null) {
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
        records.add(
          await _encodePortable(_tombstoneFor(portable), records, documents),
        );
      }
    }
    final snapshot = CloudSyncSnapshotData(records);
    await _decodeSnapshot(snapshot, known: [documents]);
    _preparedSnapshots[snapshot] = true;
    _changeStamps[snapshot] = stamps;
    return snapshot;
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
    await for (final portable in _registry.exportRecords(
      adapterIds: ids.difference(unchanged),
    )) {
      records.add(await _encodePortable(portable, records, documents));
    }
    if (unchanged.isNotEmpty) {
      records.addAll(await _liveRecords(earlier!, unchanged));
      documents.addAll((await _decodeSnapshot(earlier)).documents);
    }
    return (records: records, documents: documents, stamps: stamps);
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
    Set<String> adapterIds,
  ) async {
    final decoded = await _decodeSnapshot(snapshot);
    return [
      for (final MapEntry(key: id, value: portable) in decoded.records.entries)
        if (!portable.deleted && adapterIds.contains(portable.adapterId))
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
    return CloudSyncChangeSelection(
      local: current,
      result: await _assemble(resolution.records, current, target),
      keptIds: resolution.keptIds,
    );
  }

  Future<CloudSyncSnapshotData> _withUnlisted(
    CloudSyncSnapshotData local,
    List<CloudSyncSnapshotData> others,
  ) async {
    final snapshot = await _unlisted.addTo(local, others);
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
    final assembled = <CloudSyncRecord>[];
    for (final record in [
      ...records,
      for (final MapEntry(key: id, value: portable)
          in decodedTarget.records.entries)
        if (!_registry.adapterIds.contains(portable.adapterId))
          ReviewedRecord.remote(id),
    ]) {
      final id = record.cloudId;
      final takesContent = record.fromRemote && !record.keepsLocalResource;
      final portable =
          (record.fromRemote ? decodedTarget : decodedLocal).records[id]!;
      final content = takesContent ? decodedTarget : decodedLocal;
      final chunkIds = content.metadataChunks[id]!;
      assembled
        ..add(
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
        )
        ..addAll(
          chunkIds.map((id) => (takesContent ? target : local).records[id]!),
        );
    }
    final snapshot = CloudSyncSnapshotData(assembled);
    await _decodeSnapshot(
      snapshot,
      known: [documents, decodedLocal.documents, decodedTarget.documents],
    );
    _preparedSnapshots[snapshot] = true;
    return snapshot;
  }

  Future<CloudSyncRecord> _encodePortable(
    PortableSyncRecord record,
    List<CloudSyncRecord> output, [
    Map<String, Object?>? documents,
  ]) async {
    final stableId = _stableId(record.adapterId, record.id);
    final chunkIds = <String>[];
    var length = 0;
    if (record.resource != null && !record.deleted) {
      var pending = BytesBuilder(copy: false);
      var index = 0;
      await for (final input in record.resource!.openRead()) {
        var offset = 0;
        while (offset < input.length) {
          final take = (chunkSize - pending.length).clamp(
            0,
            input.length - offset,
          );
          pending.add(input.sublist(offset, offset + take));
          offset += take;
          length += take;
          if (pending.length == chunkSize) {
            chunkIds.add(
              await _writeCaptureChunk(
                stableId,
                index++,
                pending.takeBytes(),
                output,
              ),
            );
            pending = BytesBuilder(copy: false);
          }
        }
      }
      if (pending.length != 0) {
        chunkIds.add(
          await _writeCaptureChunk(
            stableId,
            index,
            pending.takeBytes(),
            output,
          ),
        );
      }
      if (length != record.resource!.length) {
        throw const CloudFormatException('portable resource length mismatch');
      }
    }
    if (record.deleted) {
      return CloudSyncRecord(
        id: stableId,
        kind: 'metadata',
        binary: false,
        deleted: true,
        tombstoneIdentity: PortableRecordCodec.tombstoneIdentity(record),
      );
    }
    return _encodeMetadata(record, chunkIds, documents);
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

  Future<String> _writeCaptureChunk(
    String stableId,
    int index,
    Uint8List bytes,
    List<CloudSyncRecord> output,
  ) async {
    final id = '$stableId.c$index';
    output.add(
      CloudSyncRecord(
        id: id,
        kind: 'resource',
        binary: true,
        deleted: false,
        payload: await _blobs.putBytes(bytes),
      ),
    );
    return id;
  }

  @override
  Future<CloudSyncSnapshotData?> readBase() => _operations.readSnapshot(_base);

  @override
  Future<CloudSyncPayload> materializeRemotePayload(
    List<int> bytes, {
    required int expectedLength,
    required String expectedSha256,
  }) => _blobs.putStream(
    () => Stream<List<int>>.value(bytes),
    expectedLength: expectedLength,
    expectedSha256: expectedSha256,
  );

  @override
  Future<CloudSyncPayload?> resolveLocalPayload({
    required int expectedLength,
    required String expectedSha256,
  }) async {
    // Cleanup must not run between reusing an expired blob and staging it.
    await _ensureStartupMaintenance();
    return _blobs.tryOpen(length: expectedLength, sha256: expectedSha256);
  }

  @override
  Future<CloudSyncSnapshotData> buildRecoveryPoint({
    required CloudSyncSnapshotData local,
    required CloudSyncSnapshotData target,
  }) async {
    final documents = (await _decodeSnapshot(local)).documents;
    final decodedTarget = await _decodeSnapshot(target, known: [documents]);
    final here = await _withUnlisted(local, [target]);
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
      recovery.add(await _encodePortable(_tombstoneFor(portable), recovery));
    }
    final snapshot = CloudSyncSnapshotData(recovery);
    await _decodeSnapshot(snapshot, known: [documents]);
    _preparedSnapshots[target] = true;
    _preparedSnapshots[snapshot] = true;
    _changeStamps[snapshot] = _changeStamps[local];
    return snapshot;
  }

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
      final previousBase = await readBase();
      if (previousBase == null) {
        await _operations.writeArtifact(operationId, 'base-absent', const [1]);
      } else {
        final baseSnapshotId = await _operations.readSnapshotId(_base);
        if (baseSnapshotId == null) {
          throw const CloudFormatException('base snapshot id is missing');
        }
        await _operations.writeSnapshot(
          _baseRecovery(operationId),
          previousBase,
          snapshotId: baseSnapshotId,
        );
      }
      if (base != null) {
        await _operations.writeSnapshot(_nextBase(operationId), base);
      }
      if (recoveryPoint != null) {
        await _operations.writeSnapshot(_recovery(operationId), recoveryPoint);
      }
      // The target ref is the operation's final publication point. A failed
      // recovery descriptor can therefore never make staging appear READY.
      await _operations.writeSnapshot(_stage(operationId), snapshot);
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
      throw const CloudFormatException('staged target is not READY');
    }
    await _decodeSnapshot(snapshot);
    _stagedSnapshots[operationId] = snapshot;
    return snapshot;
  }

  @override
  Future<CloudSyncSnapshotData> readStagedBase(String operationId) async =>
      _stagedBases[operationId] ??=
          await _operations.readSnapshot(_nextBase(operationId)) ??
          await readStaged(operationId);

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
      beforeWriting: () async {
        await _requireUnchanged(operationId, {
          for (final record in incoming) record.adapterId,
        });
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
      [recovery],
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
    final output = <CloudSyncRecord>[];
    output.add(await _encodePortable(copy, output));
    return output;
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
        final encoded = await _encodePortable(portable, const []);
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
  Future<void> rollback(String operationId) => completeOperation(operationId);

  @override
  Future<void> rollbackForRecovery(
    String operationId, {
    bool keepEdits = false,
  }) async {
    final recovery = await readRecoveryPoint(operationId);
    if (recovery != null) {
      CloudSyncSnapshotData? failedTarget;
      try {
        failedTarget = await readStaged(operationId);
      } on CloudFormatException {
        // A damaged target must not prevent restoring the independently
        // verified recovery snapshot.
      } on FileSystemException {
        // Recovery has its own verified descriptor and does not depend on the
        // failed target remaining readable.
      }
      final changes = await changesBetween(failedTarget, recovery);
      var edited = const <String>{};
      if (keepEdits && failedTarget != null) {
        try {
          edited = await _editedApartFrom(
            [recovery, failedTarget],
            {for (final change in changes) change.after.adapterId},
            filesMayBeLost: true,
          );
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
      );
    }
  }

  /// Local records with something in them that no [versions] had.
  Future<Set<String>> _editedApartFrom(
    List<CloudSyncSnapshotData> versions,
    Set<String> adapterIds, {
    required bool filesMayBeLost,
  }) async {
    if (adapterIds.isEmpty) return const {};
    final export = await _export(adapterIds: adapterIds);
    final exported = CloudSyncSnapshotData(export.records);
    await _decodeSnapshot(exported, known: [export.documents]);
    final current = await _unlisted.addTo(
      exported,
      versions,
      adapterIds: adapterIds,
    );
    return _reviewer.editedApartFrom(
      [
        for (final version in versions)
          await _reviewSide(version, like: [current]),
      ],
      await _reviewSide(current),
      adapterIds: adapterIds,
      filesMayBeLost: filesMayBeLost,
    );
  }

  @override
  Future<void> restoreBaseForRecovery(String operationId) async {
    final previous = await _operations.readSnapshot(_baseRecovery(operationId));
    if (previous != null) {
      final snapshotId = await _operations.readSnapshotId(
        _baseRecovery(operationId),
      );
      if (snapshotId == null) {
        throw const CloudFormatException(
          'base recovery snapshot id is missing',
        );
      }
      await saveBase(previous, snapshotId);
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
  Future<Map<String, String>> readVerifiedCloudObjects() async {
    try {
      final file = _verificationCache;
      if (!await file.exists()) return const {};
      if (await file.length() > _maxVerificationCacheBytes) {
        throw const FormatException('verification cache is too large');
      }
      final value = jsonDecode(await file.readAsString());
      if (value is! Map<String, dynamic> ||
          value.length != 2 ||
          value['version'] != 1 ||
          value['objects'] is! Map) {
        throw const FormatException('invalid verification cache');
      }
      final objects = <String, String>{};
      for (final entry in (value['objects'] as Map).entries) {
        if (entry.key is! String ||
            entry.value is! String ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(entry.key as String) ||
            (entry.value as String).isEmpty ||
            (entry.value as String).length > 1024) {
          throw const FormatException('invalid verification cache entry');
        }
        objects[entry.key as String] = entry.value as String;
        if (objects.length > _maxVerificationCacheEntries) {
          throw const FormatException('too many verification cache entries');
        }
      }
      return Map.unmodifiable(objects);
    } catch (error) {
      logCloudSyncMetrics(
        'Ignoring invalid cloud object verification cache: '
        'type=${error.runtimeType}',
      );
      return const {};
    }
  }

  @override
  Future<void> writeVerifiedCloudObjects(Map<String, String> revisions) async {
    try {
      final entries = revisions.entries.toList()
        ..sort((left, right) => left.key.compareTo(right.key));
      if (entries.length > _maxVerificationCacheEntries) {
        entries.removeRange(0, entries.length - _maxVerificationCacheEntries);
      }
      final bytes = utf8.encode(
        jsonEncode({
          'version': 1,
          'objects': {for (final entry in entries) entry.key: entry.value},
        }),
      );
      if (bytes.length > _maxVerificationCacheBytes) {
        throw const FormatException('verification cache is too large');
      }
      final destination = _verificationCache;
      await destination.parent.create(recursive: true);
      final temporary = File('${destination.path}.tmp');
      if (await temporary.exists()) await temporary.delete();
      await temporary.writeAsBytes(bytes, flush: true);
      if (await destination.exists()) await destination.delete();
      await temporary.rename(destination.path);
    } catch (error) {
      logCloudSyncMetrics(
        'Unable to persist cloud object verification cache: '
        'type=${error.runtimeType}',
      );
    }
  }

  @override
  Future<void> saveBase(
    CloudSyncSnapshotData snapshot,
    String snapshotId,
  ) async {
    await _decodeSnapshot(snapshot);
    await _operations.writeSnapshot(_base, snapshot, snapshotId: snapshotId);
  }

  @override
  Future<void> writeUploadArtifact(
    String operationId,
    String name,
    List<int> bytes,
  ) => _operations.writeArtifact(operationId, name, bytes);

  @override
  Future<List<int>?> readUploadArtifact(String operationId, String name) =>
      _operations.readArtifact(operationId, name);

  @override
  Future<void> deleteUploadArtifact(String operationId, String name) =>
      _operations.deleteArtifact(operationId, name);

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
  Future<void> completeOperation(String operationId) async {
    await _operations.deleteOperation(operationId);
    _forgetOperation(operationId);
  }

  void _forgetOperation(String operationId) {
    _stagedSnapshots.remove(operationId);
    _stagedBases.remove(operationId);
    _recoverySnapshots.remove(operationId);
  }

  String _stableId(String adapterId, String id) =>
      'r-${sha256.convert(utf8.encode('$adapterId\u0000$id'))}';
}
