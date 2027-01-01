import '../../../core/cloud_sync/change_review.dart';
import 'review_section.dart';

/// How one field of a model is compared and shown.
class RecordField {
  const RecordField(
    this.field, {
    this.compare,
    this.show,
    this.mayBeOmitted = false,
  });

  final CloudSyncDetailField field;

  /// Set when some devices cannot back this field up. It stays as it is here
  /// if the backup lacks it.
  final bool mayBeOmitted;
  final Object? Function(Object? value)? compare;
  final Object? Function(Object? value)? show;
}

/// Files a model under the item named by [key].
class RecordContainer {
  const RecordContainer(
    this.key,
    this.itemId, {
    this.field = CloudSyncDetailField.category,
    this.isRequired = false,
  });

  final String key;
  final String Function(String value) itemId;
  final CloudSyncDetailField field;

  /// Set for models that cannot do without one.
  final bool isRequired;
}

class RecordResource {
  const RecordResource(
    this.field, {
    this.mayBeOmitted = false,
    this.compared = true,
    this.storedApart = false,
    this.describedBy = const {},
  });

  final CloudSyncDetailField field;
  final bool mayBeOmitted;
  final bool compared;

  /// Set when the file is not stored at once with the fields.
  final bool storedApart;

  /// Keys of the data that say how the file is encoded.
  final Set<String> describedBy;
}

/// How one kind of model reads as an item. Fields and files nobody listed still
/// count as differences, so that newer formats are never overwritten unnoticed.
class RecordShape {
  const RecordShape(
    this.type, {
    required this.title,
    this.body,
    this.unify,
    this.writtenOver,
    this.fields = const {},
    this.container,
    this.orderKey,
    this.orderGroupKey,
    this.usageKeys = const {},
    this.ignoredKeys = const {},
    this.resource,
    this.needs,
    this.isBlank,
  });

  final CloudSyncItemType type;
  final String? Function(Map<String, Object?> model) title;

  /// Key below which the data keeps the model, unless it is the model itself.
  final String? body;

  /// Turns fields that only mean something together into what they stand for
  /// before comparing.
  final Map<String, Object?> Function(Map<String, Object?> model)? unify;

  /// What is there after writing a model where [before] was, if some of that
  /// stays.
  final Map<String, Object?> Function(
    Map<String, Object?> model,
    Map<String, Object?> before,
  )?
  writtenOver;
  final Map<String, RecordField> fields;
  final RecordContainer? container;
  final String? orderKey;

  /// Field that splits the models into separately ordered lists. Without it
  /// every container has a list of its own.
  final String? orderGroupKey;

  /// Counters that differ on every device. They stay as they are here.
  final Set<String> usageKeys;
  final Set<String> ignoredKeys;
  final RecordResource? resource;
  final Set<String> Function(Map<String, Object?> model)? needs;

  /// Tells content that is always present but has nothing in it yet.
  final bool Function(Map<String, Object?> model)? isBlank;

  static const _resourceKey = 'resource';

  Map<String, Object?> model(Map<String, Object?> data) =>
      body == null ? data : asModel(data[body]);

  Map<String, Object?> _unified(Map<String, Object?> model) =>
      unify?.call(model) ?? model;

  /// Null when the model has nothing in it.
  ReviewItem? read(
    String id,
    Map<String, Object?> data, {
    String? resourceDigest,
    String? damagedResource,
  }) {
    final model = _unified(this.model(data));
    if (isBlank?.call(model) ?? false) return null;
    final values = <String, ReviewValue>{};
    void add(String key, Object? value) {
      if (value == null) return;
      final field = fields[key];
      values[key] = ReviewValue(
        field?.field ?? CloudSyncDetailField.other,
        comparable(key, value),
        shown: field == null
            ? const CloudSyncUnreadableValue()
            : field.show?.call(value) ?? value,
        mayBeOmitted: field?.mayBeOmitted ?? false,
      );
    }

    final skipped = {
      ...ignoredKeys,
      ...usageKeys,
      ?orderKey,
      ?container?.key,
      ?body,
    };
    for (final entry in {if (body != null) ...data, ...model}.entries) {
      if (!skipped.contains(entry.key)) add(entry.key, entry.value);
    }
    final parent = containerOf(data);
    if (parent != null) {
      values[container!.key] = ReviewValue(
        container!.field,
        parent,
        refersToItem: true,
      );
    }
    final resource =
        this.resource ?? const RecordResource(CloudSyncDetailField.other);
    if (resource.compared && resourceDigest != null) {
      values[_resourceKey] = ReviewValue(
        resource.field,
        resourceDigest,
        shown: const CloudSyncUnreadableValue(),
        mayBeOmitted: resource.mayBeOmitted,
      );
    }
    return ReviewItem(
      id: id,
      type: type,
      title: title(model),
      values: values,
      container: parent,
      needs: needs?.call(model) ?? const {},
      unreadable: {_resourceKey: ?damagedResource},
      order: orderOf(data),
      orderGroup: orderGroupKey == null ? parent : model[orderGroupKey],
    );
  }

