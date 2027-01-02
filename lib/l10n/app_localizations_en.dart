// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get sidebarSort_title => 'Sort by';

  @override
  String sidebarSort_saveAfterMoveFailed(String error) {
    return 'The order was changed, but the sort preference could not be saved: $error';
  }

  @override
  String get sidebarSort_original => 'Original';

  @override
  String get sidebarSort_nameAscending => 'Name · Ascending';

  @override
  String get sidebarSort_nameDescending => 'Name · Descending';

  @override
  String get sidebarSort_countDescending => 'Count · Most first';

  @override
  String get sidebarSort_countAscending => 'Count · Fewest first';

  @override
  String get gallery_resizeSidebar =>
      'Drag to resize the sidebar; use arrow keys to adjust and Home to reset';

  @override
  String get cardAction_singleScope => 'This item only';

  @override
  String cardDrag_preparingCount(int count) {
    return 'Preparing $count resources to drag…';
  }

  @override
  String get cardDrop_unsupported =>
      'This target does not support this resource set or item count. Use the matching resource import target.';

  @override
  String fileImport_skippedUnsupported(int count, String formats) {
    return 'Skipped unsupported files: $count. Supported formats: $formats';
  }

  @override
  String cardAction_batchFailed(int failed, int total) {
    return '$failed of $total items failed';
  }

  @override
  String get generation_enhancementFailed =>
      'Enhancement failed; original retained';

  @override
  String get generation_enhancementRetryHint =>
      'Choose DLSS NR in the image actions to retry enhancement only.';

  @override
  String get generation_enhancementPreparing => 'Preparing enhancement…';

  @override
  String get generation_enhancementRunning => 'Enhancing with DLSS NR…';

  @override
  String get generation_enhancementFinalizing =>
      'Compositing and encoding image…';

  @override
  String get app_title => 'NAI Launcher';

  @override
  String get app_subtitle => 'NovelAI Third-party Client';

  @override
  String get desktopWindow_minimize => 'Minimize';

  @override
  String get desktopWindow_maximize => 'Maximize';

  @override
  String get desktopWindow_restore => 'Restore';

  @override
  String get desktopWindow_close => 'Close window';

  @override
  String get common_cancel => 'Cancel';

  @override
  String get common_confirm => 'Confirm';

  @override
  String get common_continue => 'Continue';

  @override
  String get common_selectAll => 'Select All';

  @override
  String get common_deselectAll => 'Deselect All';

  @override
  String get common_save => 'Save';

  @override
  String get common_delete => 'Delete';

  @override
  String get common_edit => 'Edit';

  @override
  String get common_close => 'Close';

  @override
  String get common_clear => 'Clear';

  @override
  String get common_copy => 'Copy';

  @override
  String get common_copied => 'Copied';

  @override
  String get common_export => 'Export';

  @override
  String get common_import => 'Import';

  @override
  String get common_loading => 'Loading...';

  @override
  String get common_error => 'Error';

  @override
  String get common_secureStorageUnavailable =>
      'Secure storage is temporarily unavailable. Antivirus or sync software may be using it; please try again shortly.';

  @override
  String get promptAssistant_completed => 'Prompt assistant finished';

  @override
  String get common_success => 'Success';

  @override
  String get common_retry => 'Retry';

  @override
  String get common_select => 'Select';

  @override
  String get common_reset => 'Reset';

  @override
  String get common_search => 'Search';

  @override
  String get common_add => 'Add';

  @override
  String get common_added => 'Added';

  @override
  String get common_new => 'New';

  @override
  String get common_confirmDelete => 'Confirm Delete';

  @override
  String get common_confirmClear => 'Confirm Clear';

  @override
  String get common_gotIt => 'Got it';

  @override
  String common_deleteItemConfirm(Object itemName) {
    return 'Delete \"$itemName\"? This action cannot be undone.';
  }

  @override
  String common_clearAllItemsConfirm(Object count, Object itemType) {
    return 'Clear all $count $itemType? This action cannot be undone.';
  }

  @override
  String get common_clearInputConfirm => 'Clear the input content?';

  @override
  String get common_today => 'Today';

  @override
  String get common_yesterday => 'Yesterday';

  @override
  String common_daysAgo(Object days) {
    return '$days days ago';
  }

  @override
  String get common_undo => 'Undo';

  @override
  String get common_redo => 'Redo';

  @override
  String get common_refresh => 'Refresh';

  @override
  String get common_download => 'Download';

  @override
  String get common_apply => 'Apply';

  @override
  String get common_move => 'Move';

  @override
  String get common_favorite => 'Favorite';

  @override
  String get common_unfavorite => 'Unfavorite';

  @override
  String get common_ok => 'OK';

  @override
  String get common_replace => 'Replace';

  @override
  String get common_skip => 'Skip';

  @override
  String get common_exit => 'Exit';

  @override
  String get common_folder => 'Folder';

  @override
  String get common_filter => 'Filter';

  @override
  String get common_grid => 'Grid';

  @override
  String get common_list => 'List';

  @override
  String get common_grouped => 'Grouped';

  @override
  String get common_date => 'Date';

  @override
  String get common_pack => 'Pack';

  @override
  String get common_multiSelect => 'Multi-select';

  @override
  String get common_category => 'Category';

  @override
  String get common_categories => 'Categories';

  @override
  String get networkError_connectionTimeout =>
      'Connection timed out. Check your network connection.';

  @override
  String get networkError_sendTimeout => 'Sending timed out. Try again.';

  @override
  String get networkError_receiveTimeout =>
      'Receiving timed out. Image generation may take longer than expected.';

  @override
  String get networkError_requestCancelled => 'The request was cancelled';

  @override
  String get networkError_connection =>
      'Network connection error. Check your network connection.';

  @override
  String get networkError_unknown => 'Unknown error';

  @override
  String get networkError_noResponse => 'The server did not respond';

  @override
  String get networkError_badRequest => 'The request parameters are invalid';

  @override
  String get networkError_authFailed => 'Authentication failed. Sign in again.';

  @override
  String get networkError_insufficientAnlas => 'Insufficient Anlas';

  @override
  String get networkError_forbidden =>
      'You do not have permission to access this resource';

  @override
  String get networkError_notFound => 'The requested resource does not exist';

  @override
  String get networkError_conflict =>
      'The request conflicts with the current state';

  @override
  String get networkError_rateLimited => 'Too many requests. Try again later.';

  @override
  String get networkError_serverInternal => 'Internal server error';

  @override
  String get networkError_badGateway => 'Server gateway error';

  @override
  String get networkError_unavailable =>
      'The service is temporarily unavailable';

  @override
  String networkError_requestFailed(int code) {
    return 'Request failed ($code)';
  }

  @override
  String get nav_canvas => 'Canvas';

  @override
  String get nav_localGallery => 'Local Library';

  @override
  String get nav_onlineGallery => 'Online Gallery';

  @override
  String get nav_statistics => 'Statistics';

  @override
  String get nav_randomConfig => 'Random Config';

  @override
  String get nav_dictionary => 'Dictionary';

  @override
  String get nav_discordCommunity => 'Discord Community';

  @override
  String get nav_githubRepo => 'GitHub Repository';

  @override
  String get nav_joinDiscord => 'Join Discord';

  @override
  String get nav_projectRepository => 'Project repository';

  @override
  String get nav_expandSidebar => 'Expand sidebar';

  @override
  String get nav_collapseSidebar => 'Collapse sidebar';

  @override
  String get auth_login => 'Login';

  @override
  String get auth_logout => 'Logout';

  @override
  String get auth_continueWithoutLogin => 'Continue without signing in';

  @override
  String get auth_loginRequiredImageGeneration =>
      'Sign in to generate images with NovelAI.';

  @override
  String get auth_loginRequiredQueueExecution =>
      'Sign in to start the NovelAI generation queue.';

  @override
  String get auth_loginRequiredDirectorTools =>
      'Sign in to use NovelAI Director Tools.';

  @override
  String get auth_loginRequiredNovelAiUpscale =>
      'Sign in to use NovelAI cloud upscale.';

  @override
  String get auth_loginRequiredKritaBridge =>
      'Sign in to generate images from Krita Bridge.';

  @override
  String get auth_loginRequiredVibeEncoding =>
      'Sign in to encode Vibe images with NovelAI.';

  @override
  String get auth_email => 'Email';

  @override
  String get auth_password => 'Password';

  @override
  String get auth_loginButton => 'Sign In';

  @override
  String get auth_loginFailed => 'Login failed';

  @override
  String get auth_loginTip =>
      'Sign in with your NovelAI account\nAll data is stored locally only';

  @override
  String get auth_emailRequired => 'Please enter email';

  @override
  String get auth_emailInvalid => 'Please enter a valid email address';

  @override
  String get auth_passwordRequired => 'Please enter password';

  @override
  String get auth_tokenLoginCompact => 'Token Login';

  @override
  String get auth_tokenLoginRecommended => 'API Token Login (Recommended)';

  @override
  String get auth_credentialsLogin => 'Email & Password';

  @override
  String get auth_credentialsLoginUnavailable =>
      'Email/password login is currently unavailable. Please use Token login.';

  @override
  String get auth_tokenHint => 'Enter your Persistent API Token';

  @override
  String get auth_tokenRequired => 'Please enter token';

  @override
  String get auth_tokenInvalid =>
      'Invalid token format, should start with pst-';

  @override
  String get auth_nicknameOptional => 'Nickname (optional)';

  @override
  String get auth_nicknameHint => 'Set a recognizable name for this account';

  @override
  String get auth_thirdPartyLogin => 'Third-party Site';

  @override
  String get auth_thirdPartyApiSite => 'Third-party API Site';

  @override
  String get auth_imageApiSiteOptional => 'Image API Site (optional)';

  @override
  String get auth_imageApiSiteHint =>
      'Leave empty to use the same third-party API site';

  @override
  String get auth_thirdPartyNicknameHint =>
      'For example: self-hosted site / mirror site';

  @override
  String get auth_thirdPartyTokenHint =>
      'Enter the API token from the third-party site';

  @override
  String get auth_thirdPartyCompatibilityHint =>
      'The third-party site must be compatible with the NovelAI image-generation API; the token will be sent as a Bearer token. Sites without /user/subscription log in without subscription info.';

  @override
  String get auth_thirdPartyStreamingHint =>
      'If the third-party site does not support streaming generation, go to Settings > Generation > Image Output and turn off Streaming preview before generating.';

  @override
  String get anlas_thirdPartyUnavailable =>
      'This site does not provide Anlas balance info';

  @override
  String get auth_thirdPartyApiSiteRequired => 'Enter third-party API site URL';

  @override
  String get auth_validateAndLogin => 'Validate & Login';

  @override
  String get auth_tokenGuide => 'Get Token from NovelAI settings';

  @override
  String get auth_addAccount => 'Add Account';

  @override
  String get auth_tokenNotFound => 'Token not found for this account';

  @override
  String get auth_switchAccount => 'Switch Account';

  @override
  String get auth_currentAccount => 'Current Account';

  @override
  String get auth_selectAccount => 'Select Account';

  @override
  String get auth_manageAccounts => 'Manage Accounts';

  @override
  String get auth_removeSavedAccount => 'Remove Account';

  @override
  String get auth_removeSavedAccountAction => 'Remove';

  @override
  String auth_removeSavedAccountConfirm(Object name) {
    return 'The saved login credentials and avatar for \"$name\" will be removed from this device. Your NovelAI account is not affected, and you can log in again later.';
  }

  @override
  String get auth_removeSessionAccountNotice =>
      'You are currently logged in with this account. You will be logged out first.';

  @override
  String auth_removeSavedAccountSuccess(Object name) {
    return 'Removed \"$name\"';
  }

  @override
  String get auth_removeSavedAccountFailed =>
      'Couldn\'t remove the account. Please try again.';

  @override
  String get auth_removeAvatar => 'Remove Avatar';

  @override
  String get auth_selectFromGallery => 'Select from Gallery';

  @override
  String get auth_quickLogin => 'Quick Login';

  @override
  String get auth_nicknameRequired => 'Please enter nickname';

  @override
  String auth_createdAt(Object date) {
    return 'Created at $date';
  }

  @override
  String get auth_error_networkTimeout => 'Connection timeout';

  @override
  String get auth_error_networkError => 'Network error';

  @override
  String get auth_error_authFailed => 'Authentication failed';

  @override
  String get auth_error_credentialsLoginUnavailable =>
      'Email/password login is currently unavailable';

  @override
  String get auth_error_credentialsLoginUnavailable_hint =>
      'NovelAI now requires a web safety check for email/password login. Please use a Persistent API Token instead.';

  @override
  String get auth_error_endpointIncompatible =>
      'No NAI-compatible API found at this address. Make sure the API address is the site\'s service root URL.';

  @override
  String get auth_error_serverError => 'Server error';

  @override
  String get auth_error_unknown => 'Unknown error';

  @override
  String get auth_autoLogin => 'Auto login';

  @override
  String get auth_forgotPassword => 'Forgot password?';

  @override
  String get auth_passwordTooShort => 'Password must be at least 6 characters';

  @override
  String get auth_loggingIn => 'Logging in...';

  @override
  String get auth_pleaseWait => 'Please wait';

  @override
  String get auth_viewTroubleshootingTips => 'View Troubleshooting Tips';

  @override
  String get auth_troubleshoot_checkConnection_title =>
      'Check Network Connection';

  @override
  String get auth_troubleshoot_checkConnection_desc =>
      'Ensure your device is connected to the internet';

  @override
  String get auth_troubleshoot_retry_title => 'Try Again';

  @override
  String get auth_troubleshoot_retry_desc =>
      'Network issues may be temporary, please retry';

  @override
  String get auth_troubleshoot_proxy_title => 'Check Proxy Settings';

  @override
  String get auth_troubleshoot_proxy_desc =>
      'If using a proxy, verify it\'s configured correctly';

  @override
  String get auth_troubleshoot_firewall_title => 'Check Firewall Settings';

  @override
  String get auth_troubleshoot_firewall_desc =>
      'Ensure your firewall allows connections to NovelAI servers';

  @override
  String get auth_troubleshoot_serverStatus_title => 'Check Server Status';

  @override
  String get auth_troubleshoot_serverStatus_desc =>
      'Visit NovelAI status page or community to check for outages';

  @override
  String get common_paste => 'Paste';

  @override
  String get common_default => 'Default';

  @override
  String get settings_title => 'Settings';

  @override
  String get settings_account => 'Account';

  @override
  String get settings_appearance => 'Appearance';

  @override
  String get settings_font => 'Font';

  @override
  String get settings_language => 'Language';

  @override
  String get settings_languageChinese => '简体中文';

  @override
  String get settings_languageTraditionalChinese => '繁體中文';

  @override
  String get settings_languageEnglish => 'English';

  @override
  String get settings_languageJapanese => '日本語';

  @override
  String get settings_shortcuts => 'Shortcuts';

  @override
  String get settings_generation => 'Generation';

  @override
  String get settings_dataStorage => 'Data & Storage';

  @override
  String get settings_privacySharing => 'Privacy & Sharing';

  @override
  String get settings_integrations => 'Integrations';

  @override
  String get settings_accountDetailsSection => 'Account details';

  @override
  String get settings_appearanceInterfaceSection => 'Interface';

  @override
  String get settings_appearanceWorkflowSection => 'Generation workflow';

  @override
  String get settings_storageImagesSection => 'Images';

  @override
  String get settings_storageLibrariesSection => 'Models and libraries';

  @override
  String get settings_storageCacheSection => 'Cache maintenance';

  @override
  String get settings_networkProxySection => 'Proxy connection';

  @override
  String get settings_shortcutManagementSection => 'Shortcut management';

  @override
  String get settings_aboutApplicationSection => 'Application';

  @override
  String get settings_aboutUpdatesSection => 'Updates';

  @override
  String get settings_aboutResourcesSection => 'Project resources';

  @override
  String get settings_integrationConnectionSection =>
      'Connection and availability';

  @override
  String get settings_generationInputSection => 'Input';

  @override
  String get settings_generationOutputSection => 'Image Output';

  @override
  String get settings_generationContinuousSection => 'Continuous Generation';

  @override
  String get settings_generationFeedbackSection => 'Completion Alert';

  @override
  String get settings_generationStreamPreview => 'Streaming preview';

  @override
  String get settings_generationStreamPreviewSubtitle =>
      'Show intermediate images while generating. Turn this off to wait for the final image instead.';

  @override
  String get settings_generationAllowCancel => 'Allow cancelling generation';

  @override
  String get settings_generationAllowCancelSubtitle =>
      'When on, a running generation can be cancelled, and the next one within 10 seconds waits first. When off, a generation always runs to its end.';

  @override
  String get settings_generationAutoContinue =>
      'Allow automatic continuous generation';

  @override
  String get settings_generationAutoContinueSubtitle =>
      'When on, the queue runs to its end, ×N counts generate one after another, NovelAI batch upscaling keeps going, and failed generations are retried. When off, each click sends one request, the queue and batch upscaling stop after every item until you continue, and failures are not retried.';

  @override
  String get settings_autoContinueConfirmTitle =>
      'Turn on automatic continuous generation?';

  @override
  String get settings_autoContinueConfirmUnlimited =>
      'NovelAI requires a person to start every generation and does not allow looped or batched automatic generation. When this is on, the queue, ×N counts, batch upscaling, and retries keep sending requests without you, which can get your account restricted or banned.\n\nIf you still want it, limit the generation frequency as well so that requests are spaced out. This only reduces bursts of requests; it does not remove the risk.';

  @override
  String settings_autoContinueConfirmLimited(int seconds) {
    return 'NovelAI requires a person to start every generation and does not allow looped or batched automatic generation. When this is on, the queue, ×N counts, batch upscaling, and retries keep sending requests without you, which can get your account restricted or banned.\n\nGeneration frequency is limited: at least $seconds seconds between requests. This only reduces bursts of requests; it does not remove the risk.';
  }

  @override
  String settings_autoContinueConfirmLimitOption(int seconds) {
    return 'Also limit generation frequency (at least $seconds seconds apart)';
  }

  @override
  String get settings_autoContinueConfirmAction => 'Turn on anyway';

  @override
  String get settings_alphaModeTitle => 'Alpha mode for transparent images';

  @override
  String get settings_alphaModeStraight => 'Straight';

  @override
  String get settings_alphaModePremultiplied => 'Premultiplied';

  @override
  String get settings_alphaModeStraightDescription =>
      'Preserve RGB without multiplying by alpha. Best for further editing and the NovelAI website default.';

  @override
  String get settings_alphaModePremultipliedDescription =>
      'Store RGB multiplied by alpha for compositing and rendering pipelines that expect premultiplied input.';

  @override
  String get settings_promptAssistant => 'Prompt Assistant';

  @override
  String get settings_comfyUiDesktopOnly => 'Available on desktop only';

  @override
  String get settings_defaultPreset => 'Default';

  @override
  String get settings_selectFont => 'Select Font';

  @override
  String get settings_selectLanguage => 'Select Language';

  @override
  String settings_loadFailed(Object error) {
    return 'Load failed: $error';
  }

  @override
  String get settings_imageSavePath => 'Image Save Location';

  @override
  String get settings_autoSave => 'Auto Save';

  @override
  String get settings_autoSaveSubtitle =>
      'Automatically save images after generation';

  @override
  String get settings_syncToSystemGallery => 'Sync to photo gallery';

  @override
  String get settings_syncToSystemGallerySubtitle =>
      'When off, images are saved only to the app gallery and won\'t appear in your photo gallery. Images already synced are not affected.';

  @override
  String get settings_saveNaming => 'Folders & File Names';

  @override
  String settings_saveNamingSubtitle(Object example) {
    return 'Example: $example';
  }

  @override
  String get settings_saveNamingFolderSection => 'Subfolder';

  @override
  String get settings_saveNamingFileNameSection => 'File Name';

  @override
  String get settings_saveNamingFolderByDate => 'By date';

  @override
  String get settings_saveNamingFolderByMonth => 'By month';

  @override
  String get settings_saveNamingFolderByYearMonth => 'By year, then month';

  @override
  String get settings_saveNamingFolderNone => 'No subfolder';

  @override
  String get settings_saveNamingFolderNoneExample =>
      'Saved directly in the image save location';

  @override
  String get settings_saveNamingFileTimeSeed => 'Time + seed';

  @override
  String get settings_saveNamingFileDateTimeSeed => 'Date and time + seed';

  @override
  String get settings_saveNamingFilePromptSeed => 'Prompt + seed';

  @override
  String get settings_saveNamingCustom => 'Custom';

  @override
  String get settings_saveNamingFolderTemplate => 'Subfolder template';

  @override
  String get settings_saveNamingFolderTemplateHelper =>
      'Separate nested folders with /. Leave empty to save without a subfolder.';

  @override
  String get settings_saveNamingFileNameTemplate => 'File name template';

  @override
  String get settings_saveNamingFileNameTemplateHelper =>
      'The .png extension is added automatically.';

  @override
  String get settings_saveNamingFileNameEmpty =>
      'File name template can\'t be empty';

  @override
  String get settings_saveNamingInsertField => 'Insert field';

  @override
  String get settings_saveNamingPreview => 'Preview';

  @override
  String get settings_saveNamingPreviewLatest =>
      'Based on your latest generated image';

  @override
  String get settings_saveNamingPreviewSample => 'Based on sample data';

  @override
  String get settings_saveNamingOmitsDateHint =>
      'The path has no date, so images from different days end up together. Add a date to the subfolder or file name if you need to tell days apart.';

  @override
  String get settings_saveNamingAppliesToNewHint =>
      'Applies to images saved from now on. Existing files are not renamed or moved.';

  @override
  String get settings_saveNamingRestoreDefaults => 'Restore defaults';

  @override
  String get settings_saveNamingSyntaxHelp => 'Template syntax';

  @override
  String get settings_saveNamingSyntaxIntro =>
      'Insert image details with fields. Filters run from left to right; when a field is empty, its pre and suf are skipped too. Type two opening braces for a literal one.';

  @override
  String get settings_saveNamingSyntaxFields => 'Fields';

  @override
  String get settings_saveNamingSyntaxFilters => 'Filters';

  @override
  String get settings_saveNamingSyntaxCharacterFilters =>
      'Character filters (characters only, before other filters)';

  @override
  String get settings_saveNamingSyntaxExamples => 'Examples';

  @override
  String get settings_saveNamingFieldPrompt =>
      'Prompt (first 80 characters unless a length filter is used)';

  @override
  String get settings_saveNamingFieldSeed => 'Seed';

  @override
  String get settings_saveNamingFieldDate => 'Generation date, e.g. 2026-10-12';

  @override
  String get settings_saveNamingFieldTime => 'Generation time, e.g. 14-30-05';

  @override
  String get settings_saveNamingFieldYear => 'Year, e.g. 2026';

  @override
  String get settings_saveNamingFieldMonth => 'Month, e.g. 10';

  @override
  String get settings_saveNamingFieldDay => 'Day, e.g. 12';

  @override
  String get settings_saveNamingFieldModel => 'Model ID';

  @override
  String get settings_saveNamingFieldModelName => 'Model name';

  @override
  String get settings_saveNamingFieldResolution => 'Resolution, e.g. 832x1216';

  @override
  String get settings_saveNamingFieldWidth => 'Width';

  @override
  String get settings_saveNamingFieldHeight => 'Height';

  @override
  String get settings_saveNamingFieldIndex =>
      'Position within one save, starting at 1';

  @override
  String get settings_saveNamingFieldId => 'Image ID';

  @override
  String get settings_saveNamingFieldType =>
      'Generation method: inpaint, image2image or vibe-transfer; empty for text-to-image';

  @override
  String get settings_saveNamingFieldCharacters =>
      'Character names, first 3 joined with +';

  @override
  String get settings_saveNamingFilterFirst => 'Keep the first N characters';

  @override
  String get settings_saveNamingFilterLast => 'Keep the last N characters';

  @override
  String get settings_saveNamingFilterWords =>
      'Keep the first N words; a negative number keeps the last ones';

  @override
  String get settings_saveNamingFilterTags =>
      'Keep the first N comma-separated tags; a negative number keeps the last ones';

  @override
  String get settings_saveNamingFilterPre => 'Add X before a non-empty value';

  @override
  String get settings_saveNamingFilterSuf => 'Add X after a non-empty value';

  @override
  String get settings_saveNamingFilterPad =>
      'Pad numbers with leading zeros to N digits';

  @override
  String get settings_saveNamingFilterLower => 'Lowercase';

  @override
  String get settings_saveNamingFilterUpper => 'Uppercase';

  @override
  String get settings_saveNamingFilterMax =>
      'Use up to N characters (default 3)';

  @override
  String get settings_saveNamingFilterAt => 'Use only character N';

  @override
  String get settings_saveNamingFilterEach =>
      'Keep the first N characters of each name';

  @override
  String get settings_saveNamingFilterJoin => 'Join names with X (default +)';

  @override
  String get settings_saveNamingFilterFull =>
      'Use full character prompts instead of names';

  @override
  String settings_saveNamingErrorUnclosedBrace(int position) {
    return 'Unclosed opening brace at character $position';
  }

  @override
  String settings_saveNamingErrorUnknownField(Object name) {
    return 'Unknown field \"$name\"';
  }

  @override
  String settings_saveNamingErrorUnknownFilter(Object name) {
    return 'Unknown filter \"$name\"';
  }

  @override
  String settings_saveNamingErrorFilterOnlyForCharacters(Object name) {
    return 'Filter \"$name\" only works with characters';
  }

  @override
  String settings_saveNamingErrorCharacterFilterOrder(Object name) {
    return 'Filter \"$name\" must come before filters like first or pre';
  }

  @override
  String settings_saveNamingErrorFilterTakesNoValue(Object name) {
    return 'Filter \"$name\" doesn\'t take a value';
  }

  @override
  String settings_saveNamingErrorFilterNeedsValue(Object name) {
    return 'Filter \"$name\" needs a value, e.g. $name:-';
  }

  @override
  String settings_saveNamingErrorFilterNeedsPositiveNumber(Object name) {
    return 'Filter \"$name\" needs a positive whole number';
  }

  @override
  String settings_saveNamingErrorFilterNeedsNonZeroNumber(Object name) {
    return 'Filter \"$name\" needs a non-zero whole number';
  }

  @override
  String get settings_about => 'About';

  @override
  String settings_version(Object version) {
    return 'Version $version';
  }

  @override
  String get settings_openSource => 'Open Source';

  @override
  String get settings_openSourceSubtitle =>
      'View source code and documentation';

  @override
  String get settings_fileLogging => 'Record application logs';

  @override
  String get settings_fileLoggingSubtitle =>
      'Off by default; enable only for troubleshooting. When enabled, logs are written to Documents/NAI_Launcher/logs. When disabled, log files are no longer created or written.';

  @override
  String get settings_exportDiagnosticLogs => 'Export diagnostic logs';

  @override
  String get settings_exportDiagnosticLogsSubtitle =>
      'Export recent logs and basic device details. Credentials and local paths are hidden automatically.';

  @override
  String get settings_exportDiagnosticLogsInProgress =>
      'Exporting diagnostic logs';

  @override
  String get settings_exportDiagnosticLogsSuccess => 'Diagnostic logs exported';

  @override
  String get settings_exportDiagnosticLogsEmpty =>
      'No logs to export. Enable logging and reproduce the issue first.';

  @override
  String get settings_exportDiagnosticLogsFailed =>
      'Could not export diagnostic logs. Try again.';

  @override
  String get settings_pathReset => 'Reset to default location';

  @override
  String get settings_pathSaved => 'Save location updated';

  @override
  String get settings_selectFolder => 'Select Save Folder';

  @override
  String get settings_vibeLibraryPath => 'Vibe Library Path';

  @override
  String get settings_hiveStoragePath => 'Data Storage Path';

  @override
  String get settings_selectVibeLibraryFolder => 'Select Vibe Library Folder';

  @override
  String get settings_selectHiveFolder => 'Select Data Storage Folder';

  @override
  String get settings_pathSavedRestartRequired =>
      'Path updated, restart to apply changes';

  @override
  String get settings_accountType => 'Account Type';

  @override
  String get settings_thirdPartyApiAccount => 'Third-party Site API';

  @override
  String get settings_apiSite => 'API Site';

  @override
  String get settings_notLoggedIn => 'Log in to set avatar and nickname';

  @override
  String get settings_goToLogin => 'Go to Login';

  @override
  String get settings_tapToChangeAvatar => 'Tap to change avatar';

  @override
  String get settings_changeAvatar => 'Change Avatar';

  @override
  String get settings_removeAvatar => 'Remove Avatar';

  @override
  String get settings_accountEmail => 'Account Email';

  @override
  String get settings_emailAccount => 'Email Account';

  @override
  String get settings_tokenAccount => 'Token Account';

  @override
  String get settings_setAsDefault => 'Set as Default';

  @override
  String get settings_defaultAccount => 'Default';

  @override
  String get settings_editNickname => 'Edit Nickname';

  @override
  String get settings_nickname => 'Nickname';

  @override
  String get settings_nicknameHint => 'Enter 2-32 characters';

  @override
  String get settings_nicknameEmpty => 'Please enter a nickname';

  @override
  String settings_nicknameTooLong(int maxLength) {
    return 'Nickname cannot exceed $maxLength characters';
  }

  @override
  String get settings_nicknameUpdated => 'Nickname updated';

  @override
  String get settings_avatarUpdated => 'Avatar updated';

  @override
  String get settings_avatarRemoved => 'Avatar removed';

  @override
  String get settings_setAsDefaultSuccess => 'Set as default account';

  @override
  String get generation_gestureEditPrompt => 'Swipe down to edit prompt';

  @override
  String get generation_gestureOpenAgent => 'Swipe up to open AI assistant';

  @override
  String generation_promptOverviewCharacters(Object count) {
    return '$count chars';
  }

  @override
  String get generation_generate => 'Generate';

  @override
  String generation_cooldownRemaining(Object seconds) {
    return 'Wait ${seconds}s';
  }

  @override
  String generation_cancelWaiting(int seconds) {
    return 'Cancel (waiting ${seconds}s)';
  }

  @override
  String get generation_autoContinueOffHint =>
      'Automatic continuous generation is off, so each click sends one request. You can turn it on in Settings > Generation.';

  @override
  String get generation_generating => 'Generating...';

  @override
  String get generation_cancelGeneration => 'Cancel Generation';

  @override
  String get generation_skipCurrentBatch => 'Skip Current Batch';

  @override
  String get generation_pleaseInputPrompt => 'Please enter prompt';

  @override
  String get generation_emptyPromptHint => 'Enter prompt and click generate';

  @override
  String get generation_imageWillShowHere => 'Image will be displayed here';

  @override
  String get generation_generationFailed => 'Generation failed';

  @override
  String get generation_streamingUnsupported =>
      'This site does not support streaming generation';

  @override
  String get generation_streamingUnsupportedHint =>
      'Go to Settings > Generation > Image Output, turn off Streaming preview, and try again.';

  @override
  String generation_progress(Object progress) {
    return 'Generating... $progress%';
  }

  @override
  String get generation_params => 'Parameters';

  @override
  String get generation_paramsSettings => 'Parameter Settings';

  @override
  String get generation_history => 'History';

  @override
  String get generation_historyRecord => 'History Records';

  @override
  String get agentChat_tab => 'Chat';

  @override
  String get agentChat_popOutFloating => 'Pop out as floating window';

  @override
  String get agentChat_dockToSidePanel => 'Dock to side panel';

  @override
  String get agentChat_hideFloating => 'Hide floating window';

  @override
  String get agentChat_resizeDockSplit => 'Resize chat and history';

  @override
  String get nav_agent => 'Agent';

  @override
  String get agentChat_inputHint => 'Message the AI agent…';

  @override
  String get agentChat_inputHintWithSlash =>
      'Message the AI agent, / for skills…';

  @override
  String get agentChat_slashMenu => 'Skills and session commands';

  @override
  String get agentChat_slashSkills => 'Skills';

  @override
  String get agentChat_slashSession => 'Session';

  @override
  String get agentChat_addAttachment => 'Add attachment or reference';

  @override
  String get agentChat_photoLibrary => 'Photos';

  @override
  String get agentChat_currentCanvas => 'Current canvas';

  @override
  String get agentChat_referenceGallery => 'Reference gallery';

  @override
  String get agentChat_resourceLibrary => 'Resource library';

  @override
  String get agentChat_generationHistory => 'Generation history';

  @override
  String get agentChat_localGallery => 'Local gallery';

  @override
  String get agentChat_tagLibrary => 'Tag library';

  @override
  String get agentChat_vibeLibrary => 'Vibe library';

  @override
  String get agentChat_preciseRefLibrary => 'Precise reference library';

  @override
  String get agentChat_generatedImage => 'Generated image';

  @override
  String get agentChat_reference => 'Reference';

  @override
  String get agentChat_noResources => 'No resources are available here yet.';

  @override
  String agentChat_imageTooLarge(String fileName, int maxSizeMB) {
    return '$fileName is larger than $maxSizeMB MB.';
  }

  @override
  String get agentChat_enableWebAccess => 'Enable web access';

  @override
  String get agentChat_disableWebAccess => 'Disable web access';

  @override
  String get agentChat_webAccessLabel => 'Web access';

  @override
  String get agentChat_contextUsageLabel => 'Context';

  @override
  String agentChat_unsupportedImageFormat(Object fileName) {
    return 'Unsupported image format: $fileName';
  }

  @override
  String get agentChat_dropHint => 'Drop to add to the chat';

  @override
  String get agentChat_newChat => 'New chat';

  @override
  String get agentChat_searchSessions => 'Search chats';

  @override
  String get agentChat_send => 'Send';

  @override
  String get agentChat_sendEmptyHint =>
      'Enter a message or add an image to send';

  @override
  String get agentChat_sendUnavailableHint =>
      'The AI assistant is not ready to send yet';

  @override
  String get agentChat_stop => 'Stop';

  @override
  String get agentChat_queued => 'Queued';

  @override
  String get agentChat_queueSteering => 'Steer current work';

  @override
  String get agentChat_queueFollowUp => 'Continue after current task';

  @override
  String get agentChat_thinking => 'Thinking…';

  @override
  String get agentChat_toolRunning => 'Running tool';

  @override
  String get agentChat_reasoning => 'Reasoning';

  @override
  String get agentChat_reasoningLevel => 'Reasoning effort';

  @override
  String get agentChat_reasoningOff => 'Off';

  @override
  String get agentChat_reasoningMinimal => 'Minimal';

  @override
  String get agentChat_reasoningLow => 'Low';

  @override
  String get agentChat_reasoningMedium => 'Medium';

  @override
  String get agentChat_reasoningHigh => 'High';

  @override
  String get agentChat_reasoningXHigh => 'Extra high';

  @override
  String get agentChat_reasoningMax => 'Maximum';

  @override
  String get agentChat_jumpToLatest => 'Jump to latest';

  @override
  String agentChat_toolGroupCount(int count) {
    return 'Ran $count actions';
  }

  @override
  String get agentChat_working => 'Working';

  @override
  String agentChat_workingFor(String duration) {
    return 'Working for $duration';
  }

  @override
  String get agentChat_worked => 'Worked';

  @override
  String agentChat_workedFor(String duration) {
    return 'Worked for $duration';
  }

  @override
  String agentChat_workItemCount(int count) {
    return '$count items';
  }

  @override
  String agentChat_ranCommands(int count) {
    return 'Ran $count commands';
  }

  @override
  String agentChat_exploredItems(int count) {
    return 'Explored $count sources';
  }

  @override
  String agentChat_earlierMessages(int count) {
    return '$count earlier messages';
  }

  @override
  String get agentChat_loadEarlierMessages => 'Earlier messages';

  @override
  String agentChat_turnNavigation(int number, String preview) {
    return 'Turn $number: $preview';
  }

  @override
  String get agentChat_phasePreparing => 'Preparing';

  @override
  String get agentChat_phaseResponding => 'Responding';

  @override
  String get agentChat_phaseAwaitingApproval => 'Awaiting approval';

  @override
  String get agentChat_phaseStopping => 'Stopping';

  @override
  String get agentChat_contextUnavailable => 'Context usage unavailable';

  @override
  String get agentChat_toolGenerateImage => 'Generate image';

  @override
  String get agentChat_toolQueueImageTask => 'Queue image task';

  @override
  String get agentChat_toolInterrogateImage => 'Analyze image prompt';

  @override
  String get agentChat_toolRecentImages => 'View recent images';

  @override
  String get agentChat_toolInspectImages => 'Inspect images';

  @override
  String get agentChat_toolDisplayImages => 'Display images';

  @override
  String get agentChat_toolResult => 'Result';

  @override
  String get agentChat_toolGenerationStatus => 'Check generation status';

  @override
  String get agentChat_toolGetGenerationSettings => 'View generation settings';

  @override
  String get agentChat_toolUpdateGenerationSettings =>
      'Update generation settings';

  @override
  String get agentChat_toolGetGenerationSourceImage =>
      'View Image2Image source';

  @override
  String get agentChat_toolSetGenerationSourceImage =>
      'Load Image2Image source';

  @override
  String get agentChat_toolClearGenerationSourceImage =>
      'Clear Image2Image source';

  @override
  String get agentChat_toolUpdateGenerationSourceSettings =>
      'Adjust Image2Image strength';

  @override
  String get agentChat_toolPromptState => 'View prompt state';

  @override
  String get agentChat_toolSetPositivePrompt => 'Set positive prompt';

  @override
  String get agentChat_toolSetNegativePrompt => 'Set negative prompt';

  @override
  String get agentChat_toolAddCharacter => 'Add character';

  @override
  String get agentChat_toolUpdateCharacter => 'Update character';

  @override
  String get agentChat_toolRemoveCharacter => 'Remove character';

  @override
  String get agentChat_toolReadSkill => 'Read skill';

  @override
  String get agentChat_toolReadSkillResource => 'Read skill resource';

  @override
  String get agentChat_toolSkillDiagnostics => 'View skill diagnostics';

  @override
  String get agentChat_toolReloadSkills => 'Reload skills';

  @override
  String get agentChat_toolSearchTags => 'Search tags';

  @override
  String get agentChat_toolReadFile => 'Read file';

  @override
  String get agentChat_toolWebSearch => 'Search web';

  @override
  String get agentChat_toolWebRead => 'Read web page';

  @override
  String get agentChat_toolApplication => 'Update application data';

  @override
  String get agentChat_toolGallery => 'Use gallery';

  @override
  String get agentChat_toolReferenceLibrary => 'Use reference library';

  @override
  String get agentChat_toolPrepareGeneration => 'Prepare generation';

  @override
  String get agentChat_toolInspectGeneration => 'Inspect generation draft';

  @override
  String get agentChat_toolUpdateGeneration => 'Update generation draft';

  @override
  String get agentChat_toolCancelGeneration => 'Cancel generation draft';

  @override
  String get agentChat_toolSubmitGeneration => 'Submit generation';

  @override
  String get agentChat_toolUpscaleImage => 'Upscale image';

  @override
  String get agentChat_toolCreateInpaint => 'Create manual inpaint draft';

  @override
  String get agentChat_toolListInpaint => 'List manual inpaint drafts';

  @override
  String get agentChat_toolInspectInpaint => 'Inspect manual inpaint draft';

  @override
  String get agentChat_toolCancelInpaint => 'Cancel manual inpaint draft';

  @override
  String get agentChat_toolReeditInpaint => 'Re-edit manual inpaint draft';

  @override
  String get agentChat_toolSubmitInpaint => 'Submit manual inpaint draft';

  @override
  String get agentChat_toolCreateInpaintMask => 'Create inpaint mask';

  @override
  String get agentChat_toolExpandInpaintCanvas => 'Expand canvas';

  @override
  String get agentChat_toolLoadInpaintPanel => 'Load inpaint draft into panel';

  @override
  String get agentChat_manualInpaintTitle => 'Manual inpaint';

  @override
  String get agentChat_manualInpaintComplete => 'Complete and return to Agent';

  @override
  String get agentChat_resourceUnavailable => 'Unavailable';

  @override
  String get agentChat_addResource => 'Send to Agent';

  @override
  String get agentChat_resourceAdded => 'Added to the Agent composer';

  @override
  String agentChat_addResourceFailed(String error) {
    return 'Failed to add reference: $error';
  }

  @override
  String agentChat_approvalEstimatedAnlas(int cost) {
    return 'Estimated cost: $cost Anlas';
  }

  @override
  String agentChat_approvalFileTarget(String path) {
    return 'Will write file: $path';
  }

  @override
  String get agentChat_needSetup =>
      'No chat model configured. Add a provider with tool-calling support in Settings first.';

  @override
  String get agentChat_heroTitle => 'What would you like to do today?';

  @override
  String get agentChat_heroSubtitle =>
      'Prepare character prompts, organize ideas, or fine-tune settings.';

  @override
  String get agentChat_moreActions => 'More actions';

  @override
  String get agentChat_compact => 'Compact context';

  @override
  String get agentChat_compacting => 'Compacting context…';

  @override
  String agentChat_compactDone(String before, String after) {
    return 'Context compacted: $before → $after';
  }

  @override
  String get agentChat_compactNotNeeded =>
      'Context does not need compacting yet';

  @override
  String get agentChat_compactBusy =>
      'Still responding — try compacting afterwards';

  @override
  String get agentChat_compactUnavailable =>
      'Context usage unavailable, cannot compact';

  @override
  String agentChat_compactFailed(String error) {
    return 'Failed to compact context: $error';
  }

  @override
  String get agentChat_requestFailed => 'Request failed. Please try again.';

  @override
  String get agentChat_errorDetails => 'Error details';

  @override
  String agentChat_autoRetryCountdown(
    int attempt,
    int maxAttempts,
    int seconds,
  ) {
    return 'Retrying ($attempt/$maxAttempts) in ${seconds}s';
  }

  @override
  String agentChat_autoRetryStarting(int attempt, int maxAttempts) {
    return 'Retrying ($attempt/$maxAttempts)…';
  }

  @override
  String agentChat_autoRetryExhausted(int count) {
    return 'Automatic retries: $count';
  }

  @override
  String get agentChat_modelLabel => 'Model';

  @override
  String get agentChat_modelPickerTitle => 'Select model';

  @override
  String get agentChat_searchModels => 'Search models';

  @override
  String get agentChat_searchModelsHint => 'Name, model ID, or provider';

  @override
  String get agentChat_clearModelSearch => 'Clear model search';

  @override
  String get agentChat_noModelResults => 'No models match this search.';

  @override
  String get agentChat_noModel => 'No model';

  @override
  String get agentChat_untitled => 'New chat';

  @override
  String get agentChat_renameHint => 'Session name';

  @override
  String get agentChat_suggestion1 => 'Review current generation settings';

  @override
  String get agentChat_suggestion2 => 'Organize prompts from the gallery';

  @override
  String get agentChat_suggestion3 => 'Help me improve character tags';

  @override
  String get agentChat_permissionMode => 'Agent permissions';

  @override
  String get agentChat_permissionSafe => 'Safe';

  @override
  String get agentChat_permissionSafeDescription =>
      'Only run tools without side effects';

  @override
  String get agentChat_permissionAsk => 'Ask';

  @override
  String get agentChat_permissionAskDescription =>
      'Ask before sensitive actions';

  @override
  String get agentChat_permissionFull => 'Full access';

  @override
  String get agentChat_permissionFullDescription =>
      'Ask only to delete saved data or spend Anlas; allow outside files';

  @override
  String get agentChat_permissionAutopilot => 'Autopilot';

  @override
  String get agentChat_permissionAutopilotDescription =>
      'Spend Anlas without asking; ask only to delete saved data or at the high-cost threshold';

  @override
  String agentChat_approvalTitle(Object toolName) {
    return 'Allow $toolName?';
  }

  @override
  String get agentChat_approvalDescription =>
      'This tool may read local data, change application state, or incur a charge.';

  @override
  String get agentChat_approvalAllow => 'Allow once';

  @override
  String get agentChat_approvalDeny => 'Deny';

  @override
  String mcpApproval_title(Object client) {
    return 'External agent $client is requesting approval';
  }

  @override
  String mcpApproval_expiresIn(Object seconds) {
    return 'Auto-declines in ${seconds}s';
  }

  @override
  String get mcpApproval_unknownClient => 'Unknown client';

  @override
  String get generation_failedStreamSnapshot => 'Failed snapshot';

  @override
  String get generation_failedStreamSnapshotHint =>
      'Generation did not finish; only the last preview frame is kept. It cannot be saved, favorited, or used for image workflows.';

  @override
  String get generation_noHistory => 'No history records';

  @override
  String get generation_clearHistory => 'Clear History';

  @override
  String get generation_clearHistoryConfirm =>
      'Are you sure you want to clear all history records? This action cannot be undone.';

  @override
  String get generation_deleteImageConfirm =>
      'Delete this image from history? This action cannot be undone.';

  @override
  String generation_deleteImageWithFileConfirm(Object fileName) {
    return 'Delete this image from history and permanently delete the file \"$fileName\" from the local gallery? This action cannot be undone.';
  }

  @override
  String generation_deleteImagesConfirm(Object count) {
    return 'Delete the $count selected images from history? This action cannot be undone.';
  }

  @override
  String generation_deleteImagesWithFilesConfirm(
    Object count,
    Object fileCount,
  ) {
    return 'Delete the $count selected images from history and permanently delete $fileCount of their files saved in the local gallery? This action cannot be undone.';
  }

  @override
  String get generation_deleteConfirmSkipForSession =>
      'Don\'t ask again until the app restarts';

  @override
  String generation_deleteImageFilesFailed(Object count, Object error) {
    return 'Removed from history, but $count local files could not be deleted: $error';
  }

  @override
  String get generation_model => 'Model';

  @override
  String get generation_modelMode => 'Mode';

  @override
  String get generation_modelModeAnime => 'Anime';

  @override
  String get generation_modelModeFurry => 'Furry';

  @override
  String get generation_effort => 'Effort';

  @override
  String get generation_effortMedium => 'Medium';

  @override
  String get generation_effortHigh => 'High';

  @override
  String get generation_effortUnavailableHint => 'Not used on Medium effort';

  @override
  String get generation_effortNegativeLocked => 'Not sent on Medium';

  @override
  String generation_effortNegativeLockedHint(Object ucPreset) {
    return 'Medium effort does not send Undesired Content and only uses the \"$ucPreset\" Undesired Content Preset. Your text is kept and applies again on High effort';
  }

  @override
  String generation_opusUsageRemaining(Object percent) {
    return '$percent% of Opus Generations remaining';
  }

  @override
  String generation_opusUsageEstimate(Object count) {
    return 'About $count images left';
  }

  @override
  String generation_opusUsageRefillRate(Object percent, Object count) {
    return 'Currently refills at $percent% per day (~$count images)';
  }

  @override
  String get generation_opusUsageRefillPaused =>
      'Recovery is paused above 100%';

  @override
  String get generation_opusUsageExhausted =>
      'Your Opus allowance is used up. V5 generations will cost Anlas until it refills.';

  @override
  String get generation_opusUsagePoolsTitle => 'Opus Generations remaining';

  @override
  String generation_opusUsageRegularPool(Object percent) {
    return 'Regular: $percent%';
  }

  @override
  String generation_opusUsageExtraPool(Object percent) {
    return 'Extra Usage: +$percent% (does not refill)';
  }

  @override
  String generation_opusUsageCombinedEstimate(Object count) {
    return 'About $count images left across both';
  }

  @override
  String get generation_imageSize => 'Image Size';

  @override
  String get generation_transparentBackground => 'Transparent BG';

  @override
  String generation_e2eUpscaleHint(Object size) {
    return 'Server outputs $size';
  }

  @override
  String get generation_sampler => 'Sampler';

  @override
  String generation_steps(Object steps) {
    return 'Steps: $steps';
  }

  @override
  String get generation_stepsLabel => 'Steps';

  @override
  String generation_cfgScale(Object scale) {
    return 'CFG Scale: $scale';
  }

  @override
  String get generation_cfgScaleLabel => 'CFG Scale';

  @override
  String get generation_seed => 'Seed';

  @override
  String get generation_previewApplySeed =>
      'Use the seed of the displayed image';

  @override
  String get generation_imageComparison => 'Compare';

  @override
  String get generation_imageComparisonHint =>
      'Compare the generated image with its source image';

  @override
  String get generation_imageComparisonDivider => 'Image comparison divider';

  @override
  String get generation_transparencyBackgroundTitle =>
      'Transparency Background';

  @override
  String get generation_transparencyChecker => 'Theme Checkerboard';

  @override
  String get generation_transparencyCheckerLight => 'Light Checkerboard';

  @override
  String get generation_transparencyCheckerDark => 'Dark Checkerboard';

  @override
  String get generation_transparencyNone => 'None';

  @override
  String get generation_transparencyBlack => 'Black';

  @override
  String get generation_transparencyWhite => 'White';

  @override
  String get generation_transparencyGray => 'Gray';

  @override
  String get generation_transparencyRed => 'Red';

  @override
  String get generation_transparencyGreen => 'Green';

  @override
  String get generation_transparencyBlue => 'Blue';

  @override
  String get generation_transparencyCustom => 'Custom Color';

  @override
  String get generation_seedRandom => 'Random';

  @override
  String get generation_seedLock => 'Lock Seed';

  @override
  String get generation_seedUnlock => 'Unlock Seed';

  @override
  String get generation_advancedOptions => 'Advanced Options';

  @override
  String get generation_smea => 'SMEA';

  @override
  String get generation_smeaSubtitle =>
      'Improve generation quality for large images';

  @override
  String get generation_smeaDyn => 'SMEA DYN';

  @override
  String get generation_smeaDescription =>
      'High resolution samplers will automatically be used above a certain image size';

  @override
  String generation_cfgRescale(Object value) {
    return 'CFG Rescale: $value';
  }

  @override
  String get generation_cfgRescaleLabel => 'CFG Rescale';

  @override
  String get generation_noiseSchedule => 'Noise Schedule';

  @override
  String get prompt_positive => 'Prompt';

  @override
  String get prompt_negative => 'Undesired Content';

  @override
  String get prompt_positivePrompt => 'Prompt';

  @override
  String get prompt_negativePrompt => 'Undesired Content';

  @override
  String get prompt_mainPositive => 'Main Prompt';

  @override
  String get prompt_mainNegative => 'Main Prompt (Undesired Content)';

  @override
  String get prompt_characterPrompts => 'Multi-Character Prompts';

  @override
  String get prompt_finalPrompt => 'Final Effective Prompt';

  @override
  String get prompt_finalNegative => 'Final Effective Undesired Content';

  @override
  String get prompt_composition => 'Prompt Composition';

  @override
  String get prompt_expandFull => 'Expand full text';

  @override
  String get prompt_collapseFull => 'Collapse full text';

  @override
  String prompt_importedCharacters(int count) {
    return 'Imported $count character(s)';
  }

  @override
  String get prompt_characterPromptReplaced => 'Replaced character prompts';

  @override
  String prompt_characterPromptAppended(Object count) {
    return 'Appended character prompts ($count character(s))';
  }

  @override
  String prompt_smartDecomposedWithCharacters(Object count) {
    return 'Decomposed into main prompt + $count character(s)';
  }

  @override
  String get prompt_appliedToMainPrompt => 'Applied to main prompt';

  @override
  String get prompt_resizeHeight =>
      'Drag to resize the editor; double-click or press Home to restore automatic height';

  @override
  String get prompt_inputPrompt => 'Describe the image you want to create';

  @override
  String get prompt_describeImage =>
      'Describe the image you want to generate...';

  @override
  String get prompt_describeImageWithHint =>
      'Enter prompt to describe image, type < to reference library, supports tag autocomplete';

  @override
  String get prompt_searchHint => 'Search prompt';

  @override
  String prompt_searchMatchCount(Object current, Object total) {
    return '$current / $total';
  }

  @override
  String get prompt_searchPrevious => 'Previous match';

  @override
  String get prompt_searchNext => 'Next match';

  @override
  String get prompt_searchClose => 'Close search';

  @override
  String get prompt_replaceHint => 'Replace with';

  @override
  String get prompt_replaceToggle => 'Toggle replace';

  @override
  String get prompt_replaceCurrent => 'Replace current match (Enter)';

  @override
  String get prompt_replaceAll => 'Replace all (Ctrl+Enter)';

  @override
  String prompt_replaceAllDone(Object count) {
    return 'Replaced $count matches';
  }

  @override
  String get promptAssistant_needPrompt =>
      'Enter a prompt before using the assistant';

  @override
  String promptAssistant_requestFailed(Object error) {
    return 'Assistant request failed: $error';
  }

  @override
  String get promptAssistant_enableAssistant => 'Enable Prompt Assistant';

  @override
  String get promptAssistant_desktopOverlay => 'Desktop bottom-right overlay';

  @override
  String get kritaBridge_busyGenerating =>
      'Krita Bridge is generating. Wait for the current task to finish.';

  @override
  String get prompt_negativeFixedTagPrefix =>
      'Undesired Content Fixed Tag Prefix';

  @override
  String get prompt_negativeFixedTagSuffix =>
      'Undesired Content Fixed Tag Suffix';

  @override
  String get prompt_unwantedContent =>
      'Content you don\'t want in the image...';

  @override
  String get prompt_smartAutocomplete => 'Smart Autocomplete';

  @override
  String get prompt_smartAutocompleteSubtitle =>
      'Show tag suggestions while typing';

  @override
  String get prompt_autoFormat => 'Auto Format';

  @override
  String get prompt_autoFormatSubtitle =>
      'Normalize commas and tag spacing by your preference; keeps line breaks and quoted text';

  @override
  String get prompt_replaceUnderscores => 'Use Spaces Instead of Underscores';

  @override
  String get prompt_replaceUnderscoresSubtitle =>
      'Shared by autocomplete and auto format; kaomoji keep their underscores';

  @override
  String get prompt_highlightEmphasis => 'Highlight Emphasis';

  @override
  String get prompt_highlightEmphasisSubtitle =>
      'Highlight brackets and weight syntax';

  @override
  String get prompt_sdSyntaxAutoConvert => 'SD Syntax Auto Convert';

  @override
  String get prompt_sdSyntaxAutoConvertSubtitle =>
      'Convert SD weight syntax to NAI format on blur';

  @override
  String get prompt_separateNumericWeightClosing => 'Space After Numeric Tags';

  @override
  String get prompt_separateNumericWeightClosingSubtitle =>
      'Add a space before :: so year_2025:: is not read as a new weight';

  @override
  String get prompt_resolveAliasOnCopy => 'Expand Library On Copy';

  @override
  String get prompt_resolveAliasOnCopySubtitle =>
      'Replace <library name> with its content when copying or cutting';

  @override
  String get prompt_detectMultiCharacterOnPaste => 'Detect Characters On Paste';

  @override
  String get prompt_detectMultiCharacterOnPasteSubtitle =>
      'Offer to import characters when pasting | or COUPLE multi-character syntax';

  @override
  String get prompt_cooccurrenceRecommendation =>
      'Co-occurrence Tag Recommendation';

  @override
  String get prompt_cooccurrenceRecommendationSubtitle =>
      'Suggest after accepting a tag; Ctrl+Shift+Space or Ctrl+click also opens related tags';

  @override
  String get prompt_regexRulesManage => 'Regex Replace Rules...';

  @override
  String prompt_regexRulesCount(int count) {
    return '$count rule(s) configured';
  }

  @override
  String prompt_regexReplaceApplied(int count) {
    return 'Regex replace: $count rule(s)';
  }

  @override
  String prompt_regexInvalidRules(Object names) {
    return 'Skipped invalid regex rule(s): $names';
  }

  @override
  String get regexRules_title => 'Regex Replace Rules';

  @override
  String get regexRules_hint =>
      'Rules run in order on the whole prompt, before SD conversion and auto format. Use \$1, \$2 in the replacement to reference capture groups.';

  @override
  String get regexRules_empty => 'No rules yet. Create one below.';

  @override
  String get regexRules_add => 'New Rule';

  @override
  String get regexRules_unnamed => 'Untitled rule';

  @override
  String get regexRules_invalidBadge => 'Invalid';

  @override
  String get regexRules_deleteConfirmTitle => 'Delete rule';

  @override
  String regexRules_deleteConfirmMessage(Object name) {
    return 'Delete \"$name\"? This cannot be undone.';
  }

  @override
  String get regexRules_newTitle => 'New Rule';

  @override
  String get regexRules_editTitle => 'Edit Rule';

  @override
  String get regexRules_nameLabel => 'Rule name (optional)';

  @override
  String get regexRules_nameHint => 'e.g. Normalize hair color';

  @override
  String get regexRules_patternLabel => 'Match (regular expression)';

  @override
  String get regexRules_patternHint => 'e.g. \\bblue[ _]hair\\b';

  @override
  String get regexRules_replacementLabel => 'Replace with';

  @override
  String get regexRules_replacementHint => 'e.g. aqua hair';

  @override
  String get regexRules_caseSensitive => 'Case sensitive';

  @override
  String get regexRules_patternRequired => 'The match pattern cannot be empty';

  @override
  String regexRules_patternInvalid(Object error) {
    return 'Invalid regular expression: $error';
  }

  @override
  String get regexRules_testTitle => 'Test';

  @override
  String get regexRules_testInputHint => 'Paste a prompt to preview the result';

  @override
  String get regexRules_testNoChange => 'No change';

  @override
  String get regexRules_testNoRules => 'No enabled rules';

  @override
  String get prompt_formatted => 'Formatted';

  @override
  String get prompt_numericWeightClosingSeparated => 'Weight closings spaced';

  @override
  String get image_save => 'Save';

  @override
  String get image_copy => 'Copy';

  @override
  String get image_upscale => 'Upscale';

  @override
  String get image_saveToLibrary => 'Save to Library';

  @override
  String image_imageSaved(Object path) {
    return 'Image saved to: $path';
  }

  @override
  String image_saveFailed(Object error) {
    return 'Save failed: $error';
  }

  @override
  String get image_copiedToClipboard => 'Copied to clipboard';

  @override
  String image_copyFailed(Object error) {
    return 'Copy failed: $error';
  }

  @override
  String get config_newPreset => 'New Preset';

  @override
  String get config_deletePreset => 'Delete Preset';

  @override
  String get img2img_title => 'Image2Image';

  @override
  String get img2img_enabled => 'Enabled';

  @override
  String get img2img_sourceImage => 'Source Image';

  @override
  String get img2img_strength => 'Strength';

  @override
  String get img2img_strengthHint =>
      'Higher values create greater difference from original';

  @override
  String get img2img_noise => 'Noise';

  @override
  String get img2img_noiseHint => 'Add extra noise for more variation';

  @override
  String get img2img_clearSettings => 'Clear Image2Image Settings';

  @override
  String get img2img_changeImage => 'Change Image';

  @override
  String get img2img_removeImage => 'Remove Image';

  @override
  String img2img_selectFailed(Object error) {
    return 'Failed to select image: $error';
  }

  @override
  String get img2img_editImage => 'Edit Image';

  @override
  String get img2img_editApplied =>
      'The edited image is now the new source image';

  @override
  String get img2img_uploadImage => 'Upload Image';

  @override
  String get img2img_drawSketch => 'Draw Sketch';

  @override
  String get img2img_inpaint => 'Inpaint';

  @override
  String get img2img_inpaintStrength => 'Inpaint Strength';

  @override
  String get img2img_inpaintStrengthHint =>
      'Higher values make the masked area diverge more from the current source image';

  @override
  String get img2img_inpaintPendingHint =>
      'Click Inpaint to open the canvas, mark the region you want to repaint with brush, eraser, or selection tools, then return here and use the main generate button.';

  @override
  String get img2img_inpaintReadyHint =>
      'Mask loaded. The next generation will repaint only the masked area.';

  @override
  String get img2img_inpaintMaskReady => 'Inpaint mask is ready';

  @override
  String get img2img_generateVariations => 'Generate Variations';

  @override
  String get img2img_directorTools => 'Director Tools';

  @override
  String get img2img_directorToolsHint =>
      'Send the current source image through a Director Tool. When the result is ready, you can apply it back as the new source image.';

  @override
  String get img2img_directorPrompt => 'Extra Prompt';

  @override
  String get img2img_directorPromptHint =>
      'Optional. Describe the effect you want';

  @override
  String img2img_directorRun(Object tool) {
    return 'Run $tool';
  }

  @override
  String get img2img_directorRunning => 'Processing...';

  @override
  String get img2img_directorConfirmTitle => 'Confirm Anlas usage';

  @override
  String img2img_directorConfirmContent(Object tool, int cost) {
    return 'Running $tool is estimated to cost $cost Anlas. Do you want to continue?';
  }

  @override
  String get img2img_directorResult => 'Result';

  @override
  String img2img_directorResultReady(Object tool) {
    return '$tool completed';
  }

  @override
  String img2img_directorResultSaveFailed(Object tool) {
    return '$tool completed, but the result could not be saved';
  }

  @override
  String img2img_directorResultSelectedSaveFailed(
    Object tool,
    int failed,
    int total,
  ) {
    return '$tool completed, but the selected result could not be saved ($failed of $total failed)';
  }

  @override
  String img2img_directorResultPartiallySaved(
    Object tool,
    int failed,
    int total,
  ) {
    return '$tool completed, but $failed of $total results could not be saved';
  }

  @override
  String get img2img_directorApplied =>
      'Applied the Director Tool result as the new source image';

  @override
  String get img2img_directorResultMasked => 'Masked';

  @override
  String get img2img_directorResultGenerated => 'Generated';

  @override
  String get img2img_directorResultBlend => 'Blend';

  @override
  String img2img_directorResultNumbered(int index) {
    return 'Result $index';
  }

  @override
  String img2img_directorResultWithVariant(String result, String variant) {
    return '$result · $variant';
  }

  @override
  String get img2img_directorDefry => 'Defry';

  @override
  String get img2img_directorDefryHint =>
      'Reduce noise or over-saturation in the result (0 = off, 5 = max)';

  @override
  String get img2img_directorEmotionLevel => 'Emotion Level';

  @override
  String get img2img_directorEmotionLevelHint =>
      'Higher values make the emotion weaker (0 = normal, 5 = weakest)';

  @override
  String get img2img_directorEmotionMood => 'Emotion';

  @override
  String get img2img_directorEmotionNeutral => 'Neutral';

  @override
  String get img2img_directorEmotionHappy => 'Happy';

  @override
  String get img2img_directorEmotionSad => 'Sad';

  @override
  String get img2img_directorEmotionAngry => 'Angry';

  @override
  String get img2img_directorEmotionScared => 'Scared';

  @override
  String get img2img_directorEmotionSurprised => 'Surprised';

  @override
  String get img2img_directorEmotionTired => 'Tired';

  @override
  String get img2img_directorEmotionExcited => 'Excited';

  @override
  String get img2img_directorEmotionNervous => 'Nervous';

  @override
  String get img2img_directorEmotionThinking => 'Thinking';

  @override
  String get img2img_directorEmotionConfused => 'Confused';

  @override
  String get img2img_directorEmotionShy => 'Shy';

  @override
  String get img2img_directorEmotionDisgusted => 'Disgusted';

  @override
  String get img2img_directorEmotionSmug => 'Smug';

  @override
  String get img2img_directorEmotionBored => 'Bored';

  @override
  String get img2img_directorEmotionLaughing => 'Laughing';

  @override
  String get img2img_directorEmotionIrritated => 'Irritated';

  @override
  String get img2img_directorEmotionAroused => 'Aroused';

  @override
  String get img2img_directorEmotionEmbarrassed => 'Embarrassed';

  @override
  String get img2img_directorEmotionWorried => 'Worried';

  @override
  String get img2img_directorEmotionLove => 'Love';

  @override
  String get img2img_directorEmotionDetermined => 'Determined';

  @override
  String get img2img_directorEmotionHurt => 'Hurt';

  @override
  String get img2img_directorEmotionPlayful => 'Playful';

  @override
  String get img2img_directorApplyAsSource => 'Use as Source';

  @override
  String get img2img_directorSourceImage => 'Source Image';

  @override
  String get img2img_variationsStarted => 'Generating variations...';

  @override
  String get img2img_directorRemoveBackground => 'Remove Background';

  @override
  String get img2img_directorLineArt => 'Line Art';

  @override
  String get img2img_directorSketch => 'Sketch';

  @override
  String get img2img_directorColorize => 'Colorize';

  @override
  String get img2img_directorEmotion => 'Fix Emotion';

  @override
  String get img2img_directorDeclutter => 'Declutter';

  @override
  String get img2img_directorPixelSnap => 'Pixel Snap';

  @override
  String get img2img_directorPixelSnapHint =>
      'Runs entirely on your computer. No Anlas, no network. Large images can take a few seconds.';

  @override
  String get img2img_directorPixelSnapPalette => 'Palettize';

  @override
  String get img2img_directorPixelSnapPaletteOff => 'Off';

  @override
  String get img2img_directorPixelSnapPaletteAuto => 'Auto';

  @override
  String get img2img_directorPixelSnapPaletteCustom => 'Custom';

  @override
  String get img2img_directorPixelSnapColors => 'Colors';

  @override
  String get img2img_directorPixelSnapAvoidOverRefining =>
      'Avoid Over-Refining';

  @override
  String get img2img_directorPixelSnapAvoidOverRefiningOn =>
      'The detected pixel size is always kept.';

  @override
  String get img2img_directorPixelSnapAvoidOverRefiningOff =>
      'A finer pixel size may be used when it matches the image better.';

  @override
  String get img2img_directorPixelSnapUpscale => 'Upscale';

  @override
  String get img2img_directorPixelSnapUpscaleOn =>
      'The result is scaled back up to roughly the input size.';

  @override
  String get img2img_directorPixelSnapUpscaleOff =>
      'The result is kept at its snapped pixel size.';

  @override
  String img2img_directorPixelSnapSummary(int width, int height, int colors) {
    return '$width×$height pixels · $colors colors';
  }

  @override
  String img2img_directorPixelSnapSummaryNoPalette(int width, int height) {
    return '$width×$height pixels';
  }

  @override
  String get img2img_directorPixelSnapNoGrid =>
      'No repeating pixel grid was found in this image.';

  @override
  String get img2img_directorPixelSnapBlank =>
      'This image is fully transparent.';

  @override
  String get img2img_directorPixelSnapDownscaled =>
      'The image was downscaled before analysis because it exceeds the size limit.';

  @override
  String get img2img_directorCancel => 'Cancel';

  @override
  String get img2img_directorStageAnalyzing => 'Analyzing image';

  @override
  String get img2img_directorStageSearchingPitch => 'Searching pixel size';

  @override
  String get img2img_directorStageRefiningGrid => 'Refining grid';

  @override
  String get img2img_directorStageFinishing => 'Building result';

  @override
  String get img2img_enhance => 'Enhance';

  @override
  String get img2img_enhanceHint =>
      'Enhance keeps using the current prompt while it upscales and regenerates the source image in latent space.';

  @override
  String get img2img_enhanceMagnitude => 'Magnitude';

  @override
  String get img2img_enhanceShowIndividualSettings =>
      'Show Individual Settings';

  @override
  String get img2img_enhanceUpscaleAmount => 'Upscale Amount';

  @override
  String get img2img_enhanceScaleMax => 'Max';

  @override
  String get img2img_focusedInpaint => 'Focused Inpainting';

  @override
  String get img2img_focusedInpaintEnabledHint =>
      'Enabled. Adjust the focus area and Minimum Context Area from the top-left control in the inpaint editor.';

  @override
  String get img2img_focusedInpaintDisabledHint =>
      'Regular inpaint is the default. To use Focused Inpaint, enable it from the top-left control in the inpaint editor and draw a focus area.';

  @override
  String get img2img_disabled => 'Disabled';

  @override
  String get img2img_novelAiCloudUpscale => 'NovelAI cloud upscale (fixed 2x)';

  @override
  String get img2img_comfyuiEnableHint =>
      'Enable and connect ComfyUI in Settings > ComfyUI first.';

  @override
  String get img2img_upscaleMode => 'Upscale Mode';

  @override
  String get img2img_upscaleRegularModel => 'Regular Model';

  @override
  String get img2img_upscaleModel => 'Upscale Model';

  @override
  String get img2img_noSeedvr2Models =>
      'No usable SeedVR2 model found. Refresh the model list and check ComfyUI\'s native models/diffusion_models and models/vae folders or the SeedVR2 custom-node model folder.';

  @override
  String get img2img_noRegularUpscaleModels =>
      'No regular upscale model found. Refresh the model list or check models/upscale_models.';

  @override
  String get img2img_useNativeSeedvr2Workflow =>
      'Using the native ComfyUI SeedVR2 one-step upscale workflow.';

  @override
  String get img2img_useSeedvr2TiledWorkflow =>
      'Using the SeedVR2TilingUpscaler tiled upscale workflow.';

  @override
  String get img2img_useSeedvr2Workflow =>
      'Using the SeedVR2VideoUpscaler workflow.';

  @override
  String get img2img_useRegularUpscaleWorkflow =>
      'Using UpscaleModelLoader + ImageUpscaleWithModel, then correcting to the target scale with Lanczos.';

  @override
  String get img2img_useRtxUpscaleWorkflow =>
      'Using RTX Video Super Resolution. No model selection is required.';

  @override
  String get img2img_refreshModelList => 'Refresh model list';

  @override
  String get img2img_startUpscale => 'Start Upscale';

  @override
  String get img2img_novelAiUpscaleComplete => 'NovelAI upscale complete';

  @override
  String img2img_upscaleComplete(Object width, Object height) {
    return 'Upscale complete (${width}x$height)';
  }

  @override
  String img2img_regularUpscaleComplete(Object width, Object height) {
    return 'Regular model upscale complete (${width}x$height)';
  }

  @override
  String img2img_rtxUpscaleComplete(Object width, Object height) {
    return 'RTX upscale complete (${width}x$height)';
  }

  @override
  String get img2img_noAvailableSeedvr2Model =>
      'No available SeedVR2 model selected';

  @override
  String get img2img_noAvailableRegularUpscaleModel =>
      'No available regular upscale model selected';

  @override
  String get img2img_decodeSourceFailed => 'Failed to decode source image';

  @override
  String get img2img_metricSpeed => 'Speed';

  @override
  String get img2img_metricVram => 'VRAM';

  @override
  String get img2img_metricQuality => 'Quality';

  @override
  String get img2img_seedvr2Engine => 'SeedVR2 Engine';

  @override
  String get img2img_seedvr2EngineAuto => 'Auto';

  @override
  String get img2img_seedvr2EngineNative => 'Native';

  @override
  String get img2img_seedvr2EngineLegacy => 'Compatibility';

  @override
  String get img2img_seedvr2EngineResolvedNative =>
      'Using native SeedVR2 built into ComfyUI.';

  @override
  String get img2img_seedvr2EngineResolvedLegacy =>
      'Using the installed SeedVR2 custom nodes.';

  @override
  String get img2img_seedvr2EngineUnavailable =>
      'The selected SeedVR2 engine or its required models are unavailable. Refresh the model list or switch engines.';

  @override
  String get img2img_seedvr2VaeTileHint =>
      'Sets the tile size used for SeedVR2 VAE encoding and decoding.';

  @override
  String get img2img_seedvr2UseTiledUpscale => 'Use tiled upscale';

  @override
  String get img2img_seedvr2UseTiledUpscaleHint =>
      'When enabled, uses SeedVR2TilingUpscaler. Recommended for large images or high VRAM pressure.';

  @override
  String get settings_comfyUiSeedvr2EmbedNaiMetadata =>
      'Write NAI generation parameters to SeedVR2 results';

  @override
  String get settings_comfyUiSeedvr2EmbedNaiMetadataHint =>
      'Off by default. When enabled, writes the launcher\'s current prompts and generation parameters. When disabled, preserves the PNG metadata returned by ComfyUI.';

  @override
  String get img2img_seedvr2TileSize => 'Tile Size';

  @override
  String get img2img_seedvr2TileSizeHint =>
      'Also controls SeedVR2TilingUpscaler tile_width / tile_height.';

  @override
  String get img2img_seedvr2BlocksToSwap => 'Blocks Offloaded To RAM';

  @override
  String get img2img_seedvr2BlocksToSwapHint =>
      'How many DiT blocks stay in system RAM and are streamed to VRAM during inference. Higher saves VRAM but uses more RAM and runs slower; lower it (even to 0) when VRAM is plentiful. Raise it if you hit out-of-memory errors.';

  @override
  String get img2img_upscalePanelOpened =>
      'Opened the Image2Image Upscale panel';

  @override
  String get editor_done => 'Done';

  @override
  String get editor_tolerance => 'Tolerance';

  @override
  String get editor_intensity => 'Intensity';

  @override
  String get editor_cloneStampSetSource => 'Set Source';

  @override
  String get editor_cloneStampSetSourceTooltip =>
      'When on, the next point you pick on the canvas becomes the source. Alt+click on the canvas also sets it.';

  @override
  String get editor_cloneStampPickingHint =>
      'Pick a point on the canvas to clone from.';

  @override
  String get editor_cloneStampNoSourceHint =>
      'No source point yet. Turn on Set Source, then pick a point on the canvas.';

  @override
  String editor_cloneStampSourceReadout(int x, int y) {
    return 'Source point: X $x, Y $y';
  }

  @override
  String get editor_brushPresets => 'Brush Presets';

  @override
  String get editor_size => 'Size';

  @override
  String get editor_opacity => 'Opacity';

  @override
  String get editor_hardness => 'Hardness';

  @override
  String get editor_undo => 'Undo';

  @override
  String get editor_redo => 'Redo';

  @override
  String get editor_clearLayer => 'Clear Layer';

  @override
  String get editor_clearSelection => 'Clear Selection';

  @override
  String get editor_resetView => 'Reset View';

  @override
  String get editor_zoom => 'Zoom';

  @override
  String get editor_toolBrush => 'Brush';

  @override
  String get editor_toolEraser => 'Eraser';

  @override
  String get editor_toolFill => 'Fill';

  @override
  String get editor_toolMagicWand => 'Magic Wand';

  @override
  String get editor_magicWandMode => 'Selection method';

  @override
  String get editor_magicWandSmartObject => 'Smart object';

  @override
  String get editor_magicWandColorArea => 'Color area';

  @override
  String get editor_magicWandSmartHelp =>
      'Click the object to select. The first use downloads the approximately 133 MiB EfficientViT-SAM L0 model from MIT Han Lab (Apache-2.0), then keeps it locally.';

  @override
  String get editor_magicWandColorHelp =>
      'Click a contiguous region of similar color. This works best on flat, clean boundaries and requires no model download.';

  @override
  String get editor_magicWandInvert => 'Invert result';

  @override
  String get editor_toolLine => 'Line';

  @override
  String get editor_toolRectSelect => 'Rectangle';

  @override
  String get editor_toolEllipseSelect => 'Ellipse';

  @override
  String get editor_toolLassoSelect => 'Lasso';

  @override
  String get editor_toolColorPicker => 'Color Picker';

  @override
  String get editor_toolCloneStamp => 'Clone Stamp';

  @override
  String get editor_toolBlur => 'Blur';

  @override
  String get editor_shortcutUndo => 'Undo (Ctrl+Z)';

  @override
  String get editor_shortcutRedo => 'Redo (Ctrl+Y)';

  @override
  String get editor_back => 'Back';

  @override
  String get editor_layers => 'Layers';

  @override
  String get editor_loadMask => 'Load Mask';

  @override
  String get editor_togglePanels => 'Toggle Panels';

  @override
  String get editor_fillClosedRegion => 'Fill Closed Region';

  @override
  String get editor_resetMask => 'Reset Mask';

  @override
  String get editor_zoomIn => 'Zoom In';

  @override
  String get editor_zoomOut => 'Zoom Out';

  @override
  String get editor_fitToWindow => 'Fit to Window';

  @override
  String get editor_viewOptions => 'View Options';

  @override
  String get editor_menuGroupView => 'View';

  @override
  String get editor_menuGroupCanvas => 'Canvas';

  @override
  String get editor_tempColorPickerShortcut =>
      'Alt+Click: temporary color picker';

  @override
  String get editor_shortcutHelpTitle => 'Shortcut Help';

  @override
  String get editor_shortcutPaintTools => 'Paint Tools';

  @override
  String get editor_shortcutSelectionTools => 'Selection Tools';

  @override
  String get editor_shortcutCanvasView => 'Canvas View';

  @override
  String get editor_shortcutBrushAdjust => 'Brush Adjustments';

  @override
  String get editor_shortcutColors => 'Colors';

  @override
  String get editor_shortcutCanvasActions => 'Canvas Actions';

  @override
  String get editor_shortcutHistoryActions => 'History Actions';

  @override
  String get editor_shortcutSelectionActions => 'Selection Actions';

  @override
  String get editor_shortcutTemporaryColorPicker => 'Temporary Color Picker';

  @override
  String get editor_shortcutCloneStampSource => 'Set Clone Stamp Source';

  @override
  String get editor_shortcutRectSelection => 'Rectangle Selection';

  @override
  String get editor_shortcutEllipseSelection => 'Ellipse Selection';

  @override
  String get editor_shortcutLassoSelection => 'Lasso Selection';

  @override
  String get editor_shortcutMagneticLasso =>
      'Press L again to switch between Lasso and Magnetic Lasso';

  @override
  String get editor_shortcut100Zoom => '100% Zoom';

  @override
  String get editor_shortcutFitHeight => 'Fit Height';

  @override
  String get editor_shortcutFitWidth => 'Fit Width';

  @override
  String get editor_shortcutRotateLeft15 => 'Rotate Left 15°';

  @override
  String get editor_shortcutResetRotation => 'Reset Rotation';

  @override
  String get editor_shortcutRotateRight15 => 'Rotate Right 15°';

  @override
  String get editor_shortcutFlipHorizontal => 'Flip Horizontal';

  @override
  String get editor_shortcutWheel => 'Mouse Wheel';

  @override
  String get editor_shortcutBrushSmaller => 'Decrease Brush Size';

  @override
  String get editor_shortcutBrushLarger => 'Increase Brush Size';

  @override
  String get editor_shortcutOpacityLower => 'Decrease Opacity';

  @override
  String get editor_shortcutOpacityHigher => 'Increase Opacity';

  @override
  String get editor_shortcutDragBrushSize => 'Adjust Brush Size';

  @override
  String get editor_shortcutSwapColors => 'Swap Foreground/Background Colors';

  @override
  String get editor_shortcutPanCanvas => 'Pan Canvas';

  @override
  String get editor_shortcutClearSelectionContent => 'Clear Selection Content';

  @override
  String get editor_shortcutCancelCurrentAction => 'Cancel Current Action';

  @override
  String get editor_selectUnlockedLayerWithContent =>
      'Select an unlocked layer with content';

  @override
  String get editor_readCurrentLayerFailed =>
      'Failed to read the current layer';

  @override
  String get editor_localEffects => 'Local Post-processing / Effects';

  @override
  String get editor_basicAdjustments => 'Basic Adjustments';

  @override
  String get editor_styleAndRepair => 'Style & Repair';

  @override
  String get editor_transformCrop => 'Rotate / Flip / Crop';

  @override
  String get editor_transformCropDescription =>
      'Geometry operations are separate. They generate a preview first and write back only after confirmation.';

  @override
  String get editor_effectPreviewHint =>
      'Preview does not modify the original image. Click Apply to write the result to the active layer and undo history.';

  @override
  String get editor_applyToCurrentLayer => 'Apply to Current Layer';

  @override
  String editor_oneShotEffectHint(Object effect) {
    return '$effect is a one-shot operation and has no intensity slider.';
  }

  @override
  String editor_effectIntensity(Object effect) {
    return '$effect Intensity';
  }

  @override
  String get editor_original => 'Original';

  @override
  String get editor_effectPreview => 'Effect Preview';

  @override
  String get editor_effectBrightness => 'Brightness';

  @override
  String get editor_effectContrast => 'Contrast';

  @override
  String get editor_effectSaturation => 'Saturation';

  @override
  String get editor_effectTemperature => 'Temperature';

  @override
  String get editor_effectGamma => 'Gamma';

  @override
  String get editor_effectGrayscale => 'Grayscale';

  @override
  String get editor_effectInvert => 'Invert';

  @override
  String get editor_effectSepia => 'Sepia';

  @override
  String get editor_effectDenoise => 'Denoise';

  @override
  String get editor_effectBlur => 'Gaussian Blur';

  @override
  String get editor_effectSharpen => 'Sharpen';

  @override
  String get editor_effectCropToSelection => 'Crop to Selection';

  @override
  String get editor_cropNeedsSelection =>
      'Make a selection first; only the pixels inside its bounding box are kept, in place.';

  @override
  String get editor_effectRotateLeft => 'Rotate Left 90°';

  @override
  String get editor_effectRotateRight => 'Rotate Right 90°';

  @override
  String get editor_effectFlipHorizontal => 'Flip Horizontal';

  @override
  String get editor_effectFlipVertical => 'Flip Vertical';

  @override
  String editor_effectApplied(Object effect) {
    return 'Applied $effect';
  }

  @override
  String editor_applyEffectFailed(Object error) {
    return 'Failed to apply effect: $error';
  }

  @override
  String get editor_changeCanvasSize => 'Change Canvas Size';

  @override
  String editor_canvasTooSmall(Object width, Object height) {
    return 'Canvas size is too small. Minimum size is $width x $height pixels';
  }

  @override
  String editor_canvasTooLarge(Object width, Object height) {
    return 'Canvas size is too large. Maximum size is $width x $height pixels';
  }

  @override
  String editor_canvasResized(Object width, Object height) {
    return 'Canvas resized to $width x $height';
  }

  @override
  String editor_canvasResizeFailed(Object error) {
    return 'Failed to resize canvas: $error';
  }

  @override
  String get editor_confirmExitTitle => 'Confirm Exit';

  @override
  String get editor_confirmExitContent =>
      'There are unsaved changes. Are you sure you want to exit?';

  @override
  String get editor_exit => 'Exit';

  @override
  String get editor_saveAndExit => 'Save and Exit';

  @override
  String editor_exportFailed(Object error) {
    return 'Export failed: $error';
  }

  @override
  String get editor_clickInsideClosedRegion =>
      'Click inside a closed region to fill it.';

  @override
  String get editor_drawClosedMaskOutlineFirst =>
      'Draw a closed mask outline first.';

  @override
  String get editor_noClosedRegionAtPosition =>
      'No fillable closed region at this position.';

  @override
  String get editor_generateMaskOverlayFailed =>
      'Failed to generate mask overlay';

  @override
  String get editor_maskLayerName => 'Mask';

  @override
  String get editor_updateMaskLayerFailed => 'Failed to update mask layer';

  @override
  String get editor_closedRegionFilled => 'Closed region filled as mask.';

  @override
  String editor_fillMaskFailed(Object error) {
    return 'Failed to fill mask: $error';
  }

  @override
  String get editor_magicWandNoSource =>
      'No editable image layer is available for sampling.';

  @override
  String get editor_magicWandNothingChanged =>
      'The selected region is already transparent or masked.';

  @override
  String get editor_magicWandModelPreparing =>
      'Checking the EfficientViT-SAM model…';

  @override
  String editor_magicWandModelDownloading(int percent) {
    return 'Downloading the EfficientViT-SAM model: $percent%';
  }

  @override
  String get editor_magicWandModelLoading =>
      'Loading the EfficientViT-SAM model…';

  @override
  String get editor_magicWandEncoding => 'Analyzing image objects…';

  @override
  String get editor_magicWandSegmenting =>
      'Segmenting the object at the clicked point…';

  @override
  String get editor_magicWandPostprocessing => 'Building the selection…';

  @override
  String editor_magicWandFailed(Object error) {
    return 'Magic Wand failed: $error';
  }

  @override
  String get editor_focusInactiveHint =>
      'Click the button to enter focus mode, then draw a focus area and paint the mask.';

  @override
  String get editor_focusReadyHint =>
      'Focus area selected. You can continue editing the mask with the brush.';

  @override
  String get editor_focusNeedsSelectionHint =>
      'Draw a focus area first, then switch to the brush and paint the mask.';

  @override
  String get editor_focusSelection => 'Selection';

  @override
  String get editor_focusBrush => 'Brush';

  @override
  String get editor_focusContextHint =>
      'The outer rectangle is the area sent to Focused Inpaint. The inner rectangle is the main repaint area. The band between them is the Minimum Context Area.';

  @override
  String get editor_compressionTitle => 'Output resolution';

  @override
  String get editor_compressionTooltip => 'Choose output resolution';

  @override
  String get editor_compressionUncompressed =>
      'Original work resolution; no compression will be applied.';

  @override
  String get editor_compressionApplyOnDone =>
      'Pica Lanczos3 compression runs once when you press Done. The work canvas stays unchanged.';

  @override
  String editor_compressionSizeSummary(
    int workWidth,
    int workHeight,
    int targetWidth,
    int targetHeight,
  ) {
    return 'Work $workWidth×$workHeight → output $targetWidth×$targetHeight';
  }

  @override
  String editor_compressionNormalSummary(
    int normalWidth,
    int normalHeight,
    int minimumWidth,
    int minimumHeight,
  ) {
    return 'Normal (about 1 MP): $normalWidth×$normalHeight. Lowest: $minimumWidth×$minimumHeight.';
  }

  @override
  String get editor_compressionUnavailable =>
      'This work canvas is already below the lowest compression step.';

  @override
  String get editor_compressionFocusLimited =>
      'Higher resolutions are unavailable because the current Focused Inpaint selection would exceed the request area limit.';

  @override
  String editor_compressionClampedToLimit(
    int targetWidth,
    int targetHeight,
    int clampedWidth,
    int clampedHeight,
  ) {
    return '$targetWidth×$targetHeight exceeds the request area limit, so $clampedWidth×$clampedHeight is sent instead.';
  }

  @override
  String editor_focusRequestSummary(
    int outerWidth,
    int outerHeight,
    int requestWidth,
    int requestHeight,
    int cost,
  ) {
    return 'Outer crop $outerWidth×$outerHeight, request $requestWidth×$requestHeight, estimated $cost Anlas.';
  }

  @override
  String editor_unsupportedImageFormat(Object extension) {
    return 'Unsupported file format: .$extension\nPlease choose an image file (PNG, JPG, WEBP, etc.)';
  }

  @override
  String editor_readFileFailed(Object error) {
    return 'Failed to read file: $error';
  }

  @override
  String get editor_noFileData => 'Failed to get file data';

  @override
  String get editor_emptyImageFile =>
      'File is empty. Choose a valid image file';

  @override
  String editor_fileTooLarge(Object sizeMB) {
    return 'File is too large ($sizeMB MB). Choose an image under 50 MB';
  }

  @override
  String get editor_maskLayerAdded => 'Mask layer added';

  @override
  String get editor_parseImageFailed =>
      'Failed to parse image file\nMake sure the file is not corrupted and the format is supported';

  @override
  String editor_loadMaskFailed(Object error) {
    return 'Failed to load mask: $error';
  }

  @override
  String get editor_defaultTitle => 'Canvas';

  @override
  String get editor_baseLayerName => 'Base Image';

  @override
  String get editor_existingMaskLayerName => 'Existing Mask';

  @override
  String get editor_defaultDrawingLayerName => 'Layer 1';

  @override
  String editor_layerName(Object count) {
    return 'Layer $count';
  }

  @override
  String editor_statusZoom(Object value) {
    return 'Zoom: $value%';
  }

  @override
  String editor_statusCanvas(Object width, Object height) {
    return 'Canvas: $width x $height';
  }

  @override
  String editor_statusLayers(Object count) {
    return 'Layers: $count';
  }

  @override
  String get editor_statusHasSelection => 'Selection active';

  @override
  String editor_statusRotation(Object degrees) {
    return 'Rotation: $degrees°';
  }

  @override
  String get editor_statusMirrored => 'Mirrored';

  @override
  String editor_focusMinimumContextArea(Object value) {
    return 'Minimum Context Area: $value';
  }

  @override
  String get editor_focusMinimumContextAreaLabel => 'Minimum Context Area';

  @override
  String get editor_canvasSizeTitle => 'Canvas Size';

  @override
  String get editor_presetSize => 'Preset Size';

  @override
  String get editor_customSize => 'Custom';

  @override
  String get editor_contentHandling => 'Content Handling';

  @override
  String get editor_contentCrop => 'Crop';

  @override
  String get editor_contentPad => 'Pad';

  @override
  String get editor_contentStretch => 'Stretch';

  @override
  String get editor_width => 'Width';

  @override
  String get editor_height => 'Height';

  @override
  String get editor_lockAspectRatio => 'Lock aspect ratio';

  @override
  String get editor_unlockAspectRatio => 'Unlock aspect ratio';

  @override
  String get editor_sizePreview => 'Size Preview';

  @override
  String get editor_originalSize => 'Original';

  @override
  String get editor_newSize => 'New Size';

  @override
  String get editor_cropModeDescription =>
      'Crop mode - keep aspect ratio and crop';

  @override
  String get editor_padModeDescription =>
      'Pad mode - keep aspect ratio and pad';

  @override
  String get editor_stretchModeDescription => 'Stretch mode - stretch to fill';

  @override
  String editor_canvasPresetSquare(Object size) {
    return 'Square $size';
  }

  @override
  String editor_canvasPresetLandscape(Object ratio) {
    return 'Landscape $ratio';
  }

  @override
  String editor_canvasPresetPortrait(Object ratio) {
    return 'Portrait $ratio';
  }

  @override
  String get editor_canvasPresetNaiPortrait => 'NAI Portrait';

  @override
  String get editor_canvasPresetNaiLandscape => 'NAI Landscape';

  @override
  String get editor_canvasPresetFullHd => 'Full HD 16:9';

  @override
  String get editor_colorPanelTitle => 'Color';

  @override
  String get editor_colorPickerTitle => 'Choose Color';

  @override
  String get editor_brushSettings => 'Brush Settings';

  @override
  String get editor_eraserSettings => 'Eraser Settings';

  @override
  String get editor_colorPickerHint =>
      'Click anywhere on the canvas to pick a color. Release to switch back to the previous tool.';

  @override
  String get editor_sample => 'Sample';

  @override
  String get editor_samplePoint => 'Point';

  @override
  String get editor_sampleArea => 'Area';

  @override
  String get editor_source => 'Source';

  @override
  String get editor_sourceCurrentLayer => 'Current Layer';

  @override
  String get editor_sourceAllLayers => 'All Layers';

  @override
  String get editor_lassoSelectionHelp =>
      'Hold and drag to draw a freeform selection. Release to close it automatically.';

  @override
  String get editor_toolMagneticLasso => 'Magnetic Lasso';

  @override
  String get editor_magneticLassoHelp =>
      'Click to set the starting point. Move the pointer along the object and the line will snap to its edge and add anchors. Click to add an anchor manually. Press Backspace to remove the last anchor. Double-click, press Enter, or click the starting point to close. Press Esc to cancel. On a touchscreen, drag along the edge and lift your finger to place an anchor, then use Close Path at the bottom of the canvas. Once closed, the path becomes a selection.';

  @override
  String get editor_magneticLassoWidth => 'Width';

  @override
  String get editor_magneticLassoContrast => 'Contrast';

  @override
  String get editor_magneticLassoFrequency => 'Frequency';

  @override
  String get editor_magneticLassoClose => 'Close Path';

  @override
  String get editor_magneticLassoRemoveAnchor => 'Remove Last Anchor';

  @override
  String get editor_magneticLassoPreparing => 'Analyzing edges';

  @override
  String get selection_fillIntoMask => 'Fill Into Mask';

  @override
  String get editor_selectionMaskFilled => 'Selection added to mask';

  @override
  String editor_selectionMaskFillFailed(Object error) {
    return 'Failed to fill selection into mask: $error';
  }

  @override
  String get layer_empty => 'No layers';

  @override
  String get layer_add => 'Add Layer';

  @override
  String get layer_mergeDown => 'Merge Down';

  @override
  String get layer_duplicate => 'Duplicate';

  @override
  String get layer_delete => 'Delete';

  @override
  String get layer_merge => 'Merge Down';

  @override
  String get layer_visibility => 'Toggle Visibility';

  @override
  String get layer_lock => 'Toggle Lock';

  @override
  String get layer_rename => 'Rename';

  @override
  String get layer_moveUp => 'Move Up';

  @override
  String get layer_moveDown => 'Move Down';

  @override
  String get vibe_title => 'Vibe Transfer';

  @override
  String get vibe_description => 'Change the image, keep the vision.';

  @override
  String get vibe_addFromFileTitle => 'Add from File';

  @override
  String get vibe_addFromFileSubtitle => 'PNG, JPG, Vibe files';

  @override
  String get vibe_addFromLibraryTitle => 'Import from Library';

  @override
  String get vibe_addFromLibrarySubtitle => 'Select from Vibe Library';

  @override
  String get vibe_addReference => 'Add Reference';

  @override
  String get vibe_clearAll => 'Clear All';

  @override
  String vibe_cleared(int count) {
    return 'Cleared $count vibes';
  }

  @override
  String get vibe_referenceStrength => 'Ref Strength';

  @override
  String get vibe_infoExtraction => 'Information Extracted';

  @override
  String get vibe_remove => 'Remove';

  @override
  String get reference_enabled => 'Enabled';

  @override
  String get reference_enable => 'Enable reference';

  @override
  String get reference_disable => 'Disable reference';

  @override
  String get vibe_normalize => 'Normalize Reference Strength Values';

  @override
  String get vibe_sourceType_png => 'PNG';

  @override
  String get vibe_sourceType_v4vibe => 'Vibe file';

  @override
  String get vibe_sourceType_bundle => 'Bundle';

  @override
  String get vibe_sourceType_image => 'Image';

  @override
  String get vibe_sourceType => 'Source';

  @override
  String get vibe_reuseButton => 'Reuse';

  @override
  String get vibe_info => 'Vibe Info';

  @override
  String get vibe_name => 'Name';

  @override
  String get vibe_strength => 'Strength';

  @override
  String get vibe_infoExtracted => 'Information Extracted';

  @override
  String get vibe_shiftReplaceHint => 'Shift+Click to Replace';

  @override
  String get character_buttonLabel => 'Characters';

  @override
  String get character_addCharacter => 'Add Character';

  @override
  String character_limitReached(Object limit) {
    return 'Character limit for this model reached ($limit)';
  }

  @override
  String character_number(Object index) {
    return 'Character $index';
  }

  @override
  String get character_summaryEmpty => 'No characters added';

  @override
  String character_summaryEnabled(int count, String name) {
    return '$count enabled · $name';
  }

  @override
  String character_summaryMore(int count, String name, int additional) {
    return '$count enabled · $name +$additional';
  }

  @override
  String character_summaryAllDisabled(int count) {
    return '0 enabled · $count disabled';
  }

  @override
  String get gallery_generationParams => 'Generation Parameters';

  @override
  String get gallery_metaModel => 'Model';

  @override
  String get gallery_metaResolution => 'Resolution';

  @override
  String get gallery_metaSteps => 'Steps';

  @override
  String get gallery_metaSampler => 'Sampler';

  @override
  String get gallery_metaCfgScale => 'CFG Scale';

  @override
  String get gallery_metaSeed => 'Seed';

  @override
  String get gallery_metaSmea => 'SMEA';

  @override
  String get gallery_promptCopied => 'Prompt copied';

  @override
  String get gallery_seedCopied => 'Seed copied';

  @override
  String get gallery_sendToKritaAction => 'Send to Krita';

  @override
  String get gallery_upscalePanelLoaded =>
      'Loaded the Image2Image Upscale panel';

  @override
  String gallery_readImageFailed(Object error) {
    return 'Failed to read image: $error';
  }

  @override
  String get gallery_fileMissing => 'File does not exist';

  @override
  String get gallery_copiedToClipboard => 'Copied to clipboard';

  @override
  String gallery_copyFailed(Object error) {
    return 'Copy failed: $error';
  }

  @override
  String get gallery_upscale => 'Upscale';

  @override
  String gallery_sendFailed(Object error) {
    return 'Send failed: $error';
  }

  @override
  String get preset_presetName => 'Preset Name';

  @override
  String get onlineGallery_search => 'Search';

  @override
  String get onlineGallery_popular => 'Popular';

  @override
  String get onlineGallery_sourceDoesNotSupportPopular =>
      'The current source does not provide popular rankings';

  @override
  String get onlineGallery_favorites => 'Favorites';

  @override
  String get onlineGallery_searchFavorites =>
      'Search favorites by title, author, or tag…';

  @override
  String get onlineGallery_savedLocally => 'Saved locally';

  @override
  String get onlineGallery_savedInCloud => 'Saved in cloud';

  @override
  String get onlineGallery_saveVisibleLocally => 'Save page locally';

  @override
  String get onlineGallery_visibleFavoritesAlreadySaved =>
      'Everything on this page is already saved locally';

  @override
  String get onlineGallery_localFavoritesPartialFailure =>
      'Local favorites failed to load; cloud results are still available';

  @override
  String get onlineGallery_cloudFavoritesPartialFailure =>
      'Cloud favorites failed to load; local results are still available';

  @override
  String onlineGallery_visibleFavoritesSaved(int count) {
    return 'Saved $count items to local favorites';
  }

  @override
  String onlineGallery_saveFavoritesFailed(String error) {
    return 'Failed to save local favorites: $error';
  }

  @override
  String get onlineGallery_searchTags => 'Search tags...';

  @override
  String onlineGallery_maxTagsExceeded(int max) {
    return 'You can combine up to $max tags in one search';
  }

  @override
  String get onlineGallery_tagDetailsIncomplete =>
      'Some complete tag lists could not be loaded. Unverified works were excluded; retry to complete the results.';

  @override
  String get onlineGallery_unsupportedMetatag =>
      'This source or mode does not support metatag syntax. Use ordinary tags or switch to the source search.';

  @override
  String onlineGallery_multiTagScanning(int requests, int candidates) {
    return 'Combining tags: requested $requests pages and checked $candidates candidate works';
  }

  @override
  String get onlineGallery_scanPaused =>
      'Several candidate pages were checked without enough matches. You can continue scanning later pages.';

  @override
  String get onlineGallery_continueScanning => 'Continue scanning';

  @override
  String get onlineGallery_refresh => 'Refresh';

  @override
  String get onlineGallery_random => 'Random';

  @override
  String get onlineGallery_randomRedraw => 'Draw again';

  @override
  String get onlineGallery_randomDrawing => 'Drawing…';

  @override
  String get onlineGallery_randomExhausted =>
      'No more unseen images in this range';

  @override
  String get onlineGallery_randomDrawNoMatch =>
      'This draw found no matching images. You can draw again.';

  @override
  String get onlineGallery_randomRestart => 'Start over';

  @override
  String get onlineGallery_login => 'Login';

  @override
  String get onlineGallery_logout => 'Logout';

  @override
  String get onlineGallery_dayRank => 'Day';

  @override
  String get onlineGallery_weekRank => 'Week';

  @override
  String get onlineGallery_monthRank => 'Month';

  @override
  String get onlineGallery_today => 'Today';

  @override
  String onlineGallery_imageCount(Object count) {
    return '$count images';
  }

  @override
  String get onlineGallery_loadFailed => 'Load failed';

  @override
  String get onlineGallery_favoritesEmpty => 'Favorites is empty';

  @override
  String get onlineGallery_noResults => 'No images found';

  @override
  String get onlineGallery_pleaseLogin => 'Please login first';

  @override
  String get onlineGallery_score => 'Score';

  @override
  String get onlineGallery_ratingLabel => 'Rating';

  @override
  String get onlineGallery_favCount => 'Favorites';

  @override
  String get mediaType_video => 'Video';

  @override
  String get mediaType_gif => 'GIF';

  @override
  String get onlineGallery_tags => 'Tags';

  @override
  String get onlineGallery_artists => 'Artists';

  @override
  String get onlineGallery_characters => 'Characters';

  @override
  String get onlineGallery_copyrights => 'Copyrights';

  @override
  String get onlineGallery_general => 'General';

  @override
  String get onlineGallery_copied => 'Copied';

  @override
  String get onlineGallery_copyTags => 'Copy Tags';

  @override
  String get onlineGallery_promptTagCategories => 'Prompt tag categories';

  @override
  String get onlineGallery_promptTagCategoriesTooltip =>
      'Choose which tag categories are included when sending or adding to the queue';

  @override
  String get onlineGallery_keepOnePromptTagCategory =>
      'Keep at least one prompt tag category selected';

  @override
  String get onlineGallery_addToQueue => 'Add to Queue';

  @override
  String get onlineGallery_sendToTextToImage => 'Send to Text to Image';

  @override
  String get onlineGallery_sentToTextToImage => 'Sent to text-to-image';

  @override
  String get onlineGallery_replaceConfig => 'Replace configuration';

  @override
  String get onlineGallery_replaceConfigDescription =>
      'Choose which generation settings to replace; unselected settings keep their current values';

  @override
  String get onlineGallery_replaceConfigNaiOnly =>
      'Available only for images with recognized NovelAI configuration';

  @override
  String get onlineGallery_sendToReversePrompt => 'Send to Reverse Prompt';

  @override
  String get onlineGallery_sentToReversePrompt =>
      'Sent to reverse-prompt module';

  @override
  String onlineGallery_reversePromptSendFailed(Object error) {
    return 'Failed to send to reverse prompt: $error';
  }

  @override
  String get onlineGallery_noTagInfo => 'This image has no tag information';

  @override
  String get onlineGallery_noImageUrl => 'This image has no available URL';

  @override
  String get onlineGallery_pinchToZoom => 'Pinch to zoom';

  @override
  String get onlineGallery_metadata => 'Metadata';

  @override
  String onlineGallery_addedToQueueWithCount(Object count) {
    return 'Added to queue. $count tasks are now pending';
  }

  @override
  String get onlineGallery_queueFullMax => 'Queue is full (maximum 50 items)';

  @override
  String get onlineGallery_chooseDownloadDirectory =>
      'Choose Download Directory';

  @override
  String get onlineGallery_downloadStarted => 'Download started...';

  @override
  String onlineGallery_downloadFailed(Object error) {
    return 'Download failed: $error';
  }

  @override
  String get onlineGallery_downloadOriginal => 'Download original image';

  @override
  String get onlineGallery_all => 'All';

  @override
  String get onlineGallery_ratingGeneral => 'General';

  @override
  String get onlineGallery_ratingSensitive => 'Sensitive';

  @override
  String get onlineGallery_ratingQuestionable => 'Questionable';

  @override
  String get onlineGallery_ratingExplicit => 'Explicit';

  @override
  String get onlineGallery_sourceGeneralOnly =>
      'This source only provides general content';

  @override
  String get onlineGallery_sourceUnrated => 'Source unrated';

  @override
  String get onlineGallery_sourceUnratedTooltip =>
      'This source does not provide a reliable content rating, so the app cannot infer one accurately';

  @override
  String get onlineGallery_clear => 'Clear';

  @override
  String get onlineGallery_previousPage => 'Previous Page';

  @override
  String get onlineGallery_nextPage => 'Next Page';

  @override
  String onlineGallery_pageN(Object page) {
    return 'Page $page';
  }

  @override
  String get onlineGallery_dateRange => 'Date Range';

  @override
  String get onlineGallery_fuzzySearch => 'Fuzzy Match';

  @override
  String get onlineGallery_fuzzySearchTooltip =>
      'Use *tag* matching for related tags when enabled; search exact Danbooru tags when disabled';

  @override
  String get onlineGallery_blacklistShort => 'Block';

  @override
  String get onlineGallery_blacklistTags => 'Blacklist Tags';

  @override
  String get onlineGallery_outputFilter => 'Output Filter';

  @override
  String get onlineGallery_outputFilterShort => 'Output';

  @override
  String get onlineGallery_outputFilterTooltip =>
      'Manage tags removed automatically when copying, sending, or adding to the queue';

  @override
  String get onlineGallery_outputFilterTitle => 'Output filter tags';

  @override
  String get onlineGallery_outputFilterSubtitle =>
      'Images remain visible. Exact matching tags are removed only from copied, sent, and queued prompts.';

  @override
  String get onlineGallery_outputFilterAddHint =>
      'Add a tag to remove from output';

  @override
  String get onlineGallery_outputFilterInputHint =>
      'Separate multiple tags with commas or line breaks';

  @override
  String get onlineGallery_outputFilterEmpty =>
      'No output filter tags configured';

  @override
  String get onlineGallery_outputFilterRestoreDefaults => 'Restore defaults';

  @override
  String get onlineGallery_outputFilterClearTitle => 'Clear the output filter?';

  @override
  String get onlineGallery_outputFilterClearConfirm =>
      'Watermark and mosaic tags will appear in copied and sent prompts again.';

  @override
  String get onlineGallery_addTagToOutputFilter => 'Add to output filter';

  @override
  String get onlineGallery_outputFilterAlreadyAdded =>
      'Already in output filter';

  @override
  String get onlineGallery_outputFilterMenuHint =>
      'Keep the image visible and remove only this output tag';

  @override
  String get onlineGallery_addTagToBlacklist => 'Add to blacklist';

  @override
  String get onlineGallery_blacklistAlreadyAdded => 'Already in blacklist';

  @override
  String get onlineGallery_blacklistMenuHint =>
      'Hide gallery images containing this tag';

  @override
  String get onlineGallery_outputFilteredTagTooltip =>
      'Removed when copying, sending, or adding to queue; right-click to manage';

  @override
  String get onlineGallery_tagContextMenuTooltip =>
      'Right-click to add to the blacklist or output filter';

  @override
  String get onlineGallery_outputFilteredTagTooltipTouch =>
      'Removed when copying, sending, or adding to queue; long-press to manage';

  @override
  String get onlineGallery_tagContextMenuTooltipTouch =>
      'Long-press to add to the blacklist or output filter';

  @override
  String onlineGallery_outputFilterTagAdded(Object tag) {
    return 'Added $tag to the output filter';
  }

  @override
  String onlineGallery_blacklistTagAdded(Object tag) {
    return 'Added $tag to the blacklist';
  }

  @override
  String get onlineGallery_blacklistTitle => 'Online Gallery Blacklist';

  @override
  String get onlineGallery_blacklistSubtitle =>
      'One list is shared by every online gallery and keeps filtering while offline.';

  @override
  String get onlineGallery_blacklistCloudDescription =>
      'Danbooru is connected; local changes sync after a safe merge';

  @override
  String get onlineGallery_blacklistCloudLoginRequired =>
      'The local blacklist still works; sign in to Danbooru to sync';

  @override
  String get onlineGallery_blacklistCloudUnavailable =>
      'The local blacklist is active. Cloud sync will resume after Danbooru can be verified.';

  @override
  String get onlineGallery_addBlacklistTagHint => 'Add blacklist tag';

  @override
  String get onlineGallery_noLocalBlacklistTags => 'No blacklist tags';

  @override
  String get onlineGallery_pullBlacklist => 'Pull cloud';

  @override
  String get onlineGallery_pushBlacklist => 'Push to cloud';

  @override
  String get onlineGallery_pushBlacklistConfirmTitle =>
      'Replace cloud with the unified list?';

  @override
  String get onlineGallery_pushBlacklistConfirmBody =>
      'This completely replaces the Danbooru cloud blacklist. Routine syncing preserves unrecognized advanced rules, but this full push removes them.';

  @override
  String get onlineGallery_blacklistPushSucceeded =>
      'Cloud blacklist replaced with local list';

  @override
  String get onlineGallery_blacklistSyncFailedMessage =>
      'Blacklist sync failed. Check your sign-in and network connection.';

  @override
  String onlineGallery_blacklistSaveFailed(String error) {
    return 'Failed to save blacklist: $error';
  }

  @override
  String get onlineGallery_autoSyncOnStartup => 'Refresh cloud list on startup';

  @override
  String get onlineGallery_autoSyncOnStartupSubtitle =>
      'Safely merges new cloud tags without deleting local tags';

  @override
  String onlineGallery_lastSyncFailed(Object error) {
    return 'Last sync failed: $error';
  }

  @override
  String get onlineGallery_neverSyncedBlacklist =>
      'Danbooru blacklist has not been synced yet';

  @override
  String onlineGallery_lastSync(Object time) {
    return 'Last sync: $time';
  }

  @override
  String get onlineGallery_blacklistSettingsTitle =>
      'Online Gallery Blacklist Settings';

  @override
  String get onlineGallery_blacklistImportTitle => 'Import tags';

  @override
  String get onlineGallery_blacklistImportHint =>
      'Enter one tag per line or separate tags with commas';

  @override
  String onlineGallery_blacklistImported(Object count) {
    return 'Added $count tags';
  }

  @override
  String get onlineGallery_blacklistClearTitle =>
      'Clear the unified blacklist?';

  @override
  String get onlineGallery_blacklistClearBody =>
      'The gallery will immediately stop filtering by these tags. The cloud list will not be cleared automatically, and this action can be undone.';

  @override
  String onlineGallery_blacklistPullSummary(
    Object added,
    Object existing,
    Object skipped,
    Object opaque,
  ) {
    return 'Added $added, already had $existing, skipped $skipped deleted tags; preserved $opaque advanced cloud rules';
  }

  @override
  String onlineGallery_blacklistPushDiff(
    Object added,
    Object removed,
    Object opaque,
  ) {
    return 'Cloud will add $added, remove $removed, and delete $opaque advanced rules.';
  }

  @override
  String get onlineGallery_blacklistCloudEmptyConfirm =>
      'Confirm clearing the cloud blacklist';

  @override
  String get onlineGallery_blacklistMigrationConfirm =>
      'This list includes cloud tags migrated from an unknown account. Confirm syncing them to the current account';

  @override
  String get onlineGallery_bulkFavorite => 'Favorite Selected';

  @override
  String get onlineGallery_bulkDownload => 'Download Selected';

  @override
  String onlineGallery_addedTasksToQueue(Object count) {
    return 'Added $count tasks to queue';
  }

  @override
  String onlineGallery_queueBatchCompleted(
    Object added,
    Object prepareFailed,
    Object queueSkipped,
  ) {
    return 'Added $added; $prepareFailed could not be prepared; $queueSkipped were skipped because the queue is full';
  }

  @override
  String get onlineGallery_unfavorited => 'Unfavorited';

  @override
  String get onlineGallery_favorited => 'Favorited';

  @override
  String onlineGallery_favoritedImages(Object count) {
    return 'Favorited $count images';
  }

  @override
  String onlineGallery_selectDownloadDirectoryFailed(Object error) {
    return 'Failed to choose download directory: $error';
  }

  @override
  String onlineGallery_downloadSelectedStarted(Object count) {
    return 'Downloading $count images...';
  }

  @override
  String onlineGallery_downloadSelectedCompletedWithSkipped(
    Object success,
    Object failed,
    Object skipped,
  ) {
    return 'Download complete: $success succeeded, $failed failed, $skipped text-only items skipped';
  }

  @override
  String get onlineGallery_startDate => 'Start Date';

  @override
  String get onlineGallery_endDate => 'End Date';

  @override
  String get onlineGallery_invalidDateFormat => 'Invalid date format';

  @override
  String get onlineGallery_dateOutOfRange => 'Date out of range';

  @override
  String get onlineGallery_last30Days => 'Last 30 Days';

  @override
  String get onlineGallery_configureGelbooruApi => 'Configure Gelbooru API';

  @override
  String get onlineGallery_gelbooruApiReady => 'Gelbooru API verified';

  @override
  String get onlineGallery_gelbooruApiInvalid => 'Gelbooru credentials expired';

  @override
  String get onlineGallery_gelbooruCredentialsRequired =>
      'Configure your Gelbooru User ID and API Key to view website favorites.';

  @override
  String get onlineGallery_gelbooruCredentialsInvalid =>
      'Your Gelbooru credentials are no longer valid. Configure them again.';

  @override
  String get onlineGallery_gelbooruRateLimited =>
      'Gelbooru is rate limiting requests. Try again later.';

  @override
  String get onlineGallery_gelbooruTimeout =>
      'The Gelbooru request timed out. Check your network connection.';

  @override
  String get onlineGallery_gelbooruServerError =>
      'Gelbooru is temporarily unavailable. Try again later.';

  @override
  String get onlineGallery_gelbooruNetworkError =>
      'Could not connect to Gelbooru. Check your network or proxy settings.';

  @override
  String get onlineGallery_gelbooruMalformedResponse =>
      'Gelbooru returned data that could not be parsed.';

  @override
  String get onlineGallery_gelbooruRequestFailed =>
      'The Gelbooru request failed. Try again later.';

  @override
  String get onlineGallery_aiTagQuery =>
      'Search works, artists, titles, tags, or models';

  @override
  String get onlineGallery_aiTagPromptQuery =>
      'AI Prompt search (search raw Prompt text such as artist:)';

  @override
  String get onlineGallery_sourceQuickTagCloud => 'Codex Gallery';

  @override
  String get onlineGallery_codexSearchHint =>
      'Search titles, prompts, notes, categories, or contributors';

  @override
  String get onlineGallery_codexLabel => 'Codex';

  @override
  String get onlineGallery_codexSelect => 'Select codex';

  @override
  String get onlineGallery_codexAll => 'All codexes';

  @override
  String get onlineGallery_codexBrowse => 'Browse';

  @override
  String get onlineGallery_codexLatest => 'Latest update';

  @override
  String get onlineGallery_codexRecent => 'Recently viewed';

  @override
  String get onlineGallery_codexCategory => 'Category';

  @override
  String get onlineGallery_codexAllCategories => 'All categories';

  @override
  String get onlineGallery_codexUpdateBatch => 'Update batch';

  @override
  String get onlineGallery_codexMediaFilter => 'Images';

  @override
  String get onlineGallery_codexAllEntries => 'All entries';

  @override
  String get onlineGallery_codexWithImages => 'With images';

  @override
  String get onlineGallery_codexWithoutImages => 'Without images';

  @override
  String get onlineGallery_codexOffline => 'Offline cache';

  @override
  String get onlineGallery_codexContributors => 'Contributors and source';

  @override
  String onlineGallery_codexEntryCount(Object entries, Object images) {
    return '$entries entries · $images with images';
  }

  @override
  String get onlineGallery_codexNoImage => 'Entry without images';

  @override
  String get onlineGallery_codexNoImageDescription =>
      'This is a text-only entry. Its prompts and metadata remain fully available.';

  @override
  String get onlineGallery_codexAuthor => 'Author';

  @override
  String get onlineGallery_codexImageFile => 'Image file';

  @override
  String get onlineGallery_codexOriginalFile => 'Original file';

  @override
  String get onlineGallery_codexDeclaredSource => 'Data source';

  @override
  String get onlineGallery_codexPrompt => 'Positive prompt';

  @override
  String get onlineGallery_codexNegativePrompt => 'Negative prompt';

  @override
  String get onlineGallery_codexCharacterPrompts => 'Character prompts';

  @override
  String get onlineGallery_codexNote => 'Notes';

  @override
  String get onlineGallery_codexSendToGeneration => 'Send to Generate';

  @override
  String get onlineGallery_codexAddToQueue => 'Add to generation queue';

  @override
  String get onlineGallery_codexDownloadOriginal => 'Download current original';

  @override
  String get onlineGallery_codexOpenSource => 'Open source';

  @override
  String get onlineGallery_codexOpenOrigin => 'Open original page';

  @override
  String get onlineGallery_codexOpenSourceFailed =>
      'Could not open the declared source.';

  @override
  String get onlineGallery_codexBookLocked =>
      'This codex contains adult content. Select Questionable or Explicit in the rating filter to view it.';

  @override
  String get onlineGallery_codexNoData =>
      'No codex entries match these filters';

  @override
  String get onlineGallery_codexExternalFallback =>
      'The external source is unavailable. Showing the codex site\'s cached version.';

  @override
  String get onlineGallery_codexPreviousRelease =>
      'The current version is unavailable. Showing the previous verified release.';

  @override
  String get onlineGallery_codexCachedBadge => 'cached release';

  @override
  String get onlineGallery_codexUntitled => 'Untitled entry';

  @override
  String get onlineGallery_artistHunt => 'Artist chains only';

  @override
  String get onlineGallery_artistHuntTooltip =>
      'Show only images whose positive Prompt contains explicit artist: tags';

  @override
  String get onlineGallery_copyArtistChain => 'Copy artist chain';

  @override
  String get onlineGallery_copyPrompt => 'Copy prompt';

  @override
  String get onlineGallery_promptCopyDescription =>
      'Choose the original prompt categories to copy. Positive and negative content is separated into plain-text blocks.';

  @override
  String get onlineGallery_promptCopyCategoryHint =>
      'Copy tags from this source category';

  @override
  String get onlineGallery_promptCopyStructuredHint =>
      'Copy the original content of this prompt field';

  @override
  String onlineGallery_artistCount(Object count) {
    return '$count artists';
  }

  @override
  String get onlineGallery_artistHuntNoExactResults =>
      'No exact artist chains were found in the candidate works';

  @override
  String onlineGallery_artistHuntPartialFailure(Object count) {
    return '$count works could not be parsed. Retry to check them again.';
  }

  @override
  String get onlineGallery_artistHuntDetailFailed =>
      'None of the candidate work details could be parsed. Please retry.';

  @override
  String get onlineGallery_aiTagTimeRange => 'Time range';

  @override
  String get onlineGallery_aiTagAllTime => 'All';

  @override
  String get onlineGallery_aiTagCurrentMonthly => 'Live monthly ranking';

  @override
  String get onlineGallery_aiTagOlderMonthly => 'Older archive';

  @override
  String get onlineGallery_aiTagRankingProcessing =>
      'The ranking is being generated. Please try again shortly.';

  @override
  String get onlineGallery_sourceConfigUnavailable =>
      'Could not load source configuration. Check your connection and retry.';

  @override
  String get onlineGallery_sourceRateLimited =>
      'Too many requests. Please try again later.';

  @override
  String get onlineGallery_sourceTimeout =>
      'The request timed out. Check your connection.';

  @override
  String get onlineGallery_sourceNetworkError =>
      'Could not connect to this gallery source. Check your network or proxy.';

  @override
  String get onlineGallery_sourceRequestFailed =>
      'The request failed. Please try again later.';

  @override
  String onlineGallery_actionFailed(Object error) {
    return 'Action failed: $error';
  }

  @override
  String get onlineGallery_sourceMalformedResponse =>
      'The source response format has changed and cannot be parsed.';

  @override
  String get onlineGallery_detailNotFound =>
      'This work does not exist or has been removed.';

  @override
  String get onlineGallery_imageUnavailable =>
      'This image is currently unavailable.';

  @override
  String get onlineGallery_loadedAll => 'All items loaded';

  @override
  String get onlineGallery_retryAppend => 'Load failed. Click to retry';

  @override
  String onlineGallery_multipleImages(Object count) {
    return '$count images';
  }

  @override
  String get onlineGallery_views => 'Views';

  @override
  String get onlineGallery_downloadAllMedia =>
      'Download all images in this work';

  @override
  String get onlineGallery_copyAllTags => 'Copy all TAGs';

  @override
  String get onlineGallery_customCopyTags => 'Custom copy';

  @override
  String get promptCopy_exportTitle => 'Custom TAG copy';

  @override
  String get promptCopy_allPositive => 'All positive prompts';

  @override
  String get promptCopy_allNegative => 'All negative prompts';

  @override
  String get promptCopy_mainPositive => 'Main / global positive prompt';

  @override
  String get promptCopy_mainNegative => 'Main / global negative prompt';

  @override
  String get promptCopy_fixedPositive => 'Fixed positive prompts';

  @override
  String get promptCopy_fixedNegative => 'Fixed negative prompts';

  @override
  String promptCopy_characterPositive(int index) {
    return 'Character $index positive prompt';
  }

  @override
  String promptCopy_characterNegative(int index) {
    return 'Character $index negative prompt';
  }

  @override
  String get onlineGallery_gelbooruReadOnly => 'Read-only favorites';

  @override
  String get onlineGallery_gelbooruFavoritesSortHint =>
      'Sorted by post ID, newest first. This may differ from website favorite-time order.';

  @override
  String get tooltip_fullscreenEdit => 'Fullscreen Edit';

  @override
  String get tooltip_decreaseWeight => 'Decrease Weight [-5%]';

  @override
  String get tooltip_increaseWeight => 'Increase Weight [+5%]';

  @override
  String get tooltip_copy => 'Copy';

  @override
  String get tooltip_resetWeight => 'Click to reset to 100%';

  @override
  String get upscale_scale => 'Scale Factor';

  @override
  String get danbooru_loginTitle => 'Login Danbooru';

  @override
  String get danbooru_loginHint =>
      'Login with username and API Key to use favorites';

  @override
  String get danbooru_username => 'Username';

  @override
  String get danbooru_usernameHint => 'Enter Danbooru username';

  @override
  String get danbooru_usernameRequired => 'Please enter username';

  @override
  String get danbooru_apiKeyHint => 'Enter API Key';

  @override
  String get danbooru_apiKeyRequired => 'Please enter API Key';

  @override
  String get danbooru_howToGetApiKey => 'How to get API Key?';

  @override
  String get danbooru_loginSuccess => 'Login successful';

  @override
  String get gelbooru_configureTitle => 'Configure Gelbooru API';

  @override
  String get gelbooru_configureHint =>
      'Enter the User ID and API Key shown in your Gelbooru account settings. The app does not collect your password or browser cookies.';

  @override
  String get gelbooru_userId => 'User ID';

  @override
  String get gelbooru_userIdHint => 'Enter a positive numeric User ID';

  @override
  String get gelbooru_userIdRequired =>
      'Enter a valid positive numeric User ID';

  @override
  String get gelbooru_apiKeyHint => 'Enter API Key';

  @override
  String get gelbooru_apiKeyRequired => 'Enter an API Key';

  @override
  String get gelbooru_openAccountSettings => 'Open Gelbooru account settings';

  @override
  String get gelbooru_save => 'Verify and Save';

  @override
  String get gelbooru_saved => 'Gelbooru credentials saved';

  @override
  String get gelbooru_removeCredentials => 'Remove Credentials';

  @override
  String get gelbooru_invalidInput => 'Enter a valid User ID and API Key.';

  @override
  String get gelbooru_invalidCredentials =>
      'Gelbooru rejected these credentials. Check the User ID and API Key.';

  @override
  String get gelbooru_rateLimited => 'Too many requests. Try again later.';

  @override
  String get gelbooru_timeout =>
      'Verification timed out. Check your network connection.';

  @override
  String get gelbooru_serverError => 'Gelbooru is temporarily unavailable.';

  @override
  String get gelbooru_networkError =>
      'Could not connect to Gelbooru. Check your network or proxy settings.';

  @override
  String get gelbooru_malformedResponse =>
      'Gelbooru returned data that could not be parsed.';

  @override
  String get gelbooru_storageError =>
      'Gelbooru credentials could not be stored or read securely.';

  @override
  String get gelbooru_unknownError =>
      'Gelbooru verification failed. Try again later.';

  @override
  String get weight_title => 'Weight';

  @override
  String get tag_addTag => 'Add Tag';

  @override
  String get tagCategory_artist => 'Artist';

  @override
  String get tagCategory_copyright => 'Copyright';

  @override
  String get tagCategory_character => 'Character';

  @override
  String get tagCategory_meta => 'Meta';

  @override
  String get tagCategory_general => 'General';

  @override
  String get qualityTags_label => 'Quality';

  @override
  String get qualityTags_positive => 'Quality (Prompt)';

  @override
  String get qualityTags_negative => 'Quality (Undesired Content)';

  @override
  String get qualityTags_disabled => 'Quality tags disabled\nClick to enable';

  @override
  String get qualityTags_addToEnd => 'Add to prompt end:';

  @override
  String get qualityTags_naiDefault => 'NAI Default';

  @override
  String get qualityTags_naiDefaultStandard => 'NAI Default (Standard)';

  @override
  String get qualityTags_naiDefaultLight => 'NAI Default (Light)';

  @override
  String get qualityTags_none => 'None';

  @override
  String get qualityTags_addFromLibrary => 'Add from Library';

  @override
  String get qualityTags_selectFromLibrary => 'Select Quality Tag Entry';

  @override
  String get ucPreset_label => 'Undesired Content Preset';

  @override
  String get ucPreset_heavy => 'Heavy';

  @override
  String get ucPreset_light => 'Light';

  @override
  String get ucPreset_furryFocus => 'Furry';

  @override
  String get ucPreset_humanFocus => 'Human';

  @override
  String get ucPreset_none => 'None';

  @override
  String get ucPreset_disabled => 'Undesired content preset disabled';

  @override
  String get ucPreset_addToNegative => 'Add to Undesired Content:';

  @override
  String get ucPreset_nsfwHint =>
      '💡 To generate adult content, add nsfw to your prompt. The nsfw tag will be auto-removed from Undesired Content';

  @override
  String get ucPreset_addFromLibrary => 'Add from Library';

  @override
  String get ucPreset_selectFromLibrary => 'Select UC Entry';

  @override
  String get randomMode_enabledTip =>
      'Random mode enabled\nAuto-randomize prompt after each generation';

  @override
  String get randomMode_disabledTip =>
      'Random mode\nClick to auto-randomize prompts on generation';

  @override
  String get batchSize_title => 'Batch Size';

  @override
  String batchSize_tooltip(int count) {
    return '$count images per request';
  }

  @override
  String get batchSize_description => 'Number of images per API request';

  @override
  String batchSize_formula(int batchCount, int batchSize, int total) {
    return 'Total images = $batchCount × $batchSize = $total';
  }

  @override
  String get batchSize_hint =>
      'Larger batch = fewer requests, but longer wait per request';

  @override
  String get batchSize_costWarning => '⚠️ Batch size > 1 costs extra Anlas';

  @override
  String get warmup_networkCheck => 'Checking network connection...';

  @override
  String get warmup_networkCheck_noProxy =>
      'Cannot connect to NovelAI, please enable VPN or proxy settings';

  @override
  String get warmup_networkCheck_noSystemProxy =>
      'Proxy enabled but no system proxy detected, please enable VPN';

  @override
  String get warmup_networkCheck_manualIncomplete =>
      'Manual proxy config incomplete, please check settings';

  @override
  String get warmup_networkCheck_testing => 'Testing network connection...';

  @override
  String get warmup_networkCheck_testingProxy => 'Testing network via proxy...';

  @override
  String warmup_networkCheck_success(Object latency) {
    return 'Network connection OK (${latency}ms)';
  }

  @override
  String get warmup_networkCheck_timeout =>
      'Network check timeout, continuing offline';

  @override
  String warmup_networkCheck_attempt(Object attempt, Object maxAttempts) {
    return 'Checking network... (attempt $attempt/$maxAttempts)';
  }

  @override
  String get warmup_preparing => 'Preparing...';

  @override
  String get warmup_complete => 'Complete';

  @override
  String get warmup_danbooruAuth => 'Initializing Danbooru authentication...';

  @override
  String get warmup_loadingTranslation => 'Loading translation data...';

  @override
  String get warmup_initUnifiedDatabase => 'Initializing tag database...';

  @override
  String get warmup_initTagSystem => 'Initializing tag system...';

  @override
  String get warmup_loadingPromptConfig => 'Loading prompt config...';

  @override
  String get warmup_imageEditor => 'Initializing image editor...';

  @override
  String get warmup_database => 'Loading recent history...';

  @override
  String get warmup_network => 'Checking network connection...';

  @override
  String get warmup_fonts => 'Preloading fonts...';

  @override
  String get warmup_imageCache => 'Warming up image cache...';

  @override
  String get warmup_statistics => 'Loading statistics...';

  @override
  String get warmup_artistsSync => 'Syncing artists data...';

  @override
  String get warmup_subscription => 'Loading subscription info...';

  @override
  String get warmup_dataSourceCache => 'Initializing data source cache...';

  @override
  String get warmup_galleryFileCount => 'Scanning gallery files...';

  @override
  String get warmup_cooccurrenceData => 'Loading tag cooccurrence data...';

  @override
  String get warmup_group_basicUI => 'Initializing basic UI services...';

  @override
  String get warmup_group_basicUI_complete => 'Basic UI services ready';

  @override
  String get warmup_group_dataServices => 'Initializing data services...';

  @override
  String get warmup_group_dataServices_complete => 'Data services ready';

  @override
  String get warmup_group_networkServices => 'Initializing network services...';

  @override
  String get warmup_group_networkServices_complete => 'Network services ready';

  @override
  String get warmup_group_cacheServices => 'Initializing cache services...';

  @override
  String get warmup_group_cacheServices_complete => 'Cache services ready';

  @override
  String get warmup_cooccurrenceInit => 'Initializing cooccurrence data...';

  @override
  String get warmup_translationInit => 'Initializing translation data...';

  @override
  String get warmup_danbooruTagsInit => 'Initializing Danbooru tags...';

  @override
  String get warmup_dataMigration => 'Migrating Hive / Vibe / image data...';

  @override
  String warmup_dataMigrationFailed(Object details) {
    return 'Data migration failed: $details';
  }

  @override
  String get warmup_galleryDataSource => 'Initializing gallery index...';

  @override
  String get warmup_checkAndRecoverData => 'Checking data integrity...';

  @override
  String get warmup_group_dataSourceInitialization =>
      'Initializing data source services...';

  @override
  String get warmup_group_dataSourceInitialization_complete =>
      'Data source services ready';

  @override
  String warmup_fetchingTags(Object message) {
    return 'Syncing tags: $message';
  }

  @override
  String get warmup_fetchingTagDataFromServer =>
      'Fetching tag data from server...';

  @override
  String get warmup_fetchingGeneralTags => 'Fetching general tags...';

  @override
  String get warmup_fetchingCharacterTags => 'Fetching character tags...';

  @override
  String get warmup_fetchingCopyrightTags => 'Fetching copyright tags...';

  @override
  String get warmup_fetchingMetaTags => 'Fetching meta tags...';

  @override
  String get resolution_groupNormal => 'NORMAL';

  @override
  String get resolution_groupLarge => 'LARGE';

  @override
  String get resolution_groupWallpaper => 'WALLPAPER';

  @override
  String get resolution_groupSmall => 'SMALL';

  @override
  String get resolution_groupCustom => 'CUSTOM';

  @override
  String get resolution_typePortrait => 'Portrait';

  @override
  String get resolution_typeLandscape => 'Landscape';

  @override
  String get resolution_typeSquare => 'Square';

  @override
  String get resolution_typeCustom => 'Custom';

  @override
  String get resolution_width => 'Width';

  @override
  String get resolution_height => 'Height';

  @override
  String get generation_invalidResolution => 'Invalid resolution';

  @override
  String generation_invalidResolutionHint(
    int width,
    int height,
    int suggestedWidth,
    int suggestedHeight,
  ) {
    return '$width×$height cannot be used for generation. Both dimensions must be multiples of 64, neither side can exceed 4096, and the total pixel count cannot exceed 3,145,728. The nearest valid size is $suggestedWidth×$suggestedHeight.';
  }

  @override
  String get generation_invalidInpaintFrameHint =>
      'Keep the frame inside the image and paint a mask large enough to remain visible inside the frame at the output size.';

  @override
  String get generation_unreadableInpaintImageHint =>
      'The source image or mask could not be read. Reload the image or mask and try again.';

  @override
  String get generation_emptyInpaintMask =>
      'Inpaint mask is empty after sampling';

  @override
  String generation_emptyInpaintMaskHint(int gridSize) {
    return 'The mask is too thin or too small: nothing is left to repaint after sampling it on the $gridSize-pixel grid. Make the mask thicker or larger and try again.';
  }

  @override
  String get api_error_429 => 'Concurrency limit reached';

  @override
  String get api_error_429_hint =>
      'Too many requests. Please wait and try again (common with shared accounts)';

  @override
  String get api_error_401 => 'Authentication failed';

  @override
  String get api_error_401_hint =>
      'Token invalid or expired. Please login again';

  @override
  String get api_error_402 => 'Insufficient balance';

  @override
  String get api_error_402_hint =>
      'Insufficient Anlas. Please top up and try again';

  @override
  String get api_error_500 => 'Server error';

  @override
  String get api_error_500_hint =>
      'NovelAI server error. Please try again later';

  @override
  String get api_error_503 => 'Service unavailable';

  @override
  String get api_error_503_hint =>
      'Server is under maintenance or overloaded. Please try again later';

  @override
  String get api_error_timeout => 'Request timeout';

  @override
  String get api_error_timeout_hint =>
      'Network timeout. Please check your connection and try again';

  @override
  String get api_error_network => 'Network error';

  @override
  String get api_error_network_hint =>
      'Cannot connect to server. Please check your network';

  @override
  String get drop_processing => 'Processing image...';

  @override
  String get characterEditor_close => 'Close';

  @override
  String get characterEditor_clearAll => 'Clear All';

  @override
  String get characterEditor_clearAllTitle => 'Clear All Characters';

  @override
  String get characterEditor_clearAllConfirm =>
      'Are you sure you want to delete all characters? This action cannot be undone.';

  @override
  String get characterEditor_editing => 'Editing';

  @override
  String get characterEditor_nameHint => 'Enter character name';

  @override
  String get characterEditor_enabled => 'Enabled';

  @override
  String get characterEditor_promptHint => 'Enter prompt for this character...';

  @override
  String get characterEditor_negativePromptHint =>
      'Enter Undesired Content for this character...';

  @override
  String get characterCanvas_title => 'Character Positions';

  @override
  String get characterCanvas_aiChoice => 'AI\'s Choice';

  @override
  String get characterCanvas_custom => 'Custom';

  @override
  String get characterCanvas_aiHint =>
      'AI will place all characters automatically';

  @override
  String get characterCanvas_dragHint =>
      'Drag anchors to position characters; release to apply';

  @override
  String get characterCanvas_guide => 'Composition Guide';

  @override
  String get characterCanvas_guideNone => 'None';

  @override
  String get characterCanvas_guideThirds => 'Thirds';

  @override
  String get characterCanvas_guidePhi => 'Phi';

  @override
  String get characterCanvas_guideGrid => 'Grid';

  @override
  String get characterCanvas_guideColumns => 'Columns';

  @override
  String get characterCanvas_guideRows => 'Rows';

  @override
  String get characterEditor_genderFemale => 'Female';

  @override
  String get characterEditor_genderMale => 'Male';

  @override
  String get characterEditor_genderOther => 'Other';

  @override
  String get characterEditor_addFemale => 'F';

  @override
  String get characterEditor_addMale => 'M';

  @override
  String get characterEditor_addOther => 'Other';

  @override
  String get characterEditor_addFromLibrary => 'Library';

  @override
  String get characterEditor_moveUp => 'Move Up';

  @override
  String get characterEditor_moveDown => 'Move Down';

  @override
  String get toolbar_randomPrompt => 'Random Prompt';

  @override
  String get randomPromptToolsHiddenHint =>
      'Random prompt tools are hidden in Settings';

  @override
  String get toolbar_fullscreenEdit => 'Fullscreen Edit';

  @override
  String get toolbar_clear => 'Clear';

  @override
  String get toolbar_confirmClear => 'Confirm Clear';

  @override
  String get toolbar_settings => 'Settings';

  @override
  String get characterTooltip_disabledLabel => 'Disabled';

  @override
  String get characterTooltip_notSet => 'Not set';

  @override
  String get characterTooltip_previewTitle => 'Character preview';

  @override
  String characterTooltip_enabledSummary(int enabled, int total) {
    return '$enabled / $total enabled';
  }

  @override
  String tagLibrary_generatedCharacters(Object count) {
    return 'Generated $count characters';
  }

  @override
  String tagLibrary_generateFailed(Object error) {
    return 'Generation failed: $error';
  }

  @override
  String get randomPrompt_unsupportedModel =>
      'Official random wordlist unavailable';

  @override
  String get randomPrompt_unsupportedModelHint =>
      'No matching official NovelAI random recipe is available for this model. Select a supported NovelAI model or use one of your custom presets.';

  @override
  String get naiMode_noTags => 'No tags';

  @override
  String get naiAlgorithm_mainPrompt => 'Main Prompt';

  @override
  String tagGroup_tagCount(Object count) {
    return '$count tags';
  }

  @override
  String get addGroup_tagGroupTab => 'Tag Group';

  @override
  String get addGroup_displayNameLabel => 'Display Name (Optional)';

  @override
  String get addGroup_targetCategoryLabel => 'Target Category';

  @override
  String get addGroup_poolTab => 'Danbooru Pool';

  @override
  String globalSettings_saveFailed(Object error) {
    return 'Save failed: $error';
  }

  @override
  String get globalSettings_category_hairColor => 'Hair Color';

  @override
  String get globalSettings_category_eyeColor => 'Eye Color';

  @override
  String get globalSettings_category_hairStyle => 'Hair Style';

  @override
  String get globalSettings_category_expression => 'Expression';

  @override
  String get globalSettings_category_pose => 'Pose';

  @override
  String get globalSettings_category_clothing => 'Clothing';

  @override
  String get globalSettings_category_accessory => 'Accessory';

  @override
  String get globalSettings_category_bodyFeature => 'Body Feature';

  @override
  String get globalSettings_category_background => 'Background';

  @override
  String get globalSettings_category_scene => 'Scene';

  @override
  String get globalSettings_category_style => 'Style';

  @override
  String get nav_generate => 'Generate';

  @override
  String get nav_gallery => 'Library';

  @override
  String get nav_settings => 'Settings';

  @override
  String get sync_preparing => 'Preparing to sync...';

  @override
  String sync_fetching(Object category) {
    return 'Fetching $category...';
  }

  @override
  String get sync_processing => 'Processing data...';

  @override
  String get sync_saving => 'Saving...';

  @override
  String sync_completed(Object count) {
    return 'Sync completed, $count tags';
  }

  @override
  String sync_failed(Object error) {
    return 'Sync failed: $error';
  }

  @override
  String sync_extracting(Object poolName) {
    return 'Extracting $poolName tags...';
  }

  @override
  String get sync_merging => 'Merging tags...';

  @override
  String sync_fetching_tags(Object groupName) {
    return 'Fetching $groupName tag popularity...';
  }

  @override
  String get sync_filtering => 'Filtering tags...';

  @override
  String get sync_done => 'Sync completed';

  @override
  String get time_just_now => 'Just now';

  @override
  String time_minutes_ago(Object n) {
    return '$n minutes ago';
  }

  @override
  String time_hours_ago(Object n) {
    return '$n hours ago';
  }

  @override
  String time_days_ago(Object n) {
    return '$n days ago';
  }

  @override
  String get time_never_synced => 'Never synced';

  @override
  String get preset_resetToDefault => 'Reset to Default';

  @override
  String get newPresetDialog_title => 'Create New Preset';

  @override
  String get newPresetDialog_blank => 'Completely Blank';

  @override
  String get newPresetDialog_blankDesc =>
      'Create preset from scratch with no preset content';

  @override
  String get newPresetDialog_template => 'Based on Default Preset';

  @override
  String get newPresetDialog_templateDesc =>
      'Copy all settings from default preset as starting point';

  @override
  String get category_dialogTitle => 'Create Category';

  @override
  String get category_nameHint => 'Enter category name';

  @override
  String get category_nameRequired => 'Name is required';

  @override
  String get category_selectEmoji => 'Select Emoji';

  @override
  String get category_noRecentEmoji => 'No recent emojis';

  @override
  String get category_searchEmoji => 'Search emoji';

  @override
  String get characterCountConfig_title => 'Character Count Config';

  @override
  String get characterCountConfig_weight => 'Weight';

  @override
  String get characterCountConfig_solo => 'Solo';

  @override
  String get characterCountConfig_duo => 'Duo';

  @override
  String get characterCountConfig_trio => 'Trio';

  @override
  String get characterCountConfig_noHumans => 'No Humans';

  @override
  String get characterCountConfig_multiPerson => 'Multi-Person';

  @override
  String get characterCountConfig_customizable => 'Customizable';

  @override
  String get characterCountConfig_mainPrompt => 'Main Prompt';

  @override
  String get characterCountConfig_characterPrompt => 'Character Prompt';

  @override
  String get characterCountConfig_addTagOption => 'Add Character Tag';

  @override
  String get characterCountConfig_addMultiPersonCombo =>
      'Add Multi-Person Combo';

  @override
  String get characterCountConfig_displayName => 'Display Name';

  @override
  String get characterCountConfig_displayNameHint => 'e.g., Trap';

  @override
  String get characterCountConfig_mainPromptLabel => 'Main Prompt Tags';

  @override
  String get characterCountConfig_mainPromptHint =>
      'e.g., solo, 2girls, 1girl 1boy';

  @override
  String get characterCountConfig_personCount => 'Person Count:';

  @override
  String get characterCountConfig_slotConfig => 'Character Slot Config';

  @override
  String get characterCountConfig_slot => 'Slot';

  @override
  String get characterCountConfig_customSlots => 'Custom Slots';

  @override
  String get characterCountConfig_customSlotsTitle =>
      'Character Slot Management';

  @override
  String get characterCountConfig_customSlotsDesc =>
      'Add or remove available character slot options';

  @override
  String get characterCountConfig_addSlotHint => 'e.g., 1trap, 1futanari';

  @override
  String get characterCountConfig_slotExists => 'This slot already exists';

  @override
  String get randomManager_algorithmConfig => 'Algorithm Config';

  @override
  String get randomManager_characterCountWeight => 'Character Count Weight';

  @override
  String get randomManager_genderWeight => 'Gender Weight';

  @override
  String get randomManager_enableSeasonalWordlists =>
      'Enable Seasonal Wordlists';

  @override
  String get randomManager_enableSeasonalWordlistsDesc =>
      'Wordlists for Christmas, Halloween, and other special dates';

  @override
  String get randomManager_globalEmphasisProbability =>
      'Global Emphasis Probability';

  @override
  String get randomManager_tagGroupList => 'Tag Groups';

  @override
  String get randomManager_deleteTagGroupTitle => 'Delete Tag Group';

  @override
  String randomManager_deleteTagGroupConfirm(Object name) {
    return 'Delete tag group \"$name\"? This action cannot be undone.';
  }

  @override
  String randomManager_branchOutputBadge(String name) {
    return 'Output by a branch of “$name”';
  }

  @override
  String randomManager_branchOutputBadgeMultiple(String name, int count) {
    return 'Output by $count branches, including “$name”';
  }

  @override
  String get randomManager_branchOutputTooltip =>
      'This group is not drawn on its own; it is output only when a branch that references it is chosen. It returns to normal drawing once those branches are disabled or deleted. Tap to open the branch.';

  @override
  String randomManager_deleteBranchTargetWarning(String names) {
    return 'Branches of “$names” reference this group. After deletion, that entry in those branches will show as unavailable.';
  }

  @override
  String randomManager_tagGroupCount(Object count) {
    return '$count tag groups';
  }

  @override
  String get randomManager_categories => 'Categories';

  @override
  String get randomManager_addTagGroup => 'Add Tag Group';

  @override
  String get randomManager_addCategory => 'Add Category';

  @override
  String get randomManager_noCategories => 'No categories';

  @override
  String get randomManager_noCategoriesHint =>
      'Click \"Add Category\" to start configuring';

  @override
  String get randomManager_globalPeopleSettings => 'Global Character Settings';

  @override
  String get randomManager_importPreset => 'Import Preset';

  @override
  String get randomManager_importPresetSubtitle =>
      'Import random config preset from JSON text';

  @override
  String get randomManager_exportCurrentPreset => 'Export Current Preset';

  @override
  String get randomManager_noPresetSelected => 'No preset selected';

  @override
  String get randomManager_selectPresetFirst => 'Please select a preset first';

  @override
  String get randomManager_defaultPresetReadonly =>
      'Default presets are read-only. Create or copy a custom preset first.';

  @override
  String randomManager_presetImported(Object name) {
    return 'Imported preset \"$name\"';
  }

  @override
  String get randomManager_defaultPreset => 'NovelAI Official Preset';

  @override
  String get randomManager_femaleClothing => 'Female Clothing';

  @override
  String get randomManager_maleClothing => 'Male Clothing';

  @override
  String get randomManager_generalClothing => 'General Clothing';

  @override
  String get randomManager_femaleBodyType => 'Female Body Type';

  @override
  String get randomManager_maleBodyType => 'Male Body Type';

  @override
  String get randomManager_generalBodyType => 'General Body Type';

  @override
  String get randomManager_soloFemale => 'Female';

  @override
  String get randomManager_soloMale => 'Male';

  @override
  String get randomManager_duoGirls => 'Two Girls';

  @override
  String get randomManager_duoMixed => 'Girl and Boy';

  @override
  String get randomManager_duoBoys => 'Two Boys';

  @override
  String get randomManager_trioGirls => 'Three Girls';

  @override
  String get randomManager_trioTwoGirlsOneBoy => 'Two Girls and One Boy';

  @override
  String get randomManager_trioOneGirlTwoBoys => 'One Girl and Two Boys';

  @override
  String get randomManager_trioBoys => 'Three Boys';

  @override
  String get randomManager_noHumanScene => 'No-Human Scene';

  @override
  String randomManager_presetCreated(Object name) {
    return 'Created preset \"$name\"';
  }

  @override
  String randomManager_deletePresetConfirm(Object name) {
    return 'Delete \"$name\"? This cannot be undone.';
  }

  @override
  String get randomManager_syncCompleted => 'Danbooru tags synced';

  @override
  String randomManager_syncFailed(Object error) {
    return 'Sync failed: $error';
  }

  @override
  String get randomManager_resetDefaultTitle => 'Reset to Default';

  @override
  String get randomManager_resetDefaultContent =>
      'Restore the official default configuration.\nCustom tag groups will be kept but disabled.';

  @override
  String get randomManager_resetDefaultConfirm => 'Reset';

  @override
  String get randomManager_resetDefaultDone => 'Reset to default configuration';

  @override
  String get randomManager_importExport => 'Import / Export';

  @override
  String get randomManager_syncDanbooruTags => 'Sync Danbooru Tags';

  @override
  String get randomManager_unknownError => 'Unknown error';

  @override
  String get randomManager_readOnlyMode => 'Read-only Mode';

  @override
  String get randomManager_readOnlyTooltip =>
      'The current preset is a default preset, so all configuration items are locked';

  @override
  String get randomManager_global => 'Global';

  @override
  String randomManager_addTagGroupSubtitle(Object category) {
    return 'Add to \"$category\"';
  }

  @override
  String get randomManager_tagGroupName => 'Tag Group Name';

  @override
  String get randomManager_tagGroupNameHint => 'Enter tag group name';

  @override
  String get randomManager_tagGroupNameRequired =>
      'Please enter a tag group name';

  @override
  String get randomManager_customTab => 'Custom';

  @override
  String get randomManager_tagList => 'Tag List';

  @override
  String get randomManager_tagListHelp =>
      'One tag per line. Supports tag or tag:weight.';

  @override
  String get randomManager_searchTagGroup => 'Search Tag Group...';

  @override
  String get randomManager_searchPool => 'Search Pool...';

  @override
  String randomManager_itemCount(Object count) {
    return '$count items';
  }

  @override
  String get randomManager_noMatchingTagGroup => 'No matching Tag Groups found';

  @override
  String get randomManager_noMatchingPool => 'No matching Pools found';

  @override
  String get randomManager_cannotLoadPreview => 'Unable to load preview';

  @override
  String get randomManager_openInDanbooru => 'View in Danbooru';

  @override
  String get randomManager_editTagGroup => 'Edit Tag Group';

  @override
  String get randomManager_basicTab => 'Basic';

  @override
  String randomManager_tagsTab(Object count) {
    return 'Tags ($count)';
  }

  @override
  String get randomManager_diyAbilitiesTab => 'DIY Capabilities';

  @override
  String get randomManager_selectionSingle => 'Single';

  @override
  String get randomManager_selectionSingleDesc => 'Weighted random single pick';

  @override
  String get randomManager_selectionAll => 'All';

  @override
  String get randomManager_selectionAllDesc => 'Select all tags';

  @override
  String get randomManager_selectionMultipleCount => 'Multiple Count';

  @override
  String get randomManager_selectionMultipleCountDesc =>
      'Select a specified count';

  @override
  String get randomManager_selectionMultipleProbability =>
      'Multiple Probability';

  @override
  String get randomManager_selectionMultipleProbabilityDesc =>
      'Evaluate each tag independently';

  @override
  String get randomManager_selectionSequential => 'Sequential';

  @override
  String get randomManager_selectionSequentialDesc =>
      'Keep state across batches';

  @override
  String get randomManager_noTags => 'No tags';

  @override
  String get randomManager_conditionalBranch => 'Conditional Branch';

  @override
  String get randomManager_conditionalBranchDesc =>
      'Choose different tag subsets based on variable values';

  @override
  String get randomManager_dependencyConfig => 'Dependency Config';

  @override
  String get randomManager_dependencyConfigDesc =>
      'Make count selection depend on other category values';

  @override
  String get randomManager_visibilityRules => 'Visibility Rules';

  @override
  String get randomManager_visibilityRulesDesc =>
      'Decide whether to generate based on composition';

  @override
  String get randomManager_timeCondition => 'Time Condition';

  @override
  String get randomManager_timeConditionDesc =>
      'Enable within a specific date range';

  @override
  String get randomManager_postProcessRules => 'Post-process Rules';

  @override
  String get randomManager_postProcessRulesDesc =>
      'Remove conflicts based on selected tags';

  @override
  String get randomManager_emphasisProbability => 'Emphasis Probability';

  @override
  String get randomManager_probability => 'Probability';

  @override
  String get randomManager_selectionMode => 'Selection Mode';

  @override
  String get randomManager_previewGeneration => 'Output Preview';

  @override
  String get randomManager_generating => 'Generating';

  @override
  String get randomManager_generate => 'Generate Sample';

  @override
  String get randomManager_generationFailed => 'Generation Failed';

  @override
  String get randomManager_copy => 'Copy All';

  @override
  String get randomManager_regenerate => 'Generate Another';

  @override
  String get randomManager_copiedToClipboard => 'Copied to clipboard';

  @override
  String get randomManager_selectPresetRequired => 'Please select a preset';

  @override
  String randomManager_characterCountLabel(Object count) {
    return '$count characters';
  }

  @override
  String randomManager_tagCountLabel(Object count) {
    return '$count tags';
  }

  @override
  String get randomManager_previewHint => 'No sample generated yet';

  @override
  String get randomManager_moreActions => 'More Actions';

  @override
  String get scope_character => 'Char';

  @override
  String get scope_all => 'Both';

  @override
  String get vibeParseFailed => 'Failed to parse Vibe file';

  @override
  String get localGallery_progressiveLoadError => 'Failed to load image';

  @override
  String get localGallery_noImagesFound => 'No images found';

  @override
  String get localGallery_unknownError => 'Unknown error';

  @override
  String localGallery_loadFailed(Object error) {
    return 'Load failed: $error';
  }

  @override
  String get localGallery_indexingLocalImages => 'Indexing local images...';

  @override
  String get localGallery_emptyTitle => 'No local images';

  @override
  String get localGallery_emptyScopeTitle => 'No images here yet';

  @override
  String get localGallery_emptySubtitle =>
      'Generated images will be saved here';

  @override
  String get localGallery_noMatchingResults => 'No matching results';

  @override
  String get localGallery_loadingGroupedImages => 'Loading grouped images...';

  @override
  String localGallery_jumpedToMonth(Object year, Object month) {
    return 'Jumped to $year-$month';
  }

  @override
  String get localGallery_title => 'Local Gallery';

  @override
  String get localGallery_allImages => 'All Images';

  @override
  String get localGallery_categoryPanelTitle => 'Categories';

  @override
  String get localGallery_searchFilenamePromptPlaceholder =>
      'Search filename/Prompt; comma-separated terms are matched together...';

  @override
  String get localGallery_selectCurrentPage => 'Select Page';

  @override
  String get localGallery_deselectCurrentPage => 'Deselect Page';

  @override
  String get localGallery_selectAllResults => 'Select All';

  @override
  String get localGallery_deselectAllResults => 'Deselect All';

  @override
  String get localGallery_moveSelected => 'Move';

  @override
  String get localGallery_packSelected => 'Pack';

  @override
  String get localGallery_editMetadata => 'Edit Tags';

  @override
  String get localGallery_switchToGridView => 'Switch to grid view';

  @override
  String get localGallery_switchToDateGroupedView =>
      'Switch to date grouped view';

  @override
  String get localGallery_openFilterPanel => 'Open filter panel';

  @override
  String get localGallery_hideCategoryPanel => 'Hide category panel';

  @override
  String get localGallery_showCategoryPanel => 'Show category panel';

  @override
  String get localGallery_enterSelectionMode => 'Enter selection mode';

  @override
  String get localGallery_refreshTooltip =>
      'Refresh gallery\n\nAutomatically detects new or changed images and updates the index';

  @override
  String get localGallery_tagIntersection => 'Tag Intersection';

  @override
  String get localGallery_createCategoryTitle => 'New Category';

  @override
  String get localGallery_createCategoryHint => 'Enter category name';

  @override
  String get localGallery_createCategoryConfirm => 'Create';

  @override
  String get localGallery_createSubCategoryTitle => 'New Subcategory';

  @override
  String get localGallery_showInFolder => 'Show in Folder';

  @override
  String get localGallery_promptCopied => 'Prompt copied';

  @override
  String get localGallery_seedCopied => 'Seed copied';

  @override
  String localGallery_confirmDeleteImageContent(Object name) {
    return 'Delete image \"$name\"?\n\nThis cannot be undone.';
  }

  @override
  String get localGallery_imageDeleted => 'Image deleted';

  @override
  String localGallery_deleteCleanupFailed(Object error) {
    return 'The image files are gone. Cleanup of their gallery records failed. $error';
  }

  @override
  String get localGallery_deleteRegistryCleanupFailed =>
      'The derivative records could not be cleared.';

  @override
  String get localGallery_deleteIndexCleanupFailed =>
      'The gallery records could not be updated.';

  @override
  String localGallery_deleteFailed(Object error) {
    return 'Delete failed: $error';
  }

  @override
  String get localGallery_categoryDeleteContent =>
      'Delete this category? The folder and its contents will be kept.';

  @override
  String get localGallery_protectedDeleteCategoryTitle =>
      'Protected Mode: Confirm Category Deletion';

  @override
  String get localGallery_protectedDeleteCategoryContent =>
      'This will delete the category record. The folder and its contents will be kept. Confirm again.';

  @override
  String get localGallery_confirmDelete => 'Confirm Delete';

  @override
  String get localGallery_confirmMoveImageTitle =>
      'Protected Mode: Confirm Image Move';

  @override
  String get localGallery_confirmMoveImageContent =>
      'This will move the image to the target category folder. Confirm this was not an accidental drag.';

  @override
  String get localGallery_confirmMove => 'Confirm Move';

  @override
  String get localGallery_imageMovedToCategory => 'Image moved to category';

  @override
  String get localGallery_saveDirectoryNotSet => 'Save directory is not set';

  @override
  String get localGallery_folderNotFound => 'Folder not found';

  @override
  String localGallery_openFolderFailed(Object error) {
    return 'Failed to open folder: $error';
  }

  @override
  String get localGallery_protectedDeleteTitle =>
      'Protected Mode: Confirm Delete Again';

  @override
  String localGallery_protectedDeleteImagesContent(Object count) {
    return 'This will permanently delete $count local image files. This cannot be undone.';
  }

  @override
  String get localGallery_protectedBulkMoveTitle =>
      'Protected Mode: Confirm Bulk Move';

  @override
  String localGallery_protectedBulkMoveContent(Object count) {
    return 'This will move $count local image files to the target category. Confirm this is not a mistake.';
  }

  @override
  String localGallery_importParamsFailed(Object error) {
    return 'Failed to import parameters: $error';
  }

  @override
  String localGallery_protectedDeleteImageContent(Object name) {
    return 'This will permanently delete image \"$name\". This cannot be undone.';
  }

  @override
  String get localGallery_saveZipArchive => 'Save ZIP Archive';

  @override
  String get localGallery_zipMetadataTitle => 'Export ZIP';

  @override
  String get localGallery_zipMetadataDescription =>
      'Choose whether images in the ZIP keep their embedded metadata. Original files will not be changed.';

  @override
  String get localGallery_zipIncludeMetadata => 'Keep metadata';

  @override
  String get localGallery_zipIncludeMetadataDescription =>
      'Pack the original image files without changes.';

  @override
  String get localGallery_zipExcludeMetadata => 'Remove all metadata';

  @override
  String get localGallery_zipExcludeMetadataDescription =>
      'Create sanitized copies for the ZIP, removing PNG text chunks, EXIF, and NovelAI stealth watermark data.';

  @override
  String bulkMetadataEdit_title(Object count) {
    return 'Edit Tags for $count Images';
  }

  @override
  String get bulkMetadataEdit_tagsToAdd => 'Tags to Add';

  @override
  String get bulkMetadataEdit_tagsToAddHint => 'Enter tags to add...';

  @override
  String get bulkMetadataEdit_tagsToRemove => 'Tags to Remove';

  @override
  String get bulkMetadataEdit_tagsToRemoveHint => 'Enter tags to remove...';

  @override
  String get bulkMetadataEdit_noChanges =>
      'Add at least one tag to add or remove';

  @override
  String localGallery_packingImages(Object count) {
    return 'Packing $count images...';
  }

  @override
  String localGallery_packedImages(Object count) {
    return 'Packed $count images';
  }

  @override
  String localGallery_packingProgress(Object current, Object total) {
    return 'Packing $current of $total images...';
  }

  @override
  String get localGallery_packPartialTitle => 'Some images were not exported';

  @override
  String localGallery_packedImagesWithFailures(Object exported, Object failed) {
    return 'ZIP created with $exported images; $failed images could not be included';
  }

  @override
  String get localGallery_packFailed => 'Failed to pack images';

  @override
  String localGallery_packFailedWithDetails(Object error) {
    return 'Failed to create ZIP: $error';
  }

  @override
  String get localGallery_packAlreadyInProgress =>
      'A ZIP export is already in progress';

  @override
  String get localGallery_imageFileMissing => 'Image file does not exist';

  @override
  String get localGallery_sentToImageToImage => 'Image sent to Image2Image';

  @override
  String localGallery_sendFailed(Object error) {
    return 'Send failed: $error';
  }

  @override
  String get localGallery_sentToReversePrompt => 'Image sent to reverse prompt';

  @override
  String localGallery_sendToKritaFailed(Object error) {
    return 'Failed to send to Krita: $error';
  }

  @override
  String get localGallery_sendToImg2Img => 'Send to Image2Image';

  @override
  String get localGallery_moreImageActions => 'More image actions';

  @override
  String get localGallery_sendToReversePrompt => 'Send to Reverse Prompt';

  @override
  String get localGallery_sendToStyleTransfer => 'Send to Vibe Transfer';

  @override
  String get localGallery_sendToPreciseReference => 'Send to Precise Reference';

  @override
  String get localGallery_sendToKrita => 'Send to Krita';

  @override
  String get localGallery_importImageMetadata => 'Import Image Metadata';

  @override
  String get localGallery_copyPrompt => 'Copy Prompt';

  @override
  String get localGallery_copySeed => 'Copy Seed';

  @override
  String get localGallery_dragToShare => 'Drag to share';

  @override
  String get localGallery_moveToRoot => 'Move to Root';

  @override
  String get localGallery_cachingMetadata => 'Caching metadata...';

  @override
  String get localGallery_metadataCacheStats => 'Metadata Cache Stats';

  @override
  String get localGallery_totalImages => 'Total Images';

  @override
  String get localGallery_withMetadata => 'With Metadata';

  @override
  String get localGallery_skipped => 'Skipped';

  @override
  String get localGallery_remaining => 'Remaining';

  @override
  String get localGallery_clearFilters => 'Clear filters';

  @override
  String get slideshow_of => 'of';

  @override
  String get slideshow_play => 'Play';

  @override
  String get slideshow_pause => 'Pause';

  @override
  String get slideshow_previous => 'Previous';

  @override
  String get slideshow_next => 'Next';

  @override
  String get slideshow_exit => 'Exit (Esc)';

  @override
  String get slideshow_noImages => 'No images to display';

  @override
  String get slideshow_keyboardHint =>
      'Use ← → to navigate, Space to play/pause, Esc to exit';

  @override
  String get comparison_noImages => 'No images to display';

  @override
  String get comparison_tooManyImages => 'Too many images';

  @override
  String get comparison_maxImages => 'Maximum 4 images allowed for comparison';

  @override
  String get comparison_followMouse => 'Follow mouse';

  @override
  String get comparison_followMouseHint =>
      'Move the mouse to position the comparison divider. Drag the image to pan.';

  @override
  String get comparison_close => 'Close comparison';

  @override
  String get comparison_zoomHint => 'Pinch or scroll to zoom independently';

  @override
  String get comparison_loadError => 'Failed to load image';

  @override
  String get statistics_title => 'Statistics';

  @override
  String get statistics_noData => 'No statistics available';

  @override
  String get statistics_generateFirst => 'Generate some images first';

  @override
  String get statistics_totalImages => 'Total Images';

  @override
  String get statistics_totalSize => 'Total Size';

  @override
  String get statistics_favorites => 'Favorites';

  @override
  String get statistics_parameterDistribution => 'Parameter Distribution';

  @override
  String get statistics_parameterOther => 'Other';

  @override
  String get statistics_additionalStats => 'Additional Statistics';

  @override
  String get statistics_averageFileSize => 'Average File Size';

  @override
  String get statistics_withMetadata => 'Images with Metadata';

  @override
  String get statistics_justNow => 'Just now';

  @override
  String statistics_minutesAgo(Object count) {
    return '$count minutes ago';
  }

  @override
  String statistics_hoursAgo(Object count) {
    return '$count hours ago';
  }

  @override
  String statistics_daysAgo(Object count) {
    return '$count days ago';
  }

  @override
  String get statistics_anlasCost => 'Anlas Cost';

  @override
  String get statistics_totalAnlasCost => 'Total Cost';

  @override
  String get statistics_avgDailyCost => 'Daily Average';

  @override
  String get statistics_noAnlasData => 'No Anlas consumption data';

  @override
  String get statistics_noAnlasInPeriod =>
      'No Anlas consumption in this period';

  @override
  String get statistics_periodSelectorTooltip => 'Select statistics period';

  @override
  String get statistics_periodWeek => 'Last week';

  @override
  String get statistics_periodMonth => 'Last month';

  @override
  String get statistics_periodThreeMonths => 'Last 3 months';

  @override
  String get statistics_periodYear => 'Last year';

  @override
  String get statistics_periodAll => 'All time';

  @override
  String get statistics_periodCustom => 'Custom days';

  @override
  String statistics_periodDays(int count) {
    return 'Last $count days';
  }

  @override
  String statistics_periodSummary(String start, String end, int count) {
    return '$start to $end · $count days';
  }

  @override
  String statistics_partialCoverage(String date, int count) {
    return 'Available records begin on $date. The daily average uses the available $count days.';
  }

  @override
  String get statistics_customPeriodTitle => 'Custom statistics period';

  @override
  String get statistics_customDaysHint => 'Number of days';

  @override
  String statistics_customDaysError(int max) {
    return 'Enter an integer from 1 to $max';
  }

  @override
  String get statistics_daysUnit => 'days';

  @override
  String get statistics_peakActivity => 'Peak Activity';

  @override
  String get statistics_timeMorning => 'Morning';

  @override
  String get statistics_timeAfternoon => 'Afternoon';

  @override
  String get statistics_timeEvening => 'Evening';

  @override
  String get statistics_timeNight => 'Night';

  @override
  String get localGallery_advancedFilters => 'Advanced Filters';

  @override
  String get localGallery_filterByModel => 'Filter by Model';

  @override
  String get localGallery_filterBySampler => 'Filter by Sampler';

  @override
  String get localGallery_filterBySteps => 'Filter by Steps';

  @override
  String get localGallery_filterByCfg => 'Filter by CFG Scale';

  @override
  String get localGallery_filterByResolution => 'Filter by Resolution';

  @override
  String get localGallery_filterSubtitle =>
      'Precisely filter your image collection';

  @override
  String get localGallery_modelHint => 'Enter model name...';

  @override
  String get localGallery_samplerHint => 'Enter sampler name...';

  @override
  String get localGallery_resolutionHint => 'Width x height (e.g. 1024x1024)';

  @override
  String get localGallery_activeFiltersSet => 'Filters set';

  @override
  String get localGallery_applyFilters => 'Apply Filters';

  @override
  String get localGallery_resetAdvancedFilters => 'Reset Advanced Filters';

  @override
  String get bulkExport_format => 'Format';

  @override
  String get bulkExport_jsonFormat => 'JSON';

  @override
  String get bulkExport_csvFormat => 'CSV';

  @override
  String get localGallery_group_today => 'Today';

  @override
  String get localGallery_group_yesterday => 'Yesterday';

  @override
  String get localGallery_group_thisWeek => 'This Week';

  @override
  String get localGallery_group_earlier => 'Earlier';

  @override
  String localGallery_cannotOpenFolder(Object error) {
    return 'Cannot open folder: $error';
  }

  @override
  String get localGallery_permissionRequiredTitle =>
      'Storage Permission Required';

  @override
  String get localGallery_permissionRequiredContent =>
      'Local gallery needs storage permission to scan your generated images.\n\nPlease grant permission in settings and try again.';

  @override
  String get localGallery_openSettings => 'Open Settings';

  @override
  String get localGallery_firstTimeTipTitle => 'Tips';

  @override
  String get localGallery_firstTimeTipContent =>
      'Right-click (desktop) or long-press (mobile) on images to:\n\n• Copy Prompt\n• Copy Seed\n• View full metadata';

  @override
  String get localGallery_gotIt => 'Got it';

  @override
  String get localGallery_undone => 'Undone';

  @override
  String get localGallery_redone => 'Redone';

  @override
  String localGallery_undoneWithMissing(int count) {
    return 'Undone, except for $count images that were moved or deleted';
  }

  @override
  String localGallery_redoneWithMissing(int count) {
    return 'Redone, except for $count images that were moved or deleted';
  }

  @override
  String get localGallery_confirmBulkDelete => 'Confirm Bulk Delete';

  @override
  String localGallery_confirmBulkDeleteContent(Object count) {
    return 'Are you sure you want to delete $count selected images?\n\nThis will permanently remove them from the file system and cannot be undone.';
  }

  @override
  String localGallery_deletedImages(Object count) {
    return 'Deleted $count images';
  }

  @override
  String get localGallery_noCategoriesAvailable =>
      'No categories available, please create a category first';

  @override
  String get localGallery_moveToCategory => 'Move to Category';

  @override
  String get localGallery_albumSectionTitle => 'Albums';

  @override
  String get localGallery_folderSectionTitle => 'Folders';

  @override
  String get localGallery_albumEmptyHint =>
      'No albums yet. Create one with the button on the right.';

  @override
  String get localGallery_createAlbum => 'New Album';

  @override
  String get localGallery_createSubAlbum => 'New Sub-album';

  @override
  String get localGallery_moveAlbumToRoot => 'Move to Root';

  @override
  String get localGallery_moveAlbumUp => 'Move Up One Level';

  @override
  String get localGallery_moveCategoryUp => 'Move Up One Level';

  @override
  String get localGallery_createAlbumTitle => 'New Album';

  @override
  String get localGallery_createSubAlbumTitle => 'New Sub-album';

  @override
  String get localGallery_createAlbumHint => 'Enter album name';

  @override
  String get localGallery_deleteAlbumTitle => 'Delete Album';

  @override
  String get localGallery_deleteAlbumContent =>
      'This deletes the album; image files are not affected and sub-albums are promoted to root.';

  @override
  String get localGallery_addedToAlbum => 'Added to album';

  @override
  String get localGallery_albumAddFailed => 'Failed to add to album';

  @override
  String get localGallery_albumSelectTitle => 'Add to Album';

  @override
  String get localGallery_addToAlbum => 'Add to Album';

  @override
  String get localGallery_removeFromAlbum => 'Remove from Album';

  @override
  String localGallery_removedFromAlbum(Object count) {
    return 'Removed $count images';
  }

  @override
  String get localGallery_albumNoMembers =>
      'Selected images are not in this album';

  @override
  String localGallery_addedToAlbumWithName(Object count, Object name) {
    return 'Added $count images to \'$name\'';
  }

  @override
  String localGallery_imageCount(Object count) {
    return '$count images';
  }

  @override
  String localGallery_movedImages(Object count) {
    return 'Moved $count images';
  }

  @override
  String get brushPreset_selectHint => 'Double tap to select this brush preset';

  @override
  String get brushPreset_pencil => 'Pencil';

  @override
  String get brushPreset_fine => 'Fine Brush';

  @override
  String get brushPreset_standard => 'Standard Brush';

  @override
  String get brushPreset_soft => 'Soft Brush';

  @override
  String get brushPreset_airbrush => 'Airbrush';

  @override
  String get brushPreset_marker => 'Marker';

  @override
  String get brushPreset_thick => 'Thick Brush';

  @override
  String get brushPreset_smudge => 'Smudge Brush';

  @override
  String bulkProgress_progress(Object current, Object total) {
    return 'Processing $current of $total';
  }

  @override
  String bulkProgress_success(Object count) {
    return '$count succeeded';
  }

  @override
  String bulkProgress_failed(Object count) {
    return '$count failed';
  }

  @override
  String get bulkProgress_errors => 'Errors:';

  @override
  String bulkProgress_moreErrors(Object count) {
    return '...and $count more errors';
  }

  @override
  String bulkProgress_completed(Object count) {
    return '$count items completed';
  }

  @override
  String bulkProgress_completedWithErrors(Object success, Object failed) {
    return '$success succeeded, $failed failed';
  }

  @override
  String get bulkProgress_title_delete => 'Deleting Images';

  @override
  String get bulkProgress_title_export => 'Exporting Metadata';

  @override
  String get bulkProgress_title_metadataEdit => 'Editing Metadata';

  @override
  String get bulkProgress_title_addToCollection => 'Adding to Collection';

  @override
  String get bulkProgress_title_removeFromCollection =>
      'Removing from Collection';

  @override
  String get bulkProgress_title_toggleFavorite => 'Updating Favorites';

  @override
  String get bulkProgress_title_default => 'Processing';

  @override
  String get bulkProgress_continueInBackground => 'Continue in background';

  @override
  String get bulkProgress_operationAlreadyInProgress =>
      'Another batch operation is already in progress';

  @override
  String bulkProgress_errorDeleteFailed(String error) {
    return 'Failed to delete images: $error';
  }

  @override
  String get bulkProgress_errorNoImagesToExport => 'No images to export';

  @override
  String get bulkProgress_errorExportFailed => 'Export failed';

  @override
  String bulkProgress_errorExportFailedWithDetails(String error) {
    return 'Export failed: $error';
  }

  @override
  String get bulkProgress_errorNoMetadataChanges =>
      'Enter at least one tag to add or remove';

  @override
  String bulkProgress_errorMetadataEditFailed(String error) {
    return 'Failed to edit image metadata: $error';
  }

  @override
  String bulkProgress_errorFavoriteFailed(String error) {
    return 'Failed to update favorites: $error';
  }

  @override
  String get bulkProgress_errorNoImagesForCollection =>
      'No images to add to the collection';

  @override
  String bulkProgress_errorAddToCollectionFailed(String error) {
    return 'Failed to add images to the collection: $error';
  }

  @override
  String get bulkProgress_errorNothingToUndo => 'There is no operation to undo';

  @override
  String bulkProgress_errorUndoFailed(String error) {
    return 'Undo failed: $error';
  }

  @override
  String get bulkProgress_errorNothingToRedo => 'There is no operation to redo';

  @override
  String bulkProgress_errorRedoFailed(String error) {
    return 'Redo failed: $error';
  }

  @override
  String bulkProgress_replayIncomplete(int count) {
    return '$count images were not updated. You can try again.';
  }

  @override
  String get collectionSelect_filterHint => 'Search collections...';

  @override
  String get statistics_chartTopTags => 'Top Tags';

  @override
  String get statistics_chartAspectRatio => 'Aspect Ratio Distribution';

  @override
  String get statistics_chartActivityHeatmap => 'Activity Heatmap';

  @override
  String get statistics_chartHourlyDistribution => 'Hourly Distribution';

  @override
  String get statistics_chartWeekdayDistribution => 'Weekday Distribution';

  @override
  String get statistics_aspectSquare => 'Square';

  @override
  String get statistics_aspectLandscape => 'Landscape';

  @override
  String get statistics_aspectPortrait => 'Portrait';

  @override
  String get statistics_aspectOther => 'Other';

  @override
  String get statistics_refresh => 'Refresh';

  @override
  String get statistics_retry => 'Retry';

  @override
  String statistics_error(Object error) {
    return 'Error: $error';
  }

  @override
  String get statistics_mostActiveDay => 'Most Active Day';

  @override
  String get statistics_leastActiveDay => 'Least Active Day';

  @override
  String get statistics_sunday => 'Sun';

  @override
  String get statistics_monday => 'Mon';

  @override
  String get statistics_tuesday => 'Tue';

  @override
  String get statistics_wednesday => 'Wed';

  @override
  String get statistics_thursday => 'Thu';

  @override
  String get statistics_friday => 'Fri';

  @override
  String get statistics_saturday => 'Sat';

  @override
  String get fixedTags_label => 'Fixed Tags';

  @override
  String get fixedTags_enabled => 'Enabled';

  @override
  String get fixedTags_enabledOnly => 'Enabled only';

  @override
  String get fixedTags_empty => 'No fixed tags';

  @override
  String get fixedTags_emptyHint =>
      'Click the button below to add fixed tags, they will be automatically applied to your prompts';

  @override
  String get fixedTags_manage => 'Manage Fixed Tags';

  @override
  String get fixedTags_add => 'Add';

  @override
  String get fixedTags_edit => 'Edit Fixed Tag';

  @override
  String get fixedTags_openLibrary => 'Open Library';

  @override
  String get fixedTags_prefix => 'Prefix';

  @override
  String get fixedTags_suffix => 'Suffix';

  @override
  String get fixedTags_weight => 'Weight';

  @override
  String get fixedTags_position => 'Position';

  @override
  String get fixedTags_name => 'Name';

  @override
  String get fixedTags_nameHint => 'Enter a display name (optional)';

  @override
  String get fixedTags_content => 'Content';

  @override
  String get fixedTags_contentHint =>
      'Enter prompt content, NAI syntax supported';

  @override
  String get fixedTags_syntaxHelp =>
      'Supports NAI syntax for weight enhancement/reduction and tag alternation';

  @override
  String get fixedTags_linkedFromLibrary =>
      'Linked from library (two-way sync)';

  @override
  String get fixedTags_scope => 'Scope';

  @override
  String get fixedTags_positive => 'Prompt';

  @override
  String get fixedTags_negative => 'Undesired Content';

  @override
  String get fixedTags_resetWeight => 'Reset to 1.0';

  @override
  String get fixedTags_weightPreview => 'Weight preview:';

  @override
  String get fixedTags_deleteTitle => 'Delete Fixed Tag';

  @override
  String fixedTags_deleteConfirm(Object name) {
    return 'Are you sure you want to delete \"$name\"?';
  }

  @override
  String fixedTags_enabledCount(Object enabled, Object total) {
    return '$enabled/$total enabled';
  }

  @override
  String get fixedTags_saveToLibrary => 'Also save to library';

  @override
  String get fixedTags_saveToLibraryHint =>
      'For reuse in the tag library later';

  @override
  String get fixedTags_saveToCategory => 'Save to category';

  @override
  String get fixedTags_clearAll => 'Clear All';

  @override
  String get fixedTags_clearAllTitle => 'Clear All Fixed Tags';

  @override
  String fixedTags_clearAllConfirm(Object count) {
    return 'Are you sure you want to clear all $count fixed tags? This action cannot be undone.';
  }

  @override
  String get fixedTags_clearedSuccess => 'All fixed tags cleared';

  @override
  String get fixedTags_sidebarTitle => 'Fixed Tags Sidebar';

  @override
  String get fixedTags_switchGridView => 'Switch to Grid View';

  @override
  String get fixedTags_switchListView => 'Switch to List View';

  @override
  String get fixedTags_addPositive => 'Add Prompt Fixed Tag';

  @override
  String get fixedTags_addNegative => 'Add Undesired Content Fixed Tag';

  @override
  String get fixedTags_addPositiveFromLibrary => 'Add Prompt from Library';

  @override
  String get fixedTags_addNegativeFromLibrary =>
      'Add Undesired Content from Library';

  @override
  String get fixedTags_searchNameOrContent => 'Search name or content';

  @override
  String get fixedTags_clearSearch => 'Clear Search';

  @override
  String get fixedTags_emptyEnabledPositive => 'No enabled prompt fixed tags';

  @override
  String get fixedTags_emptyEnabledNegative => 'No enabled negative fixed tags';

  @override
  String get fixedTags_noMatchingEnabled => 'No matching enabled fixed tags';

  @override
  String get fixedTags_negativeTitle => 'Undesired Content Fixed Tags';

  @override
  String get fixedTags_emptyNegative => 'No Undesired Content fixed tags';

  @override
  String get fixedTags_noMatchingNegative =>
      'No matching Undesired Content fixed tags';

  @override
  String get fixedTags_addedToSidebar => 'Added to fixed tags sidebar';

  @override
  String get fixedTags_unknownCategory => 'Unknown Category';

  @override
  String get fixedTags_uncategorized => 'Uncategorized';

  @override
  String get fixedTags_clickManageLongPressSidebar =>
      'Click to manage, long-press to open sidebar';

  @override
  String get fixedTags_clickManageLongPressCompact =>
      'Click to manage, long-press sidebar';

  @override
  String fixedTags_linkCount(Object count) {
    return '$count linked';
  }

  @override
  String get fixedTags_expandNegative => 'Expand Undesired Content';

  @override
  String get fixedTags_collapseNegative => 'Collapse Undesired Content';

  @override
  String get fixedTags_expandAll => 'Expand all';

  @override
  String get fixedTags_collapseAll => 'Collapse all';

  @override
  String get fixedTags_undoTooltip => 'Undo fixed tag operation';

  @override
  String get fixedTags_redoTooltip => 'Redo fixed tag operation';

  @override
  String get fixedTags_positiveTitle => 'Prompt Fixed Tags';

  @override
  String fixedTags_columnCount(Object enabled, Object total) {
    return '$enabled/$total';
  }

  @override
  String fixedTags_columnFilteredCount(
    Object enabled,
    Object total,
    Object shown,
  ) {
    return '$enabled/$total · showing $shown';
  }

  @override
  String get fixedTags_new => 'New';

  @override
  String fixedTags_newTarget(Object target) {
    return 'New $target';
  }

  @override
  String get fixedTags_library => 'Library';

  @override
  String fixedTags_addFromLibraryToTarget(Object target) {
    return 'Add from library to $target';
  }

  @override
  String get fixedTags_enableAll => 'Enable All';

  @override
  String get fixedTags_disableAll => 'Disable All';

  @override
  String fixedTags_searchTarget(Object target) {
    return 'Search $target...';
  }

  @override
  String get fixedTags_noMatching => 'No matching fixed tags';

  @override
  String fixedTags_emptyTarget(Object target) {
    return 'No $target';
  }

  @override
  String get fixedTags_dragToLink => 'Drag to create link';

  @override
  String fixedTags_linkedToNames(Object names) {
    return 'Linked: $names';
  }

  @override
  String get fixedTags_linkInstruction =>
      'Drag the link icon from a prompt fixed tag to an Undesired Content fixed tag to create a link';

  @override
  String get fixedTags_manageLinks => 'Manage Links';

  @override
  String fixedTags_removeLink(Object name) {
    return 'Remove link: $name';
  }

  @override
  String get fixedTags_footerExpandedHint =>
      'Create or add from the library at the top of each column';

  @override
  String get fixedTags_newPositive => 'New Prompt';

  @override
  String get fixedTags_addPositiveFromLibraryShort => 'Add Prompt from Library';

  @override
  String get fixedTags_libraryEmpty => 'Library is empty. Add entries first';

  @override
  String get fixedTags_addFromLibrary => 'Add from Library';

  @override
  String get fixedTags_searchLibraryEntries => 'Search library entries...';

  @override
  String get fixedTags_noMatchingResults => 'No matching results';

  @override
  String get reversePrompt_title => 'Reverse Prompt';

  @override
  String reversePrompt_imageCount(Object count) {
    return '$count image(s)';
  }

  @override
  String get reversePrompt_llmReverse => 'LLM Reverse';

  @override
  String get reversePrompt_characterReplace => 'Character Replace';

  @override
  String get reversePrompt_finalResult => 'Final Result';

  @override
  String get reversePrompt_dropToAdd => 'Release to add to reverse prompt';

  @override
  String get reversePrompt_addOrDropImages => 'Add images / drop images';

  @override
  String get reversePrompt_localTaggerModel => 'Local tagger model';

  @override
  String get reversePrompt_localTaggerModelHint =>
      'Configure model folder in Settings';

  @override
  String get reversePrompt_generalThreshold => 'General tag threshold';

  @override
  String get reversePrompt_characterThreshold => 'Character tag threshold';

  @override
  String get reversePrompt_taggerCategories => 'Output categories';

  @override
  String get reversePrompt_keepOneTaggerCategory =>
      'Keep at least one output category selected';

  @override
  String get reversePrompt_replacementEmptyHint =>
      'No replacement target character selected. Choose a character from the tag library here; it will not be injected into the prompt.';

  @override
  String get reversePrompt_selectReplacementCharacter =>
      'Choose replacement target character from library';

  @override
  String get reversePrompt_selectReplacementTargetTitle =>
      'Choose Replacement Target Character';

  @override
  String get reversePrompt_change => 'Change';

  @override
  String get reversePrompt_start => 'Start Reverse Prompt';

  @override
  String get reversePrompt_sentToPrompt => 'Sent to prompt';

  @override
  String get reversePrompt_sendToPrompt => 'Send to Prompt';

  @override
  String get reversePrompt_externalTarget =>
      'multimodal LLM reverse prompt service';

  @override
  String get reversePrompt_dropUnreadable =>
      'The dropped source did not provide a readable image file or image URL';

  @override
  String get reversePrompt_needImageAndMethod =>
      'Add an image and enable at least ONNX tagger or LLM reverse prompt';

  @override
  String get reversePrompt_stagePreparing => 'Preparing reverse prompt';

  @override
  String get reversePrompt_stageOnnxTagger => 'ONNX tagger reverse prompting';

  @override
  String get reversePrompt_stageLlmReverse => 'LLM image reverse prompting';

  @override
  String get reversePrompt_stageCharacterReplace => 'Replacing character';

  @override
  String get reversePrompt_needReplacementCharacter =>
      'Choose a valid character from the reverse-prompt character library first';

  @override
  String get reversePrompt_needPromptForCharacterReplace =>
      'Character replacement requires a reverse-prompt result first';

  @override
  String get reversePrompt_noOnnxModel =>
      'No ONNX tagger model found. Configure the model folder in Settings first';

  @override
  String get promptAssistant_translateProcessing => 'Translating';

  @override
  String get promptAssistant_optimizeProcessing => 'Optimizing';

  @override
  String get promptAssistant_characterReplaceProcessing =>
      'Replacing character';

  @override
  String get promptAssistant_customProcessing => 'Processing custom request';

  @override
  String get promptAssistant_imageInputDisabled =>
      'The current custom-task provider does not have image input enabled';

  @override
  String get promptAssistant_assistantSettings => 'Assistant Settings';

  @override
  String get promptAssistant_serviceSettings => 'Service Settings';

  @override
  String get promptAssistant_ruleSettings => 'Rule Settings';

  @override
  String get promptAssistant_collapseAssistant => 'Collapse Assistant';

  @override
  String get promptAssistant_expandAssistant => 'Expand Assistant';

  @override
  String get promptAssistant_assistant => 'Assistant';

  @override
  String get promptAssistant_history => 'History';

  @override
  String get promptAssistant_undo => 'Undo';

  @override
  String get promptAssistant_redo => 'Redo';

  @override
  String get promptAssistant_translate => 'Translate';

  @override
  String get promptAssistant_optimize => 'Optimize';

  @override
  String get promptAssistant_custom => 'Custom';

  @override
  String get promptAssistant_characterReplace => 'Character Replace';

  @override
  String get promptAssistant_cancelTask => 'Cancel Task';

  @override
  String get promptAssistant_menu => 'Menu';

  @override
  String get promptAssistant_customDialogTitle => 'Custom Prompt Assistant';

  @override
  String get promptAssistant_currentPrompt => 'Current Prompt';

  @override
  String get promptAssistant_currentPromptEmpty => '(current prompt is empty)';

  @override
  String get promptAssistant_customRequestLabel => 'Your modification request';

  @override
  String get promptAssistant_customRequestHint =>
      'For example: make it more ominous, add a rainy night street background, make the action more dynamic, return only the final prompt';

  @override
  String get promptAssistant_addReferenceImage => 'Add Reference Image';

  @override
  String get promptAssistant_execute => 'Run';

  @override
  String promptAssistant_maxReferenceImages(Object count) {
    return 'Add up to $count reference images';
  }

  @override
  String promptAssistant_unsupportedImageFormat(Object fileName) {
    return 'Unsupported image format: $fileName';
  }

  @override
  String get promptAssistant_needCustomRequestOrImage =>
      'Enter a custom request or add a reference image';

  @override
  String get promptAssistant_taskOptimize => 'Optimize';

  @override
  String get promptAssistant_taskTranslate => 'Translate';

  @override
  String get promptAssistant_taskReverse => 'Reverse Prompt';

  @override
  String get promptAssistant_taskCharacterReplace => 'Character Replace';

  @override
  String get promptAssistant_taskCustom => 'Custom';

  @override
  String get promptAssistant_settingsInputSwitchSubtitle =>
      'Assistant switch in the bottom-right of the prompt input';

  @override
  String get promptAssistant_desktopOverlayTitle =>
      'Desktop Overlay Interaction';

  @override
  String get promptAssistant_desktopOverlaySubtitle =>
      'Enable hover, right-click, and shortcut behavior';

  @override
  String get promptAssistant_webAccessTitle => 'Agent Web Access';

  @override
  String get promptAssistant_webAccessSubtitle =>
      'Search current information through SearXNG or Exa';

  @override
  String get promptAssistant_webAccessEnable => 'Allow Agent web access';

  @override
  String get promptAssistant_webAccessEnableSubtitle =>
      'Once enabled, public searches and page reads do not ask for confirmation each time';

  @override
  String get promptAssistant_webAccessBackend => 'Search backend';

  @override
  String get promptAssistant_webAccessBackendAuto => 'Auto';

  @override
  String get promptAssistant_webAccessBackendSearxng => 'SearXNG';

  @override
  String get promptAssistant_webAccessBackendExaMcp => 'Exa free MCP';

  @override
  String get promptAssistant_webAccessBackendExaApi => 'Exa API';

  @override
  String get promptAssistant_webAccessBackendAutoDescription =>
      'Use configured SearXNG first, then fall back to Exa\'s anonymous MCP allowance';

  @override
  String get promptAssistant_webAccessBackendSearxngDescription =>
      'Use only the configured private SearXNG instance';

  @override
  String get promptAssistant_webAccessBackendExaMcpDescription =>
      'Use Exa\'s hosted free allowance without an API key; rate limits apply';

  @override
  String get promptAssistant_webAccessBackendExaApiDescription =>
      'Use your Exa account and API quota; this mode may incur charges';

  @override
  String get promptAssistant_webAccessResultCount => 'Default results';

  @override
  String get promptAssistant_webAccessSearxngUrl => 'SearXNG Base URL';

  @override
  String get promptAssistant_webAccessExaApiKey => 'Exa API Key';

  @override
  String get promptAssistant_webAccessApiKeyConfigured => 'Stored securely';

  @override
  String get promptAssistant_webAccessApiKeyMissing => 'Not configured';

  @override
  String get promptAssistant_webAccessConfigureKey => 'Configure';

  @override
  String get promptAssistant_webAccessClearKey => 'Clear key';

  @override
  String get promptAssistant_webAccessTestConnection => 'Test connection';

  @override
  String get promptAssistant_webAccessTesting => 'Testing...';

  @override
  String promptAssistant_webAccessTestSucceeded(Object provider) {
    return 'Connected through $provider';
  }

  @override
  String promptAssistant_webAccessTestFailed(Object error) {
    return 'Connection failed: $error';
  }

  @override
  String get promptAssistant_taskRouting => 'Task Routing';

  @override
  String get promptAssistant_taskRoutingSubtitle =>
      'Bind optimize, translate, reverse prompt, and character replacement to different providers and models';

  @override
  String promptAssistant_taskRouteTitle(Object title) {
    return '$title Task';
  }

  @override
  String get promptAssistant_provider => 'Provider';

  @override
  String get promptAssistant_model => 'Model';

  @override
  String get promptAssistant_noModelsPullFirst =>
      'No models yet. Add some in Model services first';

  @override
  String get settings_modelServices => 'Model services';

  @override
  String get modelServices_searchProviders => 'Search providers';

  @override
  String get modelServices_noProviderMatches => 'No matching providers';

  @override
  String get modelServices_emptyTitle => 'Add your first provider';

  @override
  String get modelServices_emptyBody =>
      'Providers supply the models used by the prompt assistant and Agent.';

  @override
  String get modelServices_disabled => 'Off';

  @override
  String get modelServices_enableProvider => 'Enable provider';

  @override
  String get modelServices_moreActions => 'More actions';

  @override
  String get modelServices_connection => 'Connection';

  @override
  String get modelServices_apiKey => 'API key';

  @override
  String get modelServices_apiKeySavedHint =>
      'Saved. Enter a new key to replace it.';

  @override
  String get modelServices_apiKeyOptional => 'Optional for this provider';

  @override
  String get modelServices_showApiKey => 'Show key';

  @override
  String get modelServices_hideApiKey => 'Hide key';

  @override
  String get modelServices_clearApiKey => 'Remove saved key';

  @override
  String get modelServices_apiKeyCleared => 'API key removed';

  @override
  String get modelServices_vertexCredential => 'Credential';

  @override
  String get modelServices_vertexCredentialHint =>
      'Service account JSON, gcloud ADC JSON or API key';

  @override
  String modelServices_vertexCredentialInvalid(Object error) {
    return 'Invalid credential: $error';
  }

  @override
  String get modelServices_vertexImportCredential => 'Import from file';

  @override
  String get modelServices_vertexCredentialImported => 'Credential imported';

  @override
  String get modelServices_vertexCredentialReadFailed =>
      'Couldn\'t read the selected file';

  @override
  String get modelServices_vertexCredentialCleared => 'Credential removed';

  @override
  String get modelServices_vertexProjectId => 'Project ID';

  @override
  String get modelServices_vertexProjectIdHint =>
      'Leave empty to use the project in the credential';

  @override
  String get modelServices_vertexLocation => 'Location';

  @override
  String get modelServices_vertexLocationHint => 'global, us-central1, etc.';

  @override
  String get modelServices_vertexLocationInvalid =>
      'Use lowercase letters, digits and hyphens only';

  @override
  String get modelServices_vertexBaseUrlHint =>
      'Leave empty to choose by location';

  @override
  String get modelServices_baseUrl => 'API address';

  @override
  String get modelServices_checkConnection => 'Check connection';

  @override
  String modelServices_connectionOk(Object count) {
    return 'Connected. The provider lists $count models.';
  }

  @override
  String modelServices_connectionFailed(Object error) {
    return 'Couldn\'t connect: $error';
  }

  @override
  String get modelServices_models => 'Models';

  @override
  String modelServices_modelCount(Object count) {
    return '$count models';
  }

  @override
  String get modelServices_noModels =>
      'No models yet. Pick from the provider\'s list or add a model ID.';

  @override
  String get modelServices_manageModels => 'Manage models';

  @override
  String get modelServices_addModel => 'Add model';

  @override
  String modelServices_manageModelsTitle(Object provider) {
    return '$provider models';
  }

  @override
  String modelServices_addGroup(Object group) {
    return 'Add all $group models';
  }

  @override
  String modelServices_removeGroup(Object group) {
    return 'Remove all $group models';
  }

  @override
  String get modelServices_notListed => 'No longer listed';

  @override
  String get modelServices_reasoning => 'Reasoning';

  @override
  String get modelServices_vision => 'Vision';

  @override
  String modelServices_contextWindow(Object size) {
    return '$size context';
  }

  @override
  String get modelServices_modelId => 'Model ID';

  @override
  String get modelServices_modelIdRequired => 'Enter a model ID';

  @override
  String get modelServices_modelExists =>
      'This provider already has this model';

  @override
  String get modelServices_displayName => 'Display name';

  @override
  String modelServices_displayNameHint(Object name) {
    return 'Leave empty to use $name';
  }

  @override
  String get modelServices_editModel => 'Edit model';

  @override
  String get modelServices_removeModel => 'Remove model';

  @override
  String modelServices_removeModelConfirm(Object name) {
    return 'Remove $name from this provider?';
  }

  @override
  String modelServices_removeModelInUse(Object name, Object usages) {
    return '$name is used by $usages. Task routing switches to this provider\'s next model, and Agent asks you to pick a model again.';
  }

  @override
  String get modelServices_usageSeparator => ', ';

  @override
  String get modelServices_cleanStaleModels => 'Remove delisted models';

  @override
  String get modelServices_addAllModels => 'Add all models';

  @override
  String modelServices_staleModelCount(Object count) {
    return '$count delisted models';
  }

  @override
  String modelServices_addAllConfirm(Object count) {
    return 'Add $count models to this provider?';
  }

  @override
  String get promptAssistant_supportsImageInput => 'Supports image input';

  @override
  String get promptAssistant_textOnly => 'Text only';

  @override
  String get promptAssistant_editProvider => 'Edit provider';

  @override
  String get promptAssistant_deleteProvider => 'Delete provider';

  @override
  String get promptAssistant_emptyModelList =>
      'Provider returned an empty model list';

  @override
  String promptAssistant_pullModelsFailed(Object error) {
    return 'Failed to pull models: $error';
  }

  @override
  String get promptAssistant_ruleTemplates => 'Rule Templates';

  @override
  String get promptAssistant_ruleTemplatesSubtitle =>
      'System prompts are assembled as rules + user input + task parameters';

  @override
  String get promptAssistant_addRule => 'Add Rule';

  @override
  String get promptAssistant_addProvider => 'Add Provider';

  @override
  String get promptAssistant_editProviderTitle => 'Edit Provider';

  @override
  String get promptAssistant_name => 'Name';

  @override
  String get promptAssistant_protocol => 'Protocol';

  @override
  String get promptAssistant_allowImageInput => 'Allow image input';

  @override
  String get promptAssistant_allowImageInputSubtitle =>
      'Enable only when the model and provider actually support vision input';

  @override
  String get promptAssistant_apiKeyLeaveEmpty =>
      'API Key (leave empty to keep unchanged)';

  @override
  String get promptAssistant_baseUrlHint =>
      'Example: https://api.openai.com/v1';

  @override
  String get promptAssistant_addRuleTitle => 'Add Rule';

  @override
  String get promptAssistant_editRuleTitle => 'Edit Rule';

  @override
  String get promptAssistant_taskType => 'Task Type';

  @override
  String get promptAssistant_ruleContent => 'Rule Content';

  @override
  String get promptAssistant_newRule => 'New Rule';

  @override
  String autocomplete_resultsCount(Object count) {
    return '$count results';
  }

  @override
  String get autocomplete_actionSelect => 'Select';

  @override
  String get autocomplete_actionConfirm => 'Confirm';

  @override
  String get autocomplete_actionClose => 'Close';

  @override
  String get autocomplete_categoryCharacter => 'Character';

  @override
  String get autocomplete_categoryCopyright => 'Copyright';

  @override
  String get autocomplete_categoryArtist => 'Artist';

  @override
  String get autocomplete_categoryMeta => 'Meta';

  @override
  String get autocomplete_categoryContributor => 'Contributor';

  @override
  String get autocomplete_categorySpecies => 'Species';

  @override
  String get autocomplete_categoryLore => 'Lore';

  @override
  String get autocomplete_categoryLibrary => 'Library';

  @override
  String get autocomplete_categoryGeneral => 'General';

  @override
  String get promptToken_webCalibration => 'Web calibration';

  @override
  String get promptToken_prompt => 'Prompt';

  @override
  String get promptToken_fixedTags => 'Fixed Tags';

  @override
  String get promptToken_qualityPreset => 'Quality Preset';

  @override
  String get promptToken_character => 'Character';

  @override
  String get promptToken_negativePrompt => 'Undesired Content';

  @override
  String get promptToken_negativeFixedTags => 'Undesired Content Fixed Tags';

  @override
  String get promptToken_negativePreset => 'Undesired Content Preset';

  @override
  String get promptToken_characterNegative => 'Character Undesired Content';

  @override
  String get common_rename => 'Rename';

  @override
  String get common_create => 'Create';

  @override
  String get tagLibrary_categories => 'Categories';

  @override
  String get tagLibrary_newCategory => 'New Category';

  @override
  String get tagLibrary_addEntry => 'Add Entry';

  @override
  String get tagLibrary_editEntry => 'Edit Entry';

  @override
  String get tagLibrary_searchHint => 'Search entries...';

  @override
  String get tagLibrary_import => 'Import';

  @override
  String get tagLibrary_export => 'Export';

  @override
  String get tagLibrary_sortCustom => 'Custom Sort';

  @override
  String get tagLibrary_sortName => 'Name';

  @override
  String get tagLibrary_sortUseCount => 'Usage';

  @override
  String get tagLibrary_sortUpdatedAt => 'Updated';

  @override
  String get tagLibrary_transferCategory => 'Move Category';

  @override
  String get tagLibrary_copyContent => 'Copy Content';

  @override
  String get tagLibrary_moveToCategoryTitle => 'Move to Category';

  @override
  String get tagLibrary_selectTargetCategory => 'Select target category:';

  @override
  String get tagLibrary_includeThumbnails => 'Include thumbnails';

  @override
  String get tagLibrary_includeThumbnailsSubtitle => 'Increases file size';

  @override
  String tagLibrary_selectedExportCount(Object count) {
    return 'Export ($count items)';
  }

  @override
  String tagLibrary_selectedImportCount(Object count) {
    return 'Import ($count items)';
  }

  @override
  String get tagLibrary_entriesLabel => 'Entries';

  @override
  String get tagLibrary_categoriesLabel => 'Categories';

  @override
  String get tagLibrary_selectExportContent => 'Select content to export';

  @override
  String get tagLibrary_selectImportContent => 'Select content to import';

  @override
  String get tagLibrary_selectSaveLocation => 'Select save location';

  @override
  String get tagLibrary_preparingExport => 'Preparing export...';

  @override
  String get tagLibrary_exportSuccess => 'Export successful';

  @override
  String tagLibrary_exportFailedWithError(Object error) {
    return 'Export failed: $error';
  }

  @override
  String get tagLibrary_selectZipFile => 'Click to select ZIP file';

  @override
  String get tagLibrary_zipFileHint =>
      'Supports library files exported from this app';

  @override
  String get tagLibrary_reselect => 'Select Again';

  @override
  String get tagLibrary_fileInfo => 'File Info';

  @override
  String get tagLibrary_entryCountLabel => 'Entries';

  @override
  String get tagLibrary_categoryCountLabel => 'Categories';

  @override
  String get tagLibrary_exportDateLabel => 'Export Date';

  @override
  String tagLibrary_importConflictsHint(Object count) {
    return '$count conflicts found. Click a conflicted item below to choose how to handle it.';
  }

  @override
  String tagLibrary_categoriesSection(Object count) {
    return 'Categories ($count)';
  }

  @override
  String tagLibrary_entriesSection(Object count) {
    return 'Entries ($count)';
  }

  @override
  String get tagLibrary_conflictResolutionTooltip => 'Choose conflict handling';

  @override
  String get tagLibrary_conflictSkip => 'Conflict - will skip';

  @override
  String get tagLibrary_conflictRename =>
      'Conflict - will import with renamed name';

  @override
  String get tagLibrary_conflictOverwrite => 'Conflict - will replace existing';

  @override
  String tagLibrary_parseFileFailed(Object error) {
    return 'Unable to parse file: $error';
  }

  @override
  String get tagLibrary_preparingImport => 'Preparing import...';

  @override
  String get tagLibrary_importCompleted => 'Import complete';

  @override
  String tagLibrary_importSuccessSummary(Object summary) {
    return 'Import successful: $summary';
  }

  @override
  String tagLibrary_importFailedWithError(Object error) {
    return 'Import failed: $error';
  }

  @override
  String tagLibrary_importedEntriesCount(Object count) {
    return '$count entries';
  }

  @override
  String tagLibrary_importedCategoriesCount(Object count) {
    return '$count categories';
  }

  @override
  String tagLibrary_renamedCount(Object count) {
    return '$count renamed';
  }

  @override
  String tagLibrary_overwrittenCount(Object count) {
    return '$count replaced';
  }

  @override
  String tagLibrary_skippedCount(Object count) {
    return '$count skipped';
  }

  @override
  String tagLibrary_importRejectedCount(Object count) {
    return '$count not imported';
  }

  @override
  String get tagLibrary_unknownCategory => 'Unknown Category';

  @override
  String get tagLibrary_selectEntryToUpdate => 'Select Entry to Update';

  @override
  String get tagLibrary_updatePreview => 'Update Preview';

  @override
  String get tagLibrary_replaceThumbnailHint =>
      'Will replace existing thumbnail';

  @override
  String tagLibrary_sentEntriesToMainPrompt(Object count) {
    return 'Sent $count entries to main prompt';
  }

  @override
  String tagLibrary_confirmDeleteSelectedEntries(Object count) {
    return 'Delete $count selected entries? This action cannot be undone.';
  }

  @override
  String tagLibrary_deletedEntries(Object count) {
    return 'Deleted $count entries';
  }

  @override
  String tagLibrary_movedEntries(Object count) {
    return 'Moved $count entries';
  }

  @override
  String tagLibrary_favoritedEntries(Object count) {
    return 'Favorited $count entries';
  }

  @override
  String tagLibrary_unfavoritedEntries(Object count) {
    return 'Unfavorited $count entries';
  }

  @override
  String tagLibrary_copiedEntriesContent(Object count) {
    return 'Copied content from $count entries';
  }

  @override
  String get tagLibrary_droppedImage => 'Dropped Image';

  @override
  String get tagLibrary_createEntryFromImage => 'Create New Entry';

  @override
  String tagLibrary_promptExtracted(Object prompt) {
    return 'Prompt extracted: \"$prompt\"';
  }

  @override
  String get tagLibrary_createEntryFromImageSubtitle =>
      'Create a new entry from this image';

  @override
  String get tagLibrary_updateExistingThumbnail =>
      'Update Existing Entry Thumbnail';

  @override
  String get tagLibrary_updateExistingThumbnailSubtitle =>
      'Select an entry and replace its thumbnail';

  @override
  String get tagLibrary_allEntries => 'All';

  @override
  String get tagLibrary_favorites => 'Favorites';

  @override
  String get tagLibrary_addSubCategory => 'Add Subcategory';

  @override
  String get tagLibrary_moveToRoot => 'Move to Root';

  @override
  String get tagLibrary_categoryNameHint => 'Enter category name';

  @override
  String get tagLibrary_deleteCategoryTitle => 'Delete Category';

  @override
  String tagLibrary_deleteCategoryConfirm(Object name, Object count) {
    return 'Are you sure you want to delete category \"$name\"? $count entries will be moved to root.';
  }

  @override
  String get tagLibrary_deleteEntryTitle => 'Delete Entry';

  @override
  String tagLibrary_deleteEntryConfirm(Object name) {
    return 'Are you sure you want to delete entry \"$name\"?';
  }

  @override
  String get tagLibrary_noSearchResults => 'No matching entries found';

  @override
  String get tagLibrary_tryDifferentSearch => 'Try different keywords';

  @override
  String get tagLibrary_categoryEmpty => 'This category is empty';

  @override
  String get tagLibrary_empty => 'Library is empty';

  @override
  String get tagLibrary_addFirstEntry =>
      'Click the button above to add your first entry';

  @override
  String get tagLibraryPicker_title => 'Select Entry';

  @override
  String get tagLibraryPicker_searchHint => 'Search entries...';

  @override
  String get tagLibraryPicker_allCategories => 'All Categories';

  @override
  String get tagLibrary_addedToFixed => 'Added to Fixed Tags';

  @override
  String get tagLibrary_entryMoved => 'Entry moved to target category';

  @override
  String get tagLibrary_addFavorite => 'Add to Favorites';

  @override
  String get tagLibrary_thumbnail => 'Thumbnail';

  @override
  String get tagLibrary_selectImage => 'Select Image';

  @override
  String get tagLibrary_thumbnailHint =>
      'Supports PNG, JPG, WEBP, GIF, BMP, TIFF, and more';

  @override
  String get tagLibrary_name => 'Name';

  @override
  String get tagLibrary_nameHint => 'Enter entry name';

  @override
  String get tagLibrary_category => 'Category';

  @override
  String get tagLibrary_rootCategory => 'Root';

  @override
  String get tagLibrary_tags => 'Tags';

  @override
  String get tagLibrary_tagsHint => 'Enter tags, separated by commas';

  @override
  String get tagLibrary_tagsHelper =>
      'Tags are used for filtering and searching';

  @override
  String get tagLibrary_content => 'Prompt Content';

  @override
  String get tagLibrary_contentHint =>
      'Enter prompt content, supports autocomplete';

  @override
  String get tagLibrary_characterNegativeSyntaxHelp =>
      'Character entries can store independent Undesired Content with negative(...), for example: girl, blue eyes, negative(red hair, glasses)';

  @override
  String get settings_network => 'Network';

  @override
  String get settings_enableProxy => 'Enable Proxy';

  @override
  String get settings_proxyEnabled => 'Enabled';

  @override
  String get settings_proxyDisabled => 'Direct connection';

  @override
  String get settings_proxyTrafficDisclosure =>
      'When proxy is enabled, NovelAI API traffic, including authentication requests, is sent through the system or manual proxy. Use only proxies you trust.';

  @override
  String get settings_proxyMode => 'Proxy Mode';

  @override
  String get settings_proxyModeAuto => 'Auto-detect system proxy';

  @override
  String get settings_proxyModeManual => 'Manual configuration';

  @override
  String get settings_auto => 'Auto';

  @override
  String get settings_manual => 'Manual';

  @override
  String get settings_proxyHost => 'Proxy Host';

  @override
  String get settings_proxyPort => 'Port';

  @override
  String get settings_proxyNotDetected => 'No system proxy detected';

  @override
  String get settings_testConnection => 'Test Connection';

  @override
  String get settings_testConnectionHint => 'Click to test if proxy is working';

  @override
  String settings_testSuccess(Object latency) {
    return 'Connection successful (${latency}ms)';
  }

  @override
  String settings_testFailed(Object error) {
    return 'Connection failed: $error';
  }

  @override
  String get settings_proxyAppliedHint =>
      'Proxy settings applied to new requests';

  @override
  String get tagLibrary_categoryNameExists => 'Category name already exists';

  @override
  String get tagLibrary_addToLibrary => 'Add to Library';

  @override
  String get tagLibrary_saveToLibrary => 'Save to Library';

  @override
  String get tagLibrary_entrySaved => 'Saved to library';

  @override
  String get tagLibrary_entryUpdated => 'Entry updated';

  @override
  String get tagLibrary_uncategorized => 'Uncategorized';

  @override
  String get tagLibrary_contentPreview => 'Content Preview';

  @override
  String get tagLibrary_confirmAdd => 'Confirm';

  @override
  String get tagLibrary_entryName => 'Name';

  @override
  String get tagLibrary_entryNameHint => 'Enter entry name';

  @override
  String get tagLibrary_selectNewImage => 'Select New Image';

  @override
  String get tagLibrary_adjustDisplayRange => 'Adjust Display Range';

  @override
  String get tagLibrary_adjustThumbnailTitle =>
      'Adjust Thumbnail Display Range';

  @override
  String get tagLibrary_dragToMove => 'Drag to move, scroll or pinch to zoom';

  @override
  String get queue_management => 'Queue Management';

  @override
  String get queue_empty => 'Queue is empty';

  @override
  String get queue_emptyHint => 'No tasks in the queue';

  @override
  String get queue_pending => 'Pending';

  @override
  String get queue_running => 'Running';

  @override
  String get queue_completed => 'Completed';

  @override
  String get queue_failed => 'Failed';

  @override
  String get queue_paused => 'Paused';

  @override
  String get queue_idle => 'Idle';

  @override
  String get queue_ready => 'Ready';

  @override
  String get queue_noTasksToStart => 'Queue is empty, cannot start';

  @override
  String get queue_executionProgress => 'Execution Progress';

  @override
  String get queue_stoppedStorageWriteFailed =>
      'The queue stopped because saving it to local storage failed. Check disk space or permissions, then start it again.';

  @override
  String get queue_totalTasks => 'Total';

  @override
  String get queue_completedTasks => 'Completed';

  @override
  String get queue_failedTasks => 'Failed';

  @override
  String get queue_remainingTasks => 'Remaining';

  @override
  String queue_estimatedTime(Object time) {
    return 'Estimated: about $time';
  }

  @override
  String queue_seconds(Object count) {
    return '$count seconds';
  }

  @override
  String queue_minutes(Object count) {
    return '$count minutes';
  }

  @override
  String queue_hours(Object hours, Object minutes) {
    return '$hours hours $minutes minutes';
  }

  @override
  String get queue_pause => 'Pause';

  @override
  String get queue_resume => 'Resume';

  @override
  String get queue_startExecution => 'Start Queue';

  @override
  String get queue_pauseExecution => 'Pause Queue';

  @override
  String get queue_resumeExecution => 'Resume Queue';

  @override
  String get queue_generateNext => 'Generate Next';

  @override
  String get queue_awaitingContinue => 'Waiting for You';

  @override
  String get queue_manualModeHint =>
      'Automatic continuous generation is off. The queue stops after each task until you continue. You can turn it on in Settings > Generation.';

  @override
  String get queue_generationBusy =>
      'Another generation task is running. Start the queue after it finishes';

  @override
  String get queue_clearQueue => 'Clear Queue';

  @override
  String get queue_clearQueueConfirm =>
      'Are you sure you want to clear all queue tasks? This action cannot be undone.';

  @override
  String get queue_confirmClear => 'Confirm Clear';

  @override
  String queue_retryCount(Object current, Object max) {
    return 'Retry $current/$max';
  }

  @override
  String get queue_retry => 'Retry';

  @override
  String get queue_requeue => 'Requeue';

  @override
  String get queue_clearFailedTasks => 'Clear All';

  @override
  String get queue_noFailedTasks => 'No failed tasks';

  @override
  String get queue_noCompletedTasks => 'No completed records';

  @override
  String get queue_editTask => 'Edit Task';

  @override
  String get queue_taskDetails => 'Task Details';

  @override
  String get queue_clearCompletedTasks => 'Clear Completed';

  @override
  String get queue_duplicateTask => 'Duplicate Task';

  @override
  String get queue_taskDuplicated => 'Task duplicated';

  @override
  String get queue_queueFull => 'Queue is full, cannot duplicate';

  @override
  String get queue_positivePrompt => 'Prompt';

  @override
  String get queue_enterPositivePrompt => 'Enter prompt...';

  @override
  String get queue_parametersPreview => 'Parameters Preview';

  @override
  String get queue_model => 'Model';

  @override
  String get queue_seed => 'Seed';

  @override
  String get queue_sampler => 'Sampler';

  @override
  String get queue_steps => 'Steps';

  @override
  String get queue_cfg => 'CFG';

  @override
  String get queue_size => 'Size';

  @override
  String get queue_addCurrentTask => 'Add Current Task';

  @override
  String get queue_taskAdded => 'Added to queue';

  @override
  String get queue_imagesUnavailable =>
      'Queued images can\'t be read right now';

  @override
  String get queue_imagesUnavailableHint =>
      'The image files may be in use by another program, such as antivirus software. Try again later';

  @override
  String queue_enqueueStartedUnsaved(Object count) {
    return 'Couldn\'t save the queue, but $count task(s) already started running. Don\'t add them again';
  }

  @override
  String queue_enqueueStartedAndWithdrawn(Object started, Object withdrawn) {
    return 'Couldn\'t save the queue: $started task(s) already started, so don\'t add them again; $withdrawn other task(s) were withdrawn before execution';
  }

  @override
  String queue_enqueueQueued(Object count) {
    return '$count task(s) were saved in the queue';
  }

  @override
  String queue_enqueueWithdrawn(Object count) {
    return 'Couldn\'t save the queue; $count task(s) were withdrawn before execution';
  }

  @override
  String queue_enqueueRemoved(Object count) {
    return '$count task(s) were removed before the save finished and are not counted as added';
  }

  @override
  String queue_enqueueFailedBeforeSaved(Object count) {
    return '$count task(s) failed before the save finished and are not counted as successfully added. Check the queue or Failed tab';
  }

  @override
  String get queue_enqueueIndexUnsaved =>
      'The queue index still isn\'t saved. Withdrawn or removed tasks may reappear after a restart. Check the queue before adding tasks again';

  @override
  String get queue_enqueueUnexpectedError =>
      'An unexpected enqueue error occurred. Check the queue before trying again';

  @override
  String get queue_negativePromptFromMain =>
      'Undesired Content will use main page settings';

  @override
  String get queue_pinToTop => 'Pin to Top';

  @override
  String get queue_delete => 'Delete';

  @override
  String get queue_edit => 'Edit';

  @override
  String get queue_selectAll => 'Select All';

  @override
  String get queue_invertSelection => 'Invert';

  @override
  String get queue_cancelSelection => 'Cancel';

  @override
  String queue_selectedCount(Object count) {
    return '$count selected';
  }

  @override
  String queue_confirmDeleteSelected(Object count) {
    return 'Are you sure you want to delete $count selected tasks?';
  }

  @override
  String get settings_queueRetryCount => 'Retries on Failure';

  @override
  String get settings_queueRetryInterval => 'Retry Interval';

  @override
  String get settings_showRandomPromptTools => 'Show random prompt tools';

  @override
  String get settings_showRandomPromptToolsSubtitle =>
      'Show the Random Prompt button and Random Mode toggle on the generation page';

  @override
  String get settings_enablePromptWeightScroll =>
      'Adjust prompt weight with mouse wheel';

  @override
  String get settings_enablePromptWeightScrollSubtitle =>
      'When prompt text is selected, use the wheel only to adjust its weight and suppress other scroll actions.';

  @override
  String settings_queueRetryCountMax(Object count) {
    return 'Max $count times';
  }

  @override
  String settings_queueRetryIntervalValue(Object min, Object max) {
    return 'Random $min–$max seconds';
  }

  @override
  String settings_decreaseValue(Object field) {
    return 'Decrease $field';
  }

  @override
  String settings_increaseValue(Object field) {
    return 'Increase $field';
  }

  @override
  String get unit_times => 'times';

  @override
  String get unit_seconds => 'seconds';

  @override
  String get settings_notificationSound => 'Completion Sound';

  @override
  String get settings_notificationSoundSubtitle =>
      'Play sound when generation completes';

  @override
  String get settings_notificationCustomSound => 'Custom Sound';

  @override
  String get settings_notificationSelectSound => 'Select Sound';

  @override
  String get settings_notificationResetSound => 'Reset to Default';

  @override
  String get resetToDefault => 'Reset to Default';

  @override
  String get toggleGroupEnabled => 'Toggle group enabled state';

  @override
  String get diyNotAvailableForDefault =>
      'DIY not available for default preset';

  @override
  String get diyNotAvailableHint => 'Please copy to a custom preset to edit';

  @override
  String get statistics_heatmapLess => 'Less';

  @override
  String get statistics_heatmapMore => 'More';

  @override
  String statistics_heatmapActivities(Object count) {
    return '$count activities';
  }

  @override
  String get statistics_heatmapNoActivity => 'No activity';

  @override
  String get sendToHome_dialogTitle => 'Send to Home';

  @override
  String get sendToHome_send => 'Send';

  @override
  String get sendToHome_mainPrompt => 'Send to Main Prompt';

  @override
  String get sendToHome_mainPromptSubtitle =>
      'Fill into the main prompt input field';

  @override
  String get sendToHome_mainPromptPipeSubtitle =>
      'Send the full content to the main prompt (including pipes)';

  @override
  String get sendToHome_smartDecompose => 'Smart Decompose';

  @override
  String sendToHome_smartDecomposeSubtitle(Object count) {
    return 'Main prompt + $count characters';
  }

  @override
  String get sendToHome_replaceCharacter => 'Replace Character Prompt';

  @override
  String get sendToHome_replaceCharacterSubtitle =>
      'Clear existing characters and add as new';

  @override
  String get sendToHome_appendCharacter => 'Append Character Prompt';

  @override
  String get sendToHome_appendCharacterSubtitle =>
      'Keep existing characters and append new';

  @override
  String get sendToHome_fixedTags => 'Send to Fixed Tags';

  @override
  String get sendToHome_fixedTagsSubtitle => 'Append to the fixed tag list';

  @override
  String get sendToHome_sendAsAlias => 'Send as Alias';

  @override
  String sendToHome_sendAsAliasSubtitle(Object name) {
    return 'Wrap as <$name> when sending to home';
  }

  @override
  String get sendToHome_aliasNotNeededForFixedTag =>
      'Fixed tags stay in two-way sync with the library entry, so no alias is needed';

  @override
  String get sendToHome_preview => 'Send Preview';

  @override
  String get sendToHome_characterPrompt => 'Character Prompt';

  @override
  String sendToHome_characterPromptCount(Object count) {
    return 'Character Prompt ($count)';
  }

  @override
  String sendToHome_characterIndex(Object index) {
    return 'Character $index';
  }

  @override
  String get sendToHome_recommended => 'Recommended';

  @override
  String get sendToHome_successMainPrompt => 'Sent to main prompt';

  @override
  String get sendToHome_successReplaceCharacter => 'Character prompt replaced';

  @override
  String get sendToHome_successAppendCharacter => 'Character prompt appended';

  @override
  String get metadataImport_title => 'Select Parameters to Import';

  @override
  String get metadataImport_promptsSection => 'Prompts';

  @override
  String get metadataImport_generationSection => 'Generation Parameters';

  @override
  String get metadataImport_selectAll => 'Select All';

  @override
  String get metadataImport_promptsOnly => 'Prompts Only';

  @override
  String get metadataImport_generationOnly => 'Parameters Only';

  @override
  String get metadataImport_clear => 'Clear';

  @override
  String get metadataImport_mainPrompt => 'Main Prompt';

  @override
  String get metadataImport_fixedTags => 'Fixed Tags';

  @override
  String get metadataImport_fixedSourceStructured =>
      'Source: explicitly recorded by the image';

  @override
  String get metadataImport_fixedSourceLegacy => 'Source: legacy image fields';

  @override
  String get metadataImport_fixedSourceLibrary =>
      'Source: exact match from the current fixed-tag library';

  @override
  String get metadataImport_fixedSourceUnknown =>
      'Source: not recorded; cannot be determined';

  @override
  String get metadataImport_unknownFixedTagsHint =>
      'This image does not record fixed tags. Choose how to handle the currently enabled fixed tags.';

  @override
  String get metadataImport_disableCurrentFixedTags =>
      'Disable current fixed tags (recommended)';

  @override
  String get metadataImport_keepCurrentFixedTags =>
      'Keep and stack with the image prompt';

  @override
  String metadataImport_imageVersionName(Object name) {
    return '$name (image version)';
  }

  @override
  String metadataImport_fixedPrefix(Object text) {
    return 'Prefix: $text';
  }

  @override
  String metadataImport_fixedSuffix(Object text) {
    return 'Suffix: $text';
  }

  @override
  String metadataImport_negativeFixedPrefix(Object text) {
    return 'Undesired Content Prefix: $text';
  }

  @override
  String metadataImport_negativeFixedSuffix(Object text) {
    return 'Undesired Content Suffix: $text';
  }

  @override
  String metadataImport_qualityTagsCount(int count) {
    return 'Quality Tags ($count)';
  }

  @override
  String get metadataImport_negativePrompt => 'Undesired Content';

  @override
  String get metadataImport_characterMode => 'Character import mode';

  @override
  String get metadataImport_characterReplace => 'Replace existing characters';

  @override
  String get metadataImport_characterAppend => 'Append to the end';

  @override
  String metadataImport_characterAppendResult(
    int added,
    int skipped,
    int limit,
  ) {
    return 'Characters added: $added. Skipped: $skipped. Limit: $limit.';
  }

  @override
  String metadataImport_characterModelConflict(int limit) {
    return 'This model supports up to $limit characters. Choose another model or turn off character import.';
  }

  @override
  String metadataImport_characterAppendModelConflict(int count, int limit) {
    return 'You already have $count characters, exceeding the selected model’s limit of $limit. Uncheck “Model” to append, or choose “Replace existing characters”.';
  }

  @override
  String metadataImport_characterPromptsCount(int count) {
    return 'Character Prompts ($count)';
  }

  @override
  String metadataImport_characterIndex(int index, Object text) {
    return 'Character $index: $text';
  }

  @override
  String get metadataImport_referenceSection => 'References';

  @override
  String metadataImport_countUnit(int count) {
    return '$count';
  }

  @override
  String metadataImport_preciseReferenceCount(int count) {
    return 'Precise Reference ($count)';
  }

  @override
  String metadataImport_vibeDetail(Object name, Object strength, Object info) {
    return '$name (Reference Strength $strength%, Information Extracted $info%)';
  }

  @override
  String metadataImport_preciseReferenceDetail(
    int index,
    Object type,
    Object strength,
    Object fidelity,
  ) {
    return 'Reference $index: $type (strength $strength%, fidelity $fidelity%)';
  }

  @override
  String get metadataImport_noData => '(no data)';

  @override
  String metadataImport_selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get metadataImport_readImageMetadata => 'Read Image Metadata';

  @override
  String get metadataImport_readFailed => 'Couldn\'t read the selected image';

  @override
  String get metadataImport_processFailed =>
      'Couldn\'t process the selected image';

  @override
  String get metadataImport_noDataFound => 'No NovelAI metadata found';

  @override
  String get metadataImport_noParamsSelected => 'No parameters selected';

  @override
  String metadataImport_appliedCount(int count) {
    return 'Applied $count parameters';
  }

  @override
  String get shortcut_context_global => 'Global';

  @override
  String get shortcut_context_generation => 'Generation';

  @override
  String get shortcut_context_gallery => 'Gallery List';

  @override
  String get shortcut_context_viewer => 'Image Viewer';

  @override
  String get shortcut_context_tag_library => 'Tag Library';

  @override
  String get shortcut_context_random_config => 'Random Config';

  @override
  String get shortcut_context_settings => 'Settings';

  @override
  String get shortcut_context_input => 'Input Field';

  @override
  String get shortcut_action_navigate_to_generation => 'Generation Page';

  @override
  String get shortcut_action_navigate_to_local_gallery => 'Local Gallery';

  @override
  String get shortcut_action_navigate_to_online_gallery => 'Online Gallery';

  @override
  String get shortcut_action_navigate_to_random_config => 'Random Config';

  @override
  String get shortcut_action_navigate_to_tag_library => 'Tag Library';

  @override
  String get shortcut_action_navigate_to_statistics => 'Statistics';

  @override
  String get shortcut_action_navigate_to_settings => 'Settings';

  @override
  String get shortcut_action_navigate_to_vibe_library => 'Vibe Library';

  @override
  String get shortcut_action_generate_image => 'Generate Image';

  @override
  String get shortcut_action_generation_prev_image =>
      'Previous preview (linked history)';

  @override
  String get shortcut_action_generation_next_image =>
      'Next preview (linked history)';

  @override
  String get shortcut_action_cancel_generation => 'Cancel Generation';

  @override
  String get shortcut_action_add_to_queue => 'Add to Queue';

  @override
  String get shortcut_action_random_prompt => 'Random Prompt';

  @override
  String get shortcut_action_clear_prompt => 'Clear Prompt';

  @override
  String get shortcut_action_toggle_prompt_mode => 'Toggle Prompt Mode';

  @override
  String get shortcut_action_open_tag_library => 'Open Tag Library';

  @override
  String get shortcut_action_save_image => 'Save Image';

  @override
  String get shortcut_action_upscale_image => 'Upscale Image';

  @override
  String get shortcut_action_copy_image => 'Copy Image';

  @override
  String get shortcut_action_fullscreen_preview => 'Fullscreen Preview';

  @override
  String get shortcut_action_open_params_panel => 'Open Params Panel';

  @override
  String get shortcut_action_open_history_panel => 'Open History Panel';

  @override
  String get shortcut_action_reuse_params => 'Reuse Parameters';

  @override
  String get shortcut_action_previous_image => 'Previous Image';

  @override
  String get shortcut_action_next_image => 'Next Image';

  @override
  String get shortcut_action_first_image => 'First Image';

  @override
  String get shortcut_action_last_image => 'Last Image';

  @override
  String get shortcut_action_zoom_in => 'Zoom In';

  @override
  String get shortcut_action_zoom_out => 'Zoom Out';

  @override
  String get shortcut_action_reset_zoom => 'Reset Zoom';

  @override
  String get shortcut_action_toggle_fullscreen => 'Toggle Fullscreen';

  @override
  String get shortcut_action_close_viewer => 'Close Viewer';

  @override
  String get shortcut_action_toggle_favorite => 'Toggle Favorite';

  @override
  String get shortcut_action_copy_prompt => 'Copy Prompt';

  @override
  String get shortcut_action_reuse_gallery_params => 'Reuse Parameters';

  @override
  String get shortcut_action_delete_image => 'Delete Image';

  @override
  String get shortcut_action_previous_page => 'Previous Page';

  @override
  String get shortcut_action_next_page => 'Next Page';

  @override
  String get shortcut_action_refresh_gallery => 'Refresh Gallery';

  @override
  String get shortcut_action_focus_search => 'Focus Search';

  @override
  String get shortcut_action_enter_selection_mode => 'Enter Selection Mode';

  @override
  String get shortcut_action_open_filter_panel => 'Open Filter Panel';

  @override
  String get shortcut_action_clear_filter => 'Clear Filter';

  @override
  String get shortcut_action_toggle_category_panel => 'Toggle Category Panel';

  @override
  String get shortcut_action_jump_to_date => 'Jump to Date';

  @override
  String get shortcut_action_open_folder => 'Open Folder';

  @override
  String get shortcut_action_select_all_tags => 'Select All Tags';

  @override
  String get shortcut_action_deselect_all_tags => 'Deselect All Tags';

  @override
  String get shortcut_action_new_category => 'New Category';

  @override
  String get shortcut_action_new_tag => 'New Tag';

  @override
  String get shortcut_action_search_tags => 'Search Tags';

  @override
  String get shortcut_action_batch_delete_tags => 'Batch Delete Tags';

  @override
  String get shortcut_action_batch_copy_tags => 'Batch Copy Tags';

  @override
  String get shortcut_action_send_to_home => 'Send to Home';

  @override
  String get shortcut_action_exit_selection_mode => 'Exit Selection Mode';

  @override
  String get shortcut_action_sync_danbooru => 'Sync Danbooru';

  @override
  String get shortcut_action_generate_preview => 'Generate Preview';

  @override
  String get shortcut_action_search_presets => 'Search Presets';

  @override
  String get shortcut_action_new_preset => 'New Preset';

  @override
  String get shortcut_action_duplicate_preset => 'Duplicate Preset';

  @override
  String get shortcut_action_delete_preset => 'Delete Preset';

  @override
  String get shortcut_action_close_config => 'Close Config';

  @override
  String get shortcut_action_minimize_to_tray => 'Minimize to Tray';

  @override
  String get shortcut_action_quit_app => 'Quit Application';

  @override
  String get shortcut_action_show_shortcut_help => 'Show Shortcut Help';

  @override
  String get shortcut_action_toggle_queue => 'Toggle Queue';

  @override
  String get shortcut_action_toggle_queue_pause => 'Toggle Queue Pause';

  @override
  String get shortcut_action_toggle_theme => 'Toggle Theme';

  @override
  String get shortcut_action_vibe_import => 'Import Vibe';

  @override
  String get shortcut_action_vibe_export => 'Export Vibe';

  @override
  String get shortcut_action_vibe_detail_send_to_generation =>
      'Send to Generation';

  @override
  String get shortcut_action_vibe_detail_export => 'Export';

  @override
  String get shortcut_action_vibe_detail_rename => 'Rename';

  @override
  String get shortcut_action_vibe_detail_delete => 'Delete';

  @override
  String get shortcut_action_vibe_detail_toggle_favorite => 'Toggle Favorite';

  @override
  String get shortcut_action_vibe_detail_prev_sub_vibe => 'Previous Child Vibe';

  @override
  String get shortcut_action_vibe_detail_next_sub_vibe => 'Next Child Vibe';

  @override
  String get shortcut_settings_title => 'Keyboard Shortcuts';

  @override
  String get shortcut_settings_enable => 'Enable Shortcuts';

  @override
  String get shortcut_settings_show_badges => 'Show Shortcut Badges';

  @override
  String get shortcut_settings_show_in_tooltips => 'Show in Tooltips';

  @override
  String get shortcut_settings_reset_all => 'Reset All to Default';

  @override
  String get shortcut_settings_search => 'Search shortcuts...';

  @override
  String get shortcut_settings_press_key => 'Press key combination...';

  @override
  String get shortcut_help_title => 'Keyboard Shortcuts Help';

  @override
  String get shortcut_help_search => 'Search shortcuts...';

  @override
  String get shortcut_help_all => 'All';

  @override
  String get shortcut_help_tip =>
      'Tip: press F1 or ? anytime to open this help dialog';

  @override
  String get shortcut_help_fabTooltip => 'Keyboard Shortcuts Help (F1)';

  @override
  String get shortcut_editor_recordingInline => 'Press shortcut...';

  @override
  String get shortcut_editor_pressEscToCancel => 'Press Esc to cancel';

  @override
  String get shortcut_editor_clickToRecord => 'Click to start recording';

  @override
  String shortcut_editor_conflictWith(Object action) {
    return 'This shortcut conflicts with \"$action\"';
  }

  @override
  String get drop_dialogTitle => 'How to use this image?';

  @override
  String get drop_actions => 'Actions';

  @override
  String get drop_hint => 'Drop image here';

  @override
  String get drop_img2img => 'Image2Image';

  @override
  String get drop_reversePrompt => 'Reverse Prompt';

  @override
  String get drop_vibeTransfer => 'Vibe Transfer';

  @override
  String get drop_characterReference => 'Precise Reference';

  @override
  String get drop_unsupportedFormat => 'Unsupported file format';

  @override
  String get drop_addedToImg2Img => 'Added to Image2Image';

  @override
  String get drop_addedToReversePrompt => 'Added to Reverse Prompt';

  @override
  String get drop_addedToVibe => 'Added to Vibe Transfer';

  @override
  String drop_addedMultipleToVibe(int count) {
    return 'Added $count vibe references';
  }

  @override
  String get drop_addedToCharacterRef => 'Added to Precise Reference';

  @override
  String get drop_extractMetadata => 'Send to Text to Image';

  @override
  String get drop_extractMetadataSubtitle =>
      'Choose prompts, fixed tags, and generation parameters to apply';

  @override
  String get drop_addToQueue => 'Add to Queue';

  @override
  String get drop_addToQueueSubtitle =>
      'Extract prompt and add to generation queue';

  @override
  String get drop_vibeDetected => 'Pre-encoded Vibe detected (saves 2 Anlas)';

  @override
  String drop_vibeStrength(Object value) {
    return 'Strength: $value%';
  }

  @override
  String drop_vibeInfoExtracted(Object value) {
    return 'Information Extracted: $value%';
  }

  @override
  String get drop_reuseVibe => 'Reuse Vibe';

  @override
  String get drop_reuseVibeSubtitle => 'Use pre-encoded data directly (free)';

  @override
  String get drop_useAsRawImage => 'Use as Raw Image';

  @override
  String get drop_useAsRawImageSubtitle => 'Re-encode (costs 2 Anlas)';

  @override
  String get drop_dragToImg2ImgOrOther =>
      'Drag to Image2Image or another target';

  @override
  String get drop_metadataDetected => 'NovelAI metadata detected';

  @override
  String get drop_metadataParseFailed => 'Metadata could not be parsed';

  @override
  String get drop_metadataParseFailedHint =>
      'The image contains metadata fields that cannot currently be read. Other image actions remain available.';

  @override
  String get drop_metadataErrorDetails => 'View error details';

  @override
  String get drop_positivePrompt => 'Prompt';

  @override
  String get drop_negativePrompt => 'Undesired Content';

  @override
  String drop_characterPrompts(int count) {
    return 'Character Prompts ($count)';
  }

  @override
  String drop_characterPositivePrompt(int index) {
    return 'Character $index Positive Prompt';
  }

  @override
  String drop_characterNegativePrompt(int index) {
    return 'Character $index Undesired Content';
  }

  @override
  String get drop_promptNotRecorded => 'Not recorded';

  @override
  String get drop_promptCopy => 'Copy';

  @override
  String get drop_promptAddWhole => 'Add full prompt to library';

  @override
  String get drop_promptAddSelection => 'Add to library';

  @override
  String get drop_promptLibraryTitle => 'Add to Library';

  @override
  String get drop_promptLibraryWriteMode => 'Write mode';

  @override
  String get drop_promptLibraryCreate => 'New';

  @override
  String get drop_promptLibraryAppend => 'Append';

  @override
  String get drop_promptLibraryOverwrite => 'Replace';

  @override
  String get drop_promptLibraryAliasHint =>
      'This name is also used by <library name> references';

  @override
  String get drop_promptLibraryTarget => 'Target entry';

  @override
  String get drop_promptLibrarySelectTarget => 'Select an entry to update';

  @override
  String get drop_promptLibrarySeparator => 'Separator';

  @override
  String get drop_promptLibrarySeparatorComma => 'Comma + space';

  @override
  String get drop_promptLibrarySeparatorNewline => 'New line';

  @override
  String get drop_promptLibrarySeparatorNone => 'No separator';

  @override
  String drop_promptLibraryCharacterCount(int count) {
    return '$count characters';
  }

  @override
  String get drop_promptLibraryExactContentHint =>
      'Saves this text without cleaning, reordering, or completing it';

  @override
  String get drop_promptLibraryResultPreview => 'Result preview';

  @override
  String drop_promptLibraryDuplicate(Object name) {
    return 'The same content already exists in “$name”';
  }

  @override
  String get drop_promptLibraryNameConflict =>
      'This name already exists. Rename it, append, or replace';

  @override
  String drop_promptLibraryOverwriteWarning(Object name) {
    return 'This will replace all prompt content in “$name”';
  }

  @override
  String get drop_promptLibraryMore => 'More options';

  @override
  String get drop_promptLibraryConfirmOverwrite => 'Replace';

  @override
  String get drop_promptLibrarySaved => 'Saved to library';

  @override
  String get drop_promptLibrarySaveFailed => 'Failed to save the library entry';

  @override
  String get drop_promptLibraryPositiveName => 'Prompt snippet';

  @override
  String get drop_promptLibraryNegativeName => 'Undesired content snippet';

  @override
  String get preciseRef_title => 'Precise Reference';

  @override
  String get preciseRef_description =>
      'Add reference images and set type and parameters. Multiple references can be used simultaneously.';

  @override
  String get preciseRef_addReference => 'Add Reference';

  @override
  String get preciseRef_clearAll => 'Clear All';

  @override
  String get preciseRef_remove => 'Remove';

  @override
  String get preciseRef_referenceType => 'Reference Type';

  @override
  String get preciseRef_strength => 'Strength';

  @override
  String get preciseRef_fidelity => 'Fidelity';

  @override
  String get preciseRef_supportedModels =>
      'Precise Reference is available on V4.5 and V5 models';

  @override
  String get preciseRef_typeCharacter => 'Character';

  @override
  String get preciseRef_typeStyle => 'Style';

  @override
  String get preciseRef_typeCharacterAndStyle => 'Character + Style';

  @override
  String get preciseRef_typeOutfit => 'Outfit';

  @override
  String get preciseRef_preferSameOutfit => 'Prefer the same outfit';

  @override
  String get preciseRef_outfitUnsupported =>
      'This model skips outfit references during generation.';

  @override
  String get preciseRef_inpaintUnsupported =>
      'This model skips Precise Reference during inpainting.';

  @override
  String preciseRef_limitExceeded(int max) {
    return 'Use at most $max precise references. Remove or disable the extras.';
  }

  @override
  String get preciseRef_costHint =>
      'Using Precise Reference consumes extra Anlas';

  @override
  String get preciseRef_costBadge => 'Uses Anlas';

  @override
  String get preciseRef_dropToAdd => 'Release to add precise reference';

  @override
  String preciseRef_addedCount(int count) {
    return 'Added $count precise references';
  }

  @override
  String preciseRef_removedCount(int count) {
    return 'Removed $count precise references';
  }

  @override
  String get vibeLibrary_title => 'Vibe Library';

  @override
  String get vibeLibrary_categories => 'Categories';

  @override
  String get vibeLibrary_createCategoryTitle => 'New Category';

  @override
  String get vibeLibrary_categoryNameHint => 'Enter category name';

  @override
  String get vibeLibrary_createCategoryConfirm => 'Create';

  @override
  String get vibeLibrary_deleteCategoryTitle => 'Confirm Delete';

  @override
  String get vibeLibrary_deleteCategoryContent =>
      'Delete this category? Vibes in it will be moved to Uncategorized.';

  @override
  String get vibeLibrary_sortTooltip => 'Sort by';

  @override
  String get vibeLibrary_hideCategoryPanel => 'Hide category panel';

  @override
  String get vibeLibrary_showCategoryPanel => 'Show category panel';

  @override
  String get vibeLibrary_enterSelectionMode => 'Enter selection mode';

  @override
  String get vibeLibrary_importTooltip =>
      'Import Vibe files or PNG/JPG/JPEG/WEBP images (right-click for more options)';

  @override
  String get vibeLibrary_exportTooltip => 'Export Vibe to file';

  @override
  String get vibeLibrary_openFolderTooltip => 'Open Vibe library folder';

  @override
  String get vibeLibrary_refresh => 'Refresh';

  @override
  String vibeLibrary_totalCount(Object count) {
    return '$count Vibes';
  }

  @override
  String get vibeLibrary_noCategoriesAvailable => 'No categories available';

  @override
  String get vibeLibrary_moveToCategory => 'Move to Category';

  @override
  String get vibeLibrary_uncategorized => 'Uncategorized';

  @override
  String vibeLibrary_movedToCategory(Object count) {
    return 'Moved $count Vibes';
  }

  @override
  String get vibeLibrary_favoriteStatusUpdated => 'Favorite status updated';

  @override
  String get vibeLibrary_importFromFile => 'Import from File';

  @override
  String get vibeLibrary_importFromImage => 'Import from Image';

  @override
  String get vibeLibrary_importFromClipboard =>
      'Import Encoded Data from Clipboard';

  @override
  String vibeLibrary_openFolderFailed(Object error) {
    return 'Failed to open folder: $error';
  }

  @override
  String get vibeLibrary_importFileDialogTitle => 'Select Vibe files to import';

  @override
  String get vibeLibrary_preparingImport => 'Preparing import...';

  @override
  String vibeLibrary_importSuccessCount(Object count) {
    return 'Imported $count Vibes';
  }

  @override
  String vibeLibrary_importSummary(Object success, Object failed) {
    return 'Import complete: $success succeeded, $failed failed';
  }

  @override
  String get vibeLibrary_dropImportHint =>
      'Drop .naiv4vibe/.naiv4vibebundle/.png/.jpg/.jpeg/.webp files or folders here to import';

  @override
  String get vibeLibrary_importing => 'Importing...';

  @override
  String get vibeLibrary_tooManyTitle => 'Too Many Vibes';

  @override
  String vibeLibrary_tooManySelectedContent(Object count) {
    return 'Selected $count Vibes, but at most 16 can be used at once.\n\nPlease reduce the selection and try again.';
  }

  @override
  String vibeLibrary_tooManyExistingContent(Object current, Object remaining) {
    return 'The generation page already has $current Vibes. You can add $remaining more.\n\nPlease reduce the selection and try again.';
  }

  @override
  String vibeLibrary_sentToGenerationCount(Object count) {
    return 'Sent $count Vibes to generation';
  }

  @override
  String vibeLibrary_deleteSelectedContent(Object count) {
    return 'Delete $count selected Vibes? This action cannot be undone.';
  }

  @override
  String vibeLibrary_deletedCount(Object count) {
    return 'Deleted $count Vibes';
  }

  @override
  String get vibeLibrary_markEncodingModel => 'Mark encoding model';

  @override
  String vibeLibrary_markEncodingModelContent(Object count, Object model) {
    return 'Mark the selected $count Vibes as encoded for \"$model\" and rewrite their library files.\n\nUse this for entries mislabelled with another model, which makes every generation re-encode and spend Anlas. If those encodings really came from a different model, results may not match expectations.';
  }

  @override
  String vibeLibrary_encodingModelMarked(Object count) {
    return 'Updated the encoding model of $count Vibes';
  }

  @override
  String get vibeLibrary_importImageDialogTitle =>
      'Select images containing Vibe data';

  @override
  String get vibeLibrary_clipboardEmpty => 'Clipboard is empty';

  @override
  String get vibeLibrary_encodeTimeout =>
      'Encoding timed out. Please check your network connection.';

  @override
  String get vibeLibrary_unknownError => 'Unknown error';

  @override
  String get vibeLibrary_save => 'Save to Library';

  @override
  String get vibeLibrary_import => 'Import Vibe';

  @override
  String get vibeLibrary_searchHint => 'Search name, tags...';

  @override
  String get vibeLibrary_empty => 'Vibe Library is empty';

  @override
  String get vibeLibrary_emptyHint => 'Add some entries to Vibe Library first';

  @override
  String get vibeLibrary_allVibes => 'All Vibes';

  @override
  String get vibeLibrary_favorites => 'Favorites';

  @override
  String get vibeLibrary_sendToGeneration => 'Send to Generation';

  @override
  String get vibeLibrary_newSubCategory => 'New Subcategory';

  @override
  String get vibeLibrary_maxVibesReached => 'Maximum limit reached (16 vibes)';

  @override
  String get vibeLibrary_bundleReadFailed =>
      'Failed to read bundle file, using single file mode';

  @override
  String categoryError_loadFailed(String error) {
    return 'Failed to load categories: $error';
  }

  @override
  String categoryError_syncFailed(String error) {
    return 'Failed to sync categories: $error';
  }

  @override
  String get categoryError_nameEmpty => 'Category name cannot be empty';

  @override
  String get categoryError_parentNotFound => 'Parent category does not exist';

  @override
  String categoryError_createFailed(String error) {
    return 'Failed to create category: $error';
  }

  @override
  String get categoryError_notFound => 'Category does not exist';

  @override
  String categoryError_renameFailed(String error) {
    return 'Failed to rename category: $error';
  }

  @override
  String get categoryError_invalidMove =>
      'A category cannot be moved under one of its descendants';

  @override
  String categoryError_moveFailed(String error) {
    return 'Failed to move category: $error';
  }

  @override
  String get categoryError_hasSubcategories =>
      'This category contains subcategories. Delete them first.';

  @override
  String categoryError_deleteFailed(String error) {
    return 'Failed to delete category: $error';
  }

  @override
  String categoryError_moveImageFailed(String error) {
    return 'Failed to move image: $error';
  }

  @override
  String categoryError_moveImagesFailed(String error) {
    return 'Failed to move images: $error';
  }

  @override
  String categoryError_reorderFailed(String error) {
    return 'Failed to reorder categories: $error';
  }

  @override
  String get vibeBulkTag_actionPreview => 'Change preview';

  @override
  String get vibeDetail_strengthDescription =>
      'Controls how strongly this Vibe influences generated results';

  @override
  String get vibeDetail_infoExtractedDescription =>
      'Controls how much information is extracted from the source image (costs 2 Anlas)';

  @override
  String get vibeDetail_statistics => 'Statistics';

  @override
  String get vibeDetail_usageCount => 'Times used';

  @override
  String vibeDetail_timesUsed(int count) {
    return '$count times';
  }

  @override
  String get vibeDetail_lastUsed => 'Last used';

  @override
  String get vibeDetail_neverUsed => 'Never used';

  @override
  String get vibeDetail_createdAt => 'Created';

  @override
  String get vibeDetail_saveParameters => 'Save Parameters';

  @override
  String get vibe_export_title => 'Export Vibe';

  @override
  String get vibe_export_format => 'Export Format';

  @override
  String get vibe_export_multipleFormatsHint =>
      'Select multiple formats if needed. Each format creates a separate export result.';

  @override
  String get vibe_selector_title => 'Select Vibe';

  @override
  String get vibe_selector_recent => 'Recent';

  @override
  String get vibe_export_include_thumbnails => 'Include Thumbnails';

  @override
  String get vibe_export_include_thumbnails_subtitle =>
      'Include thumbnail preview in export file';

  @override
  String get vibe_export_singleFile => 'Single file (.naiv4vibe)';

  @override
  String get vibe_export_singleFileDescription =>
      'Export each Vibe as a separate file, suitable for sharing one Vibe';

  @override
  String get vibe_export_bundleFile => 'Bundle file (.naiv4vibebundle)';

  @override
  String get vibe_export_bundleFileDescription =>
      'Pack multiple Vibes into one file, suitable for batch backup';

  @override
  String get vibe_export_embedIntoPng => 'Embed into PNG';

  @override
  String get vibe_export_embedIntoPngDescription =>
      'Export a single Vibe by embedding its data into PNG metadata';

  @override
  String get vibe_export_exportable => 'Exportable';

  @override
  String get vibe_export_notExportable => 'Not exportable';

  @override
  String get vibe_export_selectVibesToExport => 'Select Vibes to export';

  @override
  String vibe_export_exportSelected(int count) {
    return 'Export ($count)';
  }

  @override
  String vibe_export_strengthPercent(int percent) {
    return 'Strength: $percent%';
  }

  @override
  String get vibe_export_pngCarrierImage => 'PNG carrier image';

  @override
  String get vibe_export_noUsablePngCarrier =>
      'This Vibe has no directly usable PNG carrier image. You can choose an external PNG image as the carrier.';

  @override
  String get vibe_export_selectExternalPngImage =>
      'Select external PNG image...';

  @override
  String get vibe_export_changeExternalPngImage =>
      'Change external PNG image...';

  @override
  String get vibe_export_useVibeImageInstead => 'Use Vibe image instead';

  @override
  String vibe_export_usingExternalPng(String fileName) {
    return 'Using external PNG: $fileName';
  }

  @override
  String get vibe_export_selectPngImage => 'Select PNG image';

  @override
  String get vibe_export_invalidPngImage =>
      'The selected file is not a valid PNG image';

  @override
  String vibe_export_selectPngImageFailed(String error) {
    return 'Failed to select PNG image: $error';
  }

  @override
  String vibe_export_embeddingPng(String name) {
    return 'Embedding PNG: $name';
  }

  @override
  String vibe_export_exportCompleteCounts(int successCount, int failCount) {
    return 'Export complete: $successCount succeeded, $failCount failed';
  }

  @override
  String vibe_export_exportCompletePath(String path) {
    return 'Export complete: $path';
  }

  @override
  String vibe_export_packingVibes(int count) {
    return 'Packing $count Vibes...';
  }

  @override
  String vibe_export_exportingName(String name) {
    return 'Exporting: $name';
  }

  @override
  String get vibe_export_selectExportFolder => 'Select export folder';

  @override
  String get vibe_export_generatingBundleFile => 'Generating bundle file...';

  @override
  String vibe_export_bundleTitle(String name) {
    return 'Export Bundle: $name';
  }

  @override
  String vibe_export_vibesTitle(int count) {
    return 'Export Vibes ($count selected)';
  }

  @override
  String get vibe_export_method => 'Export Method';

  @override
  String get vibe_export_wholeBundle => 'Whole Bundle';

  @override
  String get vibe_export_internalVibe => 'Internal Vibe';

  @override
  String vibe_export_wholeBundleDescription(int count) {
    return 'Export as a .naiv4vibebundle file containing all $count vibes';
  }

  @override
  String vibe_export_internalVibeDescription(int count) {
    return 'Select internal bundle vibes to export separately as .naiv4vibe files ($count total)';
  }

  @override
  String get vibe_export_exportBundle => 'Export Bundle';

  @override
  String get vibe_export_exportAsFiles => 'Export as Files';

  @override
  String get vibe_export_exportBundleDescription =>
      'Export as a .naiv4vibebundle file';

  @override
  String get vibe_export_exportAsFilesDescription =>
      'Export as .naiv4vibe or .naiv4vibebundle files';

  @override
  String get vibe_export_exportAsZip => 'Export as ZIP';

  @override
  String get vibe_export_exportAsZipDescription =>
      'Pack the selected Vibe library entries into a .zip as separate files';

  @override
  String get vibe_export_compressData => 'Compress data';

  @override
  String get vibe_export_compressDataDescription =>
      'Use compression to reduce file size (recommended for batch export)';

  @override
  String get vibe_export_zipCompressDescription =>
      'Compress files inside the ZIP to reduce size';

  @override
  String get vibe_export_exportAsPng => 'Export as PNG';

  @override
  String get vibe_export_pngInternalBundleUnsupported =>
      'Embedding into an image is not supported when exporting a single internal bundle vibe';

  @override
  String get vibe_export_embedVibeDataIntoPng =>
      'Embed Vibe data into PNG metadata';

  @override
  String get vibe_export_batchPngUsesFirstImage =>
      'Batch export uses each Vibe\'s first available image. Entries without images are skipped automatically.';

  @override
  String get vibe_export_exportCarrierImage => 'Export carrier image';

  @override
  String get vibe_export_usingExternalCarrierImage =>
      'Using an external PNG as the export carrier image';

  @override
  String get vibe_export_exportAsEncodings => 'Export as Encodings';

  @override
  String get vibe_export_exportAsEncodingsDescription =>
      'Export data as encodings (JSON or Base64)';

  @override
  String get vibe_export_jsonDescription =>
      'Export as a formatted JSON file for easier reading and editing';

  @override
  String get vibe_export_base64Description =>
      'Export as plain Base64 for copying and sharing';

  @override
  String get vibe_export_selectAtLeastOneMethod =>
      'Select at least one export method';

  @override
  String get vibe_export_batchPngUnsupported =>
      'Batch Vibe export does not support embedding into PNG. Use the single Vibe export screen.';

  @override
  String get vibe_export_selectPngCarrier =>
      'Select a PNG carrier image for export';

  @override
  String get vibe_export_selectAtLeastOneInternalVibe =>
      'Select at least one internal vibe to export';

  @override
  String get vibe_export_selectVibeExportFolder => 'Select Vibe export folder';

  @override
  String get vibe_export_saveEncodingFile => 'Save encoding file';

  @override
  String get vibe_export_preparingExport => 'Preparing export...';

  @override
  String vibe_export_preparingVibeProgress(int current, int total) {
    return 'Reading Vibe $current/$total...';
  }

  @override
  String get vibe_export_exportingBundle => 'Exporting Bundle...';

  @override
  String get vibe_export_exportingZip => 'Exporting ZIP...';

  @override
  String get vibe_export_embeddingImage => 'Embedding image...';

  @override
  String get vibe_export_exportingEncoding => 'Exporting encoding...';

  @override
  String vibe_export_exportFailedWithError(String error) {
    return 'Export failed: $error';
  }

  @override
  String get vibe_export_noExportableEntries => 'No exportable Vibe entries';

  @override
  String get vibe_export_bundleFilePathEmpty => 'Bundle file path is empty';

  @override
  String vibe_export_invalidImageFormatWithError(String error) {
    return 'Invalid image format: $error';
  }

  @override
  String vibe_export_embedFailedWithError(String error) {
    return 'Embed failed: $error';
  }

  @override
  String vibe_export_embedImageFailedWithError(String error) {
    return 'Failed to embed image: $error';
  }

  @override
  String vibe_export_extractingVibeProgress(int current, int total) {
    return 'Extracting vibe $current/$total...';
  }

  @override
  String vibe_export_selectImageFailed(String error) {
    return 'Failed to select image: $error';
  }

  @override
  String vibe_export_dialogTitle(int count) {
    return 'Export $count Vibes';
  }

  @override
  String get vibe_export_chooseMethod => 'Choose how to export the vibes';

  @override
  String get vibe_export_asBundle => 'As Bundle';

  @override
  String get vibe_export_individually => 'Individually';

  @override
  String get vibe_export_noData => 'No data to export';

  @override
  String get vibe_export_success => 'Export successful';

  @override
  String get vibe_export_failed => 'Export failed';

  @override
  String vibe_export_skipped(int count) {
    return 'Skipped $count vibes without data';
  }

  @override
  String vibe_export_bundleSuccess(int count) {
    return 'Bundle exported: $count vibes';
  }

  @override
  String get vibe_export_selectToEmbed => 'Select vibes to embed';

  @override
  String get vibe_export_pngRequired => 'PNG file required';

  @override
  String get vibe_export_noEmbeddableData => 'No embeddable data';

  @override
  String vibe_export_embedSuccess(int count) {
    return 'Embedded $count vibes into image';
  }

  @override
  String get vibe_export_embedFailed => 'Embed failed';

  @override
  String get vibe_embedToImage => 'Embed to Image';

  @override
  String get vibe_import_skip => 'Skip';

  @override
  String get vibe_import_confirm => 'Confirm';

  @override
  String get vibe_import_encodingCost => 'Encoding will cost 2 Anlas';

  @override
  String get vibe_import_encodingFailed => 'Encoding failed';

  @override
  String get vibe_import_title => 'Import from Library';

  @override
  String vibe_import_result(int count) {
    return 'Imported $count vibes';
  }

  @override
  String get vibe_import_fileParseFailed => 'Failed to parse file';

  @override
  String get vibe_import_fileSelectionFailed => 'File selection failed';

  @override
  String get vibe_import_importFailed => 'Import failed';

  @override
  String get vibe_import_bundleTitle => 'Import Vibe Bundle';

  @override
  String get vibe_import_bundleChooseMethod => 'Choose import method';

  @override
  String get vibe_import_bundleAsWhole => 'Import as whole';

  @override
  String get vibe_import_bundleAsWholeDescription =>
      'Keep the bundle structure and import it as one library entry';

  @override
  String get vibe_import_bundleSplitEntries => 'Split into separate entries';

  @override
  String get vibe_import_bundleSplitEntriesDescription =>
      'Import each vibe as a separate library entry';

  @override
  String get vibe_import_bundleSelectVibes => 'Select vibes to import';

  @override
  String get vibe_import_bundleSelectVibesDescription =>
      'Import only the selected vibes';

  @override
  String get vibe_import_bundleConfigureEachVibe =>
      'Configure each Vibe\'s parameters';

  @override
  String get vibe_import_bundleSelectAndConfigureEachVibe =>
      'Select and configure each Vibe\'s parameters';

  @override
  String vibe_import_bundleSelectedCount(int selected, int total) {
    return '$selected/$total selected';
  }

  @override
  String get vibe_saveToLibrary_title => 'Save to Library';

  @override
  String get vibe_saveToLibrary_strength => 'Strength';

  @override
  String get vibe_saveToLibrary_infoExtracted => 'Information Extracted';

  @override
  String vibe_saveToLibrary_saving(int count) {
    return 'Saving $count vibes';
  }

  @override
  String get vibe_saveToLibrary_saveFailed => 'Failed to save to library';

  @override
  String vibe_saveToLibrary_savingCount(int count) {
    return 'Saving $count vibes';
  }

  @override
  String get vibe_saveToLibrary_nameLabel => 'Name';

  @override
  String get vibe_saveToLibrary_nameHint => 'Enter vibe name';

  @override
  String vibe_saveToLibrary_mixed(int saved, int reused) {
    return 'Saved $saved, reused $reused';
  }

  @override
  String vibe_saveToLibrary_saved(int count) {
    return 'Saved $count to library';
  }

  @override
  String vibe_saveToLibrary_reused(int count) {
    return 'Reused $count from library';
  }

  @override
  String get vibe_saveToLibrary_saveAsBundle => 'Save as bundle';

  @override
  String vibe_saveToLibrary_saveAsBundleDescription(int count) {
    return 'Save $count Vibes as one bundle';
  }

  @override
  String get vibe_saveToLibrary_tagHint => 'Enter a tag, then press Add';

  @override
  String get vibe_maxReached => 'Maximum 16 vibes reached';

  @override
  String vibe_addedCount(int count) {
    return 'Added $count vibes';
  }

  @override
  String get vibe_statusEncoded => 'Encoded';

  @override
  String get vibe_statusEncoding => 'Encoding...';

  @override
  String get vibe_statusPendingEncode => 'Encode (2 Anlas)';

  @override
  String get vibe_statusNeedsReencode => 'Re-encode (2 Anlas)';

  @override
  String get vibe_statusSourceImageRequired => 'Source image required';

  @override
  String get vibe_encodeDialogTitle => 'Confirm Vibe Encoding';

  @override
  String get vibe_encodeDialogMessage => 'Encode this image for generation?';

  @override
  String get vibe_encodeCostWarning => 'This will cost 2 Anlas (credits)';

  @override
  String get vibe_encodeButton => 'Encode';

  @override
  String get vibe_encodeSuccess => 'Vibe encoded successfully!';

  @override
  String get vibe_encodeFailed => 'Vibe encoding failed, please retry';

  @override
  String vibe_encodeError(String error) {
    return 'Encoding failed: $error';
  }

  @override
  String get shortcuts_customize => 'Customize Shortcuts';

  @override
  String get image_editor_select_tool => 'Select Tool';

  @override
  String get selection_clear_selection => 'Clear Selection';

  @override
  String get selection_invert_selection => 'Invert Selection';

  @override
  String get selection_cut_to_layer => 'Cut to Layer';

  @override
  String get search_results => 'Search Results';

  @override
  String get search_noResults => 'No matching results';

  @override
  String get addToCurrent => 'Add to Current';

  @override
  String get replaceExisting => 'Replace Existing';

  @override
  String get confirmSelection => 'Confirm Selection';

  @override
  String get selectAll => 'Select All';

  @override
  String get clearSelection => 'Clear';

  @override
  String get clearFilters => 'Clear Filters';

  @override
  String get shortcut_context_vibe_detail => 'Vibe Detail';

  @override
  String get vibeSelectorFilterFavorites => 'Favorites';

  @override
  String get vibeSelectorFilterSourceAll => 'All Types';

  @override
  String get vibeSelectorSortCreated => 'Created';

  @override
  String get vibeSelectorSortLastUsed => 'Last Used';

  @override
  String get vibeSelectorSortUsedCount => 'Usage Count';

  @override
  String get vibeSelectorSortName => 'Name';

  @override
  String vibeSelectorItemsCount(int count) {
    return '$count items';
  }

  @override
  String get tray_show => 'Show Window';

  @override
  String get tray_exit => 'Exit';

  @override
  String get settings_shortcutsSubtitle => 'Customize keyboard shortcuts';

  @override
  String get settings_openFolder => 'Open folder';

  @override
  String get settings_openFolderFailed => 'Failed to open folder';

  @override
  String get settings_pleaseLoginFirst => 'Please login first';

  @override
  String get settings_accountNotFound => 'Account information not found';

  @override
  String get settings_goToLoginPage => 'Go to login page';

  @override
  String get settings_vibePathSaved => 'Vibe library path saved';

  @override
  String get settings_selectFolderFailed => 'Failed to select folder';

  @override
  String get settings_hivePathSaved =>
      'Data storage path saved, effective after restart';

  @override
  String get settings_restartRequiredTitle => 'Restart Required';

  @override
  String get settings_changePathConfirm =>
      'After changing the data storage path, the app needs to restart to take effect.\\n\\nThe new path will take effect on the next startup. Continue?';

  @override
  String get settings_resetPathConfirm =>
      'After resetting the data storage path, the app needs to restart to take effect.\\n\\nThe default path will take effect on the next startup. Continue?';

  @override
  String get settings_kritaBridgeEnable => 'Enable Krita local bridge';

  @override
  String get settings_kritaBridgeDisabledText =>
      'Off by default; listens only on local 127.0.0.1 when enabled';

  @override
  String get settings_kritaBridgeStartingText =>
      'Starting local bridge service...';

  @override
  String get settings_kritaBridgeListeningText =>
      'Waiting for Krita plugin connection';

  @override
  String get settings_kritaBridgeConnectedText => 'Krita plugin connected';

  @override
  String get settings_kritaBridgeErrorText =>
      'Startup failed, check the error message';

  @override
  String get settings_kritaBridgeDisabled => 'Disabled';

  @override
  String get settings_kritaBridgeStarting => 'Starting';

  @override
  String get settings_kritaBridgeListening => 'Listening';

  @override
  String get settings_kritaBridgeConnected => 'Connected';

  @override
  String get settings_kritaBridgeError => 'Error';

  @override
  String get settings_kritaBridgeRegenerateSession => 'Regenerate Session';

  @override
  String get settings_kritaBridgeDiscoveryFile => 'Discovery File';

  @override
  String get settings_kritaBridgeWaitingEndpoint =>
      'Waiting for local WebSocket listener';

  @override
  String settings_kritaBridgeClient(Object client) {
    return 'Client: $client';
  }

  @override
  String get settings_mcpServerPermissionSection => 'Permissions';

  @override
  String get settings_mcpServerClientsSection => 'Clients';

  @override
  String get settings_mcpServerEnable => 'Enable MCP server';

  @override
  String get settings_mcpServerDisabledText =>
      'Off by default; listens only on local 127.0.0.1 when enabled';

  @override
  String get settings_mcpServerStartingText =>
      'Starting the local MCP server...';

  @override
  String get settings_mcpServerListeningText =>
      'Waiting for MCP client connections';

  @override
  String get settings_mcpServerErrorText =>
      'Startup failed, check the error message';

  @override
  String get settings_mcpServerDisabled => 'Disabled';

  @override
  String get settings_mcpServerStarting => 'Starting';

  @override
  String get settings_mcpServerListening => 'Listening';

  @override
  String get settings_mcpServerError => 'Error';

  @override
  String get settings_mcpServerEndpoint => 'Endpoint';

  @override
  String get settings_mcpServerCopyEndpoint => 'Copy endpoint';

  @override
  String get settings_mcpServerPort => 'Port';

  @override
  String get settings_mcpServerPortHelper =>
      'Changing it disconnects connected clients';

  @override
  String settings_mcpServerPortInvalid(Object min, Object max) {
    return 'Enter a port between $min and $max';
  }

  @override
  String settings_mcpServerPortInUseHint(Object port) {
    return 'Port $port is already in use, pick another port below';
  }

  @override
  String get settings_mcpServerDiscoveryFile => 'Discovery file';

  @override
  String get settings_mcpServerToken => 'Access token';

  @override
  String get settings_mcpServerRevealToken => 'Show token';

  @override
  String get settings_mcpServerHideToken => 'Hide token';

  @override
  String get settings_mcpServerCopyToken => 'Copy token';

  @override
  String get settings_mcpServerRegenerateToken => 'Regenerate token';

  @override
  String get settings_mcpServerRegenerateTokenTitle =>
      'Regenerate access token';

  @override
  String get settings_mcpServerRegenerateTokenMessage =>
      'The current token stops working immediately and connected clients are disconnected. Update every client configuration with the new token.';

  @override
  String get settings_mcpServerAnlasNotice =>
      'Anything that may spend Anlas is confirmed separately inside the launcher. In Autopilot, only a single request reaching the Protection Mode high-cost threshold asks first.';

  @override
  String settings_mcpServerPendingApproval(Object client, Object tool) {
    return '$client is requesting $tool';
  }

  @override
  String get settings_mcpServerPendingApprovalHint =>
      'Respond in the approval banner at the top of the page';

  @override
  String get settings_mcpServerConnectedClients => 'Connected clients';

  @override
  String get settings_mcpServerSessionsEmpty => 'No clients connected yet';

  @override
  String settings_mcpServerSessionConnectedAt(Object time) {
    return 'Connected at $time';
  }

  @override
  String settings_mcpServerSessionLastActivity(Object time) {
    return 'Last activity $time';
  }

  @override
  String get settings_mcpServerClientConfigs => 'Client configuration';

  @override
  String get settings_mcpServerConfigUnavailable =>
      'Client configuration appears once the server is running';

  @override
  String get settings_mcpServerCopyConfig => 'Copy configuration';

  @override
  String get settings_mcpServerTokenMaskNotice =>
      'The token is masked in the preview; copying writes the real token.';

  @override
  String settings_mcpServerCliMissing(Object path) {
    return 'Bundled CLI not found (expected at $path), which is normal in development runs';
  }

  @override
  String get settings_mcpServerViewDocs => 'View documentation';

  @override
  String get settings_mcpServerAgentPromptTitle =>
      'Recommended: let the agent configure itself';

  @override
  String get settings_mcpServerAgentPromptHint =>
      'Send this prompt to the agent you want to connect; it reads the setup documentation and installs the configuration itself. The prompt carries no token — the bundled CLI reads it locally.';

  @override
  String get settings_mcpServerClaudeCodeHint =>
      'Run this command in a terminal to register the server.';

  @override
  String get settings_mcpServerCodexHint =>
      'Run the command to register the server, then set the token in the environment variable below.';

  @override
  String get settings_mcpServerCursorHint =>
      'Merge this into the Cursor mcp.json configuration file.';

  @override
  String get settings_mcpServerCherryStudioHint =>
      'Paste this into Cherry Studio\'s MCP server settings with “Import from JSON”; timeout is in seconds and already covers the in-app approval wait.';

  @override
  String get settings_mcpServerPiHint =>
      'Merge this into Pi\'s ~/.pi/agent/mcp.json; timeout is in seconds and already covers the in-app approval wait.';

  @override
  String get settings_mcpServerAntigravityHint =>
      'Merge this into Antigravity\'s global ~/.gemini/config/mcp_config.json; it connects over stdio through the bundled CLI (no token needed), and timeoutSeconds already covers the in-app approval wait.';

  @override
  String get settings_mcpServerClaudeDesktopHint =>
      'Merge this into the Claude Desktop configuration; it connects over stdio through the bundled CLI.';

  @override
  String get settings_fontScale => 'Font Size';

  @override
  String get settings_fontScale_description => 'Adjust global font scale';

  @override
  String get settings_fontScale_previewSmall =>
      'The setting sun and lone duck fly together';

  @override
  String get settings_fontScale_previewMedium =>
      'Autumn water merges with the endless sky';

  @override
  String get settings_fontScale_previewLarge => 'Font Size Preview';

  @override
  String get settings_fontScale_reset => 'Reset';

  @override
  String get settings_fontScale_done => 'Done';

  @override
  String get settings_generationLayout => 'Generation page layout';

  @override
  String get settings_generationLayout_classic => 'Classic';

  @override
  String get settings_generationLayout_classicDescription =>
      'Parameters on the left, prompt above the preview';

  @override
  String get settings_generationLayout_webStyle => 'Web style';

  @override
  String get settings_generationLayout_webStyleDescription =>
      'Prompt and settings docked on the far left, like the NovelAI website';

  @override
  String get settings_historyClickBehavior => 'History click behavior';

  @override
  String get settings_historyClickBehavior_classic => 'Classic';

  @override
  String get settings_historyClickBehavior_classicDescription =>
      'Click a history image to open its details';

  @override
  String get settings_historyClickBehavior_linked => 'Linked preview';

  @override
  String get settings_historyClickBehavior_linkedDescription =>
      'Click to switch the central preview, double-click or hold for details, and browse with Left/Right';

  @override
  String get image_viewDetail => 'View details';

  @override
  String get discordShare_action => 'Share to Discord';

  @override
  String get discordShare_title => 'Share to Discord';

  @override
  String get discordShare_subtitle =>
      'Post this image to an Aaalice community channel';

  @override
  String get discordShare_verifyTitle => 'Verify your Discord membership';

  @override
  String get discordShare_verifyDescription =>
      'Sign in to Discord in your browser before sharing. The app only receives your public identity and server membership status.';

  @override
  String get discordShare_verifyButton => 'Verify with Discord';

  @override
  String get discordShare_verifying => 'Waiting for Discord verification…';

  @override
  String get discordShare_verifyingHint =>
      'Complete authorization in your browser, then return to the app.';

  @override
  String get discordShare_joinRequired =>
      'Join the Aaalice Discord server first';

  @override
  String get discordShare_joinDescription =>
      'Only server members can share to community channels. Join, then return here and verify again.';

  @override
  String get discordShare_joinServer => 'Join Discord server';

  @override
  String get discordShare_retryVerification => 'Verify again';

  @override
  String discordShare_account(Object name) {
    return 'Verified as $name';
  }

  @override
  String get discordShare_disconnect => 'Disconnect Discord';

  @override
  String get discordShare_channels => 'Channels';

  @override
  String get discordShare_selectChannel => 'Select at least one channel';

  @override
  String get discordShare_caption => 'Image caption';

  @override
  String get discordShare_captionHint =>
      'Add a short comment, like a post title (optional)';

  @override
  String get discordShare_promptCategories => 'Prompt categories';

  @override
  String get discordShare_promptEditHint =>
      'You can edit the final text before sending. Changing categories rebuilds it from image metadata.';

  @override
  String get discordShare_promptContent => 'Prompt to send';

  @override
  String get discordShare_noPromptMetadata =>
      'No readable prompt metadata was found. You can still share only the image and caption.';

  @override
  String get discordShare_categoryMain => 'Main';

  @override
  String get discordShare_categoryCharacters => 'Characters';

  @override
  String get discordShare_categoryQuality => 'Quality';

  @override
  String get discordShare_categoryFixed => 'Fixed';

  @override
  String get discordShare_keepMetadata => 'Keep image metadata';

  @override
  String get discordShare_keepMetadataHint =>
      'Off by default. When off, PNG text, EXIF, and NovelAI stealth metadata are removed before upload.';

  @override
  String get discordShare_privacyHint =>
      'This content will be uploaded to Discord. Check prompts and the caption for private information.';

  @override
  String get discordShare_send => 'Send to Discord';

  @override
  String get discordShare_sending => 'Sending…';

  @override
  String get discordShare_success => 'Shared to Discord';

  @override
  String get discordShare_partialSuccess =>
      'Some channels succeeded. Review failed channels and retry.';

  @override
  String discordShare_failed(Object error) {
    return 'Could not share to Discord: $error';
  }

  @override
  String get discordShare_errorNetwork =>
      'Could not reach the Discord share service. Check your connection and try again.';

  @override
  String get discordShare_errorBrowser =>
      'Could not open your browser. Check the system default browser setting.';

  @override
  String get discordShare_errorTimeout =>
      'Discord verification timed out. Please verify again.';

  @override
  String get discordShare_errorRateLimited =>
      'You are sharing too quickly. Please try again shortly.';

  @override
  String discordShare_errorRateLimitedRetry(int seconds) {
    return 'You are sharing too quickly. Try again in $seconds seconds.';
  }

  @override
  String get discordShare_errorNoChannels =>
      'No Discord share channels are currently available.';

  @override
  String get discordShare_errorSession =>
      'Your Discord verification expired. Please verify again.';

  @override
  String get discordShare_errorRelay =>
      'The Discord share service is temporarily unavailable. Please try again later.';

  @override
  String get discordShare_errorImageRejected =>
      'Discord rejected this image. Check its size or format.';

  @override
  String get discordShare_errorDelivery =>
      'The image could not be delivered to the Discord channel. Please retry.';

  @override
  String get settings_defaultImagesPath =>
      'Default (Documents/NAI_Launcher/images/)';

  @override
  String settings_defaultVibePath(Object path) {
    return '$path (Default)';
  }

  @override
  String get settings_defaultHivePath =>
      'Default (%APPDATA%/NAI_Launcher/hive/)';

  @override
  String get settings_protectionMode => 'Protection Mode';

  @override
  String get settings_protectionModeSubtitle =>
      'Protect local assets, shared copies, and high-cost generation operations through the options below. Turning this off keeps the option values but disables them.';

  @override
  String get settings_protectionFeatures => 'Protection Features';

  @override
  String get settings_copyDragWatermarkTitle =>
      'Add watermark when copying or dragging';

  @override
  String get settings_copyDragWatermarkSubtitle =>
      'Use the saved default watermark. Adding a watermark does not remove metadata. To remove it, enable \"Remove all metadata when copying or dragging\" above.';

  @override
  String get settings_stripMetadataTitle =>
      'Remove all metadata when copying or dragging';

  @override
  String get settings_stripMetadataSubtitle =>
      'Remove PNG text chunks, EXIF, and NAI steganographic watermark data when copying, dragging, or returning MCP images. Local originals stay unchanged; MCP keeps the original resolution, and the gallery original it reports as saved_path is not sanitized.';

  @override
  String get settings_confirmDangerousActionsTitle =>
      'Double-confirm dangerous asset actions';

  @override
  String get settings_confirmDangerousActionsSubtitle =>
      'Deleting, moving, or batch-moving local assets will show an additional protection confirmation.';

  @override
  String get settings_warnExternalImageSendTitle =>
      'Confirm before sending to external services';

  @override
  String get settings_warnExternalImageSendSubtitle =>
      'Confirm before local images cross the app boundary to LLMs, NovelAI, ComfyUI, or similar services.';

  @override
  String get settings_preventOverwriteTitle =>
      'Avoid overwriting existing files on export';

  @override
  String get settings_preventOverwriteSubtitle =>
      'Automatically number duplicate export or package paths to avoid replacing existing assets by mistake.';

  @override
  String get settings_warnHighAnlasCostTitle => 'High Anlas cost warning';

  @override
  String settings_warnHighAnlasCostSubtitle(Object threshold) {
    return 'Show a confirmation before generation when the estimated single request cost reaches $threshold Anlas.';
  }

  @override
  String get settings_highAnlasCostThresholdTitle => 'Anlas Warning Threshold';

  @override
  String get settings_setHighAnlasCostThresholdTitle =>
      'Set Anlas Warning Threshold';

  @override
  String get settings_threshold => 'Threshold';

  @override
  String get settings_highAnlasCostThresholdHelper =>
      'Show a confirmation when the estimated single generation cost reaches or exceeds this value.';

  @override
  String get settings_generationFrequencySection => 'Generation Frequency';

  @override
  String get settings_limitGenerationIntervalTitle =>
      'Limit generation frequency';

  @override
  String get settings_limitGenerationIntervalSubtitle =>
      'Keep at least the configured time between the end of one generation and the start of the next. Applies to manual clicks, batches, retries, the queue, agents, Krita, and NovelAI batch upscaling, whether or not protection mode is on. Single-image upscaling, director tools, and Vibe encoding are not limited.';

  @override
  String get settings_generationIntervalTitle => 'Generation interval';

  @override
  String settings_generationIntervalValue(Object min, Object max) {
    return 'Random $min–$max seconds';
  }

  @override
  String get settings_setGenerationIntervalTitle => 'Set Generation Interval';

  @override
  String get settings_generationIntervalHelper =>
      'Enter 1–3600 seconds, counted from the end of the previous generation. Each wait is randomly lengthened by up to 20%.';

  @override
  String get settings_selectLocalOnnxTaggerFolder =>
      'Select ONNX tagger model folder';

  @override
  String get settings_localOnnxTaggerFolderSaved =>
      'ONNX tagger model folder saved';

  @override
  String get settings_localOnnxTaggerFolder => 'Local ONNX tagger model';

  @override
  String get settings_notConfigured => 'Not configured';

  @override
  String get settings_confirmExternalSendTitle =>
      'Protection Mode: Confirm External Send';

  @override
  String settings_confirmExternalSendContent(Object count, Object target) {
    return 'About to send $count local image(s) to $target. The image data will leave the local app boundary. Confirm this is expected.';
  }

  @override
  String get settings_confirmExternalSend => 'Send';

  @override
  String get settings_highAnlasCostTitle => 'Protection Mode: High Anlas Cost';

  @override
  String settings_highAnlasCostContent(Object cost, Object threshold) {
    return 'This request is estimated to cost $cost Anlas, which reaches or exceeds your $threshold Anlas warning threshold. Continue generation?';
  }

  @override
  String settings_highAnlasCostUnverifiedContent(
    Object cost,
    Object threshold,
  ) {
    return 'Your subscription could not be verified yet. If the free Opus allowance has run out, this request costs up to $cost Anlas, which reaches or exceeds your $threshold Anlas warning threshold. Continue generation?';
  }

  @override
  String get settings_continueGeneration => 'Continue Generation';

  @override
  String get settings_comfyUiEnable => 'Enable ComfyUI Integration';

  @override
  String get settings_comfyUiDisabledSubtitle =>
      'When disabled, local upscale and other ComfyUI features are hidden';

  @override
  String get settings_comfyUiServerUrl => 'Server URL';

  @override
  String get settings_comfyUiConnectionSuccess => 'Connection successful';

  @override
  String get settings_comfyUiConnectionSuccessFull =>
      'ComfyUI connection successful';

  @override
  String settings_comfyUiConnectionFailed(Object error) {
    return 'Connection failed: $error';
  }

  @override
  String get settings_comfyUiConnected => 'Connected';

  @override
  String get settings_comfyUiDisconnect => 'Disconnect';

  @override
  String get settings_comfyUiWorkflowManagement => 'Workflow Management';

  @override
  String get settings_comfyUiBuiltinWorkflows => 'Built-in Workflows';

  @override
  String get settings_comfyUiCustomWorkflows => 'Custom Workflows';

  @override
  String get settings_comfyUiNoCustomWorkflows =>
      'No custom workflows yet. Click \"Import\" to add a ComfyUI workflow.';

  @override
  String settings_comfyUiSlotCount(Object count) {
    return '$count slots';
  }

  @override
  String get settings_comfyUiBuiltin => 'Built-in';

  @override
  String get settings_comfyUiDeleteWorkflowTitle => 'Delete Workflow';

  @override
  String settings_comfyUiDeleteWorkflowContent(Object name) {
    return 'Delete workflow \"$name\"? This cannot be undone.';
  }

  @override
  String settings_comfyUiDeleted(Object name) {
    return 'Deleted: $name';
  }

  @override
  String get settings_comfyUiNoResponse => 'Server did not respond';

  @override
  String get settings_comfyUiStatusDisconnected => 'Disconnected';

  @override
  String get settings_comfyUiStatusConnecting => 'Connecting...';

  @override
  String get settings_comfyUiStatusConnected => 'Connected';

  @override
  String get settings_comfyUiStatusError => 'Connection error';

  @override
  String get settings_comfyUiCategoryEnhance => 'Enhance/Upscale';

  @override
  String get settings_comfyUiCategoryImg2Img => 'Image2Image';

  @override
  String get settings_comfyUiCategoryInpaint => 'Inpaint';

  @override
  String get settings_comfyUiCategoryTxt2Img => 'Text-to-Image';

  @override
  String get settings_comfyUiCategoryCustom => 'Custom';

  @override
  String get comfyWorkflow_seedvr2UpscaleName => 'SeedVR2 Upscale';

  @override
  String get comfyWorkflow_seedvr2UpscaleDescription =>
      'Upscale with the SeedVR2 AI model. Produces high-quality results.';

  @override
  String get comfyWorkflow_seedvr2LegacyUpscaleName =>
      'SeedVR2 Compatibility Upscale';

  @override
  String get comfyWorkflow_seedvr2LegacyUpscaleDescription =>
      'Upscale with the installed SeedVR2VideoUpscaler custom nodes.';

  @override
  String get comfyWorkflow_seedvr2TiledUpscaleName => 'SeedVR2 Tiled Upscale';

  @override
  String get comfyWorkflow_seedvr2TiledUpscaleDescription =>
      'Use SeedVR2TilingUpscaler for tiled upscale to reduce VRAM pressure on large images.';

  @override
  String get comfyWorkflow_modelUpscaleName => 'ComfyUI Standard Upscale Model';

  @override
  String get comfyWorkflow_modelUpscaleDescription =>
      'Load a standard upscale model with ComfyUI UpscaleModelLoader, then correct the final scale with Lanczos.';

  @override
  String get comfyWorkflow_rtxUpscaleName => 'RTX Upscale';

  @override
  String get comfyWorkflow_rtxUpscaleDescription =>
      'Use the Nvidia RTX Video Super Resolution node for local upscaling.';

  @override
  String get comfyWorkflowSlot_inputImage => 'Input Image';

  @override
  String get comfyWorkflowSlot_targetShortSide => 'Target Short Side';

  @override
  String get comfyWorkflowSlot_targetLongSide => 'Target Long Side';

  @override
  String get comfyWorkflowSlot_upscaleModel => 'Upscale Model';

  @override
  String get comfyWorkflowSlot_randomSeed => 'Random Seed';

  @override
  String get comfyWorkflowSlot_outputImage => 'Output Image';

  @override
  String get comfyWorkflowSlot_tileWidth => 'Tile Width';

  @override
  String get comfyWorkflowSlot_tileHeight => 'Tile Height';

  @override
  String get comfyWorkflowSlot_tileUpscaleResolution =>
      'Tile Upscale Resolution';

  @override
  String get comfyWorkflowSlot_targetWidth => 'Target Width';

  @override
  String get comfyWorkflowSlot_targetHeight => 'Target Height';

  @override
  String get comfyWorkflowSlot_scale => 'Scale';

  @override
  String get comfyWorkflow_parameters => 'Parameters';

  @override
  String get comfyWorkflow_selectImage => 'Click to select image';

  @override
  String comfyWorkflow_pickImageFailed(Object error) {
    return 'Failed to select image: $error';
  }

  @override
  String get comfyWorkflow_useResult => 'Use Result';

  @override
  String get comfyWorkflow_execute => 'Run';

  @override
  String get comfyWorkflow_uploadingImage => 'Uploading image...';

  @override
  String get comfyWorkflow_queued => 'Queued...';

  @override
  String comfyWorkflow_runningSteps(Object current, Object total) {
    return 'Processing $current/$total';
  }

  @override
  String get comfyWorkflow_processing => 'Processing...';

  @override
  String get comfyWorkflow_complete => 'Complete';

  @override
  String comfyWorkflow_imageCount(Object count) {
    return '$count images';
  }

  @override
  String get promptAssistant_defaultOptimizeRuleName => 'Default Optimize Rule';

  @override
  String get promptAssistant_defaultOptimizeRuleContent =>
      'You are a prompt optimization assistant. Preserve the user intent, add actionable visual details, and output a single comma-separated prompt line.';

  @override
  String get promptAssistant_defaultTranslateRuleName =>
      'Default Translate Rule';

  @override
  String get promptAssistant_defaultTranslateRuleContent =>
      'You are a translation assistant. Detect the source language, translate between Chinese and English automatically, and return only the translation without explanation.';

  @override
  String get promptAssistant_defaultReverseRuleName =>
      'Default Reverse Prompt Rule';

  @override
  String get promptAssistant_defaultReverseRuleContent =>
      'You are an image reverse-prompt assistant. Based on the image and optional tagger results, output English comma-separated prompts suitable for NovelAI. Preserve subject, character, style, clothing, action, composition, lighting, and background. Do not explain.';

  @override
  String get promptAssistant_defaultCharacterReplaceRuleName =>
      'Default Character Replace Rule';

  @override
  String get promptAssistant_defaultCharacterReplaceRuleContent =>
      'You are a character replacement assistant. Replace the original character identity, hairstyle, outfit, and appearance in the input prompt with the target character while preserving action, composition, background, style, camera, and quality tags. Output only the replaced single-line prompt.';

  @override
  String get promptAssistant_defaultCustomRuleName => 'Default Custom Rule';

  @override
  String get promptAssistant_defaultCustomRuleContent =>
      'You are a prompt rewriting assistant. Modify the prompt according to the current prompt, the user request, and optional reference images. Output only the final single-line prompt that can be used directly, without explanation.';

  @override
  String get localGallery_dateFilterButton => 'Date Filter';

  @override
  String get cacheStats_title => 'Cache Statistics';

  @override
  String cacheStats_autoRefreshUpdated(Object time) {
    return 'Auto refresh · Last updated: $time';
  }

  @override
  String cacheStats_secondsAgo(Object seconds) {
    return '$seconds seconds ago';
  }

  @override
  String get cacheStats_refreshNow => 'Refresh now';

  @override
  String get cacheStats_refreshed => 'Refreshed';

  @override
  String get cacheStats_resetStats => 'Reset statistics';

  @override
  String get cacheStats_statsReset => 'Statistics reset';

  @override
  String get cacheStats_l1Memory => 'L1 Memory Cache';

  @override
  String get cacheStats_l2Hive => 'L2 Hive Cache';

  @override
  String get cacheStats_l3Sqlite => 'L3 SQLite Database';

  @override
  String cacheStats_recordCount(Object count) {
    return '$count records';
  }

  @override
  String cacheStats_databaseValue(Object imageCount, Object metadataCount) {
    return '$imageCount images · $metadataCount metadata rows';
  }

  @override
  String get galleryCache_rescanTitle => 'Rescan Gallery';

  @override
  String get galleryCache_rescanContent =>
      'This will:\n\n1. Check data consistency and mark missing files\n2. Scan new and changed files\n3. Retry metadata extraction that failed before, including failed records\n\nThis will not clear existing data or delete image files.';

  @override
  String get galleryCache_startScan => 'Start Scan';

  @override
  String get galleryCache_scanAlreadyRunning =>
      'A scan task is already running. Please wait for it to finish.';

  @override
  String get galleryCache_preparing => 'Preparing...';

  @override
  String get galleryCache_noGalleryFolder => 'Gallery folder is not set';

  @override
  String get galleryCache_galleryFolderMissing =>
      'Gallery folder does not exist';

  @override
  String galleryCache_scanningPhase(Object processed, Object total) {
    return 'Scanning $processed/$total...';
  }

  @override
  String get galleryCache_scanComplete => 'Scan complete';

  @override
  String galleryCache_scanFailed(Object error) {
    return 'Scan failed: $error';
  }

  @override
  String get galleryCache_rescan => 'Rescan';

  @override
  String get galleryCache_rescanSubtitle =>
      'Check data consistency, find missing files, and extract metadata';

  @override
  String get galleryCache_scanning => 'Scanning...';

  @override
  String get galleryCache_scanAction => 'Scan';

  @override
  String get workflowImport_title => 'Import ComfyUI Workflow';

  @override
  String workflowImport_step(Object current, Object title) {
    return 'Step $current/4: $title';
  }

  @override
  String get workflowImport_stepFile => 'Select Workflow File';

  @override
  String get workflowImport_stepInfo => 'Workflow Info';

  @override
  String get workflowImport_stepSlots => 'Confirm Slot Config';

  @override
  String get workflowImport_stepDone => 'Complete Import';

  @override
  String get workflowImport_previous => 'Previous';

  @override
  String get workflowImport_next => 'Next';

  @override
  String get workflowImport_finish => 'Finish Import';

  @override
  String get workflowImport_defaultName => 'Custom Workflow';

  @override
  String get workflowImport_fileInstructions =>
      'Select a workflow_api.json file exported from ComfyUI.\n\nIn ComfyUI, open the menu and choose Export (API format) to get this file.';

  @override
  String workflowImport_nodeCount(Object count) {
    return '$count nodes';
  }

  @override
  String get workflowImport_reselect => 'Click to choose another file';

  @override
  String get workflowImport_selectWorkflowApi =>
      'Click to select workflow_api.json';

  @override
  String get workflowImport_invalidTopLevel =>
      'Invalid file format: top level should be a JSON object';

  @override
  String get workflowImport_noComfyNodes =>
      'No ComfyUI nodes detected. Make sure this is an API-format export.';

  @override
  String workflowImport_readFailed(Object error) {
    return 'Failed to read file: $error';
  }

  @override
  String get workflowImport_analysisResult => 'Automatic Analysis Result';

  @override
  String get workflowImport_inputImageNodes => 'Input image nodes';

  @override
  String get workflowImport_adjustableParams => 'Adjustable parameters';

  @override
  String get workflowImport_outputNodes => 'Output nodes';

  @override
  String get workflowImport_totalNodes => 'Total nodes';

  @override
  String workflowImport_countUnit(Object count) {
    return '$count';
  }

  @override
  String get workflowImport_workflowName => 'Workflow Name *';

  @override
  String get workflowImport_description => 'Description';

  @override
  String get workflowImport_category => 'Category';

  @override
  String get workflowImport_slotsHint =>
      'Select the slots to expose in the UI. Input and output slots should usually stay enabled; parameters that users do not need to adjust can be disabled.';

  @override
  String get workflowImport_inputSection => 'Input';

  @override
  String get workflowImport_outputSection => 'Output';

  @override
  String get workflowImport_parameterSection => 'Parameters';

  @override
  String get workflowImport_noSlotsWarning =>
      'No usable slots were detected. This workflow may not integrate correctly.\nMake sure the workflow includes LoadImage and SaveImage/SaveImageWebsocket nodes.';

  @override
  String workflowImport_nodeRef(Object node) {
    return 'Node $node';
  }

  @override
  String get workflowImport_confirmTitle => 'About to import this workflow';

  @override
  String get workflowImport_name => 'Name';

  @override
  String get workflowImport_inputSlots => 'Input Slots';

  @override
  String get workflowImport_parameterSlots => 'Parameter Slots';

  @override
  String get workflowImport_outputSlots => 'Output Slots';

  @override
  String get workflowImport_afterImportHint =>
      'After import, it can be used from the ComfyUI workflow list on the generation screen.';

  @override
  String workflowImport_success(Object name) {
    return 'Workflow \"$name\" imported';
  }

  @override
  String get shortcut_settings_help => 'View shortcut help';

  @override
  String get shortcut_settings_show_in_menus => 'Show in menus';

  @override
  String shortcut_settings_defaultShortcut(Object shortcut) {
    return 'Default: $shortcut';
  }

  @override
  String get shortcut_settings_unassigned => 'Not set';

  @override
  String get shortcut_settings_no_matches => 'No matching shortcuts found';

  @override
  String get shortcut_settings_reset_all_title => 'Reset All Shortcuts';

  @override
  String get shortcut_settings_reset_all_confirm =>
      'Reset all shortcuts to their default settings? This cannot be undone.';

  @override
  String get shortcut_settings_reset_to_default => 'Reset to default';

  @override
  String get toast_previewUpdated => 'Preview image updated';

  @override
  String toast_styleReferenceLimit(Object max) {
    return 'Style References reached the limit ($max images)';
  }

  @override
  String get toast_noValidPromptFound => 'No valid prompt found';

  @override
  String toast_addedToQueue(Object prompt) {
    return 'Added to queue: $prompt';
  }

  @override
  String get toast_noValidMaskIgnored =>
      'No valid mask detected; save result was ignored.';

  @override
  String get toast_kritaBusy =>
      'Krita Bridge is generating. Wait for the current task to finish.';

  @override
  String get toast_kritaNotConnected =>
      'Krita is not connected. Enable the bridge in Settings and connect the plugin first.';

  @override
  String get toast_sentToKrita => 'Image sent to Krita';

  @override
  String get toast_kritaUnsupportedImageFormat =>
      'This image format cannot be sent to Krita. Use a common image format.';

  @override
  String toast_deletedNamed(Object name) {
    return 'Deleted: $name';
  }

  @override
  String get toast_vibeParamSaveReencodeFailed =>
      'Failed to save parameters because Vibe re-encoding failed';

  @override
  String get toast_exportSuccess => 'Export successful';

  @override
  String toast_exportFailed(Object error) {
    return 'Export failed: $error';
  }

  @override
  String get toast_selectVibeToExport => 'Select a Vibe to export first';

  @override
  String get toast_embedPngSingleVibeOnly =>
      'Embedding into PNG only supports exporting one Vibe';

  @override
  String get toast_selectPngCarrier => 'Select a PNG carrier image for export';

  @override
  String get toast_renameSuccess => 'Renamed successfully';

  @override
  String get toast_paramsSaved => 'Parameters saved';

  @override
  String get toast_paramsSaveFailed => 'Failed to save parameters';

  @override
  String get toast_contentCannotBeEmpty => 'Content cannot be empty';

  @override
  String get toast_addedToLibrary => 'Added to library';

  @override
  String toast_addFailed(Object error) {
    return 'Add failed: $error';
  }

  @override
  String get toast_libraryNotLoaded => 'Library is not loaded';

  @override
  String get toast_noValidTagContent => 'No valid tag content';

  @override
  String get toast_allTagsAlreadyExist =>
      'All tags already exist in the library';

  @override
  String get toast_noAddableTags => 'No tags can be added';

  @override
  String toast_addedTagsSkippedDuplicates(Object added, Object skipped) {
    return 'Added $added tags, skipped $skipped duplicate tags';
  }

  @override
  String get toast_favorited => 'Favorited';

  @override
  String get toast_unfavorited => 'Unfavorited';

  @override
  String toast_favoriteUpdateFailed(Object error) {
    return 'Failed to update favorite state: $error';
  }

  @override
  String toast_packFailedWithError(Object error) {
    return 'Pack failed: $error';
  }

  @override
  String get toast_saveDirNotSet => 'Save directory is not set';

  @override
  String toast_savedTo(Object path) {
    return 'Saved to $path';
  }

  @override
  String get toast_tagAlreadyExists => 'Tag already exists';

  @override
  String get toast_nameRequired => 'Enter a name';

  @override
  String get toast_savedToVibeLibrary => 'Saved to Vibe Library';

  @override
  String get toast_saveBundleFailed => 'Failed to save bundle';

  @override
  String get toast_saveEntryFailed => 'Failed to save entry';

  @override
  String get toast_presetNameRequired => 'Enter a preset name';

  @override
  String get toast_selectPresetContent => 'Select at least one item to save';

  @override
  String get toast_presetSaved => 'Preset saved successfully';

  @override
  String get toast_imagePromptCopied => 'Prompt copied';

  @override
  String get toast_imageHasNoPrompt => 'This image has no Prompt';

  @override
  String get toast_imageHasNoMetadata => 'This image has no metadata';

  @override
  String get toast_imageDataUnavailable =>
      'Image data is unavailable and cannot be copied';

  @override
  String get toast_vibeDataCopied => 'Vibe data copied';

  @override
  String get toast_tagCopied => 'Tags copied';

  @override
  String get toast_characterPromptCopied => 'Character prompt copied';

  @override
  String toast_copiedTitle(Object title) {
    return '$title copied';
  }

  @override
  String toast_replacedVibesCount(Object count, Object name) {
    return 'Replaced with $count Vibes: $name';
  }

  @override
  String toast_sentVibesCount(Object count, Object name) {
    return 'Sent $count Vibes to generation: $name';
  }

  @override
  String toast_replacedVibe(Object name) {
    return 'Replaced with: $name';
  }

  @override
  String toast_sentVibeToGeneration(Object name) {
    return 'Sent to generation: $name';
  }

  @override
  String get toast_unreadableDroppedImageSource =>
      'The drop source did not provide a readable image file or image URL';

  @override
  String toast_appendedStyleReferences(Object count) {
    return 'Appended $count Style References';
  }

  @override
  String get toast_appendedPreencodedVibe =>
      'Appended 1 Style Reference (reused pre-encoded Vibe)';

  @override
  String get toast_addedPreencodedVibe =>
      'Added Style Reference (reused pre-encoded Vibe, saved 2 Anlas)';

  @override
  String toast_vibesMissingEncoding(Object count) {
    return '$count Vibes are missing encoded data and cannot be saved';
  }

  @override
  String toast_savedBundle(Object count) {
    return 'Saved Bundle ($count Vibes)';
  }

  @override
  String toast_extractMetadataFailed(Object error) {
    return 'Failed to extract metadata: $error';
  }

  @override
  String toast_extractPromptFailed(Object error) {
    return 'Failed to extract prompt: $error';
  }

  @override
  String get toast_smartDecomposeSent => 'Smart decomposed and sent';

  @override
  String get toast_addedToFixedTags => 'Added to fixed tags';

  @override
  String get toast_renameNameRequired => 'Name is required';

  @override
  String get toast_renameNameConflict =>
      'Name already exists. Use another name.';

  @override
  String get toast_renameEntryNotFound =>
      'The entry no longer exists and may have been deleted';

  @override
  String get toast_renameFilePathMissing =>
      'This entry has no file path and cannot be renamed';

  @override
  String get toast_renameFileFailed =>
      'Failed to rename file. Try again later.';

  @override
  String get toast_renameFailed => 'Rename failed. Try again later.';

  @override
  String toast_processImageFailed(Object error) {
    return 'Failed to process image: $error';
  }

  @override
  String get toast_savePreviewFailed => 'Failed to save preview image';

  @override
  String get common_justNow => 'Just now';

  @override
  String common_minutesAgo(Object minutes) {
    return '$minutes minutes ago';
  }

  @override
  String common_hoursAgo(Object hours) {
    return '$hours hours ago';
  }

  @override
  String get common_saving => 'Saving...';

  @override
  String get common_pleaseWait => 'Please wait';

  @override
  String get common_change => 'Change';

  @override
  String get common_expand => 'Expand';

  @override
  String get common_collapse => 'Collapse';

  @override
  String get vibeLibrary_emptySearchTitle => 'No matching Vibes';

  @override
  String get vibeLibrary_emptySearchSubtitle => 'Try a different keyword';

  @override
  String get vibeLibrary_emptyFavoritesTitle => 'No favorite Vibes yet';

  @override
  String get vibeLibrary_emptyFavoritesSubtitle =>
      'Click the heart icon to favorite a Vibe';

  @override
  String get vibeLibrary_emptyCategoryTitle => 'No Vibes in this category';

  @override
  String get vibeLibrary_emptyCategorySubtitle =>
      'Switch to \"All Vibes\" to see all entries';

  @override
  String get vibeLibrary_emptyNoMatchesTitle => 'No matching results';

  @override
  String get vibeLibrary_emptySaveFromGenerationHint =>
      'Import a file, or save a Vibe from the generation page';

  @override
  String get vibe_nameRequired => 'Name is required';

  @override
  String get vibe_import_namingTitle => 'Name Vibe';

  @override
  String get vibe_import_nameConflictOverwrite =>
      'This name already exists and will be overwritten';

  @override
  String get vibe_previewLoadFailed => 'Failed to load preview';

  @override
  String get vibe_import_applyToRemainingFiles =>
      'Apply to all remaining files';

  @override
  String get vibe_import_applyNamingToRemainingFiles =>
      'Use this naming rule for the remaining files';

  @override
  String get vibe_encodeImageTitle => 'Encode Image as Vibe';

  @override
  String get vibe_imagePreview => 'Image preview';

  @override
  String get vibe_encodeStartButton => 'Start Encoding';

  @override
  String get vibe_encodeImageInProgress => 'Encoding image...';

  @override
  String vibe_encodeErrorImage(Object fileName) {
    return 'Image: $fileName';
  }

  @override
  String vibe_encodeErrorMessage(Object error) {
    return 'Error: $error';
  }

  @override
  String get vibe_encodeSkipImage => 'Skip this image';

  @override
  String get detail_sendToImg2Img => 'Send to Image2Image';

  @override
  String get detail_sendToReversePrompt => 'Send to Reverse Prompt';

  @override
  String get detail_loadingImage => 'Loading image...';

  @override
  String get detail_imageLoadFailed => 'Failed to load image';

  @override
  String get detail_lockZoom => 'Lock zoom';

  @override
  String get detail_unlockZoom => 'Unlock zoom';

  @override
  String get detail_noImage => 'No image';

  @override
  String get detail_parsingMetadata => 'Parsing metadata...';

  @override
  String get detail_noMetadata => 'This image has no metadata';

  @override
  String get detail_metadata => 'Metadata';

  @override
  String get detail_imageDetails => 'Image Details';

  @override
  String get detail_basicInfo => 'Basic Info';

  @override
  String get detail_fileName => 'File Name';

  @override
  String get detail_modifiedTime => 'Modified';

  @override
  String get detail_fileSize => 'File Size';

  @override
  String get detail_noContent => '(No content)';

  @override
  String get detail_savePreset => 'Save Preset';

  @override
  String detail_copyLabel(Object label) {
    return 'Copy $label';
  }

  @override
  String get detail_copyPromptTitle => 'Copy Positive Prompt';

  @override
  String get detail_copyPromptDescription =>
      'Select the prompt categories to copy. Fixed tags may contain private strings or personal markers, so review them before sharing.';

  @override
  String get detail_promptCategoryMain => 'Subject prompt';

  @override
  String get detail_promptCategoryMainHint =>
      'Subject, scene, and general descriptions';

  @override
  String get detail_promptCategoryCharacters => 'Character prompts';

  @override
  String get detail_promptCategoryCharactersHint =>
      'Prompts assigned to individual characters';

  @override
  String get detail_promptCategoryQuality => 'Quality tags';

  @override
  String get detail_promptCategoryQualityHint =>
      'Official quality preset and automatic transparent-background tag';

  @override
  String get detail_promptCategoryFixed => 'Fixed tags';

  @override
  String get detail_promptCategoryFixedHint =>
      'Fixed prefixes and suffixes that may contain private content';

  @override
  String get detail_promptCategoryUnavailable =>
      'This category is not stored in the image';

  @override
  String get detail_copyPromptDefaultHint =>
      'Subject and character prompts are selected by default; quality and fixed tags are excluded.';

  @override
  String get detail_copyCharacterPrompt => 'Copy Character Prompt';

  @override
  String get detail_copyAllVibeData => 'Copy all Vibe data';

  @override
  String get detail_saveToVibeLibrary => 'Save to Vibe Library';

  @override
  String get detail_collapseThumbnails => 'Collapse thumbnails';

  @override
  String get detail_expandThumbnails => 'Expand thumbnails';

  @override
  String get pagination_firstPage => 'First page';

  @override
  String get pagination_previousPage => 'Previous page';

  @override
  String get pagination_nextPage => 'Next page';

  @override
  String get pagination_lastPage => 'Last page';

  @override
  String get pagination_jumpToPage => 'Jump to page';

  @override
  String get pagination_jump => 'Jump';

  @override
  String get pagination_itemsPerPage => 'Per page';

  @override
  String get pagination_itemUnit => 'items';

  @override
  String get comfyImport_detectedTitle =>
      'Detected ComfyUI multi-character prompt';

  @override
  String comfyImport_characterList(Object count) {
    return 'Character List ($count)';
  }

  @override
  String get comfyImport_usePositionInfo => 'Use position information';

  @override
  String get comfyImport_usePositionInfoSubtitle =>
      'Map ComfyUI regions to NAI character positions';

  @override
  String comfyImport_convertCharacters(Object count) {
    return 'Convert $count characters';
  }

  @override
  String get comfyImport_syntaxCouple => 'COUPLE syntax';

  @override
  String get comfyImport_syntaxAndMask => 'AND+MASK syntax';

  @override
  String get comfyImport_syntaxPipe => 'Pipe format';

  @override
  String get comfyImport_syntaxUnknown => 'Unknown syntax';

  @override
  String get comfyImport_globalPrompt => 'Global Prompt';

  @override
  String get danbooruPreview_noTagData => 'No tag data';

  @override
  String get danbooruPreview_noPoolData => 'No Pool data';

  @override
  String danbooruPreview_postCount(Object count) {
    return '$count posts';
  }

  @override
  String get checkForUpdate => 'Check for Updates';

  @override
  String get neverChecked => 'Never checked';

  @override
  String lastCheckedAt(Object time) {
    return 'Last checked: $time';
  }

  @override
  String get includePrereleaseUpdates => 'Include Prerelease Versions';

  @override
  String get includePrereleaseUpdatesDescription =>
      'Include beta/alpha versions when checking for updates';

  @override
  String get updateAvailable => 'Update Available';

  @override
  String get updateChecking => 'Checking for updates...';

  @override
  String get updateDownloading => 'Downloading update...';

  @override
  String get updateInstalling => 'Starting installer...';

  @override
  String get updateUpToDate => 'Already up to date';

  @override
  String get updateError => 'Failed to check for updates';

  @override
  String get updateErrorNetwork =>
      'Unable to reach the update server. Check your network or proxy settings and try again.';

  @override
  String get updateErrorServerBusy =>
      'The update server is busy. Please try again later.';

  @override
  String get updateErrorReleaseNotReady =>
      'The latest release files are not ready yet. Please try again later.';

  @override
  String get updateErrorServiceUnavailable =>
      'The update server is temporarily unavailable. Please try again later.';

  @override
  String get updateErrorInvalidMetadata =>
      'Update information could not be verified. Try again later or download from the Release page.';

  @override
  String get updateErrorUnknown =>
      'Unable to check for updates right now. Please try again later.';

  @override
  String get updateInstallErrorPackageNotFound =>
      'No update package that can be installed automatically was found. Please download it manually from the Release page.';

  @override
  String get updateInstallErrorIncompleteMetadata =>
      'The update package is missing verification information and cannot be installed safely. Please download it manually from the Release page.';

  @override
  String get updateInstallErrorDiskFull =>
      'Not enough disk space to save the update package. Free up some space and try again.';

  @override
  String get updateInstallErrorFileSystem =>
      'Failed to write the update package. Check your disk and try again.';

  @override
  String get updateInstallErrorVerificationFailed =>
      'The update package failed verification. Please download it again.';

  @override
  String get updateInstallErrorResumeRejected =>
      'The server rejected the request to resume the download. Please try again later.';

  @override
  String get updateInstallErrorEmptyResponse =>
      'The update server returned an empty response. Please try again later.';

  @override
  String get updateInstallErrorDownloadFailed =>
      'Failed to download the update package. Please try again later.';

  @override
  String get updateInstallErrorPackageMissing =>
      'The update package has been cleaned up. Please download it again.';

  @override
  String get updateInstallErrorPackageCorrupted =>
      'The update package is damaged. Please download it again.';

  @override
  String get updateInstallErrorInvalidAndroidPackage =>
      'The Android update package has an invalid format. Please download it manually from the Release page.';

  @override
  String get updateInstallErrorAndroidInstaller =>
      'Could not open Android\'s system installer. Please try again.';

  @override
  String get updateInstallErrorUpdaterLaunchFailed =>
      'Could not launch the updater. The current version is unchanged; try again or download the new version manually.';

  @override
  String get updateInstallErrorUpdaterNotStarted =>
      'The updater did not start. The current version is unchanged; please download the new version manually to update.';

  @override
  String get updateInstallErrorInstallFailed =>
      'The previous update was not installed. You can try again or download and install the new version manually.';

  @override
  String get updateInstallErrorInterrupted =>
      'The previous update did not finish installing. You can try again or download and install the new version manually.';

  @override
  String get updateInstallErrorUnknown =>
      'The update could not be completed. Please try again later.';

  @override
  String updateInstallLogPath(Object path) {
    return 'Log: $path';
  }

  @override
  String get currentVersion => 'Current Version';

  @override
  String get latestVersion => 'Latest Version';

  @override
  String get releaseNotes => 'Release Notes';

  @override
  String get viewReleasePage => 'View Release';

  @override
  String get updatePortableManualHint =>
      'This build cannot update in-app. Please download the new version from the Release page.';

  @override
  String updateDownloadingProgress(Object percent) {
    return 'Downloading update package: $percent%';
  }

  @override
  String updateDownloadSizeSpeed(Object received, Object total, Object speed) {
    return '$received / $total · $speed';
  }

  @override
  String get updateDownloaded => 'Update Package Ready';

  @override
  String updateDownloadedHint(Object version) {
    return 'v$version has been downloaded and verified. Installing will close the app and restart it automatically.';
  }

  @override
  String get updateInstallAndRestart => 'Install and Restart';

  @override
  String get updateInstallNow => 'Install Now';

  @override
  String get updateInstallLater => 'Install Later';

  @override
  String get updateDownload => 'Download Update';

  @override
  String get updateDownloadCancelled =>
      'Download cancelled; you can resume later';

  @override
  String get updateDownloadFailed => 'Failed to download the update';

  @override
  String get updateInstallFailed => 'Failed to install the update';

  @override
  String get updateInstallingHint =>
      'The installer has started. The app will close and finish updating automatically.';

  @override
  String get updateInstallConfirmationTitle => 'Install the update now?';

  @override
  String get updateInstallConfirmationBody =>
      'The app will shut down safely, install the update, and restart automatically. Active generation and download tasks will stop, so save anything important first.';

  @override
  String get updateActiveTasksWarning =>
      'Queue tasks are still active. Installing will stop the current task.';

  @override
  String get remindMeLater => 'Remind Me in 4 Hours';

  @override
  String get skipThisVersion => 'Skip This Version';

  @override
  String updateNoticeAvailable(Object version) {
    return 'Version v$version is available';
  }

  @override
  String get updateNoticeAvailableSubtitle =>
      'Download, verify, and safely install the update in the app';

  @override
  String get updateNoticeManualSubtitle =>
      'This platform must be updated manually from the Release page';

  @override
  String updateNoticeReady(Object version) {
    return 'Version v$version is ready';
  }

  @override
  String get updateNoticeReadySubtitle =>
      'The package is verified and ready to install';

  @override
  String get updateNoticeFailed => 'The previous update did not finish';

  @override
  String get updateViewDetails => 'View Update';

  @override
  String updateSettingsAvailable(Object version) {
    return 'v$version is available; select to view details';
  }

  @override
  String updateSettingsReady(Object version) {
    return 'v$version is downloaded; select to install';
  }

  @override
  String get goToDownload => 'Go to Download';

  @override
  String get versionSkipped => 'Version skipped';

  @override
  String get cannotOpenUrl => 'Cannot open link';

  @override
  String get model3d_editorTitle => '3D Model Layer';

  @override
  String get model3d_addMannequin => 'Add Built-in Mannequin';

  @override
  String get model3d_importModel => 'Import Model (.glb/.gltf)';

  @override
  String get model3d_emptyHint =>
      'Scene is empty. Add a mannequin or import a model.';

  @override
  String get model3d_apply => 'Apply to Layer';

  @override
  String get model3d_modeTransform => 'Transform';

  @override
  String get model3d_modePose => 'Pose';

  @override
  String get model3d_gizmoTranslate => 'Move';

  @override
  String get model3d_gizmoRotate => 'Rotate';

  @override
  String get model3d_gizmoScale => 'Scale';

  @override
  String get model3d_undo => 'Undo';

  @override
  String get model3d_resetPose => 'Reset Pose';

  @override
  String get model3d_replaceConfirm =>
      'Replace the current model? Unapplied pose will be lost.';

  @override
  String get model3d_discardConfirm => 'Discard unapplied changes?';

  @override
  String get model3d_missingModel =>
      'Model file is missing. You can re-import it.';

  @override
  String get model3d_loadError => 'Failed to load model';

  @override
  String get model3d_light => 'Lighting';

  @override
  String get model3d_lightIntensity => 'Intensity';

  @override
  String get model3d_lightAzimuth => 'Azimuth';

  @override
  String get model3d_lightElevation => 'Elevation';

  @override
  String get model3d_addLayerTooltip => 'Add 3D Model Layer';

  @override
  String get model3d_webview2Missing =>
      'The 3D editor requires the Microsoft Edge WebView2 Runtime. It ships with Windows 10/11; if missing, install the Evergreen runtime from Microsoft and retry.';

  @override
  String get nav_preciseRefLibrary => 'Precise Ref Library';

  @override
  String get preciseRefLib_title => 'Precise Reference Library';

  @override
  String get preciseRefLib_searchHint => 'Search references...';

  @override
  String get preciseRefLib_empty =>
      'Drop or paste images here to build your library';

  @override
  String get preciseRefLib_emptyHint =>
      'You can also right-click images in preview, history, or gallery to save them here';

  @override
  String get preciseRefLib_emptyTouch =>
      'Import images to build your reference library';

  @override
  String get preciseRefLib_emptyHintTouch =>
      'You can also save images from generation results, history, or the local gallery';

  @override
  String get preciseRefLib_import => 'Import Images';

  @override
  String get preciseRefLib_exportTitle => 'Export Precise Reference Package';

  @override
  String get preciseRefLib_exportSelectionHint =>
      'Choose the precise references to include. The selected items will be bundled into one .naipreciseref file.';

  @override
  String preciseRefLib_exportConfirm(int count) {
    return 'Export Selected ($count)';
  }

  @override
  String preciseRefLib_exportedCount(Object count) {
    return 'Exported $count precise references';
  }

  @override
  String preciseRefLib_exportFailed(Object error) {
    return 'Failed to export precise references: $error';
  }

  @override
  String preciseRefLib_openFolderFailed(Object error) {
    return 'Failed to open the precise reference folder: $error';
  }

  @override
  String get preciseRefLib_enterSelectionMode => 'Enter selection mode';

  @override
  String get preciseRefLib_changeType => 'Change type';

  @override
  String preciseRefLib_sentSelectedSummary(Object failed, Object success) {
    return 'Sent $success precise references; $failed failed';
  }

  @override
  String preciseRefLib_failedItems(Object items) {
    return 'Failed items: $items';
  }

  @override
  String preciseRefLib_confirmDeleteSelected(Object count) {
    return 'Delete the $count selected precise references? Their image files will also be removed.';
  }

  @override
  String preciseRefLib_deletedCount(Object count) {
    return 'Deleted $count precise references';
  }

  @override
  String preciseRefLib_entryCount(int count) {
    return '$count items';
  }

  @override
  String get preciseRefLib_sendToPreciseRef => 'Send to Precise Reference';

  @override
  String get preciseRefLib_sendToImg2Img => 'Send to Image to Image';

  @override
  String get preciseRefLib_editEntry => 'Edit Parameters';

  @override
  String get preciseRefLib_deleteEntry => 'Delete';

  @override
  String get preciseRefLib_confirmDeleteTitle => 'Delete Entry';

  @override
  String preciseRefLib_confirmDelete(String name) {
    return 'Delete \"$name\"? The image file will also be removed.';
  }

  @override
  String preciseRefLib_saved(String name) {
    return 'Saved \"$name\" to Precise Ref Library';
  }

  @override
  String get preciseRefLib_savedHint =>
      'You can edit parameters in the library';

  @override
  String preciseRefLib_sent(String name) {
    return 'Sent \"$name\" to Precise Reference';
  }

  @override
  String preciseRefLib_sentToImg2Img(String name) {
    return 'Sent \"$name\" to Image to Image';
  }

  @override
  String get preciseRefLib_imageMissing => 'Image file is missing';

  @override
  String get preciseRefLib_invalidImage =>
      'The image format is unsupported or the file is corrupt';

  @override
  String get preciseRefLib_deleteFailed =>
      'Delete failed. The entry and original image were kept; try again later';

  @override
  String get preciseRefLib_sortBy => 'Sort by';

  @override
  String get preciseRefLib_sortCreatedAt => 'Created';

  @override
  String get preciseRefLib_sortLastUsed => 'Last used';

  @override
  String get preciseRefLib_sortUsedCount => 'Most used';

  @override
  String get preciseRefLib_sortName => 'Name';

  @override
  String preciseRefLib_importedCount(int count) {
    return 'Imported $count images';
  }

  @override
  String preciseRefLib_loadFailed(String error) {
    return 'Failed to load the Precise Reference Library: $error';
  }

  @override
  String preciseRefLib_importFailed(String error) {
    return 'Failed to save to the Precise Reference Library: $error';
  }

  @override
  String preciseRefLib_importFailedCount(int count) {
    return '$count images could not be imported into the Precise Reference Library';
  }

  @override
  String get preciseRefLib_fromLibrary => 'From Library';

  @override
  String get preciseRefLib_saveCurrentToLibrary => 'Save to Library';

  @override
  String preciseRefLib_saveCurrentCount(int count) {
    return 'Saved $count references to library';
  }

  @override
  String get preciseRefLib_selectorTitle => 'Select from Precise Ref Library';

  @override
  String preciseRefLib_selectorConfirm(int count) {
    return 'Add Selected ($count)';
  }

  @override
  String get preciseRefLib_nameLabel => 'Name';

  @override
  String get preciseRefLib_typeFilterAll => 'All';

  @override
  String get img2img_fromPreciseRefLibrary => 'From Precise Ref Library';

  @override
  String get localGallery_saveToPreciseRefLibrary =>
      'Save to Precise Ref Library';

  @override
  String get drop_saveToPreciseRefLibrary => 'Save to Precise Ref Library';

  @override
  String get common_enabled => 'Enabled';

  @override
  String get common_disabled => 'Disabled';

  @override
  String bulkAction_selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get comfyTask_errorConnectionFailed =>
      'Unable to connect to the ComfyUI server';

  @override
  String get comfyTask_errorConnectionUnavailable =>
      'The ComfyUI connection is unavailable';

  @override
  String get comfyTask_errorConnectionLost =>
      'The connection to ComfyUI was lost';

  @override
  String get comfyTask_errorExecutionFailedGeneric =>
      'ComfyUI execution failed';

  @override
  String comfyTask_errorExecutionFailed(String error) {
    return 'ComfyUI execution failed: $error';
  }

  @override
  String get comfyTask_errorTimeout =>
      'The ComfyUI task timed out after 10 minutes';

  @override
  String comfyTask_errorWorkflowNotFound(String workflowId) {
    return 'Workflow not found: $workflowId';
  }

  @override
  String get comfyWorkflowSlot_vaeEncodeTileSize => 'VAE encode tile size';

  @override
  String get comfyWorkflowSlot_vaeDecodeTileSize => 'VAE decode tile size';

  @override
  String get comfyWorkflowSlot_blocksToSwap => 'Blocks to swap';

  @override
  String get comfyWorkflowSlot_swapIoComponents => 'Swap I/O components';

  @override
  String localGallery_firstIndexHint(int count) {
    return 'Detected $count images. The initial index may take a few minutes; you can continue using the app.';
  }

  @override
  String get localGallery_errorPermissionDenied =>
      'Unable to access the image folder. Check the folder permissions.';

  @override
  String localGallery_errorScanFailed(String error) {
    return 'Failed to scan images: $error';
  }

  @override
  String localGallery_errorInitializationFailed(String error) {
    return 'Failed to initialize the gallery: $error';
  }

  @override
  String get localGallery_errorServiceInitializing =>
      'The gallery service is still initializing. Try again shortly.';

  @override
  String localGallery_errorDatabaseFailed(String error) {
    return 'Gallery database error: $error';
  }

  @override
  String localGallery_errorRefreshFailed(String error) {
    return 'Failed to refresh the gallery: $error';
  }

  @override
  String localGallery_errorFilterFailed(String error) {
    return 'Failed to apply gallery filters: $error';
  }

  @override
  String localGallery_errorFavoriteFailed(String error) {
    return 'Failed to update the favorite status: $error';
  }

  @override
  String localGallery_errorRebuildFailed(String error) {
    return 'Failed to rebuild the gallery index: $error';
  }

  @override
  String get diy_dependencySubtitle =>
      'Configure dependencies between tag selections';

  @override
  String get diy_dependencyType => 'Dependency Type';

  @override
  String get diy_sourceCategory => 'Source Category';

  @override
  String get diy_selectSourceCategory => 'Select a source category';

  @override
  String get diy_sourceCharacterCount => 'Character count';

  @override
  String diy_categoryUnavailable(String reference) {
    return 'Unavailable: $reference';
  }

  @override
  String get diy_mappingRules => 'Mapping Rules';

  @override
  String get diy_noMappingRules => 'No mapping rules';

  @override
  String get diy_deleteRule => 'Delete rule';

  @override
  String get diy_defaultValue => 'Default Value';

  @override
  String get diy_defaultValueHint => 'Used when no mapping rule matches';

  @override
  String get diy_enableDependency => 'Enable Dependency';

  @override
  String get diy_enableDependencyHint =>
      'This dependency is ignored while disabled';

  @override
  String get diy_addMappingRule => 'Add Mapping Rule';

  @override
  String get diy_sourceValue => 'Source Value';

  @override
  String get diy_sourceValueHint => 'For example: 1, 2, 3';

  @override
  String get diy_resultValue => 'Result Value';

  @override
  String get diy_resultValueHint => 'For example: 0-3, 0-2, 0-1';

  @override
  String get diy_dependencyCount => 'Count';

  @override
  String get diy_dependencyExists => 'Exists';

  @override
  String get diy_dependencyValue => 'Value';

  @override
  String get diy_dependencyExcludes => 'Excludes';

  @override
  String get diy_dependencyCountDescription =>
      'Use the selected count in the source category to determine the result count';

  @override
  String get diy_dependencyExistsDescription =>
      'Apply only when the source category has at least one selected tag';

  @override
  String get diy_dependencyValueDescription =>
      'Depend on a specific selected tag value in the source category';

  @override
  String get diy_dependencyExcludesDescription =>
      'Do not apply when the source category has a selected tag';

  @override
  String get diy_dependencyCountCharacterCountDescription =>
      'Use the number of characters in this generation to determine the result count';

  @override
  String get diy_dependencyExistsCharacterCountDescription =>
      'Apply only when the image has characters (character count above 0)';

  @override
  String get diy_dependencyValueCharacterCountDescription =>
      'Depend on the character count in this generation, such as 1, 2, or 3';

  @override
  String get diy_dependencyExcludesCharacterCountDescription =>
      'Apply only when the image has no characters (character count is 0)';

  @override
  String get diy_dependencyOverridesSelectionCount =>
      'This group does not use Multiple Count mode. The count from this dependency overrides the selection mode: that many items are drawn by weight without repeats, or all of them if there are fewer. Nothing is drawn when no mapping matches and no default is set.';

  @override
  String get diy_dependencyOverridesSequentialCount =>
      'This group uses Sequential mode. The count from this dependency overrides the selection mode: that many items are taken in rotation order, or all of them if there are fewer. Nothing is drawn when no mapping matches and no default is set.';

  @override
  String get diy_conditionalDefaultName => 'Conditional Branches';

  @override
  String diy_branchDefaultName(int index) {
    return 'Branch $index';
  }

  @override
  String get diy_conditionalSubtitle => 'Choose a branch by probability';

  @override
  String diy_branchCount(int count) {
    return '$count branches';
  }

  @override
  String get diy_noConditionalBranches => 'No conditional branches';

  @override
  String get diy_noConditionalBranchesHint =>
      'Add branches to build conditional selection logic';

  @override
  String diy_conditionCount(int count) {
    return '$count conditions';
  }

  @override
  String get diy_deleteBranch => 'Delete branch';

  @override
  String get diy_addBranch => 'Add Branch';

  @override
  String diy_editBranch(String name) {
    return 'Edit: $name';
  }

  @override
  String get diy_branchName => 'Branch Name';

  @override
  String get diy_probability => 'Probability';

  @override
  String get diy_enableBranch => 'Enable This Branch';

  @override
  String get diy_branchTargets => 'Output tag groups';

  @override
  String get diy_branchTargetsHint =>
      'Selected groups are output only when this branch is chosen, drawn with this group\'s selection mode. With none selected, this group\'s own tags are output.';

  @override
  String get diy_branchTargetsEmpty => 'No other tag groups in this category';

  @override
  String diy_branchTargetChild(String name) {
    return 'Child: $name';
  }

  @override
  String get diy_branchTargetCycle => 'Would create a loop';

  @override
  String get diy_branchTargetCycleHint =>
      'Greyed-out groups already output this group directly or indirectly; selecting them would create a loop';

  @override
  String diy_branchTargetCount(int count) {
    return 'Outputs $count groups';
  }

  @override
  String get diy_branchConditions => 'Conditions';

  @override
  String get diy_branchConditionsHint =>
      'Only categories and branches generated before this group can be referenced. Values are compared as tags, ignoring case, underscores, and weight syntax. A branch without conditions is always eligible.';

  @override
  String get diy_addCondition => 'Add condition';

  @override
  String get diy_deleteCondition => 'Delete condition';

  @override
  String get diy_conditionSource => 'Variable';

  @override
  String get diy_conditionValueRequired => 'Enter a value';

  @override
  String get diy_conditionLogicAll => 'Match all';

  @override
  String get diy_conditionLogicAny => 'Match any';

  @override
  String get diy_conditionSourceGender => 'Character gender';

  @override
  String diy_conditionSourceBranch(String name) {
    return 'Branch of $name';
  }

  @override
  String get diy_conditionValueHintCategory => 'e.g. blue eyes';

  @override
  String get diy_conditionValueHintGender => 'e.g. girl, boy';

  @override
  String get diy_conditionValueHintCount => 'e.g. 1, 2, 3';

  @override
  String get diy_conditionValueHintBranch => 'Enter a branch name';

  @override
  String diy_ruleDefaultName(int index) {
    return 'Rule $index';
  }

  @override
  String diy_ruleCount(int count) {
    return '$count rules';
  }

  @override
  String get diy_addRule => 'Add Rule';

  @override
  String get diy_editRule => 'Edit Rule';

  @override
  String get diy_ruleName => 'Rule Name';

  @override
  String get diy_enableRule => 'Enable This Rule';

  @override
  String get diy_postProcessSubtitle => 'Automatically resolve tag conflicts';

  @override
  String get diy_sleepingRule => 'Sleeping Rule';

  @override
  String get diy_sleepingRuleDescription =>
      'Remove eye-color descriptions when the character is sleeping';

  @override
  String get diy_mermaidRule => 'Mermaid Rule';

  @override
  String get diy_mermaidRuleDescription =>
      'Remove legwear descriptions for mermaids, centaurs, lamias, and similar characters';

  @override
  String get diy_presetRules => 'Preset Rules';

  @override
  String get diy_noPostProcessRules => 'No post-processing rules';

  @override
  String get diy_noPostProcessRulesHint =>
      'Add rules to resolve tag conflicts automatically';

  @override
  String get diy_actionType => 'Action Type';

  @override
  String get diy_triggerTags => 'Trigger Tags';

  @override
  String get diy_commaSeparatedTagsHint => 'Comma-separated tag list';

  @override
  String get diy_targetCategories => 'Target Categories';

  @override
  String get diy_targetTags => 'Target Tags';

  @override
  String get diy_actionRemoveTags => 'Remove Tags';

  @override
  String get diy_actionReplaceTags => 'Replace Tags';

  @override
  String get diy_actionAddTags => 'Add Tags';

  @override
  String get diy_actionRemoveCategories => 'Remove Categories';

  @override
  String get diy_noTriggers => 'No triggers';

  @override
  String diy_actionSummary(String triggers, String action) {
    return 'When [$triggers] matches: $action';
  }

  @override
  String diy_presetExportFailed(String error) {
    return 'Failed to export preset: $error';
  }

  @override
  String get diy_presetJsonRootObject => 'The JSON root must be an object';

  @override
  String diy_presetInvalidData(String error) {
    return 'Invalid preset data: $error';
  }

  @override
  String diy_presetVersionTooNew(int version) {
    return 'This preset was exported by a newer app version (data version $version). Update the app, then import it again';
  }

  @override
  String get diy_presetExportTitle => 'Export Preset';

  @override
  String get diy_presetImportTitle => 'Import Preset';

  @override
  String get diy_unknown => 'Unknown';

  @override
  String get diy_presetShareHint =>
      'Copy the content below to share it with others';

  @override
  String get diy_presetPasteJsonHint => 'Paste preset JSON data here...';

  @override
  String get diy_presetPreview => 'Preset Preview';

  @override
  String get diy_name => 'Name';

  @override
  String get diy_description => 'Description';

  @override
  String get diy_categoryCount => 'Categories';

  @override
  String get diy_totalTagCount => 'Total Tags';

  @override
  String get diy_visibilitySubtitle =>
      'Control category visibility with conditions';

  @override
  String get diy_noVisibilityRules => 'No visibility rules';

  @override
  String get diy_noVisibilityRulesHint =>
      'Add rules to control category visibility from the current composition';

  @override
  String get diy_notSet => 'Not set';

  @override
  String get diy_targetCategory => 'Target Category';

  @override
  String get diy_targetCurrentGroup => 'This tag group';

  @override
  String get diy_conditionType => 'Condition Type';

  @override
  String get diy_conditionValue => 'Condition Value';

  @override
  String get diy_conditionValueHint => 'Tag name or value';

  @override
  String get diy_visibleWhenMatched => 'Visible When Matched';

  @override
  String get diy_conditionTagExists => 'Tag Exists';

  @override
  String get diy_conditionTagNotExists => 'Tag Does Not Exist';

  @override
  String get diy_conditionValueEquals => 'Value Equals';

  @override
  String get diy_conditionValueNotEquals => 'Value Does Not Equal';

  @override
  String get diy_conditionValueInList => 'Value Is in List';

  @override
  String get diy_conditionValueNotInList => 'Value Is Not in List';

  @override
  String get diy_timeDefaultName => 'Time Condition';

  @override
  String get diy_timeSubtitle => 'Activate within a specific date range';

  @override
  String get diy_enableTimeCondition => 'Enable Time Condition';

  @override
  String get diy_enableTimeConditionHint =>
      'Apply only within the configured date range';

  @override
  String get diy_christmas => 'Christmas';

  @override
  String get diy_christmasDescription =>
      'Christmas tags, active from December 1 through 31';

  @override
  String get diy_halloween => 'Halloween';

  @override
  String get diy_halloweenDescription =>
      'Halloween tags, active from October 1 through 31';

  @override
  String get diy_valentinesDay => 'Valentine\'s Day';

  @override
  String get diy_valentinesDescription =>
      'Valentine\'s Day tags, active from February 1 through 14';

  @override
  String get diy_presetTemplates => 'Preset Templates';

  @override
  String get diy_dateRange => 'Date Range';

  @override
  String get diy_startDate => 'Start Date';

  @override
  String get diy_endDate => 'End Date';

  @override
  String get diy_crossYearUnsupported =>
      'Date ranges that cross into a new year are not supported yet';

  @override
  String get diy_month => 'Month';

  @override
  String get diy_day => 'Day';

  @override
  String get diy_conditionName => 'Condition Name';

  @override
  String get diy_conditionNameHint => 'Enter a condition name';

  @override
  String get diy_repeatYearly => 'Repeat Yearly';

  @override
  String get diy_repeatYearlyHint =>
      'Activate automatically during the same date range every year';

  @override
  String get diy_repeatOnceHint =>
      'Activate only during the date range of the selected year';

  @override
  String get diy_year => 'Year';

  @override
  String get diy_yearUnsetHint =>
      'No year selected yet, so it currently activates every year';

  @override
  String get diy_currentlyActive => 'Currently Active';

  @override
  String get diy_inactive => 'Inactive';

  @override
  String diy_daysRemaining(int count) {
    return '$count days remaining';
  }

  @override
  String diy_timeRangeSummary(
    String name,
    int startMonth,
    int startDay,
    int endMonth,
    int endDay,
  ) {
    return '$name ($startMonth/$startDay - $endMonth/$endDay)';
  }

  @override
  String get diy_activeBadge => 'ACTIVE';

  @override
  String get common_optional => 'Optional';

  @override
  String get common_emptyValue => '(Empty)';

  @override
  String get common_previewLoadFailed => 'Failed to load preview';

  @override
  String get common_clickToRetry => 'Click to retry';

  @override
  String get common_opening => 'Opening...';

  @override
  String get common_swap => 'Swap';

  @override
  String get common_prefix => 'Prefix';

  @override
  String get common_suffix => 'Suffix';

  @override
  String get common_minimum => 'Minimum';

  @override
  String get common_maximum => 'Maximum';

  @override
  String get addToLibrary_displayNameHint =>
      'Enter a name to identify this entry';

  @override
  String get addToLibrary_tagHint => 'Enter a tag and press Enter to add it';

  @override
  String get newPresetDialog_nameRequired => 'Enter a preset name';

  @override
  String get newPresetDialog_nameLabel => 'Preset Name';

  @override
  String get newPresetDialog_nameHint => 'Enter a name for the new preset';

  @override
  String get newPresetDialog_creationMode => 'Creation Method';

  @override
  String get drop_saveVibeBundle => 'Save Vibe Bundle';

  @override
  String drop_saveVibeBundleSubtitle(String name) {
    return 'Save $name and the other Vibes to the library';
  }

  @override
  String get drop_saveEncodedVibeSubtitle =>
      'Save the pre-encoded Vibe data to the library';

  @override
  String get history_dragFilePreparationFailed =>
      'Failed to prepare the drag file. Try again later.';

  @override
  String get history_dragFilePreparing => 'Preparing the drag file...';

  @override
  String get history_dragFileNotReady => 'The drag file is not ready yet';

  @override
  String get vibe_import_overwriteOriginalParams =>
      'Replace Original Vibe Parameters';

  @override
  String vibe_import_overwriteOriginalParamsHint(String name) {
    return 'Only replace the library parameters for $name; disabled by default';
  }

  @override
  String vibe_import_reencodeFailed(String name) {
    return 'Failed to re-encode Vibe: $name';
  }

  @override
  String galleryScan_skipped(int count) {
    return 'Skipped $count';
  }

  @override
  String galleryScan_withMetadata(int count) {
    return 'With metadata $count';
  }

  @override
  String galleryScan_failed(int count) {
    return 'Failed $count';
  }

  @override
  String get galleryScan_processing => 'Processing';

  @override
  String get galleryScan_pending => 'Pending';

  @override
  String get vibeDetail_useAll => 'Use All';

  @override
  String get vibeDetail_longPressSetCover => 'Long-press to set as cover';

  @override
  String get vibeDetail_noPreviewImage => 'No preview image';

  @override
  String get vibeDetail_dropPreviewImage =>
      'Drop an image here to set the preview';

  @override
  String get vibeDetail_releasePreviewImage =>
      'Release to set the preview image';

  @override
  String imagePicker_dropReadFailed(String error) {
    return 'Failed to read the dropped image: $error';
  }

  @override
  String get imagePicker_fileDataUnavailable => 'Unable to read file data';

  @override
  String imagePicker_fileSelectionFailed(String error) {
    return 'Failed to select file: $error';
  }

  @override
  String imagePicker_directorySelectionFailed(String error) {
    return 'Failed to select directory: $error';
  }

  @override
  String get editor_effects => 'Effects';

  @override
  String get editor_shiftEdges => 'Shift Edges';

  @override
  String editor_currentSize(int width, int height) {
    return 'Current: $width x $height';
  }

  @override
  String get editor_edgeLeft => 'Left';

  @override
  String get editor_edgeRight => 'Right';

  @override
  String get editor_edgeTop => 'Top';

  @override
  String get editor_edgeBottom => 'Bottom';

  @override
  String get editor_enterNumber => 'Enter a number';

  @override
  String get editor_nonNegativeNumber => 'Must be 0 or more';

  @override
  String editor_requestedSize(int width, int height) {
    return 'Requested: $width x $height';
  }

  @override
  String get editor_requestedSizeInvalid => 'Requested: invalid';

  @override
  String editor_appliedSize(int width, int height) {
    return 'Applied: $width x $height';
  }

  @override
  String get editor_appliedSizeInvalid => 'Applied: invalid';

  @override
  String editor_appliedEdges(int left, int top, int right, int bottom) {
    return 'Applied edges: L $left, T $top, R $right, B $bottom';
  }

  @override
  String get editor_appliedEdgesInvalid => 'Applied edges: invalid';

  @override
  String editor_appliedDimensionLimit(int max) {
    return 'Applied dimensions must not exceed $max.';
  }

  @override
  String get editor_toolFrame => 'Frame';

  @override
  String get editor_toolMove => 'Move';

  @override
  String get editor_toolGroupInpaint => 'Inpaint';

  @override
  String get editor_toolGroupEdit => 'Edit';

  @override
  String get editor_toolGroupCommon => 'General';

  @override
  String get editor_toolbarFlyoutExpand => 'Show related tools';

  @override
  String get editor_toolbarFlyoutHint =>
      'Hover, right-click or long-press for related tools';

  @override
  String get editor_toolMaskBrush => 'Mask Brush';

  @override
  String get editor_toolMaskEraser => 'Mask Eraser';

  @override
  String get editor_toolMaskColorFill => 'Fill Mask by Color';

  @override
  String get editor_toolMaskMagicWand => 'Mask Magic Wand';

  @override
  String get editor_moveLayerHint => 'Drag to move the whole current layer.';

  @override
  String get editor_moveSelectionHint =>
      'Drag to move the pixels of the current layer inside the selection.';

  @override
  String get editor_moveBaseLayerHint =>
      'The base image cannot be moved as a whole. Make a selection first, then move the pixels inside it.';

  @override
  String get editor_moveNoLayer => 'There is no layer to move.';

  @override
  String get editor_moveNudgeHint =>
      'Arrow keys move 1 pixel; hold Shift to move 10 pixels.';

  @override
  String get editor_shortcutNudge => 'Move 1 pixel';

  @override
  String get editor_shortcutNudgeFar => 'Move 10 pixels';

  @override
  String get editor_transformSection => 'Transform';

  @override
  String get editor_transformWidth => 'Width';

  @override
  String get editor_transformHeight => 'Height';

  @override
  String get editor_transformAngle => 'Angle';

  @override
  String get editor_transformCenterX => 'Center X';

  @override
  String get editor_transformCenterY => 'Center Y';

  @override
  String get editor_transformKeepAspect => 'Lock Aspect Ratio';

  @override
  String get editor_transformFlipHorizontal => 'Flip Horizontal';

  @override
  String get editor_transformFlipVertical => 'Flip Vertical';

  @override
  String get editor_transformApply => 'Apply Transform';

  @override
  String get editor_transformCancel => 'Cancel Transform';

  @override
  String editor_transformSizeReadout(int width, int height) {
    return '$width × $height px';
  }

  @override
  String get editor_transformHandlesHint =>
      'Drag a corner or edge to scale; drag the dot above the box to rotate.';

  @override
  String get editor_transformKeysHint =>
      'Shift snaps to 15° or toggles the aspect lock; Alt scales from the center. Ctrl+T starts a transform, Enter applies it and Esc cancels it.';

  @override
  String get editor_transformTouchHint =>
      'While transforming, use two fingers to scale, rotate and move; tap Apply Transform when done.';

  @override
  String get editor_shortcutFreeTransform => 'Free transform';

  @override
  String get editor_shortcutApplyTransform => 'Apply transform';

  @override
  String get layer_importImage => 'Import Image';

  @override
  String get selection_clearPixels => 'Delete Selected Pixels';

  @override
  String selection_cutLayerName(Object name) {
    return '$name Cut';
  }

  @override
  String layer_duplicateName(Object name) {
    return '$name Copy';
  }

  @override
  String get layer_roleMask => 'Mask';

  @override
  String get layer_addImage => 'Add Image Layer';

  @override
  String get layer_addMask => 'Add Mask Layer';

  @override
  String get img2img_inpaintSourceUpdated =>
      'Base image edits saved. Paint a mask to start inpainting.';

  @override
  String get editor_frameToolHint =>
      'Drag inside the frame to move it, or drag its edges to resize. Content outside the frame is kept and dimmed; only the area inside is sent for generation. A moved frame keeps at least 64 px of overlap with the image.';

  @override
  String editor_frameSizeReadout(int width, int height) {
    return 'Size: $width x $height';
  }

  @override
  String editor_frameOffsetReadout(int x, int y) {
    return 'Offset from image: X $x, Y $y';
  }

  @override
  String get editor_frameMoveLockedByView =>
      'The frame can\'t be moved while the view is rotated or mirrored. Press R to reset the view, then try again.';

  @override
  String get editor_resetFrame => 'Reset Frame';

  @override
  String get editor_cropToFrame => 'Crop to Frame';

  @override
  String get editor_cropToFrameHint =>
      'Discard the image and mask outside the frame. This can be undone.';

  @override
  String editor_cropToFrameFailed(Object error) {
    return 'Crop to frame failed: $error';
  }

  @override
  String get editor_changeFrameSize => 'Change Frame Size';

  @override
  String editor_frameResized(int width, int height) {
    return 'Frame resized to $width x $height';
  }

  @override
  String get editor_frameToolHintPasteBack =>
      'Drag inside the frame to move it in 64 px steps, or drag its edges to resize. Only the area inside is sent for generation; when part of the image lies outside the frame, the result is pasted back into the full image through the mask and the outside stays unchanged. The frame keeps at least 64 px of overlap with the image.';

  @override
  String editor_frameRequestReadout(int width, int height) {
    return 'Request: $width x $height';
  }

  @override
  String get editor_frameRequestFree => 'Free';

  @override
  String editor_frameRequestCost(int cost) {
    return '~$cost Anlas';
  }

  @override
  String editor_frameResizeRejected(int overlap, int max) {
    return 'Can\'t resize the frame: it must overlap the image by at least $overlap px, and the frame and image together can\'t exceed $max px per side.';
  }

  @override
  String get editor_compressionFrameLimited =>
      'Higher resolutions are unavailable because the frame would exceed the request area limit.';

  @override
  String get img2img_focusOutpaintHint =>
      'Focus outpaint: only the frame is sent, and the result is pasted back into the full image through the mask. Adjust the frame with the Frame tool in the inpaint editor.';

  @override
  String get savePreset_title => 'Save as Preset';

  @override
  String get savePreset_nameHint => 'Enter preset name';

  @override
  String get savePreset_metadataDescription => 'Saved from image metadata';

  @override
  String savePreset_vibeData(int count) {
    return 'Vibe Data ($count)';
  }

  @override
  String get onlineGallery_videoLoadFailed => 'Failed to load video';

  @override
  String get onlineGallery_videoPositionLabel => 'Playback position';

  @override
  String get onlineGallery_videoPlay => 'Play';

  @override
  String get onlineGallery_videoPause => 'Pause';

  @override
  String get vibe_releaseToAddStyleReference =>
      'Release to add style reference';

  @override
  String get router_backAgainToExit => 'Swipe or press back again to exit';

  @override
  String router_pageNotFound(String error) {
    return 'Page not found: $error';
  }

  @override
  String get autocomplete_translating => 'Translating…';

  @override
  String get autocomplete_missingTranslation => 'Not translated';

  @override
  String autocomplete_translationCoverage(int translated, int total) {
    return 'Translation coverage: $translated/$total';
  }

  @override
  String autocomplete_aliasMatch(String alias) {
    return 'Alias: $alias';
  }

  @override
  String get autocomplete_settingsTitle => 'Autocomplete';

  @override
  String get autocomplete_enable => 'Enable autocomplete';

  @override
  String get autocomplete_resultLimit => 'Result count';

  @override
  String get autocomplete_allResults => 'All';

  @override
  String get autocomplete_showAliases => 'Show matched aliases';

  @override
  String get autocomplete_showTranslations => 'Show Chinese translations';

  @override
  String get autocomplete_autoComma => 'Add a comma after insertion';

  @override
  String get autocomplete_openOnTagClick =>
      'Open autocomplete when clicking tags';

  @override
  String get autocomplete_openOnTagClickSubtitle =>
      'When enabled, clicking an existing tag opens normal autocomplete; Ctrl/Command-click still shows related tags';

  @override
  String get autocomplete_replaceUnderscores =>
      'Replace underscores with spaces on insertion and auto format';

  @override
  String get autocomplete_dataSourcesTitle => 'Data Sources & Cache';

  @override
  String get autocomplete_relatedTagsTitle => 'Co-occurrence and related tags';

  @override
  String get autocomplete_relatedTagsSubtitle =>
      'Suggest after accepting a tag; also use Ctrl+Shift+Space or Ctrl+click on a tag';

  @override
  String get autocomplete_danbooruApi => 'Danbooru online supplement';

  @override
  String get autocomplete_danbooruPrivacy =>
      'Only the current English tag is sent; the full prompt is never uploaded';

  @override
  String get autocomplete_llmTranslation =>
      'Use Prompt Assistant for missing translations';

  @override
  String get autocomplete_llmRouteMissing =>
      'Configure a Translate route in Prompt Assistant first';

  @override
  String autocomplete_llmRoute(String route) {
    return 'Current route: $route. Model usage may incur fees.';
  }

  @override
  String get autocomplete_cooccurrence => 'Local related-tag data';

  @override
  String autocomplete_entryCount(int count) {
    return '$count records';
  }

  @override
  String get autocomplete_cooccurrenceAutoDownload =>
      'Automatically download local related-tag data';

  @override
  String get autocomplete_cooccurrenceAutoDownloadSubtitle =>
      'Downloads in the background after the home screen opens when related tags are enabled; base autocomplete is never blocked';

  @override
  String get autocomplete_downloadNow => 'Download now';

  @override
  String autocomplete_cooccurrenceUnavailable(String size) {
    return 'Not installed · $size download. Online related tags remain available.';
  }

  @override
  String get autocomplete_cooccurrenceChecking => 'Checking local data…';

  @override
  String autocomplete_cooccurrenceDownloading(
    String downloaded,
    String total,
    String speed,
  ) {
    return 'Downloading $downloaded / $total · $speed. Online results remain available.';
  }

  @override
  String get autocomplete_cooccurrenceVerifying =>
      'Download complete. Verifying the data pack…';

  @override
  String get autocomplete_cooccurrenceInstalling =>
      'Installing and switching databases safely…';

  @override
  String autocomplete_cooccurrenceReady(
    String version,
    int count,
    String size,
  ) {
    return 'Version $version · $count relations · $size on disk';
  }

  @override
  String autocomplete_cooccurrenceUpdateAvailable(String version) {
    return 'Data version $version is available';
  }

  @override
  String autocomplete_cooccurrenceFailed(String reason) {
    return 'Local data is unavailable: $reason. Base autocomplete and online related tags are unaffected.';
  }

  @override
  String get autocomplete_cooccurrenceErrorNetwork =>
      'Network connection failed. Try again later';

  @override
  String get autocomplete_cooccurrenceErrorDiskFull => 'Not enough disk space';

  @override
  String get autocomplete_cooccurrenceErrorArchive =>
      'The download is incomplete or failed verification';

  @override
  String get autocomplete_cooccurrenceErrorDatabase =>
      'The database is damaged or incompatible';

  @override
  String get autocomplete_cooccurrenceErrorManifest =>
      'The bundled data manifest is invalid';

  @override
  String get autocomplete_cooccurrenceErrorInstall =>
      'The data file could not be written or replaced';

  @override
  String get autocomplete_cooccurrenceRemoveTitle =>
      'Remove local related-tag data?';

  @override
  String get autocomplete_cooccurrenceRemoveConfirm =>
      'This immediately frees the disk space. Online related tags will continue to work.';

  @override
  String get autocomplete_cooccurrenceStopAutoDownload =>
      'Also turn off automatic downloads so it is not reinstalled next time';

  @override
  String get autocomplete_cacheTitle => 'Online & AI Cache';

  @override
  String get autocomplete_clearDanbooruCache => 'Clear Danbooru cache';

  @override
  String get autocomplete_clearAiCache => 'Clear AI translation cache';

  @override
  String autocomplete_cacheCleared(int count) {
    return 'Cleared $count cached entries';
  }

  @override
  String get autocomplete_cacheClearFailed =>
      'The cache could not be cleared. Try again later.';

  @override
  String get autocomplete_baseCatalog => 'Base Danbooru catalog';

  @override
  String autocomplete_catalogStatus(String count, String version) {
    return '$count tags · data version $version';
  }

  @override
  String get autocomplete_zhDictionary => 'ffdkj Simplified Chinese dictionary';

  @override
  String autocomplete_zhInstalled(int count, String version) {
    return 'Installed: $count entries · version $version';
  }

  @override
  String get autocomplete_zhNotInstalled =>
      'Not installed; English autocomplete remains available';

  @override
  String get autocomplete_zhInstallPrompt =>
      'Install the ffdkj dictionary for Chinese labels and reverse lookup. It is downloaded directly from upstream.';

  @override
  String get autocomplete_zhErrorMetadataRateLimited =>
      'GitHub is receiving too many requests, so dictionary updates cannot be checked yet. Try again later.';

  @override
  String get autocomplete_zhErrorMetadataAccessDenied =>
      'GitHub rejected the dictionary information request. Try again later or switch networks.';

  @override
  String get autocomplete_zhErrorDownloadAccessDenied =>
      'GitHub rejected the ffdkj dictionary download. Try again later or switch networks.';

  @override
  String get autocomplete_zhErrorNetwork =>
      'Cannot reach the ffdkj GitHub upstream. Check your network and try again.';

  @override
  String get autocomplete_zhErrorIntegrity =>
      'Dictionary integrity validation failed. No file was installed.';

  @override
  String get autocomplete_zhErrorUnknown =>
      'The ffdkj dictionary operation failed. Try again later.';

  @override
  String get autocomplete_checkUpdate => 'Check for updates';

  @override
  String get autocomplete_update => 'Update';

  @override
  String get autocomplete_repair => 'Repair';

  @override
  String get autocomplete_install => 'Install';

  @override
  String get autocomplete_remove => 'Remove';

  @override
  String get autocomplete_removeConfirm =>
      'Remove the installed Chinese translation dictionary? You can install it again later.';

  @override
  String get autocomplete_sourceRelated => 'Offline related tags';

  @override
  String get autocomplete_headerTitle => 'Tag autocomplete';

  @override
  String get autocomplete_relatedHeaderTitle => 'Related tags';

  @override
  String get autocomplete_loading =>
      'Searching the local catalog and online tags…';

  @override
  String get autocomplete_empty => 'No matching tags found';

  @override
  String get autocomplete_relatedLoading =>
      'Querying offline co-occurrences and online related tags…';

  @override
  String get autocomplete_relatedEmpty => 'No related tags are available';

  @override
  String autocomplete_relatedMetric(int count, String score) {
    return '$count co-occurrences · Jaccard $score';
  }

  @override
  String get autocomplete_relatedPin =>
      'Pin this tag to insert multiple related tags';

  @override
  String get autocomplete_relatedUnpin =>
      'Unpin and resume chained recommendations';

  @override
  String get autocomplete_statusBase => 'Local';

  @override
  String get autocomplete_statusRelated => 'Related';

  @override
  String get autocomplete_statusOnlineOnly => 'Online only';

  @override
  String get autocomplete_statusOnlineOnlyTooltip =>
      'Local related-tag data is not ready; only Danbooru online results are shown';

  @override
  String get autocomplete_statusDictionary => 'Translation';

  @override
  String get autocomplete_statusOnline => 'Online';

  @override
  String get autocomplete_statusAi => 'AI';

  @override
  String get autocomplete_statusReady => 'Ready';

  @override
  String get autocomplete_statusNotInstalled => 'Not installed';

  @override
  String autocomplete_statusDownloading(int progress) {
    return 'Downloading $progress%';
  }

  @override
  String get autocomplete_statusUpdateAvailable => 'Update';

  @override
  String get autocomplete_statusError => 'Error';

  @override
  String get autocomplete_statusDisabled => 'Off';

  @override
  String get autocomplete_statusSearching => 'Searching';

  @override
  String get autocomplete_statusTranslating => 'Translating';

  @override
  String autocomplete_aiCacheEntries(int count) {
    return 'AI translation cache: $count entries';
  }

  @override
  String get autocomplete_openSettings =>
      'Open autocomplete and data source settings';

  @override
  String get randomManager_searchCategories =>
      'Search categories, groups, or tags (Ctrl+F)';

  @override
  String get randomManager_searchCategoriesCompact =>
      'Search categories, groups, or tags';

  @override
  String get randomManager_workspaceTitle => 'Random library';

  @override
  String get randomManager_recipeTitle => 'Generation recipe';

  @override
  String get randomManager_recipeSubtitle =>
      'Each stage controls the chance and sampling range of one semantic tag group';

  @override
  String get randomManager_inspectorTitle => 'Generation setup';

  @override
  String get randomManager_previewEmptyDescription =>
      'Generate a prompt sample to inspect the actual output of this recipe.';

  @override
  String get randomManager_category_composition => 'Composition';

  @override
  String get randomManager_category_camera => 'Camera angle';

  @override
  String get randomManager_category_framing => 'Framing';

  @override
  String get randomManager_category_focus => 'Focus';

  @override
  String get randomManager_category_eyeFeature => 'Eye features';

  @override
  String get randomManager_category_hairLength => 'Hair length';

  @override
  String get randomManager_category_hairTexture => 'Hair texture';

  @override
  String get randomManager_category_bangs => 'Bangs';

  @override
  String get randomManager_category_skinTone => 'Skin tone';

  @override
  String get randomManager_category_species => 'Species';

  @override
  String get randomManager_category_headwear => 'Headwear';

  @override
  String get randomManager_category_hairAccessory => 'Hair accessories';

  @override
  String get randomManager_category_prop => 'Props';

  @override
  String get randomManager_category_effect => 'Effects';

  @override
  String get randomManager_category_year => 'Era';

  @override
  String get randomManager_category_detail => 'Creative details';

  @override
  String get randomManager_libraryUnavailable => 'Random library unavailable';

  @override
  String get randomManager_noCategoryResults =>
      'No matching categories, groups, or tags';

  @override
  String get common_share => 'Share';

  @override
  String get common_moreActions => 'More actions';

  @override
  String get nav_more => 'More';

  @override
  String get nav_explore => 'Gallery';

  @override
  String get image_savedToSystemGallery => 'Saved to your photo gallery';

  @override
  String get localGallery_saveToSystemGallery => 'Save to photo gallery';

  @override
  String localGallery_saveToSystemGalleryFailed(Object error) {
    return 'Could not save to your photo gallery: $error';
  }

  @override
  String image_savedAppOnly(Object error) {
    return 'Saved to the app gallery, but could not export to your photo gallery: $error';
  }

  @override
  String get image_savedToAppGallery => 'Saved to the app gallery';

  @override
  String get image_saveAs => 'Save as…';

  @override
  String get image_saveAsDialogTitle => 'Save image as';

  @override
  String get image_saveAsToFolder => 'Save to folder…';

  @override
  String get image_saveAsFolderDialogTitle => 'Choose a folder to save to';

  @override
  String image_savedAs(Object path) {
    return 'Saved as $path';
  }

  @override
  String get image_savedAsToChosenLocation => 'Saved to the chosen location';

  @override
  String image_savedAsToFolder(int count, Object path) {
    return 'Saved $count images to $path';
  }

  @override
  String image_savedAsToChosenFolder(int count) {
    return 'Saved $count images to the chosen folder';
  }

  @override
  String image_savedAsPartial(int saved, int failed, Object error) {
    return 'Saved $saved, $failed failed: $error';
  }

  @override
  String image_shareFailed(Object error) {
    return 'Share failed: $error';
  }

  @override
  String onlineGallery_savedFiles(int count) {
    return 'Saved $count files';
  }

  @override
  String get statistics_exportJsonHint =>
      'Exports all calculated statistics and distributions as structured JSON.';

  @override
  String get statistics_exportCsvHint =>
      'Exports sectioned statistics that can be opened in spreadsheet applications.';

  @override
  String get queue_reorderTask => 'Reorder task';

  @override
  String get queue_moreTaskActions => 'More task actions';

  @override
  String get queue_selectTask => 'Select task';

  @override
  String get settings_notificationSoundImportFailed =>
      'Couldn\'t import the sound. Choose the file again.';

  @override
  String get settings_androidManagedStorage =>
      'Securely managed by the system; choose a location when exporting';

  @override
  String get settings_importLocalOnnxTaggerFiles =>
      'Import ONNX model, label files, or a ZIP archive';

  @override
  String settings_localOnnxFilesImported(int count) {
    return 'Imported $count model files';
  }

  @override
  String settings_localOnnxManagedFiles(int count) {
    return '$count model files in app storage';
  }

  @override
  String get settings_clearLocalOnnxModelsTitle => 'Clear local ONNX models?';

  @override
  String get settings_clearLocalOnnxModelsContent =>
      'This removes the ONNX models and label files imported on this device.';

  @override
  String settings_clearLocalOnnxModelsFailed(Object error) {
    return 'Failed to clear local ONNX models: $error';
  }

  @override
  String updateAndroidDownloadedHint(Object version) {
    return 'v$version has been downloaded and verified. Open Android\'s system installer to continue the update.';
  }

  @override
  String get updateAndroidInstallingHint =>
      'Opening Android\'s system installer. Follow the system prompt to confirm the update.';

  @override
  String get updateAndroidInstallConfirmationBody =>
      'Android\'s system installer will open. After you confirm, Android will replace the app without clearing local data. Active generation and download tasks may stop, so save anything important first.';

  @override
  String get vibeDetail_setAsCover => 'Set selected image as cover';

  @override
  String vibeDetail_bundleChildParameters(int index) {
    return 'Showing import parameters for child Vibe $index.';
  }

  @override
  String get vibeDetail_bundleDefaultParameters =>
      'Showing Bundle default parameters. Select a child below to view its parameters.';

  @override
  String get vibeDetail_choosePreviewImage =>
      'Use the image button to choose a preview';

  @override
  String get cloudSync_title => 'Backup & Restore';

  @override
  String get cloudSync_description =>
      'Push settings, prompts, and more to your own WebDAV or GitHub storage, or pull a cloud backup onto this device.';

  @override
  String get cloudSync_restoringConnection => 'Restoring connection';

  @override
  String get cloudSync_restoringConnectionDescription =>
      'Checking the account saved on this device. Please wait; you do not need to sign in again.';

  @override
  String get cloudSync_googleDriveUnavailable =>
      'Google Drive is unavailable while app authorization approval is pending.';

  @override
  String get cloudSync_disconnected => 'Not connected';

  @override
  String get cloudSync_oneClickDescription =>
      'Choose a storage service and enter your account details. Saving only verifies and remembers the connection; it does not push or pull data.';

  @override
  String get cloudSync_saveConnection => 'Save connection';

  @override
  String get cloudSync_operationInProgress =>
      'Another cloud sync operation is in progress. Try again shortly.';

  @override
  String get cloudSync_fillRequiredFields =>
      'Enter the required connection details for this provider.';

  @override
  String get cloudSync_advancedSettings => 'Advanced settings';

  @override
  String get cloudSync_connectionManagement => 'Storage connection';

  @override
  String get cloudSync_chooseBackend => 'Where to back up';

  @override
  String get cloudSync_chooseBackendDescription =>
      'Choose a destination, connect its account, then select what to sync. Credentials stay in this device\'s secure store.';

  @override
  String cloudSync_oauthDescription(String provider) {
    return 'Connect a $provider account';
  }

  @override
  String get cloudSync_oauthSystemBrowser =>
      'Secure sign-in opens in your system browser; you never enter the provider password in this app.';

  @override
  String cloudSync_oauthUnavailable(String details) {
    return 'This build is missing its OAuth release configuration, so the destination is unavailable. Send this diagnostic to the publisher:\n$details';
  }

  @override
  String get cloudSync_errorOAuthAuthorizationFailed =>
      'This app has not been authorized to access the cloud service. Check the authorization page for details and try again.';

  @override
  String cloudSync_accountConnected(String provider) {
    return '$provider connected';
  }

  @override
  String get cloudSync_connectAccount => 'Connect account';

  @override
  String get cloudSync_changeAccount => 'Change account';

  @override
  String get cloudSync_connectedAccount => 'Connected account';

  @override
  String get cloudSync_webDavUrl => 'WebDAV URL';

  @override
  String get cloudSync_allowInsecureHttp => 'Allow insecure HTTP';

  @override
  String get cloudSync_allowInsecureHttpWarning =>
      'HTTP sends WebDAV credentials and backup data without transport encryption. Enable it only on a trusted network when you understand the risk.';

  @override
  String get cloudSync_username => 'Username';

  @override
  String get cloudSync_password => 'Password';

  @override
  String get cloudSync_remotePath => 'Backup folder';

  @override
  String get cloudSync_githubToken => 'GitHub access token';

  @override
  String get cloudSync_owner => 'GitHub user or organization';

  @override
  String get cloudSync_repository => 'Repository';

  @override
  String get cloudSync_branch => 'Branch (usually main)';

  @override
  String get cloudSync_operationFailed => 'Cloud sync operation failed';

  @override
  String get cloudSync_operationCancelled => 'Cancelled';

  @override
  String get cloudSync_manualBackupOnly => 'Manual push and pull only';

  @override
  String get cloudSync_manualBackupOnlyDescription =>
      'This service cannot reliably handle changes from multiple devices at once. Nothing is merged or overwritten automatically; data moves only when you choose push or pull.';

  @override
  String get cloudSync_chooseBackupContents => 'Choose backup content';

  @override
  String get cloudSync_backupContentDescription =>
      'Only data required for recovery is backed up. Image resources are compressed before upload.';

  @override
  String get cloudSync_lightweightData => 'Lightweight data (default)';

  @override
  String get cloudSync_settingsDescription =>
      'Theme, generation parameters, and app preferences';

  @override
  String get cloudSync_promptsAndTags => 'Prompts and tag library';

  @override
  String get cloudSync_promptsAndTagsDescription =>
      'Entries, categories, fixed tags, and presets';

  @override
  String get cloudSync_tagThumbnails => 'Tag-library previews';

  @override
  String get cloudSync_tagThumbnailsDescription =>
      'Compressed before upload; originals are not stored';

  @override
  String get cloudSync_onlineGallerySettings => 'Online gallery settings';

  @override
  String get cloudSync_onlineGallerySettingsDescription =>
      'Blacklist, filters, and user categories';

  @override
  String get cloudSync_onlineGalleryFavorites => 'Online gallery favorites';

  @override
  String get cloudSync_onlineGalleryFavoritesDescription =>
      'Stores source IDs and recovery fields only, never original images';

  @override
  String get cloudSync_galleryAlbums => 'Local gallery albums';

  @override
  String get cloudSync_galleryAlbumsDescription =>
      'Stores album structure and image references, never original images';

  @override
  String get cloudSync_fixedTagUsage => 'Fixed-tag usage records';

  @override
  String get cloudSync_fixedTagUsageDescription =>
      'Stores a lightweight record of which fixed tags each image used, never the images';

  @override
  String get cloudSync_optionalResources =>
      'Optional resources (off by default)';

  @override
  String get cloudSync_vibes => 'Vibe';

  @override
  String get cloudSync_preciseReferences => 'Precise references';

  @override
  String get cloudSync_largeResourceDescription =>
      'Includes resources required for recovery and may significantly increase size';

  @override
  String get cloudSync_neverBackedUp =>
      'Cloud credentials, caches, logs, browsing history, and remote gallery originals are never backed up.';

  @override
  String get cloudSync_restoreDefaults => 'Restore defaults';

  @override
  String get cloudSync_saveSelection => 'Save selection';

  @override
  String cloudSync_selectedContentSummary(int count) {
    return '$count content items selected';
  }

  @override
  String get cloudSync_rebuildCompactBackup => 'Clean and rebuild backup';

  @override
  String get cloudSync_rebuildCompactBackupDescription =>
      'Deletes the current cloud backup namespace and uploads a compact backup using the current selection. Provider-retained history is not rewritten.';

  @override
  String get cloudSync_rebuildCompactBackupConfirm =>
      'Delete the current cloud backup and immediately upload a new compact backup? This cannot be undone.';

  @override
  String get cloudSync_kindSettings => 'Settings';

  @override
  String get cloudSync_kindPrompts => 'Prompts and presets';

  @override
  String get cloudSync_kindGalleries =>
      'Online gallery favorites, categories, and filters';

  @override
  String get cloudSync_kindLargeFiles => 'Images and other large files';

  @override
  String get cloudSync_agentContentTitle => 'Agent settings';

  @override
  String get cloudSync_agentSystemPrompt => 'Custom system prompt';

  @override
  String get cloudSync_agentSystemPromptDescription =>
      'Saves your prompt and how it is applied. Models and account details remain on this device.';

  @override
  String get cloudSync_skillsBackup => 'Back up selected Skills';

  @override
  String get cloudSync_skillsBackupDescription =>
      'Backup is on by default; only the Skills selected below are included.';

  @override
  String get cloudSync_chooseSkills => 'Choose Skills';

  @override
  String cloudSync_skillsSelectedCount(Object count) {
    return '$count Skills selected';
  }

  @override
  String cloudSync_missingSelectedSkills(Object count) {
    return '$count selected Skills are currently unavailable';
  }

  @override
  String get cloudSync_removeMissingSkills => 'Remove unavailable';

  @override
  String get cloudSync_searchSkills => 'Search Skills';

  @override
  String get cloudSync_noSkills => 'No matching Skills';

  @override
  String cloudSync_actionFailed(Object error) {
    return 'Action failed: $error';
  }

  @override
  String get cloudSync_errorAuthentication =>
      'Your sign-in has expired. Connect the account again.';

  @override
  String get cloudSync_errorAuthorization =>
      'This account cannot access the backup location.';

  @override
  String get cloudSync_errorNotFound =>
      'The cloud backup folder or file could not be found.';

  @override
  String get cloudSync_errorConflict =>
      'Cloud data changed on another device. Pull the latest data and try again.';

  @override
  String get cloudSync_errorQuota =>
      'The cloud storage does not have enough free space.';

  @override
  String get cloudSync_errorPayloadTooLarge =>
      'One of the backup files exceeds the allowed size and could not be uploaded.';

  @override
  String get cloudSync_errorRateLimited =>
      'The storage service is busy or receiving too many requests. Try again later.';

  @override
  String get cloudSync_errorRedirect =>
      'The storage service redirected the request to an untrusted address, so the operation was stopped.';

  @override
  String get cloudSync_errorInvalidResponse =>
      'The storage service returned data that could not be verified.';

  @override
  String get cloudSync_errorNetwork =>
      'Could not reach cloud storage. Check your network and try again.';

  @override
  String get cloudSync_errorPreviewStale =>
      'Data changed after the preview. Review the updated changes before continuing.';

  @override
  String get cloudSync_errorFormat =>
      'The backup format or integrity check failed.';

  @override
  String get cloudSync_errorLocalFile =>
      'Could not read or write a local file. Another program may be using it, or the disk may be full.';

  @override
  String get cloudSync_errorLocalSkill =>
      'A Skill on this device is missing, its folder is unavailable, or another one has the same name. Check the Skills under \"Choose backup content\".';

  @override
  String get cloudSync_errorConfiguration =>
      'The saved sync configuration could not be read.';

  @override
  String get cloudSync_errorState =>
      'The sync state changed. Try the operation again.';

  @override
  String get cloudSync_errorUnknown =>
      'Sync failed. Check the connection and try again.';

  @override
  String get cloudSync_connectionDetails => 'Storage details';

  @override
  String get cloudSync_backend => 'Storage service';

  @override
  String get cloudSync_deviceName => 'This device';

  @override
  String get cloudSync_lastSync => 'Last completed';

  @override
  String get cloudSync_connectedDescription =>
      'The connection is working. You can push a local backup or pull cloud data.';

  @override
  String get cloudSync_providerWarning => 'Storage service notice';

  @override
  String get cloudSync_warningGoogleDriveWeakCas =>
      'Google Drive cannot guarantee an atomic compare-and-swap for file contents, so this connection is limited to explicit manual push and pull.';

  @override
  String get cloudSync_warningGithubPublicRepository =>
      'This GitHub repository is public, so its backup contents are public. Use a private repository for private data.';

  @override
  String get cloudSync_warningWebDavWeakCas =>
      'This server cannot guarantee safe conditional updates. Only manual backup is available, and a later write may replace the same HEAD.';

  @override
  String get cloudSync_warningWebDavUnverifiedCas =>
      'The WebDAV connection passed read-only validation, but safe conditional writes have not been verified. Only manual push and pull are available.';

  @override
  String get cloudSync_githubHistoryRetention => 'About GitHub storage';

  @override
  String get cloudSync_githubHistoryRetentionDescription =>
      'Older GitHub commits still use repository space after you delete the cloud backup. Create a new repository on GitHub if you need to remove everything.';

  @override
  String get cloudSync_upToDate => 'Connected';

  @override
  String get cloudSync_syncing => 'Transferring';

  @override
  String get cloudSync_paused => 'Paused';

  @override
  String get cloudSync_syncControls => 'Push and pull';

  @override
  String get cloudSync_pushLocal => 'Push to cloud';

  @override
  String get cloudSync_pullRemote => 'Pull from cloud';

  @override
  String get cloudSync_pushConfirmTitle => 'Push local data?';

  @override
  String get cloudSync_pushConfirmDescription =>
      'This creates a new cloud backup from the current local data and switches the current cloud version to it.';

  @override
  String get cloudSync_pause => 'Pause';

  @override
  String get cloudSync_resume => 'Resume';

  @override
  String get cloudSync_cancel => 'Cancel';

  @override
  String get cloudSync_progress => 'Progress';

  @override
  String get cloudSync_metricsDetails => 'Technical details';

  @override
  String get cloudSync_metricsElapsed => 'Total time';

  @override
  String get cloudSync_metricsRequests => 'Service requests';

  @override
  String get cloudSync_metricsRead => 'Received';

  @override
  String get cloudSync_metricsWritten => 'Sent';

  @override
  String get cloudSync_metricsHashPasses => 'Integrity checks';

  @override
  String get cloudSync_metricsPayloadReads => 'Payload reads';

  @override
  String get cloudSync_metricsLocalRead => 'Read locally';

  @override
  String get cloudSync_metricsLocalWritten => 'Written locally';

  @override
  String get cloudSync_metricsFlushes => 'Disk flushes';

  @override
  String get cloudSync_stage => 'Current step';

  @override
  String get cloudSync_objects => 'Items processed';

  @override
  String get cloudSync_reusedObjects => 'Unchanged items reused';

  @override
  String get cloudSync_bytes => 'Transferred';

  @override
  String get cloudSync_stagePreparing => 'Preparing';

  @override
  String get cloudSync_stageScanning => 'Scanning selected data';

  @override
  String get cloudSync_stageHashing => 'Verifying local content';

  @override
  String get cloudSync_stageDownloading => 'Downloading';

  @override
  String get cloudSync_stageVerifying => 'Verifying downloaded data';

  @override
  String get cloudSync_stageMerging => 'Organizing changes';

  @override
  String get cloudSync_stageReusing => 'Reusing unchanged data';

  @override
  String get cloudSync_stageUploading => 'Uploading';

  @override
  String get cloudSync_stageCommitting => 'Publishing backup';

  @override
  String get cloudSync_stageApplying => 'Saving changes';

  @override
  String get cloudSync_stageSaving => 'Saving recovery state';

  @override
  String get cloudSync_stageRetryWaiting => 'Waiting to retry';

  @override
  String get cloudSync_stageRollingBack => 'Restoring previous state';

  @override
  String get cloudSync_stageCompleted => 'Complete';

  @override
  String get cloudSync_stageWorking => 'Working';

  @override
  String get cloudSync_snapshotHistory => 'Previous backups';

  @override
  String get cloudSync_snapshotHistoryDescription =>
      'Review what an older backup would change before restoring it. Your current data is not overwritten immediately.';

  @override
  String get cloudSync_noSnapshots => 'No restorable backups yet.';

  @override
  String cloudSync_backupItemCount(int count) {
    return 'Contains $count items';
  }

  @override
  String get cloudSync_previewRestore => 'Review and restore';

  @override
  String get cloudSync_restorePreviewTitle => 'Review before restoring';

  @override
  String get cloudSync_restorePreviewDescription =>
      'Check what will be added, changed, or removed. Nothing changes until you confirm.';

  @override
  String get cloudSync_mergePreviewTitle => 'Review merged content';

  @override
  String get cloudSync_mergePreviewDescription =>
      'This device and the cloud contain different data. Review the changes and choose what to keep. Nothing changes until you confirm.';

  @override
  String get cloudSync_previewAwaitingConfirmation =>
      'Review and confirm the changes below first.';

  @override
  String get cloudSync_previewDeletesTitle =>
      'Items will be removed from this device';

  @override
  String cloudSync_previewDeletesDescription(Object count) {
    return 'Restoring will remove $count items from this device. Make sure these changes are expected.';
  }

  @override
  String cloudSync_previewCounts(
    Object added,
    Object modified,
    Object deleted,
  ) {
    return 'Added $added · Changed $modified · Deleted $deleted';
  }

  @override
  String get cloudSync_previewNoChanges => 'There are no changes to apply.';

  @override
  String get cloudSync_confirmMerge => 'Apply changes';

  @override
  String get cloudSync_syncControlsDescription =>
      'Pulling compares the cloud with this device first. If anything here would be overwritten or deleted, you choose what to take.';

  @override
  String get cloudSync_pullReviewTitle => 'Review before pulling';

  @override
  String get cloudSync_pullReviewDescription =>
      'Some content differs between the cloud and this device. Nothing here changes until you choose what to update.';

  @override
  String get cloudSync_reviewOpen => 'Review and choose';

  @override
  String get cloudSync_cancelPull => 'Cancel pull';

  @override
  String get cloudSync_cancelRestore => 'Cancel restore';

  @override
  String get cloudSync_reviewPullTitle => 'Choose what to update';

  @override
  String get cloudSync_reviewRestoreTitle => 'Choose what to restore';

  @override
  String get cloudSync_reviewPullHint =>
      'Checked items take the cloud version. Unchecked items keep this device\'s version. Anything edited here and every deletion starts unchecked.';

  @override
  String get cloudSync_reviewRestoreHint =>
      'Checked items go back to the version in this backup. Unchecked items keep this device\'s version. Changes not pushed yet and every deletion start unchecked.';

  @override
  String get cloudSync_reviewBaseLostHint =>
      'This device\'s sync record was damaged, so it is unclear which side was edited. Changes and deletions are not selected by default. Items you deleted here appear as new; clear the ones you do not want.';

  @override
  String get cloudSync_reviewSearch => 'Search names or content';

  @override
  String get cloudSync_reviewAllKinds => 'All';

  @override
  String cloudSync_reviewSelectedCount(int selected, int total) {
    return '$selected of $total selected';
  }

  @override
  String get cloudSync_reviewRestoreDefaults => 'Reset selection';

  @override
  String get cloudSync_reviewNoMatches => 'No matching items';

  @override
  String get cloudSync_reviewCompare => 'Compare both versions';

  @override
  String get cloudSync_reviewKeepAll => 'Keep this device as it is';

  @override
  String cloudSync_reviewPullCount(int count) {
    return 'Update selected ($count)';
  }

  @override
  String cloudSync_reviewRestoreCount(int count) {
    return 'Restore selected ($count)';
  }

  @override
  String get cloudSync_reviewLocal => 'This device';

  @override
  String get cloudSync_reviewBackup => 'Backup';

  @override
  String get cloudSync_pullUpToDate => 'This device already matches the cloud';

  @override
  String cloudSync_pullApplied(int count) {
    return 'Updated from the cloud: $count';
  }

  @override
  String get cloudSync_restoreUpToDate =>
      'This device already matches this backup';

  @override
  String cloudSync_restoreApplied(int count) {
    return 'Restored: $count';
  }

  @override
  String get cloudSync_reviewKeptAll =>
      'Kept everything on this device as it was';

  @override
  String cloudSync_reviewKeptEdited(int count) {
    return 'Changed on this device while you were choosing, so kept: $count';
  }

  @override
  String get cloudSync_changeOverwrite => 'Overwrite';

  @override
  String get cloudSync_changeDelete => 'Delete';

  @override
  String get cloudSync_changeAdd => 'Add';

  @override
  String get cloudSync_originCloudEdited => 'Updated in the cloud';

  @override
  String get cloudSync_originLocalEdited => 'Changed only on this device';

  @override
  String get cloudSync_originBothEdited => 'Changed on both sides';

  @override
  String get cloudSync_originNeverSynced => 'No earlier sync to compare with';

  @override
  String get cloudSync_originCloudDeleted => 'Deleted in the cloud';

  @override
  String get cloudSync_originOnlyLocal => 'Only on this device';

  @override
  String get cloudSync_originCloudDeletedLocalEdited =>
      'Deleted in the cloud, changed on this device';

  @override
  String get cloudSync_originNotInCloud => 'Not in the cloud';

  @override
  String get cloudSync_originLocalDeleted => 'Deleted on this device';

  @override
  String get cloudSync_originLocalDeletedCloudEdited =>
      'Deleted on this device, updated in the cloud';

  @override
  String get cloudSync_originNotInBackup => 'Not in this backup';

  @override
  String get cloudSync_originUnpushed => 'Has changes not pushed yet';

  @override
  String get cloudSync_valueDiffers => 'Different, but cannot be shown here';

  @override
  String get cloudSync_valueNone => 'None';

  @override
  String get cloudSync_valuePresent => 'Present';

  @override
  String get cloudSync_valueYes => 'Yes';

  @override
  String get cloudSync_valueNo => 'No';

  @override
  String get cloudSync_valueOn => 'On';

  @override
  String get cloudSync_valueOff => 'Off';

  @override
  String get cloudSync_categoryTagLibrary => 'Tag library';

  @override
  String get cloudSync_categoryTagFavorites => 'Favorite tags';

  @override
  String get cloudSync_categoryTagTemplates => 'Tag templates';

  @override
  String get cloudSync_categoryAssistants => 'Assistant and agent';

  @override
  String get cloudSync_itemUntitled => 'Untitled';

  @override
  String cloudSync_itemCategory(String name) {
    return 'Category: $name';
  }

  @override
  String cloudSync_itemFixedTagLink(String names) {
    return 'Link: $names';
  }

  @override
  String get cloudSync_itemSelectedPreset => 'Preset in use';

  @override
  String get cloudSync_itemAssistantRules => 'Prompt Assistant rules';

  @override
  String get cloudSync_itemCodexAccess => 'Codex rating settings';

  @override
  String get cloudSync_itemCodexFilters => 'Codex browsing filters';

  @override
  String get cloudSync_itemOrder => 'Order';

  @override
  String get cloudSync_itemTheme => 'Theme';

  @override
  String get cloudSync_itemGenerationDefaults => 'Generation parameters';

  @override
  String get cloudSync_itemPromptEditing => 'Prompt editing';

  @override
  String get cloudSync_itemTagLibraryView => 'Tag library view';

  @override
  String get cloudSync_itemWatermark => 'Watermark';

  @override
  String get cloudSync_itemTagData => 'Tag data updates';

  @override
  String get cloudSync_itemOther => 'Other content';

  @override
  String get cloudSync_fieldName => 'Name';

  @override
  String get cloudSync_fieldContent => 'Content';

  @override
  String get cloudSync_fieldDescription => 'Description';

  @override
  String get cloudSync_fieldNotes => 'Notes';

  @override
  String get cloudSync_fieldTags => 'Tags';

  @override
  String get cloudSync_fieldCategory => 'Category';

  @override
  String get cloudSync_fieldFavorite => 'Favorite';

  @override
  String get cloudSync_fieldPreview => 'Thumbnail';

  @override
  String get cloudSync_fieldWeight => 'Weight';

  @override
  String get cloudSync_fieldPosition => 'Position';

  @override
  String get cloudSync_fieldEnabled => 'Enabled';

  @override
  String get cloudSync_fieldType => 'Type';

  @override
  String get cloudSync_fieldStrength => 'Strength';

  @override
  String get cloudSync_fieldFidelity => 'Fidelity';

  @override
  String get cloudSync_fieldImageCount => 'Images';

  @override
  String get cloudSync_fieldCover => 'Cover';

  @override
  String get cloudSync_fieldFile => 'File';

  @override
  String get cloudSync_fieldRules => 'Rules';

  @override
  String get cloudSync_fieldOther => 'Other details';

  @override
  String get cloudSync_ffdkjIntentTitle => 'Dictionary setting found';

  @override
  String get cloudSync_ffdkjIntentDescription =>
      'Another device has the ffdkj Chinese dictionary installed. The dictionary file is not transferred through cloud backup.';

  @override
  String get cloudSync_ffdkjInstallWarning =>
      'Download and install the Chinese dictionary from the official ffdkj source?';

  @override
  String get cloudSync_clearInstallIntent => 'Not now and clear reminder';

  @override
  String get cloudSync_deleteRemoteNamespace => 'Delete cloud backup';

  @override
  String get cloudSync_deleteRemoteNamespaceDescription =>
      'Deletes every backup Aaalice saved to this service without deleting data on this device.';

  @override
  String get cloudSync_deleteRemoteConfirm =>
      'Delete all cloud backups? Data on this device will be kept.';

  @override
  String get cloudSync_disconnect => 'Disconnect';

  @override
  String get cloudSync_disconnectDescription =>
      'Removes the saved storage connection from this device while keeping existing cloud backups.';

  @override
  String get cloudSync_disconnectConfirm =>
      'Disconnect this device? Existing cloud backups will be kept.';

  @override
  String get cloudSync_confirm => 'Confirm';

  @override
  String get cloudSync_conflictCenter => 'Some content differs';

  @override
  String get cloudSync_conflictDescription =>
      'The same content was changed on this device and in the cloud. Choose which version to keep.';

  @override
  String get cloudSync_needsConflictResolution => 'Choose what to keep';

  @override
  String get cloudSync_deferredConflictWarning =>
      'Some content still needs a choice before you can continue.';

  @override
  String get cloudSync_applyAll => 'Choose for all:';

  @override
  String get cloudSync_base => 'Last saved';

  @override
  String get cloudSync_local => 'This device';

  @override
  String get cloudSync_remote => 'Cloud';

  @override
  String get cloudSync_chooseLocal => 'Keep this device\'s version';

  @override
  String get cloudSync_chooseRemote => 'Keep cloud version';

  @override
  String get cloudSync_keepBoth => 'Keep both';

  @override
  String get cloudSync_largeBinaryKeepBothDefault =>
      'Large files keep both versions by default to prevent data loss.';

  @override
  String get settings_agent => 'Agent';

  @override
  String get agentSettings_subtitle =>
      'Manage the chat model, tool permissions, web access, system prompt, and Skills.';

  @override
  String get agentSettings_readingAppearance => 'Reading and density';

  @override
  String get agentSettings_readingTextSize => 'Reading text size';

  @override
  String get agentSettings_readingTextSizeDescription =>
      'Applies only to Agent panels and combines with the global text scale.';

  @override
  String get agentSettings_density => 'Interface density';

  @override
  String get agentSettings_densityDescription =>
      'Comfortable preserves touch targets and spacing; compact fits more on desktop.';

  @override
  String get agentSettings_densityComfortable => 'Comfortable';

  @override
  String get agentSettings_densityCompact => 'Compact';

  @override
  String get agentSettings_chatPlacement => 'Chat placement';

  @override
  String get agentSettings_chatPlacementDescription =>
      'Applies to wide windows only; narrow screens keep the full-screen chat.';

  @override
  String get agentSettings_dockLayout => 'Right panel layout';

  @override
  String get agentSettings_dockLayoutDescription =>
      'Switch shows either chat or history in the right panel; split layouts show both at once.';

  @override
  String get agentSettings_dockExclusive => 'Switch';

  @override
  String get agentSettings_dockStacked => 'Stacked';

  @override
  String get agentSettings_dockSideBySide => 'Side by side';

  @override
  String get agentSettings_floatingWindow => 'Show chat in a floating window';

  @override
  String get agentSettings_floatingWindowDescription =>
      'The floating window stays on every page and can be moved and resized; the right panel then shows only history.';

  @override
  String get agentSettings_chatModel => 'Chat model';

  @override
  String get agentSettings_providerModel => 'Provider / model';

  @override
  String get agentSettings_modelManagedInIntegrations =>
      'Providers, API keys, and models are managed in Integrations > Model services.';

  @override
  String get agentSettings_manageProviders => 'Manage providers';

  @override
  String get agentSettings_noModel =>
      'No chat model is available. Add a provider and its models in Integrations > Model services first.';

  @override
  String get agentSettings_pendingMatch => 'pending match';

  @override
  String get agentSettings_contextWindow => 'Context window (tokens)';

  @override
  String agentSettings_contextWindowKnown(String value) {
    return 'Leave empty to use the built-in value $value. Override it when a relay or custom deployment exposes a different window.';
  }

  @override
  String get agentSettings_contextWindowUnknown =>
      'This model is not in the built-in catalog, so its window cannot be detected. Without a value, context usage stays hidden and compaction is unavailable.';

  @override
  String get agentSettings_contextWindowUnknownHint => 'e.g. 128000';

  @override
  String get agentSettings_contextWindowReset => 'Restore the built-in value';

  @override
  String get agentSettings_contextWindowInvalid =>
      'Enter a whole number between 1 and 20000000';

  @override
  String get agentSettings_toolPermission => 'Tool permissions';

  @override
  String get agentSettings_permissionSafe => 'Safe';

  @override
  String get agentSettings_permissionSafeDescription =>
      'Run read-only and low-risk operations only, without sensitive-action prompts.';

  @override
  String get agentSettings_permissionAsk => 'Ask before sensitive actions';

  @override
  String get agentSettings_permissionAskDescription =>
      'Default. Ask before writing files, generating images, or other sensitive actions.';

  @override
  String get agentSettings_permissionFull => 'Full access';

  @override
  String get agentSettings_permissionFullDescription =>
      'Allow direct tool use and files outside the workspace; deleting saved data or spending Anlas still asks first. Use only for trusted tasks.';

  @override
  String get agentSettings_permissionAutopilot => 'Autopilot';

  @override
  String get agentSettings_permissionAutopilotDescription =>
      'Everything in Full access, plus generations and other Anlas spending run directly. Only a single request reaching the Protection Mode high-cost threshold, or deleting saved data, still asks first. For unattended batch work.';

  @override
  String get agentSettings_autopilotConfirmTitle => 'Turn on Autopilot?';

  @override
  String agentSettings_autopilotConfirmThreshold(Object threshold) {
    return 'Generations, inpainting, queue runs and other Anlas spending will run without asking each time. A single request estimated at $threshold Anlas or more (the Protection Mode high-cost threshold) still asks first, and so does deleting saved data.';
  }

  @override
  String get agentSettings_autopilotConfirmUnlimited =>
      'Generations, inpainting, queue runs and other Anlas spending will run without asking each time. The Protection Mode high-cost warning is off, so any amount is spent directly; deleting saved data still asks first.';

  @override
  String get agentSettings_autopilotConfirmAction => 'Turn on';

  @override
  String get agentSettings_webPreference => 'Web preference';

  @override
  String get agentSettings_webEnabled => 'Allow the Agent to use Web tools';

  @override
  String get agentSettings_webDescription =>
      'When enabled, the model can search and read public pages. Turning it off removes Web tools at runtime.';

  @override
  String get agentSettings_systemPrompt => 'System prompt';

  @override
  String get agentSettings_edit => 'Edit';

  @override
  String get agentSettings_previewFinalPrompt => 'Preview final prompt';

  @override
  String get agentSettings_systemPromptDescription =>
      'Describe your preferences in plain language; no placeholders are needed. The app adds the working directory, web availability, Skills, and execution rules automatically. Preview the complete prompt before saving.';

  @override
  String get agentSettings_promptModeAppend => 'Add instructions';

  @override
  String get agentSettings_promptModeAppendDescription =>
      'Recommended: keep the built-in prompt body and add your preferences. Leave empty to use the built-in body.';

  @override
  String get agentSettings_promptModeOverride => 'Replace body';

  @override
  String get agentSettings_promptModeOverrideDescription =>
      'Replace the built-in body below to customize the role, workflow, and response style. The working directory, Skills, and app execution rules are still added automatically; structured tool definitions are sent as usual.';

  @override
  String get agentSettings_systemPromptHint =>
      'For example: lead with a concise conclusion; explain impact before editing prompts.';

  @override
  String get agentSettings_restoreDefault => 'Restore default';

  @override
  String get agentSettings_promptSaved => 'System prompt saved';

  @override
  String get agentSettings_discardPromptTitle =>
      'Discard the unsaved system prompt?';

  @override
  String get agentSettings_discardPromptBody =>
      'Leaving this section will lose unsaved changes.';

  @override
  String get agentSettings_keepEditing => 'Keep editing';

  @override
  String get agentSettings_discardChanges => 'Discard changes';

  @override
  String get agentSettings_importProfile => 'Import profile';

  @override
  String get agentSettings_exportProfile => 'Export profile';

  @override
  String get agentSettings_profilePrivacy =>
      'This file contains no API key, token, chat history, or local path.';

  @override
  String get agentSettings_profilePending =>
      'Missing models or Skills are not shown as available. Preferences remain pending until they are installed.';

  @override
  String get agentSettings_reloadSkills => 'Rescan';

  @override
  String get agentSettings_importSkills => 'Import from ZIP';

  @override
  String get agentSettings_exportSkills => 'Export selected Skills';

  @override
  String get agentSettings_searchSkills => 'Search names or descriptions';

  @override
  String get agentSettings_filterAll => 'All';

  @override
  String get agentSettings_filterEnabled => 'Enabled';

  @override
  String get agentSettings_filterDisabled => 'Disabled';

  @override
  String agentSettings_skillEnabledCount(int enabled, int total) {
    return 'Enabled $enabled/$total';
  }

  @override
  String get agentSettings_diagnostics => 'Diagnostics';

  @override
  String get agentSettings_noMatchingSkill => 'No matching Skill';

  @override
  String get agentSettings_noDiagnostics => 'No diagnostic issues';

  @override
  String get agentSettings_skillExplicitOnly =>
      'This Skill can only be invoked explicitly by the user and is hidden from the model-visible list';

  @override
  String get agentSettings_exportPrivacy =>
      'Only selected Skills are exported. .env, keys, tokens, Git data, and dependency folders are excluded.';

  @override
  String get agentSettings_continueExport => 'Continue export';

  @override
  String get agentSettings_install => 'Install';

  @override
  String get agentSettings_apply => 'Apply';

  @override
  String agentSettings_operationFailed(String error) {
    return 'Operation failed: $error';
  }

  @override
  String get agentSettings_skillsTitle => 'Skills';

  @override
  String get agentSettings_skillsSourceHint =>
      'Skills in the current image project are enabled automatically. Pi user and user-global Skills are used only after you enable them.';

  @override
  String get agentSettings_skillTransfer => 'Import or export';

  @override
  String get agentSettings_skillsRescanned => 'Skills rescanned';

  @override
  String agentSettings_skillScanFailed(String error) {
    return 'Rescan failed: $error';
  }

  @override
  String get agentSettings_exportSkillsTitle => 'Export Skills';

  @override
  String get agentSettings_skillsExported => 'Skills exported';

  @override
  String get agentSettings_skillZipReadFailed => 'Couldn\'t read the ZIP file';

  @override
  String get agentSettings_confirmSkillsImport => 'Confirm Skill import';

  @override
  String agentSettings_skillArchiveStats(int files, int bytes) {
    return '$files files · $bytes bytes';
  }

  @override
  String get agentSettings_skillConflictReplace =>
      'A Skill with this name exists. Select it to replace.';

  @override
  String get agentSettings_skillConflictUnsafe =>
      'The target is a file, link, or special entity and cannot be replaced.';

  @override
  String get agentSettings_skillsInstalled => 'Skills installed';

  @override
  String agentSettings_skillShadowed(String name) {
    return '$name is shadowed by a higher-priority source';
  }

  @override
  String agentSettings_preferredSource(String source) {
    return 'Preferred source: $source';
  }

  @override
  String get agentSettings_sourceWorkspace => 'Current image project';

  @override
  String get agentSettings_sourcePiUser => 'Pi user';

  @override
  String get agentSettings_sourceCommonUser => 'User-global';

  @override
  String get agentSettings_exportProfileTitle => 'Export Agent profile';

  @override
  String get agentSettings_profileExported => 'Agent profile exported';

  @override
  String get agentSettings_profileReadFailed =>
      'Couldn\'t read the profile file';

  @override
  String get agentSettings_confirmProfileImport =>
      'Confirm Agent profile import';

  @override
  String get agentSettings_profileNoChanges =>
      'The current settings will not change';

  @override
  String agentSettings_profileChanges(String changes) {
    return 'Changes: $changes';
  }

  @override
  String get agentSettings_listSeparator => ', ';

  @override
  String get agentSettings_pendingPreferences => 'Pending preferences';

  @override
  String agentSettings_missingModel(String model) {
    return 'Model not currently available: $model';
  }

  @override
  String agentSettings_missingSkill(String skill) {
    return 'Skill not currently available: $skill';
  }

  @override
  String get agentSettings_profileImported => 'Agent profile imported';

  @override
  String get settings_derivativeSubtitle =>
      'Create redacted or watermarked copies locally without changing the original. Both can be used on the same copy.';

  @override
  String get settings_derivativeEnable => 'Enable watermark & redaction tools';

  @override
  String get settings_derivativeEnableHint =>
      'Shows the entry in image menus, the detail view, and multi-select actions.';

  @override
  String get settings_derivativeAddWatermark => 'Add the watermark by default';

  @override
  String get settings_derivativeAddWatermarkHint =>
      'Opens the editor with the saved watermark already on. You can still turn it off for a copy.';

  @override
  String get settings_derivativePickImages => 'Choose images to process…';

  @override
  String get settings_derivativeEditDefaults => 'Edit default style';

  @override
  String get settings_derivativeConfigMigrated =>
      'Older watermark or redaction settings were upgraded. Save to confirm the current default style.';

  @override
  String get settings_derivativeConfigCorrupted =>
      'The watermark or redaction settings could not be read. Safe defaults are shown; save to replace the damaged data.';

  @override
  String get derivative_preserveMetadata => 'Keep metadata in copies';

  @override
  String get derivative_preserveMetadataHint =>
      'Off removes PNG text, EXIF, NovelAI stealth data, prompts, and seeds. On safely writes supported source metadata into the new PNG.';

  @override
  String get settings_watermarkLayoutByOrientation =>
      'Remember layouts by image orientation';

  @override
  String get settings_watermarkLayoutByOrientationHint =>
      'Share text and style, but keep separate portrait, square, and landscape placement.';

  @override
  String get derivative_action => 'Watermark & redact…';

  @override
  String get derivative_actionDownload => 'Download, then watermark or redact…';

  @override
  String get derivative_editorTitle => 'Watermark & redaction';

  @override
  String get derivative_toolMosaic => 'Redaction';

  @override
  String get derivative_toolWatermark => 'Watermark';

  @override
  String get derivative_addWatermark => 'Add watermark';

  @override
  String get derivative_addWatermarkHint =>
      'When off, copies carry no watermark. The watermark style you set up is kept.';

  @override
  String get derivative_skipWatermark => 'No watermark on this image';

  @override
  String get derivative_applyRegionsToAll => 'Use these regions on every image';

  @override
  String get derivative_sharedStyleHint =>
      'All images share this style. Regions and “No watermark” are set per image.';

  @override
  String derivative_imagePosition(int current, int total) {
    return 'Image $current of $total';
  }

  @override
  String get derivative_output => 'Output';

  @override
  String get watermark_textLayer => 'Text';

  @override
  String get watermark_logoLayer => 'Logo';

  @override
  String get watermark_enableLayer => 'Show layer';

  @override
  String get watermark_text => 'Watermark text';

  @override
  String get watermark_alignment => 'Text alignment';

  @override
  String get editor_colorHex => 'Hex color value';

  @override
  String get editor_colorSaturationBrightness =>
      'Color saturation and brightness';

  @override
  String get editor_colorHue => 'Color hue';

  @override
  String get watermark_alignLeft => 'Align left';

  @override
  String get watermark_alignCenter => 'Align center';

  @override
  String get watermark_alignRight => 'Align right';

  @override
  String get watermark_font => 'Font';

  @override
  String get watermark_color => 'Text color';

  @override
  String get watermark_chooseLogo => 'Choose logo';

  @override
  String get watermark_replaceLogo => 'Replace logo';

  @override
  String get watermark_logoMissing =>
      'The saved logo is missing. Choose it again before saving.';

  @override
  String get watermark_logoImportFailed =>
      'The logo could not be imported. Choose a valid, static PNG, JPEG, or WebP image within the supported size.';

  @override
  String get watermark_opacity => 'Opacity';

  @override
  String get watermark_size => 'Size';

  @override
  String get watermark_letterSpacing => 'Letter spacing';

  @override
  String get watermark_stroke => 'Outline';

  @override
  String get watermark_shadow => 'Soft shadow';

  @override
  String get watermark_margin => 'Edge margin';

  @override
  String get watermark_anchor => 'Anchor';

  @override
  String get watermark_anchorTopLeft => 'Top left';

  @override
  String get watermark_anchorTopCenter => 'Top center';

  @override
  String get watermark_anchorTopRight => 'Top right';

  @override
  String get watermark_anchorCenterLeft => 'Center left';

  @override
  String get watermark_anchorCenter => 'Center';

  @override
  String get watermark_anchorCenterRight => 'Center right';

  @override
  String get watermark_anchorBottomLeft => 'Bottom left';

  @override
  String get watermark_anchorBottomCenter => 'Bottom center';

  @override
  String get watermark_anchorBottomRight => 'Bottom right';

  @override
  String get watermark_layerArrangement => 'Layer arrangement';

  @override
  String get watermark_arrangementIndependent => 'Independent';

  @override
  String get watermark_arrangementHorizontal => 'Group horizontally';

  @override
  String get watermark_arrangementVertical => 'Group vertically';

  @override
  String get watermark_zOrder => 'Bring selected layer forward';

  @override
  String get watermark_ratioOriginal => 'Original';

  @override
  String get watermark_ratioPortrait => 'Portrait';

  @override
  String get watermark_ratioSquare => 'Square';

  @override
  String get watermark_ratioLandscape => 'Landscape';

  @override
  String get watermark_layoutUniversal => 'Universal layout';

  @override
  String get watermark_content => 'Watermark content';

  @override
  String get watermark_placement => 'Size & position';

  @override
  String get watermark_layoutPortrait => 'Portrait layout';

  @override
  String get watermark_layoutSquare => 'Square layout';

  @override
  String get watermark_layoutLandscape => 'Landscape layout';

  @override
  String get derivative_saveDefaults => 'Set as default';

  @override
  String get derivative_defaultsSaved => 'Default style updated';

  @override
  String get derivative_saveCopy => 'Save copy';

  @override
  String derivative_saveCopies(int count) {
    return 'Save $count copies';
  }

  @override
  String get derivative_nothingToSave =>
      'Nothing to save yet. Draw a redaction region or turn on the watermark first.';

  @override
  String get derivative_previewFailed =>
      'The redaction preview could not be created.';

  @override
  String get derivative_copyTitle => 'This image is already a processed copy';

  @override
  String derivative_copyContent(String applied) {
    return 'It already has: $applied. Continuing adds to this copy. Starting over from the original means redacting and watermarking again.';
  }

  @override
  String get derivative_originalMissing =>
      'The linked original is no longer in its original location, so you need to choose it again to start over.';

  @override
  String get derivative_redoFromOriginal => 'Start over from original';

  @override
  String get derivative_continueOnCopy => 'Continue on this copy';

  @override
  String derivative_unredactedTitle(int count) {
    return '$count images have no redaction';
  }

  @override
  String derivative_unredactedWatermarked(int count) {
    return '$count of them will only get the watermark.';
  }

  @override
  String derivative_unredactedSkipped(int count) {
    return '$count of them have nothing applied and will be skipped.';
  }

  @override
  String get derivative_saveAnyway => 'Save anyway';

  @override
  String get derivative_watermarkUnavailable => 'The watermark isn\'t ready';

  @override
  String get derivative_saveRedactionOnly => 'Save redaction only';

  @override
  String get derivative_saved => 'Copy saved';

  @override
  String get derivative_openCopy => 'Open';

  @override
  String get watermark_noLayer => 'Enable text or logo before saving.';

  @override
  String get derivative_failed =>
      'Could not create the copy. Check the image and try again.';

  @override
  String get derivative_systemGalleryFailed =>
      'The copy was saved in Aaalice, but could not be added to the system gallery.';

  @override
  String get derivative_galleryIndexFailed =>
      'The copy was saved, but the gallery could not refresh. Reopen the gallery to retry.';

  @override
  String get derivative_chooseOriginal => 'Choose original image';

  @override
  String get watermark_dragHint =>
      'Drag the selected layer. Arrow keys move precisely; hold Shift for larger steps.';

  @override
  String get derivative_moveLeft => 'Move left';

  @override
  String get derivative_moveRight => 'Move right';

  @override
  String get derivative_moveUp => 'Move up';

  @override
  String get derivative_moveDown => 'Move down';

  @override
  String get derivative_sourceLoadFailed =>
      'This image could not be opened. Check that it is a valid, static PNG, JPEG, WebP, or BMP image, then try again.';

  @override
  String get watermark_autoPlacement => 'Auto placement';

  @override
  String get watermark_autoPlacementHint =>
      'The anchor you set is preferred; when another corner is clearly cleaner, the whole watermark is mirrored there.';

  @override
  String get watermark_autoPlacementKept =>
      'Auto placement: kept at the preferred position';

  @override
  String get watermark_autoPlacementMirroredHorizontal =>
      'Auto placement: mirrored left to right';

  @override
  String get watermark_autoPlacementMirroredVertical =>
      'Auto placement: mirrored top to bottom';

  @override
  String get watermark_autoPlacementMirroredBoth =>
      'Auto placement: moved to the opposite corner';

  @override
  String get watermark_autoAnalyzing => 'Analyzing image…';

  @override
  String get watermark_autoAnalysisFailed =>
      'The image could not be analyzed, so the preview shows no automatic adjustments. Saving analyzes it again.';

  @override
  String get watermark_autoTone => 'Auto grayscale';

  @override
  String get watermark_autoToneTextHint =>
      'Picks a gray from the background under the text; the outline and shadow take the opposite side.';

  @override
  String get watermark_autoToneLogoHint =>
      'Converts the logo to a gray matched to the background beneath it, keeping the logo’s own shading.';

  @override
  String get watermark_toneContrast => 'Tone difference';

  @override
  String get watermark_colorFromAutoTone => 'Color is set by auto grayscale';

  @override
  String get promptAssistant_responseTimeoutTitle => 'Response wait timeout';

  @override
  String get promptAssistant_responseTimeoutDescription =>
      'Shared by reverse prompting, optimization, translation, character replacement, and custom rewriting. Defaults to 5 minutes; increase it for slower models. You can still cancel at any time. Connection timeouts and agent chat are unchanged.';

  @override
  String get tagMode_label => 'Tag mode';

  @override
  String get tagMode_enter => 'Switch to tag mode';

  @override
  String get tagMode_exit => 'Switch to text mode';

  @override
  String get tagMode_add => 'Add tags…';

  @override
  String get tagMode_missingTranslation => 'No translation';

  @override
  String get tagMode_translationFailed => 'Translation failed · retry';

  @override
  String get tagMode_loadingTranslation => 'Looking up translation…';

  @override
  String get tagMode_invalidSyntax =>
      'Incomplete prompt syntax; finish editing before moving or adjusting weights';

  @override
  String get tagMode_enable => 'Enable';

  @override
  String get tagMode_deleteTags => 'Delete tags';

  @override
  String get tagMode_disable => 'Disable';

  @override
  String get tagMode_cut => 'Cut';

  @override
  String get tagMode_movePrevious => 'Move backward';

  @override
  String get tagMode_moveNext => 'Move forward';

  @override
  String get tagMode_moveFirst => 'Move to start';

  @override
  String get tagMode_moveLast => 'Move to end';

  @override
  String get tagMode_copyEffective => 'Copy effective prompt';

  @override
  String get tagMode_weight => 'Weight';

  @override
  String get tagMode_mixedWeights => 'Mixed';

  @override
  String get tagMode_dictionaryMissing =>
      'Chinese translations require the local dictionary. Tags can still be edited.';

  @override
  String get tagMode_dictionaryAction => 'Open dictionary settings';

  @override
  String get tagMode_group => 'Prompt group';

  @override
  String get tagMode_drag => 'Long press and drag to reorder';

  @override
  String get settings_mosaicRememberStyle =>
      'Remember the last redaction style';

  @override
  String get settings_mosaicRememberStyleHint =>
      'Automatically reuse the most recently saved effect settings.';

  @override
  String get derivative_defaultsTitle => 'Default watermark & redaction style';

  @override
  String get derivative_sourceMissing => 'Image file not found';

  @override
  String get derivative_sourceMissingHint =>
      'The file is no longer in its original location. You can choose the image again to continue.';

  @override
  String get mosaic_drawTool => 'Mask drawing tool';

  @override
  String get mosaic_shapeRectangle => 'Rectangle';

  @override
  String get mosaic_shapeEllipse => 'Ellipse';

  @override
  String get mosaic_shapeBrush => 'Brush';

  @override
  String get mosaic_drawHint =>
      'Drag on an empty part of the preview to draw. Drag a region to move it; use corner handles to resize.';

  @override
  String get mosaic_addRegion => 'Add region';

  @override
  String get mosaic_fullImage => 'Whole image';

  @override
  String get mosaic_clearAll => 'Clear all';

  @override
  String get mosaic_effect => 'Redaction effect';

  @override
  String get mosaic_effectPixelate => 'Pixelate';

  @override
  String get mosaic_effectBlur => 'Blur';

  @override
  String get mosaic_effectSolid => 'Solid cover';

  @override
  String get mosaic_pixelSize => 'Pixel block size';

  @override
  String get mosaic_blurStrength => 'Blur strength';

  @override
  String get mosaic_opacity => 'Effect opacity';

  @override
  String get mosaic_color => 'Cover color';

  @override
  String get mosaic_cornerRadius => 'Corner radius';

  @override
  String get mosaic_brushSize => 'Brush size';

  @override
  String get mosaic_invertMask => 'Redact outside regions';

  @override
  String get mosaic_invertMaskHint =>
      'Inverts the mask: selected regions remain visible and everything outside is redacted.';

  @override
  String get mosaic_showLabels => 'Show region numbers';

  @override
  String get mosaic_regions => 'Regions';

  @override
  String get mosaic_selectedRegion => 'Selected region';

  @override
  String get mosaic_noRegions =>
      'No regions yet. Drag on the preview or add one with the buttons above.';

  @override
  String get mosaic_regionEnabled => 'Region enabled';

  @override
  String get mosaic_regionLocked => 'Lock region';

  @override
  String get mosaic_positionX => 'Horizontal position';

  @override
  String get mosaic_positionY => 'Vertical position';

  @override
  String get mosaic_width => 'Width';

  @override
  String get mosaic_height => 'Height';

  @override
  String get mosaic_duplicate => 'Duplicate';

  @override
  String get mosaic_delete => 'Delete region';

  @override
  String get mosaic_keyboardHint =>
      'Keyboard: arrows move, Shift+arrows move faster, Delete removes, Ctrl+D duplicates, Ctrl+Z/Y undo/redo.';

  @override
  String get mosaic_canvasHint =>
      'Draw on empty space. Select, move, resize, lock, duplicate, or disable any region.';

  @override
  String get derivative_saving => 'Saving…';

  @override
  String get imageBatch_title => 'Batch processing';

  @override
  String get imageBatch_upscaleTitle => 'Batch upscale';

  @override
  String get imageBatch_enhanceTitle => 'Batch DLSSNR image enhancement';

  @override
  String get imageBatch_watermarkTitle => 'Batch watermark & redaction';

  @override
  String get imageBatch_toolsMenu => 'Process images';

  @override
  String get imageBatch_output =>
      'Results are saved to your Local Library as new files. The originals stay untouched.';

  @override
  String get imageBatch_outputWithHistory =>
      'Results are saved to your Local Library as new files and added to the history. The originals stay untouched.';

  @override
  String imageBatch_leftOutOfHistory(int count) {
    return 'Not added to the history: $count. They are only in your Local Library. If the history is full, save its oldest image first.';
  }

  @override
  String imageBatch_cost(int cost) {
    return 'Estimated cost: $cost Anlas';
  }

  @override
  String get imageBatch_costFree => 'Free with Opus, no Anlas needed';

  @override
  String get imageBatch_costCalculating => 'Calculating the cost…';

  @override
  String imageBatch_skippedSources(int count) {
    return '$count images can’t be read or exceed NovelAI’s size limit for upscaling, so they will be skipped.';
  }

  @override
  String get imageBatch_oneByOneNotice =>
      'NovelAI requires a person to start every request, so each click upscales one image.';

  @override
  String get imageBatch_allowContinuous => 'Allow continuous requests…';

  @override
  String get imageBatch_continuousNotice =>
      'Continuous requests are allowed, so images are sent one after another. Any error stops the batch, and nothing is resent automatically.';

  @override
  String imageBatch_start(int count) {
    return 'Process $count images';
  }

  @override
  String get imageBatch_startFirst => 'Upscale the first image';

  @override
  String get imageBatch_next => 'Upscale the next image';

  @override
  String get imageBatch_stop => 'Stop';

  @override
  String get imageBatch_stopping => 'Stopping…';

  @override
  String get imageBatch_stoppingAfterCurrent =>
      'The request is already sent. Stopping after this image…';

  @override
  String imageBatch_progress(int done, int total) {
    return '$done of $total done';
  }

  @override
  String imageBatch_failedCount(int count) {
    return '$count failed';
  }

  @override
  String imageBatch_remainingCount(int count) {
    return '$count not processed yet';
  }

  @override
  String get imageBatch_closeHint =>
      'You can close this panel and it keeps running. Come back any time from “Batch processing” in the navigation.';

  @override
  String imageBatch_continueRemaining(int count) {
    return 'Continue with $count remaining';
  }

  @override
  String imageBatch_retryFailed(int count) {
    return 'Retry $count failed';
  }

  @override
  String get imageBatch_discardRest => 'Discard the rest';

  @override
  String get imageBatch_statusPending => 'Waiting';

  @override
  String get imageBatch_statusRunning => 'Processing…';

  @override
  String imageBatch_statusSaved(int width, int height) {
    return 'Saved · $width × $height';
  }

  @override
  String imageBatch_waitingForInterval(int seconds) {
    return 'Waiting ${seconds}s for the generation interval';
  }

  @override
  String imageBatch_finishedToast(String title, int count) {
    return '$title: $count images saved to your Local Library';
  }

  @override
  String imageBatch_pausedToast(String title, int done, int total) {
    return '$title: $done of $total done. Open “Batch processing” to check or continue.';
  }

  @override
  String get imageBatch_alreadyRunning =>
      'A batch is already in progress. Finish or stop it before starting another.';

  @override
  String get imageBatch_unsavedResults =>
      'The previous batch still has results that were not saved. Retry saving them, or choose “Discard the rest”.';

  @override
  String get imageBatch_saveFailed =>
      'The result could not be written to the library. Retrying only saves it again, without reprocessing.';

  @override
  String get imageBatch_sourceUnreadable => 'This image file could not be read';

  @override
  String get imageBatch_sourceTooLarge =>
      'Exceeds NovelAI’s size limit for upscaling';

  @override
  String get imageBatch_noResult => 'No upscaled image was returned';

  @override
  String get promptAssistant_concurrencyMode => 'Concurrency mode';

  @override
  String get promptAssistant_concurrencyAuto => 'Automatic';

  @override
  String get promptAssistant_concurrencyManual => 'Manual';

  @override
  String get promptAssistant_concurrencyCount => 'Maximum concurrent requests';

  @override
  String get promptAssistant_concurrencyInvalid => 'Enter a positive integer';

  @override
  String get promptAssistant_concurrencyAutoDescription =>
      'Starts with 5 concurrent requests and adapts to responses. All prompt assistant tasks using this provider share the limit.';

  @override
  String get promptAssistant_thinkingLevel => 'Thinking level';

  @override
  String get promptAssistant_thinkingDefault => 'Model default';

  @override
  String get promptAssistant_configureReasoning => 'Configure reasoning';

  @override
  String get promptAssistant_reasoningFormat => 'Reasoning format';

  @override
  String get promptAssistant_reasoningLevelFormat => 'Level';

  @override
  String get promptAssistant_reasoningBudgetFormat => 'Token budget';

  @override
  String get promptAssistant_reasoningAdaptiveFormat => 'Adaptive';

  @override
  String get promptAssistant_reasoningRejectedHint =>
      'Switch back to Model default and retry.';

  @override
  String get promptAssistant_thinkingUnavailable =>
      'No adjustable thinking levels identified. Uses the model default.';

  @override
  String get promptAssistant_thinkingReset =>
      'The saved level is unavailable for this model. Uses the model default.';

  @override
  String get promptAssistant_thinkingEnabled => 'On';

  @override
  String get userQuestion_title => 'Answer questions';

  @override
  String get userQuestion_waiting => 'Waiting for answers';

  @override
  String userQuestion_progress(int current, int total) {
    return 'Question $current / $total';
  }

  @override
  String get userQuestion_review => 'Review your answers';

  @override
  String get userQuestion_previous => 'Previous question';

  @override
  String get userQuestion_next => 'Next';

  @override
  String get userQuestion_submit => 'Submit answers';

  @override
  String get userQuestion_custom => 'Custom';

  @override
  String get userQuestion_customDescription =>
      'Enter your own direction or requirements';

  @override
  String get userQuestion_recommended => 'Recommended';

  @override
  String userQuestion_timeout(String time) {
    return 'In $time, all recommended options will be submitted automatically.';
  }

  @override
  String get userQuestion_notification =>
      'The agent needs your answers. Open the conversation to respond.';

  @override
  String get userQuestion_notificationUnavailable =>
      'Question notifications are unavailable. Check system notification permissions.';

  @override
  String agentTool_resultCount(String kind, int count) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'results': 'Returned $count results',
      'sites': 'From $count sites',
      'read': 'Read $count characters',
      'displayed': 'Displayed $count images',
      'inspected': 'Inspected $count images',
      'pendingPreview': 'Returned $count pending tasks',
      'failedPreview': 'Returned $count failed tasks',
      'prepared': 'Prepared $count tasks; awaiting confirmation',
      'retried': 'Requeued $count tasks',
      'updatedText': 'Updated text: $count characters',
      'tags': 'Returned $count tags',
      'entries': 'Returned $count entries',
      'categories': 'Returned $count categories',
      'sources': 'Returned $count sources',
      'images': 'Returned $count images',
      'characters': 'Returned $count characters',
      'skills': 'Loaded $count skills',
      'diagnostics': 'Returned $count diagnostics',
      'other': 'Returned $count items',
    });
    return '$_temp0';
  }

  @override
  String get agentTool_resultTruncated => 'Content truncated';

  @override
  String get dlss_activate => 'Use this version';

  @override
  String get dlss_automatic => 'Enhance after generation';

  @override
  String get dlss_automaticHint =>
      'Off by default. Enhance completed images before history and automatic saving.';

  @override
  String get dlss_color => 'NR color contribution';

  @override
  String get dlss_current => 'Active';

  @override
  String get dlss_openPage => 'Open DLSSNR';

  @override
  String get dlss_description =>
      'Enhance images locally and manage runtimes and defaults.';

  @override
  String get dlss_detail => 'Output blend';

  @override
  String get dlss_enabled => 'Enable DLSS enhancement';

  @override
  String get dlss_failed =>
      'DLSS enhancement failed; the original was retained';

  @override
  String get dlss_install => 'Install and activate';

  @override
  String get dlss_installed => 'Installed versions';

  @override
  String get dlss_intensity => 'NR intensity';

  @override
  String get dlss_latest => 'Latest stable';

  @override
  String get dlss_noReleases =>
      'No installable releases. Refresh the version list.';

  @override
  String get dlss_notInstalled => 'Not installed';

  @override
  String get dlss_original => 'Original';

  @override
  String get dlss_prerelease => 'Prerelease';

  @override
  String get dlss_previewHint =>
      'Adjust parameters, then run. Every preview starts from this original. Saving creates a new file and adds it to the history as the latest result.';

  @override
  String get dlss_result => 'Enhanced result';

  @override
  String get dlss_run => 'Run enhancement';

  @override
  String get dlss_running => 'Running DLSS enhancement…';

  @override
  String get dlss_runtime => 'Runtime versions';

  @override
  String get dlss_saveCopy => 'Save enhanced copy';

  @override
  String get dlss_source =>
      'Components come from public video2dlssnr releases. Installation downloads the full archive, extracts required files and runs a real enhancement test.';

  @override
  String get dlss_structure => 'Structure strength';

  @override
  String get dlss_style => 'Style';

  @override
  String get dlss_styleCinematic => 'Cinematic';

  @override
  String get dlss_styleDefault => 'Default';

  @override
  String get dlss_styleNatural => 'Natural';

  @override
  String get dlss_title => 'DLSSNR Image Enhancement';

  @override
  String get dlss_tone => 'Lighting and tone strength';

  @override
  String get dlss_advanced => 'Advanced parameters';

  @override
  String get dlss_cancelled => 'Enhancement cancelled; original retained';

  @override
  String get dlss_checking => 'Checking';

  @override
  String get dlss_detect => 'Check again';

  @override
  String get dlss_diskUsage => 'Installed component size';

  @override
  String get dlss_driver => 'Driver';

  @override
  String get dlss_environment => 'Environment';

  @override
  String get dlss_gpuAutomatic => 'Automatically select a working GPU';

  @override
  String get dlss_initializationFailed =>
      'Enhancement initialization failed. Check the diagnostics.';

  @override
  String get dlss_invalidComponents =>
      'Runtime files are damaged or changed. Switch versions or reinstall.';

  @override
  String get dlss_loadingReleases => 'Loading release list…';

  @override
  String get dlss_maintenance => 'Try and maintain';

  @override
  String get dlss_menu => 'DLSSNR Image Enhancement…';

  @override
  String get dlss_missingRuntime => 'Install a runtime first';

  @override
  String get dlss_noGpu => 'No usable NVIDIA D3D12 device';

  @override
  String get dlss_notChecked => 'Not checked';

  @override
  String get dlss_ready => 'Real enhancement test passed';

  @override
  String get dlss_tryImage => 'Try a local image';

  @override
  String get dlss_unknown => 'Unknown';

  @override
  String get dlss_downloading => 'Downloading components…';

  @override
  String get dlss_extracting => 'Verifying and extracting components…';

  @override
  String get dlss_probing => 'Testing GPU enhancement…';

  @override
  String get dlss_activating => 'Finishing installation…';

  @override
  String get dlss_diagnostics => 'Diagnostic details';

  @override
  String get dlss_operationFailed =>
      'Operation failed. Check diagnostic details and retry.';

  @override
  String get dlss_downloadFailed =>
      'Download failed. Check your connection and retry.';

  @override
  String get dlss_operationCancelled => 'Operation cancelled';

  @override
  String get dlss_disabled =>
      'Enhancement is disabled. Enable it in settings first.';

  @override
  String get dlss_timeout => 'Enhancement timed out. Retry or check the GPU.';

  @override
  String get dlss_outOfMemory =>
      'Insufficient GPU memory. Close other GPU applications and retry.';

  @override
  String get dlss_saveFailed =>
      'Save failed. Check the image folder and free disk space.';

  @override
  String get dlss_compareHint =>
      'Full-resolution comparison fits the window by default. Select 100% to inspect actual pixels; drag to pan or move the divider to compare.';

  @override
  String get dlss_skin => 'Skin structure strength';

  @override
  String get dlss_modelDefault => 'Model default';

  @override
  String get dlss_autoMask => 'Auto mask';

  @override
  String get dlss_styleHint =>
      'Selects runtime style 0, 1 or 2 without changing dimensions. Default, Natural and Cinematic retain upstream names; their correspondence to official Model A/B/C has not been verified.';

  @override
  String get dlss_intensityHint =>
      'Controls the overall NR effect from 0 to 1. Zero disables the NR effect; one applies full intensity. Higher values produce the same output as one in the current runtime. SR scaling and output blend are separate controls.';

  @override
  String get dlss_detailHint =>
      'Controls the overall NR effect, not material detail alone. 0 retains the NR input (the upscaled image when SR is enabled); 1 applies the enhanced result with the NR color contribution setting. Values above 1 amplify the difference and may exaggerate or distort the image.';

  @override
  String get dlss_colorHint =>
      '0 keeps the original hue with enhanced luminance; 1 uses the enhanced colours. Lower values stay closer to the original palette.';

  @override
  String get dlss_structureHint =>
      'Controls material texture, local shading and structural changes, rather than ordinary sharpening. One is the reference level; the usual slider range is 0–2. Values above one remain effective, but high values can introduce grain, color shifts and distorted detail.';

  @override
  String get dlss_toneHint =>
      'Controls broader lighting, shading and color changes. One is the reference level; the usual slider range is 0–2. This is not a fixed brightness or contrast adjustment. Zero does not disable structure changes or guarantee identical source colors.';

  @override
  String get dlss_skinHint =>
      'Adjusts skin structure in regions identified by the automatic mask. Requires auto mask. Use -1 for the model default or a nonnegative strength; all negative values use the default. This control does not change output with auto mask off in the current runtime.';

  @override
  String get dlss_autoMaskHint =>
      'Enables the model’s internal region mask and skin structure control. Its detected regions cannot currently be previewed. Turning it off may change local effects but does not disable NR overall.';

  @override
  String get dlss_invalidNumber =>
      'Enter a valid value supported by this parameter.';

  @override
  String get dlss_scale => 'SR scale';

  @override
  String get dlss_scaleHint =>
      'DLSS SR upscales before NR. Default: 2×; 1× skips SR and runs NR at the original size. Decimal values are supported. Each output edge must stay within 16384 pixels; practical limits depend on GPU memory.';

  @override
  String get dlss_finalizing => 'NR complete · preparing comparison…';

  @override
  String get dlss_processing => 'Processing';

  @override
  String get dlss_appearance => 'Appearance';

  @override
  String get dlss_parameterPreset => 'Parameter preset';

  @override
  String get dlss_managePresets => 'Manage presets';

  @override
  String get dlss_createPreset => 'Save as new preset';

  @override
  String get dlss_savePreset => 'Save to this preset';

  @override
  String get dlss_renamePreset => 'Rename preset';

  @override
  String get dlss_presetName => 'Preset name';

  @override
  String get dlss_invalidPresetName =>
      'Enter a name that is not already used by a custom preset.';

  @override
  String get dlss_deletePresetHint =>
      'Delete this custom preset? Your current parameter adjustments will be kept.';

  @override
  String get dlss_draftSaved =>
      'Modified · Current parameters saved automatically';

  @override
  String get dlss_builtinPreset =>
      'Built-in · Read-only; adjust and save a copy';

  @override
  String get dlss_customPreset => 'Custom preset';

  @override
  String get dlss_restorePreset => 'Restore this preset';

  @override
  String get dlss_presetSoft => 'Soft';

  @override
  String get dlss_presetLight => 'Color-preserving enhancement';

  @override
  String get dlss_presetNatural => 'Natural';

  @override
  String get dlss_presetCinema => 'Cinematic';

  @override
  String get dlss_presetMaterial => 'Texture & light';

  @override
  String get dlss_presetCrisp => 'Detail';

  @override
  String get dlss_presetVivid => 'Vivid';

  @override
  String get dlss_detailAndColor => 'Output blending';

  @override
  String get dlss_localAdjustments => 'Local adjustments';

  @override
  String get dlss_modelStrengths => 'Model strengths';

  @override
  String get dlss_modelSwitches => 'Model options';

  @override
  String get dlss_activation => 'Activation and automation';

  @override
  String settings_subscriptionExpiresOn(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'Subscription expiry: $dateString';
  }

  @override
  String get nav_switchToLightMode => 'Switch to light';

  @override
  String get nav_switchToDarkMode => 'Switch to dark';

  @override
  String get settings_themeMode => 'Theme Mode';

  @override
  String get settings_themeModeLight => 'Light';

  @override
  String get settings_themeModeDark => 'Dark';

  @override
  String get settings_themeModeSystem => 'System';

  @override
  String get settings_lightTheme => 'Light Theme';

  @override
  String get settings_darkTheme => 'Dark Theme';

  @override
  String get settings_selectLightTheme => 'Select Light Theme';

  @override
  String get settings_selectDarkTheme => 'Select Dark Theme';
}
