import '../../../../core/autocomplete/completion_models.dart';
import '../../../../core/constants/api_constants.dart';
import '../../../../core/constants/storage_keys.dart';
import '../../../../core/enums/image_model_mode.dart';
import '../../../../core/utils/app_locale.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../providers/font_provider.dart';
import '../../../themes/app_theme.dart';
import '../../../widgets/common/composition_guide.dart';
import '../../../widgets/common/transparency_background.dart';

/// What the settings screens call a synced setting and how they show its value.
class CloudSyncSettingLabel {
  const CloudSyncSettingLabel(this.name, {this.format});

  final String name;

  /// Null for values that read the same as they are stored.
  final String? Function(Object? value)? format;

  /// Null for settings without a control of their own.
  static CloudSyncSettingLabel? of(AppLocalizations l10n, String key) =>
      _appearance(l10n, key) ??
      _generation(l10n, key) ??
      _promptEditing(l10n, key) ??
      _output(l10n, key) ??
      _protection(l10n, key);

  static CloudSyncSettingLabel? _appearance(
    AppLocalizations l10n,
    String key,
  ) => switch (key) {
    StorageKeys.themeMode => CloudSyncSettingLabel(
      l10n.settings_themeMode,
      format: _named({
        'light': l10n.settings_themeModeLight,
        'dark': l10n.settings_themeModeDark,
        'system': l10n.settings_themeModeSystem,
      }),
    ),
    StorageKeys.lightThemeType => CloudSyncSettingLabel(
      l10n.settings_lightTheme,
      format: _themeName,
    ),
    StorageKeys.darkThemeType => CloudSyncSettingLabel(
      l10n.settings_darkTheme,
      format: _themeName,
    ),
    StorageKeys.fontFamily => CloudSyncSettingLabel(
      l10n.settings_font,
      format: (value) =>
          value is String ? FontConfig.fromKey(value).displayName : null,
    ),
    StorageKeys.fontScale => CloudSyncSettingLabel(
      l10n.settings_fontScale,
      format: _percent,
    ),
    StorageKeys.locale => CloudSyncSettingLabel(
      l10n.settings_language,
      format: _named({
        simplifiedChineseLocaleCode: l10n.settings_languageChinese,
        traditionalChineseLocaleCode: l10n.settings_languageTraditionalChinese,
        'en': l10n.settings_languageEnglish,
        'ja': l10n.settings_languageJapanese,
      }),
    ),
    StorageKeys.historyClickBehavior => CloudSyncSettingLabel(
      l10n.settings_historyClickBehavior,
      format: _named({
        'classic': l10n.settings_historyClickBehavior_classic,
        'linked': l10n.settings_historyClickBehavior_linked,
      }),
    ),
    StorageKeys.previewTransparencyBackground => CloudSyncSettingLabel(
      l10n.generation_transparencyBackgroundTitle,
      format: (value) => _backgroundName(l10n, value),
    ),
    StorageKeys.compositionGuideMode => CloudSyncSettingLabel(
      l10n.characterCanvas_guide,
      format: _named({
        CompositionGuideMode.none.name: l10n.characterCanvas_guideNone,
        CompositionGuideMode.thirds.name: l10n.characterCanvas_guideThirds,
        CompositionGuideMode.phi.name: l10n.characterCanvas_guidePhi,
        CompositionGuideMode.grid.name: l10n.characterCanvas_guideGrid,
      }),
    ),
    StorageKeys.compositionGuideColumns => CloudSyncSettingLabel(
      l10n.characterCanvas_guideColumns,
    ),
    StorageKeys.compositionGuideRows => CloudSyncSettingLabel(
      l10n.characterCanvas_guideRows,
    ),
    StorageKeys.notificationSoundEnabled => CloudSyncSettingLabel(
      l10n.settings_notificationSound,
    ),
    StorageKeys.includePrereleaseUpdates => CloudSyncSettingLabel(
      l10n.includePrereleaseUpdates,
    ),
    _ => null,
  };

