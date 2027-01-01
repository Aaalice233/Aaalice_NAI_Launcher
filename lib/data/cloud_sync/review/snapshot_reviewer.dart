import 'dart:async';

import 'package:collection/collection.dart';

import '../../../core/cloud_sync/change_review.dart';
import '../../../core/cloud_sync/data_source.dart';
import '../cloud_sync_data_adapter.dart';
import '../cloud_sync_data_adapter_registry.dart';
import '../portable_record_codec.dart';
import '../portable_sync_record.dart';
import 'record_review_section.dart';
import 'review_section.dart';
import 'section_comparison.dart';
import 'silent_review_section.dart';

/// The live records of one snapshot, by adapter.
class ReviewSide {
  ReviewSide(
    CloudSyncSnapshotData snapshot,
    DecodedPortableSnapshot decoded, {
    Map<String, PortableSyncRecord> damaged = const {},
  }) {
    for (final MapEntry(key: cloudId, value: portable)
        in decoded.records.entries) {
      if (portable.deleted) continue;
      final chunks = decoded.metadataChunks[cloudId]!;
      (_records[portable.adapterId] ??= {})[cloudId] = ReviewRecord(
        cloudId,
        portable,
        damagedResource: damaged[cloudId]?.damagedResource,
        resourceDigest:
            portable.resource == null || damaged.containsKey(cloudId)
            ? null
            : [
                for (final id in chunks) snapshot.records[id]!.payload!.sha256,
              ].join(),
      );
    }
  }

  final Map<String, Map<String, ReviewRecord>> _records = {};

  Map<String, ReviewRecord> of(String adapterId) =>
      _records[adapterId] ?? const {};
}

class SnapshotResolution {
  const SnapshotResolution(this.records, this.keptIds);

  final List<ReviewedRecord> records;
  final Set<String> keptIds;
}

/// Compares snapshots item by item and carries out what the user selected.
class SnapshotReviewer {
  SnapshotReviewer(this._registry);

  final CloudSyncDataAdapterRegistry _registry;

  /// Whether content with the second digest stems from that with the first.
  /// Finding out takes another compression.
  final Map<(String, String), bool> _sameContent = {};

  Future<List<CloudSyncItemChange>> compare({
    required ReviewSide local,
    required ReviewSide remote,
    required ReviewSide? base,
    required bool remoteIsComplete,
  }) async {
    final comparisons = await _comparisons(local, remote, base);
    final titles = _Titles(comparisons);
    final differences = {
      for (final comparison in comparisons)
        comparison: comparison
            .differences(remoteIsComplete: remoteIsComplete)
            .toList(),
    };
    final added = {
      for (final difference in differences.values.expand((list) => list))
        if (difference.kind == CloudSyncItemChangeKind.added)
          difference.item.id,
    };
    return [
      for (final MapEntry(key: comparison, value: list)
          in differences.entries) ...[
        for (final difference in list)
          _describe(comparison.section.category, difference, titles, added),
        if (comparison.originOfOrder case final origin?)
          CloudSyncItemChange(
            id: comparison.orderId,
            category: comparison.section.category,
            type: CloudSyncItemType.order,
            kind: CloudSyncItemChangeKind.modified,
            origin: origin,
          ),
      ],
    ];
  }

  /// Applies the [accepted] items to [current], except for those that are no
  /// longer what they were in [reviewed].
  Future<SnapshotResolution> resolve({
    required ReviewSide reviewed,
    required ReviewSide current,
    required ReviewSide remote,
    required ReviewSide? base,
    required Set<String> accepted,
  }) async {
    final comparisons = await _comparisons(current, remote, base);
    final kept = identical(reviewed, current)
        ? const <String>{}
        : _editedSince(
            await _comparisons(reviewed, remote, base),
            comparisons,
          ).intersection(accepted);
    final chosen = accepted.difference(kept);
    final deleted = {
      for (final comparison in comparisons)
        for (final id in comparison.localItems.keys)
          if (chosen.contains(id) && !comparison.remoteItems.containsKey(id))
            id,
    };
    final records = <ReviewedRecord>[];
    for (final comparison in comparisons) {
      records.addAll(
        comparison.section
            .resolve(
              ReviewResolution(
                local: comparison.local,
                remote: comparison.remote,
                base: comparison.base,
                accepted: chosen,
                deleted: deleted,
                useRemoteOrder: comparison.usesRemoteOrder(chosen),
              ),
            )
            .where(
              (record) =>
                  record.fromRemote ||
                  !comparison.local[record.cloudId]!.unlisted,
            ),
      );
    }
    return SnapshotResolution(records, kept);
  }

