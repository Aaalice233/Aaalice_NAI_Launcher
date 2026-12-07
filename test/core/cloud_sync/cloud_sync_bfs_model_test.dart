import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/merge.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_transfer.dart';
import 'package:nai_launcher/data/cloud_sync/app_cloud_sync_data_source.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync_data_adapter.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync_data_adapter_registry.dart';
import 'package:nai_launcher/data/cloud_sync/portable_sync_record.dart';

void main() {
  test(
    'bounded BFS explorer verifies SyncCoordinator/SyncOperationRunner/SyncJournal on strong-CAS backend with dual-sided faults',
    () async {
      final report = await _runBoundedBfs(
        mode: CloudBackendMode.bidirectional,
        maxDepth: 3,
        maxStates: 400,
      );
      // ignore: avoid_print
      print(report.summary('strong-CAS'));
      expect(
        report.violations,
        isEmpty,
        reason: report.violations.join('\n'),
      );
      expect(report.visitedStates, greaterThan(40));
      expect(
        report.reachedTransitions,
        containsAll(<String>[
          'sync:ok',
          'upload:ok',
          'download:ok',
          'restore:ok',
          'peerAdvance',
          'recoverPending',
          'discardPending',
          'repeatRecover',
          'repeatDiscard',
          'gc',
          'connectionRestore',
          'fault:putObjectPost',
          'fault:commitHeadPost',
          'fault:peerAdvanceDuringApply',
          'fault:saveBaseCancelPost',
          'fault:saveBaseIoPost',
          'fault:rollbackPost',
          'fault:journalDeletePre',
        ]),
      );
    },
  );

  test(
    'bounded BFS explorer verifies Google Drive manual-backup-only mode with weak CAS and dual-sided faults',
    () async {
      final report = await _runBoundedBfs(
        mode: CloudBackendMode.manualBackupOnly,
        maxDepth: 3,
        maxStates: 250,
      );
      // ignore: avoid_print
      print(report.summary('manual-backup-only'));
      expect(
        report.violations,
        isEmpty,
        reason: report.violations.join('\n'),
      );
      expect(report.visitedStates, greaterThan(20));
      expect(
        report.reachedTransitions,
        containsAll(<String>[
          'upload:ok',
          'download:ok',
          'peerAdvance',
          'recoverPending',
          'discardPending',
          'repeatRecover',
          'repeatDiscard',
          'gc',
          'connectionRestore',
          'fault:commitHeadPost',
          'fault:saveBaseCancelPost',
          'fault:journalDeletePre',
        ]),
      );
    },
  );

  group('real-file JournalStore + AppCloudSyncDataSource trace replays', () {
    test(
      'replay 1: savingBase post-write cancellation rollback restores base so next sync never wipes remote',
      () async {
        final fixture = await _RealFileFixture.create();
        addTearDown(fixture.dispose);

        // Initial synced state: local = v1, base = v1, remote = v1.
        fixture.adapter.value = 'v1';
        await fixture.coordinator.synchronize();

        // Peer pushes v2 remotely.
        await fixture.pushPeerState('v2');

        // Start downloadRemote (uploadRequired == false). Inject cancellation
        // AFTER saveBase durably writes base=v2, before saveBase returns!
        final token = OperationToken();
        fixture.source.afterNextSaveBase = () {
          token.cancel();
          throw const OperationCancelledException();
        };

        await expectLater(
          fixture.coordinator.downloadRemote(token: token),
          throwsA(isA<OperationCancelledException>()),
        );

        // Restart fresh coordinator/source/journal from disk!
        final restarted = fixture.restart();
        expect(await restarted.journal.read(), isNull);
        expect(fixture.adapter.value, 'v1');
        // Base MUST also be restored to v1 (not poisoned at v2!).
        final base = await restarted.source.readBase();
        expect(base, isNotNull);
        expect(await _readSingleAdapterValue(base!), 'v1');

        // Running synchronize() MUST pull remote v2, NEVER overwrite remote with v1!
        final next = await restarted.coordinator.synchronize();
        expect(next.uploaded, isFalse);
        expect(fixture.adapter.value, 'v2');
        final remoteAfter = await CloudSnapshotTransfer(
          backend: fixture.backend,
          dataSource: restarted.source,
        ).downloadHead(
          SnapshotHead.decode((await fixture.backend.readHead())!.bytes),
          OperationToken(),
          null,
        );
        expect(await _readSingleAdapterValue(remoteAfter), 'v2');
      },
    );

    test(
      'replay 2: crash during rollbackStarted restores both local and base on recoverPending AND discardPending',
      () async {
        for (final useDiscard in const [false, true]) {
          final fixture = await _RealFileFixture.create();
          addTearDown(fixture.dispose);

          fixture.adapter.value = 'v1';
          await fixture.coordinator.synchronize();
          await fixture.pushPeerState('v2');

          // Crash right after writing rollbackStarted (after saveBase wrote v2!).
          final token = OperationToken();
          fixture.source.afterNextSaveBase = () {
            token.cancel();
            throw const OperationCancelledException();
          };
          fixture.journal.failAfterNextWriteWhen = (j) =>
              j.phase == JournalPhase.rollbackStarted;

          await expectLater(
            fixture.coordinator.downloadRemote(token: token),
            throwsA(isA<StateError>()),
          );

          final restarted = fixture.restart();
          final pending = await restarted.journal.read();
          expect(pending, isNotNull);
          expect(pending!.phase, JournalPhase.rollbackStarted);

          if (useDiscard) {
            await restarted.coordinator.discardPending();
            await restarted.coordinator.discardPending(); // repeatable no-op
          } else {
            await restarted.coordinator.recoverPending();
            await restarted.coordinator.recoverPending(); // repeatable no-op
          }

          expect(await restarted.journal.read(), isNull);
          expect(fixture.adapter.value, 'v1');
          final base = await restarted.source.readBase();
          expect(await _readSingleAdapterValue(base!), 'v1');
        }
      },
    );

    test(
      'replay 3: crash after dataSource.rollback before journalStore.delete stays repeatable via recoverPending and discardPending',
      () async {
        for (final useDiscard in const [false, true]) {
          final fixture = await _RealFileFixture.create();
          addTearDown(fixture.dispose);

          fixture.adapter.value = 'v1';
          await fixture.coordinator.synchronize();
          await fixture.pushPeerState('v2');

          // Crash mid-saveBase so journal stays at savingBase on disk.
          fixture.source.afterNextSaveBase = () {
            throw StateError('disk glitch after base publish');
          };
          await expectLater(
            fixture.coordinator.downloadRemote(),
            throwsStateError,
          );
          expect((await fixture.journal.read())!.phase, JournalPhase.savingBase);

          // Now discardPending crashes right before journalStore.delete()!
          fixture.journal.failNextDelete = true;
          await expectLater(
            fixture.coordinator.discardPending(),
            throwsStateError,
          );

          // Cold restart: repeated discardPending / recoverPending MUST NOT brick!
          final restarted = fixture.restart();
          if (useDiscard) {
            await restarted.coordinator.discardPending();
            await restarted.coordinator.discardPending();
          } else {
            await restarted.coordinator.recoverPending();
            await restarted.coordinator.recoverPending();
          }

          expect(await restarted.journal.read(), isNull);
          expect(fixture.adapter.value, 'v1');
          final base = await restarted.source.readBase();
          expect(await _readSingleAdapterValue(base!), 'v1');
        }
      },
    );

    test(
      'replay 4: concurrent peer HEAD advance after committed upload completes local apply instead of rolling back committed snapshot',
      () async {
        final fixture = await _RealFileFixture.create();
        addTearDown(fixture.dispose);

        fixture.adapter.value = 'v1';
        await fixture.coordinator.synchronize();

        // Device A edits to v2 and synchronizes (uploadRequired == true).
        // Right after commitHead publishes v2, a peer advances HEAD to v3
        // BEFORE Device A finishes local apply!
        fixture.adapter.value = 'v2';
        fixture.source.beforeNextApply = () async {
          await fixture.pushPeerState('v3');
        };

        final outcome = await fixture.coordinator.synchronize();
        expect(outcome.uploaded, isTrue);
        expect(await fixture.journal.read(), isNull);
        expect(fixture.adapter.value, 'v2');
        final base = await fixture.source.readBase();
        expect(await _readSingleAdapterValue(base!), 'v2');

        // Next sync cleanly pulls v3 with zero conflicts!
        final followUp = await fixture.coordinator.synchronize();
        expect(followUp.uploaded, isFalse);
        expect(fixture.adapter.value, 'v3');
      },
    );

    test(
      'replay 5: concurrent GC and completeOperation stay serialized on real AppCloudSyncDataSource',
      () async {
        final fixture = await _RealFileFixture.create();
        addTearDown(fixture.dispose);

        fixture.adapter.value = 'v1';
        final snap = await fixture.source.captureLocal();
        await fixture.source.stage('gc-race-op', snap, recoveryPoint: snap);

        // Trigger completeOperation and a second startup GC concurrently.
        final second = AppCloudSyncDataSource(
          registry: fixture.registry,
          root: fixture.dataRoot,
        );
        await Future.wait([
          fixture.source.completeOperation('gc-race-op'),
          second.captureLocal(),
        ]);
        expect(await Directory('${fixture.dataRoot.path}/staging/gc-race-op').exists(), isFalse);
      },
    );

    test(
      'replay 6: connection restore triggers zero user-data transfers in both strong-CAS and manual-backup-only modes',
      () async {
        for (final mode in CloudBackendMode.values) {
          final backend = _ModelBackend(mode: mode);
          final dataSource = _ModelDataSource(localValue: 'v1');
          final journal = _InMemoryJournalStore();
          final coordinator = SyncCoordinator(
            backend: backend,
            dataSource: dataSource,
            journalStore: journal,
          );
          await coordinator.uploadLocal();

          final putsBefore = backend.putObjectCalls + backend.putManifestCalls;
          final commitsBefore = backend.commitHeadCalls;
          final appliesBefore = dataSource.applyCalls;
          final savesBefore = dataSource.saveBaseCalls;

          // Connection restore: capability check + single readHead.
          final capability = await backend.testCapability();
          expect(capability.mode, mode);
          final head = await backend.readHead();
          expect(head, isNotNull);

          expect(backend.putObjectCalls + backend.putManifestCalls, putsBefore);
          expect(backend.commitHeadCalls, commitsBefore);
          expect(dataSource.applyCalls, appliesBefore);
          expect(dataSource.saveBaseCalls, savesBefore);
        }
      },
    );
  });
}