  /// What [value] comes down to when this field is compared.
  Object? comparable(String key, Object? value) => value == null
      ? null
      : _withoutBlank(fields[key]?.compare?.call(value) ?? value);

  /// What [data] says once it has been written where [before] was. Leaves out
  /// how the file is encoded, which changes together with it.
  Map<String, Object?> fieldsOf(
    Map<String, Object?> data, {
    Map<String, Object?>? before,
  }) {
    final given = this.model(data);
    final model = _unified(
      before == null
          ? given
          : writtenOver?.call(given, this.model(before)) ?? given,
    );
    final encoding = resource?.describedBy ?? const <String>{};
    return {
      for (final key in {..._listedKeys, ...model.keys}.difference(encoding))
        body == null ? key : '$body.$key': comparable(key, model[key]),
      if (body != null)
        for (final MapEntry(:key, :value) in data.entries)
          if (key != body && !encoding.contains(key))
            key: comparable(key, value),
    };
  }

  Set<String> get _listedKeys => {
    ...fields.keys,
    ...usageKeys,
    ...ignoredKeys,
    ?container?.key,
    ?orderKey,
  };

  /// [data] with the given place in the list, and with everything of [local]
  /// that the review does not mention. Returns [data] itself when that changes
  /// nothing.
  Map<String, Object?> rewrite(
    Map<String, Object?> data, {
    Map<String, Object?>? local,
    num? order,
    bool clearContainer = false,
  }) {
    final original = model(data);
    final mine = local == null ? null : model(local);
    final changes = <String, Object?>{
      if (mine != null) ...{
        for (final key in usageKeys) key: mine[key],
        for (final MapEntry(:key, value: field) in fields.entries)
          if (field.mayBeOmitted && _withoutBlank(original[key]) == null)
            key: mine[key],
      },
      if (order != null && orderKey != null) orderKey!: order,
      if (clearContainer) container!.key: null,
    }..removeWhere((key, value) => original[key] == value);
    if (changes.isEmpty) return data;
    final rewritten = {...original, ...changes};
    return body == null ? rewritten : {...data, body!: rewritten};
  }

  /// [data] for the file that belongs to [owner].
  Map<String, Object?> describeResourceOf(
    Map<String, Object?> owner,
    Map<String, Object?> data,
  ) {
    final keys = resource?.describedBy ?? const <String>{};
    if (keys.every((key) => owner[key] == data[key])) return data;
    return {
      for (final MapEntry(:key, :value) in data.entries)
        if (!keys.contains(key)) key: value,
      for (final key in keys)
        if (owner.containsKey(key)) key: owner[key],
    };
  }

  String? containerOf(Map<String, Object?> data) {
    final value = container == null ? null : model(data)[container!.key];
    return value is String && value.isNotEmpty
        ? container!.itemId(value)
        : null;
  }

  num? orderOf(Map<String, Object?> data) {
    final value = orderKey == null ? null : model(data)[orderKey];
    return value is num ? value : null;
  }

  /// A field that is empty reads the same as one an older format lacks.
  static Object? _withoutBlank(Object? value) => switch (value) {
    false || 0 || '' => null,
    Iterable(isEmpty: true) || Map(isEmpty: true) => null,
    _ => value,
  };
}

Map<String, Object?> asModel(Object? value) => value is Map
    ? {for (final entry in value.entries) '${entry.key}': entry.value}
    : const {};

/// Shown for fields that mean nothing to the user.
Object unreadable(Object? _) => const CloudSyncUnreadableValue();

String joinWords(Object? value) =>
    value is Iterable ? value.join(', ') : '${value ?? ''}';

/// The first words of [text], for items the user did not name.
String? shortTitle(Object? name, [Object? text]) {
  for (final candidate in [name, text]) {
    if (candidate is! String) continue;
    final line = candidate.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (line.isEmpty) continue;
    return line.length <= 80 ? line : '${line.substring(0, 80)}…';
  }
  return null;
}
