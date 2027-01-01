import '../../../../core/cloud_sync/change_review.dart';
import '../../../../core/enums/precise_ref_type.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../providers/cloud_sync/cloud_sync_ui_provider.dart';
import 'cloud_sync_setting_label.dart';

/// Puts a review into the words of the interface.
class CloudSyncReviewLabels {
  const CloudSyncReviewLabels(this._l10n, this._purpose);

  final AppLocalizations _l10n;
  final CloudSyncPreviewPurpose _purpose;

  bool get _restores => _purpose == CloudSyncPreviewPurpose.restore;

  /// Explains what a tick means and what is ticked to begin with.
  String hint({required bool isBaseLost}) {
    if (isBaseLost) return _l10n.cloudSync_reviewBaseLostHint;
    return _restores
        ? _l10n.cloudSync_reviewRestoreHint
        : _l10n.cloudSync_reviewPullHint;
  }

  String get localSide => _l10n.cloudSync_reviewLocal;

  String get remoteSide =>
      _restores ? _l10n.cloudSync_reviewBackup : _l10n.cloudSync_remote;

  String category(CloudSyncItemCategory category) => switch (category) {
    CloudSyncItemCategory.fixedTags => _l10n.fixedTags_label,
    CloudSyncItemCategory.tagLibrary => _l10n.cloudSync_categoryTagLibrary,
    CloudSyncItemCategory.tagFavorites => _l10n.cloudSync_categoryTagFavorites,
    CloudSyncItemCategory.tagTemplates => _l10n.cloudSync_categoryTagTemplates,
    CloudSyncItemCategory.randomPresets => _l10n.randomManager_workspaceTitle,
    CloudSyncItemCategory.assistants => _l10n.cloudSync_categoryAssistants,
    CloudSyncItemCategory.onlineGallery => _l10n.nav_onlineGallery,
    CloudSyncItemCategory.onlineFavorites =>
      _l10n.cloudSync_onlineGalleryFavorites,
    CloudSyncItemCategory.galleryAlbums => _l10n.cloudSync_galleryAlbums,
    CloudSyncItemCategory.vibes => _l10n.cloudSync_vibes,
    CloudSyncItemCategory.preciseReferences =>
      _l10n.cloudSync_preciseReferences,
    CloudSyncItemCategory.settings => _l10n.settings_title,
  };

  String title(CloudSyncItemChange change) {
    final name = change.title ?? _type(change.type);
    return switch (change.type) {
      CloudSyncItemType.tagCategory ||
      CloudSyncItemType.vibeCategory => _l10n.cloudSync_itemCategory(name),
      CloudSyncItemType.fixedTagLink => _l10n.cloudSync_itemFixedTagLink(name),
      _ => name,
    };
  }

