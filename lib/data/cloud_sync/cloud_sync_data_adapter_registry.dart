import 'cloud_sync_data_adapter.dart';
import 'portable_sync_record.dart';

typedef _RecordGroups = Map<CloudSyncDataAdapter, List<PortableSyncRecord>>;

class CloudSyncDataAdapterRegistry {
  CloudSyncDataAdapterRegistry(
    Iterable<CloudSyncDataAdapter> adapters, {
    Set<String>? activeAdapterIds,
    Future<void> Function(Set<String> adapterIds)? afterApply,
  }) : _afterApply = afterApply,
       _adapters = {for (final adapter in adapters) adapter.id: adapter},
       _activeAdapterIds =
           activeAdapterIds ?? {for (final adapter in adapters) adapter.id} {
    if (_adapters.length != adapters.length) {
      throw ArgumentError('Cloud sync adapter IDs must be unique');
    }
    if (!_adapters.keys.toSet().containsAll(_activeAdapterIds)) {
      throw ArgumentError('Active cloud sync adapter IDs must be registered');
    }
  }

  final Map<String, CloudSyncDataAdapter> _adapters;
  final Set<String> _activeAdapterIds;
  final Future<void> Function(Set<String> adapterIds)? _afterApply;

  List<CloudSyncDataAdapter> get adapters => List.unmodifiable(
    _adapters.values.where((adapter) => _activeAdapterIds.contains(adapter.id)),
  );

  Set<String> get adapterIds => Set.unmodifiable(_activeAdapterIds);

  Set<String> get knownAdapterIds => Set.unmodifiable(_adapters.keys);

  CloudSyncDataAdapter? adapter(String id) => _adapters[id];

  /// Reads what the active adapters hold, or only those in [adapterIds].
  Stream<PortableSyncRecord> exportRecords({Set<String>? adapterIds}) async* {
    for (final adapter in adapters) {
      if (!(adapterIds?.contains(adapter.id) ?? true)) continue;
      final records = await adapter.exportRecords().toList();
      for (final record in records) {
        if (record.adapterId != adapter.id) {
          throw CloudSyncPreflightException(
            'Adapter ${adapter.id} exported a record for ${record.adapterId}',
          );
        }
        // Export preflight is a trust boundary: adapters may implement their
        // own preflight without extending the validating base class.
        ValidatingCloudSyncDataAdapter.rejectSecrets(record.data);
      }
      if (adapter is CloudSyncSnapshotValidatingAdapter) {
        await adapter.validateSnapshot(records);
      }
      await adapter.preflight(records);
      for (final record in records) {
        yield record;
      }
    }
  }

  /// Checks a complete snapshot, unlike [preflight] and [apply], which only
  /// receive the records that change.
  Future<void> validateSnapshot(Iterable<PortableSyncRecord> records) async {
    for (final MapEntry(key: adapter, value: group) in _group(
      records,
    ).entries) {
      if (adapter is CloudSyncSnapshotValidatingAdapter) {
        await adapter.validateSnapshot(group);
      }
    }
  }

  Future<void> preflight(Iterable<PortableSyncRecord> records) =>
      _preflight(_group(records));

  /// [beforeWriting] runs between the last check and the first mutation.
  Future<void> apply(
    Iterable<PortableSyncRecord> records, {
    Future<void> Function()? beforeWriting,
  }) async {
    final groups = _group(records);
    if (groups.isEmpty) return;
    await _preflight(groups);
    await beforeWriting?.call();
    for (final MapEntry(key: adapter, value: group) in groups.entries) {
      await adapter.apply(group);
    }
    await _notifyApplied(groups);
  }

  /// Puts back [records] after an interrupted [apply]. They were exported
  /// here, so they are not checked again.
  Future<void> rollback(Iterable<PortableSyncRecord> records) async {
    final groups = _group(records);
    if (groups.isEmpty) return;
    for (final MapEntry(key: adapter, value: group) in groups.entries) {
      if (adapter is CloudSyncRollbackAdapter) {
        await adapter.rollback(group);
      } else {
        await adapter.apply(group);
      }
    }
    await _notifyApplied(groups);
  }

  _RecordGroups _group(Iterable<PortableSyncRecord> records) {
    final _RecordGroups groups = {};
    for (final record in records) {
      final adapter = _adapters[record.adapterId];
      if (adapter == null || !_activeAdapterIds.contains(record.adapterId)) {
        throw CloudSyncPreflightException(
          'Unknown adapter ${record.adapterId}',
        );
      }
      (groups[adapter] ??= []).add(record);
    }
    return groups;
  }

  Future<void> _preflight(_RecordGroups groups) async {
    for (final MapEntry(key: adapter, value: group) in groups.entries) {
      await adapter.preflight(group);
    }
  }

  Future<void> _notifyApplied(_RecordGroups groups) async => _afterApply?.call(
    Set.unmodifiable(groups.keys.map((adapter) => adapter.id)),
  );
}
