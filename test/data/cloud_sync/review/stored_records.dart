import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/data/cloud_sync/review/review_section.dart';

/// One installation that syncs [adapters]. Their records and the files below
/// [root] outlive it; every [coordinator] starts from them like a freshly
/// launched app.
class StoredRecordsDevice {
  StoredRecordsDevice(this.backend, this.root, this.adapters);

  final CloudSyncBackend backend;
  final Directory root;
  final List<StoredRecords> adapters;

  JournalStore get journal => JournalStore(File('${root.path}/journal.json'));

  SyncCoordinator get coordinator => SyncCoordinator(
    backend: backend,
    dataSource: AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry(adapters),
      root: root,
    ),
    journalStore: journal,
  );

  /// Runs [operation] until it has written something with every adapter, and
  /// never lets it continue, as if the process had been killed.
  Future<void> killAfterWriting(Future<Object?> Function() operation) async {
    final waiting = adapters.toSet();
    final written = Completer<void>();
    for (final adapter in adapters) {
      adapter.onWritten = () async {
        waiting.remove(adapter);
        if (waiting.isNotEmpty) return;
        written.complete();
        await Completer<void>().future;
      };
    }
    unawaited(operation());
    await written.future;
    for (final adapter in adapters) {
      adapter.onWritten = null;
    }
  }
}

/// Holds the records of one adapter in memory, reviewed the way it declares.
class StoredRecords extends ValidatingCloudSyncDataAdapter
    implements CloudSyncReviewableAdapter {
  StoredRecords(this.id, this.reviewSections);

  @override
  final String id;
  @override
  final List<ReviewSection> reviewSections;
  final Map<String, PortableSyncRecord> records = {};
  void Function()? beforeExport;
  Future<void> Function()? onWritten;

  @override
  Set<String> get allowedKinds => {
    for (final record in records.values) record.kind,
  };

  void put(
    String recordId,
    String kind,
    Map<String, Object?> data, {
    String? content,
    String? path,
  }) => records[recordId] = PortableSyncRecord(
    adapterId: id,
    id: recordId,
    kind: kind,
    data: data,
    resource: content == null
        ? null
        : PortableSyncResource(
            relativePath: path ?? 'content/$recordId'.replaceAll(':', '_'),
            length: utf8.encode(content).length,
            openRead: () => Stream.value(utf8.encode(content)),
          ),
  );

  void remove(String recordId) => records.remove(recordId);

  @override
  Stream<PortableSyncRecord> exportRecords() {
    beforeExport?.call();
    return Stream.fromIterable(records.values.toList());
  }

  @override
  Future<void> preflight(List<PortableSyncRecord> records) async {}

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    for (final record in records) {
      if (record.deleted) {
        this.records.remove(record.id);
      } else {
        this.records[record.id] = record;
      }
    }
    await onWritten?.call();
  }
}