  String _type(CloudSyncItemType type) => switch (type) {
    CloudSyncItemType.fixedTag ||
    CloudSyncItemType.fixedTagLink ||
    CloudSyncItemType.tagEntry ||
    CloudSyncItemType.tagCategory ||
    CloudSyncItemType.tagFavorite ||
    CloudSyncItemType.tagTemplate ||
    CloudSyncItemType.randomPreset ||
    CloudSyncItemType.skill ||
    CloudSyncItemType.onlineFavorite ||
    CloudSyncItemType.galleryAlbum ||
    CloudSyncItemType.vibe ||
    CloudSyncItemType.vibeCategory ||
    CloudSyncItemType.preciseReference => _l10n.cloudSync_itemUntitled,
    CloudSyncItemType.selectedRandomPreset =>
      _l10n.cloudSync_itemSelectedPreset,
    CloudSyncItemType.assistantRules => _l10n.cloudSync_itemAssistantRules,
    CloudSyncItemType.agentPrompt => _l10n.cloudSync_agentSystemPrompt,
    CloudSyncItemType.blacklist => _l10n.onlineGallery_blacklistTitle,
    CloudSyncItemType.outputFilter => _l10n.onlineGallery_outputFilterTitle,
    CloudSyncItemType.promptTagCategories =>
      _l10n.onlineGallery_promptTagCategories,
    CloudSyncItemType.quickTagCloudAccess => _l10n.cloudSync_itemCodexAccess,
    CloudSyncItemType.quickTagCloudFilters => _l10n.cloudSync_itemCodexFilters,
    CloudSyncItemType.order => _l10n.cloudSync_itemOrder,
    CloudSyncItemType.shortcuts => _l10n.settings_shortcuts,
    CloudSyncItemType.theme => _l10n.cloudSync_itemTheme,
    CloudSyncItemType.font => _l10n.settings_font,
    CloudSyncItemType.fontScale => _l10n.settings_fontScale,
    CloudSyncItemType.language => _l10n.settings_language,
    CloudSyncItemType.watermark => _l10n.cloudSync_itemWatermark,
    CloudSyncItemType.historyClick => _l10n.settings_historyClickBehavior,
    CloudSyncItemType.transparencyBackground =>
      _l10n.generation_transparencyBackgroundTitle,
    CloudSyncItemType.compositionGuide => _l10n.characterCanvas_guide,
    CloudSyncItemType.generationDefaults =>
      _l10n.cloudSync_itemGenerationDefaults,
    CloudSyncItemType.qualityPreset => _l10n.qualityTags_label,
    CloudSyncItemType.negativePreset => _l10n.ucPreset_label,
    CloudSyncItemType.randomPrompt => _l10n.toolbar_randomPrompt,
    CloudSyncItemType.streamPreview => _l10n.settings_generationStreamPreview,
    CloudSyncItemType.autoSave => _l10n.settings_autoSave,
    CloudSyncItemType.saveNaming => _l10n.settings_saveNaming,
    CloudSyncItemType.alphaMode => _l10n.settings_alphaModeTitle,
    CloudSyncItemType.sharing => _l10n.settings_privacySharing,
    CloudSyncItemType.discordShare => _l10n.discordShare_title,
    CloudSyncItemType.autocomplete => _l10n.autocomplete_settingsTitle,
    CloudSyncItemType.relatedTags => _l10n.autocomplete_relatedTagsTitle,
    CloudSyncItemType.promptEditing => _l10n.cloudSync_itemPromptEditing,
    CloudSyncItemType.regexRules => _l10n.regexRules_title,
    CloudSyncItemType.queue => _l10n.queue_management,
    CloudSyncItemType.tagLibraryView => _l10n.cloudSync_itemTagLibraryView,
    CloudSyncItemType.notificationSound => _l10n.settings_notificationSound,
    CloudSyncItemType.prereleaseUpdates => _l10n.includePrereleaseUpdates,
    CloudSyncItemType.tagData => _l10n.cloudSync_itemTagData,
    CloudSyncItemType.enhance => _l10n.img2img_enhance,
    CloudSyncItemType.dlss => _l10n.dlss_title,
    CloudSyncItemType.protection => _l10n.settings_protectionMode,
    CloudSyncItemType.other => _l10n.cloudSync_itemOther,
  };

  String kind(CloudSyncItemChangeKind kind) => switch (kind) {
    CloudSyncItemChangeKind.modified => _l10n.cloudSync_changeOverwrite,
    CloudSyncItemChangeKind.deleted => _l10n.cloudSync_changeDelete,
    CloudSyncItemChangeKind.added => _l10n.cloudSync_changeAdd,
  };

  /// Why the item is in the list, unless its kind already says it all.
  String? origin(CloudSyncItemChange change) =>
      switch ((change.kind, change.origin)) {
        (
          CloudSyncItemChangeKind.added,
          CloudSyncChangeOrigin.cloud || CloudSyncChangeOrigin.unknown,
        ) =>
          null,
        (CloudSyncItemChangeKind.added, _) when _restores =>
          _l10n.cloudSync_originLocalDeleted,
        (CloudSyncItemChangeKind.added, CloudSyncChangeOrigin.local) =>
          _l10n.cloudSync_originLocalDeleted,
        (CloudSyncItemChangeKind.added, CloudSyncChangeOrigin.both) =>
          _l10n.cloudSync_originLocalDeletedCloudEdited,
        (_, CloudSyncChangeOrigin.local || CloudSyncChangeOrigin.both)
            when _restores =>
          _l10n.cloudSync_originUnpushed,
        (CloudSyncItemChangeKind.modified, _) when _restores => null,
        (CloudSyncItemChangeKind.deleted, _) when _restores =>
          _l10n.cloudSync_originNotInBackup,
        (CloudSyncItemChangeKind.modified, CloudSyncChangeOrigin.cloud) =>
          _l10n.cloudSync_originCloudEdited,
        (CloudSyncItemChangeKind.modified, CloudSyncChangeOrigin.local) =>
          _l10n.cloudSync_originLocalEdited,
        (CloudSyncItemChangeKind.modified, CloudSyncChangeOrigin.both) =>
          _l10n.cloudSync_originBothEdited,
        (CloudSyncItemChangeKind.modified, CloudSyncChangeOrigin.unknown) =>
          _l10n.cloudSync_originNeverSynced,
        (CloudSyncItemChangeKind.deleted, CloudSyncChangeOrigin.cloud) =>
          _l10n.cloudSync_originCloudDeleted,
        (CloudSyncItemChangeKind.deleted, CloudSyncChangeOrigin.local) =>
          _l10n.cloudSync_originOnlyLocal,
        (CloudSyncItemChangeKind.deleted, CloudSyncChangeOrigin.both) =>
          _l10n.cloudSync_originCloudDeletedLocalEdited,
        (CloudSyncItemChangeKind.deleted, CloudSyncChangeOrigin.unknown) =>
          _l10n.cloudSync_originNotInCloud,
      };

