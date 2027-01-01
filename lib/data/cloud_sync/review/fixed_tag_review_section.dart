import 'dart:convert';

import 'package:collection/collection.dart';

import '../../../core/cloud_sync/change_review.dart';
import '../../../core/cloud_sync/models.dart';
import '../../../core/constants/storage_keys.dart';
import '../../models/fixed_tag/fixed_tag_prompt_type.dart';
import '../portable_sync_record.dart';
import 'record_shape.dart';
import 'review_section.dart';

/// The backup keeps all fixed tags in one record and their links in another.
/// Both are taken apart here, so that single tags can be chosen.
class FixedTagReviewSection extends ReviewSection {
  const FixedTagReviewSection({required this.libraryCategoryItemId})
    : super(CloudSyncItemCategory.fixedTags);

  /// Fixed tags are filed under the categories of the tag library.
  final String Function(String categoryId) libraryCategoryItemId;

  static const _equality = DeepCollectionEquality();

  RecordShape get _shape => RecordShape(
    CloudSyncItemType.fixedTag,
    title: (tag) => shortTitle(tag['name'], tag['content']),
    // Tags from before there were negative ones do not say that they are
    // positive until the app saves them again.
    unify: (tag) => {
      ...tag,
      'promptType': tag['promptType'] ?? FixedTagPromptType.positive.name,
    },
    fields: const {
      'name': RecordField(CloudSyncDetailField.name),
      'content': RecordField(CloudSyncDetailField.content),
      'weight': RecordField(CloudSyncDetailField.weight),
      'position': RecordField(CloudSyncDetailField.position),
      'enabled': RecordField(CloudSyncDetailField.enabled),
      'promptType': RecordField(CloudSyncDetailField.polarity),
    },
    container: RecordContainer('categoryId', libraryCategoryItemId),
    orderKey: 'sortOrder',
    orderGroupKey: 'promptType',
    ignoredKeys: const {'id', 'createdAt', 'updatedAt'},
  );

  static String _tagItemId(String id) => 'fixed-tag/$id';

  @override
  bool owns(PortableSyncRecord record) =>
      record.id == StorageKeys.fixedTagsData ||
      record.id == StorageKeys.fixedTagLinksData;

  @override
  bool tracks(ReviewItem item, Iterable<ReviewRecord> remote) {
    final key = item.type == CloudSyncItemType.fixedTagLink
        ? StorageKeys.fixedTagLinksData
        : StorageKeys.fixedTagsData;
    return remote.any((record) => record.portable.id == key);
  }

  /// The app stores the whole list again when one of the tags changes, in
  /// another order and with everything that older versions left out.
  @override
  Map<String, Object?> fieldsOf(
    PortableSyncRecord record, {
    PortableSyncRecord? before,
  }) {
    if (record.id != StorageKeys.fixedTagsData) return record.data;
    final Map<String, Map<String, Object?>> tags;
    try {
      tags = _StoredFixedTags([ReviewRecord(record.id, record)]).tags;
    } on CloudFormatException {
      return record.data;
    }
    final shape = _shape;
    return {
      ...record.data,
      'value': tags.keys.toSet(),
      for (final MapEntry(key: id, value: tag) in tags.entries)
        for (final MapEntry(:key, :value) in shape.fieldsOf(tag).entries)
          // The app also files tags like the library entry they come from,
          // which unlike an edit does not change when they were updated.
          if (key != shape.container!.key || tag['sourceEntryId'] == null)
            '$key/$id': value,
    };
  }

  @override
  Iterable<ReviewItem> items(Iterable<ReviewRecord> records) sync* {
    final stored = _StoredFixedTags(records);
    for (final MapEntry(key: id, value: tag) in stored.tags.entries) {
      yield _shape.read(_tagItemId(id), tag)!;
    }
    for (final link in stored.links.keys) {
      final ends = [link.positive, link.negative];
      yield ReviewItem(
        id: link.itemId,
        type: CloudSyncItemType.fixedTagLink,
        title: ends
            .map((id) => _shape.title(stored.tags[id] ?? const {}) ?? '?')
            .join(' ↔ '),
        values: const {},
        needs: {for (final id in ends) _tagItemId(id)},
      );
    }
  }