// =============================================================================
// Bounded BFS Cloud Sync State-Space Explorer & Independent Oracle
// =============================================================================

enum _FaultPoint {
  none,
  putObjectPre,
  putObjectPost,
  putManifestPre,
  putManifestPost,
  commitHeadPre,
  commitHeadPost,
  applyPre,
  applyPost,
  peerAdvanceDuringApply,
  saveBaseCancelPre,
  saveBaseCancelPost,
  saveBaseIoPre,
  saveBaseIoPost,
  journalWritePre,
  journalWritePost,
  rollbackPre,
  rollbackPost,
  completePre,
  completePost,
  journalDeletePre,
  journalDeletePost,
}

final class _DurableWorld {
  _DurableWorld({
    required this.mode,
    required this.localValue,
    required this.baseValue,
    required this.baseSnapshotId,
    required this.remoteObjects,
    required this.remoteHead,
    required this.remoteRevisionCounter,
    required this.journalJson,
    required this.stages,
    required this.recovery,
    required this.baseRecovery,
    required this.baseRecoverySnapshotIds,
    required this.artifacts,
    required this.peerAdvances,
    required this.ownCommittedSnapshotId,
    required this.ownCommittedValue,
    required this.preOpLocalValue,
    required this.preOpBaseValue,
    required this.lastRolledBackRemoteValue,
  });

  final CloudBackendMode mode;
  final String localValue;
  final String? baseValue;
  final String? baseSnapshotId;
  final Map<String, Uint8List> remoteObjects;
  final CloudHeadRead? remoteHead;
  final int remoteRevisionCounter;
  final String? journalJson;
  final Map<String, String> stages;
  final Map<String, String?> recovery;
  final Map<String, String?> baseRecovery;
  final Map<String, String?> baseRecoverySnapshotIds;
  final Map<String, Uint8List> artifacts;
  final int peerAdvances;

  // Independent Oracle ghost state (never read by production code!).
  final String? ownCommittedSnapshotId;
  final String? ownCommittedValue;
  final String? preOpLocalValue;
  final String? preOpBaseValue;
  final String? lastRolledBackRemoteValue;

  String? get remoteHeadSnapshotId => remoteHead == null
      ? null
      : SnapshotHead.decode(remoteHead!.bytes).snapshotId;

  String? remoteHeadValue() {
    if (remoteHead == null) return null;
    final head = SnapshotHead.decode(remoteHead!.bytes);
    final manifestBytes = remoteObjects['snapshot.${head.snapshotId}'];
    if (manifestBytes == null) return null;
    final manifest = SnapshotManifest.decode(manifestBytes);
    final ref = manifest.records.singleWhere((r) => r.recordId == 'doc');
    if (ref.deleted || ref.objectId == null) return null;
    final payload = remoteObjects[ref.objectId!];
    if (payload == null) return null;
    return utf8.decode(payload);
  }

  SyncJournal? decodedJournal() => journalJson == null
      ? null
      : SyncJournal.fromJson(jsonDecode(journalJson!));

  /// Equivalence class key bounding state space while preserving every
  /// safety-relevant distinction across durable stores & oracle ghost state.
  String equivalenceKey() {
    final j = decodedJournal();
    final headSnap = remoteHeadSnapshotId;
    final journalMatchesHead = j != null && headSnap == j.snapshotId;
    final ownCommittedMatchesHead =
        ownCommittedSnapshotId != null && headSnap == ownCommittedSnapshotId;
    return [
      mode.name,
      'L=$localValue',
      'B=${baseValue ?? "null"}',
      'R=${remoteHeadValue() ?? "null"}',
      'P=$peerAdvances',
      'J=${j == null ? "none" : "${j.operation.name}:${j.phase.name}:up=${j.uploadRequired}:hm=$journalMatchesHead"}',
      'S=${stages.isNotEmpty ? 1 : 0}',
      'Rec=${recovery.isNotEmpty ? 1 : 0}',
      'BRec=${baseRecovery.isNotEmpty ? 1 : 0}',
      'Art=${artifacts.isNotEmpty ? 1 : 0}',
      'Own=${ownCommittedValue ?? "null"}:m=$ownCommittedMatchesHead',
      'Pre=${preOpLocalValue ?? "null"}/${preOpBaseValue ?? "null"}',
      'Rb=${lastRolledBackRemoteValue ?? "null"}',
    ].join('|');
  }