  /// The records of [now] that are neither as they were [before] a write nor as
  /// writing [target] leaves them.
  /// With [filesMayBeLost] a missing file does not count, because a write that
  /// was cut short can have moved it away.
  Future<Set<String>> editedApartFrom(
    ReviewSide before,
    ReviewSide now, {
    ReviewSide? target,
    required Set<String> adapterIds,
    required bool filesMayBeLost,
  }) async {
    final edited = <String>{};
    for (final adapterId in adapterIds) {
      final adapter = _registry.adapter(adapterId)!;
      final sections = _allSectionsOf(adapter);
      final here = now.of(adapterId);
      final known = [
        for (final version in [before, ?target])
          await _recognizeContent(adapter, here, version.of(adapterId)),
      ];
      for (final id in {
        ...here.keys,
        for (final version in known) ...version.keys,
      }) {
        final record = here[id];
        final versions = [for (final version in known) ?version[id]];
        final isKnown = record == null
            ? versions.length < known.length ||
                  // Some adapters skip an item whose file is gone.
                  filesMayBeLost &&
                      versions.every((it) => it.resourceDigest != null)
            : _isLeftOf(
                versions,
                record,
                sections.ownerOf(record),
                adapter,
                before: known.first[id],
                filesMayBeLost: filesMayBeLost,
              );
        if (!isKnown) edited.add(id);
      }
    }
    return edited;
  }

  /// Whether writing one of [versions], where [before] was, can leave [record]
  /// behind. It may have been cut short.
  bool _isLeftOf(
    List<ReviewRecord> versions,
    ReviewRecord record,
    ReviewSection section,
    CloudSyncDataAdapter adapter, {
    required ReviewRecord? before,
    required bool filesMayBeLost,
  }) {
    bool saysTheSame(ReviewRecord version, [PortableSyncRecord? now]) =>
        _sameFields(
          section.fieldsOf(version.portable, before: before?.portable),
          section.fieldsOf(now ?? record.portable),
        );
    // A version can have the file of a backup in place of the damaged one. How
    // that one is shown does not count: writing a version leaves it alone, and
    // nobody can edit it without changing the rest of the record as well.
    if (record.damagedResource != null) {
      return versions.any(
        (version) => saysTheSame(
          version,
          (adapter as CloudSyncDamagedResourceAdapter).withResourceOf(
            record.portable,
            version.portable,
          ),
        ),
      );
    }
    final withFile = filesMayBeLost && record.resourceDigest == null
        ? versions
        : versions.where((it) => it.resourceDigest == record.resourceDigest);
    if (withFile.isEmpty) return false;
    return (section.storesFileApart(record.portable) ? versions : withFile).any(
      saysTheSame,
    );
  }

  /// Fields that only a [version] has do not count: the app drops those it does
  /// not know when it writes the record.
  static bool _sameFields(
    Map<String, Object?> version,
    Map<String, Object?> now,
  ) => now.entries.every(
    (field) =>
        const DeepCollectionEquality().equals(version[field.key], field.value),
  );

  /// The adapters among [ids] that hold more than bookkeeping.
  Set<String> withItems(Set<String> ids) => {
    for (final adapter in _registry.adapters)
      if (ids.contains(adapter.id))
        if (_sectionsOf(adapter) case final sections
            when sections.isEmpty ||
                sections.any((section) => section is! SilentReviewSection))
          adapter.id,
  };

  /// Two readings of local data, unlike a backup, also tell what is unreadable.
  static bool _isUntouched(ReviewItem? before, ReviewItem? now) =>
      ReviewItem.same(before, now) &&
      const MapEquality<String, String>().equals(
        before?.unreadable,
        now?.unreadable,
      );

  Set<String> _editedSince(
    List<SectionComparison> before,
    List<SectionComparison> now,
  ) => {
    for (var index = 0; index < now.length; index++) ...[
      for (final id in {
        ...before[index].localItems.keys,
        ...now[index].localItems.keys,
      })
        if (!_isUntouched(
          before[index].localItems[id],
          now[index].localItems[id],
        ))
          id,
      if (!before[index].hasSameOrderAs(now[index])) now[index].orderId,
    ],
  };

  List<ReviewSection> _sectionsOf(CloudSyncDataAdapter adapter) =>
      adapter is CloudSyncReviewableAdapter
      ? (adapter as CloudSyncReviewableAdapter).reviewSections
      : const [];

  /// The last one takes local records that the adapter forgot to describe.
  /// They would be deleted if they were left out.
  List<ReviewSection> _allSectionsOf(CloudSyncDataAdapter adapter) => [
    ..._sectionsOf(adapter),
    RecordReviewSection.undescribed(adapter.id),
  ];

  Future<List<SectionComparison>> _comparisons(
    ReviewSide local,
    ReviewSide remote,
    ReviewSide? base,
  ) async {
    final comparisons = <SectionComparison>[];
    for (final adapter in _registry.adapters) {
      final here = _markUnlisted(adapter, local.of(adapter.id));
      final there = await _recognizeContent(
        adapter,
        here,
        remote.of(adapter.id),
      );
      final before = await _recognizeContent(
        adapter,
        here,
        base?.of(adapter.id) ?? const {},
      );
      final sections = _allSectionsOf(adapter);
      // Records nobody describes that are only in the backup belong to content
      // that is not selected here.
      bool isUnselected(ReviewSection section, String id) =>
          sections.length > 1 &&
          identical(section, sections.last) &&
          !here.containsKey(id);
      Map<String, ReviewRecord> owned(
        ReviewSection section,
        Map<String, ReviewRecord> records,
      ) => {
        for (final MapEntry(key: id, value: record) in records.entries)
          if (identical(section, sections.ownerOf(record)) &&
              !isUnselected(section, id))
            id: record,
      };
      for (final section in sections) {
        comparisons.add(
          SectionComparison(
            adapter.id,
            section,
            local: owned(section, here),
            remote: owned(section, there),
            base: owned(section, before),
          ),
        );
      }
    }
    return comparisons;
  }

