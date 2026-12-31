import 'package:crypto/crypto.dart' as hashes;

import 'data_source.dart';
import 'item_batches.dart';
import 'models.dart';
import 'operation.dart';
import 'snapshot_layout.dart';

/// Packs transport objects without changing record identity or merge granularity.
class SnapshotObjectPacker {
  SnapshotObjectPacker._(this._payloads, this._token)
    : _recordObjects = _payloads.keys.toSet();

  static const targetBytes = 1024 * 1024;
  static const smallObjectBytes = 64 * 1024;
  static const smallResourceBytes = 256 * 1024;

  /// The member list of a pack has to fit in one manifest page.
  static const maxMembers = 15 * 1024;

  final Map<String, CloudSyncPayload> _payloads;
  final OperationToken _token;
  final Set<String> _recordObjects;
  final Map<String, List<String>> _packs = {};

  static bool _isSmallDocument(SnapshotRecordRef ref) =>
      !ref.deleted &&
      (!ref.binary || ref.kind == 'metadata') &&
      ref.size! <= smallObjectBytes;

  static bool _isSmallResource(SnapshotRecordRef ref) =>
      !ref.deleted &&
      ref.binary &&
      ref.kind != 'metadata' &&
      ref.size! <= smallResourceBytes;

  /// Replaces small objects in [payloads] with packs and returns their members.
  /// Packs of the [previous] backup come first and in their order.
  ///
  /// Records in [appendOnly] are never edited. Their documents get packs of
  /// their own, so that an edit elsewhere does not make them travel again.
  static Future<Map<String, List<String>>> pack(
    List<SnapshotRecordRef> refs,
    Map<String, CloudSyncPayload> payloads,
    OperationToken token, {
    SnapshotLayout previous = const SnapshotLayout(),
    Set<String> appendOnly = const {},
  }) async {
    final packer = SnapshotObjectPacker._(payloads, token);
    final documents = <String>{};
    final additions = <String>{};
    for (final ref in refs) {
      if (!_isSmallDocument(ref)) continue;
      (appendOnly.contains(ref.recordId) ? additions : documents).add(
        ref.objectId!,
      );
    }
    additions.removeAll(documents);
    // Resources change far less often than documents. Apart from each other,
    // an edited document never makes images travel again.
    final resources = {
      for (final ref in refs)
        if (_isSmallResource(ref) &&
            !documents.contains(ref.objectId) &&
            !additions.contains(ref.objectId))
          ref.objectId!,
    };
    // Packing what the cloud already holds would upload all of it again.
    final singles = resources.intersection(previous.singles);
    if (packer._bytesOf(singles) >= targetBytes ~/ 2) {
      resources.removeAll(singles);
    }
    packer._keepMixedPacks(documents, additions, previous.packs);
    await packer._pack(documents, previous.packs);
    await packer._pack(resources, previous.packs);
    await packer._pack(additions, previous.packs);
    return {
      for (final id in previous.packs.keys) id: ?packer._packs.remove(id),
      ...packer._packs,
    };
  }

  /// Earlier releases packed all documents together. Such a pack stays until
  /// one of its members changes, because dividing it uploads all of it again.
  void _keepMixedPacks(
    Set<String> documents,
    Set<String> additions,
    Map<String, List<String>> previous,
  ) {
    final remaining = {...documents, ...additions};
    _keepPacks(
      remaining,
      previous,
      (members) =>
          _isHalfFull(members) &&
          members.any(documents.contains) &&
          members.any(additions.contains),
    );
    documents.retainAll(remaining);
    additions.retainAll(remaining);
  }

  Future<void> _pack(
    Set<String> objects,
    Map<String, List<String>> previous,
  ) async {
    final remaining = {...objects};
    _keepPacks(remaining, previous, _isHalfFull);
    // Smaller packs are merged with whatever else has to travel this time.
    _keepPacks(
      remaining,
      previous,
      (members) => members.length == remaining.length,
    );

    var group = <String>[];
    var length = 0;
    for (final id in remaining.toList()..sort()) {
      await _token.checkpoint();
      final size = _payloads[id]!.length;
      if (length + size > targetBytes || group.length == maxMembers) {
        await _packGroup(group);
        group = [];
        length = 0;
      }
      group.add(id);
      length += size;
    }
    await _packGroup(group);
  }

  /// Takes over the wanted packs whose members are all among [remaining], and
  /// removes those. Known packs keep their id: reading them again only to name
  /// them would touch every file of the library.
  void _keepPacks(
    Set<String> remaining,
    Map<String, List<String>> previous,
    bool Function(List<String> members) isWanted,
  ) {
    for (final MapEntry(key: id, value: members) in previous.entries) {
      if (remaining.containsAll(members) &&
          _fits(members) &&
          isWanted(members) &&
          _add(id, members)) {
        remaining.removeAll(members);
      }
    }
  }

  bool _fits(List<String> members) =>
      members.length <= maxMembers && _bytesOf(members) <= targetBytes;

  bool _isHalfFull(List<String> members) =>
      members.length >= maxMembers ~/ 2 ||
      _bytesOf(members) >= targetBytes ~/ 2;

  int _bytesOf(Iterable<String> objects) =>
      objects.fold(0, (sum, id) => sum + _payloads[id]!.length);

  Future<void> _packGroup(List<String> group) async {
    if (group.length < 2) return;
    final members = [for (final id in group) _payloads[id]!];
    final digest = await hashes.sha256
        .bind(_readMembers(members, _token))
        .single;
    _add(digest.toString(), group);
  }

  bool _add(String id, List<String> group) {
    // A concatenation can equal an existing record (e.g. an empty member).
    // Keep those records independent rather than making an ambiguous pack.
    if (_recordObjects.contains(id) || _payloads.containsKey(id)) return false;
    final members = [for (final id in group) _payloads.remove(id)!];
    _packs[id] = group;
    _payloads[id] = CloudSyncPayload(
      length: members.fold(0, (sum, member) => sum + member.length),
      sha256: id,
      openRead: () => _readMembers(members),
    );
    return true;
  }

  static Stream<List<int>> _readMembers(
    List<CloudSyncPayload> members, [
    OperationToken? token,
  ]) => Stream.fromFuture(
    mapInBatches(
      members,
      (member) => member.readBytes(),
      token: token ?? OperationToken.current,
    ),
  ).expand((contents) => contents);
}