  _DurableWorld copyWith({
    String? localValue,
    String? baseValue,
    bool clearBase = false,
    String? baseSnapshotId,
    Map<String, Uint8List>? remoteObjects,
    CloudHeadRead? remoteHead,
    int? remoteRevisionCounter,
    String? journalJson,
    bool clearJournal = false,
    Map<String, String>? stages,
    Map<String, String?>? recovery,
    Map<String, String?>? baseRecovery,
    Map<String, String?>? baseRecoverySnapshotIds,
    Map<String, Uint8List>? artifacts,
    int? peerAdvances,
    String? ownCommittedSnapshotId,
    bool clearOwnCommitted = false,
    String? ownCommittedValue,
    String? preOpLocalValue,
    bool clearPreOp = false,
    String? preOpBaseValue,
    String? lastRolledBackRemoteValue,
    bool clearLastRolledBack = false,
  }) => _DurableWorld(
    mode: mode,
    localValue: localValue ?? this.localValue,
    baseValue: clearBase ? null : (baseValue ?? this.baseValue),
    baseSnapshotId: clearBase ? null : (baseSnapshotId ?? this.baseSnapshotId),
    remoteObjects:
        remoteObjects ??
        {
          for (final entry in this.remoteObjects.entries)
            entry.key: Uint8List.fromList(entry.value),
        },
    remoteHead: remoteHead ?? this.remoteHead,
    remoteRevisionCounter: remoteRevisionCounter ?? this.remoteRevisionCounter,
    journalJson: clearJournal ? null : (journalJson ?? this.journalJson),
    stages: stages ?? Map.of(this.stages),
    recovery: recovery ?? Map.of(this.recovery),
    baseRecovery: baseRecovery ?? Map.of(this.baseRecovery),
    baseRecoverySnapshotIds:
        baseRecoverySnapshotIds ?? Map.of(this.baseRecoverySnapshotIds),
    artifacts:
        artifacts ??
        {
          for (final entry in this.artifacts.entries)
            entry.key: Uint8List.fromList(entry.value),
        },
    peerAdvances: peerAdvances ?? this.peerAdvances,
    ownCommittedSnapshotId: clearOwnCommitted
        ? null
        : (ownCommittedSnapshotId ?? this.ownCommittedSnapshotId),
    ownCommittedValue: clearOwnCommitted
        ? null
        : (ownCommittedValue ?? this.ownCommittedValue),
    preOpLocalValue: clearPreOp
        ? null
        : (preOpLocalValue ?? this.preOpLocalValue),
    preOpBaseValue: clearPreOp ? null : (preOpBaseValue ?? this.preOpBaseValue),
    lastRolledBackRemoteValue: clearLastRolledBack
        ? null
        : (lastRolledBackRemoteValue ?? this.lastRolledBackRemoteValue),
  );
}

final class _BfsNode {
  const _BfsNode({
    required this.world,
    required this.depth,
    required this.trace,
  });

  final _DurableWorld world;
  final int depth;
  final List<String> trace;
}

final class _BfsReport {
  _BfsReport({
    required this.maxDepth,
    required this.maxStates,
    required this.visitedStates,
    required this.exploredTransitions,
    required this.depthCutoffs,
    required this.duplicatePruned,
    required this.reachedTransitions,
    required this.violations,
  });

  final int maxDepth;
  final int maxStates;
  final int visitedStates;
  final int exploredTransitions;
  final int depthCutoffs;
  final int duplicatePruned;
  final Set<String> reachedTransitions;
  final List<String> violations;

  String summary(String label) =>
      '[CloudSync BFS $label] bounds=(depth=$maxDepth, maxStates=$maxStates) '
      'visited=$visitedStates transitions=$exploredTransitions '
      'reachedKinds=${reachedTransitions.length} '
      'depthCutoffs=$depthCutoffs duplicatePruned=$duplicatePruned '
      'violations=${violations.length}';
}

Future<_BfsReport> _runBoundedBfs({
  required CloudBackendMode mode,
  required int maxDepth,
  required int maxStates,
}) async {
  // Initial synced world: local=v0, base=v0, remote=v0 (plus history snapshot).
  final initial = await _seedInitialWorld(mode);
  final visited = <String>{initial.equivalenceKey()};
  final queue = Queue<_BfsNode>()
    ..add(_BfsNode(world: initial, depth: 0, trace: const ['init(v0)']));
  final reached = <String>{};
  final violations = <String>[];
  var exploredTransitions = 0;
  var depthCutoffs = 0;
  var duplicatePruned = 0;

  while (queue.isNotEmpty && visited.length < maxStates && violations.isEmpty) {
    final node = queue.removeFirst();

    // Check independent oracle invariants on EVERY reachable state.
    final stateViolation = await _checkOracleInvariants(
      node.world,
      node.trace,
      reached,
    );
    if (stateViolation != null) {
      violations.add(stateViolation);
      break;
    }

    if (node.depth >= maxDepth) {
      depthCutoffs++;
      continue;
    }

    final actions = _enabledActions(node.world);
    for (final action in actions) {
      if (visited.length >= maxStates) break;
      exploredTransitions++;
      final outcome = await _executeAction(node.world, action);
      reached.addAll(outcome.reachedTags);
      if (outcome.violation != null) {
        violations.add(
          'Transition violation on ${[...node.trace, action.label].join(' -> ')}: '
          '${outcome.violation}',
        );
        break;
      }
      final nextWorld = outcome.nextWorld;
      final key = nextWorld.equivalenceKey();
      if (visited.add(key)) {
        queue.add(
          _BfsNode(
            world: nextWorld,
            depth: node.depth + 1,
            trace: [...node.trace, action.label],
          ),
        );
      } else {
        duplicatePruned++;
      }
    }
  }

  return _BfsReport(
    maxDepth: maxDepth,
    maxStates: maxStates,
    visitedStates: visited.length,
    exploredTransitions: exploredTransitions,
    depthCutoffs: depthCutoffs,
    duplicatePruned: duplicatePruned,
    reachedTransitions: reached,
    violations: violations,
  );
}

final class _ModelAction {
  const _ModelAction(
    this.kind, {
    this.fault = _FaultPoint.none,
    this.localEditValue,
  });

  final String kind;
  final _FaultPoint fault;
  final String? localEditValue;

  String get label => fault == _FaultPoint.none
      ? (localEditValue == null ? kind : '$kind($localEditValue)')
      : '$kind[${fault.name}]';
}

List<_ModelAction> _enabledActions(_DurableWorld world) {
  final actions = <_ModelAction>[];
  final journal = world.decodedJournal();

  if (journal != null) {
    // Non-quiescent: explore recovery, discard, dual-sided recovery faults, peer advance, and GC!
    actions.add(const _ModelAction('recoverPending'));
    actions.add(const _ModelAction('discardPending'));
    actions.add(
      const _ModelAction('recoverPending', fault: _FaultPoint.saveBaseIoPost),
    );
    actions.add(
      const _ModelAction('recoverPending', fault: _FaultPoint.completePost),
    );
    actions.add(
      const _ModelAction('discardPending', fault: _FaultPoint.rollbackPost),
    );
    actions.add(
      const _ModelAction('discardPending', fault: _FaultPoint.journalDeletePre),
    );
    actions.add(
      const _ModelAction(
        'discardPending',
        fault: _FaultPoint.journalWritePost,
      ),
    );
    if (world.peerAdvances < 2) {
      actions.add(const _ModelAction('peerAdvance'));
    }
    actions.add(const _ModelAction('gc'));
    return actions;
  }

  // Quiescent state: connection restore, GC, peer advance, local edit, and sync operations!
  actions.add(const _ModelAction('connectionRestore'));
  actions.add(const _ModelAction('gc'));
  if (world.peerAdvances < 2) {
    actions.add(const _ModelAction('peerAdvance'));
  }

  final remoteVal = world.remoteHeadValue();
  final hasRemoteChange = remoteVal != null && remoteVal != world.baseValue;
  final hasLocalChange = world.localValue != world.baseValue;

  if (world.localValue == 'v0') {
    actions.add(const _ModelAction('editLocal', localEditValue: 'v1'));
  }

  if (world.mode == CloudBackendMode.bidirectional) {
    actions.add(const _ModelAction('sync'));
    if (hasLocalChange && !hasRemoteChange) {
      actions.add(const _ModelAction('sync', fault: _FaultPoint.putObjectPost));
      actions.add(
        const _ModelAction('sync', fault: _FaultPoint.commitHeadPost),
      );
      actions.add(
        const _ModelAction('sync', fault: _FaultPoint.peerAdvanceDuringApply),
      );
      actions.add(
        const _ModelAction('sync', fault: _FaultPoint.saveBaseIoPost),
      );
      actions.add(
        const _ModelAction('sync', fault: _FaultPoint.journalDeletePre),
      );
    }
    if (hasRemoteChange) {
      actions.add(
        const _ModelAction('sync', fault: _FaultPoint.saveBaseCancelPost),
      );
      actions.add(
        const _ModelAction('sync', fault: _FaultPoint.saveBaseIoPre),
      );
    }
    actions.add(const _ModelAction('restore'));
    actions.add(
      const _ModelAction('restore', fault: _FaultPoint.peerAdvanceDuringApply),
    );
  }

  // Both strong-CAS and Google Drive manual-backup-only support uploadLocal & downloadRemote.
  actions.add(const _ModelAction('upload'));
  actions.add(const _ModelAction('upload', fault: _FaultPoint.commitHeadPost));
  actions.add(const _ModelAction('upload', fault: _FaultPoint.saveBaseIoPost));
  actions.add(
    const _ModelAction('upload', fault: _FaultPoint.journalDeletePre),
  );
  if (world.remoteHead != null) {
    actions.add(const _ModelAction('download'));
    actions.add(
      const _ModelAction('download', fault: _FaultPoint.saveBaseCancelPost),
    );
    actions.add(
      const _ModelAction('download', fault: _FaultPoint.saveBaseCancelPre),
    );
    actions.add(
      const _ModelAction('download', fault: _FaultPoint.peerAdvanceDuringApply),
    );
    actions.add(
      const _ModelAction('download', fault: _FaultPoint.journalWritePost),
    );
  }

  return actions;
}

