import '../portable_sync_record.dart';
import 'review_section.dart';

/// Bookkeeping the user never edits. Both sides are joined without asking:
/// nothing here is overwritten or deleted.
class SilentReviewSection extends ReviewSection {
  const SilentReviewSection(
    super.category, {
    this.belongs,
    this.returnsOnceRemoved,
  });

  final bool Function(PortableSyncRecord record)? belongs;

  /// Picks records that come back even if they were removed here, because
  /// others depend on them.
  final bool Function(PortableSyncRecord record)? returnsOnceRemoved;

  @override
  bool owns(PortableSyncRecord record) => belongs?.call(record) ?? true;

  @override
  Iterable<ReviewItem> items(Iterable<ReviewRecord> records) => const [];

  @override
  Iterable<ReviewedRecord> resolve(ReviewResolution resolution) sync* {
    for (final cloudId in resolution.local.keys) {
      yield ReviewedRecord.local(cloudId);
    }
    for (final record in resolution.remote.values) {
      if (resolution.local.containsKey(record.cloudId)) continue;
      final removedHere =
          resolution.base.containsKey(record.cloudId) &&
          !(returnsOnceRemoved?.call(record.portable) ?? false);
      if (!removedHere) yield ReviewedRecord.remote(record.cloudId);
    }
  }
}
