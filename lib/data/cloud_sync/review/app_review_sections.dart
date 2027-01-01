import 'package:collection/collection.dart';

import '../../../core/cloud_sync/change_review.dart';
import '../../../core/constants/storage_keys.dart';
import '../../../core/shortcuts/shortcut_config.dart';
import '../portable_sync_record.dart';
import 'record_review_section.dart';
import 'record_shape.dart';
import 'review_section.dart';
import 'setting_review_section.dart';
import 'silent_review_section.dart';

const appSettingUnits = <SettingUnit>[
  SettingUnit(CloudSyncItemType.theme, {
    StorageKeys.themeType,
    StorageKeys.themeMode,
    StorageKeys.lightThemeType,
    StorageKeys.darkThemeType,
  }),
  SettingUnit(CloudSyncItemType.font, {StorageKeys.fontFamily}),
  SettingUnit(CloudSyncItemType.fontScale, {StorageKeys.fontScale}),
  SettingUnit(CloudSyncItemType.language, {StorageKeys.locale}),
  SettingUnit(CloudSyncItemType.watermark, {StorageKeys.watermarkConfigV1}),
  SettingUnit(CloudSyncItemType.historyClick, {
    StorageKeys.historyClickBehavior,
  }),
  SettingUnit(CloudSyncItemType.transparencyBackground, {
    StorageKeys.previewTransparencyBackground,
  }),
  SettingUnit(CloudSyncItemType.compositionGuide, {
    StorageKeys.compositionGuideMode,
    StorageKeys.compositionGuideColumns,
    StorageKeys.compositionGuideRows,
  }),
  SettingUnit(CloudSyncItemType.generationDefaults, {
    StorageKeys.defaultModel,
    StorageKeys.imageModelMode,
    StorageKeys.defaultSampler,
    StorageKeys.defaultSteps,
    StorageKeys.defaultScale,
    StorageKeys.defaultWidth,
    StorageKeys.defaultHeight,
    StorageKeys.selectedResolutionPresetId,
    StorageKeys.imagesPerRequest,
  }),
  SettingUnit(CloudSyncItemType.qualityPreset, {
    StorageKeys.addQualityTags,
    StorageKeys.qualityPresetMode,
    StorageKeys.qualityPresetNaiTier,
    StorageKeys.qualityPresetCustomId,
    StorageKeys.qualityPresetCustomIds,
  }),
  SettingUnit(CloudSyncItemType.negativePreset, {
    StorageKeys.ucPresetType,
    StorageKeys.ucPresetCustomId,
    StorageKeys.ucPresetCustomIds,
  }),
  SettingUnit(CloudSyncItemType.randomPrompt, {
    StorageKeys.randomPromptMode,
    StorageKeys.showRandomPromptTools,
  }),
  SettingUnit(CloudSyncItemType.streamPreview, {
    StorageKeys.generationStreamPreviewEnabled,
  }),
  SettingUnit(CloudSyncItemType.autoSave, {
    StorageKeys.autoSaveImages,
    StorageKeys.syncImagesToSystemGallery,
  }),
  SettingUnit(CloudSyncItemType.saveNaming, {
    StorageKeys.imageSaveFolderTemplate,
    StorageKeys.imageSaveFileNameTemplate,
  }),
  SettingUnit(CloudSyncItemType.alphaMode, {StorageKeys.imageStraightAlpha}),
  SettingUnit(CloudSyncItemType.sharing, {
    StorageKeys.shareStripMetadata,
    StorageKeys.shareWatermark,
  }),
  SettingUnit(CloudSyncItemType.discordShare, {
    StorageKeys.discordShareIncludeMetadata,
    StorageKeys.discordSharePromptCategories,
    StorageKeys.discordShareLongPromptAsFile,
  }),
  SettingUnit(CloudSyncItemType.autocomplete, {
    StorageKeys.enableAutocomplete,
    StorageKeys.autocompleteResultLimit,
    StorageKeys.autocompleteShowAliases,
    StorageKeys.autocompleteShowTranslations,
    StorageKeys.autocompleteAutoComma,
    StorageKeys.autocompleteReplaceUnderscores,
    StorageKeys.autocompleteOpenOnTagClick,
    StorageKeys.autocompleteDanbooruEnabled,
    StorageKeys.autocompleteLlmTranslationEnabled,
  }),
  SettingUnit(CloudSyncItemType.relatedTags, {
    StorageKeys.enableSmartTagRecommendation,
    StorageKeys.enableCooccurrenceRecommendation,
    StorageKeys.autoDownloadCooccurrenceData,
    StorageKeys.cooccurrenceRefreshInterval,
  }),
  SettingUnit(CloudSyncItemType.promptEditing, {
    StorageKeys.autoFormatPrompt,
    StorageKeys.highlightEmphasis,
    StorageKeys.sdSyntaxAutoConvert,
    StorageKeys.separateNumericWeightClosing,
    StorageKeys.resolveAliasOnCopy,
    StorageKeys.detectMultiCharacterOnPaste,
    StorageKeys.enablePromptWeightScroll,
  }),
  SettingUnit(CloudSyncItemType.regexRules, {StorageKeys.promptRegexRules}),
  SettingUnit(CloudSyncItemType.queue, {
    StorageKeys.queueRetryCount,
    StorageKeys.queueRetryInterval,
    StorageKeys.queueAutoExecute,
    StorageKeys.queueTaskInterval,
    StorageKeys.queueFailureStrategy,
  }),
  SettingUnit(CloudSyncItemType.tagLibraryView, {
    StorageKeys.tagLibraryViewMode,
  }),
  SettingUnit(CloudSyncItemType.notificationSound, {
    StorageKeys.notificationSoundEnabled,
  }),
  SettingUnit(CloudSyncItemType.prereleaseUpdates, {
    StorageKeys.includePrereleaseUpdates,
  }),
  SettingUnit(CloudSyncItemType.tagData, {
    StorageKeys.hfTranslationRefreshInterval,
    StorageKeys.danbooruTagsHotThreshold,
    StorageKeys.danbooruTagsHotPreset,
    StorageKeys.danbooruTagsRefreshInterval,
    StorageKeys.danbooruTagsRefreshIntervalDays,
    StorageKeys.danbooruCategoryThresholds,
    StorageKeys.danbooruGeneralThreshold,
    StorageKeys.danbooruArtistThreshold,
    StorageKeys.danbooruCharacterThreshold,
    StorageKeys.danbooruCopyrightThreshold,
    StorageKeys.danbooruMetaThreshold,
  }),
  SettingUnit(CloudSyncItemType.enhance, {
    StorageKeys.workflowEnhanceLevel,
    StorageKeys.workflowEnhanceMaxScale,
    StorageKeys.workflowEnhanceShowIndividualSettings,
    StorageKeys.workflowEnhanceUpscaleFactor,
    StorageKeys.workflowEnhanceStrength,
    StorageKeys.workflowEnhanceNoise,
  }),
  SettingUnit(CloudSyncItemType.dlss, {'dlss_options'}),
  SettingUnit(CloudSyncItemType.protection, {
    StorageKeys.protectionMode,
    StorageKeys.protectionConfirmDangerousActions,
    StorageKeys.protectionWarnExternalImageSend,
    StorageKeys.protectionPreventOverwrite,
    StorageKeys.protectionWarnHighAnlasCost,
    StorageKeys.protectionHighAnlasCostThreshold,
    StorageKeys.protectionLimitGenerationInterval,
    StorageKeys.protectionGenerationIntervalSeconds,
  }),
];

