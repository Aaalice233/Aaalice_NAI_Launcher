import '../../../core/cloud_sync/change_review.dart';
import '../portable_sync_record.dart';
import 'review_section.dart';

/// Settings that make up one choice and are therefore taken together.
class SettingUnit {
  const SettingUnit(this.type, this.keys);

  final CloudSyncItemType type;
  final Set<String> keys;
}

/// Settings are only ever set. A backup without a setting means that it was
/// never touched there, so the local one stays.
class SettingReviewSection extends ReviewSection {
  const SettingReviewSection(
    super.category, {
    required this.keys,
    required this.units,
  });

  final Set<String> keys;
  final List<SettingUnit> units;

  static String _itemId(SettingUnit unit) => 'setting/${unit.type.name}';

  static String _keyItemId(String key) => 'setting/key:$key';

  @override
  bool owns(PortableSyncRecord record) => keys.contains(record.id);

  @override
  bool tracks(ReviewItem item, Iterable<ReviewRecord> remote) => false;

  @override
  Iterable<ReviewItem> items(Iterable<ReviewRecord> records) sync* {
    final waiting = {for (final record in records) record.portable.id: record};
    for (final unit in units) {
      final values = {
        for (final key in unit.keys)
          if (waiting.remove(key) case final record?) key: _value(record),
      };
      if (values.isEmpty) continue;
      yield ReviewItem(id: _itemId(unit), type: unit.type, values: values);
    }
    for (final MapEntry(:key, value: record) in waiting.entries) {
      yield ReviewItem(
        id: _keyItemId(key),
        type: CloudSyncItemType.other,
        title: key,
        values: {key: _value(record)},
      );
    }
  }

  @override
  Iterable<ReviewedRecord> resolve(ReviewResolution resolution) sync* {
    final itemIds = {
      for (final unit in units)
        for (final key in unit.keys) key: _itemId(unit),
    };
    for (final cloudId in {
      ...resolution.local.keys,
      ...resolution.remote.keys,
    }) {
      final here = resolution.local[cloudId];
      final there = resolution.remote[cloudId];
      final key = (here ?? there)!.portable.id;
      final accepted = resolution.accepted.contains(
        itemIds[key] ?? _keyItemId(key),
      );
      if (accepted && there != null) {
        yield ReviewedRecord.remote(cloudId);
      } else if (here != null) {
        yield ReviewedRecord.local(cloudId);
      }
    }
  }

  static ReviewValue _value(ReviewRecord record) {
    final value = record.data['value'];
    return ReviewValue(
      CloudSyncDetailField.setting,
      value,
      shown: _isReadable(value) ? value : const CloudSyncUnreadableValue(),
      settingKey: record.portable.id,
      mayBeOmitted: true,
    );
  }

  static bool _isReadable(Object? value) => switch (value) {
    bool() || num() => true,
    String() => !value.startsWith('{') && !value.startsWith('['),
    _ => false,
  };
}
