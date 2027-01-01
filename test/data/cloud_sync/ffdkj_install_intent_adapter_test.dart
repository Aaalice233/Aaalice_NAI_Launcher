import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';

import 'review/review_test_device.dart' show MemorySettings;

void main() {
  late MemorySettings settings;
  late bool installed;
  late FfdkjInstallIntentAdapter adapter;

  setUp(() {
    settings = MemorySettings();
    installed = false;
    adapter = FfdkjInstallIntentAdapter(settings, isInstalled: () => installed);
  });

  const flag = StorageKeys.cloudSyncPendingFfdkjInstall;
  PortableSyncRecord intent({bool deleted = false}) => PortableSyncRecord(
    adapterId: adapter.id,
    id: 'install',
    kind: 'intent',
    data: deleted
        ? const {}
        : const {'installed': true, 'requiresConfirmation': true},
    deleted: deleted,
  );

  test(
    'exports intent and records pending confirmation without installing',
    () async {
      installed = true;
      final records = await adapter.exportRecords().toList();
      expect(records, hasLength(1));
      expect(records.single.resource, isNull);
      expect(
        records.single.data.keys,
        containsAll(['installed', 'requiresConfirmation']),
      );
      expect(records.single.data.toString(), isNot(contains('sqlite')));

      installed = false;
      await adapter.preflight(records);
      await adapter.apply(records);
      expect(settings.values, {flag: true});
    },
  );

  test('installed target does not create a pending intent', () async {
    installed = true;

    await adapter.apply([intent()]);

    expect(settings.values, isEmpty);
    expect(await adapter.takeUndoNotes([intent()]), isEmpty);
  });

  test('undoing a pull withdraws only the question that it asked', () async {
    final incoming = [intent()];
    final replaced = [intent(deleted: true)];
    Future<CloudSyncUndoNotes> pull() async {
      final notes = await adapter.takeUndoNotes(incoming);
      await adapter.apply(incoming);
      return notes;
    }

    final notes = await pull();
    await adapter.undo(const [], notes);
    await adapter.undo(replaced, null);
    expect(settings.values, {flag: true});
    await adapter.undo(replaced, notes);
    expect(settings.values, isEmpty);

    settings.values[flag] = true;
    await adapter.undo(replaced, await pull());
    expect(settings.values, {flag: true});
  });
}