  static CloudSyncSettingLabel? _generation(
    AppLocalizations l10n,
    String key,
  ) => switch (key) {
    StorageKeys.defaultModel => CloudSyncSettingLabel(
      l10n.generation_model,
      format: _named(ImageModels.modelDisplayNames),
    ),
    StorageKeys.imageModelMode => CloudSyncSettingLabel(
      l10n.generation_modelMode,
      format: _named({
        ImageModelMode.anime.name: l10n.generation_modelModeAnime,
        ImageModelMode.furry.name: l10n.generation_modelModeFurry,
      }),
    ),
    StorageKeys.defaultSampler => CloudSyncSettingLabel(
      l10n.generation_sampler,
      format: _named(Samplers.samplerDisplayNames),
    ),
    StorageKeys.defaultSteps => CloudSyncSettingLabel(
      l10n.generation_stepsLabel,
    ),
    StorageKeys.defaultScale => CloudSyncSettingLabel(
      l10n.generation_cfgScaleLabel,
    ),
    StorageKeys.defaultWidth => CloudSyncSettingLabel(l10n.resolution_width),
    StorageKeys.defaultHeight => CloudSyncSettingLabel(l10n.resolution_height),
    StorageKeys.imagesPerRequest => CloudSyncSettingLabel(l10n.batchSize_title),
    StorageKeys.generationStreamPreviewEnabled => CloudSyncSettingLabel(
      l10n.settings_generationStreamPreview,
    ),
    StorageKeys.showRandomPromptTools => CloudSyncSettingLabel(
      l10n.settings_showRandomPromptTools,
    ),
    StorageKeys.queueRetryCount => CloudSyncSettingLabel(
      l10n.settings_queueRetryCount,
    ),
    StorageKeys.queueRetryInterval => CloudSyncSettingLabel(
      l10n.settings_queueRetryInterval,
      format: (value) => value is num ? l10n.queue_seconds('$value') : null,
    ),
    StorageKeys.workflowEnhanceLevel => CloudSyncSettingLabel(
      l10n.img2img_enhanceMagnitude,
    ),
    StorageKeys.workflowEnhanceShowIndividualSettings => CloudSyncSettingLabel(
      l10n.img2img_enhanceShowIndividualSettings,
    ),
    StorageKeys.workflowEnhanceUpscaleFactor => CloudSyncSettingLabel(
      l10n.img2img_enhanceUpscaleAmount,
    ),
    StorageKeys.workflowEnhanceStrength => CloudSyncSettingLabel(
      l10n.img2img_strength,
    ),
    StorageKeys.workflowEnhanceNoise => CloudSyncSettingLabel(
      l10n.img2img_noise,
    ),
    _ => null,
  };

  static CloudSyncSettingLabel? _promptEditing(
    AppLocalizations l10n,
    String key,
  ) => switch (key) {
    StorageKeys.enableAutocomplete => CloudSyncSettingLabel(
      l10n.autocomplete_enable,
    ),
    StorageKeys.autocompleteResultLimit => CloudSyncSettingLabel(
      l10n.autocomplete_resultLimit,
      format: (value) => value == CompletionResultLimits.all
          ? l10n.autocomplete_allResults
          : '$value',
    ),
    StorageKeys.autocompleteShowAliases => CloudSyncSettingLabel(
      l10n.autocomplete_showAliases,
    ),
    StorageKeys.autocompleteShowTranslations => CloudSyncSettingLabel(
      l10n.autocomplete_showTranslations,
    ),
    StorageKeys.autocompleteAutoComma => CloudSyncSettingLabel(
      l10n.autocomplete_autoComma,
    ),
    StorageKeys.autocompleteReplaceUnderscores => CloudSyncSettingLabel(
      l10n.autocomplete_replaceUnderscores,
    ),
    StorageKeys.autocompleteOpenOnTagClick => CloudSyncSettingLabel(
      l10n.autocomplete_openOnTagClick,
    ),
    StorageKeys.autocompleteDanbooruEnabled => CloudSyncSettingLabel(
      l10n.autocomplete_danbooruApi,
    ),
    StorageKeys.autocompleteLlmTranslationEnabled => CloudSyncSettingLabel(
      l10n.autocomplete_llmTranslation,
    ),
    StorageKeys.enableCooccurrenceRecommendation => CloudSyncSettingLabel(
      l10n.prompt_cooccurrenceRecommendation,
    ),
    StorageKeys.autoDownloadCooccurrenceData => CloudSyncSettingLabel(
      l10n.autocomplete_cooccurrenceAutoDownload,
    ),
    StorageKeys.autoFormatPrompt => CloudSyncSettingLabel(
      l10n.prompt_autoFormat,
    ),
    StorageKeys.highlightEmphasis => CloudSyncSettingLabel(
      l10n.prompt_highlightEmphasis,
    ),
    StorageKeys.sdSyntaxAutoConvert => CloudSyncSettingLabel(
      l10n.prompt_sdSyntaxAutoConvert,
    ),
    StorageKeys.separateNumericWeightClosing => CloudSyncSettingLabel(
      l10n.prompt_separateNumericWeightClosing,
    ),
    StorageKeys.resolveAliasOnCopy => CloudSyncSettingLabel(
      l10n.prompt_resolveAliasOnCopy,
    ),
    StorageKeys.detectMultiCharacterOnPaste => CloudSyncSettingLabel(
      l10n.prompt_detectMultiCharacterOnPaste,
    ),
    StorageKeys.enablePromptWeightScroll => CloudSyncSettingLabel(
      l10n.settings_enablePromptWeightScroll,
    ),
    _ => null,
  };