const onlineGallerySettingUnits = <SettingUnit>[
  SettingUnit(CloudSyncItemType.outputFilter, {
    StorageKeys.onlineGalleryOutputFilterTags,
  }),
  SettingUnit(CloudSyncItemType.promptTagCategories, {
    StorageKeys.onlineGalleryPromptTagCategories,
  }),
  SettingUnit(CloudSyncItemType.quickTagCloudAccess, {
    StorageKeys.quickTagCloudContentAccessV1,
  }),
  SettingUnit(CloudSyncItemType.quickTagCloudFilters, {
    StorageKeys.quickTagCloudBrowsingFiltersV1,
  }),
];

/// Hive boxes store the model below `value` and how it is encoded next to it.
const _storedModelKeys = {'storage', 'id', 'createdAt', 'updatedAt'};

List<ReviewSection> tagFavoriteSections(String adapterId) => [
  RecordReviewSection(
    CloudSyncItemCategory.tagFavorites,
    adapterId,
    (_) => RecordShape(
      CloudSyncItemType.tagFavorite,
      body: 'value',
      title: (favorite) => shortTitle(_tagText(favorite['tag'])),
      fields: const {
        'tag': RecordField(
          CloudSyncDetailField.content,
          compare: _tagContent,
          show: _tagText,
        ),
        'notes': RecordField(CloudSyncDetailField.notes),
      },
      ignoredKeys: _storedModelKeys,
    ),
  ),
];

