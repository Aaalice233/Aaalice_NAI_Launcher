import 'package:collection/collection.dart';

import '../../../core/cloud_sync/change_review.dart';
import '../portable_sync_record.dart';
import 'record_review_section.dart';
import 'record_shape.dart';
import 'review_section.dart';

/// Skills together with the record that lists them. A Skill missing in the
/// backup may just not be selected there, so none is offered for deletion.
class SkillReviewSection extends RecordReviewSection {
  const SkillReviewSection(String adapterId)
    : super(
        CloudSyncItemCategory.assistants,
        adapterId,
        _shapeOf,
        tracksDeletions: false,
      );

  static RecordShape _shapeOf(PortableSyncRecord _) => const RecordShape(
    CloudSyncItemType.skill,
    title: _title,
    ignoredKeys: {'version', 'skillId', 'name', 'source'},
    resource: RecordResource(CloudSyncDetailField.file),
  );

  static String? _title(Map<String, Object?> skill) =>
      shortTitle(skill['name']);

  static bool _isSkill(ReviewRecord record) => record.portable.kind == 'skill';

  @override
  Iterable<ReviewItem> items(Iterable<ReviewRecord> records) =>
      super.items(records.where(_isSkill));

  @override
  Iterable<ReviewedRecord> resolve(ReviewResolution resolution) {
    final skills = super
        .resolve(
          ReviewResolution(
            local: _skills(resolution.local),
            remote: _skills(resolution.remote),
            base: resolution.base,
            accepted: resolution.accepted,
            deleted: resolution.deleted,
            useRemoteOrder: false,
          ),
        )
        .toList();
    return [
      ...skills,
      ?_list(resolution, {
        for (final skill in skills)
          if (skill.fromRemote || !resolution.local[skill.cloudId]!.unlisted)
            (resolution.remote[skill.cloudId] ??
                    resolution.local[skill.cloudId])!
                .portable
                .id,
      }),
    ];
  }

  Map<String, ReviewRecord> _skills(Map<String, ReviewRecord> records) => {
    for (final MapEntry(key: id, value: record) in records.entries)
      if (_isSkill(record)) id: record,
  };

  ReviewedRecord? _list(ReviewResolution resolution, Set<String> skillIds) {
    final local = _listOf(resolution.local);
    final remote = _listOf(resolution.remote);
    if (local != null && _lists(local, skillIds)) {
      return ReviewedRecord.local(local.cloudId);
    }
    if (remote != null && _lists(remote, skillIds)) {
      return ReviewedRecord.remote(remote.cloudId);
    }
    if (local ?? remote case final record?) {
      final data = {...record.data, 'skillIds': skillIds.sorted()};
      return local == null
          ? ReviewedRecord.remote(record.cloudId, data: data)
          : ReviewedRecord.local(record.cloudId, data: data);
    }
    return null;
  }

  ReviewRecord? _listOf(Map<String, ReviewRecord> records) =>
      records.values.whereNot(_isSkill).firstOrNull;

  bool _lists(ReviewRecord record, Set<String> skillIds) {
    final listed = record.data['skillIds'];
    return listed is Iterable &&
        listed.length == skillIds.length &&
        listed.every(skillIds.contains);
  }
}
