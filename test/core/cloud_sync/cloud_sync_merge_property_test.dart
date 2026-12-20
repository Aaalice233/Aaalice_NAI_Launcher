import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_object_naming.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/merge.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/record_merge.dart';

import '../../helpers/pbt/pbt.dart';

typedef _IntTriple = ({
  Map<String, SyncRecord<int>> base,
  Map<String, SyncRecord<int>> local,
  Map<String, SyncRecord<int>> remote,
  Set<String> binaryIds,
});

SyncRecord<int>? _genIntRecord(Random rng, String id) {
  final kind = rng.nextInt(5);
  if (kind == 0) return null; // absent
  if (kind == 1) return SyncRecord<int>(id: id, value: null, deleted: true);
  return SyncRecord<int>(id: id, value: rng.nextInt(4));
}

_IntTriple _genIntTriple(Random rng, int size) {
  final count = 1 + rng.nextInt(1 + (size ~/ 15).clamp(1, 7));
  final base = <String, SyncRecord<int>>{};
  final local = <String, SyncRecord<int>>{};
  final remote = <String, SyncRecord<int>>{};
  final binaryIds = <String>{};
  for (var i = 0; i < count; i++) {
    final id = 'k$i';
    if (rng.nextBool()) binaryIds.add(id);
    final b = _genIntRecord(rng, id);
    final l = rng.nextInt(3) == 0 ? b : _genIntRecord(rng, id);
    final r = rng.nextInt(3) == 0 ? b : _genIntRecord(rng, id);
    if (b != null) base[id] = b;
    if (l != null) local[id] = l;
    if (r != null) remote[id] = r;
  }
  return (base: base, local: local, remote: remote, binaryIds: binaryIds);
}

Iterable<_IntTriple> _shrinkIntTriple(_IntTriple triple) sync* {
  final ids = {
    ...triple.base.keys,
    ...triple.local.keys,
    ...triple.remote.keys,
  }.toList()..sort();
  if (ids.length <= 1) return;
  for (final drop in ids) {
    yield (
      base: {
        for (final e in triple.base.entries)
          if (e.key != drop) e.key: e.value,
      },
      local: {
        for (final e in triple.local.entries)
          if (e.key != drop) e.key: e.value,
      },
      remote: {
        for (final e in triple.remote.entries)
          if (e.key != drop) e.key: e.value,
      },
      binaryIds: triple.binaryIds.where((id) => id != drop).toSet(),
    );
  }
}

Map<String, SyncRecord<int>> _permuteMap(
  Map<String, SyncRecord<int>> source,
  Random rng,
) {
  final entries = source.entries.toList()..shuffle(rng);
  return Map<String, SyncRecord<int>>.fromEntries(entries);
}

CloudSyncRecord _meta(
  String id,
  int value, {
  bool binary = false,
  bool deleted = false,
}) => CloudSyncRecord(
  id: id,
  kind: 'metadata',
  binary: deleted ? false : binary,
  deleted: deleted,
  bytes: deleted ? null : Uint8List.fromList([value & 0xFF]),
);

CloudSyncRecord _resource(String id, int value, {bool deleted = false}) =>
    CloudSyncRecord(
      id: id,
      kind: 'resource',
      binary: !deleted,
      deleted: deleted,
      bytes: deleted ? null : Uint8List.fromList([value & 0xFF]),
    );

final class _RecordingCopier implements CloudSyncConflictRecordCopier {
  final List<String> copiedSourceIds = [];
  bool finalized = false;

  @override
  Future<List<CloudSyncRecord>> copyConflictRecord({
    required CloudSyncRecord source,
    required String requestedId,
    required CloudSyncSnapshotData sourceSnapshot,
  }) async {
    copiedSourceIds.add(source.id);
    final result = <CloudSyncRecord>[
      CloudSyncRecord(
        id: requestedId,
        kind: source.kind,
        binary: source.binary,
        deleted: source.deleted,
        bytes: source.bytes,
        payload: source.bytes == null ? source.payload : null,
      ),
    ];
    for (final entry in sourceSnapshot.records.entries) {
      if (entry.value.kind == 'resource' &&
          canonicalResourceChunkOwner(entry.key) == source.id) {
        final suffix = entry.key.substring(source.id.length);
        result.add(
          CloudSyncRecord(
            id: '$requestedId$suffix',
            kind: 'resource',
            binary: entry.value.binary,
            deleted: entry.value.deleted,
            bytes: entry.value.bytes,
            payload: entry.value.bytes == null ? entry.value.payload : null,
          ),
        );
      }
    }
    return result;
  }

