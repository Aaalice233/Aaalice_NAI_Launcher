import 'dart:math';

import '../bounded_transfer_scheduler.dart';
import '../operation.dart';
import 'cloud_sync_backend.dart';

/// What one directory listing revealed about the objects a backup needs.
class CloudObjectListing<T> {
  const CloudObjectListing(this.found, {required this.isComplete});

  final Map<String, T> found;

  /// Whether an object missing from [found] is known to be absent.
  final bool isComplete;
}

/// Listed files that cost about as much as looking up one object by name.
const _listedFilesPerLookup = 40;
const _minListedFiles = 10000;

/// Finds the [expectedIds] that exist. A listing answers for all of them at
/// once; when it covers far more files than the backup needs or cannot be
/// read, the remaining ones are looked up by name, so files left behind by
/// earlier backups never block a sync.
Future<Map<String, T>> locateCloudObjects<T>({
  required Iterable<String> expectedIds,
  required int maxConcurrentItems,
  required Future<CloudObjectListing<T>> Function(int maxFiles) readListing,
  required Future<T?> Function(String objectId) lookUp,
  OperationToken? token,
  CloudObjectInventoryProgressCallback? onProgress,
}) async {
  final cancellation = token ?? OperationToken.current ?? OperationToken();
  if (!identical(OperationToken.current, cancellation)) {
    return cancellation.runInScope(
      () => locateCloudObjects(
        expectedIds: expectedIds,
        maxConcurrentItems: maxConcurrentItems,
        readListing: readListing,
        lookUp: lookUp,
        token: cancellation,
        onProgress: onProgress,
      ),
    );
  }

  final ids = expectedIds.toSet();
  final found = <String, T>{};
  try {
    final listing = await readListing(
      max(_minListedFiles, ids.length * _listedFilesPerLookup),
    );
    if (listing.isComplete) return listing.found;
    found.addAll(listing.found);
  } on CloudBackendException catch (error) {
    if (!affectsOnlyListings(error)) rethrow;
  }

  final remaining = ids.where((id) => !found.containsKey(id)).toList();
  var located = ids.length - remaining.length;
  final limits = cloudTransferPlatformLimits;
  final scheduler = BoundedTransferScheduler(
    maxConcurrentItems: maxConcurrentItems.clamp(1, limits.maxConcurrentItems),
  );
  await scheduler.run<String, void>(
    items: [
      for (final id in remaining) BoundedTransferItem(value: id, bytes: 0),
    ],
    token: cancellation,
    transfer: (id) async {
      final object = await lookUp(id);
      if (object != null) found[id] = object;
      onProgress?.call(
        CloudObjectInventoryProgress(
          objectsCompleted: ++located,
          objectsTotal: ids.length,
          bytesCompleted: 0,
          bytesTotal: 0,
        ),
      );
    },
  );
  return found;
}

/// Whether a server that failed a whole listing can still answer for a single
/// object. Rejected credentials and rate limits would fail either way.
bool affectsOnlyListings(CloudBackendException error) => switch (error.kind) {
  CloudBackendErrorKind.authentication ||
  CloudBackendErrorKind.authorization ||
  CloudBackendErrorKind.rateLimited => false,
  CloudBackendErrorKind.network ||
  CloudBackendErrorKind.payloadTooLarge => true,
  // Proxies answer an overlong listing with codes of their own, like 524.
  _ =>
    error is CloudUnreadableResponseException || (error.statusCode ?? 0) >= 500,
};
