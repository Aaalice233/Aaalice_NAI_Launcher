import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';

import 'record_review.dart';
import 'sync_test_device.dart';

const _shared = {'removed': 'v1', 'changed': 'v1', 'kept': 'v1'};

void main() {
  late Directory root;
  late UnreliableHeadBackend backend;
  var readers = 0;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-runner-');
    backend = UnreliableHeadBackend();
  });
  tearDown(() => root.delete(recursive: true));

  SyncTestDevice device(String name, Map<String, String> items) =>
      SyncTestDevice(backend, Directory('${root.path}/$name'), items);

  Future<Map<String, String>> cloudItems() async {
    final reader = device('reader-${readers++}', const {});
    await reader.coordinator.pullEverything();
    return reader.items;
  }

  String publishedId() => SnapshotHead.decode(backend.head!.bytes).snapshotId;

  /// Both devices were in sync until `there` removed one item, changed
  /// another, added a third and pushed.
  Future<(SyncTestDevice, SyncTestDevice)> divergedDevices() async {
    final here = device('here', _shared);
    final there = device('there', _shared);
    await here.coordinator.uploadLocal();
    await there.coordinator.pullEverything();
    there.items
      ..remove('removed')
      ..['changed'] = 'there'
      ..['new'] = 'there';
    await there.coordinator.uploadLocal();
    return (here, there);
  }

  /// Loses the connection for every HEAD read made while [device] is at
  /// [phase], and brings it back afterwards.
  Future<void> interruptAt(
    JournalPhase phase,
    SyncTestDevice device,
    Future<Object?> Function() operation,
  ) async {
    backend.offline = () async => await device.pendingPhase == phase;
    await expectLater(operation(), throwsA(_networkFailure));
    backend.offline = null;
  }

  /// Kills [device] at the first HEAD read for which [condition] holds.
  Future<void> killAtHeadRead(
    SyncTestDevice device,
    bool Function() condition,
    Future<Object?> Function() operation,
  ) async {
    final reading = Completer<void>();
    backend.offline = () {
      if (!condition()) return false;
      reading.complete();
      return Completer<bool>().future;
    };
    unawaited(operation());
    await reading.future;
    backend.offline = null;
    device.restart();
  }

  group('an operation stopped before it wrote local data', () {
    test('a pull leaves later edits alone', () async {
      final (here, _) = await divergedDevices();
      await interruptAt(
        JournalPhase.prepared,
        here,
        here.coordinator.pullEverything,
      );
      expect(here.items, _shared);

      here.items.updateAll((_, _) => 'edited');
      await here.coordinator.uploadLocal();

      expect(here.items, {for (final id in _shared.keys) id: 'edited'});
      expect(await cloudItems(), here.items);
    });

    test('a pull leaves items alone that were never pushed', () async {
      final (here, _) = await divergedDevices();
      here.items
        ..['changed'] = 'never pushed'
        ..['added'] = 'never pushed';
      final before = {...here.items};
      await interruptAt(
        JournalPhase.prepared,
        here,
        here.coordinator.pullEverything,
      );

      await here.coordinator.uploadLocal();

      expect(here.items, before);
      expect(await cloudItems(), before);
    });

    test('a pull can be repeated after its download expired locally', () async {
      final (here, there) = await divergedDevices();
      await interruptAt(
        JournalPhase.prepared,
        here,
        here.coordinator.pullEverything,
      );
      await for (final blob in Directory('${here.root.path}/blobs').list()) {
        await (blob as File).setLastModified(
          DateTime.now().subtract(const Duration(days: 30)),
        );
      }

      here.restart();
      await here.coordinator.pullEverything();

      expect(here.items, there.items);
    });

    final interruptions =
        <
          String,
          Future<void> Function(
            SyncTestDevice device,
            Future<Object?> Function(OperationToken token) operation,
          )
        >{
          'before it was published': (device, operation) => interruptAt(
            JournalPhase.committingHead,
            device,
            () => operation(OperationToken()),
          ),
          'after its answer got lost': (_, operation) async {
            backend.loseHeadResponse = true;
            await expectLater(
              operation(OperationToken()),
              throwsA(_networkFailure),
            );
          },
          'by a cancel right after publishing': (_, operation) async {
            final token = OperationToken();
            backend.cancelAfterHeadToken = token;
            await expectLater(
              operation(token),
              throwsA(isA<OperationCancelledException>()),
            );
          },
          'by a kill right after publishing': (device, operation) {
            final previous = publishedId();
            return killAtHeadRead(
              device,
              () => publishedId() != previous,
              () => operation(OperationToken()),
            );
          },
        };
    for (final MapEntry(key: moment, value: interrupt)
        in interruptions.entries) {
      test('a restore stopped $moment leaves later edits alone', () async {
        final here = device('here', _shared);
        final first = await here.coordinator.uploadLocal();
        here.items
          ..['changed'] = 'v2'
          ..['added'] = 'v2';
        await here.coordinator.uploadLocal();
        await interrupt(
          here,
          (token) => here.coordinator.restoreEverything(
            first.snapshotId,
            token: token,
          ),
        );
        expect(here.items, {..._shared, 'changed': 'v2', 'added': 'v2'});

        here.items['changed'] = 'edited';
        await here.coordinator.uploadLocal();

        expect(here.items, {..._shared, 'changed': 'edited', 'added': 'v2'});
        expect(await cloudItems(), here.items);
      });

      test('a merge stopped $moment starts over from current data', () async {
        final (here, _) = await divergedDevices();
        here.items
          ..['kept'] = 'before'
          ..['added'] = 'before';
        await interrupt(
          here,
          (token) => here.coordinator.synchronize(token: token),
        );

        here.items
          ..['kept'] = 'after'
          ..remove('added');
        await here.coordinator.synchronize();

        expect(here.items, {
          'changed': 'there',
          'kept': 'after',
          'new': 'there',
        });
        expect(await cloudItems(), here.items);
      });

      test('a merge stopped $moment reports a competing edit', () async {
        final (here, _) = await divergedDevices();
        here.items['added'] = 'here';
        await interrupt(
          here,
          (token) => here.coordinator.synchronize(token: token),
        );

        here.items['changed'] = 'edited';
        await expectLater(
          here.coordinator.synchronize(),
          throwsA(isA<DeferredSyncConflictException>()),
        );

        expect(here.items, {..._shared, 'changed': 'edited', 'added': 'here'});
      });
    }

    test('a push is not published by the pull that follows', () async {
      final (here, there) = await divergedDevices();
      here.items['added'] = 'here';
      await interruptAt(
        JournalPhase.committingHead,
        here,
        here.coordinator.uploadLocal,
      );

      await here.coordinator.pullEverything();

      expect(here.items, there.items);
      expect(await cloudItems(), there.items);
    });

    test('a repeated push publishes once and reuses stored objects', () async {
      final here = device('here', _shared);
      backend.loseFirstObjectResponse = true;
      await expectLater(
        here.coordinator.uploadLocal(),
        throwsA(_networkFailure),
      );
      expect(backend.objects, hasLength(1));

      final repeated = await here.coordinator.uploadLocal();

      expect(await backend.listSnapshotIds(), [repeated.snapshotId]);
      expect(publishedId(), repeated.snapshotId);
      expect(backend.putAttempts.values, everyElement(hasLength(1)));
    });

    test('is closed without marking local data for a rollback', () async {
      final (here, _) = await divergedDevices();
      final journal = _RecordingJournal(here.journal.file);
      final coordinator = SyncCoordinator(
        backend: backend,
        dataSource: here.source,
        journalStore: journal,
      );

      await interruptAt(
        JournalPhase.prepared,
        here,
        coordinator.pullEverything,
      );

      expect(journal.phases, [JournalPhase.prepared, JournalPhase.completed]);
      expect(await here.journal.read(), isNull);
    });

    test('a push whose answer got lost still becomes the base', () async {
      final here = device('here', _shared);
      backend.loseHeadResponse = true;
      await expectLater(
        here.coordinator.uploadLocal(),
        throwsA(_networkFailure),
      );
      final published = publishedId();
      expect(await here.source.readBase(), isNull);

      await here.coordinator.recoverPending();

      expect(
        (await here.source.readBase())!.records,
        (await here.source.captureLocal()).records,
      );
      expect(await here.journal.read(), isNull);
      expect(publishedId(), published);
    });
  });

  group('an interrupted restore that is confirmed again', () {
    Future<(SyncTestDevice, String, Set<String>)> interruptedRestore() async {
      final here = device('here', _shared);
      final first = await here.coordinator.uploadLocal();
      here.items['changed'] = 'v2';
      await here.coordinator.uploadLocal();
      final review = await here.coordinator.previewRestore(first.snapshotId);
      await interruptAt(
        JournalPhase.committingHead,
        here,
        () => here.coordinator.restore(
          first.snapshotId,
          accepted: review.everyId,
        ),
      );
      return (here, first.snapshotId, review.everyId);
    }

    test('uses the reviewed preview when nothing changed', () async {
      final (here, first, accepted) = await interruptedRestore();

      final restored = await here.coordinator.restore(
        first,
        accepted: accepted,
      );

      expect(here.items, _shared);
      expect(publishedId(), restored.snapshotId);
      expect(await here.source.readRestorePreview(first), isNull);
    });

    test('keeps what was edited after the review', () async {
      final (here, first, accepted) = await interruptedRestore();
      here.items['changed'] = 'edited';

      final restored = await here.coordinator.restore(
        first,
        accepted: accepted,
      );

      expect(restored.keptIds, {'items/changed'});
      expect(here.items, {..._shared, 'changed': 'edited'});
      expect(await cloudItems(), here.items);
    });
  });

  group('an operation that had started writing local data', () {
    test('is finished before the next one after a crash', () async {
      final (here, there) = await divergedDevices();
      await here.crashWhileWriting(here.coordinator.pullEverything);
      expect(await here.pendingPhase, JournalPhase.applyStarted);
      expect(here.items, isNot(_shared));
      expect(here.items, isNot(there.items));

      await here.coordinator.uploadLocal();

      expect(here.items, there.items);
      expect(await cloudItems(), there.items);
    });

    test('is finished before the next one when it also published', () async {
      final here = device('here', _shared);
      final first = await here.coordinator.uploadLocal();
      here.items
        ..['changed'] = 'v2'
        ..['added'] = 'v2';
      await here.coordinator.uploadLocal();
      await here.crashWhileWriting(
        () => here.coordinator.restoreEverything(first.snapshotId),
      );
      expect(await here.pendingPhase, JournalPhase.applyStarted);

      await here.coordinator.uploadLocal();

      expect(here.items, _shared);
      expect(await cloudItems(), _shared);
    });

    for (final killed in [false, true]) {
      final ending = killed ? 'a second crash' : 'a lost connection';

      /// Rolls the half-written data back, then stops again.
      Future<void> stopAfterRollback(SyncTestDevice device) async {
        if (killed) {
          return killAtHeadRead(
            device,
            () => true,
            device.coordinator.uploadLocal,
          );
        }
        backend.offline = () => true;
        await expectLater(
          device.coordinator.uploadLocal(),
          throwsA(_networkFailure),
        );
        backend.offline = null;
      }

      test('leaves edits alone after a rollback and $ending', () async {
        final (here, _) = await divergedDevices();
        await here.crashWhileWriting(here.coordinator.pullEverything);
        await stopAfterRollback(here);
        expect(here.items, _shared);

        here.items['changed'] = 'edited';
        await here.coordinator.uploadLocal();

        expect(here.items, {..._shared, 'changed': 'edited'});
        expect(await cloudItems(), here.items);
      });

      test('stays published after a rollback and $ending', () async {
        final (here, _) = await divergedDevices();
        here.items
          ..['kept'] = 'before'
          ..['added'] = 'before';
        final before = {...here.items};
        await here.crashWhileWriting(here.coordinator.synchronize);
        await stopAfterRollback(here);
        expect(here.items, before);

        here.items
          ..['kept'] = 'after'
          ..remove('added');
        await here.coordinator.synchronize();

        expect(here.items, {
          'changed': 'there',
          'kept': 'after',
          'new': 'there',
        });
        expect(await cloudItems(), here.items);
      });
    }

    test('is undone when a pull is cancelled', () async {
      final (here, _) = await divergedDevices();
      here.items['added'] = 'never pushed';
      final before = {...here.items};
      final token = OperationToken();

      await expectLater(
        here.coordinator.pullEverything(
          token: token,
          onProgress: (progress) {
            if (progress.phase == SyncPhase.applying) token.cancel();
          },
        ),
        throwsA(isA<OperationCancelledException>()),
      );

      expect(here.items, before);
      expect(await here.journal.read(), isNull);
    });

    test('gives way once another device has moved on', () async {
      final (here, there) = await divergedDevices();
      await here.crashWhileWriting(here.coordinator.pullEverything);
      there.items['changed'] = 'there again';
      await there.coordinator.uploadLocal();

      await here.coordinator.pullEverything();

      expect(here.items, there.items);
    });

    for (final failure in [
      CloudBackendErrorKind.network,
      CloudBackendErrorKind.rateLimited,
    ]) {
      test(
        'is kept when only its last check failed: ${failure.name}',
        () async {
          final (here, there) = await divergedDevices();
          backend
            ..failure = failure
            ..offline = () => here.items['changed'] == 'there';
          await expectLater(
            here.coordinator.pullEverything(),
            throwsA(
              isA<CloudBackendException>().having(
                (error) => error.kind,
                'kind',
                failure,
              ),
            ),
          );
          backend.offline = null;
          expect(here.items, there.items);

          here.items
            ..['changed'] = 'edited'
            ..['removed'] = 'back again';
          final edited = {...here.items};
          await here.coordinator.uploadLocal();

          expect(here.items, edited);
          expect(await cloudItems(), edited);
        },
      );
    }
  });
}

class _RecordingJournal extends JournalStore {
  _RecordingJournal(super.file);

  final List<JournalPhase> phases = [];

  @override
  Future<void> write(SyncJournal journal) {
    phases.add(journal.phase);
    return super.write(journal);
  }
}

final Matcher _networkFailure = isA<CloudBackendException>().having(
  (error) => error.kind,
  'kind',
  CloudBackendErrorKind.network,
);
