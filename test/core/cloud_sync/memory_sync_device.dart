import 'dart:convert';
import 'dart:io';

import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';

import '../../helpers/stack_chains.dart';
import 'coordinator_test_source.dart';
import 'record_review.dart';

typedef OperationScope =
    Future<void> Function(Future<void> Function() operation);

/// One installation that keeps its data in memory. Every operation runs in a
/// session of its own, as after an app restart.
class MemorySyncDevice {
  MemorySyncDevice(this._connect);

  final Future<CloudSyncBackend> Function() _connect;
  final JournalStore journal = _MemoryJournalStore();
  final storage = MemorySyncSource(CloudSyncSnapshotData(const []));

  Map<String, CloudSyncRecord> get records => storage.local.records;

  void put(Iterable<CloudSyncRecord> changed) =>
      storage.local = CloudSyncSnapshotData(
        {...records, for (final record in changed) record.id: record}.values,
      );

  void remove(String id) => storage.local = CloudSyncSnapshotData(
    records.values.where((record) => record.id != id),
  );

  /// [within] surrounds the operation itself, which the app starts long after it
  /// has checked the connection.
  Future<void> push({OperationScope? within}) =>
      _operate(within, (session) => session.uploadLocal());

  Future<void> pull({OperationScope? within}) =>
      _operate(within, (session) => session.pullEverything());

  Future<void> _operate(
    OperationScope? within,
    Future<void> Function(SyncCoordinator session) operation,
  ) => withoutStackChains(() async {
    final session = await _session();
    await (within == null
        ? operation(session)
        : within(() => operation(session)));
  });

  Future<SyncCoordinator> _session() async => SyncCoordinator(
    backend: await _connect(),
    dataSource: storage,
    journalStore: journal,
  );
}

/// Keeps the journal in the form that it has on disk.
class _MemoryJournalStore extends JournalStore {
  _MemoryJournalStore() : super(File('journal.json'));

  String? _content;

  @override
  Future<void> write(SyncJournal journal) async =>
      _content = jsonEncode(journal.toJson());

  @override
  Future<SyncJournal?> read() async => switch (_content) {
    final content? => SyncJournal.fromJson(jsonDecode(content)),
    null => null,
  };

  @override
  Future<void> delete() async => _content = null;
}