  static CloudSyncSettingLabel? _output(AppLocalizations l10n, String key) =>
      switch (key) {
        StorageKeys.autoSaveImages => CloudSyncSettingLabel(
          l10n.settings_autoSave,
        ),
        StorageKeys.syncImagesToSystemGallery => CloudSyncSettingLabel(
          l10n.settings_syncToSystemGallery,
        ),
        StorageKeys.imageSaveFolderTemplate => CloudSyncSettingLabel(
          l10n.settings_saveNamingFolderTemplate,
        ),
        StorageKeys.imageSaveFileNameTemplate => CloudSyncSettingLabel(
          l10n.settings_saveNamingFileNameTemplate,
        ),
        StorageKeys.imageStraightAlpha => CloudSyncSettingLabel(
          l10n.settings_alphaModeTitle,
          format: _named({
            true: l10n.settings_alphaModeStraight,
            false: l10n.settings_alphaModePremultiplied,
          }),
        ),
        StorageKeys.shareStripMetadata => CloudSyncSettingLabel(
          l10n.settings_stripMetadataTitle,
        ),
        StorageKeys.shareWatermark => CloudSyncSettingLabel(
          l10n.settings_copyDragWatermarkTitle,
        ),
        StorageKeys.discordShareIncludeMetadata => CloudSyncSettingLabel(
          l10n.discordShare_keepMetadata,
        ),
        _ => null,
      };

  static CloudSyncSettingLabel? _protection(
    AppLocalizations l10n,
    String key,
  ) => switch (key) {
    StorageKeys.protectionMode => CloudSyncSettingLabel(
      l10n.settings_protectionMode,
    ),
    StorageKeys.protectionConfirmDangerousActions => CloudSyncSettingLabel(
      l10n.settings_confirmDangerousActionsTitle,
    ),
    StorageKeys.protectionWarnExternalImageSend => CloudSyncSettingLabel(
      l10n.settings_warnExternalImageSendTitle,
    ),
    StorageKeys.protectionPreventOverwrite => CloudSyncSettingLabel(
      l10n.settings_preventOverwriteTitle,
    ),
    StorageKeys.protectionWarnHighAnlasCost => CloudSyncSettingLabel(
      l10n.settings_warnHighAnlasCostTitle,
    ),
    StorageKeys.protectionHighAnlasCostThreshold => CloudSyncSettingLabel(
      l10n.settings_highAnlasCostThresholdTitle,
    ),
    StorageKeys.protectionLimitGenerationInterval => CloudSyncSettingLabel(
      l10n.settings_limitGenerationIntervalTitle,
    ),
    StorageKeys.protectionGenerationIntervalSeconds => CloudSyncSettingLabel(
      l10n.settings_generationIntervalTitle,
      format: (value) => value is num ? l10n.queue_seconds('$value') : null,
    ),
    _ => null,
  };

  static String? Function(Object? value) _named(Map<Object, String> names) =>
      (value) => names[value];

  static String? _percent(Object? value) =>
      value is num ? '${(value * 100).round()}%' : null;

  static String? _themeName(Object? value) =>
      value is int && value >= 0 && value < AppStyle.values.length
      ? AppStyle.values[value].displayName
      : null;

  static String? _backgroundName(AppLocalizations l10n, Object? value) =>
      switch (value) {
        TransparencyBackgrounds.checker => l10n.generation_transparencyChecker,
        TransparencyBackgrounds.checkerLight =>
          l10n.generation_transparencyCheckerLight,
        TransparencyBackgrounds.checkerDark =>
          l10n.generation_transparencyCheckerDark,
        TransparencyBackgrounds.none => l10n.generation_transparencyNone,
        'black' => l10n.generation_transparencyBlack,
        'white' => l10n.generation_transparencyWhite,
        'gray' => l10n.generation_transparencyGray,
        'red' => l10n.generation_transparencyRed,
        'green' => l10n.generation_transparencyGreen,
        'blue' => l10n.generation_transparencyBlue,
        final String color when TransparencyBackgrounds.isCustomColor(color) =>
          color,
        _ => null,
      };
}
