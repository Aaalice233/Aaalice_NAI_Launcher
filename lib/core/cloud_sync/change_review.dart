import 'data_source.dart';

/// Groups items the way the user thinks about them, in display order.
enum CloudSyncItemCategory {
  fixedTags,
  tagLibrary,
  tagFavorites,
  tagTemplates,
  randomPresets,
  assistants,
  onlineGallery,
  onlineFavorites,
  galleryAlbums,
  vibes,
  preciseReferences,
  settings,
}

/// What an item is. Items without a name of their own are labelled by it.
enum CloudSyncItemType {
  fixedTag,
  fixedTagLink,
  tagEntry,
  tagCategory,
  tagFavorite,
  tagTemplate,
  randomPreset,
  selectedRandomPreset,
  assistantRules,
  agentPrompt,
  skill,
  blacklist,
  outputFilter,
  promptTagCategories,
  quickTagCloudAccess,
  quickTagCloudFilters,
  onlineFavorite,
  galleryAlbum,
  vibe,
  vibeCategory,
  preciseReference,
  order,
  shortcuts,
  theme,
  font,
  fontScale,
  language,
  watermark,
  historyClick,
  transparencyBackground,
  compositionGuide,
  generationDefaults,
  qualityPreset,
  negativePreset,
  randomPrompt,
  streamPreview,
  autoSave,
  saveNaming,
  alphaMode,
  sharing,
  discordShare,
  autocomplete,
  relatedTags,
  promptEditing,
  regexRules,
  queue,
  tagLibraryView,
  notificationSound,
  prereleaseUpdates,
  tagData,
  enhance,
  dlss,
  protection,
  other,
}

enum CloudSyncItemChangeKind { modified, deleted, added }

/// Where a difference comes from, judged by the last sync of this device.
enum CloudSyncChangeOrigin {
  cloud,
  local,
  both,

  /// Never synced here, so nothing tells an edit from an old copy.
  unknown,
}

enum CloudSyncDetailField {
  name,
  content,
  description,
  notes,
  tags,
  category,
  favorite,
  preview,
  weight,
  position,
  enabled,
  polarity,
  referenceType,
  sameOutfit,
  strength,
  fidelity,
  images,
  cover,
  file,
  rules,
  setting,
  other,
}

/// Stands for content that differs but has no readable form.
class CloudSyncUnreadableValue {
  const CloudSyncUnreadableValue();
}

/// One difference inside an item. A side without the item has no value.
class CloudSyncItemDetail {
  const CloudSyncItemDetail(
    this.field, {
    this.settingKey,
    this.local,
    this.remote,
  });

  final CloudSyncDetailField field;
  final String? settingKey;
  final Object? local;
  final Object? remote;
}

/// One thing the user would see change.
class CloudSyncItemChange {
  const CloudSyncItemChange({
    required this.id,
    required this.category,
    required this.type,
    required this.kind,
    required this.origin,
    this.title,
    this.details = const [],
    this.requires = const {},
  });

  final String id;
  final CloudSyncItemCategory category;
  final CloudSyncItemType type;
  final CloudSyncItemChangeKind kind;
  final CloudSyncChangeOrigin origin;
  final String? title;
  final List<CloudSyncItemDetail> details;

  /// Changes this one cannot do without, such as the category it moves to.
  final Set<String> requires;

  bool get selectedByDefault => switch (kind) {
    CloudSyncItemChangeKind.modified => origin == CloudSyncChangeOrigin.cloud,
    CloudSyncItemChangeKind.deleted => false,
    CloudSyncItemChangeKind.added =>
      origin == CloudSyncChangeOrigin.cloud ||
          origin == CloudSyncChangeOrigin.unknown,
  };

  /// Only additions that undo nothing done on this device go ahead unasked.
  bool get needsConfirmation =>
      kind != CloudSyncItemChangeKind.added || !selectedByDefault;
}

/// Everything replacing [local] with [target] would change.
class CloudSyncChangeReview {
  const CloudSyncChangeReview({
    required this.local,
    required this.target,
    required this.base,
    required this.changes,
    this.isBaseLost = false,
  });

  final CloudSyncSnapshotData local;
  final CloudSyncSnapshotData target;
  final CloudSyncSnapshotData? base;
  final List<CloudSyncItemChange> changes;

  /// Whether there was a [base] until it was damaged. What was deleted here
  /// then looks like an addition.
  final bool isBaseLost;

  bool get needsConfirmation =>
      isBaseLost && changes.isNotEmpty ||
      changes.any((change) => change.needsConfirmation);

  Set<String> get everyId => {for (final change in changes) change.id};
}

/// A data source whose pulls and restores are confirmed item by item.
abstract interface class CloudSyncReviewableDataSource
    implements CloudSyncDataSource {
  /// A [target] that leaves out a whole kind of content normally says nothing
  /// about it. With [targetIsComplete] it does, because it was made from local
  /// data.
  Future<CloudSyncChangeReview> reviewChanges({
    required CloudSyncSnapshotData local,
    required CloudSyncSnapshotData target,
    required CloudSyncSnapshotData? base,
    bool targetIsComplete = false,
  });

  /// Makes only the [accepted] changes. [reread] looks at local data again,
  /// because it may have been edited while the review was on screen.
  Future<CloudSyncChangeSelection> selectChanges(
    CloudSyncChangeReview review, {
    required Set<String> accepted,
    required bool reread,
  });
}

class CloudSyncChangeSelection {
  const CloudSyncChangeSelection({
    required this.local,
    required this.result,
    this.keptIds = const {},
  });

  /// Local data as it is now, which may be newer than what was reviewed.
  final CloudSyncSnapshotData local;

  /// [local] with the accepted changes made to it.
  final CloudSyncSnapshotData result;

  /// Accepted items that were edited after the review and therefore stay.
  final Set<String> keptIds;
}

/// Keeps a selection free of items whose requirements are missing.
class CloudSyncSelectionRules {
  CloudSyncSelectionRules(Iterable<CloudSyncItemChange> changes)
    : _changes = {for (final change in changes) change.id: change} {
    for (final change in _changes.values) {
      for (final required in change.requires) {
        (_dependents[required] ??= {}).add(change.id);
      }
    }
  }

  final Map<String, CloudSyncItemChange> _changes;
  final Map<String, Set<String>> _dependents = {};

  Set<String> get defaults => select(const {}, [
    for (final change in _changes.values)
      if (change.selectedByDefault) change.id,
  ]);

  Set<String> select(Set<String> selection, Iterable<String> ids) =>
      _spread(selection, ids, (id) => _changes[id]?.requires);

  Set<String> deselect(Set<String> selection, Iterable<String> ids) =>
      selection.difference(_spread(const {}, ids, (id) => _dependents[id]));

  Set<String> _spread(
    Set<String> start,
    Iterable<String> ids,
    Iterable<String>? Function(String id) next,
  ) {
    final reached = {...start};
    final waiting = ids.where(_changes.containsKey).toList();
    while (waiting.isNotEmpty) {
      final id = waiting.removeLast();
      if (reached.add(id)) {
        waiting.addAll((next(id) ?? const []).where(_changes.containsKey));
      }
    }
    return reached;
  }
}