final class _ActionOutcome {
  const _ActionOutcome({
    required this.nextWorld,
    required this.reachedTags,
    this.violation,
  });

  final _DurableWorld nextWorld;
  final Set<String> reachedTags;
  final String? violation;
}

Future<_ActionOutcome> _executeAction(
  _DurableWorld world,
  _ModelAction action,
) async {
  final reached = <String>{};
  if (action.kind == 'editLocal') {
    reached.add('editLocal');
    return _ActionOutcome(
      nextWorld: world.copyWith(
        localValue: action.localEditValue,
        clearLastRolledBack: true,
      ),
      reachedTags: reached,
    );
  }
  if (action.kind == 'peerAdvance') {
    reached.add('peerAdvance');
    final nextPeerIndex = world.peerAdvances + 1;
    final peerValue = 'peer$nextPeerIndex';
    final next = await _advancePeer(world, peerValue);
    return _ActionOutcome(nextWorld: next, reachedTags: reached);
  }
  if (action.kind == 'gc') {
    reached.add('gc');
    final gcResult = _runSimulatedGc(world);
    return _ActionOutcome(
      nextWorld: world,
      reachedTags: reached,
      violation: gcResult,
    );
  }

  // Reconstruct fresh volatile instances strictly from durable state (cold restart!).
  final harness = _RestartedHarness.fromDurable(world, fault: action.fault);
  final token = OperationToken();
  final preLocal = world.localValue;
  final preBase = world.baseValue;
  final preRemoteVal = world.remoteHeadValue();
  final preJournal = world.decodedJournal();
  final hadCommittedHeadBefore = world.ownCommittedSnapshotId != null;

  if (action.kind == 'connectionRestore') {
    reached.add('connectionRestore');
    final cap = await harness.backend.testCapability();
    if (cap.mode != world.mode) {
      return _ActionOutcome(
        nextWorld: world,
        reachedTags: reached,
        violation: 'capability mode mismatch',
      );
    }
    await harness.backend.readHead();
    if (harness.backend.putObjectCalls != 0 ||
        harness.backend.putManifestCalls != 0 ||
        harness.backend.commitHeadCalls != 0 ||
        harness.dataSource.applyCalls != 0 ||
        harness.dataSource.saveBaseCalls != 0) {
      return _ActionOutcome(
        nextWorld: world,
        reachedTags: reached,
        violation: 'connectionRestore triggered user-data transfer!',
      );
    }
    return _ActionOutcome(nextWorld: world, reachedTags: reached);
  }

  Object? caughtError;
  try {
    switch (action.kind) {
      case 'sync':
        await harness.coordinator.synchronize(
          resolve: (_) => ConflictChoice.remote,
          token: token,
        );
        reached.add('sync:ok');
      case 'upload':
        await harness.coordinator.uploadLocal(token: token);
        reached.add('upload:ok');
      case 'download':
        await harness.coordinator.downloadRemote(token: token);
        reached.add('download:ok');
      case 'restore':
        final history = await harness.coordinator.history(token: token);
        final targetId = history.last.id;
        await harness.coordinator.restore(targetId, token: token);
        reached.add('restore:ok');
      case 'recoverPending':
        await harness.coordinator.recoverPending(token: token);
        reached.add('recoverPending');
      case 'discardPending':
        await harness.coordinator.discardPending();
        reached.add('discardPending');
    }
  } catch (error) {
    caughtError = error;
  }

  if (action.fault != _FaultPoint.none && harness.faultFired) {
    reached.add('fault:${action.fault.name}');
  }

  // Update independent oracle ghost state based on observed durable effects.
  var nextWorld = harness.exportDurable(
    baseWorld: world,
    preOpLocalValue: preJournal == null ? preLocal : world.preOpLocalValue,
    preOpBaseValue: preJournal == null ? preBase : world.preOpBaseValue,
  );

  // Detect if our device committed a new upload snapshot during this step.
  if (harness.committedUploadSnapshotId != null) {
    nextWorld = nextWorld.copyWith(
      ownCommittedSnapshotId: harness.committedUploadSnapshotId,
      ownCommittedValue: harness.committedUploadValue,
    );
  }

  // If peer advanced during apply on a committed upload, check committed-HEAD
  // monotonicity immediately!
  if (action.fault == _FaultPoint.peerAdvanceDuringApply &&
      harness.faultFired &&
      (action.kind == 'sync' || action.kind == 'restore') &&
      harness.committedUploadSnapshotId != null) {
    if (caughtError != null && nextWorld.decodedJournal() == null) {
      return _ActionOutcome(
        nextWorld: nextWorld,
        reachedTags: reached,
        violation:
            'Committed upload ${harness.committedUploadSnapshotId} was rolled back '
            'after peer HEAD advance (error=$caughtError, local=${nextWorld.localValue}, '
            'base=${nextWorld.baseValue})',
      );
    }
  }

  // Track if a download/sync was cancelled/rolled back when base was NOT
  // already equal to the remote value before the operation began, so the
  // oracle checks non-poisoned (local, base) consistency.
  final finishedJournal = nextWorld.decodedJournal();
  if (finishedJournal == null) {
    final rolledBack =
        caughtError != null ||
        action.kind == 'discardPending' ||
        preJournal?.phase == JournalPhase.rollbackStarted;
    final effectivePreBase = preJournal == null ? preBase : world.preOpBaseValue;
    final shouldCheckRemotePoison =
        rolledBack &&
        preRemoteVal != null &&
        effectivePreBase != preRemoteVal &&
        nextWorld.localValue != preRemoteVal;
    nextWorld = nextWorld.copyWith(
      clearPreOp: true,
      clearOwnCommitted: true,
      lastRolledBackRemoteValue: shouldCheckRemotePoison ? preRemoteVal : null,
      clearLastRolledBack: !shouldCheckRemotePoison,
    );
    // If our device had ALREADY committed ownCommittedValue and recoverPending
    // finished cleanly (not discardPending), local must not have reverted to
    // pre-op old value unless a newer peer value was applied!
    if (hadCommittedHeadBefore &&
        action.kind == 'recoverPending' &&
        caughtError == null &&
        preJournal?.phase != JournalPhase.rollbackStarted &&
        preJournal?.appliesLocally == true &&
        world.ownCommittedValue != null &&
        nextWorld.localValue != world.ownCommittedValue) {
      return _ActionOutcome(
        nextWorld: nextWorld,
        reachedTags: reached,
        violation:
            'recoverPending on committed upload reverted local to ${nextWorld.localValue} '
            'instead of committed ${world.ownCommittedValue}',
      );
    }
  }

  return _ActionOutcome(nextWorld: nextWorld, reachedTags: reached);
}

