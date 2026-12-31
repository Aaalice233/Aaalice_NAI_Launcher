import 'package:crypto/crypto.dart' as hashes;

import 'data_source.dart';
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
  static Future<Map<String, List<String>>> pack(
    List<SnapshotRecordRef> refs,
    Map<String, CloudSyncPayload> payloads,
    OperationToken token, {
    SnapshotLayout previous = const SnapshotLayout(),
  }) async {
    final packer = SnapshotObjectPacker._(payloads, token);
    final documents = {
      for (final ref in refs)
        if (_isSmallDocument(ref)) ref.objectId!,
    };
    // Resources change far less often than documents. Apart from each other,
    // an edited document never makes images travel again.
    final resources = {
      for (final ref in refs)
        if (_isSmallResource(ref) && !documents.contains(ref.objectId))
          ref.objectId!,
    };
    // Packing what the cloud already holds would upload all of it again.
    final singles = resources.intersection(previous.singles);
    if (packer._bytesOf(singles) >= targetBytes ~/ 2) {
      resources.removeAll(singles);
    }
    await packer._pack(documents, previous.packs);
    await packer._pack(resources, previous.packs);
    return {
      for (final id in packer._packs.keys.toList()..sort())
        id: packer._packs[id]!,
    };
  }

  Future<void> _pack(
    Set<String> objects,
    Map<String, List<String>> previous,
  ) async {
    final remaining = {...objects};
    // Known packs keep their id. Reading them again only to name them would
    // touch every file of the library.
    void keepWhere(bool Function(List<String> members) isWanted) {
      for (final MapEntry(key: id, value: members) in previous.entries) {
        if (remaining.containsAll(members) &&
            _fits(members) &&
            isWanted(members) &&
            _add(id, members)) {
          remaining.removeAll(members);
        }
      }
    }

    keepWhere(_isHalfFull);
    // Smaller packs are merged with whatever else has to travel this time.
    keepWhere((members) => members.length == remaining.length);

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
  ]) async* {
    for (final member in members) {
      await (token ?? OperationToken.current)?.checkpoint();
      yield await member.readBytes();
    }
  }
}
