import 'dart:io';

import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';

import 'coordinator_test_source.dart';
import 'record_review.dart';

/// One installation that keeps its data in memory. Every operation runs in a
/// session of its own, as after an app restart.
class MemorySyncDevice {
  MemorySyncDevice(Directory root, String name, this._connect)
    : _journal = JournalStore(File('${root.path}/$name.json'));

  final Future<CloudSyncBackend> Function() _connect;
  final JournalStore _journal;
  final storage = MemorySyncSource(CloudSyncSnapshotData(const []));

  Map<String, CloudSyncRecord> get records => storage.local.records;

  void put(Iterable<CloudSyncRecord> changed) =>
      storage.local = CloudSyncSnapshotData(
        {...records, for (final record in changed) record.id: record}.values,
      );

  void remove(String id) => storage.local = CloudSyncSnapshotData(
    records.values.where((record) => record.id != id),
  );

  Future<void> push() async => (await _session()).uploadLocal();

  Future<void> pull() async => (await _session()).pullEverything();

  Future<SyncCoordinator> _session() async => SyncCoordinator(
    backend: await _connect(),
    dataSource: storage,
    journalStore: _journal,
  );
}