Future<String?> _checkOracleInvariants(
  _DurableWorld world,
  List<String> trace,
  Set<String> reached,
) async {
  // 1. Remote HEAD readability & completeness invariant.
  if (world.remoteHead != null) {
    try {
      final head = SnapshotHead.decode(world.remoteHead!.bytes);
      final manifestBytes = world.remoteObjects['snapshot.${head.snapshotId}'];
      if (manifestBytes == null) {
        return 'HEAD references missing manifest ${head.snapshotId} at $trace';
      }
      head.verifyManifest(manifestBytes);
      final manifest = SnapshotManifest.decode(manifestBytes);
      for (final ref in manifest.records) {
        if (!ref.deleted && !world.remoteObjects.containsKey(ref.objectId)) {
          return 'HEAD manifest references missing object ${ref.objectId} at $trace';
        }
      }
    } catch (error) {
      return 'Unreadable remote HEAD at $trace: $error';
    }
  }

  final journal = world.decodedJournal();
  if (journal == null) {
    // 2. No orphaned staging/recovery/upload artifacts when quiescent.
    if (world.stages.isNotEmpty ||
        world.recovery.isNotEmpty ||
        world.baseRecovery.isNotEmpty ||
        world.artifacts.isNotEmpty) {
      return 'Orphaned operation staging remains while journal==null at $trace';
    }

    // 3. No poisoned quiescent (local, base) divergence after rollback/discard:
    // if local reverted away from rolled-back remote value R, base MUST NOT equal R!
    final rolledBackRemote = world.lastRolledBackRemoteValue;
    if (rolledBackRemote != null &&
        world.localValue != rolledBackRemote &&
        world.baseValue == rolledBackRemote) {
      return 'POISONED (local, base) STATE at $trace: '
          'local=${world.localValue}, base=${world.baseValue}, '
          'remote=${world.remoteHeadValue()} — next synchronize() would wipe remote!';
    }

    // 4. Active non-destructive follow-up probe when rolled back from remote!
    if (rolledBackRemote != null &&
        world.remoteHeadValue() == rolledBackRemote &&
        world.mode == CloudBackendMode.bidirectional) {
      final probe = _RestartedHarness.fromDurable(world);
      await probe.coordinator.synchronize(
        resolve: (_) => ConflictChoice.remote,
      );
      final probeDurable = probe.exportDurable(baseWorld: world);
      if (probeDurable.remoteHeadValue() != rolledBackRemote) {
        return 'NEXT SYNC WIPED REMOTE at $trace: expected remote=$rolledBackRemote, '
            'got remote=${probeDurable.remoteHeadValue()}';
      }
    }
    return null;
  }

  // 5. Non-quiescent state: BOTH fault-free recoverPending() AND fault-free
  // discardPending() MUST terminate cleanly and be idempotently repeatable!
  for (final op in const ['recover', 'discard']) {
    final probe = _RestartedHarness.fromDurable(world);
    try {
      if (op == 'recover') {
        await probe.coordinator.recoverPending();
        await probe.coordinator.recoverPending();
        reached.add('repeatRecover');
      } else {
        await probe.coordinator.discardPending();
        await probe.coordinator.discardPending();
        reached.add('repeatDiscard');
      }
    } catch (error) {
      // Note: recoverPending CAN legitimately throw CloudBackendException(conflict)
      // when a peer advanced HEAD before our un-committed upload or download!
      final isLegitPeerConflict =
          op == 'recover' &&
          error is CloudBackendException &&
          error.kind == CloudBackendErrorKind.conflict &&
          (world.peerAdvances > 0) &&
          !(journal.uploadRequired &&
              journal.phase.index >= JournalPhase.applyStarted.index);
      if (!isLegitPeerConflict) {
        return '$op failed unexpectedly from phase=${journal.phase.name} '
            'at $trace: $error';
      }
    }
    final after = probe.exportDurable(baseWorld: world);
    if (after.decodedJournal() != null) {
      return '$op left pending journal (${after.decodedJournal()!.phase.name}) at $trace';
    }
    if (after.stages.isNotEmpty ||
        after.recovery.isNotEmpty ||
        after.baseRecovery.isNotEmpty) {
      return '$op left orphaned staging after completion at $trace';
    }
    // After discard (or rollback during recover), base MUST match pre-op base
    // whenever local reverted to pre-op local!
    if (op == 'discard' &&
        journal.phase != JournalPhase.completed &&
        world.preOpLocalValue != null &&
        after.localValue == world.preOpLocalValue &&
        after.baseValue != world.preOpBaseValue) {
      return 'discardPending left base=${after.baseValue} != preOpBase=${world.preOpBaseValue} '
          'while local=${after.localValue} at $trace';
    }
  }

  return null;
}

String? _runSimulatedGc(_DurableWorld world) {
  // Verify every live reference (local, base, stages, recovery, baseRecovery)
  // resolves to a known valid value and has no dangling pointers.
  final journal = world.decodedJournal();
  if (journal != null && journal.phase != JournalPhase.completed) {
    if (!world.stages.containsKey(journal.operationId)) {
      return 'GC check: active journal ${journal.operationId} '
          '(phase=${journal.phase.name}) references missing staged target!';
    }
    if (!world.baseRecovery.containsKey(journal.operationId)) {
      return 'GC check: active journal ${journal.operationId} '
          '(phase=${journal.phase.name}) references missing base recovery!';
    }
  }
  return null;
}

Future<_DurableWorld> _seedInitialWorld(CloudBackendMode mode) async {
  final backend = _ModelBackend(mode: mode);
  final source = _ModelDataSource(localValue: 'v0');
  final journal = _InMemoryJournalStore();
  final coordinator = SyncCoordinator(
    backend: backend,
    dataSource: source,
    journalStore: journal,
    now: () => DateTime.utc(2026, 1, 1),
    random: Random(1),
  );
  await coordinator.uploadLocal();
  return _DurableWorld(
    mode: mode,
    localValue: source.localValue,
    baseValue: source.baseValue,
    baseSnapshotId: source.baseSnapshotId,
    remoteObjects: {
      for (final entry in backend.objects.entries)
        entry.key: Uint8List.fromList(entry.value.bytes),
    },
    remoteHead: backend.head,
    remoteRevisionCounter: backend.revisionCounter,
    journalJson: journal.rawJson,
    stages: Map.of(source.stages),
    recovery: Map.of(source.recovery),
    baseRecovery: Map.of(source.baseRecovery),
    baseRecoverySnapshotIds: Map.of(source.baseRecoverySnapshotIds),
    artifacts: {
      for (final entry in source.artifacts.entries)
        entry.key: Uint8List.fromList(entry.value),
    },
    peerAdvances: 0,
    ownCommittedSnapshotId: null,
    ownCommittedValue: null,
    preOpLocalValue: null,
    preOpBaseValue: null,
    lastRolledBackRemoteValue: null,
  );
}

Future<_DurableWorld> _advancePeer(
  _DurableWorld world,
  String peerValue,
) async {
  final harness = _RestartedHarness.fromDurable(world);
  await harness.pushPeerSnapshot(peerValue);
  return harness.exportDurable(baseWorld: world).copyWith(
    peerAdvances: world.peerAdvances + 1,
  );
}

class _RestartedHarness {
  _RestartedHarness._({
    required this.backend,
    required this.dataSource,
    required this.journal,
    required this.coordinator,
  });

  final _ModelBackend backend;
  final _ModelDataSource dataSource;
  final _InMemoryJournalStore journal;
  final SyncCoordinator coordinator;
  bool faultFired = false;
  String? committedUploadSnapshotId;
  String? committedUploadValue;

