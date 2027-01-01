import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/data/cloud_sync/cloud_sync.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/screens/cloud_sync/review/cloud_sync_setting_label.dart';
import 'package:nai_launcher/presentation/themes/app_theme.dart';

void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('zh'));
  });

  String? shown(String key, Object? value) =>
      CloudSyncSettingLabel.of(l10n, key)!.format!(value);

  test('settings without a name of their own are known', () {
    expect(
      {
        for (final key in {
          ...portableSettingKeys,
          ...portableOnlineGallerySettingKeys,
        })
          if (CloudSyncSettingLabel.of(l10n, key) == null) key,
      },
      {
        // Named by the item they make up.
        'dlss_options',
        StorageKeys.watermarkConfigV1,
        StorageKeys.promptRegexRules,
        StorageKeys.tagLibraryViewMode,
        StorageKeys.randomPromptMode,
        StorageKeys.onlineGalleryOutputFilterTags,
        StorageKeys.onlineGalleryPromptTagCategories,
        StorageKeys.quickTagCloudContentAccessV1,
        StorageKeys.quickTagCloudBrowsingFiltersV1,
        // Codes whose meaning depends on other settings.
        StorageKeys.addQualityTags,
        StorageKeys.qualityPresetMode,
        StorageKeys.qualityPresetNaiTier,
        StorageKeys.qualityPresetCustomId,
        StorageKeys.qualityPresetCustomIds,
        StorageKeys.ucPresetType,
        StorageKeys.ucPresetCustomId,
        StorageKeys.ucPresetCustomIds,
        StorageKeys.selectedResolutionPresetId,
        StorageKeys.discordSharePromptCategories,
        StorageKeys.workflowEnhanceMaxScale,
        // Without a control in the settings.
        StorageKeys.themeType,
        StorageKeys.discordShareLongPromptAsFile,
        StorageKeys.enableSmartTagRecommendation,
        StorageKeys.cooccurrenceRefreshInterval,
        StorageKeys.queueAutoExecute,
        StorageKeys.queueTaskInterval,
        StorageKeys.queueFailureStrategy,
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
      },
    );
  });

  test('codes are shown the way the settings show them', () {
    expect(shown(StorageKeys.themeMode, 'system'), '跟随系统');
    expect(
      shown(StorageKeys.darkThemeType, AppStyle.materialYou.index),
      AppStyle.materialYou.displayName,
    );
    expect(shown(StorageKeys.fontFamily, 'system:Arial'), 'Arial');
    expect(shown(StorageKeys.fontScale, 1.25), '125%');
    expect(shown(StorageKeys.locale, 'zh_Hant'), '繁體中文');
    expect(
      shown(StorageKeys.defaultModel, 'nai-diffusion-4-5-full'),
      'NAI Diffusion V4.5 (Full)',
    );
    expect(
      shown(StorageKeys.previewTransparencyBackground, '#112233'),
      isNot(isEmpty),
    );
    expect(shown(StorageKeys.imageStraightAlpha, false), '预乘（Premultiplied）');
    expect(shown(StorageKeys.autocompleteResultLimit, 300000), '全部');
    expect(shown(StorageKeys.protectionGenerationIntervalSeconds, 45), '45 秒');
  });

  test('unknown codes are not shown', () {
    expect(shown(StorageKeys.themeMode, 'sepia'), isNull);
    expect(shown(StorageKeys.lightThemeType, 999), isNull);
    expect(shown(StorageKeys.lightThemeType, 'old'), isNull);
    expect(shown(StorageKeys.previewTransparencyBackground, 'plaid'), isNull);
    expect(shown(StorageKeys.fontScale, 'big'), isNull);
  });
}
