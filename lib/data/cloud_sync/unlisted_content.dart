import '../../core/cloud_sync/data_source.dart';
import 'cloud_sync_data_adapter_registry.dart';
import 'portable_record_codec.dart';
import 'portable_sync_record.dart';
import 'review/review_section.dart';

/// Local content that is not part of the backup but that a pull can replace.
/// Snapshots holding it are compared, checked and rolled back like any other,
/// but never published as they are.
class UnlistedContent {
  UnlistedContent(this._registry, {required this.decode, required this.encode});

  final CloudSyncDataAdapterRegistry _registry;
  final Future<DecodedPortableSnapshot> Function(
    CloudSyncSnapshotData snapshot, {
    Iterable<Map<String, Object?>> known,
  })
  decode;
  final Future<CloudSyncRecord> Function(
    PortableSyncRecord record,
    List<CloudSyncRecord> output,
  )
  encode;

  final Expando<bool> _complete = Expando<bool>();

  /// Declares that [snapshot] already holds what there was to add. Content that
  /// appeared later must not pass for content the user has seen.
  void markComplete(CloudSyncSnapshotData snapshot) =>
      _complete[snapshot] = true;

  /// [local] with the content on this device that [others] have versions of.
  Future<CloudSyncSnapshotData> addTo(
    CloudSyncSnapshotData local,
    Iterable<CloudSyncSnapshotData> others, {
    Set<String>? adapterIds,
  }) async {
    if (_complete[local] ?? false) return local;
    final records = {...local.records};
    final decodedLocal = await decode(local);
    final known = [decodedLocal.documents];
    for (final adapterId in adapterIds ?? _registry.adapterIds) {
      final adapter = _registry.adapter(adapterId);
      if (adapter is! CloudSyncUnlistedContentAdapter) continue;
      final present = _idsOf(decodedLocal, adapterId, liveOnly: true);
      final missing = {
        for (final other in others)
          ..._idsOf(
            await decode(other, known: known),
            adapterId,
            liveOnly: false,
          ),
      }.difference(present);
      final found = await (adapter as CloudSyncUnlistedContentAdapter)
          .readUnlisted(missing);
      for (final portable in found) {
        final chunks = <CloudSyncRecord>[];
        final metadata = await encode(portable, chunks);
        for (final record in [metadata, ...chunks]) {
          records[record.id] = record;
        }
      }
    }
    final completed =
        records.length == local.records.length &&
            records.values.every(
              (record) => identical(record, local.records[record.id]),
            )
        ? local
        : CloudSyncSnapshotData(records.values);
    await decode(completed, known: known);
    markComplete(completed);
    return completed;
  }

  /// The records of [local] without those that [target] says nothing about.
  /// They would read as deleted by it.
  Future<List<CloudSyncRecord>> coveredBy(
    CloudSyncSnapshotData target,
    CloudSyncSnapshotData local,
  ) async {
    final decodedLocal = await decode(local);
    final decodedTarget = await decode(target);
    final left = <String>{};
    for (final MapEntry(key: id, value: portable)
        in decodedLocal.records.entries) {
      if (_isUnlisted(portable) &&
          (decodedTarget.records[id]?.deleted ?? true)) {
        left.addAll([id, ...decodedLocal.metadataChunks[id]!]);
      }
    }
    return [
      for (final record in local.records.values)
        if (!left.contains(record.id)) record,
    ];
  }

  bool _isUnlisted(PortableSyncRecord record) {
    if (record.deleted) return false;
    final adapter = _registry.adapter(record.adapterId);
    return adapter is CloudSyncUnlistedContentAdapter &&
        !(adapter as CloudSyncUnlistedContentAdapter).isListed(record);
  }

  Set<String> _idsOf(
    DecodedPortableSnapshot snapshot,
    String adapterId, {
    required bool liveOnly,
  }) => {
    for (final record in snapshot.records.values)
      if (record.adapterId == adapterId && !(liveOnly && record.deleted))
        record.id,
  };
}