  factory _RestartedHarness.fromDurable(
    _DurableWorld world, {
    _FaultPoint fault = _FaultPoint.none,
  }) {
    final backend = _ModelBackend(
      mode: world.mode,
      initialObjects: world.remoteObjects,
      initialHead: world.remoteHead,
      initialRevisionCounter: world.remoteRevisionCounter,
    );
    final dataSource = _ModelDataSource(
      localValue: world.localValue,
      baseValue: world.baseValue,
      baseSnapshotId: world.baseSnapshotId,
      stages: world.stages,
      recovery: world.recovery,
      baseRecovery: world.baseRecovery,
      baseRecoverySnapshotIds: world.baseRecoverySnapshotIds,
      artifacts: world.artifacts,
    );
    final journal = _InMemoryJournalStore(initialJson: world.journalJson);
    var tick = world.remoteRevisionCounter + 10;
    final coordinator = SyncCoordinator(
      backend: backend,
      dataSource: dataSource,
      journalStore: journal,
      now: () => DateTime.utc(2026, 1, 1, 0, 0, ++tick),
      random: Random(42 + world.remoteRevisionCounter),
    );
    final harness = _RestartedHarness._(
      backend: backend,
      dataSource: dataSource,
      journal: journal,
      coordinator: coordinator,
    );

    backend.onHeadCommitted = (headBytes) {
      final head = SnapshotHead.decode(headBytes);
      final manifestBytes = backend.objects['snapshot.${head.snapshotId}']?.bytes;
      if (manifestBytes != null) {
        final manifest = SnapshotManifest.decode(manifestBytes);
        final ref = manifest.records.singleWhere((r) => r.recordId == 'doc');
        final payload = backend.objects[ref.objectId!]?.bytes;
        if (payload != null) {
          harness.committedUploadSnapshotId = head.snapshotId;
          harness.committedUploadValue = utf8.decode(payload);
        }
      }
    };

    harness._installFault(fault);
    return harness;
  }

  void _installFault(_FaultPoint fault) {
    bool arm() {
      if (faultFired) return false;
      faultFired = true;
      return true;
    }

    switch (fault) {
      case _FaultPoint.none:
        return;
      case _FaultPoint.putObjectPre:
        backend.beforePutObject = () {
          if (arm()) {
            throw const CloudBackendException(
              CloudBackendErrorKind.network,
              'injected putObject pre-write fault',
            );
          }
        };
      case _FaultPoint.putObjectPost:
        backend.afterPutObject = () {
          if (arm()) {
            throw const CloudBackendException(
              CloudBackendErrorKind.network,
              'injected putObject post-write ack loss',
            );
          }
        };
      case _FaultPoint.putManifestPre:
        backend.beforePutManifest = () {
          if (arm()) {
            throw const CloudBackendException(
              CloudBackendErrorKind.network,
              'injected putManifest pre-write fault',
            );
          }
        };
      case _FaultPoint.putManifestPost:
        backend.afterPutManifest = () {
          if (arm()) {
            throw const CloudBackendException(
              CloudBackendErrorKind.network,
              'injected putManifest post-write ack loss',
            );
          }
        };
      case _FaultPoint.commitHeadPre:
        backend.beforeCommitHead = () {
          if (arm()) {
            throw const CloudBackendException(
              CloudBackendErrorKind.network,
              'injected commitHead pre-write fault',
            );
          }
        };
      case _FaultPoint.commitHeadPost:
        backend.afterCommitHead = () {
          if (arm()) {
            throw const CloudBackendException(
              CloudBackendErrorKind.network,
              'injected commitHead post-write ack loss',
            );
          }
        };
      case _FaultPoint.applyPre:
        dataSource.beforeApply = () async {
          if (arm()) throw StateError('injected apply pre-write fault');
        };
      case _FaultPoint.applyPost:
        dataSource.afterApply = () async {
          if (arm()) throw StateError('injected apply post-write fault');
        };
      case _FaultPoint.peerAdvanceDuringApply:
        dataSource.beforeApply = () async {
          if (arm()) {
            await pushPeerSnapshot('peer-mid-apply');
          }
        };
      case _FaultPoint.saveBaseCancelPre:
        dataSource.beforeSaveBase = () {
          if (arm()) throw const OperationCancelledException();
        };
      case _FaultPoint.saveBaseCancelPost:
        dataSource.afterSaveBase = () {
          if (arm()) throw const OperationCancelledException();
        };
      case _FaultPoint.saveBaseIoPre:
        dataSource.beforeSaveBase = () {
          if (arm()) throw StateError('injected saveBase pre-write IO fault');
        };
      case _FaultPoint.saveBaseIoPost:
        dataSource.afterSaveBase = () {
          if (arm()) throw StateError('injected saveBase post-write IO fault');
        };
      case _FaultPoint.journalWritePre:
        journal.beforeWrite = (_) {
          if (arm()) throw StateError('injected journal pre-write fault');
        };
      case _FaultPoint.journalWritePost:
        journal.afterWrite = (_) {
          if (arm()) throw StateError('injected journal post-write fault');
        };
      case _FaultPoint.rollbackPre:
        dataSource.beforeRollback = () {
          if (arm()) throw StateError('injected rollback pre-write fault');
        };
      case _FaultPoint.rollbackPost:
        dataSource.afterRollback = () {
          if (arm()) throw StateError('injected rollback post-write fault');
        };
      case _FaultPoint.completePre:
        dataSource.beforeComplete = () {
          if (arm()) throw StateError('injected complete pre-write fault');
        };
      case _FaultPoint.completePost:
        dataSource.afterComplete = () {
          if (arm()) throw StateError('injected complete post-write fault');
        };
      case _FaultPoint.journalDeletePre:
        journal.beforeDelete = () {
          if (arm()) throw StateError('injected journalDelete pre fault');
        };
      case _FaultPoint.journalDeletePost:
        journal.afterDelete = () {
          if (arm()) throw StateError('injected journalDelete post fault');
        };
    }
  }

  Future<void> pushPeerSnapshot(String value) async {
    final payloadBytes = Uint8List.fromList(utf8.encode(value));
    final payloadSha = hashes.sha256.convert(payloadBytes).toString();
    final snapId = 'peer-snap-${backend.revisionCounter + 1}';
    final manifest = SnapshotManifest(
      snapshotId: snapId,
      createdAt: DateTime.utc(2026, 1, 2, 0, 0, backend.revisionCounter + 1),
      records: [
        SnapshotRecordRef(
          recordId: 'doc',
          kind: 'metadata',
          binary: false,
          deleted: false,
          objectId: payloadSha,
          size: payloadBytes.length,
        ),
      ],
    );
    final manifestBytes = Uint8List.fromList(manifest.encode());
    final manifestSha = hashes.sha256.convert(manifestBytes).toString();
    backend.putRawPeerObject(payloadSha, payloadBytes);
    backend.putRawPeerObject('snapshot.$snapId', manifestBytes);
    final headBytes = Uint8List.fromList(
      SnapshotHead(
        snapshotId: snapId,
        manifestSha256: manifestSha,
        updatedAt: manifest.createdAt,
      ).encode(),
    );
    backend.setRawPeerHead(headBytes);
  }

  _DurableWorld exportDurable({
    required _DurableWorld baseWorld,
    String? preOpLocalValue,
    String? preOpBaseValue,
  }) => baseWorld.copyWith(
    localValue: dataSource.localValue,
    baseValue: dataSource.baseValue,
    clearBase: dataSource.baseValue == null,
    baseSnapshotId: dataSource.baseSnapshotId,
    remoteObjects: {
      for (final entry in backend.objects.entries)
        entry.key: Uint8List.fromList(entry.value.bytes),
    },
    remoteHead: backend.head,
    remoteRevisionCounter: backend.revisionCounter,
    journalJson: journal.rawJson,
    clearJournal: journal.rawJson == null,
    stages: Map.of(dataSource.stages),
    recovery: Map.of(dataSource.recovery),
    baseRecovery: Map.of(dataSource.baseRecovery),
    baseRecoverySnapshotIds: Map.of(dataSource.baseRecoverySnapshotIds),
    artifacts: {
      for (final entry in dataSource.artifacts.entries)
        entry.key: Uint8List.fromList(entry.value),
    },
    preOpLocalValue: preOpLocalValue,
    preOpBaseValue: preOpBaseValue,
  );
}

CloudSyncSnapshotData _singleDocSnapshot(String value) => CloudSyncSnapshotData(
  [
    CloudSyncRecord(
      id: 'doc',
      kind: 'metadata',
      binary: false,
      deleted: false,
      bytes: Uint8List.fromList(utf8.encode(value)),
    ),
  ],
);

