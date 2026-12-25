import '../bounded_transfer_scheduler.dart';
import '../operation.dart';
import 'cloud_sync_backend.dart';

class CloudObjectInventoryCandidate {
  const CloudObjectInventoryCandidate({
    required this.objectId,
    required this.size,
    required this.revision,
    String? verificationRevision,
  }) : verificationRevision = verificationRevision ?? revision;

  final String objectId;
  final int size;
  final String revision;
  final String verificationRevision;
}

/// Accepts candidates that [isTrusted] recognizes and downloads the others
/// through [verify], which tells whether the stored bytes are the object.
/// [onVerified] runs as soon as one is accepted, so that a failure halfway
/// keeps everything checked before it.
Future<CloudObjectInventoryResult> verifyCloudObjectInventory({
  required Iterable<CloudObjectInventoryCandidate> candidates,
  required bool Function(CloudObjectInventoryCandidate candidate) isTrusted,
  required int maxConcurrentItems,
  required Future<bool> Function(CloudObjectInventoryCandidate candidate)
  verify,
  required void Function(CloudObjectInventoryCandidate candidate) onVerified,
  OperationToken? token,
  CloudObjectInventoryProgressCallback? onProgress,
}) async {
  final cancellation = token ?? OperationToken.current ?? OperationToken();
  if (!identical(OperationToken.current, cancellation)) {
    return cancellation.runInScope(
      () => verifyCloudObjectInventory(
        candidates: candidates,
        isTrusted: isTrusted,
        maxConcurrentItems: maxConcurrentItems,
        verify: verify,
        onVerified: onVerified,
        token: cancellation,
        onProgress: onProgress,
      ),
    );
  }

  final items = candidates.toList(growable: false);
  if (items.isEmpty) return CloudObjectInventoryResult.empty();
  final totalBytes = items.fold<int>(0, (sum, item) => sum + item.size);
  var completedObjects = 0;
  var completedBytes = 0;
  final verifiedRevisions = <String, String>{};

  void reportProgress() {
    onProgress?.call(
      CloudObjectInventoryProgress(
        objectsCompleted: completedObjects,
        objectsTotal: items.length,
        bytesCompleted: completedBytes,
        bytesTotal: totalBytes,
      ),
    );
  }

  void settle(
    CloudObjectInventoryCandidate candidate, {
    required bool isValid,
  }) {
    completedObjects++;
    completedBytes += candidate.size;
    if (!isValid) return;
    verifiedRevisions[candidate.objectId] = candidate.verificationRevision;
    onVerified(candidate);
  }

  reportProgress();
  final untrusted = <CloudObjectInventoryCandidate>[];
  for (final item in items) {
    if (isTrusted(item)) {
      settle(item, isValid: true);
    } else {
      untrusted.add(item);
    }
  }
  reportProgress();
  final limits = cloudTransferPlatformLimits;
  final scheduler = BoundedTransferScheduler(
    maxConcurrentItems: maxConcurrentItems.clamp(1, limits.maxConcurrentItems),
    maxBytesInFlight: limits.maxBytesInFlight,
  );
  await scheduler.run<CloudObjectInventoryCandidate, void>(
    items: [
      for (final item in untrusted)
        BoundedTransferItem(value: item, bytes: item.size),
    ],
    token: cancellation,
    transfer: (candidate) async {
      await cancellation.checkpoint();
      settle(candidate, isValid: await verify(candidate));
      await cancellation.checkpoint();
      reportProgress();
    },
  );
  return CloudObjectInventoryResult(
    existingObjectIds: verifiedRevisions.keys.toSet(),
    verifiedRevisions: verifiedRevisions,
  );
}