  Map<String, ReviewRecord> _markUnlisted(
    CloudSyncDataAdapter adapter,
    Map<String, ReviewRecord> local,
  ) {
    if (adapter is! CloudSyncUnlistedContentAdapter) return local;
    final listing = adapter as CloudSyncUnlistedContentAdapter;
    return local.map(
      (id, record) => MapEntry(
        id,
        listing.isListed(record.portable) ? record : record.asUnlisted(),
      ),
    );
  }

  /// Marks the records of [backup] whose binary content is the local one.
  Future<Map<String, ReviewRecord>> _recognizeContent(
    CloudSyncDataAdapter adapter,
    Map<String, ReviewRecord> local,
    Map<String, ReviewRecord> backup,
  ) async {
    if (adapter is! CloudSyncReencodingAdapter) return backup;
    (String, String)? digests(ReviewRecord record) {
      final here = local[record.cloudId]?.resourceDigest;
      final there = record.resourceDigest;
      return here == null || there == null || here == there
          ? null
          : (here, there);
    }

    final unknown = {
      for (final record in backup.values)
        if (digests(record) case final pair?
            when !_sameContent.containsKey(pair))
          record.portable.id: record,
    };
    if (unknown.isNotEmpty) {
      final reencoding = adapter as CloudSyncReencodingAdapter;
      final same = await reencoding.findSameContent({
        for (final MapEntry(key: id, value: record) in unknown.entries)
          id: (
            exported: local[record.cloudId]!.portable.resource!,
            backup: record.portable.resource!,
          ),
      });
      for (final MapEntry(key: id, value: record) in unknown.entries) {
        _sameContent[digests(record)!] = same.contains(id);
      }
    }
    return backup.map(
      (id, record) => MapEntry(
        id,
        _sameContent[digests(record)] ?? false
            ? ReviewRecord(
                id,
                record.portable,
                resourceDigest: local[id]!.resourceDigest,
                hasLocalResource: true,
              )
            : record,
      ),
    );
  }

  CloudSyncItemChange _describe(
    CloudSyncItemCategory category,
    ItemDifference difference,
    _Titles titles,
    Set<String> added,
  ) {
    final item = difference.item;
    final remote = difference.remote;
    return CloudSyncItemChange(
      id: item.id,
      category: category,
      type: item.type,
      kind: difference.kind,
      origin: difference.origin,
      title: (difference.local ?? item).title,
      details: _details(difference, titles),
      requires: remote == null
          ? const {}
          : {?remote.container, ...remote.needs}.intersection(added),
    );
  }

  List<CloudSyncItemDetail> _details(
    ItemDifference difference,
    _Titles titles,
  ) {
    final ItemDifference(:local, :remote) = difference;
    final keys = local != null && remote != null
        ? local.differences(remote, fromBackup: true)
        : {
            for (final entry in difference.item.values.entries)
              if (entry.value.comparable != null &&
                  entry.value.field != CloudSyncDetailField.name)
                entry.key,
          };
    final details = <CloudSyncItemDetail>[];
    final unreadable = <CloudSyncDetailField>{};
    for (final key in keys) {
      final here = local?.values[key];
      final there = remote?.values[key];
      final detail = CloudSyncItemDetail(
        (here ?? there)!.field,
        settingKey: (here ?? there)!.settingKey,
        local: titles.show(here, titles.local),
        remote: titles.show(there, titles.remote),
      );
      final hasText =
          detail.settingKey != null ||
          [
            detail.local,
            detail.remote,
          ].nonNulls.any((value) => value is! CloudSyncUnreadableValue);
      // Several unreadable parts under one label would all look the same.
      if (hasText || unreadable.add(detail.field)) details.add(detail);
    }
    return details..sort((a, b) => a.field.index.compareTo(b.field.index));
  }
}

extension on List<ReviewSection> {
  ReviewSection ownerOf(ReviewRecord record) =>
      firstWhere((section) => section.owns(record.portable));
}

/// Names of all items, so that one item can mention another.
class _Titles {
  _Titles(List<SectionComparison> comparisons)
    : local = {
        for (final comparison in comparisons)
          for (final item in comparison.localItems.values) item.id: ?item.title,
      },
      remote = {
        for (final comparison in comparisons)
          for (final item in comparison.remoteItems.values)
            item.id: ?item.title,
      };

  final Map<String, String> local;
  final Map<String, String> remote;

  Object? show(ReviewValue? value, Map<String, String> titles) {
    if (value == null) return null;
    if (!value.refersToItem) return value.shown;
    return titles[value.comparable] ??
        local[value.comparable] ??
        remote[value.comparable] ??
        const CloudSyncUnreadableValue();
  }
}