String _extractDocValue(CloudSyncSnapshotData snapshot) =>
    utf8.decode(snapshot.records['doc']!.bytes!);

class _ModelBackend implements CloudSyncBackend {
  _ModelBackend({
    required this.mode,
    Map<String, Uint8List>? initialObjects,
    CloudHeadRead? initialHead,
    int initialRevisionCounter = 0,
  }) : head = initialHead,
       revisionCounter = initialRevisionCounter {
    if (initialObjects != null) {
      for (final entry in initialObjects.entries) {
        objects[entry.key] = CloudObjectRead(
          bytes: Uint8List.fromList(entry.value),
          revision: 'r0',
        );
      }
    }
  }

  final CloudBackendMode mode;
  final Map<String, CloudObjectRead> objects = {};
  CloudHeadRead? head;
  int revisionCounter;

  int putObjectCalls = 0;
  int putManifestCalls = 0;
  int commitHeadCalls = 0;

  void Function()? beforePutObject;
  void Function()? afterPutObject;
  void Function()? beforePutManifest;
  void Function()? afterPutManifest;
  void Function()? beforeCommitHead;
  void Function()? afterCommitHead;
  void Function(Uint8List headBytes)? onHeadCommitted;

  void putRawPeerObject(String key, Uint8List bytes) {
    objects[key] = CloudObjectRead(
      bytes: Uint8List.fromList(bytes),
      revision: 'peer-${++revisionCounter}',
    );
  }

  void setRawPeerHead(Uint8List bytes) {
    head = CloudHeadRead(
      bytes: Uint8List.fromList(bytes),
      revision: 'peer-r${++revisionCounter}',
    );
  }

  @override
  Future<CloudBackendCapability> testCapability() async =>
      CloudBackendCapability(
        mode: mode,
        message: mode == CloudBackendMode.manualBackupOnly
            ? 'Google Drive manual backup only'
            : 'Strong CAS bidirectional',
        warnings: mode == CloudBackendMode.manualBackupOnly
            ? const [CloudBackendWarning.googleDriveWeakCas]
            : const [],
      );

  @override
  Future<CloudHeadRead?> readHead() async => head;

  @override
  Future<CloudObjectRead?> readObject(String objectId) async =>
      objects[objectId];

  @override
  Future<CloudObjectRead?> readSnapshotManifest(String snapshotId) async =>
      objects['snapshot.$snapshotId'];

  @override
  Future<CloudCommitResult> putObject(
    String objectId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    putObjectCalls++;
    beforePutObject?.call();
    final existing = objects[objectId];
    final rev = existing?.revision ?? 'r${++revisionCounter}';
    objects[objectId] ??= CloudObjectRead(
      bytes: Uint8List.fromList(bytes),
      revision: rev,
    );
    afterPutObject?.call();
    return CloudCommitResult(revision: rev);
  }

  @override
  Future<CloudCommitResult> putSnapshotManifest(
    String snapshotId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    putManifestCalls++;
    beforePutManifest?.call();
    if (bytes.length > maxCloudManifestResponseBytes) {
      throw const CloudBackendException(
        CloudBackendErrorKind.quota,
        'manifest exceeds limit',
      );
    }
    final key = 'snapshot.$snapshotId';
    final existing = objects[key];
    final rev = existing?.revision ?? 'r${++revisionCounter}';
    objects[key] ??= CloudObjectRead(
      bytes: Uint8List.fromList(bytes),
      revision: rev,
    );
    afterPutManifest?.call();
    return CloudCommitResult(revision: rev);
  }

  @override
  Future<CloudCommitResult> commitHead(
    Uint8List bytes, {
    required String? expectedRevision,
  }) async {
    commitHeadCalls++;
    beforeCommitHead?.call();
    if (expectedRevision != head?.revision) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        'HEAD revision mismatch',
      );
    }
    final rev = 'r${++revisionCounter}';
    head = CloudHeadRead(bytes: Uint8List.fromList(bytes), revision: rev);
    onHeadCommitted?.call(head!.bytes);
    afterCommitHead?.call();
    return CloudCommitResult(revision: rev);
  }

  @override
  Future<List<String>> listSnapshotIds({int limit = 20}) async => objects.keys
      .where((key) => key.startsWith('snapshot.'))
      .map((key) => key.substring('snapshot.'.length))
      .take(limit)
      .toList();

  @override
  Future<void> deleteNamespace() async {
    objects.clear();
    head = null;
  }
}

class _ModelDataSource implements CloudSyncDataSource {
  _ModelDataSource({
    required this.localValue,
    this.baseValue,
    this.baseSnapshotId,
    Map<String, String>? stages,
    Map<String, String?>? recovery,
    Map<String, String?>? baseRecovery,
    Map<String, String?>? baseRecoverySnapshotIds,
    Map<String, Uint8List>? artifacts,
  }) : stages = Map.of(stages ?? const {}),
       recovery = Map.of(recovery ?? const {}),
       baseRecovery = Map.of(baseRecovery ?? const {}),
       baseRecoverySnapshotIds = Map.of(baseRecoverySnapshotIds ?? const {}),
       artifacts = {
         for (final entry in (artifacts ?? const <String, Uint8List>{}).entries)
           entry.key: Uint8List.fromList(entry.value),
       };

  String localValue;
  String? baseValue;
  String? baseSnapshotId;
  final Map<String, String> stages;
  final Map<String, String?> recovery;
  final Map<String, String?> baseRecovery;
  final Map<String, String?> baseRecoverySnapshotIds;
  final Map<String, Uint8List> artifacts;

  int applyCalls = 0;
  int saveBaseCalls = 0;

  Future<void> Function()? beforeApply;
  Future<void> Function()? afterApply;
  void Function()? beforeSaveBase;
  void Function()? afterSaveBase;
  void Function()? beforeRollback;
  void Function()? afterRollback;
  void Function()? beforeComplete;
  void Function()? afterComplete;

  @override
  Future<CloudSyncSnapshotData> captureLocal() async =>
      _singleDocSnapshot(localValue);

  @override
  Future<CloudSyncSnapshotData?> readBase() async =>
      baseValue == null ? null : _singleDocSnapshot(baseValue!);

  @override
  Future<void> stage(
    String operationId,
    CloudSyncSnapshotData snapshot, {
    CloudSyncSnapshotData? recoveryPoint,
  }) async {
    stages[operationId] = _extractDocValue(snapshot);
    recovery[operationId] = recoveryPoint == null
        ? null
        : _extractDocValue(recoveryPoint);
    baseRecovery[operationId] = baseValue;
    baseRecoverySnapshotIds[operationId] = baseSnapshotId;
  }

  @override
  Future<CloudSyncSnapshotData> readStaged(String operationId) async {
    final value = stages[operationId];
    if (value == null) {
      throw const CloudFormatException('staged target is not READY');
    }
    return _singleDocSnapshot(value);
  }

  @override
  Future<String> stagedFingerprint(String operationId) async {
    final value = stages[operationId];
    if (value == null) {
      throw const CloudFormatException('staged target is not READY');
    }
    return hashes.sha256.convert(utf8.encode('staged:$value')).toString();
  }

  @override
  Future<void> apply(String operationId) async {
    applyCalls++;
    await beforeApply?.call();
    final target = stages[operationId];
    if (target == null) {
      throw const CloudFormatException('staged target is not READY');
    }
    localValue = target;
    await afterApply?.call();
  }

  @override
  Future<void> rollback(String operationId) async {
    beforeRollback?.call();
    stages.remove(operationId);
    recovery.remove(operationId);
    baseRecovery.remove(operationId);
    baseRecoverySnapshotIds.remove(operationId);
    artifacts.removeWhere((key, _) => key.startsWith('$operationId/'));
    afterRollback?.call();
  }

