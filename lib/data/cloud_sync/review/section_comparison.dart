import 'dart:math';

import '../../../core/cloud_sync/change_review.dart';
import 'review_section.dart';

/// One section as local data, the backup and the last sync have it.
class SectionComparison {
  SectionComparison(
    this.adapterId,
    this.section, {
    required this.local,
    required this.remote,
    required this.base,
  });

  final String adapterId;
  final ReviewSection section;
  final Map<String, ReviewRecord> local;
  final Map<String, ReviewRecord> remote;
  final Map<String, ReviewRecord> base;

  late final Map<String, ReviewItem> localItems = _read(local);
  late final Map<String, ReviewItem> remoteItems = _read(remote);
  late final Map<String, ReviewItem> _baseItems = _read(base);

  bool get _synced => base.isNotEmpty;

  String get orderId => 'order/$adapterId';

  Map<String, ReviewItem> _read(Map<String, ReviewRecord> records) => {
    for (final item in section.items(records.values)) item.id: item,
  };

  /// Names, containers and needs are resolved by [SnapshotReviewer], because
  /// they can lie in other sections.
  ///
  /// With [remoteIsComplete] a missing item is a deletion even if nothing of
  /// its kind is left.
  Iterable<ItemDifference> differences({required bool remoteIsComplete}) sync* {
    final tracking = (remoteIsComplete ? local : remote).values;
    for (final id in {...localItems.keys, ...remoteItems.keys}) {
      final here = localItems[id];
      final there = remoteItems[id];
      if (here != null && there != null) {
        if (here.differences(there, fromBackup: true).isNotEmpty) {
          yield ItemDifference(
            CloudSyncItemChangeKind.modified,
            _originOfEdit(here, there),
            here,
            there,
          );
        }
      } else if (there != null) {
        yield ItemDifference(
          CloudSyncItemChangeKind.added,
          _originOfMissing(there, missingHere: true),
          null,
          there,
        );
      } else if (section.tracks(here!, tracking)) {
        yield ItemDifference(
          CloudSyncItemChangeKind.deleted,
          _originOfMissing(here, missingHere: false),
          here,
          null,
        );
      }
    }
  }

  /// Null when both sides have their items in the same order.
  CloudSyncChangeOrigin? get originOfOrder {
    if (_sameOrder(localItems, remoteItems)) return null;
    if (!_synced) return CloudSyncChangeOrigin.unknown;
    if (_sameOrder(localItems, _baseItems)) return CloudSyncChangeOrigin.cloud;
    return _sameOrder(remoteItems, _baseItems)
        ? CloudSyncChangeOrigin.local
        : CloudSyncChangeOrigin.both;
  }

  bool hasSameOrderAs(SectionComparison other) =>
      _sameOrder(localItems, other.localItems);

  /// Additions shift the numbers of the items after them without moving any.
  /// Such numbers are taken along unless the local ones changed as well.
  bool usesRemoteOrder(Set<String> accepted) => originOfOrder == null
      ? _synced && _sameNumbers(localItems, _baseItems)
      : accepted.contains(orderId);

  CloudSyncChangeOrigin _originOfEdit(ReviewItem here, ReviewItem there) {
    if (!_synced) return CloudSyncChangeOrigin.unknown;
    final before = _baseItems[here.id];
    if (before == null) return CloudSyncChangeOrigin.both;
    // The last sync knows nothing about a file that could not be read.
    final replacesUnreadable = here.unreadable.keys.any(
      there.values.containsKey,
    );
    if (!replacesUnreadable && ReviewItem.same(before, here)) {
      return CloudSyncChangeOrigin.cloud;
    }
    return before.differences(there, fromBackup: true).isEmpty
        ? CloudSyncChangeOrigin.local
        : CloudSyncChangeOrigin.both;
  }

  CloudSyncChangeOrigin _originOfMissing(
    ReviewItem present, {
    required bool missingHere,
  }) {
    if (!_synced) return CloudSyncChangeOrigin.unknown;
    final before = _baseItems[present.id];
    final whereItIs = missingHere
        ? CloudSyncChangeOrigin.cloud
        : CloudSyncChangeOrigin.local;
    final whereItIsMissing = missingHere
        ? CloudSyncChangeOrigin.local
        : CloudSyncChangeOrigin.cloud;
    if (before == null) return whereItIs;
    return ReviewItem.same(before, present)
        ? whereItIsMissing
        : CloudSyncChangeOrigin.both;
  }

  static bool _sameNumbers(
    Map<String, ReviewItem> left,
    Map<String, ReviewItem> right,
  ) => left.values.every((item) {
    final other = right[item.id];
    return other == null || other.order == item.order;
  });

  static bool _sameOrder(
    Map<String, ReviewItem> left,
    Map<String, ReviewItem> right,
  ) {
    final lists = <(CloudSyncItemType, Object?), List<(num, num)>>{};
    for (final item in left.values) {
      final other = right[item.id];
      if (item.order == null ||
          other?.order == null ||
          other!.orderGroup != item.orderGroup) {
        continue;
      }
      (lists[(item.type, item.orderGroup)] ??= []).add((
        item.order!,
        other.order!,
      ));
    }
    return lists.values.every(_neverFalls);
  }

  /// Whether the second numbers never fall while the first ones rise.
  static bool _neverFalls(List<(num, num)> pairs) {
    pairs.sort((a, b) => a.$1.compareTo(b.$1));
    num? current;
    num passed = double.negativeInfinity;
    num highest = double.negativeInfinity;
    for (final (left, right) in pairs) {
      if (left != current) {
        current = left;
        passed = highest;
      }
      if (right < passed) return false;
      highest = max(highest, right);
    }
    return true;
  }
}

/// An item that is not the same on both sides.
class ItemDifference {
  const ItemDifference(this.kind, this.origin, this.local, this.remote);

  final CloudSyncItemChangeKind kind;
  final CloudSyncChangeOrigin origin;
  final ReviewItem? local;
  final ReviewItem? remote;

  ReviewItem get item => (remote ?? local)!;
}
