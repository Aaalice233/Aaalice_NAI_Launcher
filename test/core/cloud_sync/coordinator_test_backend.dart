import 'dart:typed_data';

import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';

class CoordinatorTestBackend
    implements CloudSyncBackend, CloudObjectInventoryBackend {
  final Map<String, CloudObjectRead> objects = {};
  final List<String> events = [];
  CloudHeadRead? head;
  int revision = 0;
  bool loseFirstObjectResponse = false;
  bool loseHeadResponse = false;
  OperationToken? cancelAfterHeadToken;
  OperationToken? readHeadOperation;
  final Map<String, List<Uint8List>> putAttempts = {};
  var inventoryCalls = 0;
  var objectReads = 0;

  /// The manifest HEAD points to, with its pages put together.
  Future<SnapshotManifest> publishedManifest() {
    final id = SnapshotHead.decode(head!.bytes).snapshotId;
    return SnapshotManifestDocument.decode(
      objects['snapshot.$id']!.bytes,
    ).resolve(
      (pages) async => [
        for (final page in pages) objects[page.objectId]!.bytes,
      ],
    );
  }

  @override
  Future<CloudObjectInventoryResult> findExistingObjects(
    Map<String, int> expectedObjects, {
    Map<String, String> trustedRevisions = const {},
    OperationToken? token,
    CloudObjectInventoryProgressCallback? onProgress,
  }) async {
    inventoryCalls++;
    final existing = <String>{};
    for (final entry in expectedObjects.entries) {
      final remote = objects[entry.key];
      if (remote == null) continue;
      if (remote.bytes.length != entry.value) {
        throw const CloudBackendException(
          CloudBackendErrorKind.conflict,
          'object inventory size conflict',
        );
      }
      existing.add(entry.key);
    }
    return CloudObjectInventoryResult(
      existingObjectIds: existing,
      verifiedRevisions: {for (final id in existing) id: objects[id]!.revision},
    );
  }

  @override
  Map<String, String> verifiedObjectProofs(Iterable<String> objectIds) => {
    for (final objectId in objectIds)
      if (objects[objectId] case final object?) objectId: object.revision,
  };

  @override
  Future<CloudObjectRead?> readObject(String objectId) async {
    objectReads++;
    return objects[objectId];
  }

  @override
  Future<CloudObjectRead?> readSnapshotManifest(String snapshotId) async =>
      objects['snapshot.$snapshotId'];
  @override
  Future<CloudHeadRead?> readHead() async {
    OperationToken.current?.throwIfCancelled();
    readHeadOperation = OperationToken.current;
    return head;
  }

  @override
  Future<CloudCommitResult> putObject(
    String objectId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    _requireWithin(maxCloudObjectResponseBytes, bytes);
    events.add(objectId);
    putAttempts.putIfAbsent(objectId, () => []).add(Uint8List.fromList(bytes));
    final existing = objects[objectId];
    if (existing != null) return CloudCommitResult(revision: existing.revision);
    final value = CloudObjectRead(
      bytes: Uint8List.fromList(bytes),
      revision: 'r${++revision}',
    );
    objects[objectId] = value;
    if (loseFirstObjectResponse && !objectId.startsWith('snapshot.')) {
      loseFirstObjectResponse = false;
      throw const CloudBackendException(
        CloudBackendErrorKind.network,
        'simulated response loss',
      );
    }
    return CloudCommitResult(revision: value.revision);
  }

  @override
  Future<CloudCommitResult> putSnapshotManifest(
    String snapshotId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    _requireWithin(maxCloudManifestResponseBytes, bytes);
    return putObject(
      'snapshot.$snapshotId',
      bytes,
      sha256: sha256,
      payloadVerified: payloadVerified,
    );
  }

  @override
  Future<CloudCommitResult> commitHead(
    Uint8List bytes, {
    required String? expectedRevision,
  }) async {
    _requireWithin(maxCloudHeadResponseBytes, bytes);
    if (expectedRevision != head?.revision) {
      throw const CloudBackendException(
        CloudBackendErrorKind.conflict,
        'CAS failed',
      );
    }
    events.add('head');
    head = CloudHeadRead(
      bytes: Uint8List.fromList(bytes),
      revision: 'r${++revision}',
    );
    cancelAfterHeadToken?.cancel();
    cancelAfterHeadToken = null;
    if (loseHeadResponse) {
      loseHeadResponse = false;
      throw const CloudBackendException(
        CloudBackendErrorKind.network,
        'simulated HEAD response loss',
      );
    }
    return CloudCommitResult(revision: head!.revision);
  }

  @override
  Future<List<String>> listSnapshotIds({int limit = 20}) async => objects.keys
      .where((key) => key.startsWith('snapshot.'))
      .map((key) => key.substring('snapshot.'.length))
      .take(limit)
      .toList();
  @override
  Future<CloudBackendCapability> testCapability() async =>
      const CloudBackendCapability(
        mode: CloudBackendMode.bidirectional,
        message: 'ok',
      );
  @override
  Future<void> deleteNamespace() async {
    objects.clear();
    head = null;
  }

  static void _requireWithin(int maxBytes, Uint8List bytes) {
    if (bytes.length > maxBytes) {
      throw const CloudBackendException(
        CloudBackendErrorKind.payloadTooLarge,
        'upload exceeds the provider limit',
      );
    }
  }
}
