import 'dart:async';
import 'dart:io';

import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';

import 'coordinator_test_backend.dart';

/// One installation syncing plain text items through the real data source.
/// [items] and the files below [root] outlive [restart]; nothing else does.
class SyncTestDevice {
  SyncTestDevice(this.backend, this.root, Map<String, String> items)
    : items = {...items} {
    restart();
  }

  CloudSyncBackend backend;
  final Directory root;
  final Map<String, String> items;
  late AppCloudSyncDataSource source;
  late SyncCoordinator coordinator;
  Future<void> Function()? _onFirstItemWritten;

  JournalStore get journal => JournalStore(File('${root.path}/journal.json'));

  Future<JournalPhase?> get pendingPhase async => (await journal.read())?.phase;

  void restart({CloudSyncBackend? backend}) {
    if (backend != null) this.backend = backend;
    _onFirstItemWritten = null;
    source = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([_ItemsAdapter(this)]),
      root: root,
    );
    coordinator = SyncCoordinator(
      backend: this.backend,
      dataSource: source,
      journalStore: journal,
    );
  }

  /// Runs [operation] until its first local item is written, then restarts as
  /// if the process had been killed there.
  Future<void> crashWhileWriting(Future<Object?> Function() operation) async {
    final written = Completer<void>();
    _onFirstItemWritten = () {
      written.complete();
      return Completer<void>().future;
    };
    unawaited(operation());
    await written.future;
    restart();
  }
}

class _ItemsAdapter extends ValidatingCloudSyncDataAdapter {
  _ItemsAdapter(this.device);

  final SyncTestDevice device;

  @override
  String get id => 'items';

  @override
  Set<String> get allowedKinds => const {'item'};

  @override
  Stream<PortableSyncRecord> exportRecords() => Stream.fromIterable([
    for (final entry in device.items.entries)
      PortableSyncRecord(
        adapterId: id,
        id: entry.key,
        kind: 'item',
        data: {'text': entry.value},
      ),
  ]);

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    final interrupt = device._onFirstItemWritten;
    for (final record in records) {
      if (record.deleted) {
        device.items.remove(record.id);
      } else {
        device.items[record.id] = record.data['text']! as String;
      }
      await interrupt?.call();
    }
  }
}

/// Fails HEAD reads like a dropped connection for as long as [offline] holds.
class UnreliableHeadBackend extends CoordinatorTestBackend {
  FutureOr<bool> Function()? offline;

  @override
  Future<CloudHeadRead?> readHead() async {
    if (await offline?.call() ?? false) {
      throw const CloudBackendException(
        CloudBackendErrorKind.network,
        'simulated connection loss',
      );
    }
    return super.readHead();
  }
}
