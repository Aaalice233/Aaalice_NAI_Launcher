import 'package:collection/collection.dart';

import '../../../core/cloud_sync/change_review.dart';
import '../portable_sync_record.dart';

/// A live record as one snapshot has it.
class ReviewRecord {
  const ReviewRecord(
    this.cloudId,
    this.portable, {
    this.resourceDigest,
    this.damagedResource,
    this.hasLocalResource = false,
    this.unlisted = false,
  });

  final String cloudId;
  final PortableSyncRecord portable;

  /// Identity of the binary content, or null when the record has none.
  final String? resourceDigest;

  /// Tells a local file nobody can read apart from any other. It has no
  /// [resourceDigest], even if [portable] stands in for it with the file of the
  /// backup.
  final String? damagedResource;

  /// Set for a backup whose binary content is only encoded differently.
  /// [resourceDigest] is that of the local content then.
  final bool hasLocalResource;

  /// Set for local content that exists but is not part of the backup.
  final bool unlisted;

  Map<String, Object?> get data => portable.data;

  ReviewRecord asUnlisted() => ReviewRecord(
    cloudId,
    portable,
    resourceDigest: resourceDigest,
    damagedResource: damagedResource,
    unlisted: true,
  );
}

/// One compared part of an item.
class ReviewValue {
  const ReviewValue(
    this.field,
    this.comparable, {
    this.shown,
    this.settingKey,
    this.mayBeOmitted = false,
    this.refersToItem = false,
  });

  final CloudSyncDetailField field;
  final Object? comparable;
  final Object? shown;
  final String? settingKey;

  /// Set when a backup without this part says nothing about it.
  final bool mayBeOmitted;

  /// Set when [comparable] is the id of another item.
  final bool refersToItem;
}

/// Something the user recognizes, as one snapshot has it.
class ReviewItem {
  const ReviewItem({
    required this.id,
    required this.type,
    required this.values,
    this.title,
    this.container,
    this.needs = const {},
    this.unreadable = const {},
    this.order,
    this.orderGroup,
  });

  static const _equality = DeepCollectionEquality();

  final String id;
  final CloudSyncItemType type;
  final String? title;
  final Map<String, ReviewValue> values;

  /// The item this one is filed under.
  final String? container;

  /// Other items this one refers to.
  final Set<String> needs;

  /// Tells parts that are here, but that nobody can read, apart from what else
  /// could be in their place. They have no value and make no difference to a
  /// backup.
  final Map<String, String> unreadable;
  final num? order;

  /// Items are put in order only among those of the same group.
  final Object? orderGroup;

  /// Parts in which [other] differs. When [other] comes from a backup, parts it
  /// may have left out do not count.
  Set<String> differences(ReviewItem other, {bool fromBackup = false}) => {
    for (final key in {...values.keys, ...other.values.keys})
      if (!_equality.equals(
            values[key]?.comparable,
            other.values[key]?.comparable,
          ) &&
          !(fromBackup &&
              other.values[key]?.comparable == null &&
              values[key]!.mayBeOmitted))
        key,
  };

  static bool same(ReviewItem? left, ReviewItem? right) =>
      left == null || right == null
      ? identical(left, right)
      : left.differences(right).isEmpty;
}

/// The version of a record that local data ends up with. Records nobody
/// mentions are deleted.
class ReviewedRecord {
  const ReviewedRecord.local(this.cloudId, {this.data})
    : fromRemote = false,
      keepsLocalResource = false;
  const ReviewedRecord.remote(
    this.cloudId, {
    this.data,
    this.keepsLocalResource = false,
  }) : fromRemote = true;

  final String cloudId;
  final bool fromRemote;
  final bool keepsLocalResource;

  /// Replaces the data of the chosen side when set.
  final Map<String, Object?>? data;
}

/// What a section needs to know to carry out a selection.
class ReviewResolution {
  const ReviewResolution({
    required this.local,
    required this.remote,
    required this.base,
    required this.accepted,
    required this.deleted,
    required this.useRemoteOrder,
  });

  final Map<String, ReviewRecord> local;
  final Map<String, ReviewRecord> remote;
  final Map<String, ReviewRecord> base;
  final Set<String> accepted;

  /// The accepted items of all sections that the backup does not have.
  final Set<String> deleted;
  final bool useRemoteOrder;
}

/// Turns one group of records into items and a selection of items back into
/// records.
abstract class ReviewSection {
  const ReviewSection(this.category);

  final CloudSyncItemCategory category;

  /// A record goes to the first section of its adapter that owns it.
  bool owns(PortableSyncRecord record) => true;

  /// Whether a backup holding [remote] would still have [item] if it had not
  /// been deleted. Nothing else tells a deletion from content that was never
  /// backed up.
  bool tracks(ReviewItem item, Iterable<ReviewRecord> remote) =>
      remote.isNotEmpty;

  /// What [record] says once it has been written where [before] was. A field
  /// that the app knows but that is missing is null. They are stored at once,
  /// so a write that was cut short never leaves those of two versions.
  Map<String, Object?> fieldsOf(
    PortableSyncRecord record, {
    PortableSyncRecord? before,
  }) => record.data;

  /// Whether the file of [record] is not stored at once with the fields, so
  /// that they can be of two versions.
  bool storesFileApart(PortableSyncRecord record) => false;

  Iterable<ReviewItem> items(Iterable<ReviewRecord> records);

  Iterable<ReviewedRecord> resolve(ReviewResolution resolution);
}

/// Implemented by adapters that describe their records to the review.
abstract interface class CloudSyncReviewableAdapter {
  List<ReviewSection> get reviewSections;
}

/// Implemented by adapters that encode binary content on the way out, so that
/// the same content can come back as different bytes.
abstract interface class CloudSyncReencodingAdapter {
  /// Picks the records whose backup stems from what this device has.
  Future<Set<String>> findSameContent(Map<String, BinaryCopies> copies);
}

/// Binary content of one record as this device backs it up, and as a backup
/// has it.
typedef BinaryCopies = ({
  PortableSyncResource exported,
  PortableSyncResource backup,
});

/// Implemented by adapters that would overwrite local content they do not back
/// up themselves.
abstract interface class CloudSyncUnlistedContentAdapter {
  /// Whether this device backs [record] up.
  bool isListed(PortableSyncRecord record);

  /// Local counterparts of [ids] that [CloudSyncDataAdapter.exportRecords]
  /// leaves out.
  Future<List<PortableSyncRecord>> readUnlisted(Set<String> ids);
}
