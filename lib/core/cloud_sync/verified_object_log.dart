import 'dart:math';

import 'backend/cloud_sync_backend.dart';
import 'data_source.dart';

/// Saves the proofs a backend collects while an operation is still running, so
/// that the next one does not transfer the same objects again after an
/// interruption or a restart.
class VerifiedObjectLog {
  VerifiedObjectLog._(this._backend, this._cache);

  /// Null when either side does not support proofs.
  static VerifiedObjectLog? connect(
    CloudSyncBackend backend,
    CloudSyncDataSource dataSource,
  ) => switch ((backend, dataSource)) {
    (
      final CloudObjectInventoryBackend backend,
      final CloudObjectVerificationDataSource cache,
    ) =>
      VerifiedObjectLog._(backend, cache),
    _ => null,
  };

  static const _batchSize = 128;
  static const _unusedProofs = 10000;

  final CloudObjectInventoryBackend _backend;
  final CloudObjectVerificationDataSource _cache;
  final Map<String, String> _saved = {};
  final List<String> _pending = [];
  Future<void> _writes = Future<void>.value();
  var _checkedObjects = 0;

  Future<Map<String, String>> load() async {
    final proofs = await _cache.readVerifiedCloudObjects();
    _saved.addAll(proofs);
    return proofs;
  }

  /// Notes that the backend may now hold a proof for [objectId].
  Future<void> add(String objectId) async {
    _pending.add(objectId);
    if (_pending.length >= _batchSize) await flush();
  }

  Future<void> addAll(Iterable<String> objectIds) {
    _pending.addAll(objectIds);
    return flush();
  }

  /// Saves what a running check of [objectIds] has settled so far, in case the
  /// app is closed before it ends. Every save looks through all of them.
  void checkIn(Iterable<String> objectIds) {
    final interval = max(_batchSize, objectIds.length ~/ 50);
    if (++_checkedObjects % interval == 0) addAll(objectIds).ignore();
  }

  Future<void> flush() {
    final proofs = _backend.verifiedObjectProofs(_pending)
      ..removeWhere((objectId, proof) => _saved[objectId] == proof);
    _pending.clear();
    if (proofs.isNotEmpty) {
      _saved.addAll(proofs);
      _writes = _writes.then((_) => _cache.appendVerifiedCloudObjects(proofs));
    }
    return _writes;
  }

  /// Forgets everything except [objectIds] once the cache mostly holds proofs
  /// of older backups.
  Future<void> compact(Set<String> objectIds) async {
    if (_saved.length <= 2 * objectIds.length + _unusedProofs) return;
    await _writes;
    await _cache.writeVerifiedCloudObjects({
      for (final objectId in objectIds)
        if (_saved[objectId] case final proof?) objectId: proof,
    });
  }
}