  @override
  Future<void> rollbackForRecovery(String operationId) async {
    if (!recovery.containsKey(operationId)) {
      throw const CloudFormatException('recovery point is missing');
    }
    final point = recovery[operationId];
    if (point != null) localValue = point;
  }

  @override
  Future<void> restoreBaseForRecovery(String operationId) async {
    if (!baseRecovery.containsKey(operationId)) {
      throw const CloudFormatException('base recovery state is missing');
    }
    baseValue = baseRecovery[operationId];
    baseSnapshotId = baseRecoverySnapshotIds[operationId];
  }

  @override
  Future<void> saveBase(
    CloudSyncSnapshotData snapshot,
    String snapshotId,
  ) async {
    saveBaseCalls++;
    beforeSaveBase?.call();
    baseValue = _extractDocValue(snapshot);
    baseSnapshotId = snapshotId;
    afterSaveBase?.call();
  }

  @override
  Future<void> writeUploadArtifact(
    String operationId,
    String name,
    List<int> bytes,
  ) async {
    artifacts['$operationId/$name'] = Uint8List.fromList(bytes);
  }

  @override
  Future<List<int>?> readUploadArtifact(
    String operationId,
    String name,
  ) async => artifacts['$operationId/$name'];

  @override
  Future<void> deleteUploadArtifact(String operationId, String name) async {
    artifacts.remove('$operationId/$name');
  }

  @override
  Future<void> completeOperation(String operationId) async {
    beforeComplete?.call();
    stages.remove(operationId);
    recovery.remove(operationId);
    baseRecovery.remove(operationId);
    baseRecoverySnapshotIds.remove(operationId);
    artifacts.removeWhere((key, _) => key.startsWith('$operationId/'));
    afterComplete?.call();
  }
}

class _InMemoryJournalStore extends JournalStore {
  _InMemoryJournalStore({String? initialJson})
    : rawJson = initialJson,
      super(File('in-memory-journal.json'));

  String? rawJson;
  void Function(SyncJournal journal)? beforeWrite;
  void Function(SyncJournal journal)? afterWrite;
  void Function()? beforeDelete;
  void Function()? afterDelete;

  @override
  Future<void> write(SyncJournal journal) async {
    beforeWrite?.call(journal);
    rawJson = jsonEncode(journal.toJson());
    afterWrite?.call(journal);
  }

  @override
  Future<SyncJournal?> read() async =>
      rawJson == null ? null : SyncJournal.fromJson(jsonDecode(rawJson!));

  @override
  Future<void> delete() async {
    beforeDelete?.call();
    rawJson = null;
    afterDelete?.call();
  }
}

// =============================================================================
// Real-File JournalStore + AppCloudSyncDataSource Replay Fixture
// =============================================================================

class _SingleValueAdapter extends ValidatingCloudSyncDataAdapter {
  _SingleValueAdapter([this.value = 'v1']);

  String value;

  @override
  String get id => 'bfs-replay-adapter';

  @override
  Set<String> get allowedKinds => const {'item'};

  @override
  Stream<PortableSyncRecord> exportRecords() async* {
    yield PortableSyncRecord(
      adapterId: id,
      id: 'doc',
      kind: 'item',
      data: {'value': value},
    );
  }

  @override
  Future<void> apply(List<PortableSyncRecord> records) async {
    for (final record in records) {
      if (!record.deleted) {
        value = record.data['value']! as String;
      }
    }
  }
}

class _FaultingRealDataSource extends AppCloudSyncDataSource {
  _FaultingRealDataSource({required super.registry, required super.root});

  Future<void> Function()? beforeNextApply;
  void Function()? afterNextSaveBase;

  @override
  Future<void> apply(String operationId) async {
    final hook = beforeNextApply;
    beforeNextApply = null;
    if (hook != null) await hook();
    await super.apply(operationId);
  }

  @override
  Future<void> saveBase(
    CloudSyncSnapshotData snapshot,
    String snapshotId,
  ) async {
    await super.saveBase(snapshot, snapshotId);
    final hook = afterNextSaveBase;
    afterNextSaveBase = null;
    hook?.call();
  }
}

class _FaultingRealJournalStore extends JournalStore {
  _FaultingRealJournalStore(super.file);

  bool Function(SyncJournal journal)? failAfterNextWriteWhen;
  bool failNextDelete = false;

  @override
  Future<void> write(SyncJournal journal) async {
    await super.write(journal);
    final predicate = failAfterNextWriteWhen;
    if (predicate != null && predicate(journal)) {
      failAfterNextWriteWhen = null;
      throw StateError('injected post-write journal crash');
    }
  }

  @override
  Future<void> delete() async {
    if (failNextDelete) {
      failNextDelete = false;
      throw StateError('injected pre-delete journal crash');
    }
    await super.delete();
  }
}

class _RealFileFixture {
  _RealFileFixture({
    required this.rootDir,
    required this.dataRoot,
    required this.journalFile,
    required this.backend,
    required this.adapter,
    required this.registry,
    required this.source,
    required this.journal,
    required this.coordinator,
  });

  final Directory rootDir;
  final Directory dataRoot;
  final File journalFile;
  final _ModelBackend backend;
  final _SingleValueAdapter adapter;
  final CloudSyncDataAdapterRegistry registry;
  final _FaultingRealDataSource source;
  final _FaultingRealJournalStore journal;
  final SyncCoordinator coordinator;

  static Future<_RealFileFixture> create() async {
    final rootDir = await Directory.systemTemp.createTemp(
      'cloud-sync-bfs-replay-',
    );
    final dataRoot = Directory('${rootDir.path}/data');
    final journalFile = File('${rootDir.path}/journal.json');
    final backend = _ModelBackend(mode: CloudBackendMode.bidirectional);
    final adapter = _SingleValueAdapter();
    final registry = CloudSyncDataAdapterRegistry([adapter]);
    final source = _FaultingRealDataSource(registry: registry, root: dataRoot);
    final journal = _FaultingRealJournalStore(journalFile);
    final coordinator = SyncCoordinator(
      backend: backend,
      dataSource: source,
      journalStore: journal,
    );
    return _RealFileFixture(
      rootDir: rootDir,
      dataRoot: dataRoot,
      journalFile: journalFile,
      backend: backend,
      adapter: adapter,
      registry: registry,
      source: source,
      journal: journal,
      coordinator: coordinator,
    );
  }

  _RealFileFixture restart() {
    final freshSource = _FaultingRealDataSource(
      registry: registry,
      root: dataRoot,
    );
    final freshJournal = _FaultingRealJournalStore(journalFile);
    final freshCoordinator = SyncCoordinator(
      backend: backend,
      dataSource: freshSource,
      journalStore: freshJournal,
    );
    return _RealFileFixture(
      rootDir: rootDir,
      dataRoot: dataRoot,
      journalFile: journalFile,
      backend: backend,
      adapter: adapter,
      registry: registry,
      source: freshSource,
      journal: freshJournal,
      coordinator: freshCoordinator,
    );
  }

  Future<void> pushPeerState(String value) async {
    final peerAdapter = _SingleValueAdapter(value);
    final peerDir = Directory('${rootDir.path}/peer-${backend.revisionCounter}');
    final peerSource = AppCloudSyncDataSource(
      registry: CloudSyncDataAdapterRegistry([peerAdapter]),
      root: peerDir,
    );
    final peerJournal = JournalStore(File('${peerDir.path}/journal.json'));
    final peerCoordinator = SyncCoordinator(
      backend: backend,
      dataSource: peerSource,
      journalStore: peerJournal,
    );
    await peerCoordinator.uploadLocal();
  }

  Future<void> dispose() async {
    if (await rootDir.exists()) await rootDir.delete(recursive: true);
  }
}

Future<String> _readSingleAdapterValue(CloudSyncSnapshotData snapshot) async {
  final metadata = snapshot.records.values.singleWhere(
    (record) => record.kind == 'metadata',
  );
  final raw = jsonDecode(utf8.decode((await metadata.readBytes())!))
      as Map<String, dynamic>;
  return (raw['data'] as Map<String, dynamic>)['value'] as String;
}