  @override
  Future<CloudSyncSnapshotData> finalizeMergedSnapshot(
    CloudSyncSnapshotData snapshot,
  ) async {
    finalized = true;
    return snapshot;
  }
}

typedef _CloudGraphScenario = ({
  String ownerId,
  int chunkCount,
  ConflictChoice ownerChoice,
  ConflictChoice nonCanonicalChoice,
  bool ownerDeletedOnLocal,
  bool ownerDeletedOnRemote,
  bool includeDottedMetadata,
  bool includeNonCanonicalResources,
  bool useCopier,
});

void main() {
  group('ThreeWayMerger algebraic properties', () {
    test('identity, agreement, and single-side propagation laws', () {
      checkProperty<_IntTriple>(
        description: 'ThreeWayMerger identity, agreement and single-side laws',
        pinnedExamples: [
          (
            base: const {'doc': SyncRecord(id: 'doc', value: 1)},
            local: const {},
            remote: const {'doc': SyncRecord(id: 'doc', value: 2)},
            binaryIds: const {},
          ),
        ],
        generate: _genIntTriple,
        shrink: _shrinkIntTriple,
        runs: 100,
        property: (triple) {
          final merger = ThreeWayMerger<int>(
            isBinary: (r) => r != null && triple.binaryIds.contains(r.id),
          );

          // Identity: merge(X, X, X) == (X, [])
          final idLocal = merger.merge(
            base: triple.local,
            local: triple.local,
            remote: triple.local,
          );
          expect(idLocal.conflicts, isEmpty);
          expect(idLocal.records, equals(triple.local));

          // Agreement: merge(B, X, X) has 0 conflicts and preserves every non-null X entry.
          final agree = merger.merge(
            base: triple.base,
            local: triple.local,
            remote: triple.local,
          );
          expect(agree.conflicts, isEmpty);
          expect(agree.records, equals(triple.local));

          // Left-only change: merge(B, L, B) has 0 conflicts; absent keys become tombstones.
          final leftOnly = merger.merge(
            base: triple.base,
            local: triple.local,
            remote: triple.base,
          );
          expect(leftOnly.conflicts, isEmpty);
          for (final id in {...triple.base.keys, ...triple.local.keys}) {
            final expected =
                triple.local[id] ??
                SyncRecord<int>(id: id, value: null, deleted: true);
            expect(leftOnly.records[id], equals(expected));
          }

          // Right-only change: merge(B, B, R) has 0 conflicts; absent keys become tombstones.
          final rightOnly = merger.merge(
            base: triple.base,
            local: triple.base,
            remote: triple.remote,
          );
          expect(rightOnly.conflicts, isEmpty);
          for (final id in {...triple.base.keys, ...triple.remote.keys}) {
            final expected =
                triple.remote[id] ??
                SyncRecord<int>(id: id, value: null, deleted: true);
            expect(rightOnly.records[id], equals(expected));
          }
        },
      );
    });

    test(
      'absence and tombstone conflicts never crash and honor every resolution policy',
      () {
        checkProperty<_IntTriple>(
          description:
              'ThreeWayMerger absence/tombstone safety across all ConflictChoice policies',
          pinnedExamples: [
            // Wave 0B Codex witness: base=1, local=absent, remote=2, choose local.
            (
              base: const {'doc': SyncRecord(id: 'doc', value: 1)},
              local: const {},
              remote: const {'doc': SyncRecord(id: 'doc', value: 2)},
              binaryIds: const {'doc'},
            ),
            // Symmetric witness: base=1, local=2, remote=absent, choose remote.
            (
              base: const {'doc': SyncRecord(id: 'doc', value: 1)},
              local: const {'doc': SyncRecord(id: 'doc', value: 2)},
              remote: const {},
              binaryIds: const {'doc'},
            ),
            // Explicit tombstone vs edit.
            (
              base: const {'doc': SyncRecord(id: 'doc', value: 1)},
              local: const {'doc': SyncRecord(id: 'doc', value: null, deleted: true)},
              remote: const {'doc': SyncRecord(id: 'doc', value: 2)},
              binaryIds: const {},
            ),
          ],
          generate: _genIntTriple,
          shrink: _shrinkIntTriple,
          runs: 100,
          property: (triple) {
            final merger = ThreeWayMerger<int>(
              isBinary: (r) => r != null && triple.binaryIds.contains(r.id),
            );

            for (final policy in ConflictChoice.values) {
              final seenConflicts = <String, MergeConflict<int>>{};
              final result = merger.merge(
                base: triple.base,
                local: triple.local,
                remote: triple.remote,
                resolve: (conflict) {
                  seenConflicts[conflict.id] = conflict;
                  return policy;
                },
              );

              for (final conflict in seenConflicts.values) {
                final id = conflict.id;
                final isDeletion =
                    (conflict.local?.deleted ?? conflict.local == null) ||
                    (conflict.remote?.deleted ?? conflict.remote == null);
                switch (policy) {
                  case ConflictChoice.local:
                    expect(result.conflicts, isEmpty);
                    expect(
                      result.records[id],
                      equals(
                        conflict.local ??
                            SyncRecord<int>(id: id, value: null, deleted: true),
                      ),
                    );
                  case ConflictChoice.remote:
                    expect(result.conflicts, isEmpty);
                    expect(
                      result.records[id],
                      equals(
                        conflict.remote ??
                            SyncRecord<int>(id: id, value: null, deleted: true),
                      ),
                    );
                  case ConflictChoice.defer:
                    expect(
                      result.conflicts.any((c) => c.id == id),
                      isTrue,
                    );
                    expect(result.records.containsKey(id), isFalse);
                  case ConflictChoice.keepBoth:
                    if (isDeletion) {
                      // Deletion conflict must never silently drop or fabricate copy.
                      expect(
                        result.conflicts.any((c) => c.id == id),
                        isTrue,
                      );
                      expect(result.records.containsKey(id), isFalse);
                    } else {
                      expect(result.records[id], equals(conflict.local));
                      final remoteCopies = result.records.entries.where(
                        (e) =>
                            e.key.startsWith('$id.remote-') &&
                            e.value.value == conflict.remote!.value &&
                            e.value.deleted == conflict.remote!.deleted,
                      );
                      expect(remoteCopies, isNotEmpty);
                    }
                }
              }
            }
          },
        );
      },
    );

    test(
      'insertion-order independence, symmetric-policy commutativity, and idempotency',
      () {
        checkProperty<_IntTriple>(
          description:
              'ThreeWayMerger order independence, commutativity and idempotency',
          generate: _genIntTriple,
          shrink: _shrinkIntTriple,
          runs: 100,
          property: (triple) {
            final merger = ThreeWayMerger<int>(
              isBinary: (r) => r != null && triple.binaryIds.contains(r.id),
            );
            final permRng = Random(triple.base.length * 31 + triple.local.length);

            // Order independence under defer.
            final canonical = merger.merge(
              base: triple.base,
              local: triple.local,
              remote: triple.remote,
              resolve: (_) => ConflictChoice.defer,
            );
            final permuted = merger.merge(
              base: _permuteMap(triple.base, permRng),
              local: _permuteMap(triple.local, permRng),
              remote: _permuteMap(triple.remote, permRng),
              resolve: (_) => ConflictChoice.defer,
            );
            expect(permuted.records, equals(canonical.records));
            expect(
              permuted.conflicts.map((c) => c.id).toList(),
              equals(canonical.conflicts.map((c) => c.id).toList()),
            );

            // Symmetric-policy commutativity under defer: swapping local/remote
            // keeps identical resolved records and swaps conflict sides.
            final swappedDefer = merger.merge(
              base: triple.base,
              local: triple.remote,
              remote: triple.local,
              resolve: (_) => ConflictChoice.defer,
            );
            expect(swappedDefer.records, equals(canonical.records));
            expect(
              swappedDefer.conflicts.map((c) => c.id).toList(),
              equals(canonical.conflicts.map((c) => c.id).toList()),
            );
            for (var i = 0; i < canonical.conflicts.length; i++) {
              expect(
                swappedDefer.conflicts[i].local,
                equals(canonical.conflicts[i].remote),
              );
              expect(
                swappedDefer.conflicts[i].remote,
                equals(canonical.conflicts[i].local),
              );
            }

            // Dual policy commutativity: prefer-local(B, L, R) == prefer-remote(B, R, L).
            final preferLocal = merger.merge(
              base: triple.base,
              local: triple.local,
              remote: triple.remote,
              resolve: (_) => ConflictChoice.local,
            );
            final preferRemoteSwapped = merger.merge(
              base: triple.base,
              local: triple.remote,
              remote: triple.local,
              resolve: (_) => ConflictChoice.remote,
            );
            expect(preferLocal.conflicts, isEmpty);
            expect(preferRemoteSwapped.conflicts, isEmpty);
            expect(preferLocal.records, equals(preferRemoteSwapped.records));

            // Idempotency of resolved snapshot.
            final remerged = merger.merge(
              base: preferLocal.records,
              local: preferLocal.records,
              remote: preferLocal.records,
            );
            expect(remerged.conflicts, isEmpty);
            expect(remerged.records, equals(preferLocal.records));
          },
        );
      },
    );
  });

  group('CloudRecordMerger chunk ownership and kind safety', () {
    test('canonicalResourceChunkOwner accepts only <owner>.c(0|[1-9]\\d*)', () {
      checkProperty<({String owner, String suffix, bool expectCanonical})>(
        description: 'canonicalResourceChunkOwner exact grammar',
        pinnedExamples: const [
          (owner: 'r-owner', suffix: '.c0', expectCanonical: true),
          (owner: 'r-owner', suffix: '.c12', expectCanonical: true),
          (owner: 'r-owner', suffix: '.c01', expectCanonical: false),
          (owner: 'r-owner', suffix: '.c00', expectCanonical: false),
          (owner: 'r-owner', suffix: '.config', expectCanonical: false),
          (owner: 'r-owner', suffix: '.c', expectCanonical: false),
          (owner: 'r-owner', suffix: '.c-1', expectCanonical: false),
          (owner: '', suffix: '.c0', expectCanonical: false),
        ],
        generate: (rng, size) {
          final owner = 'r-${rng.nextInt(1000)}${rng.nextBool() ? '.sub' : ''}';
          final kind = rng.nextInt(6);
          if (kind == 0) {
            return (owner: owner, suffix: '.c0', expectCanonical: true);
          }
          if (kind == 1) {
            final idx = 1 + rng.nextInt(500);
            return (owner: owner, suffix: '.c$idx', expectCanonical: true);
          }
          if (kind == 2) {
            final idx = rng.nextInt(50);
            return (owner: owner, suffix: '.c0$idx', expectCanonical: false);
          }
          if (kind == 3) {
            return (owner: owner, suffix: '.config', expectCanonical: false);
          }
          if (kind == 4) {
            return (owner: owner, suffix: '.c', expectCanonical: false);
          }
          return (
            owner: owner,
            suffix: '.c${rng.nextInt(9)}x',
            expectCanonical: false,
          );
        },
        runs: 120,
        property: (sample) {
          final id = '${sample.owner}${sample.suffix}';
          final parsed = canonicalResourceChunkOwner(id);
          if (sample.expectCanonical) {
            expect(parsed, equals(sample.owner));
          } else {
            expect(parsed, isNull);
          }
        },
      );
    });

    test(
      'canonical resource chunks inherit owner choice while dotted metadata and '
      'non-canonical resource IDs are never hijacked',
      () async {
        await checkPropertyAsync<_CloudGraphScenario>(
          description:
              'CloudRecordMerger canonical chunk inheritance and non-hijack',
          pinnedExamples: const [
            // Wave 0B witness: owner deferred -> zero orphan chunks, dotted metadata independent.
            (
              ownerId: 'album',
              chunkCount: 2,
              ownerChoice: ConflictChoice.defer,
              nonCanonicalChoice: ConflictChoice.remote,
              ownerDeletedOnLocal: false,
              ownerDeletedOnRemote: false,
              includeDottedMetadata: true,
              includeNonCanonicalResources: true,
              useCopier: false,
            ),
            // Wave 0B witness: deletion-by-absence chosen on local -> non-binary metadata tombstone.
            (
              ownerId: 'r-doc',
              chunkCount: 2,
              ownerChoice: ConflictChoice.local,
              nonCanonicalChoice: ConflictChoice.remote,
              ownerDeletedOnLocal: true,
              ownerDeletedOnRemote: false,
              includeDottedMetadata: true,
              includeNonCanonicalResources: true,
              useCopier: true,
            ),
            // Wave 0B witness: keepBoth with copier -> no raw resource copy leak.
            (
              ownerId: 'r-asset',
              chunkCount: 3,
              ownerChoice: ConflictChoice.keepBoth,
              nonCanonicalChoice: ConflictChoice.local,
              ownerDeletedOnLocal: false,
              ownerDeletedOnRemote: false,
              includeDottedMetadata: true,
              includeNonCanonicalResources: true,
              useCopier: true,
            ),
            // Wave 1C PBT witness (Trial 2): absent on local + defer + no copier
            // must not leak orphaned deleted chunk tombstones.
            (
              ownerId: 'r-item-13',
              chunkCount: 2,
              ownerChoice: ConflictChoice.defer,
              nonCanonicalChoice: ConflictChoice.remote,
              ownerDeletedOnLocal: true,
              ownerDeletedOnRemote: false,
              includeDottedMetadata: false,
              includeNonCanonicalResources: false,
              useCopier: false,
            ),
            // Wave 1C audit witness: deletion conflict + keepBoth demotes to defer
            // and must not leak chunk conflicts or orphaned chunk tombstones.
            (
              ownerId: 'r-item-14',
              chunkCount: 2,
              ownerChoice: ConflictChoice.keepBoth,
              nonCanonicalChoice: ConflictChoice.local,
              ownerDeletedOnLocal: true,
              ownerDeletedOnRemote: false,
              includeDottedMetadata: true,
              includeNonCanonicalResources: true,
              useCopier: false,
            ),
            (
              ownerId: 'r-item-15',
              chunkCount: 2,
              ownerChoice: ConflictChoice.keepBoth,
              nonCanonicalChoice: ConflictChoice.remote,
              ownerDeletedOnLocal: false,
              ownerDeletedOnRemote: true,
              includeDottedMetadata: true,
              includeNonCanonicalResources: true,
              useCopier: true,
            ),
          ],
          generate: (rng, size) {
            const choices = ConflictChoice.values;
            final ownerDeletedLocal = rng.nextInt(5) == 0;
            final ownerDeletedRemote =
                !ownerDeletedLocal && rng.nextInt(5) == 0;
            return (
              ownerId: 'r-item-${rng.nextInt(50)}',
              chunkCount: 1 + rng.nextInt(4),
              ownerChoice: choices[rng.nextInt(choices.length)],
              nonCanonicalChoice: choices[rng.nextInt(2)], // local or remote
              ownerDeletedOnLocal: ownerDeletedLocal,
              ownerDeletedOnRemote: ownerDeletedRemote,
              includeDottedMetadata: rng.nextBool(),
              includeNonCanonicalResources: rng.nextBool(),
              useCopier: rng.nextBool(),
            );
          },
          runs: 60,
          property: (s) async {
            final owner = s.ownerId;
            final dottedMetaId = '$owner.config';
            final nonCanonicalResId = '$owner.c01';

            final baseRecords = <CloudSyncRecord>[_meta(owner, 1, binary: true)];
            final localRecords = <CloudSyncRecord>[
              if (!s.ownerDeletedOnLocal) _meta(owner, 2, binary: true),
            ];
            final remoteRecords = <CloudSyncRecord>[
              if (!s.ownerDeletedOnRemote) _meta(owner, 3, binary: true),
            ];

            final canonicalChunkIds = <String>[];
            for (var i = 0; i < s.chunkCount; i++) {
              final chunkId = '$owner.c$i';
              canonicalChunkIds.add(chunkId);
              baseRecords.add(_resource(chunkId, 10 + i));
              if (!s.ownerDeletedOnLocal) {
                localRecords.add(_resource(chunkId, 20 + i));
              }
              if (!s.ownerDeletedOnRemote) {
                remoteRecords.add(_resource(chunkId, 30 + i));
              }
            }

            if (s.includeDottedMetadata) {
              baseRecords.add(_meta(dottedMetaId, 40));
              localRecords.add(_meta(dottedMetaId, 41));
              remoteRecords.add(_meta(dottedMetaId, 42));
            }
            if (s.includeNonCanonicalResources) {
              baseRecords.add(_resource(nonCanonicalResId, 50));
              localRecords.add(_resource(nonCanonicalResId, 51));
              remoteRecords.add(_resource(nonCanonicalResId, 52));
            }

            final resolvedIds = <String>[];
            final copier = s.useCopier ? _RecordingCopier() : null;
            final result = await const CloudRecordMerger().merge(
              base: CloudSyncSnapshotData(baseRecords),
              local: CloudSyncSnapshotData(localRecords),
              remote: CloudSyncSnapshotData(remoteRecords),
              conflictCopier: copier,
              resolve: (conflict) {
                resolvedIds.add(conflict.id);
                if (conflict.id == owner) return s.ownerChoice;
                return s.nonCanonicalChoice;
              },
            );

            // 1. Canonical chunks MUST NEVER be sent to the user resolver when
            //    their owning metadata had a conflict.
            for (final chunkId in canonicalChunkIds) {
              expect(
                resolvedIds,
                isNot(contains(chunkId)),
                reason: 'canonical chunk $chunkId must inherit $owner choice',
              );
            }

            // 2. Dotted metadata & non-canonical resource IDs MUST NEVER be hijacked.
            if (s.includeDottedMetadata) {
              expect(resolvedIds, contains(dottedMetaId));
              final expectedByte = s.nonCanonicalChoice == ConflictChoice.local
                  ? 41
                  : 42;
              expect(
                await result.snapshot.records[dottedMetaId]!.readBytes(),
                [expectedByte],
              );
            }
            if (s.includeNonCanonicalResources) {
              expect(resolvedIds, contains(nonCanonicalResId));
              final expectedByte = s.nonCanonicalChoice == ConflictChoice.local
                  ? 51
                  : 52;
              expect(
                await result.snapshot.records[nonCanonicalResId]!.readBytes(),
                [expectedByte],
              );
            }

            // 3. Verify owner + canonical chunk invariants per resolution policy.
            final isOwnerDeletion =
                s.ownerDeletedOnLocal || s.ownerDeletedOnRemote;
            final ownerEffectivelyDeferred =
                s.ownerChoice == ConflictChoice.defer ||
                (s.ownerChoice == ConflictChoice.keepBoth && isOwnerDeletion);
            if (ownerEffectivelyDeferred) {
              expect(result.conflicts.map((c) => c.id), contains(owner));
              for (final chunkId in canonicalChunkIds) {
                expect(
                  result.conflicts.map((c) => c.id),
                  isNot(contains(chunkId)),
                  reason:
                      'deferred owner must not emit duplicate chunk conflict',
                );
                expect(
                  result.snapshot.records.containsKey(chunkId),
                  isFalse,
                  reason:
                      'deferred owner must not emit orphaned chunk or tombstone $chunkId',
                );
              }
            } else if (s.ownerChoice == ConflictChoice.local &&
                s.ownerDeletedOnLocal) {
              final rec = result.snapshot.records[owner]!;
              expect(rec.deleted, isTrue);
              expect(rec.kind, 'metadata');
              expect(rec.binary, isFalse);
              if (s.useCopier) {
                for (final chunkId in canonicalChunkIds) {
                  expect(result.snapshot.records.containsKey(chunkId), isFalse);
                }
              }
            } else if (s.ownerChoice == ConflictChoice.remote &&
                s.ownerDeletedOnRemote) {
              final rec = result.snapshot.records[owner]!;
              expect(rec.deleted, isTrue);
              expect(rec.kind, 'metadata');
              expect(rec.binary, isFalse);
            } else if (s.ownerChoice == ConflictChoice.keepBoth &&
                !isOwnerDeletion) {
              expect(result.conflicts, isEmpty);
              expect(await result.snapshot.records[owner]!.readBytes(), [2]);
              final copiedOwners = result.snapshot.records.keys
                  .where((k) => k.startsWith('$owner.remote-'))
                  .where((k) => result.snapshot.records[k]!.kind == 'metadata')
                  .toList();
              expect(copiedOwners, hasLength(1));
              if (copier != null) {
                expect(copier.finalized, isTrue);
                // Copier owns chunk copying; no unreferenced original-id.c*.remote-* leaks.
                for (final key in result.snapshot.records.keys) {
                  expect(
                    key,
                    isNot(matches(RegExp(r'\.c\d+\.remote-'))),
                    reason: 'unreferenced raw chunk copy leaked: $key',
                  );
                }
              }
            }
          },
        );
      },
    );

    test(
      'mixing metadata and resource kinds under the same ID always throws CloudFormatException',
      () async {
        await checkPropertyAsync<({String id, int mismatchMask})>(
          description: 'CloudRecordMerger rejects conflicting metadata/resource kinds',
          pinnedExamples: const [
            (id: 'r-conflict', mismatchMask: 1), // remote differs
            (id: 'r-conflict', mismatchMask: 2), // local differs
            (id: 'r-conflict', mismatchMask: 4), // base differs
          ],
          generate: (rng, size) => (
            id: 'r-${rng.nextInt(100)}',
            mismatchMask: 1 + rng.nextInt(6), // non-uniform 3-bit mask: 1..6
          ),
          runs: 50,
          property: (sample) async {
            CloudSyncRecord build(int bit, int val) =>
                (sample.mismatchMask & bit) != 0
                ? _resource(sample.id, val)
                : _meta(sample.id, val);
            await expectLater(
              const CloudRecordMerger().merge(
                base: CloudSyncSnapshotData([build(4, 1)]),
                local: CloudSyncSnapshotData([build(2, 2)]),
                remote: CloudSyncSnapshotData([build(1, 3)]),
                resolve: (_) => ConflictChoice.local,
              ),
              throwsA(isA<CloudFormatException>()),
            );
          },
        );
      },
    );
  });

  group('CloudObjectNaming properties', () {
    const validAlphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-';
    const hexAlphabet = '0123456789abcdef';

    test('valid IDs round-trip through manifestFileName and snapshotIdFromManifestName', () {
      checkProperty<String>(
        description: 'CloudObjectNaming manifest round-trip',
        pinnedExamples: const ['a', 'snap_01-v2.0', '...'],
        generate: (rng, size) {
          final len = 1 + rng.nextInt(min(180, 1 + size * 2));
          var id = List.generate(
            len,
            (_) => validAlphabet[rng.nextInt(validAlphabet.length)],
          ).join();
          if (id == '.' || id == '..') id = 's$id';
          return id;
        },
        shrink: shrinkString,
        runs: 120,
        property: (id) {
          if (!CloudObjectNaming.isValidId(id)) return;
          final fileName = CloudObjectNaming.manifestFileName(id);
          expect(fileName, equals('$id.json'));
          expect(
            CloudObjectNaming.snapshotIdFromManifestName(fileName),
            equals(id),
          );
        },
      );
    });

    test('invalid IDs are always rejected by isValidId, validateId, and manifest parser', () {
      checkProperty<String>(
        description: 'CloudObjectNaming rejects invalid IDs',
        pinnedExamples: [
          '',
          '.',
          '..',
          'a/b',
          r'a\b',
          'a b',
          'a\x00b',
          'x' * 181,
          '中文',
        ],
        generate: (rng, size) {
          final mode = rng.nextInt(5);
          if (mode == 0) return rng.nextBool() ? '.' : '..';
          if (mode == 1) return 'a' * (181 + rng.nextInt(40));
          if (mode == 2) {
            const bad = ['/', r'\', ' ', ':', '*', '?', '\x00', '\n', '你'];
            return 'snap${bad[rng.nextInt(bad.length)]}id';
          }
          if (mode == 3) return '';
          return '../escape_${rng.nextInt(99)}';
        },
        runs: 100,
        property: (badId) {
          expect(CloudObjectNaming.isValidId(badId), isFalse);
          expect(
            () => CloudObjectNaming.validateId(badId),
            throwsA(isA<FormatException>()),
          );
          expect(
            () => CloudObjectNaming.manifestFileName(badId),
            throwsA(isA<FormatException>()),
          );
          expect(
            CloudObjectNaming.snapshotIdFromManifestName('$badId.json'),
            isNull,
          );
          expect(CloudObjectNaming.isContentAddressedId(badId), isFalse);
        },
      );
    });

    test('isContentAddressedId matches exact 64-char lowercase hex digests', () {
      checkProperty<String>(
        description: 'CloudObjectNaming content-addressed SHA-256 predicate',
        generate: (rng, size) => List.generate(
          64,
          (_) => hexAlphabet[rng.nextInt(hexAlphabet.length)],
        ).join(),
        runs: 80,
        property: (hex) {
          expect(CloudObjectNaming.isContentAddressedId(hex), isTrue);
          expect(CloudObjectNaming.isValidId(hex), isTrue);
          expect(
            CloudObjectNaming.isContentAddressedId(hex.substring(0, 63)),
            isFalse,
          );
          expect(CloudObjectNaming.isContentAddressedId('${hex}0'), isFalse);
          final upper = hex.toUpperCase();
          if (upper != hex) {
            expect(CloudObjectNaming.isContentAddressedId(upper), isFalse);
          }
        },
      );
    });
  });
}
