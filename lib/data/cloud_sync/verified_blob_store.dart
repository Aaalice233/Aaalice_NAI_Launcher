import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../core/cloud_sync/data_source.dart';
import '../../core/cloud_sync/models.dart';
import '../../core/cloud_sync/telemetry.dart';
import 'blob_file_worker.dart';

/// A payload handle whose backing blob was verified by [VerifiedBlobStore].
final class VerifiedBlobPayload extends CloudSyncPayload
    implements VerifiedCloudSyncPayload {
  VerifiedBlobPayload._(
    this._store, {
    required super.length,
    required super.sha256,
  }) : super(
         openRead: () =>
             Stream.fromFuture(_store._read((length: length, sha256: sha256))),
       );

  final VerifiedBlobStore _store;

  /// The store has verified the content, which is not hashed again.
  @override
  Future<Uint8List> readBytes() async {
    CloudSyncTelemetry.recordPayloadOpen();
    final content = await _store._read((length: length, sha256: this.sha256));
    CloudSyncTelemetry.recordLocalRead(content.length);
    return content;
  }
}

typedef BlobIdentity = ({int length, String sha256});

/// Process-local content-addressed storage for verified cloud payloads.
///
/// A new store instance deliberately starts with an empty verification cache:
/// the first access after process reconstruction verifies both length and hash.
final class VerifiedBlobStore {
  VerifiedBlobStore(Directory root)
    : root = Directory('${root.path}/blobs'),
      _temporary = Directory('${root.path}/blob-temporary');

  final Directory root;
  final Directory _temporary;
  late final BlobFileWorker _files = BlobFileWorker(root, _temporary);
  late final String _path = root.absolute.path;
  final Map<String, BlobFileState> _verified = {};

  /// Fails without storing anything if [bytes] are not what [expectedSha256]
  /// says. Replaces what is left of the same content if it was damaged.
  Future<VerifiedBlobPayload> putBytes(
    List<int> bytes, {
    String? expectedSha256,
  }) async {
    if (bytes.length > maxCloudRecordPayloadBytes) {
      throw const CloudFormatException('record is too large');
    }
    CloudSyncTelemetry.recordHashPass();
    final digest = sha256.convert(bytes).toString();
    if (expectedSha256 != null && digest != expectedSha256) {
      throw const CloudFormatException('record payload verification failed');
    }
    final [result] = await _run([
      BlobFileRequest.store(
        bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
        digest,
        known: _verified[digest],
      ),
    ]);
    if (result.isWritten) {
      CloudSyncTelemetry.recordLocalWrite(bytes.length, flushed: true);
    }
    return _handle((length: bytes.length, sha256: digest));
  }

  Future<VerifiedBlobPayload> open(BlobIdentity blob) async {
    await _requireAll([blob]);
    return _handle(blob);
  }

  /// Null if there is no such blob, or none that is intact.
  Future<VerifiedBlobPayload?> tryOpen(BlobIdentity blob) async {
    final [result] = await _run([_check(blob)]);
    return result.isIntact ? _handle(blob) : null;
  }

  /// Handles by SHA-256.
  Future<Map<String, VerifiedBlobPayload>> openAll(
    Iterable<BlobIdentity> blobs,
  ) async {
    await _requireAll(blobs);
    return {for (final blob in blobs) blob.sha256: _handle(blob)};
  }

  /// Checks that [payloads] come from this store and are still intact.
  Future<void> assertVerifiedHandles(
    Iterable<VerifiedBlobPayload> payloads,
  ) async {
    for (final payload in payloads) {
      if (payload._store._path != _path ||
          !_verified.containsKey(payload.sha256)) {
        throw const CloudFormatException('payload handle is not verified');
      }
    }
    await _requireAll([
      for (final payload in payloads)
        (length: payload.length, sha256: payload.sha256),
    ]);
  }

  Future<int> sweep(
    Set<String> liveSha256, {
    Duration gracePeriod = const Duration(days: 7),
  }) async {
    final cutoff = DateTime.now().toUtc().subtract(gracePeriod);
    await _removeExpiredTemporaryFiles(cutoff);
    if (!await root.exists()) return 0;
    final candidates = <File>[];
    await for (final entity in root.list()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (name.endsWith('.part') ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(name) ||
          liveSha256.contains(name)) {
        continue;
      }
      final modified = (await entity.lastModified()).toUtc();
      if (modified.isBefore(cutoff)) candidates.add(entity);
    }
    var deleted = 0;
    for (final file in candidates) {
      final name = file.uri.pathSegments.last;
      if (liveSha256.contains(name) || !await file.exists()) continue;
      await file.delete();
      _verified.remove(name);
      deleted++;
    }
    return deleted;
  }

  Future<void> _removeExpiredTemporaryFiles(DateTime cutoff) async {
    if (!await _temporary.exists()) return;
    await for (final entity in _temporary.list()) {
      if (entity is! File) continue;
      final modified = (await entity.lastModified()).toUtc();
      if (modified.isBefore(cutoff) && await entity.exists()) {
        await entity.delete();
      }
    }
  }

  VerifiedBlobPayload _handle(BlobIdentity blob) =>
      VerifiedBlobPayload._(this, length: blob.length, sha256: blob.sha256);

  Future<Uint8List> _read(BlobIdentity blob) async {
    final [result] = await _run([_check(blob, wantsContent: true)]);
    _requireIntact(result);
    return result.content!;
  }

  Future<void> _requireAll(Iterable<BlobIdentity> blobs) async {
    // Entries that share a preview share its blob.
    final results = await _run([
      for (final blob in blobs.toSet()) _check(blob),
    ]);
    results.forEach(_requireIntact);
  }

  static void _requireIntact(BlobFileResult result) {
    if (result.isIntact) return;
    throw CloudDamagedLocalStateException(
      result.failure ?? 'verified blob is missing',
    );
  }

  BlobFileRequest _check(BlobIdentity blob, {bool wantsContent = false}) =>
      BlobFileRequest.check(
        length: blob.length,
        sha256: blob.sha256,
        known: _verified[blob.sha256],
        wantsContent: wantsContent,
      );

  /// Remembers which blobs are intact.
  Future<List<BlobFileResult>> _run(List<BlobFileRequest> requests) async {
    final results = await _files.run(requests);
    for (final (index, request) in requests.indexed) {
      final BlobFileResult(:state, :isHashed) = results[index];
      if (isHashed) {
        CloudSyncTelemetry.recordHashPass();
        CloudSyncTelemetry.recordLocalRead(request.length);
      }
      if (state == null) {
        _verified.remove(request.sha256);
      } else {
        _verified[request.sha256] = state;
      }
    }
    return results;
  }
}