  /// Names of the parts that differ. Empty for items that are there on one
  /// side only, and for settings nothing in the interface has a name for.
  String changedParts(CloudSyncItemChange change) =>
      change.kind == CloudSyncItemChangeKind.modified
      ? {
          for (final detail in change.details) ?field(detail),
        }.join(_l10n.agentSettings_listSeparator)
      : '';

  String? field(CloudSyncItemDetail detail) => switch (detail.field) {
    CloudSyncDetailField.name => _l10n.cloudSync_fieldName,
    CloudSyncDetailField.content => _l10n.cloudSync_fieldContent,
    CloudSyncDetailField.description => _l10n.cloudSync_fieldDescription,
    CloudSyncDetailField.notes => _l10n.cloudSync_fieldNotes,
    CloudSyncDetailField.tags => _l10n.cloudSync_fieldTags,
    CloudSyncDetailField.category => _l10n.cloudSync_fieldCategory,
    CloudSyncDetailField.favorite => _l10n.cloudSync_fieldFavorite,
    CloudSyncDetailField.preview => _l10n.cloudSync_fieldPreview,
    CloudSyncDetailField.weight => _l10n.cloudSync_fieldWeight,
    CloudSyncDetailField.position => _l10n.cloudSync_fieldPosition,
    CloudSyncDetailField.enabled => _l10n.cloudSync_fieldEnabled,
    CloudSyncDetailField.polarity ||
    CloudSyncDetailField.referenceType => _l10n.cloudSync_fieldType,
    CloudSyncDetailField.sameOutfit => _l10n.preciseRef_preferSameOutfit,
    CloudSyncDetailField.strength => _l10n.cloudSync_fieldStrength,
    CloudSyncDetailField.fidelity => _l10n.cloudSync_fieldFidelity,
    CloudSyncDetailField.images => _l10n.cloudSync_fieldImageCount,
    CloudSyncDetailField.cover => _l10n.cloudSync_fieldCover,
    CloudSyncDetailField.file => _l10n.cloudSync_fieldFile,
    CloudSyncDetailField.rules => _l10n.cloudSync_fieldRules,
    CloudSyncDetailField.setting => _setting(detail)?.name,
    CloudSyncDetailField.other => _l10n.cloudSync_fieldOther,
  };

  /// Null for content that has no readable form.
  String? value(CloudSyncItemDetail detail, Object? value) {
    if (value == null) return _l10n.cloudSync_valueNone;
    if (value is CloudSyncUnreadableValue) return null;
    if (detail.field == CloudSyncDetailField.setting) {
      final format = _setting(detail)?.format;
      if (format != null) return format(value);
      if (value is bool) {
        return value ? _l10n.cloudSync_valueOn : _l10n.cloudSync_valueOff;
      }
    }
    return switch ((detail.field, value)) {
      (_, true) => _l10n.cloudSync_valueYes,
      (_, false) => _l10n.cloudSync_valueNo,
      (CloudSyncDetailField.position, 'prefix') => _l10n.fixedTags_prefix,
      (CloudSyncDetailField.position, 'suffix') => _l10n.fixedTags_suffix,
      (CloudSyncDetailField.polarity, 'positive') => _l10n.fixedTags_positive,
      (CloudSyncDetailField.polarity, 'negative') => _l10n.fixedTags_negative,
      (CloudSyncDetailField.referenceType, final String name) => _referenceType(
        name,
      ),
      (_, '') => _l10n.cloudSync_valueNone,
      _ => '$value',
    };
  }

  String get differs => _l10n.cloudSync_valueDiffers;

  String get present => _l10n.cloudSync_valuePresent;

  CloudSyncSettingLabel? _setting(CloudSyncItemDetail detail) =>
      CloudSyncSettingLabel.of(_l10n, detail.settingKey!);

  String _referenceType(String name) => switch (PreciseRefType.values
      .asNameMap()[name]) {
    PreciseRefType.character => _l10n.preciseRef_typeCharacter,
    PreciseRefType.style => _l10n.preciseRef_typeStyle,
    PreciseRefType.characterAndStyle => _l10n.preciseRef_typeCharacterAndStyle,
    PreciseRefType.costume => _l10n.preciseRef_typeOutfit,
    null => name,
  };
}