List<ReviewSection> tagTemplateSections(String adapterId) => [
  RecordReviewSection(
    CloudSyncItemCategory.tagTemplates,
    adapterId,
    (_) => RecordShape(
      CloudSyncItemType.tagTemplate,
      body: 'value',
      title: (template) => shortTitle(template['name']),
      fields: const {
        'name': RecordField(CloudSyncDetailField.name),
        'description': RecordField(CloudSyncDetailField.description),
        'tags': RecordField(
          CloudSyncDetailField.content,
          compare: _tagContents,
          show: _tagTexts,
        ),
      },
      ignoredKeys: _storedModelKeys,
    ),
  ),
];

const _selectedPresetKey = 'selected_preset_id';

List<ReviewSection> randomPresetSections(String adapterId) => [
  // Every device builds this read-only preset itself.
  SilentReviewSection(
    CloudSyncItemCategory.randomPresets,
    belongs: (record) => record.id == 'default',
  ),
  RecordReviewSection(
    CloudSyncItemCategory.randomPresets,
    adapterId,
    (record) => record.id == _selectedPresetKey
        ? RecordShape(
            CloudSyncItemType.selectedRandomPreset,
            title: (_) => null,
            container: RecordContainer(
              'value',
              (presetId) => '$adapterId/$presetId',
              field: CloudSyncDetailField.name,
              isRequired: true,
            ),
            ignoredKeys: const {'storage'},
          )
        : RecordShape(
            CloudSyncItemType.randomPreset,
            body: 'value',
            title: (preset) => shortTitle(preset['name']),
            fields: const {
              'name': RecordField(CloudSyncDetailField.name),
              'description': RecordField(CloudSyncDetailField.description),
            },
            ignoredKeys: _storedModelKeys,
          ),
  ),
];

List<ReviewSection> shortcutSections(String adapterId) => [
  RecordReviewSection(
    CloudSyncItemCategory.settings,
    adapterId,
    (_) => const RecordShape(
      CloudSyncItemType.shortcuts,
      body: 'value',
      title: _untitled,
      fields: {
        'bindings': RecordField(
          CloudSyncDetailField.other,
          compare: _adjustedBindings,
          show: unreadable,
        ),
      },
      ignoredKeys: {'storage'},
    ),
  ),
];

/// The app adds the bindings it comes with whenever it starts, so those that
/// are still the same say nothing.
Map<String, Object?> _adjustedBindings(Object? bindings) => {
  for (final MapEntry(key: id, value: binding) in asModel(bindings).entries)
    if (!const DeepCollectionEquality().equals(binding, _builtInBindings[id]))
      id: binding,
};

final _builtInBindings = ShortcutConfig.createDefault().bindings.map(
  (id, binding) => MapEntry(id, binding.toJson()),
);

/// For records that exist exactly once and are named by their type.
ReviewSection singleRecordSection(
  CloudSyncItemCategory category,
  String adapterId,
  RecordShape shape,
) => RecordReviewSection(category, adapterId, (PortableSyncRecord _) => shape);

String? _untitled(Map<String, Object?> _) => null;

Map<String, Object?> _tagContent(Object? tag) =>
    asModel(tag)..removeWhere((key, _) => key == 'id' || key == 'selected');

String _tagText(Object? tag) => '${asModel(tag)['text'] ?? ''}';

List<Object?> _tagContents(Object? tags) => [
  if (tags is Iterable) ...tags.map(_tagContent),
];

String _tagTexts(Object? tags) =>
    tags is Iterable ? tags.map(_tagText).join(', ') : '';