  @override
  Iterable<ReviewedRecord> resolve(ReviewResolution resolution) sync* {
    final here = _StoredFixedTags(resolution.local.values);
    final there = _StoredFixedTags(resolution.remote.values);
    final tags = <String, Map<String, Object?>>{};
    for (final id in {...here.tags.keys, ...there.tags.keys}) {
      final local = here.tags[id];
      final remote = there.tags[id];
      final accepted = resolution.accepted.contains(_tagItemId(id));
      if (accepted && remote != null) {
        tags[id] = _shape.rewrite(
          remote,
          order: local == null || resolution.useRemoteOrder
              ? null
              : _shape.orderOf(local),
        );
      } else if (!accepted && local != null) {
        final category = _shape.containerOf(local);
        tags[id] = _shape.rewrite(
          local,
          order: remote != null && resolution.useRemoteOrder
              ? _shape.orderOf(remote)
              : null,
          // A tag that is the same in the backup would read as edited here.
          clearContainer:
              resolution.deleted.contains(category) &&
              (remote == null || _shape.containerOf(remote) != category),
        );
      }
    }
    final links = <_Link, Map<String, Object?>>{};
    for (final link in {...here.links.keys, ...there.links.keys}) {
      final accepted = resolution.accepted.contains(link.itemId);
      final chosen = accepted ? there.links[link] : here.links[link];
      if (chosen != null &&
          tags.containsKey(link.positive) &&
          tags.containsKey(link.negative)) {
        links[link] = chosen;
      }
    }
    yield* _write(here.tagRecord, here.tags, there.tagRecord, there.tags, tags);
    yield* _write(
      here.linkRecord,
      here.links,
      there.linkRecord,
      there.links,
      links,
    );
  }

  /// Prefers an existing record over an equal new one, so that taking
  /// everything leaves nothing to push.
  Iterable<ReviewedRecord> _write(
    ReviewRecord? local,
    Map<Object, Object?> localValues,
    ReviewRecord? remote,
    Map<Object, Object?> remoteValues,
    Map<Object, Map<String, Object?>> values,
  ) sync* {
    if (local != null && _equality.equals(values, localValues)) {
      yield ReviewedRecord.local(local.cloudId);
    } else if (remote != null && _equality.equals(values, remoteValues)) {
      yield ReviewedRecord.remote(remote.cloudId);
    } else if (local ?? remote case final record?) {
      final data = {
        ...record.data,
        'value': jsonEncode(values.values.toList()),
      };
      yield local == null
          ? ReviewedRecord.remote(record.cloudId, data: data)
          : ReviewedRecord.local(record.cloudId, data: data);
    }
  }
}

class _StoredFixedTags {
  _StoredFixedTags(Iterable<ReviewRecord> records)
    : tagRecord = _find(records, StorageKeys.fixedTagsData),
      linkRecord = _find(records, StorageKeys.fixedTagLinksData);

  final ReviewRecord? tagRecord;
  final ReviewRecord? linkRecord;

  late final Map<String, Map<String, Object?>> tags = {
    for (final tag in _models(tagRecord))
      if (tag['id'] case final String id) id: tag,
  };

  /// Two devices linking the same tags give the link different ids.
  late final Map<_Link, Map<String, Object?>> links = {
    for (final link in _models(linkRecord))
      if ((link['positiveEntryId'], link['negativeEntryId']) case (
        final String positive,
        final String negative,
      ))
        _Link(positive, negative): link,
  };

  static ReviewRecord? _find(Iterable<ReviewRecord> records, String key) =>
      records.where((record) => record.portable.id == key).firstOrNull;

  static List<Map<String, Object?>> _models(ReviewRecord? record) {
    final value = record?.data['value'];
    if (value == null || value == '') return const [];
    final decoded = value is String ? _decode(value) : value;
    if (decoded is! List) {
      throw const CloudFormatException('fixed tags are not a list');
    }
    return decoded.map(asModel).toList();
  }

  static Object? _decode(String value) {
    try {
      return jsonDecode(value);
    } on FormatException {
      throw const CloudFormatException('fixed tags are not valid JSON');
    }
  }
}

class _Link {
  const _Link(this.positive, this.negative);

  final String positive;
  final String negative;

  String get itemId => 'fixed-tag-link/$positive/$negative';

  @override
  bool operator ==(Object other) =>
      other is _Link &&
      other.positive == positive &&
      other.negative == negative;

  @override
  int get hashCode => Object.hash(positive, negative);
}
