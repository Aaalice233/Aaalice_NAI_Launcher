import '../../../core/cloud_sync/change_review.dart';
import '../portable_sync_record.dart';
import 'record_shape.dart';
import 'review_section.dart';

/// A section in which every record is one item.
class RecordReviewSection extends ReviewSection {
  const RecordReviewSection(
    super.category,
    this.adapterId,
    this.shapeOf, {
    this.tracksDeletions = true,
  });

  /// Shows records of an adapter that does not describe them itself.
  RecordReviewSection.undescribed(this.adapterId)
    : shapeOf = ((record) =>
          RecordShape(CloudSyncItemType.other, title: (_) => record.id)),
      tracksDeletions = true,
      super(CloudSyncItemCategory.settings);

  final String adapterId;
  final RecordShape Function(PortableSyncRecord record) shapeOf;
  final bool tracksDeletions;

  String itemId(PortableSyncRecord record) => '$adapterId/${record.id}';

  @override
  bool tracks(ReviewItem item, Iterable<ReviewRecord> remote) =>
      tracksDeletions && super.tracks(item, remote);

  @override
  bool isSamePart(
    PortableSyncRecord record,
    String part,
    Object? one,
    Object? other,
  ) {
    final normalize = shapeOf(record).fields[part]?.compare;
    return super.isSamePart(
      record,
      part,
      normalize == null ? one : normalize(one),
      normalize == null ? other : normalize(other),
    );
  }

  @override
  Iterable<ReviewItem> items(Iterable<ReviewRecord> records) sync* {
    for (final record in records) {
      final item = shapeOf(record.portable).read(
        itemId(record.portable),
        record.data,
        resourceDigest: record.resourceDigest,
        damagedResource: record.damagedResource,
      );
      if (item != null) yield item;
    }
  }

  @override
  Iterable<ReviewedRecord> resolve(ReviewResolution resolution) {
    final chosen = <String, _Choice>{};
    for (final cloudId in {
      ...resolution.local.keys,
      ...resolution.remote.keys,
    }) {
      final here = resolution.local[cloudId];
      final there = resolution.remote[cloudId];
      final portable = (here ?? there)!.portable;
      final id = itemId(portable);
      final shape = shapeOf(portable);
      if (there != null && resolution.accepted.contains(id)) {
        chosen[id] = _Choice(
          cloudId,
          shape,
          fromRemote: true,
          keepsLocalResource: there.hasLocalResource,
          original: there.data,
          data: shape.rewrite(
            there.hasLocalResource
                ? shape.describeResourceOf(here!.data, there.data)
                : there.data,
            local: here?.data,
            order: here == null || resolution.useRemoteOrder
                ? null
                : shape.orderOf(here.data),
          ),
        );
      } else if (here != null && !resolution.accepted.contains(id)) {
        chosen[id] = _Choice(
          cloudId,
          shape,
          fromRemote: false,
          original: here.data,
          data: shape.rewrite(
            here.data,
            order: there != null && resolution.useRemoteOrder
                ? shape.orderOf(there.data)
                : null,
          ),
        );
      }
    }
    for (final MapEntry(key: id, value: choice) in chosen.entries) {
      final container = choice.container;
      if (container == null || choice.shape.container!.isRequired) continue;
      if (choice.fromRemote
          ? !chosen.containsKey(container) || _leadsBackTo(id, chosen)
          : resolution.deleted.contains(container)) {
        choice.data = choice.shape.rewrite(choice.data, clearContainer: true);
      }
    }
    return chosen.values.map((choice) => choice.result);
  }

  /// Taking only one of two moved items can file them under each other.
  bool _leadsBackTo(String id, Map<String, _Choice> chosen) {
    final seen = <String>{};
    var current = chosen[id]?.container;
    while (current != null && seen.add(current)) {
      if (current == id) return true;
      current = chosen[current]?.container;
    }
    return false;
  }
}

class _Choice {
  _Choice(
    this.cloudId,
    this.shape, {
    required this.fromRemote,
    required this.original,
    required this.data,
    this.keepsLocalResource = false,
  });

  final String cloudId;
  final RecordShape shape;
  final bool fromRemote;
  final bool keepsLocalResource;
  final Map<String, Object?> original;
  Map<String, Object?> data;

  String? get container => shape.containerOf(data);

  ReviewedRecord get result {
    final changed = identical(original, data) ? null : data;
    return fromRemote
        ? ReviewedRecord.remote(
            cloudId,
            data: changed,
            keepsLocalResource: keepsLocalResource,
          )
        : ReviewedRecord.local(cloudId, data: changed);
  }
}
