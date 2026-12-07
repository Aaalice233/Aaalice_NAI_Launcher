import 'dart:io';

import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/merge.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('concurrent delete and edit is a conflict, not silent deletion', () {
    const merger = ThreeWayMerger<String>(isBinary: _notBinary);
    const old = SyncRecord(id: 'item', value: 'old');
    const deleted = SyncRecord<String>(id: 'item', value: null, deleted: true);
    const edited = SyncRecord(id: 'item', value: 'edited');

    final result = merger.merge(
      base: const {'item': old},
      local: const {'item': deleted},
      remote: const {'item': edited},
    );
    expect(result.records, isEmpty);
    expect(result.conflicts.single.id, 'item');
  });

  test('a tombstone propagates when the other side is unchanged', () {
    const merger = ThreeWayMerger<String>(isBinary: _notBinary);
    const old = SyncRecord(id: 'item', value: 'old');
    const deleted = SyncRecord<String>(id: 'item', value: null, deleted: true);
    final result = merger.merge(
      base: const {'item': old},
      local: const {'item': deleted},
      remote: const {'item': old},
    );
    expect(result.records['item']!.deleted, isTrue);
    expect(result.conflicts, isEmpty);
  });

  test('binary conflicts default to deterministic keepBoth', () {
    const merger = ThreeWayMerger<String>(isBinary: _binary);
    final result = merger.merge(
      base: const {'image': SyncRecord(id: 'image', value: 'base')},
      local: const {'image': SyncRecord(id: 'image', value: 'local')},
      remote: const {'image': SyncRecord(id: 'image', value: 'remote')},
    );
    expect(result.conflicts, isEmpty);
    expect(
      result.records.keys,
      containsAll([
        'image',
        'image.remote-${'remote'.hashCode.toUnsigned(32).toRadixString(16).padLeft(8, '0')}',
      ]),
    );
  });

  test('journal atomically persists states and original errors', () async {
    final directory = await Directory.systemTemp.createTemp(
      'cloud-sync-journal-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final store = JournalStore(File('${directory.path}/journal.json'));
    var journal = SyncJournal(
      operationId: 'operation',
      operation: JournalOperation.synchronize,
      phase: JournalPhase.prepared,
      updatedAt: DateTime.utc(2025),
      snapshotId: 'snapshot',
      targetFingerprint:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      expectedRevision: null,
      uploadRequired: true,
    );
    await store.write(journal);
    journal = journal.copyWith(
      phase: JournalPhase.rollbackStarted,
      error: StateError('original'),
      stackTrace: StackTrace.current,
    );
    await store.write(journal);

    final recovered = await store.read();
    expect(recovered!.phase, JournalPhase.rollbackStarted);
    expect(recovered.error, contains('original'));
    expect(await File('${directory.path}/journal.json.part').exists(), isFalse);
  });

  test('journal object checkpoint is a canonical sorted set', () {
    final high = List.filled(64, 'f').join();
    final low = List.filled(64, '0').join();
    expect(
      () => SyncJournal(
        operationId: 'operation',
        operation: JournalOperation.uploadLocal,
        phase: JournalPhase.uploadingObjects,
        updatedAt: DateTime.utc(2025),
        snapshotId: 'snapshot',
        targetFingerprint:
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        expectedRevision: null,
        uploadRequired: true,
        completedObjectIds: [high, low],
      ),
      throwsA(isA<CloudFormatException>()),
    );
  });

  test('legacy and unknown journal values are rejected, never guessed', () {
    expect(
      () => SyncJournal.fromJson({
        'version': 1,
        'operationId': 'operation',
        'state': 'staging',
        'updatedAt': DateTime.utc(2025).toIso8601String(),
        'data': {'operation': 'unknown'},
        'error': null,
        'stackTrace': null,
      }),
      throwsA(isA<CloudFormatException>()),
    );
    final valid = SyncJournal(
      operationId: 'operation',
      operation: JournalOperation.synchronize,
      phase: JournalPhase.prepared,
      updatedAt: DateTime.utc(2025),
      snapshotId: 'snapshot',
      targetFingerprint:
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      expectedRevision: null,
      uploadRequired: true,
    ).toJson();
    expect(
      () => SyncJournal.fromJson({...valid, 'operation': 'unknown'}),
      throwsA(isA<CloudFormatException>()),
    );
  });
  test(
    'ThreeWayMerger 256-case truth table is total and satisfies algebraic laws',
    () {
      const merger = ThreeWayMerger<String>(isBinary: _notBinary);
      const id = 'doc';
      const states = <SyncRecord<String>?>[
        null, // absent
        SyncRecord<String>(id: id, value: null, deleted: true), // tombstone
        SyncRecord<String>(id: id, value: 'v1'), // live v1
        SyncRecord<String>(id: id, value: 'v2'), // live v2
      ];
      var cases = 0;

      for (final base in states) {
        for (final local in states) {
          for (final remote in states) {
            for (final choice in ConflictChoice.values) {
              cases++;
              final baseMap = base == null
                  ? const <String, SyncRecord<String>>{}
                  : {id: base};
              final localMap = local == null
                  ? const <String, SyncRecord<String>>{}
                  : {id: local};
              final remoteMap = remote == null
                  ? const <String, SyncRecord<String>>{}
                  : {id: remote};

              final result = merger.merge(
                base: baseMap,
                local: localMap,
                remote: remoteMap,
                resolve: (_) => choice,
              );

              final leftChanged = local != base;
              final rightChanged = remote != base;
              final label =
                  'base=$base local=$local remote=$remote choice=$choice';

              if (!leftChanged && !rightChanged) {
                expect(result.conflicts, isEmpty, reason: label);
                expect(result.records[id], base, reason: label);
              } else if (leftChanged && !rightChanged) {
                expect(result.conflicts, isEmpty, reason: label);
                expect(
                  result.records[id],
                  local ?? const SyncRecord<String>(id: id, value: null, deleted: true),
                  reason: label,
                );
              } else if (!leftChanged && rightChanged) {
                expect(result.conflicts, isEmpty, reason: label);
                expect(
                  result.records[id],
                  remote ?? const SyncRecord<String>(id: id, value: null, deleted: true),
                  reason: label,
                );
              } else if (local == remote) {
                expect(result.conflicts, isEmpty, reason: label);
                expect(result.records[id], local, reason: label);
              } else {
                final deletionConflict =
                    (local?.deleted ?? true) || (remote?.deleted ?? true);
                switch (choice) {
                  case ConflictChoice.local:
                    expect(result.conflicts, isEmpty, reason: label);
                    expect(
                      result.records[id],
                      local ??
                          const SyncRecord<String>(
                            id: id,
                            value: null,
                            deleted: true,
                          ),
                      reason: label,
                    );
                  case ConflictChoice.remote:
                    expect(result.conflicts, isEmpty, reason: label);
                    expect(
                      result.records[id],
                      remote ??
                          const SyncRecord<String>(
                            id: id,
                            value: null,
                            deleted: true,
                          ),
                      reason: label,
                    );
                  case ConflictChoice.keepBoth:
                    if (deletionConflict) {
                      expect(result.records, isEmpty, reason: label);
                      expect(result.conflicts, hasLength(1), reason: label);
                    } else {
                      expect(result.conflicts, isEmpty, reason: label);
                      expect(result.records[id], local, reason: label);
                      expect(result.records.length, 2, reason: label);
                      final copied = result.records.entries
                          .singleWhere((entry) => entry.key != id)
                          .value;
                      expect(copied.value, remote!.value, reason: label);
                      expect(copied.deleted, isFalse, reason: label);
                    }
                  case ConflictChoice.defer:
                    expect(result.records, isEmpty, reason: label);
                    expect(result.conflicts, hasLength(1), reason: label);
                }
              }
            }
          }
        }
      }

      expect(cases, 256);
    },
  );
}

bool _notBinary(SyncRecord<String>? _) => false;
bool _binary(SyncRecord<String>? _) => true;
