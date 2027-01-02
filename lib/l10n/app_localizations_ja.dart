// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get sidebarSort_title => '並び順';

  @override
  String sidebarSort_saveAfterMoveFailed(String error) {
    return '順序は変更されましたが、並び順の設定を保存できませんでした：$error';
  }

  @override
  String get sidebarSort_original => '元の順序';

  @override
  String get sidebarSort_nameAscending => '名前 · 昇順';

  @override
  String get sidebarSort_nameDescending => '名前 · 降順';

  @override
  String get sidebarSort_countDescending => '件数 · 多い順';

  @override
  String get sidebarSort_countAscending => '件数 · 少ない順';

  @override
  String get gallery_resizeSidebar => 'ドラッグでサイドバーの幅を変更。矢印キーで微調整、Home で初期幅に戻す';

  @override
  String get cardAction_singleScope => 'この項目のみ';

  @override
  String cardDrag_preparingCount(int count) {
    return '$count 件のドラッグ用リソースを準備中…';
  }

  @override
  String get cardDrop_unsupported =>
      'この場所では、このリソースの種類または件数を扱えません。対応するインポート先を使用してください。';

  @override
  String fileImport_skippedUnsupported(int count, String formats) {
    return 'サポートされていないファイルを $count 件スキップしました。対応形式: $formats';
  }

  @override
  String cardAction_batchFailed(int failed, int total) {
    return '$total 件中 $failed 件が失敗しました';
  }

  @override
  String get generation_enhancementFailed => '補正に失敗しました。元画像は保持されています';

  @override
  String get generation_enhancementRetryHint =>
      '画像メニューの DLSS NR から、補正のみ再試行できます。';

  @override
  String get generation_enhancementPreparing => '補正を準備中…';

  @override
  String get generation_enhancementRunning => 'DLSS NR で補正中…';

  @override
  String get generation_enhancementFinalizing => '画像を合成・エンコード中…';

  @override
  String get app_title => 'NAI Launcher';

  @override
  String get app_subtitle => 'NovelAI サードパーティ クライアント';

  @override
  String get desktopWindow_minimize => '最小化';

  @override
  String get desktopWindow_maximize => '最大化';

  @override
  String get desktopWindow_restore => '元に戻す';

  @override
  String get desktopWindow_close => 'ウィンドウを閉じる';

  @override
  String get common_cancel => 'キャンセル';

  @override
  String get common_confirm => '確認';

  @override
  String get common_continue => '続行';

  @override
  String get common_selectAll => 'すべて選択';

  @override
  String get common_deselectAll => 'すべての選択を解除';

  @override
  String get common_save => '保存';

  @override
  String get common_delete => '削除';

  @override
  String get common_edit => '編集';

  @override
  String get common_close => '閉じる';

  @override
  String get common_clear => 'クリア';

  @override
  String get common_copy => 'コピー';

  @override
  String get common_copied => 'コピーしました';

  @override
  String get common_export => 'エクスポート';

  @override
  String get common_import => 'インポート';

  @override
  String get common_loading => '読み込み中...';

  @override
  String get common_error => 'エラー';

  @override
  String get common_secureStorageUnavailable =>
      'セキュアストレージに一時的にアクセスできません。ウイルス対策ソフトや同期ソフトが使用中の可能性があります。しばらくしてから再試行してください。';

  @override
  String get promptAssistant_completed => 'プロンプトアシスタントの処理が完了しました';

  @override
  String get common_success => '成功';

  @override
  String get common_retry => '再試行';

  @override
  String get common_select => '選択してください';

  @override
  String get common_reset => 'リセット';

  @override
  String get common_search => '検索';

  @override
  String get common_add => '追加';

  @override
  String get common_added => '追加しました';

  @override
  String get common_new => '新規';

  @override
  String get common_confirmDelete => '削除の確認';

  @override
  String get common_confirmClear => 'クリアの確認';

  @override
  String get common_gotIt => 'わかりました';

  @override
  String common_deleteItemConfirm(Object itemName) {
    return '「$itemName」を削除しますか?この操作は元に戻すことができません。';
  }

  @override
  String common_clearAllItemsConfirm(Object count, Object itemType) {
    return '$count $itemType をすべてクリアしますか?この操作は元に戻すことができません。';
  }

  @override
  String get common_clearInputConfirm => '入力内容をクリアしますか?';

  @override
  String get common_today => '今日';

  @override
  String get common_yesterday => '昨日';

  @override
  String common_daysAgo(Object days) {
    return '$days 日前';
  }

  @override
  String get common_undo => '元に戻す';

  @override
  String get common_redo => 'やり直し';

  @override
  String get common_refresh => '更新';

  @override
  String get common_download => 'ダウンロード';

  @override
  String get common_apply => '適用する';

  @override
  String get common_move => '移動';

  @override
  String get common_favorite => 'お気に入り';

  @override
  String get common_unfavorite => 'お気に入りから削除';

  @override
  String get common_ok => 'OK';

  @override
  String get common_replace => '置換';

  @override
  String get common_skip => 'スキップ';

  @override
  String get common_exit => '終了';

  @override
  String get common_folder => 'フォルダー';

  @override
  String get common_filter => 'フィルター';

  @override
  String get common_grid => 'グリッド';

  @override
  String get common_list => 'リスト';

  @override
  String get common_grouped => 'グループ';

  @override
  String get common_date => '日付';

  @override
  String get common_pack => 'パック';

  @override
  String get common_multiSelect => '複数選択';

  @override
  String get common_category => 'カテゴリ';

  @override
  String get common_categories => 'カテゴリ';

  @override
  String get networkError_connectionTimeout =>
      '接続がタイムアウトしました。ネットワーク接続を確認してください。';

  @override
  String get networkError_sendTimeout => '送信がタイムアウトしました。もう一度お試しください。';

  @override
  String get networkError_receiveTimeout =>
      '受信がタイムアウトしました。画像生成には時間がかかる場合があります。';

  @override
  String get networkError_requestCancelled => 'リクエストはキャンセルされました';

  @override
  String get networkError_connection => 'ネットワーク接続エラーです。接続を確認してください。';

  @override
  String get networkError_unknown => '不明なエラー';

  @override
  String get networkError_noResponse => 'サーバーから応答がありません';

  @override
  String get networkError_badRequest => 'リクエストパラメーターが無効です';

  @override
  String get networkError_authFailed => '認証に失敗しました。再度ログインしてください。';

  @override
  String get networkError_insufficientAnlas => 'Anlas が不足しています';

  @override
  String get networkError_forbidden => 'このリソースにアクセスする権限がありません';

  @override
  String get networkError_notFound => 'リクエストされたリソースが存在しません';

  @override
  String get networkError_conflict => 'リクエストが現在の状態と競合しています';

  @override
  String get networkError_rateLimited => 'リクエストが多すぎます。しばらくしてからもう一度お試しください。';

  @override
  String get networkError_serverInternal => 'サーバー内部エラー';

  @override
  String get networkError_badGateway => 'サーバーゲートウェイエラー';

  @override
  String get networkError_unavailable => 'サービスは一時的に利用できません';

  @override
  String networkError_requestFailed(int code) {
    return 'リクエストに失敗しました ($code)';
  }

  @override
  String get nav_canvas => 'キャンバス';

  @override
  String get nav_localGallery => 'ローカルライブラリ';

  @override
  String get nav_onlineGallery => 'オンラインギャラリー';

  @override
  String get nav_statistics => '統計';

  @override
  String get nav_randomConfig => 'ランダム構成';

  @override
  String get nav_dictionary => '辞書';

  @override
  String get nav_discordCommunity => 'Discord コミュニティ';

  @override
  String get nav_githubRepo => 'GitHub リポジトリ';

  @override
  String get nav_joinDiscord => 'Discord に参加';

  @override
  String get nav_projectRepository => 'プロジェクトリポジトリ';

  @override
  String get nav_expandSidebar => 'サイドバーを展開';

  @override
  String get nav_collapseSidebar => 'サイドバーを折りたたむ';

  @override
  String get auth_login => 'ログイン';

  @override
  String get auth_logout => 'ログアウト';

  @override
  String get auth_continueWithoutLogin => 'ログインせずにメイン画面へ';

  @override
  String get auth_loginRequiredImageGeneration =>
      'NovelAI で画像を生成するにはログインしてください。';

  @override
  String get auth_loginRequiredQueueExecution =>
      'NovelAI の生成キューを開始するにはログインしてください。';

  @override
  String get auth_loginRequiredDirectorTools =>
      'NovelAI Director Tools を使用するにはログインしてください。';

  @override
  String get auth_loginRequiredNovelAiUpscale =>
      'NovelAI クラウドアップスケールを使用するにはログインしてください。';

  @override
  String get auth_loginRequiredKritaBridge =>
      'Krita Bridge から画像を生成するにはログインしてください。';

  @override
  String get auth_loginRequiredVibeEncoding =>
      'NovelAI で Vibe 画像をエンコードするにはログインしてください。';

  @override
  String get auth_email => '電子メール';

  @override
  String get auth_password => 'パスワード';

  @override
  String get auth_loginButton => 'サインイン';

  @override
  String get auth_loginFailed => 'ログインに失敗しました';

  @override
  String get auth_loginTip =>
      'NovelAI アカウントでサインインしてください\nすべてのデータはローカルにのみ保存されます';

  @override
  String get auth_emailRequired => 'メールアドレスを入力してください';

  @override
  String get auth_emailInvalid => '有効な電子メール アドレスを入力してください';

  @override
  String get auth_passwordRequired => 'パスワードを入力してください';

  @override
  String get auth_tokenLoginCompact => 'トークンログイン';

  @override
  String get auth_tokenLoginRecommended => 'API トークンのログイン（推奨）';

  @override
  String get auth_credentialsLogin => '電子メールとパスワード';

  @override
  String get auth_credentialsLoginUnavailable =>
      'メールアドレス/パスワードでのログインは現在利用できません。Token ログインを使用してください。';

  @override
  String get auth_tokenHint => '永続 API トークンを入力してください';

  @override
  String get auth_tokenRequired => 'トークンを入力してください';

  @override
  String get auth_tokenInvalid => '無効なトークン形式です。pst- で始まる必要があります。';

  @override
  String get auth_nicknameOptional => 'ニックネーム (オプション)';

  @override
  String get auth_nicknameHint => 'このアカウントに認識可能な名前を設定します';

  @override
  String get auth_thirdPartyLogin => 'サードパーティサイト';

  @override
  String get auth_thirdPartyApiSite => 'サードパーティ API サイト';

  @override
  String get auth_imageApiSiteOptional => '画像 API サイト (オプション)';

  @override
  String get auth_imageApiSiteHint => '同じサードパーティ API サイトを使用する場合は空のままにしてください';

  @override
  String get auth_thirdPartyNicknameHint => '例: 自己ホスト型サイト / ミラー サイト';

  @override
  String get auth_thirdPartyTokenHint => 'サードパーティ サイトから API トークンを入力してください';

  @override
  String get auth_thirdPartyCompatibilityHint =>
      'サードパーティ サイトは NovelAI のイメージ生成 API と互換性がある必要があります。トークンはベアラー トークンとして送信されます。/user/subscription 未実装のサイトではサブスクリプション情報を省略してログインします。';

  @override
  String get auth_thirdPartyStreamingHint =>
      'サードパーティサイトがストリーミング生成に対応していない場合は、［設定］>［生成］>［画像出力］で［ストリーミングプレビュー］をオフにしてから生成してください。';

  @override
  String get anlas_thirdPartyUnavailable => 'このサイトは Anlas 残高情報を提供していません';

  @override
  String get auth_thirdPartyApiSiteRequired => 'サードパーティ API サイトの URL を入力してください';

  @override
  String get auth_validateAndLogin => '検証してログイン';

  @override
  String get auth_tokenGuide => 'NovelAI 設定からトークンを取得します';

  @override
  String get auth_addAccount => 'アカウントを追加';

  @override
  String get auth_tokenNotFound => 'このアカウントのトークンが見つかりません';

  @override
  String get auth_switchAccount => 'アカウントを切り替える';

  @override
  String get auth_currentAccount => '現在のアカウント';

  @override
  String get auth_selectAccount => 'アカウントを選択してください';

  @override
  String get auth_manageAccounts => 'アカウント管理';

  @override
  String get auth_removeSavedAccount => 'アカウントを削除';

  @override
  String get auth_removeSavedAccountAction => '削除';

  @override
  String auth_removeSavedAccountConfirm(Object name) {
    return '「$name」の保存済みログイン情報とアバターをこの端末から削除します。NovelAI アカウント自体には影響せず、あとで再ログインできます。';
  }

  @override
  String get auth_removeSessionAccountNotice =>
      '現在このアカウントでログイン中です。削除の前にログアウトします。';

  @override
  String auth_removeSavedAccountSuccess(Object name) {
    return '「$name」を削除しました';
  }

  @override
  String get auth_removeSavedAccountFailed => 'アカウントを削除できませんでした。もう一度お試しください。';

  @override
  String get auth_removeAvatar => 'アバターを削除';

  @override
  String get auth_selectFromGallery => 'ギャラリーから選択';

  @override
  String get auth_quickLogin => 'クイックログイン';

  @override
  String get auth_nicknameRequired => 'ニックネームを入力してください';

  @override
  String auth_createdAt(Object date) {
    return '作成日時: $date';
  }

  @override
  String get auth_error_networkTimeout => '接続タイムアウト';

  @override
  String get auth_error_networkError => 'ネットワークエラー';

  @override
  String get auth_error_authFailed => '認証に失敗しました';

  @override
  String get auth_error_credentialsLoginUnavailable =>
      'メールアドレス/パスワードでのログインは現在利用できません';

  @override
  String get auth_error_credentialsLoginUnavailable_hint =>
      'NovelAI ではメールアドレス/パスワードログインに Web の安全確認が必要になりました。代わりに Persistent API Token を使用してください。';

  @override
  String get auth_error_endpointIncompatible =>
      'このアドレスで NAI 互換 API が見つかりません。API アドレスがサイトのサービスルート URL か確認してください。';

  @override
  String get auth_error_serverError => 'サーバーエラー';

  @override
  String get auth_error_unknown => '不明なエラー';

  @override
  String get auth_autoLogin => '自動ログイン';

  @override
  String get auth_forgotPassword => 'パスワードをお忘れですか?';

  @override
  String get auth_passwordTooShort => 'パスワードは 6 文字以上である必要があります';

  @override
  String get auth_loggingIn => 'ログイン中...';

  @override
  String get auth_pleaseWait => 'お待ちください';

  @override
  String get auth_viewTroubleshootingTips => 'トラブルシューティングのヒントを表示';

  @override
  String get auth_troubleshoot_checkConnection_title => 'ネットワーク接続を確認してください';

  @override
  String get auth_troubleshoot_checkConnection_desc =>
      'デバイスがインターネットに接続されていることを確認してください';

  @override
  String get auth_troubleshoot_retry_title => 'もう一度試してください';

  @override
  String get auth_troubleshoot_retry_desc =>
      'ネットワークの問題は一時的なものである可能性があります。再試行してください。';

  @override
  String get auth_troubleshoot_proxy_title => 'プロキシ設定を確認してください';

  @override
  String get auth_troubleshoot_proxy_desc =>
      'プロキシを使用している場合は、正しく構成されていることを確認してください';

  @override
  String get auth_troubleshoot_firewall_title => 'ファイアウォール設定を確認してください';

  @override
  String get auth_troubleshoot_firewall_desc =>
      'ファイアウォールで NovelAI サーバーへの接続が許可されていることを確認してください';

  @override
  String get auth_troubleshoot_serverStatus_title => 'サーバーのステータスを確認してください';

  @override
  String get auth_troubleshoot_serverStatus_desc =>
      'NovelAI ステータス ページまたはコミュニティにアクセスして、停止を確認してください';

  @override
  String get common_paste => '貼り付け';

  @override
  String get common_default => 'デフォルト';

  @override
  String get settings_title => '設定';

  @override
  String get settings_account => 'アカウント';

  @override
  String get settings_appearance => '外観';

  @override
  String get settings_font => 'フォント';

  @override
  String get settings_language => '言語';

  @override
  String get settings_languageChinese => '简体中文';

  @override
  String get settings_languageTraditionalChinese => '繁體中文';

  @override
  String get settings_languageEnglish => 'English';

  @override
  String get settings_languageJapanese => '日本語';

  @override
  String get settings_shortcuts => 'ショートカット';

  @override
  String get settings_generation => '生成';

  @override
  String get settings_dataStorage => 'データとストレージ';

  @override
  String get settings_privacySharing => '保護と共有';

  @override
  String get settings_integrations => '連携';

  @override
  String get settings_accountDetailsSection => 'アカウント情報';

  @override
  String get settings_appearanceInterfaceSection => 'インターフェース';

  @override
  String get settings_appearanceWorkflowSection => '生成画面の操作';

  @override
  String get settings_storageImagesSection => '画像';

  @override
  String get settings_storageLibrariesSection => 'モデルとライブラリ';

  @override
  String get settings_storageCacheSection => 'キャッシュ管理';

  @override
  String get settings_networkProxySection => 'プロキシ接続';

  @override
  String get settings_shortcutManagementSection => 'ショートカット管理';

  @override
  String get settings_aboutApplicationSection => 'アプリ情報';

  @override
  String get settings_aboutUpdatesSection => 'アップデート';

  @override
  String get settings_aboutResourcesSection => 'プロジェクト情報';

  @override
  String get settings_integrationConnectionSection => '接続と利用状況';

  @override
  String get settings_generationInputSection => '入力';

  @override
  String get settings_generationOutputSection => '画像出力';

  @override
  String get settings_generationContinuousSection => '連続生成';

  @override
  String get settings_generationFeedbackSection => '完了通知';

  @override
  String get settings_generationStreamPreview => 'ストリーミングプレビュー';

  @override
  String get settings_generationStreamPreviewSubtitle =>
      '生成中に途中画像を表示します。オフにすると最終画像が完成するまで待機します。';

  @override
  String get settings_generationAllowCancel => '生成のキャンセルを許可';

  @override
  String get settings_generationAllowCancelSubtitle =>
      'オンにすると生成中にキャンセルでき、その後 10 秒以内の次の生成は待ってから始まります。オフのときは生成の完了を待つしかありません。';

  @override
  String get settings_generationAutoContinue => '自動連続生成を許可';

  @override
  String get settings_generationAutoContinueSubtitle =>
      'オンにするとキューが最後まで自動で進み、×N 枚を続けて生成し、NovelAI の一括拡大も続けて処理して、生成の失敗時は自動で再試行します。オフのときは 1 回のクリックで送るリクエストは 1 件だけで、キューと一括拡大は 1 件ごとに止まって操作を待ち、失敗しても自動で再試行しません。';

  @override
  String get settings_autoContinueConfirmTitle => '自動連続生成をオンにしますか？';

  @override
  String get settings_autoContinueConfirmUnlimited =>
      'NovelAI は、すべての生成を人の操作で開始することを求めており、ループや一括での自動生成を認めていません。オンにすると、キュー、×N 枚、一括拡大、失敗時の再試行が操作なしでリクエストを送り続けるため、アカウントが制限または停止される可能性があります。\n\nそれでもオンにする場合は、画像生成の頻度も制限してリクエストの間隔をあけることをおすすめします。短時間の集中を減らせるだけで、リスクはなくなりません。';

  @override
  String settings_autoContinueConfirmLimited(int seconds) {
    return 'NovelAI は、すべての生成を人の操作で開始することを求めており、ループや一括での自動生成を認めていません。オンにすると、キュー、×N 枚、一括拡大、失敗時の再試行が操作なしでリクエストを送り続けるため、アカウントが制限または停止される可能性があります。\n\n画像生成の頻度は制限中です（リクエストの間隔は $seconds 秒以上）。短時間の集中を減らせるだけで、リスクはなくなりません。';
  }

  @override
  String settings_autoContinueConfirmLimitOption(int seconds) {
    return '画像生成の頻度も制限する（$seconds 秒以上あける）';
  }

  @override
  String get settings_autoContinueConfirmAction => 'それでもオンにする';

  @override
  String get settings_alphaModeTitle => '透過画像のアルファモード';

  @override
  String get settings_alphaModeStraight => 'ストレート';

  @override
  String get settings_alphaModePremultiplied => '乗算済み';

  @override
  String get settings_alphaModeStraightDescription =>
      'アルファを乗算せずに RGB を保持します。追加編集向けで、NovelAI 公式サイトのデフォルトです。';

  @override
  String get settings_alphaModePremultipliedDescription =>
      'RGB にアルファを乗算し、乗算済み入力を必要とする合成・レンダリング処理に適した形式にします。';

  @override
  String get settings_promptAssistant => 'プロンプトアシスタント';

  @override
  String get settings_comfyUiDesktopOnly => 'デスクトップ版でのみ利用できます';

  @override
  String get settings_defaultPreset => 'デフォルト';

  @override
  String get settings_selectFont => 'フォントの選択';

  @override
  String get settings_selectLanguage => '言語の選択';

  @override
  String settings_loadFailed(Object error) {
    return 'ロードに失敗しました: $error';
  }

  @override
  String get settings_imageSavePath => '画像の保存場所';

  @override
  String get settings_autoSave => '自動保存';

  @override
  String get settings_autoSaveSubtitle => '生成後に画像を自動的に保存します';

  @override
  String get settings_syncToSystemGallery => 'システムギャラリーに同期';

  @override
  String get settings_syncToSystemGallerySubtitle =>
      'オフにすると画像はアプリ内ギャラリーにのみ保存され、システムギャラリーには表示されません。同期済みの画像には影響しません。';

  @override
  String get settings_saveNaming => 'フォルダーとファイル名';

  @override
  String settings_saveNamingSubtitle(Object example) {
    return '例：$example';
  }

  @override
  String get settings_saveNamingFolderSection => 'サブフォルダー';

  @override
  String get settings_saveNamingFileNameSection => 'ファイル名';

  @override
  String get settings_saveNamingFolderByDate => '日付ごと';

  @override
  String get settings_saveNamingFolderByMonth => '月ごと';

  @override
  String get settings_saveNamingFolderByYearMonth => '年・月の2階層';

  @override
  String get settings_saveNamingFolderNone => 'サブフォルダーを作らない';

  @override
  String get settings_saveNamingFolderNoneExample => '画像の保存場所に直接保存';

  @override
  String get settings_saveNamingFileTimeSeed => '時刻 + シード';

  @override
  String get settings_saveNamingFileDateTimeSeed => '日時 + シード';

  @override
  String get settings_saveNamingFilePromptSeed => 'プロンプト + シード';

  @override
  String get settings_saveNamingCustom => 'カスタム';

  @override
  String get settings_saveNamingFolderTemplate => 'サブフォルダーのテンプレート';

  @override
  String get settings_saveNamingFolderTemplateHelper =>
      '/ で階層を区切ります。空欄にするとサブフォルダーを作りません。';

  @override
  String get settings_saveNamingFileNameTemplate => 'ファイル名のテンプレート';

  @override
  String get settings_saveNamingFileNameTemplateHelper => '拡張子 .png は自動で付きます。';

  @override
  String get settings_saveNamingFileNameEmpty => 'ファイル名のテンプレートを入力してください';

  @override
  String get settings_saveNamingInsertField => 'フィールドを挿入';

  @override
  String get settings_saveNamingPreview => 'プレビュー';

  @override
  String get settings_saveNamingPreviewLatest => '直近に生成した画像をもとにした例です';

  @override
  String get settings_saveNamingPreviewSample => 'サンプルデータをもとにした例です';

  @override
  String get settings_saveNamingOmitsDateHint =>
      'パスに日付が含まれないため、異なる日の画像が混在します。日付で区別したい場合はサブフォルダーかファイル名に日付を加えてください。';

  @override
  String get settings_saveNamingAppliesToNewHint =>
      '今後保存する画像にのみ適用され、既存のファイルの名前変更や移動は行いません。';

  @override
  String get settings_saveNamingRestoreDefaults => '既定に戻す';

  @override
  String get settings_saveNamingSyntaxHelp => 'テンプレートの書き方';

  @override
  String get settings_saveNamingSyntaxIntro =>
      'フィールドで画像の情報を挿入します。フィルターは左から順に適用され、フィールドが空のときは pre と suf も省略されます。左波括弧を 2 つ続けると 1 つの波括弧になります。';

  @override
  String get settings_saveNamingSyntaxFields => 'フィールド';

  @override
  String get settings_saveNamingSyntaxFilters => 'フィルター';

  @override
  String get settings_saveNamingSyntaxCharacterFilters =>
      'キャラクター用フィルター（characters 専用、他のフィルターより前に記述）';

  @override
  String get settings_saveNamingSyntaxExamples => '例';

  @override
  String get settings_saveNamingFieldPrompt => 'プロンプト（長さのフィルターがない場合は先頭 80 文字）';

  @override
  String get settings_saveNamingFieldSeed => 'シード';

  @override
  String get settings_saveNamingFieldDate => '生成日（例：2026-10-12）';

  @override
  String get settings_saveNamingFieldTime => '生成時刻（例：14-30-05）';

  @override
  String get settings_saveNamingFieldYear => '年（例：2026）';

  @override
  String get settings_saveNamingFieldMonth => '月（例：10）';

  @override
  String get settings_saveNamingFieldDay => '日（例：12）';

  @override
  String get settings_saveNamingFieldModel => 'モデル ID';

  @override
  String get settings_saveNamingFieldModelName => 'モデル名';

  @override
  String get settings_saveNamingFieldResolution => '解像度（例：832x1216）';

  @override
  String get settings_saveNamingFieldWidth => '幅';

  @override
  String get settings_saveNamingFieldHeight => '高さ';

  @override
  String get settings_saveNamingFieldIndex => '1 回の保存内での番号（1 から）';

  @override
  String get settings_saveNamingFieldId => '画像 ID';

  @override
  String get settings_saveNamingFieldType =>
      '生成方法：inpaint、image2image、vibe-transfer のいずれか。テキストからの生成では空';

  @override
  String get settings_saveNamingFieldCharacters => 'キャラクター名（既定では先頭 3 人を + で連結）';

  @override
  String get settings_saveNamingFilterFirst => '先頭 N 文字を残す';

  @override
  String get settings_saveNamingFilterLast => '末尾 N 文字を残す';

  @override
  String get settings_saveNamingFilterWords => '先頭 N 語を残す（負の数で末尾から）';

  @override
  String get settings_saveNamingFilterTags => 'カンマ区切りのタグを先頭 N 個残す（負の数で末尾から）';

  @override
  String get settings_saveNamingFilterPre => '値が空でなければ前に X を付ける';

  @override
  String get settings_saveNamingFilterSuf => '値が空でなければ後ろに X を付ける';

  @override
  String get settings_saveNamingFilterPad => '数値を 0 埋めして N 桁にする';

  @override
  String get settings_saveNamingFilterLower => '小文字にする';

  @override
  String get settings_saveNamingFilterUpper => '大文字にする';

  @override
  String get settings_saveNamingFilterMax => '最大 N 人まで（既定 3）';

  @override
  String get settings_saveNamingFilterAt => 'N 番目のキャラクターのみ';

  @override
  String get settings_saveNamingFilterEach => '各キャラクター名を先頭 N 文字に';

  @override
  String get settings_saveNamingFilterJoin => '名前を X で連結（既定 +）';

  @override
  String get settings_saveNamingFilterFull => '名前ではなくキャラクタープロンプト全体を使う';

  @override
  String settings_saveNamingErrorUnclosedBrace(int position) {
    return '$position 文字目の左波括弧が閉じられていません';
  }

  @override
  String settings_saveNamingErrorUnknownField(Object name) {
    return '不明なフィールド「$name」';
  }

  @override
  String settings_saveNamingErrorUnknownFilter(Object name) {
    return '不明なフィルター「$name」';
  }

  @override
  String settings_saveNamingErrorFilterOnlyForCharacters(Object name) {
    return 'フィルター「$name」は characters 専用です';
  }

  @override
  String settings_saveNamingErrorCharacterFilterOrder(Object name) {
    return 'フィルター「$name」は first や pre などより前に書いてください';
  }

  @override
  String settings_saveNamingErrorFilterTakesNoValue(Object name) {
    return 'フィルター「$name」に値は不要です';
  }

  @override
  String settings_saveNamingErrorFilterNeedsValue(Object name) {
    return 'フィルター「$name」には値が必要です（例：$name:-）';
  }

  @override
  String settings_saveNamingErrorFilterNeedsPositiveNumber(Object name) {
    return 'フィルター「$name」には正の整数が必要です';
  }

  @override
  String settings_saveNamingErrorFilterNeedsNonZeroNumber(Object name) {
    return 'フィルター「$name」には 0 以外の整数が必要です';
  }

  @override
  String get settings_about => '概要';

  @override
  String settings_version(Object version) {
    return 'バージョン $version';
  }

  @override
  String get settings_openSource => 'オープンソース';

  @override
  String get settings_openSourceSubtitle => 'ソース コードとドキュメントを表示する';

  @override
  String get settings_fileLogging => 'アプリケーション ログを記録する';

  @override
  String get settings_fileLoggingSubtitle =>
      'デフォルトではオフ。トラブルシューティングの場合にのみ有効にします。有効にすると、ログはDocuments/NAI_Launcher/logsに書き込まれます。無効にすると、ログ ファイルは作成または書き込まれなくなります。';

  @override
  String get settings_exportDiagnosticLogs => '診断ログをエクスポート';

  @override
  String get settings_exportDiagnosticLogsSubtitle =>
      '最近のログと基本的なデバイス情報をエクスポートします。認証情報とローカルパスは自動的に非表示になります。';

  @override
  String get settings_exportDiagnosticLogsInProgress => '診断ログをエクスポートしています';

  @override
  String get settings_exportDiagnosticLogsSuccess => '診断ログをエクスポートしました';

  @override
  String get settings_exportDiagnosticLogsEmpty =>
      'エクスポートできるログがありません。ログ記録を有効にして問題を再現してください。';

  @override
  String get settings_exportDiagnosticLogsFailed =>
      '診断ログをエクスポートできませんでした。もう一度お試しください。';

  @override
  String get settings_pathReset => 'デフォルトの場所にリセット';

  @override
  String get settings_pathSaved => '保存場所が更新されました';

  @override
  String get settings_selectFolder => '保存フォルダーを選択してください';

  @override
  String get settings_vibeLibraryPath => 'バイブライブラリパス';

  @override
  String get settings_hiveStoragePath => 'データ ストレージ パス';

  @override
  String get settings_selectVibeLibraryFolder => 'バイブライブラリフォルダーを選択してください';

  @override
  String get settings_selectHiveFolder => 'データ保存フォルダーの選択';

  @override
  String get settings_pathSavedRestartRequired =>
      'パスが更新されました。変更を適用するには再起動してください';

  @override
  String get settings_accountType => 'アカウントの種類';

  @override
  String get settings_thirdPartyApiAccount => 'サードパーティのサイト API';

  @override
  String get settings_apiSite => 'API サイト';

  @override
  String get settings_notLoggedIn => 'ログインしてアバターとニックネームを設定してください';

  @override
  String get settings_goToLogin => 'ログインに移動';

  @override
  String get settings_tapToChangeAvatar => 'タップしてアバターを変更します';

  @override
  String get settings_changeAvatar => 'アバターの変更';

  @override
  String get settings_removeAvatar => 'アバターを削除';

  @override
  String get settings_accountEmail => 'アカウントのメールアドレス';

  @override
  String get settings_emailAccount => '電子メール アカウント';

  @override
  String get settings_tokenAccount => 'トークンアカウント';

  @override
  String get settings_setAsDefault => 'デフォルトとして設定';

  @override
  String get settings_defaultAccount => 'デフォルト';

  @override
  String get settings_editNickname => 'ニックネームの編集';

  @override
  String get settings_nickname => 'ニックネーム';

  @override
  String get settings_nicknameHint => '2 ～ 32 文字を入力してください';

  @override
  String get settings_nicknameEmpty => 'ニックネームを入力してください';

  @override
  String settings_nicknameTooLong(int maxLength) {
    return 'ニックネームは $maxLength 文字を超えることはできません';
  }

  @override
  String get settings_nicknameUpdated => 'ニックネームが更新されました';

  @override
  String get settings_avatarUpdated => 'アバターが更新されました';

  @override
  String get settings_avatarRemoved => 'アバターが削除されました';

  @override
  String get settings_setAsDefaultSuccess => 'デフォルトのアカウントとして設定';

  @override
  String get generation_gestureEditPrompt => '下にスワイプしてプロンプトを編集';

  @override
  String get generation_gestureOpenAgent => '上にスワイプして AI アシスタントを開く';

  @override
  String generation_promptOverviewCharacters(Object count) {
    return '$count 文字';
  }

  @override
  String get generation_generate => '生成';

  @override
  String generation_cooldownRemaining(Object seconds) {
    return 'あと$seconds秒';
  }

  @override
  String generation_cancelWaiting(int seconds) {
    return 'キャンセル（あと $seconds 秒）';
  }

  @override
  String get generation_autoContinueOffHint =>
      '自動連続生成がオフのため、1 回のクリックで送るリクエストは 1 件だけです。「設定 > 生成」でオンにできます。';

  @override
  String get generation_generating => '生成中...';

  @override
  String get generation_cancelGeneration => '生成のキャンセル';

  @override
  String get generation_skipCurrentBatch => '現在のバッチをスキップ';

  @override
  String get generation_pleaseInputPrompt => 'プロンプトを入力してください';

  @override
  String get generation_emptyPromptHint => 'プロンプトを入力し、「生成」をクリックします';

  @override
  String get generation_imageWillShowHere => 'ここに画像が表示されます';

  @override
  String get generation_generationFailed => '生成に失敗しました';

  @override
  String get generation_streamingUnsupported => 'このサイトはストリーミング生成に対応していません';

  @override
  String get generation_streamingUnsupportedHint =>
      '［設定］>［生成］>［画像出力］で［ストリーミングプレビュー］をオフにしてから、もう一度お試しください。';

  @override
  String generation_progress(Object progress) {
    return '生成中...$progress%';
  }

  @override
  String get generation_params => 'パラメータ';

  @override
  String get generation_paramsSettings => 'パラメータ設定';

  @override
  String get generation_history => '履歴';

  @override
  String get generation_historyRecord => '履歴レコード';

  @override
  String get agentChat_tab => 'チャット';

  @override
  String get agentChat_popOutFloating => 'フローティングウィンドウで表示';

  @override
  String get agentChat_dockToSidePanel => 'サイドパネルに戻す';

  @override
  String get agentChat_hideFloating => 'フローティングウィンドウを隠す';

  @override
  String get agentChat_resizeDockSplit => 'チャットと履歴の境界を調整';

  @override
  String get nav_agent => 'エージェント';

  @override
  String get agentChat_inputHint => 'AI アシスタントにメッセージを送る…';

  @override
  String get agentChat_inputHintWithSlash => 'AI アシスタントにメッセージを送る。/ でスキル…';

  @override
  String get agentChat_slashMenu => 'スキルとセッションコマンド';

  @override
  String get agentChat_slashSkills => 'スキル';

  @override
  String get agentChat_slashSession => 'セッション';

  @override
  String get agentChat_addAttachment => '添付または参照を追加';

  @override
  String get agentChat_photoLibrary => '写真';

  @override
  String get agentChat_currentCanvas => '現在のキャンバス';

  @override
  String get agentChat_referenceGallery => '参照ギャラリー';

  @override
  String get agentChat_resourceLibrary => 'リソースライブラリ';

  @override
  String get agentChat_generationHistory => '生成履歴';

  @override
  String get agentChat_localGallery => 'ローカルギャラリー';

  @override
  String get agentChat_tagLibrary => 'タグライブラリ';

  @override
  String get agentChat_vibeLibrary => 'Vibe ライブラリ';

  @override
  String get agentChat_preciseRefLibrary => '精密参照ライブラリ';

  @override
  String get agentChat_generatedImage => '生成画像';

  @override
  String get agentChat_reference => '参照';

  @override
  String get agentChat_noResources => '利用できるリソースはまだありません。';

  @override
  String agentChat_imageTooLarge(String fileName, int maxSizeMB) {
    return '$fileName は $maxSizeMB MB を超えています。';
  }

  @override
  String get agentChat_enableWebAccess => 'ウェブアクセスを有効にする';

  @override
  String get agentChat_disableWebAccess => 'ウェブアクセスを無効にする';

  @override
  String get agentChat_webAccessLabel => 'ウェブ';

  @override
  String get agentChat_contextUsageLabel => 'コンテキスト';

  @override
  String agentChat_unsupportedImageFormat(Object fileName) {
    return 'サポートされていない画像形式です: $fileName';
  }

  @override
  String get agentChat_dropHint => 'ドロップして会話に追加';

  @override
  String get agentChat_newChat => '新しいチャット';

  @override
  String get agentChat_searchSessions => 'チャットを検索';

  @override
  String get agentChat_send => '送信';

  @override
  String get agentChat_sendEmptyHint => 'メッセージを入力するか画像を追加してください';

  @override
  String get agentChat_sendUnavailableHint => 'AI アシスタントはまだ送信できません';

  @override
  String get agentChat_stop => '停止';

  @override
  String get agentChat_queued => '待機中';

  @override
  String get agentChat_queueSteering => '現在の作業に割り込む';

  @override
  String get agentChat_queueFollowUp => '現在のタスク後に続ける';

  @override
  String get agentChat_thinking => '思考中…';

  @override
  String get agentChat_toolRunning => 'ツール実行中';

  @override
  String get agentChat_reasoning => '思考過程';

  @override
  String get agentChat_reasoningLevel => '推論の強度';

  @override
  String get agentChat_reasoningOff => 'オフ';

  @override
  String get agentChat_reasoningMinimal => '最小';

  @override
  String get agentChat_reasoningLow => '低';

  @override
  String get agentChat_reasoningMedium => '中';

  @override
  String get agentChat_reasoningHigh => '高';

  @override
  String get agentChat_reasoningXHigh => '非常に高い';

  @override
  String get agentChat_reasoningMax => '最大';

  @override
  String get agentChat_jumpToLatest => '最新へ移動';

  @override
  String agentChat_toolGroupCount(int count) {
    return '$count 件の操作を実行';
  }

  @override
  String get agentChat_working => '作業中';

  @override
  String agentChat_workingFor(String duration) {
    return '$duration 作業中';
  }

  @override
  String get agentChat_worked => '作業完了';

  @override
  String agentChat_workedFor(String duration) {
    return '作業時間 $duration';
  }

  @override
  String agentChat_workItemCount(int count) {
    return '$count 件';
  }

  @override
  String agentChat_ranCommands(int count) {
    return '$count 件のコマンドを実行';
  }

  @override
  String agentChat_exploredItems(int count) {
    return '$count 件のソースを調査';
  }

  @override
  String agentChat_earlierMessages(int count) {
    return '以前のメッセージ $count 件';
  }

  @override
  String get agentChat_loadEarlierMessages => '以前のメッセージ';

  @override
  String agentChat_turnNavigation(int number, String preview) {
    return 'ターン $number：$preview';
  }

  @override
  String get agentChat_phasePreparing => '準備中';

  @override
  String get agentChat_phaseResponding => '応答中';

  @override
  String get agentChat_phaseAwaitingApproval => '確認待ち';

  @override
  String get agentChat_phaseStopping => '停止中';

  @override
  String get agentChat_contextUnavailable => 'コンテキスト使用量を取得できません';

  @override
  String get agentChat_toolGenerateImage => '画像を生成';

  @override
  String get agentChat_toolQueueImageTask => '画像タスクをキューに追加';

  @override
  String get agentChat_toolInterrogateImage => '画像プロンプトを解析';

  @override
  String get agentChat_toolRecentImages => '最近の画像を表示';

  @override
  String get agentChat_toolInspectImages => '画像を確認';

  @override
  String get agentChat_toolDisplayImages => '画像を表示';

  @override
  String get agentChat_toolResult => '結果';

  @override
  String get agentChat_toolGenerationStatus => '生成状態を確認';

  @override
  String get agentChat_toolGetGenerationSettings => '生成設定を表示';

  @override
  String get agentChat_toolUpdateGenerationSettings => '生成設定を更新';

  @override
  String get agentChat_toolGetGenerationSourceImage => 'i2i の元画像を表示';

  @override
  String get agentChat_toolSetGenerationSourceImage => 'i2i の元画像を読み込み';

  @override
  String get agentChat_toolClearGenerationSourceImage => 'i2i の元画像を削除';

  @override
  String get agentChat_toolUpdateGenerationSourceSettings => 'i2i の強度を調整';

  @override
  String get agentChat_toolPromptState => 'プロンプト状態を表示';

  @override
  String get agentChat_toolSetPositivePrompt => 'ポジティブプロンプトを設定';

  @override
  String get agentChat_toolSetNegativePrompt => 'ネガティブプロンプトを設定';

  @override
  String get agentChat_toolAddCharacter => 'キャラクターを追加';

  @override
  String get agentChat_toolUpdateCharacter => 'キャラクターを更新';

  @override
  String get agentChat_toolRemoveCharacter => 'キャラクターを削除';

  @override
  String get agentChat_toolReadSkill => 'スキルを読み込む';

  @override
  String get agentChat_toolReadSkillResource => 'スキルリソースを読み込む';

  @override
  String get agentChat_toolSkillDiagnostics => 'スキル診断を表示';

  @override
  String get agentChat_toolReloadSkills => 'スキルを再読み込み';

  @override
  String get agentChat_toolSearchTags => 'タグを検索';

  @override
  String get agentChat_toolReadFile => 'ファイルを読み込む';

  @override
  String get agentChat_toolWebSearch => 'ウェブを検索';

  @override
  String get agentChat_toolWebRead => 'ウェブページを読み込む';

  @override
  String get agentChat_toolApplication => 'アプリデータを変更';

  @override
  String get agentChat_toolGallery => 'ギャラリーを使用';

  @override
  String get agentChat_toolReferenceLibrary => '参照ライブラリを使用';

  @override
  String get agentChat_toolPrepareGeneration => '生成タスクを準備';

  @override
  String get agentChat_toolInspectGeneration => '生成ドラフトを表示';

  @override
  String get agentChat_toolUpdateGeneration => '生成ドラフトを更新';

  @override
  String get agentChat_toolCancelGeneration => '生成ドラフトをキャンセル';

  @override
  String get agentChat_toolSubmitGeneration => '生成タスクを送信';

  @override
  String get agentChat_toolUpscaleImage => '画像を拡大';

  @override
  String get agentChat_toolCreateInpaint => '手動インペイントドラフトを作成';

  @override
  String get agentChat_toolListInpaint => 'インペイントドラフト一覧を表示';

  @override
  String get agentChat_toolInspectInpaint => 'インペイントドラフトを表示';

  @override
  String get agentChat_toolCancelInpaint => 'インペイントドラフトをキャンセル';

  @override
  String get agentChat_toolReeditInpaint => 'インペイントドラフトを再編集';

  @override
  String get agentChat_toolSubmitInpaint => 'インペイントタスクを送信';

  @override
  String get agentChat_toolCreateInpaintMask => 'インペイントマスクを作成';

  @override
  String get agentChat_toolExpandInpaintCanvas => 'キャンバスを拡張';

  @override
  String get agentChat_toolLoadInpaintPanel => 'インペイントドラフトをパネルに読み込む';

  @override
  String get agentChat_manualInpaintTitle => '手動インペイント';

  @override
  String get agentChat_manualInpaintComplete => '完了してエージェントに戻る';

  @override
  String get agentChat_resourceUnavailable => '利用できません';

  @override
  String get agentChat_addResource => 'Agent に送信';

  @override
  String get agentChat_resourceAdded => 'Agent の入力欄に追加しました';

  @override
  String agentChat_addResourceFailed(String error) {
    return '参照の追加に失敗しました：$error';
  }

  @override
  String agentChat_approvalEstimatedAnlas(int cost) {
    return '推定コスト：$cost Anlas';
  }

  @override
  String agentChat_approvalFileTarget(String path) {
    return 'ファイルを書き込みます：$path';
  }

  @override
  String get agentChat_needSetup =>
      'チャットモデルが未設定です。先に設定でツール呼び出しに対応したプロバイダーを追加してください。';

  @override
  String get agentChat_heroTitle => '今日は何をしますか？';

  @override
  String get agentChat_heroSubtitle => 'キャラクタープロンプトの準備、アイデアの整理、設定の調整ができます。';

  @override
  String get agentChat_moreActions => '操作メニュー';

  @override
  String get agentChat_compact => 'コンテキスト圧縮';

  @override
  String get agentChat_compacting => 'コンテキストを圧縮中…';

  @override
  String agentChat_compactDone(String before, String after) {
    return 'コンテキストを圧縮しました：$before → $after';
  }

  @override
  String get agentChat_compactNotNeeded => '現在のコンテキストは圧縮の必要がありません';

  @override
  String get agentChat_compactBusy => '応答の生成中です。完了後に圧縮してください';

  @override
  String get agentChat_compactUnavailable => 'コンテキスト使用量が取得できず、圧縮できません';

  @override
  String agentChat_compactFailed(String error) {
    return 'コンテキストの圧縮に失敗しました：$error';
  }

  @override
  String get agentChat_requestFailed => 'リクエストに失敗しました。もう一度お試しください。';

  @override
  String get agentChat_errorDetails => 'エラーの詳細';

  @override
  String agentChat_autoRetryCountdown(
    int attempt,
    int maxAttempts,
    int seconds,
  ) {
    return '自動再試行 $attempt/$maxAttempts：$seconds 秒後に開始';
  }

  @override
  String agentChat_autoRetryStarting(int attempt, int maxAttempts) {
    return '自動再試行中 $attempt/$maxAttempts…';
  }

  @override
  String agentChat_autoRetryExhausted(int count) {
    return '自動再試行 $count 回';
  }

  @override
  String get agentChat_modelLabel => 'モデル';

  @override
  String get agentChat_modelPickerTitle => 'モデルを選択';

  @override
  String get agentChat_searchModels => 'モデルを検索';

  @override
  String get agentChat_searchModelsHint => 'モデル名、ID、またはプロバイダー';

  @override
  String get agentChat_clearModelSearch => 'モデル検索をクリア';

  @override
  String get agentChat_noModelResults => '検索条件に一致するモデルはありません。';

  @override
  String get agentChat_noModel => 'モデル未設定';

  @override
  String get agentChat_untitled => '新しいチャット';

  @override
  String get agentChat_renameHint => 'チャット名';

  @override
  String get agentChat_suggestion1 => '現在の生成設定を確認';

  @override
  String get agentChat_suggestion2 => 'ギャラリーからプロンプトを整理';

  @override
  String get agentChat_suggestion3 => 'キャラクタータグを改善';

  @override
  String get agentChat_permissionMode => 'Agent 権限';

  @override
  String get agentChat_permissionSafe => 'セーフ';

  @override
  String get agentChat_permissionSafeDescription => '副作用のないツールのみ実行';

  @override
  String get agentChat_permissionAsk => '確認';

  @override
  String get agentChat_permissionAskDescription => '機密性の高い操作の前に確認';

  @override
  String get agentChat_permissionFull => 'フルアクセス';

  @override
  String get agentChat_permissionFullDescription =>
      '保存データの削除と Anlas 消費時のみ確認、ワークスペース外も許可';

  @override
  String get agentChat_permissionAutopilot => '全自動';

  @override
  String get agentChat_permissionAutopilotDescription =>
      'Anlas 消費は確認なし。保存データの削除と高コストしきい値到達時のみ確認';

  @override
  String agentChat_approvalTitle(Object toolName) {
    return '$toolName の実行を許可しますか？';
  }

  @override
  String get agentChat_approvalDescription =>
      'このツールはローカルデータの読み取り、アプリ状態の変更、または料金の発生を伴う可能性があります。';

  @override
  String get agentChat_approvalAllow => '今回のみ許可';

  @override
  String get agentChat_approvalDeny => '拒否';

  @override
  String mcpApproval_title(Object client) {
    return '外部エージェント $client が承認を求めています';
  }

  @override
  String mcpApproval_expiresIn(Object seconds) {
    return '$seconds 秒後に自動的に拒否します';
  }

  @override
  String get mcpApproval_unknownClient => '不明なクライアント';

  @override
  String get generation_failedStreamSnapshot => 'スナップショットが失敗しました';

  @override
  String get generation_failedStreamSnapshotHint =>
      '生成が完了しませんでした。最後のプレビュー フレームのみが保持されます。保存したり、お気に入りに登録したり、画像ワークフローに使用したりすることはできません。';

  @override
  String get generation_noHistory => '履歴レコードがありません';

  @override
  String get generation_clearHistory => '履歴をクリア';

  @override
  String get generation_clearHistoryConfirm =>
      'すべての履歴レコードをクリアしてもよろしいですか?この操作は元に戻すことができません。';

  @override
  String get generation_deleteImageConfirm => 'この画像を履歴から削除しますか？この操作は元に戻せません。';

  @override
  String generation_deleteImageWithFileConfirm(Object fileName) {
    return 'この画像を履歴から削除し、ローカルギャラリーのファイル「$fileName」も完全に削除しますか？この操作は元に戻せません。';
  }

  @override
  String generation_deleteImagesConfirm(Object count) {
    return '選択した $count 枚の画像を履歴から削除しますか？この操作は元に戻せません。';
  }

  @override
  String generation_deleteImagesWithFilesConfirm(
    Object count,
    Object fileCount,
  ) {
    return '選択した $count 枚の画像を履歴から削除し、そのうちローカルギャラリーに保存済みの $fileCount 個のファイルも完全に削除しますか？この操作は元に戻せません。';
  }

  @override
  String get generation_deleteConfirmSkipForSession => 'アプリを再起動するまで確認しない';

  @override
  String generation_deleteImageFilesFailed(Object count, Object error) {
    return '履歴からは削除しましたが、$count 個のローカルファイルを削除できませんでした：$error';
  }

  @override
  String get generation_model => 'モデル';

  @override
  String get generation_modelMode => 'モード';

  @override
  String get generation_modelModeAnime => 'アニメ';

  @override
  String get generation_modelModeFurry => 'ケモノ';

  @override
  String get generation_effort => '生成モード';

  @override
  String get generation_effortMedium => '節約';

  @override
  String get generation_effortHigh => '通常';

  @override
  String get generation_effortUnavailableHint => '節約モードでは使用しません';

  @override
  String get generation_effortNegativeLocked => '節約モードでは送信しません';

  @override
  String generation_effortNegativeLockedHint(Object ucPreset) {
    return '節約モードでは除外したい要素を送信せず、「$ucPreset」除外したい要素プリセットのみを使用します。入力内容は保持され、通常モードに戻すと再び使用されます';
  }

  @override
  String generation_opusUsageRemaining(Object percent) {
    return 'Opus 無料生成の残り $percent%';
  }

  @override
  String generation_opusUsageEstimate(Object count) {
    return 'あと約 $count 枚生成可能';
  }

  @override
  String generation_opusUsageRefillRate(Object percent, Object count) {
    return '現在は 1 日あたり $percent% 回復（約 $count 枚）';
  }

  @override
  String get generation_opusUsageRefillPaused => '最大 100% まで自動回復します';

  @override
  String get generation_opusUsageExhausted =>
      'Opus の無料枠を使い切りました。回復するまで V5 の生成には Anlas を消費します。';

  @override
  String get generation_opusUsagePoolsTitle => 'Opus 無料生成の残り枠';

  @override
  String generation_opusUsageRegularPool(Object percent) {
    return '通常枠 $percent%';
  }

  @override
  String generation_opusUsageExtraPool(Object percent) {
    return '追加利用枠 +$percent%（回復しません）';
  }

  @override
  String generation_opusUsageCombinedEstimate(Object count) {
    return '合計であと約 $count 枚生成可能';
  }

  @override
  String get generation_imageSize => '画像サイズ';

  @override
  String get generation_transparentBackground => '透過背景';

  @override
  String generation_e2eUpscaleHint(Object size) {
    return 'サーバー出力 $size';
  }

  @override
  String get generation_sampler => 'サンプラー';

  @override
  String generation_steps(Object steps) {
    return 'ステップ: $steps';
  }

  @override
  String get generation_stepsLabel => 'ステップ';

  @override
  String generation_cfgScale(Object scale) {
    return 'CFG スケール: $scale';
  }

  @override
  String get generation_cfgScaleLabel => 'CFG スケール';

  @override
  String get generation_seed => 'シード';

  @override
  String get generation_previewApplySeed => '表示中の画像のシードを使う';

  @override
  String get generation_imageComparison => '比較';

  @override
  String get generation_imageComparisonHint => '生成画像と今回の結果の元画像を比較します';

  @override
  String get generation_imageComparisonDivider => '画像比較の分割線';

  @override
  String get generation_transparencyBackgroundTitle => '透過部分の表示';

  @override
  String get generation_transparencyChecker => 'テーマに合わせたチェック模様';

  @override
  String get generation_transparencyCheckerLight => '明るいチェック模様';

  @override
  String get generation_transparencyCheckerDark => '暗いチェック模様';

  @override
  String get generation_transparencyNone => 'なし';

  @override
  String get generation_transparencyBlack => '黒';

  @override
  String get generation_transparencyWhite => '白';

  @override
  String get generation_transparencyGray => 'グレー';

  @override
  String get generation_transparencyRed => '赤';

  @override
  String get generation_transparencyGreen => '緑';

  @override
  String get generation_transparencyBlue => '青';

  @override
  String get generation_transparencyCustom => 'カスタムカラー';

  @override
  String get generation_seedRandom => 'ランダム';

  @override
  String get generation_seedLock => 'ロックシード';

  @override
  String get generation_seedUnlock => 'シードのロックを解除する';

  @override
  String get generation_advancedOptions => '詳細オプション';

  @override
  String get generation_smea => 'SMEA';

  @override
  String get generation_smeaSubtitle => '大きな画像の生成品質を向上させます';

  @override
  String get generation_smeaDyn => 'SMEA DYN';

  @override
  String get generation_smeaDescription =>
      '特定の画像サイズを超えると、高解像度サンプラーが自動的に使用されます。';

  @override
  String generation_cfgRescale(Object value) {
    return 'CFG リスケール: $value';
  }

  @override
  String get generation_cfgRescaleLabel => 'CFG リスケール';

  @override
  String get generation_noiseSchedule => 'ノイズスケジュール';

  @override
  String get prompt_positive => 'プロンプト';

  @override
  String get prompt_negative => '除外したい要素';

  @override
  String get prompt_positivePrompt => 'プロンプト';

  @override
  String get prompt_negativePrompt => '除外したい要素';

  @override
  String get prompt_mainPositive => 'メイン プロンプト (正)';

  @override
  String get prompt_mainNegative => 'メインプロンプト (除外したい要素)';

  @override
  String get prompt_characterPrompts => '複数キャラクターのプロンプト';

  @override
  String get prompt_finalPrompt => '最終的な有効なプロンプト';

  @override
  String get prompt_finalNegative => '最終有効な除外したい要素';

  @override
  String get prompt_composition => 'プロンプトの構成';

  @override
  String get prompt_expandFull => '全文を展開';

  @override
  String get prompt_collapseFull => '全文を折りたたむ';

  @override
  String prompt_importedCharacters(int count) {
    return '$count キャラクターをインポートしました';
  }

  @override
  String get prompt_characterPromptReplaced => 'キャラクタープロンプトを置き換えました';

  @override
  String prompt_characterPromptAppended(Object count) {
    return 'キャラクタープロンプトを追加しました ($count キャラクター)';
  }

  @override
  String prompt_smartDecomposedWithCharacters(Object count) {
    return 'メインプロンプト + $count キャラクターに分解';
  }

  @override
  String get prompt_appliedToMainPrompt => 'メイン プロンプトに適用されます';

  @override
  String get prompt_resizeHeight => 'ドラッグで高さを調整、ダブルクリックまたは Home キーで自動調整に戻す';

  @override
  String get prompt_inputPrompt => '生成したい画像を説明';

  @override
  String get prompt_describeImage => '生成したい画像を説明してください...';

  @override
  String get prompt_describeImageWithHint =>
      '画像を説明するプロンプトを入力し、< と入力してライブラリを参照し、タグのオートコンプリートをサポートします';

  @override
  String get prompt_searchHint => '検索プロンプト';

  @override
  String prompt_searchMatchCount(Object current, Object total) {
    return '$current / $total';
  }

  @override
  String get prompt_searchPrevious => '前の一致';

  @override
  String get prompt_searchNext => '次の一致';

  @override
  String get prompt_searchClose => '検索を閉じる';

  @override
  String get prompt_replaceHint => '置換後の文字列';

  @override
  String get prompt_replaceToggle => '置換欄の表示切り替え';

  @override
  String get prompt_replaceCurrent => '現在の一致を置換（Enter）';

  @override
  String get prompt_replaceAll => 'すべて置換（Ctrl+Enter）';

  @override
  String prompt_replaceAllDone(Object count) {
    return '$count 件を置換しました';
  }

  @override
  String get promptAssistant_needPrompt => 'アシスタントを使用する前にプロンプトを入力してください';

  @override
  String promptAssistant_requestFailed(Object error) {
    return 'アシスタントのリクエストが失敗しました: $error';
  }

  @override
  String get promptAssistant_enableAssistant => 'Prompt Assistant を有効にする';

  @override
  String get promptAssistant_desktopOverlay => 'デスクトップ右下のオーバーレイ';

  @override
  String get kritaBridge_busyGenerating =>
      'Krita Bridge で生成中です。現在のタスクが完了するまで待ってください。';

  @override
  String get prompt_negativeFixedTagPrefix => '除外したい要素固定タグプレフィックス';

  @override
  String get prompt_negativeFixedTagSuffix => '除外したい要素固定タグサフィックス';

  @override
  String get prompt_unwantedContent => '画像に含めたくないコンテンツ...';

  @override
  String get prompt_smartAutocomplete => 'スマート オートコンプリート';

  @override
  String get prompt_smartAutocompleteSubtitle => '入力中にタグの候補を表示します';

  @override
  String get prompt_autoFormat => '自動フォーマット';

  @override
  String get prompt_autoFormatSubtitle => '空白の設定に従ってカンマとタグを整え、改行と引用符内の文字を保持します';

  @override
  String get prompt_replaceUnderscores => 'タグのアンダースコアを空白にする';

  @override
  String get prompt_replaceUnderscoresSubtitle =>
      '補完の挿入と自動フォーマットで共通の設定です。顔文字のアンダースコアは保持します';

  @override
  String get prompt_highlightEmphasis => 'ハイライトの強調';

  @override
  String get prompt_highlightEmphasisSubtitle => '括弧と重みの構文を強調表示します';

  @override
  String get prompt_sdSyntaxAutoConvert => 'SD 構文自動変換';

  @override
  String get prompt_sdSyntaxAutoConvertSubtitle =>
      'フォーカスが外れたときに SD ウェイト構文を NAI 形式に変換します';

  @override
  String get prompt_separateNumericWeightClosing => '数字末尾タグの後に空白';

  @override
  String get prompt_separateNumericWeightClosingSubtitle =>
      'year_2025:: が新しいウェイトとして読まれないよう :: の前に空白を入れます';

  @override
  String get prompt_resolveAliasOnCopy => 'コピー時に単語ライブラリを展開';

  @override
  String get prompt_resolveAliasOnCopySubtitle =>
      'コピーまたは切り取り時に <ライブラリ名> をその内容に置き換えます';

  @override
  String get prompt_detectMultiCharacterOnPaste => '貼り付け時に複数キャラクターを検出';

  @override
  String get prompt_detectMultiCharacterOnPasteSubtitle =>
      '| や COUPLE などの複数キャラクター構文を貼り付けたときにキャラクターのインポートを提案します';

  @override
  String get prompt_cooccurrenceRecommendation => '共起タグの推奨事項';

  @override
  String get prompt_cooccurrenceRecommendationSubtitle =>
      'タグ確定後に自動表示。Ctrl+Shift+Space または Ctrl+クリックでも表示できます';

  @override
  String get prompt_regexRulesManage => '正規表現置換ルール…';

  @override
  String prompt_regexRulesCount(int count) {
    return '$count 件のルールを設定済み';
  }

  @override
  String prompt_regexReplaceApplied(int count) {
    return '正規表現置換 $count 件';
  }

  @override
  String prompt_regexInvalidRules(Object names) {
    return '無効な正規表現ルールをスキップしました: $names';
  }

  @override
  String get regexRules_title => '正規表現置換ルール';

  @override
  String get regexRules_hint =>
      'ルールはプロンプト全体に順番に適用され、SD 変換と自動フォーマットより先に実行されます。置換文字列では \$1、\$2 でキャプチャグループを参照できます。';

  @override
  String get regexRules_empty => 'ルールがありません。下のボタンから作成してください';

  @override
  String get regexRules_add => 'ルールを新規作成';

  @override
  String get regexRules_unnamed => '名称未設定のルール';

  @override
  String get regexRules_invalidBadge => '無効';

  @override
  String get regexRules_deleteConfirmTitle => 'ルールを削除';

  @override
  String regexRules_deleteConfirmMessage(Object name) {
    return '「$name」を削除しますか？この操作は取り消せません。';
  }

  @override
  String get regexRules_newTitle => 'ルールを新規作成';

  @override
  String get regexRules_editTitle => 'ルールを編集';

  @override
  String get regexRules_nameLabel => 'ルール名（任意）';

  @override
  String get regexRules_nameHint => '例: 髪色の表記を統一';

  @override
  String get regexRules_patternLabel => 'マッチ（正規表現）';

  @override
  String get regexRules_patternHint => '例: \\bblue[ _]hair\\b';

  @override
  String get regexRules_replacementLabel => '置換後';

  @override
  String get regexRules_replacementHint => '例: aqua hair';

  @override
  String get regexRules_caseSensitive => '大文字と小文字を区別する';

  @override
  String get regexRules_patternRequired => 'マッチ内容を空にはできません';

  @override
  String regexRules_patternInvalid(Object error) {
    return '正規表現が無効です: $error';
  }

  @override
  String get regexRules_testTitle => 'テスト';

  @override
  String get regexRules_testInputHint => 'プロンプトを貼り付けて結果を確認';

  @override
  String get regexRules_testNoChange => '変化なし';

  @override
  String get regexRules_testNoRules => '有効なルールがありません';

  @override
  String get prompt_formatted => 'フォーマット済み';

  @override
  String get prompt_numericWeightClosingSeparated => 'ウェイトの区切りに空白を追加';

  @override
  String get image_save => '保存';

  @override
  String get image_copy => 'コピー';

  @override
  String get image_upscale => '拡大';

  @override
  String get image_saveToLibrary => 'ライブラリに保存';

  @override
  String image_imageSaved(Object path) {
    return '画像は次の場所に保存されました: $path';
  }

  @override
  String image_saveFailed(Object error) {
    return '保存に失敗しました: $error';
  }

  @override
  String get image_copiedToClipboard => 'クリップボードにコピーされました';

  @override
  String image_copyFailed(Object error) {
    return 'コピーに失敗しました: $error';
  }

  @override
  String get config_newPreset => '新しいプリセット';

  @override
  String get config_deletePreset => 'プリセットを削除';

  @override
  String get img2img_title => 'Image2Image';

  @override
  String get img2img_enabled => '有効';

  @override
  String get img2img_sourceImage => 'ソース画像';

  @override
  String get img2img_strength => '強度';

  @override
  String get img2img_strengthHint => '値が高いほど、元画像との差が大きくなります';

  @override
  String get img2img_noise => 'ノイズ';

  @override
  String get img2img_noiseHint => 'ノイズを追加してバリエーションを増やします';

  @override
  String get img2img_clearSettings => 'Image2Image 設定をクリア';

  @override
  String get img2img_changeImage => '画像の変更';

  @override
  String get img2img_removeImage => '画像を削除';

  @override
  String img2img_selectFailed(Object error) {
    return '画像の選択に失敗しました: $error';
  }

  @override
  String get img2img_editImage => '画像を編集';

  @override
  String get img2img_editApplied => '編集された画像が新しいソース画像になりました';

  @override
  String get img2img_uploadImage => '画像をアップロード';

  @override
  String get img2img_drawSketch => 'スケッチを描く';

  @override
  String get img2img_inpaint => 'インペイント';

  @override
  String get img2img_inpaintStrength => 'インペイント強度';

  @override
  String get img2img_inpaintStrengthHint =>
      '値を高くすると、マスクされた領域が現在のソース イメージからさらに離れます。';

  @override
  String get img2img_inpaintPendingHint =>
      '「インペイント」をクリックしてキャンバスを開き、ブラシ、消しゴム、選択ツールで再描画したい領域を指定します。その後ここに戻り、メインの生成ボタンを使用します。';

  @override
  String get img2img_inpaintReadyHint =>
      'マスクを読み込みました。次回の生成では、マスクされた領域のみを再描画します。';

  @override
  String get img2img_inpaintMaskReady => 'インペイントマスクの準備ができました';

  @override
  String get img2img_generateVariations => 'バリエーションの生成';

  @override
  String get img2img_directorTools => 'ディレクターツール';

  @override
  String get img2img_directorToolsHint =>
      'ディレクターツールを通じて現在のソース イメージを送信します。結果の準備ができたら、それを新しいソース イメージとして再度適用できます。';

  @override
  String get img2img_directorPrompt => '追加のプロンプト';

  @override
  String get img2img_directorPromptHint => '任意。求める仕上がりを補足します';

  @override
  String img2img_directorRun(Object tool) {
    return '$tool を実行します';
  }

  @override
  String get img2img_directorRunning => '処理中...';

  @override
  String get img2img_directorConfirmTitle => 'Anlas 消費の確認';

  @override
  String img2img_directorConfirmContent(Object tool, int cost) {
    return '$tool の実行には推定 $cost Anlas が必要です。続行しますか？';
  }

  @override
  String get img2img_directorResult => '結果';

  @override
  String img2img_directorResultReady(Object tool) {
    return '$tool が完了しました';
  }

  @override
  String img2img_directorResultSaveFailed(Object tool) {
    return '$tool が完了しましたが、結果を保存できませんでした';
  }

  @override
  String img2img_directorResultSelectedSaveFailed(
    Object tool,
    int failed,
    int total,
  ) {
    return '$tool が完了しましたが、選択中の結果を保存できませんでした ($total 件中 $failed 件失敗)';
  }

  @override
  String img2img_directorResultPartiallySaved(
    Object tool,
    int failed,
    int total,
  ) {
    return '$tool が完了しましたが、$total 件中 $failed 件の結果を保存できませんでした';
  }

  @override
  String get img2img_directorApplied => 'ディレクターツールの結果を新しいソース イメージとして適用しました';

  @override
  String get img2img_directorResultMasked => 'マスク切り抜き';

  @override
  String get img2img_directorResultGenerated => '生成';

  @override
  String get img2img_directorResultBlend => 'ブレンド';

  @override
  String img2img_directorResultNumbered(int index) {
    return '結果 $index';
  }

  @override
  String img2img_directorResultWithVariant(String result, String variant) {
    return '$result · $variant';
  }

  @override
  String get img2img_directorDefry => 'デフライ';

  @override
  String get img2img_directorDefryHint => '結果のノイズまたは過飽和を低減します (0 = オフ、5 = 最大)';

  @override
  String get img2img_directorEmotionLevel => '感情レベル';

  @override
  String get img2img_directorEmotionLevelHint =>
      '値が大きいほど感情が弱くなります (0 = 通常、5 = 最も弱い)';

  @override
  String get img2img_directorEmotionMood => '感情';

  @override
  String get img2img_directorEmotionNeutral => '普通';

  @override
  String get img2img_directorEmotionHappy => '嬉しい';

  @override
  String get img2img_directorEmotionSad => '悲しい';

  @override
  String get img2img_directorEmotionAngry => '怒り';

  @override
  String get img2img_directorEmotionScared => '怖い';

  @override
  String get img2img_directorEmotionSurprised => '驚き';

  @override
  String get img2img_directorEmotionTired => '疲れ';

  @override
  String get img2img_directorEmotionExcited => 'ワクワク';

  @override
  String get img2img_directorEmotionNervous => '緊張';

  @override
  String get img2img_directorEmotionThinking => '考え中';

  @override
  String get img2img_directorEmotionConfused => '困惑';

  @override
  String get img2img_directorEmotionShy => '照れ';

  @override
  String get img2img_directorEmotionDisgusted => '嫌悪';

  @override
  String get img2img_directorEmotionSmug => 'ドヤ顔';

  @override
  String get img2img_directorEmotionBored => '退屈';

  @override
  String get img2img_directorEmotionLaughing => '大笑い';

  @override
  String get img2img_directorEmotionIrritated => 'イライラ';

  @override
  String get img2img_directorEmotionAroused => '興奮';

  @override
  String get img2img_directorEmotionEmbarrassed => '恥ずかしい';

  @override
  String get img2img_directorEmotionWorried => '心配';

  @override
  String get img2img_directorEmotionLove => '愛情';

  @override
  String get img2img_directorEmotionDetermined => '決意';

  @override
  String get img2img_directorEmotionHurt => '傷つく';

  @override
  String get img2img_directorEmotionPlayful => 'いたずら';

  @override
  String get img2img_directorApplyAsSource => 'ソースとして使用';

  @override
  String get img2img_directorSourceImage => 'ソース画像';

  @override
  String get img2img_variationsStarted => 'バリエーションを生成しています...';

  @override
  String get img2img_directorRemoveBackground => '背景の除去';

  @override
  String get img2img_directorLineArt => '線画';

  @override
  String get img2img_directorSketch => 'スケッチ';

  @override
  String get img2img_directorColorize => 'カラー化';

  @override
  String get img2img_directorEmotion => '感情';

  @override
  String get img2img_directorDeclutter => 'デクラッター';

  @override
  String get img2img_directorPixelSnap => 'ピクセルスナップ';

  @override
  String get img2img_directorPixelSnapHint =>
      'すべてこの PC 上で処理します。Anlas も通信も不要です。大きな画像では数秒かかります。';

  @override
  String get img2img_directorPixelSnapPalette => 'パレット化';

  @override
  String get img2img_directorPixelSnapPaletteOff => 'オフ';

  @override
  String get img2img_directorPixelSnapPaletteAuto => '自動';

  @override
  String get img2img_directorPixelSnapPaletteCustom => 'カスタム';

  @override
  String get img2img_directorPixelSnapColors => '色数';

  @override
  String get img2img_directorPixelSnapAvoidOverRefining => '細かくしすぎない';

  @override
  String get img2img_directorPixelSnapAvoidOverRefiningOn =>
      '検出したピクセルサイズを常に維持します。';

  @override
  String get img2img_directorPixelSnapAvoidOverRefiningOff =>
      '画像により適している場合、より細かいピクセルサイズを使用することがあります。';

  @override
  String get img2img_directorPixelSnapUpscale => 'アップスケール';

  @override
  String get img2img_directorPixelSnapUpscaleOn => '結果を元の画像とほぼ同じサイズまで拡大し直します。';

  @override
  String get img2img_directorPixelSnapUpscaleOff => '結果をスナップ後のピクセルサイズのまま保持します。';

  @override
  String img2img_directorPixelSnapSummary(int width, int height, int colors) {
    return '$width×$height ピクセル · $colors 色';
  }

  @override
  String img2img_directorPixelSnapSummaryNoPalette(int width, int height) {
    return '$width×$height ピクセル';
  }

  @override
  String get img2img_directorPixelSnapNoGrid =>
      'この画像には繰り返しのピクセルグリッドが見つかりませんでした。';

  @override
  String get img2img_directorPixelSnapBlank => 'この画像は全体が透明です。';

  @override
  String get img2img_directorPixelSnapDownscaled =>
      'サイズ上限を超えているため、縮小してから解析しました。';

  @override
  String get img2img_directorCancel => 'キャンセル';

  @override
  String get img2img_directorStageAnalyzing => '画像を解析中';

  @override
  String get img2img_directorStageSearchingPitch => 'ピクセルサイズを探索中';

  @override
  String get img2img_directorStageRefiningGrid => 'グリッドを調整中';

  @override
  String get img2img_directorStageFinishing => '結果を生成中';

  @override
  String get img2img_enhance => '品質向上';

  @override
  String get img2img_enhanceHint =>
      '品質向上は、潜在スペースでソース画像を拡大して再生成する間、現在のプロンプトを使用し続けます。';

  @override
  String get img2img_enhanceMagnitude => '大きさ';

  @override
  String get img2img_enhanceShowIndividualSettings => '個別設定を表示';

  @override
  String get img2img_enhanceUpscaleAmount => '画像の拡大率';

  @override
  String get img2img_enhanceScaleMax => '最大';

  @override
  String get img2img_focusedInpaint => 'Focused インペイント';

  @override
  String get img2img_focusedInpaintEnabledHint =>
      '有効になりました。インペイント エディターの左上のコントロールからフォーカス エリアと最小コンテキスト エリアを調整します。';

  @override
  String get img2img_focusedInpaintDisabledHint =>
      '通常のインペイントがデフォルトです。Focused インペイントを使うには、インペイントエディター左上のコントロールから有効にし、フォーカスエリアを描画します。';

  @override
  String get img2img_disabled => '無効';

  @override
  String get img2img_novelAiCloudUpscale => 'NovelAI クラウド拡大 (2x 固定)';

  @override
  String get img2img_comfyuiEnableHint =>
      'まず、[設定] > [ComfyUI] で ComfyUI を有効にして接続します。';

  @override
  String get img2img_upscaleMode => '拡大モード';

  @override
  String get img2img_upscaleRegularModel => 'レギュラーモデル';

  @override
  String get img2img_upscaleModel => '拡大モデル';

  @override
  String get img2img_noSeedvr2Models =>
      '利用可能な SeedVR2 モデルが見つかりません。モデル一覧を更新し、ComfyUI ネイティブの models/diffusion_models と models/vae、または SeedVR2 カスタムノードのモデルフォルダーを確認してください。';

  @override
  String get img2img_noRegularUpscaleModels =>
      '通常の拡大モデルが見つかりません。モデルリストを更新するか、models/upscale_models を確認してください。';

  @override
  String get img2img_useNativeSeedvr2Workflow =>
      'ComfyUI ネイティブ SeedVR2 の 1 ステップ拡大ワークフローを使用します。';

  @override
  String get img2img_useSeedvr2TiledWorkflow =>
      'SeedVR2TilingUpscaler のタイル状の拡大ワークフローを使用します。';

  @override
  String get img2img_useSeedvr2Workflow => 'SeedVR2VideoUpscaler ワークフローの使用。';

  @override
  String get img2img_useRegularUpscaleWorkflow =>
      'UpscaleModelLoader + ImageUpscaleWithModel を使用し、Lanczos でターゲット スケールに修正します。';

  @override
  String get img2img_useRtxUpscaleWorkflow =>
      'RTX ビデオ超解像度を使用します。モデルの選択は必要ありません。';

  @override
  String get img2img_refreshModelList => 'モデルリストを更新';

  @override
  String get img2img_startUpscale => '拡大を開始';

  @override
  String get img2img_novelAiUpscaleComplete => 'NovelAI 拡大が完了しました';

  @override
  String img2img_upscaleComplete(Object width, Object height) {
    return '拡大が完了しました (${width}x$height)';
  }

  @override
  String img2img_regularUpscaleComplete(Object width, Object height) {
    return '通常モデルの拡大が完了しました (${width}x$height)';
  }

  @override
  String img2img_rtxUpscaleComplete(Object width, Object height) {
    return 'RTX 拡大が完了しました (${width}x$height)';
  }

  @override
  String get img2img_noAvailableSeedvr2Model => '利用可能な SeedVR2 モデルが選択されていません';

  @override
  String get img2img_noAvailableRegularUpscaleModel =>
      '利用可能な通常の拡大モデルが選択されていません';

  @override
  String get img2img_decodeSourceFailed => 'ソース画像のデコードに失敗しました';

  @override
  String get img2img_metricSpeed => '速度';

  @override
  String get img2img_metricVram => 'VRAM';

  @override
  String get img2img_metricQuality => '品質';

  @override
  String get img2img_seedvr2Engine => 'SeedVR2 エンジン';

  @override
  String get img2img_seedvr2EngineAuto => '自動';

  @override
  String get img2img_seedvr2EngineNative => 'ネイティブ';

  @override
  String get img2img_seedvr2EngineLegacy => '互換ノード';

  @override
  String get img2img_seedvr2EngineResolvedNative =>
      'ComfyUI ネイティブの SeedVR2 を使用しています。';

  @override
  String get img2img_seedvr2EngineResolvedLegacy =>
      'インストール済みの SeedVR2 カスタムノードを使用しています。';

  @override
  String get img2img_seedvr2EngineUnavailable =>
      '選択した SeedVR2 エンジンまたは必要なモデルを利用できません。モデル一覧を更新するか、エンジンを切り替えてください。';

  @override
  String get img2img_seedvr2VaeTileHint =>
      'SeedVR2 VAE のエンコードとデコードに使用するタイルサイズを設定します。';

  @override
  String get img2img_seedvr2UseTiledUpscale => 'タイル状の拡大を使用する';

  @override
  String get img2img_seedvr2UseTiledUpscaleHint =>
      '有効にすると、SeedVR2TilingUpscaler が使用されます。大きな画像や VRAM 負荷が高い場合に推奨します。';

  @override
  String get settings_comfyUiSeedvr2EmbedNaiMetadata =>
      'SeedVR2 の結果に NAI 生成パラメータを書き込む';

  @override
  String get settings_comfyUiSeedvr2EmbedNaiMetadataHint =>
      '既定では無効です。有効にすると、ランチャーの現在のプロンプトと生成パラメータを書き込みます。無効の場合は、ComfyUI から返された PNG メタデータをそのまま保持します。';

  @override
  String get img2img_seedvr2TileSize => 'タイルのサイズ';

  @override
  String get img2img_seedvr2TileSizeHint =>
      'SeedVR2TilingUpscaler tile_width / tile_height も制御します。';

  @override
  String get img2img_seedvr2BlocksToSwap => 'メモリへ退避するブロック数';

  @override
  String get img2img_seedvr2BlocksToSwapHint =>
      'DiT ブロックのうち何個をシステムメモリに置き、推論時に VRAM へ順次転送するかを指定します。大きいほど VRAM を節約できますがメモリを消費し遅くなります。VRAM に余裕がある場合は 0 まで下げられます。メモリ不足エラーが出る場合は上げてください。';

  @override
  String get img2img_upscalePanelOpened => 'Image2Image の拡大パネルを開きました';

  @override
  String get editor_done => '完了';

  @override
  String get editor_tolerance => '許容差';

  @override
  String get editor_intensity => '強度';

  @override
  String get editor_cloneStampSetSource => 'ソースを設定';

  @override
  String get editor_cloneStampSetSourceTooltip =>
      'オンにすると、次にキャンバス上で選んだ位置がソースポイントになります。Alt キーを押しながらキャンバスをクリックしても設定できます。';

  @override
  String get editor_cloneStampPickingHint => 'キャンバス上でクローン元の位置を選びます';

  @override
  String get editor_cloneStampNoSourceHint =>
      'ソースポイントが未設定です。「ソースを設定」をオンにしてから、キャンバス上の位置を選んでください。';

  @override
  String editor_cloneStampSourceReadout(int x, int y) {
    return 'ソースポイント: X $x, Y $y';
  }

  @override
  String get editor_brushPresets => 'ブラシ プリセット';

  @override
  String get editor_size => 'サイズ';

  @override
  String get editor_opacity => '不透明度';

  @override
  String get editor_hardness => '硬度';

  @override
  String get editor_undo => '元に戻す';

  @override
  String get editor_redo => 'やり直し';

  @override
  String get editor_clearLayer => 'クリアレイヤー';

  @override
  String get editor_clearSelection => '選択をクリア';

  @override
  String get editor_resetView => 'ビューをリセット';

  @override
  String get editor_zoom => 'ズーム';

  @override
  String get editor_toolBrush => 'ブラシ';

  @override
  String get editor_toolEraser => '消しゴム';

  @override
  String get editor_toolFill => '塗りつぶし';

  @override
  String get editor_toolMagicWand => 'マジックワンド';

  @override
  String get editor_magicWandMode => '選択方法';

  @override
  String get editor_magicWandSmartObject => 'オブジェクト';

  @override
  String get editor_magicWandColorArea => '色領域';

  @override
  String get editor_magicWandSmartHelp =>
      '選択するオブジェクトをクリックします。初回使用時に MIT Han Lab から約 133 MiB の EfficientViT-SAM L0 モデル（Apache-2.0）をダウンロードし、以後はローカルに保存します。';

  @override
  String get editor_magicWandColorHelp =>
      '近い色の連続領域をクリックします。境界が明瞭なフラット画像に適し、モデルのダウンロードは不要です。';

  @override
  String get editor_magicWandInvert => '結果を反転';

  @override
  String get editor_toolLine => '直線';

  @override
  String get editor_toolRectSelect => '長方形';

  @override
  String get editor_toolEllipseSelect => '楕円';

  @override
  String get editor_toolLassoSelect => 'なげなわ';

  @override
  String get editor_toolColorPicker => 'カラーピッカー';

  @override
  String get editor_toolCloneStamp => 'クローンスタンプ';

  @override
  String get editor_toolBlur => 'ぼかし';

  @override
  String get editor_shortcutUndo => '元に戻す (Ctrl+Z)';

  @override
  String get editor_shortcutRedo => 'やり直し (Ctrl+Y)';

  @override
  String get editor_back => '戻る';

  @override
  String get editor_layers => 'レイヤー';

  @override
  String get editor_loadMask => 'ロードマスク';

  @override
  String get editor_togglePanels => 'パネルの切り替え';

  @override
  String get editor_fillClosedRegion => '閉じた領域を埋める';

  @override
  String get editor_resetMask => 'マスクをリセット';

  @override
  String get editor_zoomIn => 'ズームイン';

  @override
  String get editor_zoomOut => 'ズームアウト';

  @override
  String get editor_fitToWindow => '窓に合わせる';

  @override
  String get editor_viewOptions => 'ビューのオプション';

  @override
  String get editor_menuGroupView => 'ビュー';

  @override
  String get editor_menuGroupCanvas => 'キャンバス';

  @override
  String get editor_tempColorPickerShortcut => 'Alt+クリック: 一時的なカラーピッカー';

  @override
  String get editor_shortcutHelpTitle => 'ショートカット ヘルプ';

  @override
  String get editor_shortcutPaintTools => 'ペイント ツール';

  @override
  String get editor_shortcutSelectionTools => '選択ツール';

  @override
  String get editor_shortcutCanvasView => 'キャンバス ビュー';

  @override
  String get editor_shortcutBrushAdjust => 'ブラシの調整';

  @override
  String get editor_shortcutColors => 'カラー';

  @override
  String get editor_shortcutCanvasActions => 'キャンバスアクション';

  @override
  String get editor_shortcutHistoryActions => '履歴アクション';

  @override
  String get editor_shortcutSelectionActions => '選択アクション';

  @override
  String get editor_shortcutTemporaryColorPicker => '一時的なカラーピッカー';

  @override
  String get editor_shortcutCloneStampSource => 'クローンスタンプのソースを設定';

  @override
  String get editor_shortcutRectSelection => '長方形の選択';

  @override
  String get editor_shortcutEllipseSelection => '楕円の選択';

  @override
  String get editor_shortcutLassoSelection => 'なげなわ選択';

  @override
  String get editor_shortcutMagneticLasso => 'L をもう一度押すとなげなわ選択とマグネット選択を切り替えます';

  @override
  String get editor_shortcut100Zoom => '100% ズーム';

  @override
  String get editor_shortcutFitHeight => '高さに合わせる';

  @override
  String get editor_shortcutFitWidth => '幅に合わせる';

  @override
  String get editor_shortcutRotateLeft15 => '左に 15 度回転';

  @override
  String get editor_shortcutResetRotation => '回転をリセット';

  @override
  String get editor_shortcutRotateRight15 => '右に 15 度回転';

  @override
  String get editor_shortcutFlipHorizontal => '水平方向に反転';

  @override
  String get editor_shortcutWheel => 'マウス ホイール';

  @override
  String get editor_shortcutBrushSmaller => 'ブラシ サイズを小さくします';

  @override
  String get editor_shortcutBrushLarger => 'ブラシ サイズを大きくする';

  @override
  String get editor_shortcutOpacityLower => '不透明度を下げる';

  @override
  String get editor_shortcutOpacityHigher => '不透明度を増やす';

  @override
  String get editor_shortcutDragBrushSize => 'ブラシ サイズを調整する';

  @override
  String get editor_shortcutSwapColors => '前景色と背景色の交換';

  @override
  String get editor_shortcutPanCanvas => 'パン キャンバス';

  @override
  String get editor_shortcutClearSelectionContent => '選択内容をクリア';

  @override
  String get editor_shortcutCancelCurrentAction => '現在のアクションをキャンセルします';

  @override
  String get editor_selectUnlockedLayerWithContent =>
      'コンテンツを含むロック解除されたレイヤーを選択してください';

  @override
  String get editor_readCurrentLayerFailed => '現在のレイヤーの読み取りに失敗しました';

  @override
  String get editor_localEffects => 'ローカル後処理 / エフェクト';

  @override
  String get editor_basicAdjustments => '基本的な調整';

  @override
  String get editor_styleAndRepair => 'スタイルと修復';

  @override
  String get editor_transformCrop => '回転/反転/切り抜き';

  @override
  String get editor_transformCropDescription =>
      'ジオメトリ操作は別のものです。最初にプレビューを生成し、確認後にのみ書き戻します。';

  @override
  String get editor_effectPreviewHint =>
      'プレビューは元の画像を変更しません。「適用」をクリックすると、結果をアクティブなレイヤーに書き込み、アンドゥ履歴に追加します。';

  @override
  String get editor_applyToCurrentLayer => '現在のレイヤーに適用';

  @override
  String editor_oneShotEffectHint(Object effect) {
    return '$effect はワンショット操作であり、強度スライダーはありません。';
  }

  @override
  String editor_effectIntensity(Object effect) {
    return '$effect 強度';
  }

  @override
  String get editor_original => 'オリジナル';

  @override
  String get editor_effectPreview => 'エフェクトのプレビュー';

  @override
  String get editor_effectBrightness => '明るさ';

  @override
  String get editor_effectContrast => 'コントラスト';

  @override
  String get editor_effectSaturation => '彩度';

  @override
  String get editor_effectTemperature => '温度';

  @override
  String get editor_effectGamma => 'ガンマ';

  @override
  String get editor_effectGrayscale => 'グレースケール';

  @override
  String get editor_effectInvert => '反転';

  @override
  String get editor_effectSepia => 'セピア';

  @override
  String get editor_effectDenoise => 'ノイズ除去';

  @override
  String get editor_effectBlur => 'ガウスぼかし';

  @override
  String get editor_effectSharpen => 'シャープにする';

  @override
  String get editor_effectCropToSelection => '選択範囲まで切り抜き';

  @override
  String get editor_cropNeedsSelection =>
      '先に選択範囲を作成してください。選択範囲を囲む矩形内のピクセルだけをその位置のまま残します。';

  @override
  String get editor_effectRotateLeft => '左に 90 度回転';

  @override
  String get editor_effectRotateRight => '右に 90 度回転';

  @override
  String get editor_effectFlipHorizontal => '水平方向に反転';

  @override
  String get editor_effectFlipVertical => '垂直方向に反転';

  @override
  String editor_effectApplied(Object effect) {
    return '適用済み $effect';
  }

  @override
  String editor_applyEffectFailed(Object error) {
    return '効果の適用に失敗しました: $error';
  }

  @override
  String get editor_changeCanvasSize => 'キャンバス サイズの変更';

  @override
  String editor_canvasTooSmall(Object width, Object height) {
    return 'キャンバスのサイズが小さすぎます。最小サイズは $width × $height ピクセルです';
  }

  @override
  String editor_canvasTooLarge(Object width, Object height) {
    return 'キャンバスのサイズが大きすぎます。最大サイズは $width × $height ピクセルです';
  }

  @override
  String editor_canvasResized(Object width, Object height) {
    return 'キャンバスのサイズを $width × $height に変更しました';
  }

  @override
  String editor_canvasResizeFailed(Object error) {
    return 'キャンバスのサイズ変更に失敗しました: $error';
  }

  @override
  String get editor_confirmExitTitle => '終了の確認';

  @override
  String get editor_confirmExitContent => '未保存の変更があります。終了してもよろしいですか?';

  @override
  String get editor_exit => '終了';

  @override
  String get editor_saveAndExit => '保存して終了';

  @override
  String editor_exportFailed(Object error) {
    return 'エクスポートに失敗しました: $error';
  }

  @override
  String get editor_clickInsideClosedRegion => '閉じた領域内をクリックして塗りつぶします。';

  @override
  String get editor_drawClosedMaskOutlineFirst => '最初に閉じたマスクの輪郭を描画します。';

  @override
  String get editor_noClosedRegionAtPosition => 'この位置には充填可能な閉じた領域がありません。';

  @override
  String get editor_generateMaskOverlayFailed => 'マスク オーバーレイの生成に失敗しました';

  @override
  String get editor_maskLayerName => 'マスク';

  @override
  String get editor_updateMaskLayerFailed => 'マスクレイヤーの更新に失敗しました';

  @override
  String get editor_closedRegionFilled => '閉じた領域がマスクとして埋められました。';

  @override
  String editor_fillMaskFailed(Object error) {
    return 'マスクの塗りつぶしに失敗しました: $error';
  }

  @override
  String get editor_magicWandNoSource => 'サンプリング可能な画像レイヤーがありません。';

  @override
  String get editor_magicWandNothingChanged => '選択した領域はすでに透明、またはマスク済みです。';

  @override
  String get editor_magicWandModelPreparing => 'EfficientViT-SAM モデルを確認しています…';

  @override
  String editor_magicWandModelDownloading(int percent) {
    return 'EfficientViT-SAM モデルをダウンロード中：$percent%';
  }

  @override
  String get editor_magicWandModelLoading => 'EfficientViT-SAM モデルを読み込んでいます…';

  @override
  String get editor_magicWandEncoding => '画像内のオブジェクトを解析しています…';

  @override
  String get editor_magicWandSegmenting => 'クリック位置のオブジェクトを分割しています…';

  @override
  String get editor_magicWandPostprocessing => '選択範囲を生成しています…';

  @override
  String editor_magicWandFailed(Object error) {
    return 'マジックワンドに失敗しました: $error';
  }

  @override
  String get editor_focusInactiveHint =>
      'ボタンをクリックしてフォーカス モードに入り、フォーカス エリアを描画してマスクをペイントします。';

  @override
  String get editor_focusReadyHint =>
      'フォーカス エリアが選択されました。ブラシを使用してマスクの編集を続けることができます。';

  @override
  String get editor_focusNeedsSelectionHint =>
      '最初にフォーカス エリアを描画し、次にブラシに切り替えてマスクをペイントします。';

  @override
  String get editor_focusSelection => '選択';

  @override
  String get editor_focusBrush => 'ブラシ';

  @override
  String get editor_focusContextHint =>
      '外側の長方形は Focused インペイントに送信される領域です。内側の長方形が主な再描画領域です。その間の帯が最小コンテキスト領域です。';

  @override
  String get editor_compressionTitle => '出力解像度';

  @override
  String get editor_compressionTooltip => '出力解像度を選択';

  @override
  String get editor_compressionUncompressed => '編集作業サイズを維持し、圧縮は行いません。';

  @override
  String get editor_compressionApplyOnDone =>
      '作業キャンバスは変更されません。「完了」を押したときに Pica Lanczos3 で 1 回だけ圧縮します。';

  @override
  String editor_compressionSizeSummary(
    int workWidth,
    int workHeight,
    int targetWidth,
    int targetHeight,
  ) {
    return '作業サイズ $workWidth×$workHeight → 出力サイズ $targetWidth×$targetHeight';
  }

  @override
  String editor_compressionNormalSummary(
    int normalWidth,
    int normalHeight,
    int minimumWidth,
    int minimumHeight,
  ) {
    return 'Normal（約 1 MP）: $normalWidth×$normalHeight。最低: $minimumWidth×$minimumHeight。';
  }

  @override
  String get editor_compressionUnavailable =>
      '作業キャンバスはすでに最低圧縮段階より小さいため、解像度を下げられません。';

  @override
  String get editor_compressionFocusLimited =>
      '現在の Focused Inpaint 選択範囲では、これ以上の解像度がリクエスト面積上限を超えるため、スライダー上限を制限しています。';

  @override
  String editor_compressionClampedToLimit(
    int targetWidth,
    int targetHeight,
    int clampedWidth,
    int clampedHeight,
  ) {
    return '$targetWidth×$targetHeight はリクエストの面積上限を超えるため、実際には $clampedWidth×$clampedHeight で送信されます。';
  }

  @override
  String editor_focusRequestSummary(
    int outerWidth,
    int outerHeight,
    int requestWidth,
    int requestHeight,
    int cost,
  ) {
    return '外側の切り抜き $outerWidth×$outerHeight、送信サイズ $requestWidth×$requestHeight、推定 $cost Anlas。';
  }

  @override
  String editor_unsupportedImageFormat(Object extension) {
    return 'サポートされていないファイル形式: .$extension\n画像ファイル(PNG、JPG、WEBPなど)を選択してください。';
  }

  @override
  String editor_readFileFailed(Object error) {
    return 'ファイルの読み取りに失敗しました: $error';
  }

  @override
  String get editor_noFileData => 'ファイルデータの取得に失敗しました';

  @override
  String get editor_emptyImageFile => 'ファイルが空です。有効な画像ファイルを選択してください';

  @override
  String editor_fileTooLarge(Object sizeMB) {
    return 'ファイルが大きすぎます ($sizeMB MB)。 50 MB 未満の画像を選択してください';
  }

  @override
  String get editor_maskLayerAdded => 'マスクレイヤーを追加しました';

  @override
  String get editor_parseImageFailed =>
      '画像ファイルの解析に失敗しました\nファイルが破損しておらず、その形式がサポートされていることを確認してください';

  @override
  String editor_loadMaskFailed(Object error) {
    return 'マスクのロードに失敗しました: $error';
  }

  @override
  String get editor_defaultTitle => 'キャンバス';

  @override
  String get editor_baseLayerName => '基本イメージ';

  @override
  String get editor_existingMaskLayerName => '既存のマスク';

  @override
  String get editor_defaultDrawingLayerName => 'レイヤ 1';

  @override
  String editor_layerName(Object count) {
    return 'レイヤー $count';
  }

  @override
  String editor_statusZoom(Object value) {
    return 'ズーム: $value%';
  }

  @override
  String editor_statusCanvas(Object width, Object height) {
    return 'キャンバス: $width × $height';
  }

  @override
  String editor_statusLayers(Object count) {
    return 'レイヤー: $count';
  }

  @override
  String get editor_statusHasSelection => '選択が有効です';

  @override
  String editor_statusRotation(Object degrees) {
    return '回転: $degrees°';
  }

  @override
  String get editor_statusMirrored => 'ミラーリングされました';

  @override
  String editor_focusMinimumContextArea(Object value) {
    return '最小コンテキスト領域: $value';
  }

  @override
  String get editor_focusMinimumContextAreaLabel => '最小コンテキスト領域';

  @override
  String get editor_canvasSizeTitle => 'キャンバスのサイズ';

  @override
  String get editor_presetSize => 'プリセット サイズ';

  @override
  String get editor_customSize => 'カスタム';

  @override
  String get editor_contentHandling => 'コンテンツの処理';

  @override
  String get editor_contentCrop => '切り抜き';

  @override
  String get editor_contentPad => 'パッド';

  @override
  String get editor_contentStretch => 'ストレッチ';

  @override
  String get editor_width => '幅';

  @override
  String get editor_height => '高さ';

  @override
  String get editor_lockAspectRatio => 'アスペクト比をロックする';

  @override
  String get editor_unlockAspectRatio => 'アスペクト比のロックを解除します';

  @override
  String get editor_sizePreview => 'サイズのプレビュー';

  @override
  String get editor_originalSize => 'オリジナル';

  @override
  String get editor_newSize => '新しいサイズ';

  @override
  String get editor_cropModeDescription => 'トリミング モード - アスペクト比を維持してトリミングします';

  @override
  String get editor_padModeDescription => 'パッドモード - アスペクト比を維持して余白を追加します';

  @override
  String get editor_stretchModeDescription => 'ストレッチ モード - いっぱいまでストレッチします';

  @override
  String editor_canvasPresetSquare(Object size) {
    return '正方形 $size';
  }

  @override
  String editor_canvasPresetLandscape(Object ratio) {
    return '横長 $ratio';
  }

  @override
  String editor_canvasPresetPortrait(Object ratio) {
    return 'ポートレート $ratio';
  }

  @override
  String get editor_canvasPresetNaiPortrait => 'NAI 縦長';

  @override
  String get editor_canvasPresetNaiLandscape => 'NAI 横長';

  @override
  String get editor_canvasPresetFullHd => 'フル HD 16:9';

  @override
  String get editor_colorPanelTitle => 'カラー';

  @override
  String get editor_colorPickerTitle => '色を選択してください';

  @override
  String get editor_brushSettings => 'ブラシ設定';

  @override
  String get editor_eraserSettings => '消しゴムの設定';

  @override
  String get editor_colorPickerHint =>
      'キャンバス上の任意の場所をクリックして色を選択します。放すと前のツールに戻ります。';

  @override
  String get editor_sample => 'サンプル';

  @override
  String get editor_samplePoint => 'ポイント';

  @override
  String get editor_sampleArea => 'エリア';

  @override
  String get editor_source => '対象レイヤー';

  @override
  String get editor_sourceCurrentLayer => '現在';

  @override
  String get editor_sourceAllLayers => 'すべて';

  @override
  String get editor_lassoSelectionHelp =>
      '押したままドラッグして、自由形式の選択範囲を描画します。放すと自動的に閉まります。';

  @override
  String get editor_toolMagneticLasso => 'マグネット選択';

  @override
  String get editor_magneticLassoHelp =>
      'クリックで始点を指定し、対象の輪郭に沿ってポインターを動かすと、線が輪郭に吸着してアンカーが追加されます。クリックでアンカーを追加し、Backspace で直前のアンカーを削除できます。ダブルクリック、Enter、または始点のクリックで閉じ、Esc でキャンセルします。タッチ操作では輪郭をドラッグし、指を離した位置をアンカーにして、キャンバス下部のボタンで閉じます。閉じると選択範囲になります。';

  @override
  String get editor_magneticLassoWidth => '幅';

  @override
  String get editor_magneticLassoContrast => 'コントラスト';

  @override
  String get editor_magneticLassoFrequency => '頻度';

  @override
  String get editor_magneticLassoClose => 'パスを閉じる';

  @override
  String get editor_magneticLassoRemoveAnchor => '直前のアンカーを削除';

  @override
  String get editor_magneticLassoPreparing => '輪郭を解析中';

  @override
  String get selection_fillIntoMask => 'マスクに追加';

  @override
  String get editor_selectionMaskFilled => '選択範囲をマスクに追加しました';

  @override
  String editor_selectionMaskFillFailed(Object error) {
    return '選択範囲をマスクに追加できませんでした: $error';
  }

  @override
  String get layer_empty => 'レイヤーがありません';

  @override
  String get layer_add => 'レイヤーを追加';

  @override
  String get layer_mergeDown => '下へマージ';

  @override
  String get layer_duplicate => '重複';

  @override
  String get layer_delete => '削除';

  @override
  String get layer_merge => '下へマージ';

  @override
  String get layer_visibility => '表示/非表示の切り替え';

  @override
  String get layer_lock => 'ロックの切り替え';

  @override
  String get layer_rename => '名前の変更';

  @override
  String get layer_moveUp => '上に移動';

  @override
  String get layer_moveDown => '下に移動';

  @override
  String get vibe_title => 'バイブストランスファー';

  @override
  String get vibe_description => 'イメージを変えて、ビジョンを維持します。';

  @override
  String get vibe_addFromFileTitle => 'ファイルから追加';

  @override
  String get vibe_addFromFileSubtitle => 'PNG、JPG、Vibe ファイル';

  @override
  String get vibe_addFromLibraryTitle => 'ライブラリからインポート';

  @override
  String get vibe_addFromLibrarySubtitle => 'バイブライブラリから選択';

  @override
  String get vibe_addReference => '参照の追加';

  @override
  String get vibe_clearAll => 'すべてクリア';

  @override
  String vibe_cleared(int count) {
    return '$count 件の Vibe をクリアしました';
  }

  @override
  String get vibe_referenceStrength => '参照強度';

  @override
  String get vibe_infoExtraction => '抽出情報';

  @override
  String get vibe_remove => '削除';

  @override
  String get reference_enabled => '有効';

  @override
  String get reference_enable => '参照を有効化';

  @override
  String get reference_disable => '参照を無効化';

  @override
  String get vibe_normalize => '基準強度値の正規化';

  @override
  String get vibe_sourceType_png => 'PNG';

  @override
  String get vibe_sourceType_v4vibe => 'Vibe ファイル';

  @override
  String get vibe_sourceType_bundle => 'バンドル';

  @override
  String get vibe_sourceType_image => '画像';

  @override
  String get vibe_sourceType => 'ソース';

  @override
  String get vibe_reuseButton => '再利用';

  @override
  String get vibe_info => 'Vibe 情報';

  @override
  String get vibe_name => '名前';

  @override
  String get vibe_strength => '強度';

  @override
  String get vibe_infoExtracted => '抽出情報';

  @override
  String get vibe_shiftReplaceHint => 'Shift+クリックして置換';

  @override
  String get character_buttonLabel => 'キャラクター';

  @override
  String get character_addCharacter => 'キャラクターを追加';

  @override
  String character_limitReached(Object limit) {
    return 'このモデルのキャラクター上限（$limit）に達しました';
  }

  @override
  String character_number(Object index) {
    return 'キャラクター $index';
  }

  @override
  String get character_summaryEmpty => 'キャラクター未追加';

  @override
  String character_summaryEnabled(int count, String name) {
    return '$count人有効 · $name';
  }

  @override
  String character_summaryMore(int count, String name, int additional) {
    return '$count人有効 · $name +$additional';
  }

  @override
  String character_summaryAllDisabled(int count) {
    return '0人有効 · $count人無効';
  }

  @override
  String get gallery_generationParams => '生成パラメータ';

  @override
  String get gallery_metaModel => 'モデル';

  @override
  String get gallery_metaResolution => '解像度';

  @override
  String get gallery_metaSteps => 'ステップ';

  @override
  String get gallery_metaSampler => 'サンプラー';

  @override
  String get gallery_metaCfgScale => 'CFG スケール';

  @override
  String get gallery_metaSeed => 'シード';

  @override
  String get gallery_metaSmea => 'SMEA';

  @override
  String get gallery_promptCopied => 'プロンプトがコピーされました';

  @override
  String get gallery_seedCopied => 'シードがコピーされました';

  @override
  String get gallery_sendToKritaAction => 'Krita に送信';

  @override
  String get gallery_upscalePanelLoaded => 'Image2Image の拡大パネルを読み込みました';

  @override
  String gallery_readImageFailed(Object error) {
    return '画像の読み取りに失敗しました: $error';
  }

  @override
  String get gallery_fileMissing => 'ファイルが存在しません';

  @override
  String get gallery_copiedToClipboard => 'クリップボードにコピーされました';

  @override
  String gallery_copyFailed(Object error) {
    return 'コピーに失敗しました: $error';
  }

  @override
  String get gallery_upscale => '拡大';

  @override
  String gallery_sendFailed(Object error) {
    return '送信失敗: $error';
  }

  @override
  String get preset_presetName => 'プリセット名';

  @override
  String get onlineGallery_search => '検索';

  @override
  String get onlineGallery_popular => '人気';

  @override
  String get onlineGallery_sourceDoesNotSupportPopular =>
      '現在のサイトは人気ランキングに対応していません';

  @override
  String get onlineGallery_favorites => 'お気に入り';

  @override
  String get onlineGallery_searchFavorites => 'お気に入りのタイトル・作者・タグを検索…';

  @override
  String get onlineGallery_savedLocally => 'ローカルに保存済み';

  @override
  String get onlineGallery_savedInCloud => 'クラウドに保存済み';

  @override
  String get onlineGallery_saveVisibleLocally => 'このページをローカル保存';

  @override
  String get onlineGallery_visibleFavoritesAlreadySaved =>
      'このページはすべてローカル保存済みです';

  @override
  String get onlineGallery_localFavoritesPartialFailure =>
      'ローカルお気に入りの読み込みに失敗しました。クラウドの結果は保持されています';

  @override
  String get onlineGallery_cloudFavoritesPartialFailure =>
      'クラウドお気に入りの読み込みに失敗しました。ローカルの結果は保持されています';

  @override
  String onlineGallery_visibleFavoritesSaved(int count) {
    return '$count 件をローカルお気に入りに保存しました';
  }

  @override
  String onlineGallery_saveFavoritesFailed(String error) {
    return 'ローカルお気に入りの保存に失敗しました：$error';
  }

  @override
  String get onlineGallery_searchTags => 'タグを検索...';

  @override
  String onlineGallery_maxTagsExceeded(int max) {
    return '一度に組み合わせて検索できるタグは最大 $max 個です';
  }

  @override
  String get onlineGallery_tagDetailsIncomplete =>
      '一部の作品で完全なタグ一覧を取得できませんでした。未確認の作品は除外されています。再試行してください。';

  @override
  String get onlineGallery_unsupportedMetatag =>
      'このソースまたはモードではメタタグ構文を使用できません。通常のタグを使うか、ソース検索に切り替えてください。';

  @override
  String onlineGallery_multiTagScanning(int requests, int candidates) {
    return 'タグを組み合わせて検索中：$requests ページを取得し、$candidates 件の候補を確認しました';
  }

  @override
  String get onlineGallery_scanPaused =>
      '複数ページの候補を確認しましたが、十分な結果が見つかりませんでした。後続ページの検索を続けられます。';

  @override
  String get onlineGallery_continueScanning => '検索を続ける';

  @override
  String get onlineGallery_refresh => '更新';

  @override
  String get onlineGallery_random => 'ランダム';

  @override
  String get onlineGallery_randomRedraw => 'もう一度抽選';

  @override
  String get onlineGallery_randomDrawing => '抽選中…';

  @override
  String get onlineGallery_randomExhausted => 'この範囲に未表示の画像はありません';

  @override
  String get onlineGallery_randomDrawNoMatch =>
      '今回は条件に合う画像を取得できませんでした。続けて抽選できます。';

  @override
  String get onlineGallery_randomRestart => '最初から';

  @override
  String get onlineGallery_login => 'ログイン';

  @override
  String get onlineGallery_logout => 'ログアウト';

  @override
  String get onlineGallery_dayRank => '日';

  @override
  String get onlineGallery_weekRank => '週';

  @override
  String get onlineGallery_monthRank => '月';

  @override
  String get onlineGallery_today => '今日';

  @override
  String onlineGallery_imageCount(Object count) {
    return '$count 画像';
  }

  @override
  String get onlineGallery_loadFailed => 'ロードに失敗しました';

  @override
  String get onlineGallery_favoritesEmpty => 'お気に入りが空です';

  @override
  String get onlineGallery_noResults => '画像が見つかりませんでした';

  @override
  String get onlineGallery_pleaseLogin => 'まずログインしてください';

  @override
  String get onlineGallery_score => 'スコア';

  @override
  String get onlineGallery_ratingLabel => 'レーティング';

  @override
  String get onlineGallery_favCount => 'お気に入り';

  @override
  String get mediaType_video => 'ビデオ';

  @override
  String get mediaType_gif => 'GIF';

  @override
  String get onlineGallery_tags => 'タグ';

  @override
  String get onlineGallery_artists => 'アーティスト';

  @override
  String get onlineGallery_characters => 'キャラクター';

  @override
  String get onlineGallery_copyrights => '著作権';

  @override
  String get onlineGallery_general => '一般';

  @override
  String get onlineGallery_copied => 'コピーされました';

  @override
  String get onlineGallery_copyTags => 'タグをコピー';

  @override
  String get onlineGallery_promptTagCategories => 'プロンプトタグのカテゴリ';

  @override
  String get onlineGallery_promptTagCategoriesTooltip =>
      '送信、キューへの追加時に含めるタグカテゴリを選択します';

  @override
  String get onlineGallery_keepOnePromptTagCategory =>
      'プロンプトタグのカテゴリを1つ以上選択してください';

  @override
  String get onlineGallery_addToQueue => 'キューに追加';

  @override
  String get onlineGallery_sendToTextToImage => 'テキストから画像へ送信';

  @override
  String get onlineGallery_sentToTextToImage => 'text-to-image に送信されました';

  @override
  String get onlineGallery_replaceConfig => '設定を置き換える';

  @override
  String get onlineGallery_replaceConfigDescription =>
      '置き換える生成設定を選択します。選択しない設定は現在の値を保持します';

  @override
  String get onlineGallery_replaceConfigNaiOnly =>
      '認識可能な NovelAI 設定を含む画像でのみ使用できます';

  @override
  String get onlineGallery_sendToReversePrompt => '逆プロンプトに送信';

  @override
  String get onlineGallery_sentToReversePrompt => 'リバースプロンプトモジュールに送信されました';

  @override
  String onlineGallery_reversePromptSendFailed(Object error) {
    return '逆プロンプトへの送信に失敗しました: $error';
  }

  @override
  String get onlineGallery_noTagInfo => 'この画像にはタグ情報がありません';

  @override
  String get onlineGallery_noImageUrl => 'この画像には利用可能な URL がありません';

  @override
  String get onlineGallery_pinchToZoom => 'ピンチしてズーム';

  @override
  String get onlineGallery_metadata => 'メタデータ';

  @override
  String onlineGallery_addedToQueueWithCount(Object count) {
    return 'キューに追加しました。現在 $count 件が実行待ちです';
  }

  @override
  String get onlineGallery_queueFullMax => 'キューがいっぱいです (最大 50 項目)';

  @override
  String get onlineGallery_chooseDownloadDirectory => 'ダウンロード ディレクトリを選択してください';

  @override
  String get onlineGallery_downloadStarted => 'ダウンロードが開始されました...';

  @override
  String onlineGallery_downloadFailed(Object error) {
    return 'ダウンロードに失敗しました: $error';
  }

  @override
  String get onlineGallery_downloadOriginal => '元の画像をダウンロード';

  @override
  String get onlineGallery_all => 'すべて';

  @override
  String get onlineGallery_ratingGeneral => '一般';

  @override
  String get onlineGallery_ratingSensitive => 'センシティブ';

  @override
  String get onlineGallery_ratingQuestionable => '疑問あり';

  @override
  String get onlineGallery_ratingExplicit => '露骨';

  @override
  String get onlineGallery_sourceGeneralOnly => 'このソースは全年齢向けコンテンツのみ提供します';

  @override
  String get onlineGallery_sourceUnrated => 'ソース未分類';

  @override
  String get onlineGallery_sourceUnratedTooltip =>
      'このソースには信頼できるコンテンツ分類がないため、アプリで正確に推定できません';

  @override
  String get onlineGallery_clear => 'クリア';

  @override
  String get onlineGallery_previousPage => '前のページ';

  @override
  String get onlineGallery_nextPage => '次のページ';

  @override
  String onlineGallery_pageN(Object page) {
    return 'ページ $page';
  }

  @override
  String get onlineGallery_dateRange => '日付範囲';

  @override
  String get onlineGallery_fuzzySearch => 'ファジーマッチ';

  @override
  String get onlineGallery_fuzzySearchTooltip =>
      '有効な場合は、関連タグに *tag* マッチングを使用します。無効になっている場合は、正確な Danbooru タグを検索します';

  @override
  String get onlineGallery_blacklistShort => '除外';

  @override
  String get onlineGallery_blacklistTags => 'ブラックリスト タグ';

  @override
  String get onlineGallery_outputFilter => '出力フィルター';

  @override
  String get onlineGallery_outputFilterShort => '出力';

  @override
  String get onlineGallery_outputFilterTooltip =>
      'コピー、送信、キュー追加時に自動で除外するタグを管理します';

  @override
  String get onlineGallery_outputFilterTitle => '出力フィルタータグ';

  @override
  String get onlineGallery_outputFilterSubtitle =>
      '画像は表示されたまま、完全一致するタグだけをコピー・送信・キューのプロンプトから除外します。';

  @override
  String get onlineGallery_outputFilterAddHint => '出力から除外するタグを追加';

  @override
  String get onlineGallery_outputFilterInputHint => '複数のタグはカンマまたは改行で区切ります';

  @override
  String get onlineGallery_outputFilterEmpty => '出力フィルタータグは設定されていません';

  @override
  String get onlineGallery_outputFilterRestoreDefaults => 'デフォルトに戻す';

  @override
  String get onlineGallery_outputFilterClearTitle => '出力フィルターをクリアしますか？';

  @override
  String get onlineGallery_outputFilterClearConfirm =>
      '透かしやモザイクのタグがコピー・送信するプロンプトに再び含まれます。';

  @override
  String get onlineGallery_addTagToOutputFilter => '出力フィルターに追加';

  @override
  String get onlineGallery_outputFilterAlreadyAdded => '出力フィルターに追加済み';

  @override
  String get onlineGallery_outputFilterMenuHint => '画像は表示したまま、このタグだけを出力から除外します';

  @override
  String get onlineGallery_addTagToBlacklist => 'ブラックリストに追加';

  @override
  String get onlineGallery_blacklistAlreadyAdded => 'ブラックリストに追加済み';

  @override
  String get onlineGallery_blacklistMenuHint => 'このタグを含むギャラリー画像を非表示にします';

  @override
  String get onlineGallery_outputFilteredTagTooltip =>
      'コピー、送信、キュー追加時に除外されます。右クリックで管理できます';

  @override
  String get onlineGallery_tagContextMenuTooltip =>
      '右クリックでブラックリストまたは出力フィルターに追加';

  @override
  String get onlineGallery_outputFilteredTagTooltipTouch =>
      'コピー、送信、キュー追加時に除外されます。長押しで管理できます';

  @override
  String get onlineGallery_tagContextMenuTooltipTouch =>
      '長押しでブラックリストまたは出力フィルターに追加';

  @override
  String onlineGallery_outputFilterTagAdded(Object tag) {
    return '$tag を出力フィルターに追加しました';
  }

  @override
  String onlineGallery_blacklistTagAdded(Object tag) {
    return '$tag をブラックリストに追加しました';
  }

  @override
  String get onlineGallery_blacklistTitle => 'オンライン ギャラリー ブラックリスト';

  @override
  String get onlineGallery_blacklistSubtitle =>
      'すべてのオンラインギャラリーで共有され、オフラインでもフィルタリングします。';

  @override
  String get onlineGallery_blacklistCloudDescription =>
      'Danbooru に接続済みです。ローカルの変更は安全にマージして同期します';

  @override
  String get onlineGallery_blacklistCloudLoginRequired =>
      'ローカルのブラックリストは有効です。Danbooru にログインすると同期できます';

  @override
  String get onlineGallery_blacklistCloudUnavailable =>
      'ローカルのブラックリストは有効です。Danbooru の接続確認後にクラウド同期を再開します';

  @override
  String get onlineGallery_addBlacklistTagHint => 'ブラックリスト タグを追加';

  @override
  String get onlineGallery_noLocalBlacklistTags => 'ブラックリスト タグがありません';

  @override
  String get onlineGallery_pullBlacklist => 'クラウドを取得';

  @override
  String get onlineGallery_pushBlacklist => 'クラウドへ送信';

  @override
  String get onlineGallery_pushBlacklistConfirmTitle => '統一リストでクラウドを置き換えますか？';

  @override
  String get onlineGallery_pushBlacklistConfirmBody =>
      'Danbooru クラウドのブラックリストを完全に置き換えます。通常の同期では不明な高度なルールを保持しますが、今回の完全送信では削除されます。';

  @override
  String get onlineGallery_blacklistPushSucceeded =>
      'クラウドをローカルのブラックリストで置き換えました';

  @override
  String get onlineGallery_blacklistSyncFailedMessage =>
      '同期に失敗しました。ログイン状態とネットワーク接続を確認してください。';

  @override
  String onlineGallery_blacklistSaveFailed(String error) {
    return 'ブラックリストの保存に失敗しました：$error';
  }

  @override
  String get onlineGallery_autoSyncOnStartup => '起動時にクラウドリストを更新';

  @override
  String get onlineGallery_autoSyncOnStartupSubtitle =>
      'ローカルタグを削除せず、クラウドの新しいタグを安全にマージします';

  @override
  String onlineGallery_lastSyncFailed(Object error) {
    return '最後の同期に失敗しました: $error';
  }

  @override
  String get onlineGallery_neverSyncedBlacklist =>
      'Danbooru ブラックリストはまだ同期されていません';

  @override
  String onlineGallery_lastSync(Object time) {
    return '最終同期: $time';
  }

  @override
  String get onlineGallery_blacklistSettingsTitle => 'オンライン ギャラリーのブラックリスト設定';

  @override
  String get onlineGallery_blacklistImportTitle => 'タグを一括インポート';

  @override
  String get onlineGallery_blacklistImportHint => '1 行に 1 タグ、またはカンマで区切って入力します';

  @override
  String onlineGallery_blacklistImported(Object count) {
    return '$count 個のタグを追加しました';
  }

  @override
  String get onlineGallery_blacklistClearTitle => '統一ブラックリストをクリアしますか？';

  @override
  String get onlineGallery_blacklistClearBody =>
      'ギャラリーはこれらのタグによるフィルタリングを直ちに停止します。クラウドは自動的にクリアされず、この操作は元に戻せます。';

  @override
  String onlineGallery_blacklistPullSummary(
    Object added,
    Object existing,
    Object skipped,
    Object opaque,
  ) {
    return '$added 件追加、$existing 件は登録済み、削除済み $skipped 件をスキップし、高度なクラウドルール $opaque 件を保持しました';
  }

  @override
  String onlineGallery_blacklistPushDiff(
    Object added,
    Object removed,
    Object opaque,
  ) {
    return 'クラウドに $added 件追加、$removed 件削除し、高度なルール $opaque 件を削除します。';
  }

  @override
  String get onlineGallery_blacklistCloudEmptyConfirm =>
      'クラウドのブラックリストをクリアすることを確認';

  @override
  String get onlineGallery_blacklistMigrationConfirm =>
      'このリストにはアカウントを特定できない旧バージョンのクラウドタグが含まれます。現在のアカウントへの同期を確認してください';

  @override
  String get onlineGallery_bulkFavorite => '選択項目をお気に入りに追加';

  @override
  String get onlineGallery_bulkDownload => '選択項目をダウンロード';

  @override
  String onlineGallery_addedTasksToQueue(Object count) {
    return '$count タスクをキューに追加しました';
  }

  @override
  String onlineGallery_queueBatchCompleted(
    Object added,
    Object prepareFailed,
    Object queueSkipped,
  ) {
    return '$added 件を追加しました。$prepareFailed 件は準備できず、$queueSkipped 件はキューがいっぱいのため追加されませんでした';
  }

  @override
  String get onlineGallery_unfavorited => 'お気に入りから削除しました';

  @override
  String get onlineGallery_favorited => 'お気に入りに登録しました';

  @override
  String onlineGallery_favoritedImages(Object count) {
    return '$count 件の画像をお気に入りに追加しました';
  }

  @override
  String onlineGallery_selectDownloadDirectoryFailed(Object error) {
    return 'ダウンロード ディレクトリの選択に失敗しました: $error';
  }

  @override
  String onlineGallery_downloadSelectedStarted(Object count) {
    return '$count 画像をダウンロードしています...';
  }

  @override
  String onlineGallery_downloadSelectedCompletedWithSkipped(
    Object success,
    Object failed,
    Object skipped,
  ) {
    return 'ダウンロード完了：$success 件成功、$failed 件失敗、テキストのみの項目 $skipped 件をスキップ';
  }

  @override
  String get onlineGallery_startDate => '開始日';

  @override
  String get onlineGallery_endDate => '終了日';

  @override
  String get onlineGallery_invalidDateFormat => '無効な日付形式です';

  @override
  String get onlineGallery_dateOutOfRange => '日付が範囲外です';

  @override
  String get onlineGallery_last30Days => '過去 30 日間';

  @override
  String get onlineGallery_configureGelbooruApi => 'Gelbooru API を設定';

  @override
  String get onlineGallery_gelbooruApiReady => 'Gelbooru API は検証済みです';

  @override
  String get onlineGallery_gelbooruApiInvalid => 'Gelbooru 認証情報が無効です';

  @override
  String get onlineGallery_gelbooruCredentialsRequired =>
      'ウェブサイトのお気に入りを表示するには、Gelbooru の User ID と API Key を設定してください。';

  @override
  String get onlineGallery_gelbooruCredentialsInvalid =>
      'Gelbooru 認証情報が無効になりました。再設定してください。';

  @override
  String get onlineGallery_gelbooruRateLimited =>
      'Gelbooru のリクエスト回数が多すぎます。しばらくしてから再試行してください。';

  @override
  String get onlineGallery_gelbooruTimeout =>
      'Gelbooru リクエストがタイムアウトしました。ネットワーク接続を確認してください。';

  @override
  String get onlineGallery_gelbooruServerError => 'Gelbooru サーバーは一時的に利用できません。';

  @override
  String get onlineGallery_gelbooruNetworkError =>
      'Gelbooru に接続できません。ネットワークまたはプロキシ設定を確認してください。';

  @override
  String get onlineGallery_gelbooruMalformedResponse =>
      'Gelbooru から解析できないデータが返されました。';

  @override
  String get onlineGallery_gelbooruRequestFailed =>
      'Gelbooru リクエストに失敗しました。しばらくしてから再試行してください。';

  @override
  String get onlineGallery_aiTagQuery => '作品、作者、タイトル、タグ、モデルを検索';

  @override
  String get onlineGallery_aiTagPromptQuery =>
      'AI Prompt 検索（artist: などの Prompt 原文を検索）';

  @override
  String get onlineGallery_sourceQuickTagCloud => '法典図鑑';

  @override
  String get onlineGallery_codexSearchHint => 'タイトル、プロンプト、メモ、カテゴリ、投稿者を検索';

  @override
  String get onlineGallery_codexLabel => '法典';

  @override
  String get onlineGallery_codexSelect => '法典を選択';

  @override
  String get onlineGallery_codexAll => 'すべての法典';

  @override
  String get onlineGallery_codexBrowse => '閲覧';

  @override
  String get onlineGallery_codexLatest => '今回の更新';

  @override
  String get onlineGallery_codexRecent => '最近見た項目';

  @override
  String get onlineGallery_codexCategory => 'カテゴリ';

  @override
  String get onlineGallery_codexAllCategories => 'すべてのカテゴリ';

  @override
  String get onlineGallery_codexUpdateBatch => '更新バッチ';

  @override
  String get onlineGallery_codexMediaFilter => '画像';

  @override
  String get onlineGallery_codexAllEntries => 'すべての項目';

  @override
  String get onlineGallery_codexWithImages => '画像ありのみ';

  @override
  String get onlineGallery_codexWithoutImages => '画像なしのみ';

  @override
  String get onlineGallery_codexOffline => 'オフラインキャッシュ';

  @override
  String get onlineGallery_codexContributors => '協力者と出典';

  @override
  String onlineGallery_codexEntryCount(Object entries, Object images) {
    return '$entries 項目 · 画像あり $images 件';
  }

  @override
  String get onlineGallery_codexNoImage => '画像なし項目';

  @override
  String get onlineGallery_codexNoImageDescription =>
      'テキストのみの項目です。プロンプトとメタデータはすべて利用できます。';

  @override
  String get onlineGallery_codexAuthor => '作者';

  @override
  String get onlineGallery_codexImageFile => '画像ファイル';

  @override
  String get onlineGallery_codexOriginalFile => '原画像ファイル';

  @override
  String get onlineGallery_codexDeclaredSource => 'データ提供元';

  @override
  String get onlineGallery_codexPrompt => 'ポジティブプロンプト';

  @override
  String get onlineGallery_codexNegativePrompt => 'ネガティブプロンプト';

  @override
  String get onlineGallery_codexCharacterPrompts => 'キャラクタープロンプト';

  @override
  String get onlineGallery_codexNote => 'メモ';

  @override
  String get onlineGallery_codexSendToGeneration => '生成画面へ送る';

  @override
  String get onlineGallery_codexAddToQueue => '生成キューに追加';

  @override
  String get onlineGallery_codexDownloadOriginal => '現在の原画像を保存';

  @override
  String get onlineGallery_codexOpenSource => '出典を開く';

  @override
  String get onlineGallery_codexOpenOrigin => '元のページを開く';

  @override
  String get onlineGallery_codexOpenSourceFailed => '指定された出典を開けません。';

  @override
  String get onlineGallery_codexBookLocked =>
      'この法典には成人向けコンテンツが含まれます。レーティングで「疑問あり」または「露骨」を選択してください。';

  @override
  String get onlineGallery_codexNoData => '条件に一致する法典項目がありません';

  @override
  String get onlineGallery_codexExternalFallback =>
      '外部ソースを利用できないため、法典サイトのキャッシュ版を表示しています。';

  @override
  String get onlineGallery_codexPreviousRelease =>
      '現在のバージョンを利用できないため、検証済みの前バージョンを表示しています。';

  @override
  String get onlineGallery_codexCachedBadge => '旧版キャッシュ';

  @override
  String get onlineGallery_codexUntitled => '無題の項目';

  @override
  String get onlineGallery_artistHunt => '絵師タグのみ';

  @override
  String get onlineGallery_artistHuntTooltip =>
      'ポジティブ Prompt に明示的な artist: タグがある画像のみ表示';

  @override
  String get onlineGallery_copyArtistChain => '絵師タグ列をコピー';

  @override
  String get onlineGallery_copyPrompt => 'プロンプトをコピー';

  @override
  String get onlineGallery_promptCopyDescription =>
      'コピーする元のプロンプト項目を選択します。ポジティブとネガティブはプレーンテキストのブロックに分けられます。';

  @override
  String get onlineGallery_promptCopyCategoryHint => 'このソースのタグカテゴリをコピー';

  @override
  String get onlineGallery_promptCopyStructuredHint => 'このプロンプト欄の元の内容をコピー';

  @override
  String onlineGallery_artistCount(Object count) {
    return '絵師 $count 人';
  }

  @override
  String get onlineGallery_artistHuntNoExactResults => '候補作品に正確な絵師タグ列がありません';

  @override
  String onlineGallery_artistHuntPartialFailure(Object count) {
    return '$count 件の作品を解析できませんでした。再試行できます。';
  }

  @override
  String get onlineGallery_artistHuntDetailFailed =>
      '候補作品の詳細をすべて解析できませんでした。再試行してください。';

  @override
  String get onlineGallery_aiTagTimeRange => '期間';

  @override
  String get onlineGallery_aiTagAllTime => 'すべて';

  @override
  String get onlineGallery_aiTagCurrentMonthly => 'リアルタイム月間ランキング';

  @override
  String get onlineGallery_aiTagOlderMonthly => '過去のアーカイブ';

  @override
  String get onlineGallery_aiTagRankingProcessing =>
      'ランキングを生成中です。しばらくしてから再試行してください。';

  @override
  String get onlineGallery_sourceConfigUnavailable =>
      'ソース設定を取得できません。接続を確認して再試行してください。';

  @override
  String get onlineGallery_sourceRateLimited =>
      'リクエストが多すぎます。しばらくしてから再試行してください。';

  @override
  String get onlineGallery_sourceTimeout => 'リクエストがタイムアウトしました。接続を確認してください。';

  @override
  String get onlineGallery_sourceNetworkError =>
      'ギャラリーソースに接続できません。ネットワークまたはプロキシを確認してください。';

  @override
  String get onlineGallery_sourceRequestFailed =>
      'リクエストに失敗しました。しばらくしてから再試行してください。';

  @override
  String onlineGallery_actionFailed(Object error) {
    return '操作に失敗しました: $error';
  }

  @override
  String get onlineGallery_sourceMalformedResponse =>
      'ソースのレスポンス形式が変更され、解析できません。';

  @override
  String get onlineGallery_detailNotFound => '作品が存在しないか、削除されています。';

  @override
  String get onlineGallery_imageUnavailable => '画像は現在利用できません。';

  @override
  String get onlineGallery_loadedAll => 'すべて読み込み済み';

  @override
  String get onlineGallery_retryAppend => '読み込みに失敗しました。クリックして再試行';

  @override
  String onlineGallery_multipleImages(Object count) {
    return '$count 枚の画像';
  }

  @override
  String get onlineGallery_views => '閲覧数';

  @override
  String get onlineGallery_downloadAllMedia => '作品の全画像をダウンロード';

  @override
  String get onlineGallery_copyAllTags => 'すべての TAG をコピー';

  @override
  String get onlineGallery_customCopyTags => 'カスタムコピー';

  @override
  String get promptCopy_exportTitle => 'TAG のカスタムコピー';

  @override
  String get promptCopy_allPositive => 'すべてのポジティブプロンプト';

  @override
  String get promptCopy_allNegative => 'すべてのネガティブプロンプト';

  @override
  String get promptCopy_mainPositive => 'メイン / グローバルポジティブ';

  @override
  String get promptCopy_mainNegative => 'メイン / グローバルネガティブ';

  @override
  String get promptCopy_fixedPositive => '固定ポジティブプロンプト';

  @override
  String get promptCopy_fixedNegative => '固定ネガティブプロンプト';

  @override
  String promptCopy_characterPositive(int index) {
    return 'キャラクター $index のポジティブ';
  }

  @override
  String promptCopy_characterNegative(int index) {
    return 'キャラクター $index のネガティブ';
  }

  @override
  String get onlineGallery_gelbooruReadOnly => '読み取り専用のお気に入り';

  @override
  String get onlineGallery_gelbooruFavoritesSortHint =>
      '投稿 ID の新しい順です。ウェブサイトのお気に入り登録時刻順とは異なる場合があります。';

  @override
  String get tooltip_fullscreenEdit => 'フルスクリーン編集';

  @override
  String get tooltip_decreaseWeight => 'ウェイトを下げる [-5%]';

  @override
  String get tooltip_increaseWeight => 'ウェイトを上げる [+5%]';

  @override
  String get tooltip_copy => 'コピー';

  @override
  String get tooltip_resetWeight => 'クリックして 100% にリセットします';

  @override
  String get upscale_scale => 'スケール係数';

  @override
  String get danbooru_loginTitle => 'ログイン Danbooru';

  @override
  String get danbooru_loginHint => 'お気に入りを使用するには、ユーザー名と API キーを使用してログインしてください';

  @override
  String get danbooru_username => 'ユーザー名';

  @override
  String get danbooru_usernameHint => 'Danbooru ユーザー名を入力してください';

  @override
  String get danbooru_usernameRequired => 'ユーザー名を入力してください';

  @override
  String get danbooru_apiKeyHint => 'API キーを入力してください';

  @override
  String get danbooru_apiKeyRequired => 'API キーを入力してください';

  @override
  String get danbooru_howToGetApiKey => 'API キーを取得するにはどうすればよいですか?';

  @override
  String get danbooru_loginSuccess => 'ログインに成功しました';

  @override
  String get gelbooru_configureTitle => 'Gelbooru API を設定';

  @override
  String get gelbooru_configureHint =>
      'Gelbooru のアカウント設定に表示される User ID と API Key を入力してください。パスワードやブラウザー Cookie は収集しません。';

  @override
  String get gelbooru_userId => 'ユーザー ID';

  @override
  String get gelbooru_userIdHint => '正の整数の User ID を入力';

  @override
  String get gelbooru_userIdRequired => '有効な正の整数の User ID を入力してください';

  @override
  String get gelbooru_apiKeyHint => 'API Key を入力';

  @override
  String get gelbooru_apiKeyRequired => 'API Key を入力してください';

  @override
  String get gelbooru_openAccountSettings => 'Gelbooru のアカウント設定を開く';

  @override
  String get gelbooru_save => '検証して保存';

  @override
  String get gelbooru_saved => 'Gelbooru 認証情報を保存しました';

  @override
  String get gelbooru_removeCredentials => '認証情報を削除';

  @override
  String get gelbooru_invalidInput => '有効な User ID と API Key を入力してください。';

  @override
  String get gelbooru_invalidCredentials =>
      'Gelbooru に認証情報を拒否されました。User ID と API Key を確認してください。';

  @override
  String get gelbooru_rateLimited => 'リクエスト回数が多すぎます。しばらくしてから再試行してください。';

  @override
  String get gelbooru_timeout => '検証がタイムアウトしました。ネットワーク接続を確認してください。';

  @override
  String get gelbooru_serverError => 'Gelbooru サーバーは一時的に利用できません。';

  @override
  String get gelbooru_networkError =>
      'Gelbooru に接続できません。ネットワークまたはプロキシ設定を確認してください。';

  @override
  String get gelbooru_malformedResponse => 'Gelbooru から解析できないデータが返されました。';

  @override
  String get gelbooru_storageError => 'Gelbooru 認証情報を安全に保存または読み取れませんでした。';

  @override
  String get gelbooru_unknownError => 'Gelbooru の検証に失敗しました。しばらくしてから再試行してください。';

  @override
  String get weight_title => 'ウェイト';

  @override
  String get tag_addTag => 'タグを追加';

  @override
  String get tagCategory_artist => 'アーティスト';

  @override
  String get tagCategory_copyright => '著作権';

  @override
  String get tagCategory_character => 'キャラクター';

  @override
  String get tagCategory_meta => 'メタ';

  @override
  String get tagCategory_general => '一般';

  @override
  String get qualityTags_label => '品質';

  @override
  String get qualityTags_positive => '品質 (プロンプト)';

  @override
  String get qualityTags_negative => '品質 (除外したい要素)';

  @override
  String get qualityTags_disabled => '品質タグが無効です\nクリックして有効にします';

  @override
  String get qualityTags_addToEnd => 'プロンプトの最後に追加:';

  @override
  String get qualityTags_naiDefault => 'NAI のデフォルト';

  @override
  String get qualityTags_naiDefaultStandard => 'NAI のデフォルト（標準）';

  @override
  String get qualityTags_naiDefaultLight => 'NAI のデフォルト（ライト）';

  @override
  String get qualityTags_none => 'なし';

  @override
  String get qualityTags_addFromLibrary => 'ライブラリから追加';

  @override
  String get qualityTags_selectFromLibrary => '品質タグエントリの選択';

  @override
  String get ucPreset_label => '除外したい要素プリセット';

  @override
  String get ucPreset_heavy => '重い';

  @override
  String get ucPreset_light => 'ライト';

  @override
  String get ucPreset_furryFocus => '毛皮で覆われた';

  @override
  String get ucPreset_humanFocus => '人間';

  @override
  String get ucPreset_none => 'なし';

  @override
  String get ucPreset_disabled => '除外したい要素プリセットが無効です';

  @override
  String get ucPreset_addToNegative => '除外したい要素に追加:';

  @override
  String get ucPreset_nsfwHint =>
      '💡 アダルト コンテンツを生成するには、プロンプトに nsfw を追加します。nsfw タグは除外したい要素から自動的に削除されます';

  @override
  String get ucPreset_addFromLibrary => 'ライブラリから追加';

  @override
  String get ucPreset_selectFromLibrary => '除外したい要素エントリを選択';

  @override
  String get randomMode_enabledTip =>
      'ランダムモードが有効になりました\n各生成後にプロンプトを自動的にランダム化する';

  @override
  String get randomMode_disabledTip =>
      'ランダムモード\nクリックすると、生成時にプロンプトが自動的にランダム化されます';

  @override
  String get batchSize_title => 'バッチサイズ';

  @override
  String batchSize_tooltip(int count) {
    return 'リクエストごとに $count 個の画像';
  }

  @override
  String get batchSize_description => 'API リクエストごとの画像の数';

  @override
  String batchSize_formula(int batchCount, int batchSize, int total) {
    return '画像総数 = $batchCount × $batchSize = $total';
  }

  @override
  String get batchSize_hint => 'バッチが大きい = リクエストは少なくなりますが、リクエストあたりの待ち時間が長くなります';

  @override
  String get batchSize_costWarning => '⚠️ バッチサイズ > 1 には追加の Anlas 費用がかかります';

  @override
  String get warmup_networkCheck => 'ネットワーク接続を確認しています...';

  @override
  String get warmup_networkCheck_noProxy =>
      'NovelAI に接続できません。VPN またはプロキシ設定を有効にしてください';

  @override
  String get warmup_networkCheck_noSystemProxy =>
      'プロキシは有効ですが、システム プロキシが検出されませんでした。VPN を有効にしてください。';

  @override
  String get warmup_networkCheck_manualIncomplete =>
      '手動プロキシ構成が不完全です。設定を確認してください。';

  @override
  String get warmup_networkCheck_testing => 'ネットワーク接続をテストしています...';

  @override
  String get warmup_networkCheck_testingProxy => 'プロキシ経由でネットワークをテストしています...';

  @override
  String warmup_networkCheck_success(Object latency) {
    return 'ネットワーク接続は OK (${latency}ms)';
  }

  @override
  String get warmup_networkCheck_timeout =>
      'ネットワーク チェックがタイムアウトしました。オフラインを継続します';

  @override
  String warmup_networkCheck_attempt(Object attempt, Object maxAttempts) {
    return 'ネットワークをチェックしています... ($attempt/$maxAttempts を試行)';
  }

  @override
  String get warmup_preparing => '準備中...';

  @override
  String get warmup_complete => '完了';

  @override
  String get warmup_danbooruAuth => 'Danbooru 認証を初期化しています...';

  @override
  String get warmup_loadingTranslation => '翻訳データをロードしています...';

  @override
  String get warmup_initUnifiedDatabase => 'タグ データベースを初期化しています...';

  @override
  String get warmup_initTagSystem => 'タグ システムを初期化しています...';

  @override
  String get warmup_loadingPromptConfig => 'プロンプト構成を読み込んでいます...';

  @override
  String get warmup_imageEditor => '画像エディタを初期化しています...';

  @override
  String get warmup_database => '最近の履歴を読み込んでいます...';

  @override
  String get warmup_network => 'ネットワーク接続を確認しています...';

  @override
  String get warmup_fonts => 'フォントをプリロードしています...';

  @override
  String get warmup_imageCache => '画像キャッシュをウォームアップしています...';

  @override
  String get warmup_statistics => '統計を読み込んでいます...';

  @override
  String get warmup_artistsSync => 'アーティスト データを同期しています...';

  @override
  String get warmup_subscription => 'サブスクリプション情報を読み込み中...';

  @override
  String get warmup_dataSourceCache => 'データ ソース キャッシュを初期化しています...';

  @override
  String get warmup_galleryFileCount => 'ギャラリー ファイルをスキャンしています...';

  @override
  String get warmup_cooccurrenceData => 'タグ共起データをロードしています...';

  @override
  String get warmup_group_basicUI => '基本的な UI サービスを初期化しています...';

  @override
  String get warmup_group_basicUI_complete => '基本的な UI サービスの準備が完了しました';

  @override
  String get warmup_group_dataServices => 'データ サービスを初期化しています...';

  @override
  String get warmup_group_dataServices_complete => 'データ サービスの準備が完了しました';

  @override
  String get warmup_group_networkServices => 'ネットワーク サービスを初期化しています...';

  @override
  String get warmup_group_networkServices_complete => 'ネットワーク サービスの準備が完了しました';

  @override
  String get warmup_group_cacheServices => 'キャッシュ サービスを初期化しています...';

  @override
  String get warmup_group_cacheServices_complete => 'キャッシュ サービスの準備が完了しました';

  @override
  String get warmup_cooccurrenceInit => '共起データを初期化しています...';

  @override
  String get warmup_translationInit => '翻訳データを初期化しています...';

  @override
  String get warmup_danbooruTagsInit => 'Danbooru タグを初期化しています...';

  @override
  String get warmup_dataMigration => 'Hive / Vibe / 画像データを移行しています...';

  @override
  String warmup_dataMigrationFailed(Object details) {
    return 'データ移行に失敗しました: $details';
  }

  @override
  String get warmup_galleryDataSource => 'ギャラリー インデックスを初期化しています...';

  @override
  String get warmup_checkAndRecoverData => 'データの整合性をチェックしています...';

  @override
  String get warmup_group_dataSourceInitialization =>
      'データ ソース サービスを初期化しています...';

  @override
  String get warmup_group_dataSourceInitialization_complete =>
      'データ ソース サービスの準備が完了しました';

  @override
  String warmup_fetchingTags(Object message) {
    return 'タグを同期しています: $message';
  }

  @override
  String get warmup_fetchingTagDataFromServer => 'サーバーからタグデータを取得しています...';

  @override
  String get warmup_fetchingGeneralTags => '一般タグを取得しています...';

  @override
  String get warmup_fetchingCharacterTags => 'キャラクタータグを取得しています...';

  @override
  String get warmup_fetchingCopyrightTags => '作品タグを取得しています...';

  @override
  String get warmup_fetchingMetaTags => 'メタタグを取得しています...';

  @override
  String get resolution_groupNormal => '正常';

  @override
  String get resolution_groupLarge => 'ラージ';

  @override
  String get resolution_groupWallpaper => '壁紙';

  @override
  String get resolution_groupSmall => '小';

  @override
  String get resolution_groupCustom => 'カスタム';

  @override
  String get resolution_typePortrait => '縦長';

  @override
  String get resolution_typeLandscape => '横長';

  @override
  String get resolution_typeSquare => 'スクエア';

  @override
  String get resolution_typeCustom => 'カスタム';

  @override
  String get resolution_width => '幅';

  @override
  String get resolution_height => '高さ';

  @override
  String get generation_invalidResolution => '無効な解像度';

  @override
  String generation_invalidResolutionHint(
    int width,
    int height,
    int suggestedWidth,
    int suggestedHeight,
  ) {
    return '$width×$height は生成に使用できません。幅と高さは 64 の倍数で、各辺は 4096 以下、総ピクセル数は 3,145,728 以下である必要があります。最も近い有効なサイズは $suggestedWidth×$suggestedHeight です。';
  }

  @override
  String get generation_invalidInpaintFrameHint =>
      'フレームを画像内に収め、出力サイズに縮小しても残る大きさでフレーム内にマスクを描いてください。';

  @override
  String get generation_unreadableInpaintImageHint =>
      '元画像またはマスクを読み込めません。画像またはマスクを読み込み直してから、もう一度お試しください。';

  @override
  String get generation_emptyInpaintMask => 'インペイントマスクがサンプリング後に空になりました';

  @override
  String generation_emptyInpaintMaskHint(int gridSize) {
    return 'マスクが細すぎるか小さすぎるため、$gridSize ピクセル単位のグリッドでサンプリングすると再描画する領域が残りません。マスクを太くするか広げてから、もう一度お試しください。';
  }

  @override
  String get api_error_429 => '同時実行制限に達しました';

  @override
  String get api_error_429_hint =>
      'リクエストが多すぎます。しばらく待ってからもう一度お試しください (共有アカウントの場合に共通)';

  @override
  String get api_error_401 => '認証に失敗しました';

  @override
  String get api_error_401_hint => 'トークンが無効か、期限切れです。再度ログインしてください';

  @override
  String get api_error_402 => '残高が不足しています';

  @override
  String get api_error_402_hint => 'Anlas が不足しています。補充してもう一度お試しください';

  @override
  String get api_error_500 => 'サーバーエラー';

  @override
  String get api_error_500_hint => 'NovelAI サーバー エラー。後でもう一度試してください';

  @override
  String get api_error_503 => 'サービスが利用できません';

  @override
  String get api_error_503_hint => 'サーバーはメンテナンス中か過負荷状態です。後でもう一度試してください';

  @override
  String get api_error_timeout => 'リクエストのタイムアウト';

  @override
  String get api_error_timeout_hint => 'ネットワークタイムアウト。接続を確認してもう一度お試しください';

  @override
  String get api_error_network => 'ネットワークエラー';

  @override
  String get api_error_network_hint => 'サーバーに接続できません。ネットワークを確認してください';

  @override
  String get drop_processing => '画像を処理しています...';

  @override
  String get characterEditor_close => '閉じる';

  @override
  String get characterEditor_clearAll => 'すべてクリア';

  @override
  String get characterEditor_clearAllTitle => 'すべてのキャラクターをクリア';

  @override
  String get characterEditor_clearAllConfirm =>
      'すべてのキャラクターを削除しますか？この操作は元に戻せません。';

  @override
  String get characterEditor_editing => '編集中';

  @override
  String get characterEditor_nameHint => 'キャラクター名を入力してください';

  @override
  String get characterEditor_enabled => '有効';

  @override
  String get characterEditor_promptHint => 'このキャラクターのプロンプトを入力してください...';

  @override
  String get characterEditor_negativePromptHint =>
      'このキャラクターの除外したい要素を入力してください...';

  @override
  String get characterCanvas_title => 'キャラクター位置';

  @override
  String get characterCanvas_aiChoice => 'AIにおまかせ';

  @override
  String get characterCanvas_custom => 'カスタム';

  @override
  String get characterCanvas_aiHint => 'AIがすべてのキャラクターの位置を自動で決めます';

  @override
  String get characterCanvas_dragHint => 'アンカーをドラッグして位置を設定し、離すと反映されます';

  @override
  String get characterCanvas_guide => '構図ガイド';

  @override
  String get characterCanvas_guideNone => 'なし';

  @override
  String get characterCanvas_guideThirds => '三分割';

  @override
  String get characterCanvas_guidePhi => '黄金比';

  @override
  String get characterCanvas_guideGrid => 'グリッド';

  @override
  String get characterCanvas_guideColumns => '列';

  @override
  String get characterCanvas_guideRows => '行';

  @override
  String get characterEditor_genderFemale => '女性';

  @override
  String get characterEditor_genderMale => '男性';

  @override
  String get characterEditor_genderOther => 'その他';

  @override
  String get characterEditor_addFemale => 'F';

  @override
  String get characterEditor_addMale => 'M';

  @override
  String get characterEditor_addOther => 'その他';

  @override
  String get characterEditor_addFromLibrary => 'ライブラリ';

  @override
  String get characterEditor_moveUp => '上に移動';

  @override
  String get characterEditor_moveDown => '下に移動';

  @override
  String get toolbar_randomPrompt => 'ランダムなプロンプト';

  @override
  String get randomPromptToolsHiddenHint => 'ランダムプロンプトツールは設定で非表示になっています';

  @override
  String get toolbar_fullscreenEdit => 'フルスクリーン編集';

  @override
  String get toolbar_clear => 'クリア';

  @override
  String get toolbar_confirmClear => 'クリアの確認';

  @override
  String get toolbar_settings => '設定';

  @override
  String get characterTooltip_disabledLabel => '無効';

  @override
  String get characterTooltip_notSet => '未設定';

  @override
  String get characterTooltip_previewTitle => 'キャラクタープレビュー';

  @override
  String characterTooltip_enabledSummary(int enabled, int total) {
    return '$enabled / $total 有効';
  }

  @override
  String tagLibrary_generatedCharacters(Object count) {
    return '$count キャラクターを生成しました';
  }

  @override
  String tagLibrary_generateFailed(Object error) {
    return '生成に失敗しました: $error';
  }

  @override
  String get randomPrompt_unsupportedModel => '公式ランダムワードリストは利用できません';

  @override
  String get randomPrompt_unsupportedModelHint =>
      'このモデルに対応する NovelAI 公式ランダムレシピはありません。対応モデルを選択するか、自分のカスタムプリセットを使用してください。';

  @override
  String get naiMode_noTags => 'タグがありません';

  @override
  String get naiAlgorithm_mainPrompt => 'メイン プロンプト';

  @override
  String tagGroup_tagCount(Object count) {
    return '$count タグ';
  }

  @override
  String get addGroup_tagGroupTab => 'タググループ';

  @override
  String get addGroup_displayNameLabel => '表示名 (オプション)';

  @override
  String get addGroup_targetCategoryLabel => '対象カテゴリ';

  @override
  String get addGroup_poolTab => 'Danbooru プール';

  @override
  String globalSettings_saveFailed(Object error) {
    return '保存に失敗しました: $error';
  }

  @override
  String get globalSettings_category_hairColor => '髪の色';

  @override
  String get globalSettings_category_eyeColor => '目の色';

  @override
  String get globalSettings_category_hairStyle => 'ヘアスタイル';

  @override
  String get globalSettings_category_expression => '式';

  @override
  String get globalSettings_category_pose => 'ポーズ';

  @override
  String get globalSettings_category_clothing => '衣類';

  @override
  String get globalSettings_category_accessory => 'アクセサリ';

  @override
  String get globalSettings_category_bodyFeature => 'ボディの特徴';

  @override
  String get globalSettings_category_background => '背景';

  @override
  String get globalSettings_category_scene => 'シーン';

  @override
  String get globalSettings_category_style => 'スタイル';

  @override
  String get nav_generate => '生成';

  @override
  String get nav_gallery => 'ライブラリ';

  @override
  String get nav_settings => '設定';

  @override
  String get sync_preparing => '同期の準備中...';

  @override
  String sync_fetching(Object category) {
    return '$category を取得しています...';
  }

  @override
  String get sync_processing => 'データを処理しています...';

  @override
  String get sync_saving => '保存中...';

  @override
  String sync_completed(Object count) {
    return '同期が完了しました。$count タグ';
  }

  @override
  String sync_failed(Object error) {
    return '同期に失敗しました: $error';
  }

  @override
  String sync_extracting(Object poolName) {
    return '$poolName タグを抽出しています...';
  }

  @override
  String get sync_merging => 'タグを結合しています...';

  @override
  String sync_fetching_tags(Object groupName) {
    return '$groupName タグの人気度を取得しています...';
  }

  @override
  String get sync_filtering => 'タグをフィルタリングしています...';

  @override
  String get sync_done => '同期が完了しました';

  @override
  String get time_just_now => 'ただいま';

  @override
  String time_minutes_ago(Object n) {
    return '$n 分前';
  }

  @override
  String time_hours_ago(Object n) {
    return '$n 時間前';
  }

  @override
  String time_days_ago(Object n) {
    return '$n 日前';
  }

  @override
  String get time_never_synced => '同期されていません';

  @override
  String get preset_resetToDefault => 'デフォルトにリセット';

  @override
  String get newPresetDialog_title => '新しいプリセットを作成';

  @override
  String get newPresetDialog_blank => '完全に空白';

  @override
  String get newPresetDialog_blankDesc => 'プリセット コンテンツを持たずにプリセットを最初から作成します';

  @override
  String get newPresetDialog_template => 'デフォルトのプリセットに基づく';

  @override
  String get newPresetDialog_templateDesc => 'デフォルトのプリセットからすべての設定を開始点としてコピーします';

  @override
  String get category_dialogTitle => 'カテゴリの作成';

  @override
  String get category_nameHint => 'カテゴリ名を入力してください';

  @override
  String get category_nameRequired => '名前は必須です';

  @override
  String get category_selectEmoji => '絵文字を選択してください';

  @override
  String get category_noRecentEmoji => '最近の絵文字はありません';

  @override
  String get category_searchEmoji => '絵文字を検索';

  @override
  String get characterCountConfig_title => 'キャラクター数設定';

  @override
  String get characterCountConfig_weight => 'ウェイト';

  @override
  String get characterCountConfig_solo => 'ソロ';

  @override
  String get characterCountConfig_duo => 'デュオ';

  @override
  String get characterCountConfig_trio => 'トリオ';

  @override
  String get characterCountConfig_noHumans => '人間は存在しません';

  @override
  String get characterCountConfig_multiPerson => '複数人';

  @override
  String get characterCountConfig_customizable => 'カスタマイズ可能';

  @override
  String get characterCountConfig_mainPrompt => 'メイン プロンプト';

  @override
  String get characterCountConfig_characterPrompt => 'キャラクタープロンプト';

  @override
  String get characterCountConfig_addTagOption => 'キャラクタータグを追加';

  @override
  String get characterCountConfig_addMultiPersonCombo => '複数人コンボを追加';

  @override
  String get characterCountConfig_displayName => '表示名';

  @override
  String get characterCountConfig_displayNameHint => '例: トラップ';

  @override
  String get characterCountConfig_mainPromptLabel => 'メイン プロンプト タグ';

  @override
  String get characterCountConfig_mainPromptHint =>
      '例: ソロ、女の子 2 人、女の子 1 人、男の子 1 人';

  @override
  String get characterCountConfig_personCount => '人数:';

  @override
  String get characterCountConfig_slotConfig => 'キャラクタースロット構成';

  @override
  String get characterCountConfig_slot => 'スロット';

  @override
  String get characterCountConfig_customSlots => 'カスタム スロット';

  @override
  String get characterCountConfig_customSlotsTitle => 'キャラクタースロット管理';

  @override
  String get characterCountConfig_customSlotsDesc =>
      '利用可能なキャラクター スロット オプションを追加または削除します';

  @override
  String get characterCountConfig_addSlotHint => '例: トラップ 1 つ、フタナリ 1 つ';

  @override
  String get characterCountConfig_slotExists => 'このスロットはすでに存在します';

  @override
  String get randomManager_algorithmConfig => 'アルゴリズム構成';

  @override
  String get randomManager_characterCountWeight => 'キャラクター数の重み';

  @override
  String get randomManager_genderWeight => '性別の重み';

  @override
  String get randomManager_enableSeasonalWordlists => '季節の単語リストを有効にする';

  @override
  String get randomManager_enableSeasonalWordlistsDesc =>
      'クリスマス、ハロウィーン、その他の特別な日の単語リスト';

  @override
  String get randomManager_globalEmphasisProbability => 'グローバル強調確率';

  @override
  String get randomManager_tagGroupList => 'タググループ';

  @override
  String get randomManager_deleteTagGroupTitle => 'タググループの削除';

  @override
  String randomManager_deleteTagGroupConfirm(Object name) {
    return 'タグ グループ「$name」を削除しますか?この操作は元に戻すことができません。';
  }

  @override
  String randomManager_branchOutputBadge(String name) {
    return '「$name」の条件分岐から出力';
  }

  @override
  String randomManager_branchOutputBadgeMultiple(String name, int count) {
    return '「$name」など $count 件の条件分岐から出力';
  }

  @override
  String get randomManager_branchOutputTooltip =>
      'このタググループは通常の抽選に参加せず、参照している分岐が選ばれたときだけ出力されます。それらの分岐を無効化または削除すると通常の抽選に戻ります。タップすると分岐を開きます。';

  @override
  String randomManager_deleteBranchTargetWarning(String names) {
    return '「$names」の条件分岐がこのタググループを参照しています。削除すると、それらの分岐のこの項目は無効として表示されます。';
  }

  @override
  String randomManager_tagGroupCount(Object count) {
    return '$count タグ グループ';
  }

  @override
  String get randomManager_categories => 'カテゴリ';

  @override
  String get randomManager_addTagGroup => 'タググループの追加';

  @override
  String get randomManager_addCategory => 'カテゴリを追加';

  @override
  String get randomManager_noCategories => 'カテゴリがありません';

  @override
  String get randomManager_noCategoriesHint => '[カテゴリを追加] をクリックして設定を開始してください';

  @override
  String get randomManager_globalPeopleSettings => 'グローバルキャラクター設定';

  @override
  String get randomManager_importPreset => 'プリセットのインポート';

  @override
  String get randomManager_importPresetSubtitle =>
      'JSON テキストからランダムな構成プリセットをインポートします';

  @override
  String get randomManager_exportCurrentPreset => '現在のプリセットをエクスポート';

  @override
  String get randomManager_noPresetSelected => 'プリセットが選択されていません';

  @override
  String get randomManager_selectPresetFirst => '最初にプリセットを選択してください';

  @override
  String get randomManager_defaultPresetReadonly =>
      'デフォルトのプリセットは読み取り専用です。まずカスタム プリセットを作成またはコピーします。';

  @override
  String randomManager_presetImported(Object name) {
    return 'インポートされたプリセット「$name」';
  }

  @override
  String get randomManager_defaultPreset => 'NovelAI 公式プリセット';

  @override
  String get randomManager_femaleClothing => '女性服';

  @override
  String get randomManager_maleClothing => '男性服';

  @override
  String get randomManager_generalClothing => '一般衣料品';

  @override
  String get randomManager_femaleBodyType => '女性の体型';

  @override
  String get randomManager_maleBodyType => '男性の体型';

  @override
  String get randomManager_generalBodyType => '一般的な体型';

  @override
  String get randomManager_soloFemale => '女性';

  @override
  String get randomManager_soloMale => '男性';

  @override
  String get randomManager_duoGirls => '二人の女の子';

  @override
  String get randomManager_duoMixed => '女の子と男の子';

  @override
  String get randomManager_duoBoys => '二人の少年';

  @override
  String get randomManager_trioGirls => '3 人の女の子';

  @override
  String get randomManager_trioTwoGirlsOneBoy => '女の子 2 人と男の子 1 人';

  @override
  String get randomManager_trioOneGirlTwoBoys => '女の子 1 人と男の子 2 人';

  @override
  String get randomManager_trioBoys => '3 人の男の子';

  @override
  String get randomManager_noHumanScene => '人間のいないシーン';

  @override
  String randomManager_presetCreated(Object name) {
    return 'プリセット「$name」を作成しました';
  }

  @override
  String randomManager_deletePresetConfirm(Object name) {
    return '「$name」を削除しますか?これを元に戻すことはできません。';
  }

  @override
  String get randomManager_syncCompleted => 'Danbooru タグが同期されました';

  @override
  String randomManager_syncFailed(Object error) {
    return '同期に失敗しました: $error';
  }

  @override
  String get randomManager_resetDefaultTitle => 'デフォルトにリセット';

  @override
  String get randomManager_resetDefaultContent =>
      '公式のデフォルト構成を復元します。\nカスタム タグ グループは保持されますが、無効になります。';

  @override
  String get randomManager_resetDefaultConfirm => 'リセット';

  @override
  String get randomManager_resetDefaultDone => 'デフォルト構成にリセット';

  @override
  String get randomManager_importExport => 'インポート / エクスポート';

  @override
  String get randomManager_syncDanbooruTags => 'Danbooru タグを同期';

  @override
  String get randomManager_unknownError => '不明なエラー';

  @override
  String get randomManager_readOnlyMode => '読み取り専用モード';

  @override
  String get randomManager_readOnlyTooltip =>
      '現在のプリセットはデフォルトのプリセットであるため、すべての構成項目がロックされています';

  @override
  String get randomManager_global => 'グローバル';

  @override
  String randomManager_addTagGroupSubtitle(Object category) {
    return '「$category」に追加';
  }

  @override
  String get randomManager_tagGroupName => 'タググループ名';

  @override
  String get randomManager_tagGroupNameHint => 'タググループ名を入力してください';

  @override
  String get randomManager_tagGroupNameRequired => 'タググループ名を入力してください';

  @override
  String get randomManager_customTab => 'カスタム';

  @override
  String get randomManager_tagList => 'タグリスト';

  @override
  String get randomManager_tagListHelp => '1 行に 1 つのタグ。タグまたはタグ:ウェイトをサポートします。';

  @override
  String get randomManager_searchTagGroup => 'タグ グループを検索...';

  @override
  String get randomManager_searchPool => '検索プール...';

  @override
  String randomManager_itemCount(Object count) {
    return '$count アイテム';
  }

  @override
  String get randomManager_noMatchingTagGroup => '一致するタグ グループが見つかりませんでした';

  @override
  String get randomManager_noMatchingPool => '一致するプールが見つかりませんでした';

  @override
  String get randomManager_cannotLoadPreview => 'プレビューを読み込めません';

  @override
  String get randomManager_openInDanbooru => 'Danbooru で表示';

  @override
  String get randomManager_editTagGroup => 'タググループの編集';

  @override
  String get randomManager_basicTab => '基本';

  @override
  String randomManager_tagsTab(Object count) {
    return 'タグ ($count)';
  }

  @override
  String get randomManager_diyAbilitiesTab => 'DIY 機能';

  @override
  String get randomManager_selectionSingle => 'シングル';

  @override
  String get randomManager_selectionSingleDesc => '重み付けされたランダムな 1 つの選択';

  @override
  String get randomManager_selectionAll => 'すべて';

  @override
  String get randomManager_selectionAllDesc => 'すべてのタグを選択';

  @override
  String get randomManager_selectionMultipleCount => '複数のカウント';

  @override
  String get randomManager_selectionMultipleCountDesc => '指定されたカウントを選択してください';

  @override
  String get randomManager_selectionMultipleProbability => '多重確率';

  @override
  String get randomManager_selectionMultipleProbabilityDesc => '各タグを個別に評価します';

  @override
  String get randomManager_selectionSequential => 'シーケンシャル';

  @override
  String get randomManager_selectionSequentialDesc => 'バッチ間で状態を維持する';

  @override
  String get randomManager_noTags => 'タグがありません';

  @override
  String get randomManager_conditionalBranch => '条件分岐';

  @override
  String get randomManager_conditionalBranchDesc => '変数値に基づいて異なるタグのサブセットを選択します';

  @override
  String get randomManager_dependencyConfig => '依存関係構成';

  @override
  String get randomManager_dependencyConfigDesc => 'カウントの選択を他のカテゴリ値に依存させる';

  @override
  String get randomManager_visibilityRules => '可視性ルール';

  @override
  String get randomManager_visibilityRulesDesc => '構成に基づいて生成するかどうかを決定';

  @override
  String get randomManager_timeCondition => '時間条件';

  @override
  String get randomManager_timeConditionDesc => '特定の日付範囲内で有効にする';

  @override
  String get randomManager_postProcessRules => '後処理ルール';

  @override
  String get randomManager_postProcessRulesDesc => '選択したタグに基づいて競合を削除します';

  @override
  String get randomManager_emphasisProbability => '強調確率';

  @override
  String get randomManager_probability => '確率';

  @override
  String get randomManager_selectionMode => '選択モード';

  @override
  String get randomManager_previewGeneration => '出力プレビュー';

  @override
  String get randomManager_generating => '生成中';

  @override
  String get randomManager_generate => 'サンプルを生成';

  @override
  String get randomManager_generationFailed => '生成に失敗しました';

  @override
  String get randomManager_copy => 'すべてコピー';

  @override
  String get randomManager_regenerate => '別のサンプルを生成';

  @override
  String get randomManager_copiedToClipboard => 'クリップボードにコピーされました';

  @override
  String get randomManager_selectPresetRequired => 'プリセットを選択してください';

  @override
  String randomManager_characterCountLabel(Object count) {
    return '$count キャラクター';
  }

  @override
  String randomManager_tagCountLabel(Object count) {
    return '$count タグ';
  }

  @override
  String get randomManager_previewHint => 'サンプルはまだ生成されていません';

  @override
  String get randomManager_moreActions => 'その他のアクション';

  @override
  String get scope_character => 'キャラクター';

  @override
  String get scope_all => '両方';

  @override
  String get vibeParseFailed => 'Vibe ファイルの解析に失敗しました';

  @override
  String get localGallery_progressiveLoadError => '画像のロードに失敗しました';

  @override
  String get localGallery_noImagesFound => '画像が見つかりませんでした';

  @override
  String get localGallery_unknownError => '不明なエラー';

  @override
  String localGallery_loadFailed(Object error) {
    return 'ロードに失敗しました: $error';
  }

  @override
  String get localGallery_indexingLocalImages => 'ローカル画像のインデックスを作成しています...';

  @override
  String get localGallery_emptyTitle => 'ローカル イメージがありません';

  @override
  String get localGallery_emptyScopeTitle => 'ここにはまだ画像がありません';

  @override
  String get localGallery_emptySubtitle => '生成された画像はここに保存されます';

  @override
  String get localGallery_noMatchingResults => '一致する結果はありません';

  @override
  String get localGallery_loadingGroupedImages => 'グループ化された画像を読み込み中...';

  @override
  String localGallery_jumpedToMonth(Object year, Object month) {
    return '$year-$month にジャンプしました';
  }

  @override
  String get localGallery_title => 'ローカル ギャラリー';

  @override
  String get localGallery_allImages => 'すべての画像';

  @override
  String get localGallery_categoryPanelTitle => 'カテゴリ';

  @override
  String get localGallery_searchFilenamePromptPlaceholder =>
      'ファイル名/プロンプトを検索します。カンマで区切られた用語は一緒に照合されます...';

  @override
  String get localGallery_selectCurrentPage => 'ページを選択';

  @override
  String get localGallery_deselectCurrentPage => 'ページの選択を解除';

  @override
  String get localGallery_selectAllResults => 'すべて選択';

  @override
  String get localGallery_deselectAllResults => 'すべての選択を解除';

  @override
  String get localGallery_moveSelected => '移動';

  @override
  String get localGallery_packSelected => 'パック';

  @override
  String get localGallery_editMetadata => 'タグを編集';

  @override
  String get localGallery_switchToGridView => 'グリッド ビューに切り替える';

  @override
  String get localGallery_switchToDateGroupedView => '日付グループ化ビューに切り替える';

  @override
  String get localGallery_openFilterPanel => 'フィルター パネルを開く';

  @override
  String get localGallery_hideCategoryPanel => 'カテゴリ パネルを非表示にする';

  @override
  String get localGallery_showCategoryPanel => 'カテゴリ パネルを表示';

  @override
  String get localGallery_enterSelectionMode => '選択モードに入ります';

  @override
  String get localGallery_refreshTooltip =>
      'ギャラリーを更新\n\n新しい画像または変更された画像を自動的に検出し、インデックスを更新します';

  @override
  String get localGallery_tagIntersection => 'タグの交差';

  @override
  String get localGallery_createCategoryTitle => '新しいカテゴリ';

  @override
  String get localGallery_createCategoryHint => 'カテゴリ名を入力してください';

  @override
  String get localGallery_createCategoryConfirm => '作成';

  @override
  String get localGallery_createSubCategoryTitle => '新しいサブカテゴリ';

  @override
  String get localGallery_showInFolder => 'フォルダー内に表示';

  @override
  String get localGallery_promptCopied => 'プロンプトがコピーされました';

  @override
  String get localGallery_seedCopied => 'シードがコピーされました';

  @override
  String localGallery_confirmDeleteImageContent(Object name) {
    return '画像「$name」を削除しますか?\n\nこれを元に戻すことはできません。';
  }

  @override
  String get localGallery_imageDeleted => '画像が削除されました';

  @override
  String localGallery_deleteCleanupFailed(Object error) {
    return '画像ファイルはすでにありません。ギャラリーの記録を整理できませんでした。$error';
  }

  @override
  String get localGallery_deleteRegistryCleanupFailed =>
      '派生画像の登録情報を削除できませんでした。';

  @override
  String get localGallery_deleteIndexCleanupFailed => 'ギャラリーの記録を更新できませんでした。';

  @override
  String localGallery_deleteFailed(Object error) {
    return '削除に失敗しました: $error';
  }

  @override
  String get localGallery_categoryDeleteContent =>
      'このカテゴリを削除しますか?フォルダーとその内容は保持されます。';

  @override
  String get localGallery_protectedDeleteCategoryTitle => '保護モード: カテゴリの削除の確認';

  @override
  String get localGallery_protectedDeleteCategoryContent =>
      'これにより、カテゴリ レコードが削除されます。フォルダーとその内容は保持されます。もう一度確認してください。';

  @override
  String get localGallery_confirmDelete => '削除の確認';

  @override
  String get localGallery_confirmMoveImageTitle => '保護モード: 画像の移動を確認';

  @override
  String get localGallery_confirmMoveImageContent =>
      'これにより、画像がターゲット カテゴリ フォルダーに移動されます。これが誤ってドラッグされたものではないことを確認します。';

  @override
  String get localGallery_confirmMove => '移動の確認';

  @override
  String get localGallery_imageMovedToCategory => '画像がカテゴリに移動されました';

  @override
  String get localGallery_saveDirectoryNotSet => '保存ディレクトリが設定されていません';

  @override
  String get localGallery_folderNotFound => 'フォルダーが見つかりません';

  @override
  String localGallery_openFolderFailed(Object error) {
    return 'フォルダーを開けませんでした: $error';
  }

  @override
  String get localGallery_protectedDeleteTitle => '保護モード: 削除を再度確認してください';

  @override
  String localGallery_protectedDeleteImagesContent(Object count) {
    return 'これにより、$count 個のローカル イメージ ファイルが完全に削除されます。これを元に戻すことはできません。';
  }

  @override
  String get localGallery_protectedBulkMoveTitle => '保護モード: 一括移動の確認';

  @override
  String localGallery_protectedBulkMoveContent(Object count) {
    return 'これにより、$count ローカル画像ファイルがターゲット カテゴリに移動されます。これが間違いではないことを確認してください。';
  }

  @override
  String localGallery_importParamsFailed(Object error) {
    return 'パラメータのインポートに失敗しました: $error';
  }

  @override
  String localGallery_protectedDeleteImageContent(Object name) {
    return 'これにより、イメージ「$name」が完全に削除されます。これを元に戻すことはできません。';
  }

  @override
  String get localGallery_saveZipArchive => 'ZIP アーカイブを保存';

  @override
  String get localGallery_zipMetadataTitle => 'ZIP をエクスポート';

  @override
  String get localGallery_zipMetadataDescription =>
      'ZIP 内の画像に埋め込みメタデータを残すか選択します。元の画像ファイルは変更されません。';

  @override
  String get localGallery_zipIncludeMetadata => 'メタデータを保持';

  @override
  String get localGallery_zipIncludeMetadataDescription =>
      '元の画像ファイルを変更せずにパックします。';

  @override
  String get localGallery_zipExcludeMetadata => 'すべてのメタデータを削除';

  @override
  String get localGallery_zipExcludeMetadataDescription =>
      'ZIP 専用のサニタイズ済みコピーを作成し、PNG テキストチャンク、EXIF、NovelAI ステルス透かしデータを削除します。';

  @override
  String bulkMetadataEdit_title(Object count) {
    return '$count 枚の画像のタグを一括編集';
  }

  @override
  String get bulkMetadataEdit_tagsToAdd => '追加するタグ';

  @override
  String get bulkMetadataEdit_tagsToAddHint => '追加するタグを入力...';

  @override
  String get bulkMetadataEdit_tagsToRemove => '削除するタグ';

  @override
  String get bulkMetadataEdit_tagsToRemoveHint => '削除するタグを入力...';

  @override
  String get bulkMetadataEdit_noChanges => '追加または削除するタグを1つ以上指定してください';

  @override
  String localGallery_packingImages(Object count) {
    return '$count 個の画像をパッキングしています...';
  }

  @override
  String localGallery_packedImages(Object count) {
    return '$count 個の画像をパックしました';
  }

  @override
  String localGallery_packingProgress(Object current, Object total) {
    return '$total 枚中 $current 枚目をパックしています...';
  }

  @override
  String get localGallery_packPartialTitle => '一部の画像をエクスポートできませんでした';

  @override
  String localGallery_packedImagesWithFailures(Object exported, Object failed) {
    return 'ZIP を作成しました：$exported 枚を追加、$failed 枚は追加できませんでした';
  }

  @override
  String get localGallery_packFailed => '画像のパックに失敗しました';

  @override
  String localGallery_packFailedWithDetails(Object error) {
    return 'ZIP の作成に失敗しました：$error';
  }

  @override
  String get localGallery_packAlreadyInProgress => '画像の ZIP エクスポートはすでに進行中です';

  @override
  String get localGallery_imageFileMissing => '画像ファイルが存在しません';

  @override
  String get localGallery_sentToImageToImage => '画像を Image2Image に送信しました';

  @override
  String localGallery_sendFailed(Object error) {
    return '送信失敗: $error';
  }

  @override
  String get localGallery_sentToReversePrompt => '画像がリバース プロンプトに送信されました';

  @override
  String localGallery_sendToKritaFailed(Object error) {
    return 'Krita への送信に失敗しました: $error';
  }

  @override
  String get localGallery_sendToImg2Img => 'Image2Image に送信';

  @override
  String get localGallery_moreImageActions => 'その他の画像操作';

  @override
  String get localGallery_sendToReversePrompt => '逆プロンプトに送信';

  @override
  String get localGallery_sendToStyleTransfer => 'バイブストランスファーに送信';

  @override
  String get localGallery_sendToPreciseReference => '精密参照に送信';

  @override
  String get localGallery_sendToKrita => 'Krita に送信';

  @override
  String get localGallery_importImageMetadata => '画像メタデータをインポート';

  @override
  String get localGallery_copyPrompt => 'プロンプトのコピー';

  @override
  String get localGallery_copySeed => 'シードをコピー';

  @override
  String get localGallery_dragToShare => 'ドラッグして共有';

  @override
  String get localGallery_moveToRoot => 'ルートに移動';

  @override
  String get localGallery_cachingMetadata => 'メタデータをキャッシュしています...';

  @override
  String get localGallery_metadataCacheStats => 'メタデータ キャッシュ統計';

  @override
  String get localGallery_totalImages => '合計画像数';

  @override
  String get localGallery_withMetadata => 'メタデータあり';

  @override
  String get localGallery_skipped => 'スキップされました';

  @override
  String get localGallery_remaining => '残り';

  @override
  String get localGallery_clearFilters => 'フィルターをクリア';

  @override
  String get slideshow_of => '件中';

  @override
  String get slideshow_play => 'プレイ';

  @override
  String get slideshow_pause => '一時停止';

  @override
  String get slideshow_previous => '前へ';

  @override
  String get slideshow_next => '次へ';

  @override
  String get slideshow_exit => '終了 (Esc)';

  @override
  String get slideshow_noImages => '表示する画像がありません';

  @override
  String get slideshow_keyboardHint =>
      '← → を使用して移動し、Space を使用して再生/一時停止し、Esc を使用して終了します';

  @override
  String get comparison_noImages => '表示する画像がありません';

  @override
  String get comparison_tooManyImages => '画像が多すぎます';

  @override
  String get comparison_maxImages => '比較できる画像は最大 4 つです';

  @override
  String get comparison_followMouse => 'マウスに追従';

  @override
  String get comparison_followMouseHint =>
      'マウスを動かすと比較の分割線が移動します。画像のドラッグで表示位置を移動できます。';

  @override
  String get comparison_close => '詳細比較';

  @override
  String get comparison_zoomHint => 'ピンチまたはスクロールして個別にズームします';

  @override
  String get comparison_loadError => '画像のロードに失敗しました';

  @override
  String get statistics_title => '統計';

  @override
  String get statistics_noData => '利用可能な統計はありません';

  @override
  String get statistics_generateFirst => '最初にいくつかの画像を生成します';

  @override
  String get statistics_totalImages => '合計画像数';

  @override
  String get statistics_totalSize => '合計サイズ';

  @override
  String get statistics_favorites => 'お気に入り';

  @override
  String get statistics_parameterDistribution => 'パラメータ分布';

  @override
  String get statistics_parameterOther => 'その他';

  @override
  String get statistics_additionalStats => '追加の統計';

  @override
  String get statistics_averageFileSize => '平均ファイルサイズ';

  @override
  String get statistics_withMetadata => 'メタデータ付きの画像';

  @override
  String get statistics_justNow => 'たった今';

  @override
  String statistics_minutesAgo(Object count) {
    return '$count 分前';
  }

  @override
  String statistics_hoursAgo(Object count) {
    return '$count 時間前';
  }

  @override
  String statistics_daysAgo(Object count) {
    return '$count 日前';
  }

  @override
  String get statistics_anlasCost => 'Anlas コスト';

  @override
  String get statistics_totalAnlasCost => '総コスト';

  @override
  String get statistics_avgDailyCost => '1 日の平均';

  @override
  String get statistics_noAnlasData => 'Anlas 消費データがありません';

  @override
  String get statistics_noAnlasInPeriod => '選択した期間に Anlas 消費はありません';

  @override
  String get statistics_periodSelectorTooltip => '集計期間を選択';

  @override
  String get statistics_periodWeek => '直近 1 週間';

  @override
  String get statistics_periodMonth => '直近 1 か月';

  @override
  String get statistics_periodThreeMonths => '直近 3 か月';

  @override
  String get statistics_periodYear => '直近 1 年';

  @override
  String get statistics_periodAll => '全期間';

  @override
  String get statistics_periodCustom => '日数を指定';

  @override
  String statistics_periodDays(int count) {
    return '直近 $count 日';
  }

  @override
  String statistics_periodSummary(String start, String end, int count) {
    return '$start～$end・$count 日間';
  }

  @override
  String statistics_partialCoverage(String date, int count) {
    return '利用可能な記録は $date からです。1 日の平均は既存の $count 日間で計算されます';
  }

  @override
  String get statistics_customPeriodTitle => '集計日数を指定';

  @override
  String get statistics_customDaysHint => '日数';

  @override
  String statistics_customDaysError(int max) {
    return '1 から $max までの整数を入力してください';
  }

  @override
  String get statistics_daysUnit => '日';

  @override
  String get statistics_peakActivity => 'ピークアクティビティ';

  @override
  String get statistics_timeMorning => '朝';

  @override
  String get statistics_timeAfternoon => '午後';

  @override
  String get statistics_timeEvening => '夕方';

  @override
  String get statistics_timeNight => '夜';

  @override
  String get localGallery_advancedFilters => '高度なフィルター';

  @override
  String get localGallery_filterByModel => 'モデルによるフィルター';

  @override
  String get localGallery_filterBySampler => 'サンプラーによるフィルター';

  @override
  String get localGallery_filterBySteps => 'ステップごとにフィルターする';

  @override
  String get localGallery_filterByCfg => 'CFG スケールによるフィルター';

  @override
  String get localGallery_filterByResolution => '解像度によるフィルター';

  @override
  String get localGallery_filterSubtitle => '画像コレクションを正確にフィルタリングします';

  @override
  String get localGallery_modelHint => 'モデル名を入力してください...';

  @override
  String get localGallery_samplerHint => 'サンプラー名を入力してください...';

  @override
  String get localGallery_resolutionHint => '幅 x 高さ (例: 1024x1024)';

  @override
  String get localGallery_activeFiltersSet => 'フィルターセット';

  @override
  String get localGallery_applyFilters => 'フィルターを適用する';

  @override
  String get localGallery_resetAdvancedFilters => '詳細フィルターをリセット';

  @override
  String get bulkExport_format => '形式';

  @override
  String get bulkExport_jsonFormat => 'JSON';

  @override
  String get bulkExport_csvFormat => 'CSV';

  @override
  String get localGallery_group_today => '今日';

  @override
  String get localGallery_group_yesterday => '昨日';

  @override
  String get localGallery_group_thisWeek => '今週';

  @override
  String get localGallery_group_earlier => '以前';

  @override
  String localGallery_cannotOpenFolder(Object error) {
    return 'フォルダーを開けません: $error';
  }

  @override
  String get localGallery_permissionRequiredTitle => 'ストレージ権限が必要です';

  @override
  String get localGallery_permissionRequiredContent =>
      'ローカル ギャラリーには、生成された画像をスキャンするためのストレージ権限が必要です。\n\n設定で許可を与えて、もう一度お試しください。';

  @override
  String get localGallery_openSettings => '設定を開く';

  @override
  String get localGallery_firstTimeTipTitle => 'ヒント';

  @override
  String get localGallery_firstTimeTipContent =>
      '画像を右クリック (デスクトップ) または長押し (モバイル) すると、次のことができます。\n\n• プロンプトのコピー\n• コピーシード\n• 完全なメタデータの表示';

  @override
  String get localGallery_gotIt => 'わかりました';

  @override
  String get localGallery_undone => '元に戻しました';

  @override
  String get localGallery_redone => 'やり直し';

  @override
  String localGallery_undoneWithMissing(int count) {
    return '元に戻しましたが、移動または削除された $count 枚は対象外です';
  }

  @override
  String localGallery_redoneWithMissing(int count) {
    return 'やり直しましたが、移動または削除された $count 枚は対象外です';
  }

  @override
  String get localGallery_confirmBulkDelete => '一括削除の確認';

  @override
  String localGallery_confirmBulkDeleteContent(Object count) {
    return '$count 個の選択した画像を削除してもよろしいですか?\n\nこれにより、それらはファイル システムから永久に削除され、元に戻すことはできません。';
  }

  @override
  String localGallery_deletedImages(Object count) {
    return '$count 個の画像が削除されました';
  }

  @override
  String get localGallery_noCategoriesAvailable =>
      '利用可能なカテゴリがありません。先にカテゴリを作成してください。';

  @override
  String get localGallery_moveToCategory => 'カテゴリに移動';

  @override
  String get localGallery_albumSectionTitle => 'アルバム';

  @override
  String get localGallery_folderSectionTitle => 'フォルダー';

  @override
  String get localGallery_albumEmptyHint => 'アルバムがありません。右のボタンで作成できます';

  @override
  String get localGallery_createAlbum => 'アルバムを作成';

  @override
  String get localGallery_createSubAlbum => 'サブアルバムを作成';

  @override
  String get localGallery_moveAlbumToRoot => 'ルートへ移動';

  @override
  String get localGallery_moveAlbumUp => '一つ上へ移動';

  @override
  String get localGallery_moveCategoryUp => '一つ上へ移動';

  @override
  String get localGallery_createAlbumTitle => 'アルバムを作成';

  @override
  String get localGallery_createSubAlbumTitle => 'サブアルバムを作成';

  @override
  String get localGallery_createAlbumHint => 'アルバム名を入力';

  @override
  String get localGallery_deleteAlbumTitle => 'アルバムを削除';

  @override
  String get localGallery_deleteAlbumContent =>
      'このアルバムを削除します（画像ファイルには影響しません）。サブアルバムはルートに移動します。';

  @override
  String get localGallery_addedToAlbum => 'アルバムに追加しました';

  @override
  String get localGallery_albumAddFailed => 'アルバムへの追加に失敗しました';

  @override
  String get localGallery_albumSelectTitle => 'アルバムに追加';

  @override
  String get localGallery_addToAlbum => 'アルバムに追加';

  @override
  String get localGallery_removeFromAlbum => 'アルバムから削除';

  @override
  String localGallery_removedFromAlbum(Object count) {
    return '$count 枚の画像を削除しました';
  }

  @override
  String get localGallery_albumNoMembers => '選択した画像はこのアルバムにありません';

  @override
  String localGallery_addedToAlbumWithName(Object count, Object name) {
    return '$count 枚の画像を「$name」に追加しました';
  }

  @override
  String localGallery_imageCount(Object count) {
    return '$count 画像';
  }

  @override
  String localGallery_movedImages(Object count) {
    return '$count 個の画像を移動しました';
  }

  @override
  String get brushPreset_selectHint => 'ダブルタップしてこのブラシ プリセットを選択します';

  @override
  String get brushPreset_pencil => '鉛筆';

  @override
  String get brushPreset_fine => '細筆';

  @override
  String get brushPreset_standard => '標準ブラシ';

  @override
  String get brushPreset_soft => 'ソフトブラシ';

  @override
  String get brushPreset_airbrush => 'エアブラシ';

  @override
  String get brushPreset_marker => 'マーカー';

  @override
  String get brushPreset_thick => '太いブラシ';

  @override
  String get brushPreset_smudge => 'スマッジ ブラシ';

  @override
  String bulkProgress_progress(Object current, Object total) {
    return '$total の $current を処理しています';
  }

  @override
  String bulkProgress_success(Object count) {
    return '$count は成功しました';
  }

  @override
  String bulkProgress_failed(Object count) {
    return '$count が失敗しました';
  }

  @override
  String get bulkProgress_errors => 'エラー:';

  @override
  String bulkProgress_moreErrors(Object count) {
    return '...さらに $count 個のエラー';
  }

  @override
  String bulkProgress_completed(Object count) {
    return '$count 個のアイテムが完了しました';
  }

  @override
  String bulkProgress_completedWithErrors(Object success, Object failed) {
    return '$success は成功しました、$failed は失敗しました';
  }

  @override
  String get bulkProgress_title_delete => '画像の削除';

  @override
  String get bulkProgress_title_export => 'メタデータのエクスポート';

  @override
  String get bulkProgress_title_metadataEdit => 'メタデータの編集';

  @override
  String get bulkProgress_title_addToCollection => 'コレクションに追加';

  @override
  String get bulkProgress_title_removeFromCollection => 'コレクションから削除しています';

  @override
  String get bulkProgress_title_toggleFavorite => 'お気に入りを更新しています';

  @override
  String get bulkProgress_title_default => '処理中';

  @override
  String get bulkProgress_continueInBackground => 'バックグラウンドで続行';

  @override
  String get bulkProgress_operationAlreadyInProgress => '別の一括操作がすでに進行中です';

  @override
  String bulkProgress_errorDeleteFailed(String error) {
    return '画像の削除に失敗しました: $error';
  }

  @override
  String get bulkProgress_errorNoImagesToExport => 'エクスポートする画像がありません';

  @override
  String get bulkProgress_errorExportFailed => 'エクスポートに失敗しました';

  @override
  String bulkProgress_errorExportFailedWithDetails(String error) {
    return 'エクスポートに失敗しました: $error';
  }

  @override
  String get bulkProgress_errorNoMetadataChanges => '追加または削除するタグを入力してください';

  @override
  String bulkProgress_errorMetadataEditFailed(String error) {
    return '画像メタデータの編集に失敗しました: $error';
  }

  @override
  String bulkProgress_errorFavoriteFailed(String error) {
    return 'お気に入りの更新に失敗しました: $error';
  }

  @override
  String get bulkProgress_errorNoImagesForCollection => 'コレクションに追加する画像がありません';

  @override
  String bulkProgress_errorAddToCollectionFailed(String error) {
    return 'コレクションへの画像追加に失敗しました: $error';
  }

  @override
  String get bulkProgress_errorNothingToUndo => '元に戻す操作がありません';

  @override
  String bulkProgress_errorUndoFailed(String error) {
    return '元に戻せませんでした: $error';
  }

  @override
  String get bulkProgress_errorNothingToRedo => 'やり直す操作がありません';

  @override
  String bulkProgress_errorRedoFailed(String error) {
    return 'やり直せませんでした: $error';
  }

  @override
  String bulkProgress_replayIncomplete(int count) {
    return '$count 枚の画像を更新できませんでした。もう一度お試しください';
  }

  @override
  String get collectionSelect_filterHint => 'コレクションを検索...';

  @override
  String get statistics_chartTopTags => 'トップのタグ';

  @override
  String get statistics_chartAspectRatio => 'アスペクト比の分布';

  @override
  String get statistics_chartActivityHeatmap => 'アクティビティ ヒートマップ';

  @override
  String get statistics_chartHourlyDistribution => '時間別分布';

  @override
  String get statistics_chartWeekdayDistribution => '曜日別分布';

  @override
  String get statistics_aspectSquare => 'スクエア';

  @override
  String get statistics_aspectLandscape => '横長';

  @override
  String get statistics_aspectPortrait => '縦長';

  @override
  String get statistics_aspectOther => 'その他';

  @override
  String get statistics_refresh => '更新';

  @override
  String get statistics_retry => '再試行';

  @override
  String statistics_error(Object error) {
    return 'エラー: $error';
  }

  @override
  String get statistics_mostActiveDay => '最もアクティブな日';

  @override
  String get statistics_leastActiveDay => '最も活動的でない日';

  @override
  String get statistics_sunday => '日';

  @override
  String get statistics_monday => '月';

  @override
  String get statistics_tuesday => '火';

  @override
  String get statistics_wednesday => '水';

  @override
  String get statistics_thursday => '木';

  @override
  String get statistics_friday => '金';

  @override
  String get statistics_saturday => '土';

  @override
  String get fixedTags_label => '固定タグ';

  @override
  String get fixedTags_enabled => '有効';

  @override
  String get fixedTags_enabledOnly => '有効のみ';

  @override
  String get fixedTags_empty => '固定タグなし';

  @override
  String get fixedTags_emptyHint => '下のボタンをクリックして固定タグを追加すると、プロンプトに自動的に適用されます';

  @override
  String get fixedTags_manage => '固定タグの管理';

  @override
  String get fixedTags_add => '追加';

  @override
  String get fixedTags_edit => '固定タグの編集';

  @override
  String get fixedTags_openLibrary => 'ライブラリを開く';

  @override
  String get fixedTags_prefix => 'プレフィックス';

  @override
  String get fixedTags_suffix => 'サフィックス';

  @override
  String get fixedTags_weight => 'ウェイト';

  @override
  String get fixedTags_position => '位置';

  @override
  String get fixedTags_name => '名前';

  @override
  String get fixedTags_nameHint => '表示名を入力してください (オプション)';

  @override
  String get fixedTags_content => 'コンテンツ';

  @override
  String get fixedTags_contentHint => 'プロンプトの内容を入力してください。NAI 構文がサポートされています';

  @override
  String get fixedTags_syntaxHelp => '重みの強化/削減およびタグの代替のための NAI 構文をサポートします';

  @override
  String get fixedTags_linkedFromLibrary => 'ライブラリからリンクされました (双方向同期)';

  @override
  String get fixedTags_scope => '範囲';

  @override
  String get fixedTags_positive => 'プロンプト';

  @override
  String get fixedTags_negative => '除外したい要素';

  @override
  String get fixedTags_resetWeight => '1.0 にリセット';

  @override
  String get fixedTags_weightPreview => 'ウェイトプレビュー:';

  @override
  String get fixedTags_deleteTitle => '固定タグを削除';

  @override
  String fixedTags_deleteConfirm(Object name) {
    return '「$name」を削除してもよろしいですか?';
  }

  @override
  String fixedTags_enabledCount(Object enabled, Object total) {
    return '$enabled/$total が有効になりました';
  }

  @override
  String get fixedTags_saveToLibrary => 'ライブラリにも保存します';

  @override
  String get fixedTags_saveToLibraryHint => '後でタグ ライブラリで再利用するため';

  @override
  String get fixedTags_saveToCategory => 'カテゴリに保存';

  @override
  String get fixedTags_clearAll => 'すべてクリア';

  @override
  String get fixedTags_clearAllTitle => 'すべての固定タグをクリア';

  @override
  String fixedTags_clearAllConfirm(Object count) {
    return 'すべての $count 固定タグをクリアしてもよろしいですか?この操作は元に戻すことができません。';
  }

  @override
  String get fixedTags_clearedSuccess => 'すべての固定タグがクリアされました';

  @override
  String get fixedTags_sidebarTitle => '固定タグサイドバー';

  @override
  String get fixedTags_switchGridView => 'グリッド ビューに切り替える';

  @override
  String get fixedTags_switchListView => 'リストビューに切り替える';

  @override
  String get fixedTags_addPositive => 'プロンプト固定タグを追加';

  @override
  String get fixedTags_addNegative => '除外したい要素固定タグを追加';

  @override
  String get fixedTags_addPositiveFromLibrary => 'ライブラリからプロンプト固定タグを追加';

  @override
  String get fixedTags_addNegativeFromLibrary => 'ライブラリから除外したい要素固定タグを追加';

  @override
  String get fixedTags_searchNameOrContent => '名前または内容を検索します';

  @override
  String get fixedTags_clearSearch => '検索をクリア';

  @override
  String get fixedTags_emptyEnabledPositive => '有効なプロンプト固定タグがありません';

  @override
  String get fixedTags_emptyEnabledNegative => '有効なネガティブ固定タグがありません';

  @override
  String get fixedTags_noMatchingEnabled => '一致する有効な固定タグがありません';

  @override
  String get fixedTags_negativeTitle => '除外したい要素固定タグ';

  @override
  String get fixedTags_emptyNegative => '除外したい要素固定タグはありません';

  @override
  String get fixedTags_noMatchingNegative => '一致する除外したい要素固定タグがありません';

  @override
  String get fixedTags_addedToSidebar => '固定タグのサイドバーに追加されました';

  @override
  String get fixedTags_unknownCategory => '不明なカテゴリ';

  @override
  String get fixedTags_uncategorized => '未分類';

  @override
  String get fixedTags_clickManageLongPressSidebar =>
      'クリックして管理し、長押ししてサイドバーを開きます';

  @override
  String get fixedTags_clickManageLongPressCompact => 'クリックしてサイドバーを長押しして管理します';

  @override
  String fixedTags_linkCount(Object count) {
    return '$count リンクされました';
  }

  @override
  String get fixedTags_expandNegative => '除外したい要素を展開';

  @override
  String get fixedTags_collapseNegative => '除外したい要素を折りたたむ';

  @override
  String get fixedTags_expandAll => 'すべて展開';

  @override
  String get fixedTags_collapseAll => 'すべて折りたたむ';

  @override
  String get fixedTags_undoTooltip => '固定タグ操作を元に戻す';

  @override
  String get fixedTags_redoTooltip => '固定タグ操作をやり直す';

  @override
  String get fixedTags_positiveTitle => 'プロンプト固定タグ';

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
    return '$enabled/$total · $shown を表示中';
  }

  @override
  String get fixedTags_new => '新規';

  @override
  String fixedTags_newTarget(Object target) {
    return '新しい $target';
  }

  @override
  String get fixedTags_library => 'ライブラリ';

  @override
  String fixedTags_addFromLibraryToTarget(Object target) {
    return 'ライブラリから $target に追加します';
  }

  @override
  String get fixedTags_enableAll => 'すべて有効にする';

  @override
  String get fixedTags_disableAll => 'すべて無効にする';

  @override
  String fixedTags_searchTarget(Object target) {
    return '$target を検索...';
  }

  @override
  String get fixedTags_noMatching => '一致する固定タグがありません';

  @override
  String fixedTags_emptyTarget(Object target) {
    return '$target はありません';
  }

  @override
  String get fixedTags_dragToLink => 'ドラッグしてリンクを作成します';

  @override
  String fixedTags_linkedToNames(Object names) {
    return 'リンク済み: $names';
  }

  @override
  String get fixedTags_linkInstruction =>
      'リンク アイコンをプロンプト固定タグから除外したい要素固定タグにドラッグしてリンクを作成します';

  @override
  String get fixedTags_manageLinks => 'リンクの管理';

  @override
  String fixedTags_removeLink(Object name) {
    return 'リンクを削除: $name';
  }

  @override
  String get fixedTags_footerExpandedHint => '各列の先頭にあるライブラリから作成または追加します';

  @override
  String get fixedTags_newPositive => '新規プロンプト';

  @override
  String get fixedTags_addPositiveFromLibraryShort => 'ライブラリからプロンプト固定タグを追加';

  @override
  String get fixedTags_libraryEmpty => 'ライブラリが空です。最初にエントリを追加します';

  @override
  String get fixedTags_addFromLibrary => 'ライブラリから追加';

  @override
  String get fixedTags_searchLibraryEntries => 'ライブラリ エントリを検索します...';

  @override
  String get fixedTags_noMatchingResults => '一致する結果はありません';

  @override
  String get reversePrompt_title => '逆プロンプト';

  @override
  String reversePrompt_imageCount(Object count) {
    return '$count 画像';
  }

  @override
  String get reversePrompt_llmReverse => 'LLM リバース';

  @override
  String get reversePrompt_characterReplace => 'キャラクター置換';

  @override
  String get reversePrompt_finalResult => '最終結果';

  @override
  String get reversePrompt_dropToAdd => '逆プロンプトに追加するには放します';

  @override
  String get reversePrompt_addOrDropImages => '画像を追加/画像をドロップ';

  @override
  String get reversePrompt_localTaggerModel => 'ローカルタガーモデル';

  @override
  String get reversePrompt_localTaggerModelHint => '設定でモデルフォルダーを構成します';

  @override
  String get reversePrompt_generalThreshold => '一般タグしきい値';

  @override
  String get reversePrompt_characterThreshold => 'キャラクタータグのしきい値';

  @override
  String get reversePrompt_taggerCategories => '出力カテゴリ';

  @override
  String get reversePrompt_keepOneTaggerCategory => '出力カテゴリを1つ以上選択してください';

  @override
  String get reversePrompt_replacementEmptyHint =>
      '置換対象キャラクターが選択されていません。ここでタグライブラリからキャラクターを選択します。プロンプトには挿入されません。';

  @override
  String get reversePrompt_selectReplacementCharacter =>
      '置換対象のキャラクターをライブラリから選択してください';

  @override
  String get reversePrompt_selectReplacementTargetTitle =>
      '置換対象キャラクターを選択してください';

  @override
  String get reversePrompt_change => '変更';

  @override
  String get reversePrompt_start => 'リバースプロンプトの開始';

  @override
  String get reversePrompt_sentToPrompt => 'プロンプトに送信されました';

  @override
  String get reversePrompt_sendToPrompt => 'プロンプトに送信';

  @override
  String get reversePrompt_externalTarget => 'マルチモーダル LLM リバース プロンプト サービス';

  @override
  String get reversePrompt_dropUnreadable =>
      'ドロップされたソースは、読み取り可能な画像ファイルまたは画像 URL を提供しませんでした';

  @override
  String get reversePrompt_needImageAndMethod =>
      '画像を追加し、少なくとも ONNX タガーまたは LLM リバース プロンプトを有効にしてください';

  @override
  String get reversePrompt_stagePreparing => '逆プロンプトを準備しています';

  @override
  String get reversePrompt_stageOnnxTagger => 'ONNX タガーのリバース プロンプト';

  @override
  String get reversePrompt_stageLlmReverse => 'LLM イメージの逆プロンプト';

  @override
  String get reversePrompt_stageCharacterReplace => 'キャラクターを置換します';

  @override
  String get reversePrompt_needReplacementCharacter =>
      '最初にリバースプロンプトのキャラクターライブラリから有効なキャラクターを選択してください';

  @override
  String get reversePrompt_needPromptForCharacterReplace =>
      'キャラクター置換には、最初にリバースプロンプトの結果が必要です';

  @override
  String get reversePrompt_noOnnxModel =>
      'ONNX タガー モデルが見つかりません。最初に設定でモデルフォルダーを構成します';

  @override
  String get promptAssistant_translateProcessing => '翻訳中';

  @override
  String get promptAssistant_optimizeProcessing => '最適化中';

  @override
  String get promptAssistant_characterReplaceProcessing => 'キャラクターを置換しています';

  @override
  String get promptAssistant_customProcessing => 'カスタムリクエストを処理しています';

  @override
  String get promptAssistant_imageInputDisabled =>
      '現在のカスタム タスク プロバイダーでは画像入力が有効になっていません';

  @override
  String get promptAssistant_assistantSettings => 'アシスタントの設定';

  @override
  String get promptAssistant_serviceSettings => 'サービス設定';

  @override
  String get promptAssistant_ruleSettings => 'ルール設定';

  @override
  String get promptAssistant_collapseAssistant => 'アシスタントを折りたたむ';

  @override
  String get promptAssistant_expandAssistant => 'アシスタントを展開';

  @override
  String get promptAssistant_assistant => 'アシスタント';

  @override
  String get promptAssistant_history => '履歴';

  @override
  String get promptAssistant_undo => '元に戻す';

  @override
  String get promptAssistant_redo => 'やり直し';

  @override
  String get promptAssistant_translate => '翻訳';

  @override
  String get promptAssistant_optimize => '最適化';

  @override
  String get promptAssistant_custom => 'カスタム';

  @override
  String get promptAssistant_characterReplace => 'キャラクター置換';

  @override
  String get promptAssistant_cancelTask => 'タスクのキャンセル';

  @override
  String get promptAssistant_menu => 'メニュー';

  @override
  String get promptAssistant_customDialogTitle => 'カスタム Prompt Assistant';

  @override
  String get promptAssistant_currentPrompt => '現在のプロンプト';

  @override
  String get promptAssistant_currentPromptEmpty => '(現在のプロンプトは空です)';

  @override
  String get promptAssistant_customRequestLabel => '変更リクエスト';

  @override
  String get promptAssistant_customRequestHint =>
      '例: より不気味にする、雨の夜の街の背景を追加する、アクションをよりダイナミックにする、最後のプロンプトのみを返す';

  @override
  String get promptAssistant_addReferenceImage => '参照画像を追加';

  @override
  String get promptAssistant_execute => '実行';

  @override
  String promptAssistant_maxReferenceImages(Object count) {
    return '最大 $count 個の参照画像を追加します';
  }

  @override
  String promptAssistant_unsupportedImageFormat(Object fileName) {
    return 'サポートされていない画像形式: $fileName';
  }

  @override
  String get promptAssistant_needCustomRequestOrImage =>
      'カスタムリクエストを入力するか、参照画像を追加してください';

  @override
  String get promptAssistant_taskOptimize => '最適化';

  @override
  String get promptAssistant_taskTranslate => '翻訳';

  @override
  String get promptAssistant_taskReverse => 'リバースプロンプト';

  @override
  String get promptAssistant_taskCharacterReplace => 'キャラクター置換';

  @override
  String get promptAssistant_taskCustom => 'カスタム';

  @override
  String get promptAssistant_settingsInputSwitchSubtitle =>
      'プロンプト入力の右下にあるアシスタント スイッチ';

  @override
  String get promptAssistant_desktopOverlayTitle => 'デスクトップ オーバーレイ インタラクション';

  @override
  String get promptAssistant_desktopOverlaySubtitle =>
      'ホバー、右クリック、およびショートカットの動作を有効にする';

  @override
  String get promptAssistant_webAccessTitle => 'Agent ウェブアクセス';

  @override
  String get promptAssistant_webAccessSubtitle => 'SearXNG または Exa で最新情報を検索します';

  @override
  String get promptAssistant_webAccessEnable => 'Agent のウェブアクセスを許可';

  @override
  String get promptAssistant_webAccessEnableSubtitle =>
      '有効にすると、公開ウェブの検索と読み込みを毎回確認しません';

  @override
  String get promptAssistant_webAccessBackend => '検索バックエンド';

  @override
  String get promptAssistant_webAccessBackendAuto => '自動';

  @override
  String get promptAssistant_webAccessBackendSearxng => 'SearXNG';

  @override
  String get promptAssistant_webAccessBackendExaMcp => 'Exa 無料 MCP';

  @override
  String get promptAssistant_webAccessBackendExaApi => 'Exa API';

  @override
  String get promptAssistant_webAccessBackendAutoDescription =>
      '設定済みの SearXNG を優先し、失敗時は Exa の匿名 MCP 枠に切り替えます';

  @override
  String get promptAssistant_webAccessBackendSearxngDescription =>
      '設定したプライベート SearXNG インスタンスのみを使用します';

  @override
  String get promptAssistant_webAccessBackendExaMcpDescription =>
      'API Key なしで Exa の無料枠を使用します。レート制限があります';

  @override
  String get promptAssistant_webAccessBackendExaApiDescription =>
      'Exa アカウントの API 枠を使用します。料金が発生する場合があります';

  @override
  String get promptAssistant_webAccessResultCount => '既定の結果数';

  @override
  String get promptAssistant_webAccessSearxngUrl => 'SearXNG Base URL';

  @override
  String get promptAssistant_webAccessExaApiKey => 'Exa API Key';

  @override
  String get promptAssistant_webAccessApiKeyConfigured => '安全に保存済み';

  @override
  String get promptAssistant_webAccessApiKeyMissing => '未設定';

  @override
  String get promptAssistant_webAccessConfigureKey => '設定';

  @override
  String get promptAssistant_webAccessClearKey => 'Key を消去';

  @override
  String get promptAssistant_webAccessTestConnection => '接続をテスト';

  @override
  String get promptAssistant_webAccessTesting => 'テスト中...';

  @override
  String promptAssistant_webAccessTestSucceeded(Object provider) {
    return '$provider 経由で接続しました';
  }

  @override
  String promptAssistant_webAccessTestFailed(Object error) {
    return '接続に失敗しました: $error';
  }

  @override
  String get promptAssistant_taskRouting => 'タスク ルーティング';

  @override
  String get promptAssistant_taskRoutingSubtitle =>
      '最適化、翻訳、リバースプロンプト、キャラクター置換をさまざまなプロバイダーとモデルに割り当てます';

  @override
  String promptAssistant_taskRouteTitle(Object title) {
    return '$title タスク';
  }

  @override
  String get promptAssistant_provider => 'プロバイダー';

  @override
  String get promptAssistant_model => 'モデル';

  @override
  String get promptAssistant_noModelsPullFirst =>
      'モデルはまだありません。先にモデルサービスで追加してください';

  @override
  String get settings_modelServices => 'モデルサービス';

  @override
  String get modelServices_searchProviders => 'プロバイダーを検索';

  @override
  String get modelServices_noProviderMatches => '一致するプロバイダーはありません';

  @override
  String get modelServices_emptyTitle => '最初のプロバイダーを追加';

  @override
  String get modelServices_emptyBody =>
      'プロバイダーは、プロンプトアシスタントとエージェントが使うモデルを提供します。';

  @override
  String get modelServices_disabled => '無効';

  @override
  String get modelServices_enableProvider => 'プロバイダーを有効にする';

  @override
  String get modelServices_moreActions => 'その他の操作';

  @override
  String get modelServices_connection => '接続';

  @override
  String get modelServices_apiKey => 'API キー';

  @override
  String get modelServices_apiKeySavedHint => '保存済みです。新しいキーを入力すると置き換わります。';

  @override
  String get modelServices_apiKeyOptional => 'このプロバイダーでは省略できます';

  @override
  String get modelServices_showApiKey => 'キーを表示';

  @override
  String get modelServices_hideApiKey => 'キーを隠す';

  @override
  String get modelServices_clearApiKey => '保存済みのキーを削除';

  @override
  String get modelServices_apiKeyCleared => 'API キーを削除しました';

  @override
  String get modelServices_vertexCredential => '認証情報';

  @override
  String get modelServices_vertexCredentialHint =>
      'サービスアカウント JSON、gcloud ADC JSON または API キー';

  @override
  String modelServices_vertexCredentialInvalid(Object error) {
    return '認証情報が無効です：$error';
  }

  @override
  String get modelServices_vertexImportCredential => 'ファイルから読み込む';

  @override
  String get modelServices_vertexCredentialImported => '認証情報を読み込みました';

  @override
  String get modelServices_vertexCredentialReadFailed => '選択したファイルを読み込めませんでした';

  @override
  String get modelServices_vertexCredentialCleared => '認証情報を削除しました';

  @override
  String get modelServices_vertexProjectId => 'プロジェクト ID';

  @override
  String get modelServices_vertexProjectIdHint => '空欄の場合は認証情報のプロジェクトを使用';

  @override
  String get modelServices_vertexLocation => 'リージョン';

  @override
  String get modelServices_vertexLocationHint => 'global、us-central1 など';

  @override
  String get modelServices_vertexLocationInvalid => '英小文字・数字・ハイフンのみ使用できます';

  @override
  String get modelServices_vertexBaseUrlHint => '空欄の場合はリージョンから自動選択';

  @override
  String get modelServices_baseUrl => 'API アドレス';

  @override
  String get modelServices_checkConnection => '接続を確認';

  @override
  String modelServices_connectionOk(Object count) {
    return '接続できました。$count 個のモデルが一覧にあります。';
  }

  @override
  String modelServices_connectionFailed(Object error) {
    return '接続できませんでした：$error';
  }

  @override
  String get modelServices_models => 'モデル';

  @override
  String modelServices_modelCount(Object count) {
    return '$count 個のモデル';
  }

  @override
  String get modelServices_noModels =>
      'モデルはまだありません。プロバイダーの一覧から選ぶか、モデル ID を追加してください。';

  @override
  String get modelServices_manageModels => 'モデルを管理';

  @override
  String get modelServices_addModel => 'モデルを追加';

  @override
  String modelServices_manageModelsTitle(Object provider) {
    return '$provider のモデル';
  }

  @override
  String modelServices_addGroup(Object group) {
    return '$group をすべて追加';
  }

  @override
  String modelServices_removeGroup(Object group) {
    return '$group をすべて削除';
  }

  @override
  String get modelServices_notListed => '一覧に表示されなくなりました';

  @override
  String get modelServices_reasoning => '推論';

  @override
  String get modelServices_vision => '画像入力';

  @override
  String modelServices_contextWindow(Object size) {
    return 'コンテキスト $size';
  }

  @override
  String get modelServices_modelId => 'モデル ID';

  @override
  String get modelServices_modelIdRequired => 'モデル ID を入力してください';

  @override
  String get modelServices_modelExists => 'このプロバイダーには既にこのモデルがあります';

  @override
  String get modelServices_displayName => '表示名';

  @override
  String modelServices_displayNameHint(Object name) {
    return '空欄の場合は $name を使用します';
  }

  @override
  String get modelServices_editModel => 'モデルを編集';

  @override
  String get modelServices_removeModel => 'モデルを削除';

  @override
  String modelServices_removeModelConfirm(Object name) {
    return 'このプロバイダーから $name を削除しますか？';
  }

  @override
  String modelServices_removeModelInUse(Object name, Object usages) {
    return '$name は $usages で使用中です。削除すると、タスクルーティングはこのプロバイダーの別のモデルに切り替わり、エージェントではモデルを選び直す必要があります。';
  }

  @override
  String get modelServices_usageSeparator => '、';

  @override
  String get modelServices_cleanStaleModels => '一覧にないモデルを整理';

  @override
  String get modelServices_addAllModels => 'すべてのモデルを追加';

  @override
  String modelServices_staleModelCount(Object count) {
    return '一覧にないモデル $count 個';
  }

  @override
  String modelServices_addAllConfirm(Object count) {
    return 'このプロバイダーに $count 個のモデルを追加しますか？';
  }

  @override
  String get promptAssistant_supportsImageInput => '画像入力をサポート';

  @override
  String get promptAssistant_textOnly => 'テキストのみ';

  @override
  String get promptAssistant_editProvider => 'プロバイダーの編集';

  @override
  String get promptAssistant_deleteProvider => 'プロバイダーを削除します';

  @override
  String get promptAssistant_emptyModelList => 'プロバイダーが空のモデル リストを返しました';

  @override
  String promptAssistant_pullModelsFailed(Object error) {
    return 'モデルのプルに失敗しました: $error';
  }

  @override
  String get promptAssistant_ruleTemplates => 'ルール テンプレート';

  @override
  String get promptAssistant_ruleTemplatesSubtitle =>
      'システム プロンプトはルール + ユーザー入力 + タスク パラメーターとして組み立てられます';

  @override
  String get promptAssistant_addRule => 'ルールの追加';

  @override
  String get promptAssistant_addProvider => 'プロバイダーの追加';

  @override
  String get promptAssistant_editProviderTitle => 'プロバイダーの編集';

  @override
  String get promptAssistant_name => '名前';

  @override
  String get promptAssistant_protocol => 'プロトコル';

  @override
  String get promptAssistant_allowImageInput => '画像入力を許可します';

  @override
  String get promptAssistant_allowImageInputSubtitle =>
      'モデルとプロバイダーが実際にビジョン入力をサポートしている場合にのみ有効になります';

  @override
  String get promptAssistant_apiKeyLeaveEmpty => 'API キー (変更しない場合は空のままにします)';

  @override
  String get promptAssistant_baseUrlHint => '例: https://api.openai.com/v1';

  @override
  String get promptAssistant_addRuleTitle => 'ルールの追加';

  @override
  String get promptAssistant_editRuleTitle => 'ルールの編集';

  @override
  String get promptAssistant_taskType => 'タスクの種類';

  @override
  String get promptAssistant_ruleContent => 'ルールの内容';

  @override
  String get promptAssistant_newRule => '新しいルール';

  @override
  String autocomplete_resultsCount(Object count) {
    return '$count 結果';
  }

  @override
  String get autocomplete_actionSelect => '選択してください';

  @override
  String get autocomplete_actionConfirm => '確認';

  @override
  String get autocomplete_actionClose => '閉じる';

  @override
  String get autocomplete_categoryCharacter => 'キャラクター';

  @override
  String get autocomplete_categoryCopyright => '著作権';

  @override
  String get autocomplete_categoryArtist => 'アーティスト';

  @override
  String get autocomplete_categoryMeta => 'メタ';

  @override
  String get autocomplete_categoryContributor => '投稿者';

  @override
  String get autocomplete_categorySpecies => '種族';

  @override
  String get autocomplete_categoryLore => '設定';

  @override
  String get autocomplete_categoryLibrary => 'ライブラリ';

  @override
  String get autocomplete_categoryGeneral => '一般';

  @override
  String get promptToken_webCalibration => 'Web キャリブレーション';

  @override
  String get promptToken_prompt => 'プロンプト';

  @override
  String get promptToken_fixedTags => '固定タグ';

  @override
  String get promptToken_qualityPreset => '品質プリセット';

  @override
  String get promptToken_character => 'キャラクター';

  @override
  String get promptToken_negativePrompt => '除外したい要素';

  @override
  String get promptToken_negativeFixedTags => '除外したい要素固定タグ';

  @override
  String get promptToken_negativePreset => '除外したい要素プリセット';

  @override
  String get promptToken_characterNegative => 'キャラクター除外要素';

  @override
  String get common_rename => '名前の変更';

  @override
  String get common_create => '作成';

  @override
  String get tagLibrary_categories => 'カテゴリ';

  @override
  String get tagLibrary_newCategory => '新しいカテゴリ';

  @override
  String get tagLibrary_addEntry => 'エントリの追加';

  @override
  String get tagLibrary_editEntry => 'エントリーの編集';

  @override
  String get tagLibrary_searchHint => 'エントリを検索...';

  @override
  String get tagLibrary_import => 'インポート';

  @override
  String get tagLibrary_export => 'エクスポート';

  @override
  String get tagLibrary_sortCustom => 'カスタム並べ替え';

  @override
  String get tagLibrary_sortName => '名前';

  @override
  String get tagLibrary_sortUseCount => '使用回数';

  @override
  String get tagLibrary_sortUpdatedAt => '更新日時';

  @override
  String get tagLibrary_transferCategory => 'カテゴリを移動';

  @override
  String get tagLibrary_copyContent => 'コンテンツをコピー';

  @override
  String get tagLibrary_moveToCategoryTitle => 'カテゴリに移動';

  @override
  String get tagLibrary_selectTargetCategory => 'ターゲット カテゴリを選択してください:';

  @override
  String get tagLibrary_includeThumbnails => 'サムネイルを含める';

  @override
  String get tagLibrary_includeThumbnailsSubtitle => 'ファイルサイズが増加します';

  @override
  String tagLibrary_selectedExportCount(Object count) {
    return 'エクスポート ($count アイテム)';
  }

  @override
  String tagLibrary_selectedImportCount(Object count) {
    return 'インポート ($count アイテム)';
  }

  @override
  String get tagLibrary_entriesLabel => 'エントリ';

  @override
  String get tagLibrary_categoriesLabel => 'カテゴリ';

  @override
  String get tagLibrary_selectExportContent => 'エクスポートするコンテンツを選択してください';

  @override
  String get tagLibrary_selectImportContent => 'インポートするコンテンツを選択してください';

  @override
  String get tagLibrary_selectSaveLocation => '保存場所を選択してください';

  @override
  String get tagLibrary_preparingExport => 'エクスポートを準備しています...';

  @override
  String get tagLibrary_exportSuccess => 'エクスポートが成功しました';

  @override
  String tagLibrary_exportFailedWithError(Object error) {
    return 'エクスポートに失敗しました: $error';
  }

  @override
  String get tagLibrary_selectZipFile => 'クリックして ZIP ファイルを選択してください';

  @override
  String get tagLibrary_zipFileHint => 'このアプリからエクスポートされたライブラリ ファイルをサポートします';

  @override
  String get tagLibrary_reselect => 'もう一度選択してください';

  @override
  String get tagLibrary_fileInfo => 'ファイル情報';

  @override
  String get tagLibrary_entryCountLabel => 'エントリ';

  @override
  String get tagLibrary_categoryCountLabel => 'カテゴリ';

  @override
  String get tagLibrary_exportDateLabel => 'エクスポート日';

  @override
  String tagLibrary_importConflictsHint(Object count) {
    return '$count の競合が見つかりました。以下の競合する項目をクリックして、その処理方法を選択します。';
  }

  @override
  String tagLibrary_categoriesSection(Object count) {
    return 'カテゴリ ($count)';
  }

  @override
  String tagLibrary_entriesSection(Object count) {
    return 'エントリ ($count)';
  }

  @override
  String get tagLibrary_conflictResolutionTooltip => '競合処理を選択してください';

  @override
  String get tagLibrary_conflictSkip => '競合 - スキップします';

  @override
  String get tagLibrary_conflictRename => '競合 - 名前を変更してインポートします';

  @override
  String get tagLibrary_conflictOverwrite => '競合 - 既存のものを置き換えます';

  @override
  String tagLibrary_parseFileFailed(Object error) {
    return 'ファイルを解析できません: $error';
  }

  @override
  String get tagLibrary_preparingImport => 'インポートを準備しています...';

  @override
  String get tagLibrary_importCompleted => 'インポートが完了しました';

  @override
  String tagLibrary_importSuccessSummary(Object summary) {
    return 'インポートが成功しました: $summary';
  }

  @override
  String tagLibrary_importFailedWithError(Object error) {
    return 'インポートに失敗しました: $error';
  }

  @override
  String tagLibrary_importedEntriesCount(Object count) {
    return '$count エントリ';
  }

  @override
  String tagLibrary_importedCategoriesCount(Object count) {
    return '$count カテゴリ';
  }

  @override
  String tagLibrary_renamedCount(Object count) {
    return '$count の名前が変更されました';
  }

  @override
  String tagLibrary_overwrittenCount(Object count) {
    return '$count が置き換えられました';
  }

  @override
  String tagLibrary_skippedCount(Object count) {
    return '$count はスキップされました';
  }

  @override
  String tagLibrary_importRejectedCount(Object count) {
    return '$count は未インポート';
  }

  @override
  String get tagLibrary_unknownCategory => '不明なカテゴリ';

  @override
  String get tagLibrary_selectEntryToUpdate => '更新するエントリを選択してください';

  @override
  String get tagLibrary_updatePreview => 'プレビューを更新';

  @override
  String get tagLibrary_replaceThumbnailHint => '既存のサムネイルを置き換えます';

  @override
  String tagLibrary_sentEntriesToMainPrompt(Object count) {
    return '$count エントリをメイン プロンプトに送信しました';
  }

  @override
  String tagLibrary_confirmDeleteSelectedEntries(Object count) {
    return '$count 選択したエントリを削除しますか?この操作は元に戻すことができません。';
  }

  @override
  String tagLibrary_deletedEntries(Object count) {
    return '$count エントリを削除しました';
  }

  @override
  String tagLibrary_movedEntries(Object count) {
    return '$count エントリを移動しました';
  }

  @override
  String tagLibrary_favoritedEntries(Object count) {
    return '$count 件のエントリをお気に入りに追加しました';
  }

  @override
  String tagLibrary_unfavoritedEntries(Object count) {
    return '$count 件のエントリをお気に入りから削除しました';
  }

  @override
  String tagLibrary_copiedEntriesContent(Object count) {
    return '$count エントリからコンテンツをコピーしました';
  }

  @override
  String get tagLibrary_droppedImage => 'ドロップされた画像';

  @override
  String get tagLibrary_createEntryFromImage => '新しいエントリの作成';

  @override
  String tagLibrary_promptExtracted(Object prompt) {
    return '抽出されたプロンプト: \"$prompt\"';
  }

  @override
  String get tagLibrary_createEntryFromImageSubtitle => 'この画像から新しいエントリを作成します';

  @override
  String get tagLibrary_updateExistingThumbnail => '既存のエントリのサムネイルを更新';

  @override
  String get tagLibrary_updateExistingThumbnailSubtitle =>
      'エントリを選択し、そのサムネイルを置き換えます';

  @override
  String get tagLibrary_allEntries => 'すべて';

  @override
  String get tagLibrary_favorites => 'お気に入り';

  @override
  String get tagLibrary_addSubCategory => 'サブカテゴリを追加';

  @override
  String get tagLibrary_moveToRoot => 'ルートに移動';

  @override
  String get tagLibrary_categoryNameHint => 'カテゴリ名を入力してください';

  @override
  String get tagLibrary_deleteCategoryTitle => 'カテゴリを削除';

  @override
  String tagLibrary_deleteCategoryConfirm(Object name, Object count) {
    return 'カテゴリ「$name」を削除してもよろしいですか? $count エントリはルートに移動されます。';
  }

  @override
  String get tagLibrary_deleteEntryTitle => 'エントリの削除';

  @override
  String tagLibrary_deleteEntryConfirm(Object name) {
    return 'エントリ「$name」を削除してもよろしいですか?';
  }

  @override
  String get tagLibrary_noSearchResults => '一致するエントリが見つかりませんでした';

  @override
  String get tagLibrary_tryDifferentSearch => '別のキーワードを試してください';

  @override
  String get tagLibrary_categoryEmpty => 'このカテゴリは空です';

  @override
  String get tagLibrary_empty => 'ライブラリが空です';

  @override
  String get tagLibrary_addFirstEntry => '上のボタンをクリックして最初のエントリを追加してください';

  @override
  String get tagLibraryPicker_title => 'エントリの選択';

  @override
  String get tagLibraryPicker_searchHint => 'エントリを検索...';

  @override
  String get tagLibraryPicker_allCategories => 'すべてのカテゴリ';

  @override
  String get tagLibrary_addedToFixed => '固定タグに追加';

  @override
  String get tagLibrary_entryMoved => 'エントリがターゲット カテゴリに移動されました';

  @override
  String get tagLibrary_addFavorite => 'お気に入りに追加';

  @override
  String get tagLibrary_thumbnail => 'サムネイル';

  @override
  String get tagLibrary_selectImage => '画像を選択してください';

  @override
  String get tagLibrary_thumbnailHint => 'PNG、JPG、WEBP、GIF、BMP、TIFF などをサポート';

  @override
  String get tagLibrary_name => '名前';

  @override
  String get tagLibrary_nameHint => 'エントリ名を入力してください';

  @override
  String get tagLibrary_category => 'カテゴリ';

  @override
  String get tagLibrary_rootCategory => 'ルート';

  @override
  String get tagLibrary_tags => 'タグ';

  @override
  String get tagLibrary_tagsHint => 'タグをカンマで区切って入力します';

  @override
  String get tagLibrary_tagsHelper => 'タグはフィルタリングと検索に使用されます';

  @override
  String get tagLibrary_content => 'プロンプトの内容';

  @override
  String get tagLibrary_contentHint => 'プロンプトの内容を入力し、オートコンプリートをサポートします';

  @override
  String get tagLibrary_characterNegativeSyntaxHelp =>
      'キャラクター項目では negative(...) で個別の除外プロンプトを保存できます。例：girl, blue eyes, negative(red hair, glasses)';

  @override
  String get settings_network => 'ネットワーク';

  @override
  String get settings_enableProxy => 'プロキシを有効にする';

  @override
  String get settings_proxyEnabled => '有効';

  @override
  String get settings_proxyDisabled => '直接接続';

  @override
  String get settings_proxyTrafficDisclosure =>
      'プロキシを有効にすると、認証リクエストを含む NovelAI API トラフィックはシステムまたは手動プロキシ経由で送信されます。信頼できるプロキシのみを使用してください。';

  @override
  String get settings_proxyMode => 'プロキシ モード';

  @override
  String get settings_proxyModeAuto => 'システム プロキシの自動検出';

  @override
  String get settings_proxyModeManual => '手動構成';

  @override
  String get settings_auto => '自動';

  @override
  String get settings_manual => '手動';

  @override
  String get settings_proxyHost => 'プロキシ ホスト';

  @override
  String get settings_proxyPort => 'ポート';

  @override
  String get settings_proxyNotDetected => 'システム プロキシが検出されませんでした';

  @override
  String get settings_testConnection => 'テスト接続';

  @override
  String get settings_testConnectionHint => 'クリックしてプロキシが機能しているかどうかをテストします';

  @override
  String settings_testSuccess(Object latency) {
    return '接続成功 ($latencyミリ秒)';
  }

  @override
  String settings_testFailed(Object error) {
    return '接続に失敗しました: $error';
  }

  @override
  String get settings_proxyAppliedHint => 'プロキシ設定を適用しました。新しいリクエストから有効になります';

  @override
  String get tagLibrary_categoryNameExists => 'カテゴリ名はすでに存在します';

  @override
  String get tagLibrary_addToLibrary => 'ライブラリに追加';

  @override
  String get tagLibrary_saveToLibrary => 'ライブラリに保存';

  @override
  String get tagLibrary_entrySaved => 'ライブラリに保存されました';

  @override
  String get tagLibrary_entryUpdated => 'エントリが更新されました';

  @override
  String get tagLibrary_uncategorized => '未分類';

  @override
  String get tagLibrary_contentPreview => 'コンテンツのプレビュー';

  @override
  String get tagLibrary_confirmAdd => '確認';

  @override
  String get tagLibrary_entryName => '名前';

  @override
  String get tagLibrary_entryNameHint => 'エントリ名を入力してください';

  @override
  String get tagLibrary_selectNewImage => '新しい画像を選択してください';

  @override
  String get tagLibrary_adjustDisplayRange => '表示範囲の調整';

  @override
  String get tagLibrary_adjustThumbnailTitle => 'サムネイル表示範囲の調整';

  @override
  String get tagLibrary_dragToMove => 'ドラッグして移動、スクロールまたはピンチしてズームします';

  @override
  String get queue_management => 'キュー管理';

  @override
  String get queue_empty => 'キューが空です';

  @override
  String get queue_emptyHint => 'キューにタスクがありません';

  @override
  String get queue_pending => '保留中';

  @override
  String get queue_running => '実行中';

  @override
  String get queue_completed => '完了しました';

  @override
  String get queue_failed => '失敗しました';

  @override
  String get queue_paused => '一時停止しました';

  @override
  String get queue_idle => 'アイドル状態';

  @override
  String get queue_ready => '準備完了';

  @override
  String get queue_noTasksToStart => 'キューが空のため開始できません';

  @override
  String get queue_executionProgress => '実行の進行状況';

  @override
  String get queue_stoppedStorageWriteFailed =>
      'キューをローカルに保存できなかったため停止しました。ディスクの空き容量やアクセス権限を確認してから再開してください。';

  @override
  String get queue_totalTasks => '合計';

  @override
  String get queue_completedTasks => '完了しました';

  @override
  String get queue_failedTasks => '失敗しました';

  @override
  String get queue_remainingTasks => '残り';

  @override
  String queue_estimatedTime(Object time) {
    return '推定: 約 $time';
  }

  @override
  String queue_seconds(Object count) {
    return '$count 秒';
  }

  @override
  String queue_minutes(Object count) {
    return '$count 分';
  }

  @override
  String queue_hours(Object hours, Object minutes) {
    return '$hours 時間 $minutes 分';
  }

  @override
  String get queue_pause => '一時停止';

  @override
  String get queue_resume => '再開';

  @override
  String get queue_startExecution => 'キューを開始';

  @override
  String get queue_pauseExecution => 'キューを一時停止';

  @override
  String get queue_resumeExecution => 'キューを再開';

  @override
  String get queue_generateNext => '次を生成';

  @override
  String get queue_awaitingContinue => '続行待ち';

  @override
  String get queue_manualModeHint =>
      '自動連続生成がオフのため、キューは 1 件ごとに止まって操作を待ちます。「設定 > 生成」でオンにできます。';

  @override
  String get queue_generationBusy => '別の生成タスクが実行中です。完了後にキューを開始してください';

  @override
  String get queue_clearQueue => 'キューをクリアします';

  @override
  String get queue_clearQueueConfirm =>
      'すべてのキュー タスクをクリアしてもよろしいですか?この操作は元に戻すことができません。';

  @override
  String get queue_confirmClear => 'クリアの確認';

  @override
  String queue_retryCount(Object current, Object max) {
    return '再試行 $current/$max';
  }

  @override
  String get queue_retry => '再試行';

  @override
  String get queue_requeue => '再キューイング';

  @override
  String get queue_clearFailedTasks => 'すべてクリア';

  @override
  String get queue_noFailedTasks => '失敗したタスクはありません';

  @override
  String get queue_noCompletedTasks => '完了したレコードはありません';

  @override
  String get queue_editTask => 'タスクの編集';

  @override
  String get queue_taskDetails => 'タスク詳細';

  @override
  String get queue_clearCompletedTasks => '完了履歴をクリア';

  @override
  String get queue_duplicateTask => 'タスクを複製';

  @override
  String get queue_taskDuplicated => 'タスクが重複しました';

  @override
  String get queue_queueFull => 'キューがいっぱいなので複製できません';

  @override
  String get queue_positivePrompt => 'プロンプト';

  @override
  String get queue_enterPositivePrompt => 'プロンプトを入力してください...';

  @override
  String get queue_parametersPreview => 'パラメータのプレビュー';

  @override
  String get queue_model => 'モデル';

  @override
  String get queue_seed => 'シード';

  @override
  String get queue_sampler => 'サンプラー';

  @override
  String get queue_steps => 'ステップ';

  @override
  String get queue_cfg => 'CFG';

  @override
  String get queue_size => 'サイズ';

  @override
  String get queue_addCurrentTask => '現在のタスクを追加';

  @override
  String get queue_taskAdded => 'キューに追加されました';

  @override
  String get queue_imagesUnavailable => 'キューの画像を現在読み込めません';

  @override
  String get queue_imagesUnavailableHint =>
      '画像ファイルが他のプログラム（ウイルス対策ソフトなど）に使用されている可能性があります。しばらくしてから再試行してください';

  @override
  String queue_enqueueStartedUnsaved(Object count) {
    return 'キューを保存できませんでしたが、$count 件のタスクはすでに実行を開始しています。再度追加しないでください';
  }

  @override
  String queue_enqueueStartedAndWithdrawn(Object started, Object withdrawn) {
    return 'キューを保存できませんでした。$started 件はすでに実行を開始しているため、再度追加しないでください。ほかの $withdrawn 件は実行前に取り消されました';
  }

  @override
  String queue_enqueueQueued(Object count) {
    return '$count 件のタスクはキューに保存されました';
  }

  @override
  String queue_enqueueWithdrawn(Object count) {
    return 'キューを保存できず、$count 件のタスクは実行前に取り消されました';
  }

  @override
  String queue_enqueueRemoved(Object count) {
    return '$count 件のタスクは保存完了前に削除されたため、追加成功には数えられません';
  }

  @override
  String queue_enqueueFailedBeforeSaved(Object count) {
    return '$count 件のタスクは保存完了前に失敗したため、追加成功には数えられません。キューまたは失敗タブを確認してください';
  }

  @override
  String get queue_enqueueIndexUnsaved =>
      'キューのインデックスはまだ保存されていません。取り消し済みまたは削除済みのタスクが再起動後に再表示される可能性があります。確認してから再度追加してください';

  @override
  String get queue_enqueueUnexpectedError =>
      'キューへの追加中に予期しないエラーが発生しました。キューを確認してから再試行してください';

  @override
  String get queue_negativePromptFromMain => '除外したい要素にはメインページの設定が使用されます';

  @override
  String get queue_pinToTop => 'トップに固定する';

  @override
  String get queue_delete => '削除';

  @override
  String get queue_edit => '編集';

  @override
  String get queue_selectAll => 'すべて選択';

  @override
  String get queue_invertSelection => '反転';

  @override
  String get queue_cancelSelection => 'キャンセル';

  @override
  String queue_selectedCount(Object count) {
    return '$count が選択されました';
  }

  @override
  String queue_confirmDeleteSelected(Object count) {
    return '$count 個の選択したタスクを削除してもよろしいですか?';
  }

  @override
  String get settings_queueRetryCount => '失敗時の再試行回数';

  @override
  String get settings_queueRetryInterval => '失敗時の再試行間隔';

  @override
  String get settings_showRandomPromptTools => 'ランダムプロンプトツールを表示';

  @override
  String get settings_showRandomPromptToolsSubtitle =>
      '生成ページにランダムプロンプトボタンと Random Mode の切り替えを表示します';

  @override
  String get settings_enablePromptWeightScroll => 'マウスホイールでプロンプトの重みを調整';

  @override
  String get settings_enablePromptWeightScrollSubtitle =>
      'プロンプトを選択している間は、ホイールで重みだけを調整し、ページスクロールなどの操作は行いません。';

  @override
  String settings_queueRetryCountMax(Object count) {
    return '最大 $count 回';
  }

  @override
  String settings_queueRetryIntervalValue(Object min, Object max) {
    return 'ランダム $min～$max 秒';
  }

  @override
  String settings_decreaseValue(Object field) {
    return '$fieldを減らす';
  }

  @override
  String settings_increaseValue(Object field) {
    return '$fieldを増やす';
  }

  @override
  String get unit_times => '回';

  @override
  String get unit_seconds => '秒';

  @override
  String get settings_notificationSound => '完了音';

  @override
  String get settings_notificationSoundSubtitle => '生成完了時にサウンドを再生する';

  @override
  String get settings_notificationCustomSound => 'カスタムサウンド';

  @override
  String get settings_notificationSelectSound => 'サウンドの選択';

  @override
  String get settings_notificationResetSound => 'デフォルトにリセット';

  @override
  String get resetToDefault => 'デフォルトにリセット';

  @override
  String get toggleGroupEnabled => 'グループ有効状態の切り替え';

  @override
  String get diyNotAvailableForDefault => 'DIY はデフォルトのプリセットでは使用できません';

  @override
  String get diyNotAvailableHint => '編集するにはカスタム プリセットにコピーしてください';

  @override
  String get statistics_heatmapLess => '少ない';

  @override
  String get statistics_heatmapMore => '多い';

  @override
  String statistics_heatmapActivities(Object count) {
    return '$count アクティビティ';
  }

  @override
  String get statistics_heatmapNoActivity => 'アクティビティはありません';

  @override
  String get sendToHome_dialogTitle => 'ホームに送信';

  @override
  String get sendToHome_send => '送信';

  @override
  String get sendToHome_mainPrompt => 'メイン プロンプトに送信';

  @override
  String get sendToHome_mainPromptSubtitle => 'メイン プロンプト入力フィールドに入力します';

  @override
  String get sendToHome_mainPromptPipeSubtitle =>
      '完全なコンテンツをメイン プロンプトに送信します (パイプを含む)';

  @override
  String get sendToHome_smartDecompose => 'スマート分解';

  @override
  String sendToHome_smartDecomposeSubtitle(Object count) {
    return 'メインプロンプト + $count キャラクター';
  }

  @override
  String get sendToHome_replaceCharacter => 'キャラクタープロンプトを置換';

  @override
  String get sendToHome_replaceCharacterSubtitle => '既存のキャラクターをクリアして新規として追加';

  @override
  String get sendToHome_appendCharacter => 'キャラクタープロンプトを追加';

  @override
  String get sendToHome_appendCharacterSubtitle =>
      '既存のキャラクターを保持し、新しいキャラクターを追加します';

  @override
  String get sendToHome_fixedTags => '固定タグに送信';

  @override
  String get sendToHome_fixedTagsSubtitle => '固定タグリストに追加';

  @override
  String get sendToHome_sendAsAlias => 'エイリアスとして送信';

  @override
  String sendToHome_sendAsAliasSubtitle(Object name) {
    return '自宅に送信する場合は <$name> としてラップします';
  }

  @override
  String get sendToHome_aliasNotNeededForFixedTag =>
      '固定タグはライブラリのエントリと双方向に同期するため、エイリアスは不要です';

  @override
  String get sendToHome_preview => 'プレビューを送信';

  @override
  String get sendToHome_characterPrompt => 'キャラクタープロンプト';

  @override
  String sendToHome_characterPromptCount(Object count) {
    return 'キャラクタープロンプト ($count)';
  }

  @override
  String sendToHome_characterIndex(Object index) {
    return 'キャラクター $index';
  }

  @override
  String get sendToHome_recommended => '推奨';

  @override
  String get sendToHome_successMainPrompt => 'メイン プロンプトに送信されます';

  @override
  String get sendToHome_successReplaceCharacter => 'キャラクタープロンプトを置換しました';

  @override
  String get sendToHome_successAppendCharacter => 'キャラクタープロンプトを追加しました';

  @override
  String get metadataImport_title => 'インポートするパラメータを選択してください';

  @override
  String get metadataImport_promptsSection => 'プロンプト';

  @override
  String get metadataImport_generationSection => '生成パラメータ';

  @override
  String get metadataImport_selectAll => 'すべて選択';

  @override
  String get metadataImport_promptsOnly => 'プロンプトのみ';

  @override
  String get metadataImport_generationOnly => 'パラメータのみ';

  @override
  String get metadataImport_clear => 'クリア';

  @override
  String get metadataImport_mainPrompt => 'メイン プロンプト';

  @override
  String get metadataImport_fixedTags => '固定タグ';

  @override
  String get metadataImport_fixedSourceStructured => 'ソース：画像に明示的に記録';

  @override
  String get metadataImport_fixedSourceLegacy => 'ソース：旧形式の画像フィールド';

  @override
  String get metadataImport_fixedSourceLibrary => 'ソース：現在の固定タグライブラリとの完全一致';

  @override
  String get metadataImport_fixedSourceUnknown => 'ソース：記録がなく判別不能';

  @override
  String get metadataImport_unknownFixedTagsHint =>
      'この画像には固定タグの記録がありません。現在有効な固定タグの扱いを選択してください。';

  @override
  String get metadataImport_disableCurrentFixedTags => '現在の固定タグを無効にする（推奨）';

  @override
  String get metadataImport_keepCurrentFixedTags => '保持して画像プロンプトに重ねる';

  @override
  String metadataImport_imageVersionName(Object name) {
    return '$name（画像バージョン）';
  }

  @override
  String metadataImport_fixedPrefix(Object text) {
    return 'プレフィックス: $text';
  }

  @override
  String metadataImport_fixedSuffix(Object text) {
    return 'サフィックス: $text';
  }

  @override
  String metadataImport_negativeFixedPrefix(Object text) {
    return '除外したい要素プレフィックス: $text';
  }

  @override
  String metadataImport_negativeFixedSuffix(Object text) {
    return '除外したい要素サフィックス: $text';
  }

  @override
  String metadataImport_qualityTagsCount(int count) {
    return '品質タグ ($count)';
  }

  @override
  String get metadataImport_negativePrompt => '除外したい要素';

  @override
  String get metadataImport_characterMode => 'キャラクターの読み込み方法';

  @override
  String get metadataImport_characterReplace => '既存のキャラクターを置き換える';

  @override
  String get metadataImport_characterAppend => '末尾に追加';

  @override
  String metadataImport_characterAppendResult(
    int added,
    int skipped,
    int limit,
  ) {
    return '$added 人を追加し、$skipped 人をスキップしました（上限 $limit 人）。';
  }

  @override
  String metadataImport_characterModelConflict(int limit) {
    return '選択したモデルの上限は $limit 人です。モデルを変更するか、キャラクターの読み込みをオフにしてください。';
  }

  @override
  String metadataImport_characterAppendModelConflict(int count, int limit) {
    return '現在のキャラクター数は $count 人で、選択したモデルの上限（$limit 人）を超えています。「モデル」のチェックを外して追加するか、「既存のキャラクターを置き換える」を選んでください。';
  }

  @override
  String metadataImport_characterPromptsCount(int count) {
    return 'キャラクタープロンプト ($count)';
  }

  @override
  String metadataImport_characterIndex(int index, Object text) {
    return 'キャラクター $index: $text';
  }

  @override
  String get metadataImport_referenceSection => '参照';

  @override
  String metadataImport_countUnit(int count) {
    return '$count';
  }

  @override
  String metadataImport_preciseReferenceCount(int count) {
    return '精密参照 ($count)';
  }

  @override
  String metadataImport_vibeDetail(Object name, Object strength, Object info) {
    return '$name (参照強度 $strength%、抽出情報 $info%)';
  }

  @override
  String metadataImport_preciseReferenceDetail(
    int index,
    Object type,
    Object strength,
    Object fidelity,
  ) {
    return '参照 $index: $type (強度 $strength%、忠実度 $fidelity%)';
  }

  @override
  String get metadataImport_noData => '(データなし)';

  @override
  String metadataImport_selectedCount(int count) {
    return '$count が選択されました';
  }

  @override
  String get metadataImport_readImageMetadata => '画像メタデータを読み取る';

  @override
  String get metadataImport_readFailed => '選択した画像を読み込めませんでした';

  @override
  String get metadataImport_processFailed => '選択した画像を処理できませんでした';

  @override
  String get metadataImport_noDataFound => 'NovelAI メタデータが見つかりませんでした';

  @override
  String get metadataImport_noParamsSelected => 'パラメータが選択されていません';

  @override
  String metadataImport_appliedCount(int count) {
    return '適用された $count パラメータ';
  }

  @override
  String get shortcut_context_global => 'グローバル';

  @override
  String get shortcut_context_generation => '生成';

  @override
  String get shortcut_context_gallery => 'ギャラリーリスト';

  @override
  String get shortcut_context_viewer => '画像ビューア';

  @override
  String get shortcut_context_tag_library => 'タグ ライブラリ';

  @override
  String get shortcut_context_random_config => 'ランダム構成';

  @override
  String get shortcut_context_settings => '設定';

  @override
  String get shortcut_context_input => '入力フィールド';

  @override
  String get shortcut_action_navigate_to_generation => '生成ページ';

  @override
  String get shortcut_action_navigate_to_local_gallery => 'ローカル ギャラリー';

  @override
  String get shortcut_action_navigate_to_online_gallery => 'オンライン ギャラリー';

  @override
  String get shortcut_action_navigate_to_random_config => 'ランダム構成';

  @override
  String get shortcut_action_navigate_to_tag_library => 'タグ ライブラリ';

  @override
  String get shortcut_action_navigate_to_statistics => '統計';

  @override
  String get shortcut_action_navigate_to_settings => '設定';

  @override
  String get shortcut_action_navigate_to_vibe_library => 'Vibe ライブラリ';

  @override
  String get shortcut_action_generate_image => '画像の生成';

  @override
  String get shortcut_action_generation_prev_image => '前のプレビュー（履歴連動）';

  @override
  String get shortcut_action_generation_next_image => '次のプレビュー（履歴連動）';

  @override
  String get shortcut_action_cancel_generation => '生成のキャンセル';

  @override
  String get shortcut_action_add_to_queue => 'キューに追加';

  @override
  String get shortcut_action_random_prompt => 'ランダムなプロンプト';

  @override
  String get shortcut_action_clear_prompt => 'プロンプトをクリア';

  @override
  String get shortcut_action_toggle_prompt_mode => 'プロンプトモードの切り替え';

  @override
  String get shortcut_action_open_tag_library => 'タグ ライブラリを開く';

  @override
  String get shortcut_action_save_image => '画像を保存';

  @override
  String get shortcut_action_upscale_image => '画像を拡大';

  @override
  String get shortcut_action_copy_image => '画像をコピー';

  @override
  String get shortcut_action_fullscreen_preview => '全画面プレビュー';

  @override
  String get shortcut_action_open_params_panel => 'パラメータパネルを開く';

  @override
  String get shortcut_action_open_history_panel => '履歴パネルを開く';

  @override
  String get shortcut_action_reuse_params => 'パラメータの再利用';

  @override
  String get shortcut_action_previous_image => '前の画像';

  @override
  String get shortcut_action_next_image => '次の画像';

  @override
  String get shortcut_action_first_image => '最初の画像';

  @override
  String get shortcut_action_last_image => '最後の画像';

  @override
  String get shortcut_action_zoom_in => 'ズームイン';

  @override
  String get shortcut_action_zoom_out => 'ズームアウト';

  @override
  String get shortcut_action_reset_zoom => 'ズームをリセット';

  @override
  String get shortcut_action_toggle_fullscreen => '全画面表示の切り替え';

  @override
  String get shortcut_action_close_viewer => 'ビューアを閉じる';

  @override
  String get shortcut_action_toggle_favorite => 'お気に入りの切り替え';

  @override
  String get shortcut_action_copy_prompt => 'プロンプトのコピー';

  @override
  String get shortcut_action_reuse_gallery_params => 'パラメータの再利用';

  @override
  String get shortcut_action_delete_image => '画像を削除';

  @override
  String get shortcut_action_previous_page => '前のページ';

  @override
  String get shortcut_action_next_page => '次のページ';

  @override
  String get shortcut_action_refresh_gallery => 'ギャラリーを更新';

  @override
  String get shortcut_action_focus_search => '検索にフォーカス';

  @override
  String get shortcut_action_enter_selection_mode => '選択モードに入る';

  @override
  String get shortcut_action_open_filter_panel => 'フィルター パネルを開く';

  @override
  String get shortcut_action_clear_filter => 'フィルターをクリア';

  @override
  String get shortcut_action_toggle_category_panel => 'カテゴリ パネルの切り替え';

  @override
  String get shortcut_action_jump_to_date => '日付に移動';

  @override
  String get shortcut_action_open_folder => 'フォルダーを開く';

  @override
  String get shortcut_action_select_all_tags => 'すべてのタグを選択';

  @override
  String get shortcut_action_deselect_all_tags => 'すべてのタグの選択を解除';

  @override
  String get shortcut_action_new_category => '新しいカテゴリ';

  @override
  String get shortcut_action_new_tag => '新しいタグ';

  @override
  String get shortcut_action_search_tags => 'タグを検索';

  @override
  String get shortcut_action_batch_delete_tags => 'タグの一括削除';

  @override
  String get shortcut_action_batch_copy_tags => 'タグのバッチコピー';

  @override
  String get shortcut_action_send_to_home => 'ホームに送信';

  @override
  String get shortcut_action_exit_selection_mode => '選択モードを終了します';

  @override
  String get shortcut_action_sync_danbooru => 'Danbooru を同期';

  @override
  String get shortcut_action_generate_preview => 'プレビューの生成';

  @override
  String get shortcut_action_search_presets => 'プリセットの検索';

  @override
  String get shortcut_action_new_preset => '新しいプリセット';

  @override
  String get shortcut_action_duplicate_preset => 'プリセットを複製';

  @override
  String get shortcut_action_delete_preset => 'プリセットを削除';

  @override
  String get shortcut_action_close_config => '構成を閉じる';

  @override
  String get shortcut_action_minimize_to_tray => 'トレイに最小化';

  @override
  String get shortcut_action_quit_app => 'アプリケーションを終了します';

  @override
  String get shortcut_action_show_shortcut_help => 'ショートカット ヘルプを表示';

  @override
  String get shortcut_action_toggle_queue => 'キューの切り替え';

  @override
  String get shortcut_action_toggle_queue_pause => 'キューの一時停止の切り替え';

  @override
  String get shortcut_action_toggle_theme => 'テーマの切り替え';

  @override
  String get shortcut_action_vibe_import => 'Vibe をインポート';

  @override
  String get shortcut_action_vibe_export => 'Vibe をエクスポート';

  @override
  String get shortcut_action_vibe_detail_send_to_generation => '生成ページに送信';

  @override
  String get shortcut_action_vibe_detail_export => 'エクスポート';

  @override
  String get shortcut_action_vibe_detail_rename => '名前の変更';

  @override
  String get shortcut_action_vibe_detail_delete => '削除';

  @override
  String get shortcut_action_vibe_detail_toggle_favorite => 'お気に入りの切り替え';

  @override
  String get shortcut_action_vibe_detail_prev_sub_vibe => '前の子 Vibe';

  @override
  String get shortcut_action_vibe_detail_next_sub_vibe => '次の子 Vibe';

  @override
  String get shortcut_settings_title => 'キーボード ショートカット';

  @override
  String get shortcut_settings_enable => 'ショートカットを有効にする';

  @override
  String get shortcut_settings_show_badges => 'ショートカット バッジを表示';

  @override
  String get shortcut_settings_show_in_tooltips => 'ツールチップに表示';

  @override
  String get shortcut_settings_reset_all => 'すべてをデフォルトにリセット';

  @override
  String get shortcut_settings_search => 'ショートカットを検索...';

  @override
  String get shortcut_settings_press_key => 'キーの組み合わせを押してください...';

  @override
  String get shortcut_help_title => 'キーボード ショートカットのヘルプ';

  @override
  String get shortcut_help_search => 'ショートカットを検索...';

  @override
  String get shortcut_help_all => 'すべて';

  @override
  String get shortcut_help_tip =>
      'ヒント: F1 または ? を押します。いつでもこのヘルプ ダイアログを開くことができます';

  @override
  String get shortcut_help_fabTooltip => 'キーボード ショートカット ヘルプ (F1)';

  @override
  String get shortcut_editor_recordingInline => 'ショートカットを押してください...';

  @override
  String get shortcut_editor_pressEscToCancel => 'キャンセルするには Esc キーを押してください';

  @override
  String get shortcut_editor_clickToRecord => 'クリックして記録を開始します';

  @override
  String shortcut_editor_conflictWith(Object action) {
    return 'このショートカットは「$action」と競合します';
  }

  @override
  String get drop_dialogTitle => 'この画像はどのように使用しますか?';

  @override
  String get drop_actions => '操作';

  @override
  String get drop_hint => 'ここに画像をドロップしてください';

  @override
  String get drop_img2img => 'Image2Image';

  @override
  String get drop_reversePrompt => '逆プロンプト';

  @override
  String get drop_vibeTransfer => 'バイブストランスファー';

  @override
  String get drop_characterReference => '精密参照';

  @override
  String get drop_unsupportedFormat => 'サポートされていないファイル形式です';

  @override
  String get drop_addedToImg2Img => 'Image2Image に追加しました';

  @override
  String get drop_addedToReversePrompt => 'リバースプロンプトに追加されました';

  @override
  String get drop_addedToVibe => 'バイブストランスファーに追加しました';

  @override
  String drop_addedMultipleToVibe(int count) {
    return '$count 件のバイブストランスファー参照を追加しました';
  }

  @override
  String get drop_addedToCharacterRef => '精密参照に追加しました';

  @override
  String get drop_extractMetadata => 'テキストから画像へ送信';

  @override
  String get drop_extractMetadataSubtitle => '適用するプロンプト、固定タグ、生成パラメータを選択します';

  @override
  String get drop_addToQueue => 'キューに追加';

  @override
  String get drop_addToQueueSubtitle => 'プロンプトを抽出して生成キューに追加します';

  @override
  String get drop_vibeDetected => '事前にエンコードされた Vibe を検出しました (2 Anlas を節約)';

  @override
  String drop_vibeStrength(Object value) {
    return '強度: $value%';
  }

  @override
  String drop_vibeInfoExtracted(Object value) {
    return '抽出情報: $value%';
  }

  @override
  String get drop_reuseVibe => 'バイブを再利用';

  @override
  String get drop_reuseVibeSubtitle => '事前にエンコードされたデータを直接使用する (無料)';

  @override
  String get drop_useAsRawImage => 'Raw 画像として使用';

  @override
  String get drop_useAsRawImageSubtitle => '再エンコード (2 Anlas を消費します)';

  @override
  String get drop_dragToImg2ImgOrOther => 'Image2Image または別のターゲットにドラッグします';

  @override
  String get drop_metadataDetected => 'NovelAI メタデータを検出しました';

  @override
  String get drop_metadataParseFailed => 'メタデータを解析できませんでした';

  @override
  String get drop_metadataParseFailedHint =>
      '画像にメタデータ項目がありますが、現在は読み取れません。他の画像操作は引き続き使用できます。';

  @override
  String get drop_metadataErrorDetails => 'エラー詳細を表示';

  @override
  String get drop_positivePrompt => 'プロンプト';

  @override
  String get drop_negativePrompt => '除外したい要素';

  @override
  String drop_characterPrompts(int count) {
    return 'キャラクタープロンプト（$count）';
  }

  @override
  String drop_characterPositivePrompt(int index) {
    return 'キャラクター $index プロンプト';
  }

  @override
  String drop_characterNegativePrompt(int index) {
    return 'キャラクター $index の除外したい要素';
  }

  @override
  String get drop_promptNotRecorded => '記録なし';

  @override
  String get drop_promptCopy => 'コピー';

  @override
  String get drop_promptAddWhole => '全文をライブラリに追加';

  @override
  String get drop_promptAddSelection => 'ライブラリに追加';

  @override
  String get drop_promptLibraryTitle => 'ライブラリに追加';

  @override
  String get drop_promptLibraryWriteMode => '書き込み方法';

  @override
  String get drop_promptLibraryCreate => '新規';

  @override
  String get drop_promptLibraryAppend => '追記';

  @override
  String get drop_promptLibraryOverwrite => '置換';

  @override
  String get drop_promptLibraryAliasHint => 'この名前は <ライブラリ名> の参照にも使用されます';

  @override
  String get drop_promptLibraryTarget => '対象エントリ';

  @override
  String get drop_promptLibrarySelectTarget => '更新するエントリを選択';

  @override
  String get drop_promptLibrarySeparator => '区切り';

  @override
  String get drop_promptLibrarySeparatorComma => 'カンマ + スペース';

  @override
  String get drop_promptLibrarySeparatorNewline => '改行';

  @override
  String get drop_promptLibrarySeparatorNone => '区切りなし';

  @override
  String drop_promptLibraryCharacterCount(int count) {
    return '$count 文字';
  }

  @override
  String get drop_promptLibraryExactContentHint => 'テキストを整形、並べ替え、補完せずに保存します';

  @override
  String get drop_promptLibraryResultPreview => '結果プレビュー';

  @override
  String drop_promptLibraryDuplicate(Object name) {
    return '同じ内容が「$name」に既にあります';
  }

  @override
  String get drop_promptLibraryNameConflict =>
      '同じ名前があります。名前の変更、追記、または置換を選択してください';

  @override
  String drop_promptLibraryOverwriteWarning(Object name) {
    return '「$name」のプロンプト内容をすべて置き換えます';
  }

  @override
  String get drop_promptLibraryMore => 'その他のオプション';

  @override
  String get drop_promptLibraryConfirmOverwrite => '置換を確認';

  @override
  String get drop_promptLibrarySaved => 'ライブラリに保存しました';

  @override
  String get drop_promptLibrarySaveFailed => 'ライブラリへの保存に失敗しました';

  @override
  String get drop_promptLibraryPositiveName => 'プロンプト抜粋';

  @override
  String get drop_promptLibraryNegativeName => '除外したい要素の抜粋';

  @override
  String get preciseRef_title => '精密参照';

  @override
  String get preciseRef_description =>
      '参照画像を追加し、タイプとパラメータを設定します。複数の参照を同時に使用できます。';

  @override
  String get preciseRef_addReference => '参照の追加';

  @override
  String get preciseRef_clearAll => 'すべてクリア';

  @override
  String get preciseRef_remove => '削除';

  @override
  String get preciseRef_referenceType => '参照タイプ';

  @override
  String get preciseRef_strength => '強度';

  @override
  String get preciseRef_fidelity => '忠実度';

  @override
  String get preciseRef_supportedModels => '精密参照は V4.5 と V5 のモデルで利用できます';

  @override
  String get preciseRef_typeCharacter => 'キャラ参照';

  @override
  String get preciseRef_typeStyle => '絵柄参照';

  @override
  String get preciseRef_typeCharacterAndStyle => 'キャラ＆絵柄参照';

  @override
  String get preciseRef_typeOutfit => '衣装';

  @override
  String get preciseRef_preferSameOutfit => '同じ衣装を優先';

  @override
  String get preciseRef_outfitUnsupported => 'このモデルでは生成時に衣装参照がスキップされます。';

  @override
  String get preciseRef_inpaintUnsupported => 'このモデルでは部分修正時に精密参照が送信されません。';

  @override
  String preciseRef_limitExceeded(int max) {
    return '精密参照は最大 $max 件までです。超過分を削除するか無効にしてください。';
  }

  @override
  String get preciseRef_costHint => '精密参照を使用すると追加の Anlas を消費します';

  @override
  String get preciseRef_costBadge => 'Anlas を使用します';

  @override
  String get preciseRef_dropToAdd => '精密参照を追加するにはリリースしてください';

  @override
  String preciseRef_addedCount(int count) {
    return '$count 件の精密参照を追加しました';
  }

  @override
  String preciseRef_removedCount(int count) {
    return '$count 件の精密参照を削除しました';
  }

  @override
  String get vibeLibrary_title => 'バイブライブラリ';

  @override
  String get vibeLibrary_categories => 'カテゴリ';

  @override
  String get vibeLibrary_createCategoryTitle => '新しいカテゴリ';

  @override
  String get vibeLibrary_categoryNameHint => 'カテゴリ名を入力してください';

  @override
  String get vibeLibrary_createCategoryConfirm => '作成';

  @override
  String get vibeLibrary_deleteCategoryTitle => '削除の確認';

  @override
  String get vibeLibrary_deleteCategoryContent =>
      'このカテゴリを削除しますか？中の Vibe は未分類に移動されます。';

  @override
  String get vibeLibrary_sortTooltip => '並べ替え基準';

  @override
  String get vibeLibrary_hideCategoryPanel => 'カテゴリ パネルを非表示にする';

  @override
  String get vibeLibrary_showCategoryPanel => 'カテゴリ パネルを表示';

  @override
  String get vibeLibrary_enterSelectionMode => '選択モードに入ります';

  @override
  String get vibeLibrary_importTooltip =>
      'Vibe ファイルまたは PNG/JPG/JPEG/WEBP 画像をインポートします (右クリックしてその他のオプションを表示します)';

  @override
  String get vibeLibrary_exportTooltip => 'Vibe をファイルにエクスポート';

  @override
  String get vibeLibrary_openFolderTooltip => 'バイブライブラリフォルダーを開く';

  @override
  String get vibeLibrary_refresh => '更新';

  @override
  String vibeLibrary_totalCount(Object count) {
    return '$count 件の Vibe';
  }

  @override
  String get vibeLibrary_noCategoriesAvailable => '使用可能なカテゴリがありません';

  @override
  String get vibeLibrary_moveToCategory => 'カテゴリに移動';

  @override
  String get vibeLibrary_uncategorized => '未分類';

  @override
  String vibeLibrary_movedToCategory(Object count) {
    return '$count 件の Vibe を移動しました';
  }

  @override
  String get vibeLibrary_favoriteStatusUpdated => 'お気に入りのステータスが更新されました';

  @override
  String get vibeLibrary_importFromFile => 'ファイルからインポート';

  @override
  String get vibeLibrary_importFromImage => '画像からインポート';

  @override
  String get vibeLibrary_importFromClipboard => 'クリップボードからエンコードされたデータをインポート';

  @override
  String vibeLibrary_openFolderFailed(Object error) {
    return 'フォルダーを開けませんでした: $error';
  }

  @override
  String get vibeLibrary_importFileDialogTitle => 'インポートする Vibe ファイルを選択してください';

  @override
  String get vibeLibrary_preparingImport => 'インポートを準備しています...';

  @override
  String vibeLibrary_importSuccessCount(Object count) {
    return '$count 件の Vibe をインポートしました';
  }

  @override
  String vibeLibrary_importSummary(Object success, Object failed) {
    return 'インポート完了: $success 成功、$failed 失敗';
  }

  @override
  String get vibeLibrary_dropImportHint =>
      '.naiv4vibe/.naiv4vibebundle/.png/.jpg/.jpeg/.webp ファイルまたはフォルダーをここにドロップしてインポートします';

  @override
  String get vibeLibrary_importing => 'インポート中...';

  @override
  String get vibeLibrary_tooManyTitle => 'Vibe が多すぎます';

  @override
  String vibeLibrary_tooManySelectedContent(Object count) {
    return '$count 件の Vibe が選択されています。一度に使用できるのは最大 16 件です。\n\n選択数を減らして再試行してください。';
  }

  @override
  String vibeLibrary_tooManyExistingContent(Object current, Object remaining) {
    return '生成ページにはすでに $current 件の Vibe があります。さらに $remaining 件まで追加できます。\n\n選択数を減らして再試行してください。';
  }

  @override
  String vibeLibrary_sentToGenerationCount(Object count) {
    return '$count 件の Vibe を生成に送信しました';
  }

  @override
  String vibeLibrary_deleteSelectedContent(Object count) {
    return '選択した $count 件の Vibe を削除しますか？この操作は元に戻せません。';
  }

  @override
  String vibeLibrary_deletedCount(Object count) {
    return '$count 件の Vibe を削除しました';
  }

  @override
  String get vibeLibrary_markEncodingModel => 'エンコードモデルを設定';

  @override
  String vibeLibrary_markEncodingModelContent(Object count, Object model) {
    return '選択した $count 件の Vibe を「$model」のエンコードとして設定し、ライブラリファイルを書き換えます。\n\n別モデルとして誤って記録され、生成のたびに再エンコードされて Anlas を消費する項目の修復用です。エンコードが実際に別モデルのものだった場合、結果が想定と異なる可能性があります。';
  }

  @override
  String vibeLibrary_encodingModelMarked(Object count) {
    return '$count 件の Vibe のエンコードモデルを更新しました';
  }

  @override
  String get vibeLibrary_importImageDialogTitle => 'Vibe データを含む画像を選択してください';

  @override
  String get vibeLibrary_clipboardEmpty => 'クリップボードが空です';

  @override
  String get vibeLibrary_encodeTimeout => 'エンコードがタイムアウトしました。ネットワーク接続を確認してください。';

  @override
  String get vibeLibrary_unknownError => '不明なエラー';

  @override
  String get vibeLibrary_save => 'ライブラリに保存';

  @override
  String get vibeLibrary_import => 'Vibe をインポート';

  @override
  String get vibeLibrary_searchHint => '名前、タグを検索...';

  @override
  String get vibeLibrary_empty => 'バイブライブラリは空です';

  @override
  String get vibeLibrary_emptyHint => 'まずバイブライブラリにエントリを追加してください';

  @override
  String get vibeLibrary_allVibes => 'すべての Vibe';

  @override
  String get vibeLibrary_favorites => 'お気に入り';

  @override
  String get vibeLibrary_sendToGeneration => '生成に送信';

  @override
  String get vibeLibrary_newSubCategory => '新しいサブカテゴリ';

  @override
  String get vibeLibrary_maxVibesReached => '最大制限に達しました (16 件の Vibe)';

  @override
  String get vibeLibrary_bundleReadFailed =>
      'バンドルファイルの読み取りに失敗したため、単一ファイルモードを使用します';

  @override
  String categoryError_loadFailed(String error) {
    return 'カテゴリの読み込みに失敗しました: $error';
  }

  @override
  String categoryError_syncFailed(String error) {
    return 'カテゴリの同期に失敗しました: $error';
  }

  @override
  String get categoryError_nameEmpty => 'カテゴリ名を入力してください';

  @override
  String get categoryError_parentNotFound => '親カテゴリが存在しません';

  @override
  String categoryError_createFailed(String error) {
    return 'カテゴリの作成に失敗しました: $error';
  }

  @override
  String get categoryError_notFound => 'カテゴリが存在しません';

  @override
  String categoryError_renameFailed(String error) {
    return 'カテゴリ名の変更に失敗しました: $error';
  }

  @override
  String get categoryError_invalidMove => '子孫カテゴリの下には移動できません';

  @override
  String categoryError_moveFailed(String error) {
    return 'カテゴリの移動に失敗しました: $error';
  }

  @override
  String get categoryError_hasSubcategories =>
      'このカテゴリにはサブカテゴリがあります。先に削除してください。';

  @override
  String categoryError_deleteFailed(String error) {
    return 'カテゴリの削除に失敗しました: $error';
  }

  @override
  String categoryError_moveImageFailed(String error) {
    return '画像の移動に失敗しました: $error';
  }

  @override
  String categoryError_moveImagesFailed(String error) {
    return '画像の一括移動に失敗しました: $error';
  }

  @override
  String categoryError_reorderFailed(String error) {
    return 'カテゴリの並べ替えに失敗しました: $error';
  }

  @override
  String get vibeBulkTag_actionPreview => '変更内容';

  @override
  String get vibeDetail_strengthDescription => 'この Vibe が生成結果に与える影響の強さを調整します';

  @override
  String get vibeDetail_infoExtractedDescription =>
      '元画像から抽出する情報量を調整します（2 Anlas を消費）';

  @override
  String get vibeDetail_statistics => '統計情報';

  @override
  String get vibeDetail_usageCount => '使用回数';

  @override
  String vibeDetail_timesUsed(int count) {
    return '$count 回';
  }

  @override
  String get vibeDetail_lastUsed => '最終使用';

  @override
  String get vibeDetail_neverUsed => '未使用';

  @override
  String get vibeDetail_createdAt => '作成日時';

  @override
  String get vibeDetail_saveParameters => 'パラメーターを保存';

  @override
  String get vibe_export_title => 'Vibe をエクスポート';

  @override
  String get vibe_export_format => 'エクスポート形式';

  @override
  String get vibe_export_multipleFormatsHint =>
      '必要に応じて複数の形式を選択できます。形式ごとに個別のエクスポート結果が作成されます。';

  @override
  String get vibe_selector_title => 'Vibe を選択してください';

  @override
  String get vibe_selector_recent => '最近の';

  @override
  String get vibe_export_include_thumbnails => 'サムネイルを含める';

  @override
  String get vibe_export_include_thumbnails_subtitle =>
      'エクスポート ファイルにサムネイル プレビューを含めます';

  @override
  String get vibe_export_singleFile => '単一ファイル (.naiv4vibe)';

  @override
  String get vibe_export_singleFileDescription =>
      '各 Vibe を個別のファイルとしてエクスポートし、1 つの Vibe を共有するのに適しています';

  @override
  String get vibe_export_bundleFile => 'バンドル ファイル (.naiv4vibebundle)';

  @override
  String get vibe_export_bundleFileDescription =>
      '複数の Vibe を 1 つのファイルにまとめ、バッチバックアップに適しています';

  @override
  String get vibe_export_embedIntoPng => 'PNG に埋め込む';

  @override
  String get vibe_export_embedIntoPngDescription =>
      'データを PNG メタデータに埋め込んで単一の Vibe をエクスポートします';

  @override
  String get vibe_export_exportable => 'エクスポート可能';

  @override
  String get vibe_export_notExportable => 'エクスポートできません';

  @override
  String get vibe_export_selectVibesToExport => 'エクスポートする Vibe を選択してください';

  @override
  String vibe_export_exportSelected(int count) {
    return 'エクスポート ($count)';
  }

  @override
  String vibe_export_strengthPercent(int percent) {
    return '強度: $percent%';
  }

  @override
  String get vibe_export_pngCarrierImage => 'PNG キャリア画像';

  @override
  String get vibe_export_noUsablePngCarrier =>
      'この Vibe には、直接使用できる PNG キャリア画像がありません。外部 PNG 画像をキャリアとして選択できます。';

  @override
  String get vibe_export_selectExternalPngImage => '外部 PNG 画像を選択してください...';

  @override
  String get vibe_export_changeExternalPngImage => '外部 PNG 画像を変更します...';

  @override
  String get vibe_export_useVibeImageInstead => '代わりに Vibe 画像を使用してください';

  @override
  String vibe_export_usingExternalPng(String fileName) {
    return '外部 PNG の使用: $fileName';
  }

  @override
  String get vibe_export_selectPngImage => 'PNG 画像を選択してください';

  @override
  String get vibe_export_invalidPngImage => '選択したファイルは有効な PNG 画像ではありません';

  @override
  String vibe_export_selectPngImageFailed(String error) {
    return 'PNG 画像の選択に失敗しました: $error';
  }

  @override
  String vibe_export_embeddingPng(String name) {
    return 'PNG の埋め込み: $name';
  }

  @override
  String vibe_export_exportCompleteCounts(int successCount, int failCount) {
    return 'エクスポート完了: $successCount 成功、$failCount 失敗';
  }

  @override
  String vibe_export_exportCompletePath(String path) {
    return 'エクスポートが完了しました: $path';
  }

  @override
  String vibe_export_packingVibes(int count) {
    return '$count 件の Vibe をパックしています...';
  }

  @override
  String vibe_export_exportingName(String name) {
    return 'エクスポート中: $name';
  }

  @override
  String get vibe_export_selectExportFolder => 'エクスポートフォルダーを選択してください';

  @override
  String get vibe_export_generatingBundleFile => 'バンドル ファイルを生成しています...';

  @override
  String vibe_export_bundleTitle(String name) {
    return 'バンドルのエクスポート: $name';
  }

  @override
  String vibe_export_vibesTitle(int count) {
    return 'Vibe をエクスポート ($count 件選択中)';
  }

  @override
  String get vibe_export_method => 'エクスポート方法';

  @override
  String get vibe_export_wholeBundle => 'バンドル全体';

  @override
  String get vibe_export_internalVibe => '内部 Vibe';

  @override
  String vibe_export_wholeBundleDescription(int count) {
    return '全 $count 件の Vibe を含む .naiv4vibebundle ファイルとしてエクスポートします';
  }

  @override
  String vibe_export_internalVibeDescription(int count) {
    return '.naiv4vibe ファイルとして個別にエクスポートする内部バンドル Vibe を選択してください (合計 $count)';
  }

  @override
  String get vibe_export_exportBundle => 'エクスポート バンドル';

  @override
  String get vibe_export_exportAsFiles => 'ファイルとしてエクスポート';

  @override
  String get vibe_export_exportBundleDescription =>
      '.naiv4vibebundle ファイルとしてエクスポート';

  @override
  String get vibe_export_exportAsFilesDescription =>
      '.naiv4vibe または .naiv4vibebundle ファイルとしてエクスポート';

  @override
  String get vibe_export_exportAsZip => 'ZIP としてエクスポート';

  @override
  String get vibe_export_exportAsZipDescription =>
      '選択したバイブライブラリエントリを個別のファイルとして .zip にパックします';

  @override
  String get vibe_export_compressData => 'データを圧縮します';

  @override
  String get vibe_export_compressDataDescription =>
      '圧縮を使用してファイル サイズを削減します (バッチ エクスポートに推奨)';

  @override
  String get vibe_export_zipCompressDescription => 'ZIP 内のファイルを圧縮してサイズを削減します';

  @override
  String get vibe_export_exportAsPng => 'PNG としてエクスポート';

  @override
  String get vibe_export_pngInternalBundleUnsupported =>
      '単一の内部バンドル Vibe をエクスポートする場合、画像への埋め込みはサポートされていません';

  @override
  String get vibe_export_embedVibeDataIntoPng => 'Vibe データを PNG メタデータに埋め込む';

  @override
  String get vibe_export_batchPngUsesFirstImage =>
      'バッチ エクスポートでは、各 Vibe の最初に使用可能な画像が使用されます。画像のないエントリは自動的にスキップされます。';

  @override
  String get vibe_export_exportCarrierImage => 'キャリアイメージのエクスポート';

  @override
  String get vibe_export_usingExternalCarrierImage =>
      'エクスポートキャリア画像として外部 PNG を使用する';

  @override
  String get vibe_export_exportAsEncodings => 'エンコーディングとしてエクスポート';

  @override
  String get vibe_export_exportAsEncodingsDescription =>
      'データをエンコーディング (JSON または Base64) としてエクスポートします。';

  @override
  String get vibe_export_jsonDescription =>
      '読み取りと編集を容易にするために、フォーマットされた JSON ファイルとしてエクスポートします。';

  @override
  String get vibe_export_base64Description =>
      'コピーと共有のためにプレーン Base64 としてエクスポートします';

  @override
  String get vibe_export_selectAtLeastOneMethod =>
      '少なくとも 1 つのエクスポート方法を選択してください';

  @override
  String get vibe_export_batchPngUnsupported =>
      'バッチ Vibe エクスポートは、PNG への埋め込みをサポートしていません。単一の Vibe エクスポート画面を使用します。';

  @override
  String get vibe_export_selectPngCarrier => 'エクスポートする PNG キャリア画像を選択してください';

  @override
  String get vibe_export_selectAtLeastOneInternalVibe =>
      'エクスポートする内部 Vibe を少なくとも 1 つ選択してください';

  @override
  String get vibe_export_selectVibeExportFolder => 'Vibe エクスポート フォルダーを選択してください';

  @override
  String get vibe_export_saveEncodingFile => 'エンコードファイルを保存';

  @override
  String get vibe_export_preparingExport => 'エクスポートを準備しています...';

  @override
  String vibe_export_preparingVibeProgress(int current, int total) {
    return 'Vibe $current/$total を読み取り中...';
  }

  @override
  String get vibe_export_exportingBundle => 'バンドルをエクスポートしています...';

  @override
  String get vibe_export_exportingZip => 'ZIP をエクスポートしています...';

  @override
  String get vibe_export_embeddingImage => '画像を埋め込んでいます...';

  @override
  String get vibe_export_exportingEncoding => 'エンコーディングをエクスポートしています...';

  @override
  String vibe_export_exportFailedWithError(String error) {
    return 'エクスポートに失敗しました: $error';
  }

  @override
  String get vibe_export_noExportableEntries => 'エクスポート可能な Vibe エントリがありません';

  @override
  String get vibe_export_bundleFilePathEmpty => 'バンドル ファイルのパスが空です';

  @override
  String vibe_export_invalidImageFormatWithError(String error) {
    return '無効な画像形式: $error';
  }

  @override
  String vibe_export_embedFailedWithError(String error) {
    return '埋め込みに失敗しました: $error';
  }

  @override
  String vibe_export_embedImageFailedWithError(String error) {
    return '画像の埋め込みに失敗しました: $error';
  }

  @override
  String vibe_export_extractingVibeProgress(int current, int total) {
    return 'Vibe $current/$total を抽出しています...';
  }

  @override
  String vibe_export_selectImageFailed(String error) {
    return '画像の選択に失敗しました: $error';
  }

  @override
  String vibe_export_dialogTitle(int count) {
    return '$count 件の Vibe をエクスポート';
  }

  @override
  String get vibe_export_chooseMethod => 'Vibe のエクスポート方法を選択してください';

  @override
  String get vibe_export_asBundle => 'バンドルとして';

  @override
  String get vibe_export_individually => '個別';

  @override
  String get vibe_export_noData => 'エクスポートするデータがありません';

  @override
  String get vibe_export_success => 'エクスポートが成功しました';

  @override
  String get vibe_export_failed => 'エクスポートに失敗しました';

  @override
  String vibe_export_skipped(int count) {
    return 'データのない $count 件の Vibe をスキップしました';
  }

  @override
  String vibe_export_bundleSuccess(int count) {
    return 'バンドルをエクスポートしました: $count 件の Vibe';
  }

  @override
  String get vibe_export_selectToEmbed => '埋め込む Vibe を選択してください';

  @override
  String get vibe_export_pngRequired => 'PNG ファイルが必要です';

  @override
  String get vibe_export_noEmbeddableData => '埋め込み可能なデータがありません';

  @override
  String vibe_export_embedSuccess(int count) {
    return '$count 件の Vibe を画像に埋め込みました';
  }

  @override
  String get vibe_export_embedFailed => '埋め込みに失敗しました';

  @override
  String get vibe_embedToImage => '画像に埋め込む';

  @override
  String get vibe_import_skip => 'スキップ';

  @override
  String get vibe_import_confirm => '確認';

  @override
  String get vibe_import_encodingCost => 'エンコードには 2 Anlas を消費します';

  @override
  String get vibe_import_encodingFailed => 'エンコードに失敗しました';

  @override
  String get vibe_import_title => 'ライブラリからインポート';

  @override
  String vibe_import_result(int count) {
    return '$count 件の Vibe をインポートしました';
  }

  @override
  String get vibe_import_fileParseFailed => 'ファイルの解析に失敗しました';

  @override
  String get vibe_import_fileSelectionFailed => 'ファイルの選択に失敗しました';

  @override
  String get vibe_import_importFailed => 'インポートに失敗しました';

  @override
  String get vibe_import_bundleTitle => 'Vibe バンドルをインポート';

  @override
  String get vibe_import_bundleChooseMethod => 'インポート方法を選択してください';

  @override
  String get vibe_import_bundleAsWhole => '全体としてインポート';

  @override
  String get vibe_import_bundleAsWholeDescription =>
      'バンドル構造を保持し、1 つのライブラリ エントリとしてインポートします';

  @override
  String get vibe_import_bundleSplitEntries => '個別のエントリに分割';

  @override
  String get vibe_import_bundleSplitEntriesDescription =>
      '各 Vibe を個別のライブラリエントリとしてインポートします';

  @override
  String get vibe_import_bundleSelectVibes => 'インポートする Vibe を選択してください';

  @override
  String get vibe_import_bundleSelectVibesDescription =>
      '選択した Vibe のみをインポートします';

  @override
  String get vibe_import_bundleConfigureEachVibe => '各 Vibe のパラメータを設定します';

  @override
  String get vibe_import_bundleSelectAndConfigureEachVibe =>
      '各 Vibe のパラメータを選択して設定します';

  @override
  String vibe_import_bundleSelectedCount(int selected, int total) {
    return '$selected/$total が選択されました';
  }

  @override
  String get vibe_saveToLibrary_title => 'ライブラリに保存';

  @override
  String get vibe_saveToLibrary_strength => '強度';

  @override
  String get vibe_saveToLibrary_infoExtracted => '抽出情報';

  @override
  String vibe_saveToLibrary_saving(int count) {
    return '$count 件の Vibe を保存しています';
  }

  @override
  String get vibe_saveToLibrary_saveFailed => 'ライブラリへの保存に失敗しました';

  @override
  String vibe_saveToLibrary_savingCount(int count) {
    return '$count 件の Vibe を保存しています';
  }

  @override
  String get vibe_saveToLibrary_nameLabel => '名前';

  @override
  String get vibe_saveToLibrary_nameHint => 'Vibe 名を入力してください';

  @override
  String vibe_saveToLibrary_mixed(int saved, int reused) {
    return '保存 $saved、再利用 $reused';
  }

  @override
  String vibe_saveToLibrary_saved(int count) {
    return '$count をライブラリに保存しました';
  }

  @override
  String vibe_saveToLibrary_reused(int count) {
    return 'ライブラリから $count を再利用しました';
  }

  @override
  String get vibe_saveToLibrary_saveAsBundle => 'バンドルとして保存';

  @override
  String vibe_saveToLibrary_saveAsBundleDescription(int count) {
    return '$count 件の Vibe を 1 つのバンドルとして保存';
  }

  @override
  String get vibe_saveToLibrary_tagHint => 'タグを入力して、[追加] を押します';

  @override
  String get vibe_maxReached => '最大 16 件の Vibe に達しました';

  @override
  String vibe_addedCount(int count) {
    return '$count 件の Vibe を追加しました';
  }

  @override
  String get vibe_statusEncoded => 'エンコード済み';

  @override
  String get vibe_statusEncoding => 'エンコード中...';

  @override
  String get vibe_statusPendingEncode => 'エンコード (2 Anlas)';

  @override
  String get vibe_statusNeedsReencode => '再エンコード (2 Anlas)';

  @override
  String get vibe_statusSourceImageRequired => '元画像が必要';

  @override
  String get vibe_encodeDialogTitle => 'Vibe エンコーディングを確認する';

  @override
  String get vibe_encodeDialogMessage => 'この画像を生成のためにエンコードしますか?';

  @override
  String get vibe_encodeCostWarning => 'これには 2 Anlas (クレジット) かかります';

  @override
  String get vibe_encodeButton => 'エンコード';

  @override
  String get vibe_encodeSuccess => 'Vibe は正常にエンコードされました。';

  @override
  String get vibe_encodeFailed => 'Vibe エンコードに失敗しました。再試行してください。';

  @override
  String vibe_encodeError(String error) {
    return 'エンコードに失敗しました: $error';
  }

  @override
  String get shortcuts_customize => 'ショートカットをカスタマイズする';

  @override
  String get image_editor_select_tool => 'ツールの選択';

  @override
  String get selection_clear_selection => '選択をクリア';

  @override
  String get selection_invert_selection => '選択範囲を反転';

  @override
  String get selection_cut_to_layer => 'レイヤーにカット';

  @override
  String get search_results => '検索結果';

  @override
  String get search_noResults => '一致する結果はありません';

  @override
  String get addToCurrent => '現在に追加';

  @override
  String get replaceExisting => '既存のものを置き換えます';

  @override
  String get confirmSelection => '選択を確認';

  @override
  String get selectAll => 'すべて選択';

  @override
  String get clearSelection => 'クリア';

  @override
  String get clearFilters => 'フィルターをクリア';

  @override
  String get shortcut_context_vibe_detail => 'Vibe 詳細';

  @override
  String get vibeSelectorFilterFavorites => 'お気に入り';

  @override
  String get vibeSelectorFilterSourceAll => 'すべてのタイプ';

  @override
  String get vibeSelectorSortCreated => '作成されました';

  @override
  String get vibeSelectorSortLastUsed => '最後に使用したもの';

  @override
  String get vibeSelectorSortUsedCount => '使用回数';

  @override
  String get vibeSelectorSortName => '名前';

  @override
  String vibeSelectorItemsCount(int count) {
    return '$count アイテム';
  }

  @override
  String get tray_show => 'ウィンドウを表示';

  @override
  String get tray_exit => '終了';

  @override
  String get settings_shortcutsSubtitle => 'キーボード ショートカットをカスタマイズする';

  @override
  String get settings_openFolder => 'フォルダーを開く';

  @override
  String get settings_openFolderFailed => 'フォルダーを開けませんでした';

  @override
  String get settings_pleaseLoginFirst => 'まずログインしてください';

  @override
  String get settings_accountNotFound => 'アカウント情報が見つかりません';

  @override
  String get settings_goToLoginPage => 'ログインページに移動';

  @override
  String get settings_vibePathSaved => 'バイブライブラリのパスを保存しました';

  @override
  String get settings_selectFolderFailed => 'フォルダーの選択に失敗しました';

  @override
  String get settings_hivePathSaved => 'データ ストレージ パスが保存され、再起動後に有効になります';

  @override
  String get settings_restartRequiredTitle => '再起動が必要です';

  @override
  String get settings_changePathConfirm =>
      'データ ストレージ パスを変更した後、反映するにはアプリの再起動が必要です。\\n\\n新しいパスは次回起動時に有効になります。続行しますか？';

  @override
  String get settings_resetPathConfirm =>
      'データ ストレージ パスをリセットした後、反映するにはアプリの再起動が必要です。\\n\\nデフォルトのパスは次回起動時に有効になります。続行しますか？';

  @override
  String get settings_kritaBridgeEnable => 'Krita ローカル ブリッジを有効にする';

  @override
  String get settings_kritaBridgeDisabledText =>
      'デフォルトではオフ。有効にするとローカル 127.0.0.1 でのみリッスンします';

  @override
  String get settings_kritaBridgeStartingText => 'ローカル ブリッジ サービスを開始しています...';

  @override
  String get settings_kritaBridgeListeningText => 'Krita プラグインの接続を待機しています';

  @override
  String get settings_kritaBridgeConnectedText => 'Krita プラグインが接続されました';

  @override
  String get settings_kritaBridgeErrorText => '起動に失敗しました。エラー メッセージを確認してください。';

  @override
  String get settings_kritaBridgeDisabled => '無効';

  @override
  String get settings_kritaBridgeStarting => '開始中';

  @override
  String get settings_kritaBridgeListening => 'リスニング';

  @override
  String get settings_kritaBridgeConnected => '接続されました';

  @override
  String get settings_kritaBridgeError => 'エラー';

  @override
  String get settings_kritaBridgeRegenerateSession => 'セッションを再生成';

  @override
  String get settings_kritaBridgeDiscoveryFile => '検出ファイル';

  @override
  String get settings_kritaBridgeWaitingEndpoint =>
      'ローカル WebSocket リスナーを待機しています';

  @override
  String settings_kritaBridgeClient(Object client) {
    return 'クライアント: $client';
  }

  @override
  String get settings_mcpServerPermissionSection => '権限';

  @override
  String get settings_mcpServerClientsSection => 'クライアント';

  @override
  String get settings_mcpServerEnable => 'MCP サーバーを有効にする';

  @override
  String get settings_mcpServerDisabledText =>
      '既定ではオフ。有効にするとローカルの 127.0.0.1 でのみ待ち受けます';

  @override
  String get settings_mcpServerStartingText => 'ローカル MCP サーバーを起動しています...';

  @override
  String get settings_mcpServerListeningText => 'MCP クライアントの接続を待っています';

  @override
  String get settings_mcpServerErrorText => '起動に失敗しました。エラーメッセージを確認してください';

  @override
  String get settings_mcpServerDisabled => '無効';

  @override
  String get settings_mcpServerStarting => '起動中';

  @override
  String get settings_mcpServerListening => '待ち受け中';

  @override
  String get settings_mcpServerError => 'エラー';

  @override
  String get settings_mcpServerEndpoint => 'エンドポイント';

  @override
  String get settings_mcpServerCopyEndpoint => 'エンドポイントをコピー';

  @override
  String get settings_mcpServerPort => 'ポート';

  @override
  String get settings_mcpServerPortHelper => '変更すると接続中のクライアントは切断されます';

  @override
  String settings_mcpServerPortInvalid(Object min, Object max) {
    return 'ポートは $min から $max の範囲で入力してください';
  }

  @override
  String settings_mcpServerPortInUseHint(Object port) {
    return 'ポート $port は使用中です。下で別のポートを指定してください';
  }

  @override
  String get settings_mcpServerDiscoveryFile => 'ディスカバリーファイル';

  @override
  String get settings_mcpServerToken => 'アクセストークン';

  @override
  String get settings_mcpServerRevealToken => 'トークンを表示';

  @override
  String get settings_mcpServerHideToken => 'トークンを隠す';

  @override
  String get settings_mcpServerCopyToken => 'トークンをコピー';

  @override
  String get settings_mcpServerRegenerateToken => 'トークンを再生成';

  @override
  String get settings_mcpServerRegenerateTokenTitle => 'アクセストークンを再生成';

  @override
  String get settings_mcpServerRegenerateTokenMessage =>
      '現在のトークンは直ちに無効になり、接続中のクライアントは切断されます。すべてのクライアント設定を新しいトークンに更新してください。';

  @override
  String get settings_mcpServerAnlasNotice =>
      'Anlas を消費する可能性のある操作はランチャー内で個別に確認します。全自動モードでは、1 回の消費が保護モードの高コストしきい値に達した場合のみ確認します。';

  @override
  String settings_mcpServerPendingApproval(Object client, Object tool) {
    return '$client が $tool の実行を要求しています';
  }

  @override
  String get settings_mcpServerPendingApprovalHint => 'ページ上部の承認バナーで対応してください';

  @override
  String get settings_mcpServerConnectedClients => '接続中のクライアント';

  @override
  String get settings_mcpServerSessionsEmpty => '接続中のクライアントはありません';

  @override
  String settings_mcpServerSessionConnectedAt(Object time) {
    return '接続 $time';
  }

  @override
  String settings_mcpServerSessionLastActivity(Object time) {
    return '最終アクティビティ $time';
  }

  @override
  String get settings_mcpServerClientConfigs => 'クライアント設定';

  @override
  String get settings_mcpServerConfigUnavailable =>
      'サーバーを有効にするとクライアント設定が表示されます';

  @override
  String get settings_mcpServerCopyConfig => '設定をコピー';

  @override
  String get settings_mcpServerTokenMaskNotice =>
      'プレビューのトークンはマスクされています。コピーすると実際のトークンが書き込まれます。';

  @override
  String settings_mcpServerCliMissing(Object path) {
    return '同梱 CLI が見つかりません（想定パス: $path）。開発実行では正常です';
  }

  @override
  String get settings_mcpServerViewDocs => 'ドキュメントを見る';

  @override
  String get settings_mcpServerAgentPromptTitle => '推奨: エージェントに設定させる';

  @override
  String get settings_mcpServerAgentPromptHint =>
      '接続したいエージェントに次のプロンプトを渡すと、設定ドキュメントを読んで自分でインストールします。プロンプトにトークンは含まれず、同梱 CLI がローカルで読み取ります。';

  @override
  String get settings_mcpServerClaudeCodeHint => 'ターミナルで次のコマンドを実行してサーバーを登録します。';

  @override
  String get settings_mcpServerCodexHint =>
      'コマンドでサーバーを登録してから、下の環境変数にトークンを設定します。';

  @override
  String get settings_mcpServerCursorHint =>
      '次の内容を Cursor の mcp.json に統合してください。';

  @override
  String get settings_mcpServerCherryStudioHint =>
      'Cherry Studio の MCP サーバー設定で「JSON からインポート」に次の内容を貼り付けてください。timeout は秒単位で、アプリ内の承認待ちに十分な余裕があります。';

  @override
  String get settings_mcpServerPiHint =>
      '次の内容を Pi の ~/.pi/agent/mcp.json に統合してください。timeout は秒単位で、アプリ内の承認待ちに十分な余裕があります。';

  @override
  String get settings_mcpServerAntigravityHint =>
      '次の内容を Antigravity のグローバル設定 ~/.gemini/config/mcp_config.json に統合してください。同梱 CLI を介して stdio で接続するためトークンは不要で、timeoutSeconds にはアプリ内の承認待ちに十分な余裕があります。';

  @override
  String get settings_mcpServerClaudeDesktopHint =>
      '次の内容を Claude Desktop の設定に統合してください。同梱 CLI を介して stdio で接続します。';

  @override
  String get settings_fontScale => 'フォント サイズ';

  @override
  String get settings_fontScale_description => 'グローバルフォントスケールを調整します';

  @override
  String get settings_fontScale_previewSmall => '夕日と一匹のアヒルが一緒に飛ぶ';

  @override
  String get settings_fontScale_previewMedium => '秋の水が果てしない空と溶け合う';

  @override
  String get settings_fontScale_previewLarge => 'フォント サイズのプレビュー';

  @override
  String get settings_fontScale_reset => 'リセット';

  @override
  String get settings_fontScale_done => '完了';

  @override
  String get settings_generationLayout => '生成ページのレイアウト';

  @override
  String get settings_generationLayout_classic => 'クラシック';

  @override
  String get settings_generationLayout_classicDescription =>
      'パラメータは左側、プロンプトはプレビューの上';

  @override
  String get settings_generationLayout_webStyle => '公式サイト風';

  @override
  String get settings_generationLayout_webStyleDescription =>
      'プロンプトと設定を左端に固定、NovelAI 公式サイト風';

  @override
  String get settings_historyClickBehavior => '履歴クリックの動作';

  @override
  String get settings_historyClickBehavior_classic => 'クラシック';

  @override
  String get settings_historyClickBehavior_classicDescription =>
      '履歴画像をクリックして詳細を開きます';

  @override
  String get settings_historyClickBehavior_linked => 'プレビュー連動';

  @override
  String get settings_historyClickBehavior_linkedDescription =>
      'クリックで中央プレビューを切り替え、ダブルクリックまたは長押しで詳細を開き、左右キーで移動します';

  @override
  String get image_viewDetail => '詳細を表示';

  @override
  String get discordShare_action => 'Discord に共有';

  @override
  String get discordShare_title => 'Discord に共有';

  @override
  String get discordShare_subtitle => '画像を Aaalice コミュニティチャンネルに投稿します';

  @override
  String get discordShare_verifyTitle => 'Discord メンバーシップを確認';

  @override
  String get discordShare_verifyDescription =>
      '共有する前にブラウザで Discord にログインしてください。アプリが取得するのは公開プロフィールとサーバーのメンバー状態のみです。';

  @override
  String get discordShare_verifyButton => 'Discord で確認';

  @override
  String get discordShare_verifying => 'Discord の確認を待っています…';

  @override
  String get discordShare_verifyingHint => 'ブラウザで認証を完了してからアプリに戻ってください。';

  @override
  String get discordShare_joinRequired => '先に Aaalice Discord サーバーへ参加してください';

  @override
  String get discordShare_joinDescription =>
      'コミュニティチャンネルへ共有できるのはサーバーメンバーだけです。参加後、ここに戻って再確認してください。';

  @override
  String get discordShare_joinServer => 'Discord サーバーに参加';

  @override
  String get discordShare_retryVerification => '再確認';

  @override
  String discordShare_account(Object name) {
    return '$name として確認済み';
  }

  @override
  String get discordShare_disconnect => 'Discord の接続を解除';

  @override
  String get discordShare_channels => '送信先チャンネル';

  @override
  String get discordShare_selectChannel => 'チャンネルを1つ以上選択してください';

  @override
  String get discordShare_caption => '画像のコメント';

  @override
  String get discordShare_captionHint => '投稿タイトルのような短いコメント（任意）';

  @override
  String get discordShare_promptCategories => 'プロンプトの種類';

  @override
  String get discordShare_promptEditHint =>
      '送信前に最終テキストを編集できます。種類を切り替えると画像メタデータから再生成されます。';

  @override
  String get discordShare_promptContent => '送信するプロンプト';

  @override
  String get discordShare_noPromptMetadata =>
      '読み取れるプロンプトメタデータがありません。画像とコメントだけでも共有できます。';

  @override
  String get discordShare_categoryMain => 'メイン';

  @override
  String get discordShare_categoryCharacters => 'キャラクター';

  @override
  String get discordShare_categoryQuality => '品質タグ';

  @override
  String get discordShare_categoryFixed => '固定タグ';

  @override
  String get discordShare_keepMetadata => '画像メタデータを保持';

  @override
  String get discordShare_keepMetadataHint =>
      '既定ではオフです。オフの場合、PNG テキスト、EXIF、NovelAI のステルスメタデータを削除してからアップロードします。';

  @override
  String get discordShare_privacyHint =>
      'この内容は Discord にアップロードされます。プロンプトとコメントに個人情報がないか確認してください。';

  @override
  String get discordShare_send => 'Discord に送信';

  @override
  String get discordShare_sending => '送信中…';

  @override
  String get discordShare_success => 'Discord に共有しました';

  @override
  String get discordShare_partialSuccess =>
      '一部のチャンネルだけ送信できました。失敗したチャンネルを確認して再試行してください。';

  @override
  String discordShare_failed(Object error) {
    return 'Discord への共有に失敗しました：$error';
  }

  @override
  String get discordShare_errorNetwork =>
      'Discord 共有サービスに接続できません。ネットワークを確認して再試行してください。';

  @override
  String get discordShare_errorBrowser =>
      'ブラウザーを開けません。システムの既定のブラウザー設定を確認してください。';

  @override
  String get discordShare_errorTimeout =>
      'Discord の確認がタイムアウトしました。もう一度確認してください。';

  @override
  String get discordShare_errorRateLimited => '共有回数が多すぎます。しばらくしてから再試行してください。';

  @override
  String discordShare_errorRateLimitedRetry(int seconds) {
    return '共有回数が多すぎます。$seconds 秒後に再試行してください。';
  }

  @override
  String get discordShare_errorNoChannels => '現在利用できる Discord 共有チャンネルがありません。';

  @override
  String get discordShare_errorSession => 'Discord の確認が期限切れです。もう一度確認してください。';

  @override
  String get discordShare_errorRelay =>
      'Discord 共有サービスは一時的に利用できません。後でもう一度お試しください。';

  @override
  String get discordShare_errorImageRejected =>
      'Discord がこの画像を拒否しました。サイズまたは形式を確認してください。';

  @override
  String get discordShare_errorDelivery =>
      'Discord チャンネルへの送信に失敗しました。再試行してください。';

  @override
  String get settings_defaultImagesPath =>
      'デフォルト (Documents/NAI_Launcher/images/)';

  @override
  String settings_defaultVibePath(Object path) {
    return '$path (デフォルト)';
  }

  @override
  String get settings_defaultHivePath => 'デフォルト (%APPDATA%/NAI_Launcher/hive/)';

  @override
  String get settings_protectionMode => '保護モード';

  @override
  String get settings_protectionModeSubtitle =>
      '以下のオプションを通じて、ローカル資産、共有コピー、高コストの画像生成操作を保護します。オフにしても各設定値は保持されますが、機能は無効になります。';

  @override
  String get settings_protectionFeatures => '保護機能';

  @override
  String get settings_copyDragWatermarkTitle => 'コピーまたはドラッグ時に透かしを追加';

  @override
  String get settings_copyDragWatermarkSubtitle =>
      '保存済みの既定の透かしを使用します。透かしの追加ではメタデータは削除されません。削除するには、上の「コピーまたはドラッグするときにすべてのメタデータを削除します」を有効にしてください。';

  @override
  String get settings_stripMetadataTitle => 'コピーまたはドラッグするときにすべてのメタデータを削除します';

  @override
  String get settings_stripMetadataSubtitle =>
      'コピー、ドラッグ、MCP 画像の返却時に PNG テキストチャンク、EXIF、NAI のステガノグラフィック透かしを削除します。ローカルの元画像は変更せず、MCP は元の解像度を維持します。MCP が saved_path として返すギャラリーの元画像はそのままです。';

  @override
  String get settings_confirmDangerousActionsTitle => '危険な資産のアクションを再確認する';

  @override
  String get settings_confirmDangerousActionsSubtitle =>
      'ローカル アセットを削除、移動、またはバッチ移動すると、追加の保護の確認が表示されます。';

  @override
  String get settings_warnExternalImageSendTitle => '外部サービスに送信する前に確認してください';

  @override
  String get settings_warnExternalImageSendSubtitle =>
      'ローカル画像がアプリの境界を越えて LLM、NovelAI、ComfyUI、または同様のサービスに到達する前に確認してください。';

  @override
  String get settings_preventOverwriteTitle => 'エクスポート時に既存のファイルを上書きしないようにします';

  @override
  String get settings_preventOverwriteSubtitle =>
      '既存のアセットを誤って置き換えることを避けるために、重複するエクスポートまたはパッケージのパスに自動的に番号を付けます。';

  @override
  String get settings_warnHighAnlasCostTitle => 'Anlas コストが高いという警告';

  @override
  String settings_warnHighAnlasCostSubtitle(Object threshold) {
    return '単一リクエストの推定コストが $threshold Anlas に達したときに、生成前に確認を表示します。';
  }

  @override
  String get settings_highAnlasCostThresholdTitle => 'Anlas 警告しきい値';

  @override
  String get settings_setHighAnlasCostThresholdTitle => 'Anlas 警告しきい値を設定';

  @override
  String get settings_threshold => 'しきい値';

  @override
  String get settings_highAnlasCostThresholdHelper =>
      '1 回の生成にかかる推定コストがこの値以上になった場合に確認を表示します。';

  @override
  String get settings_generationFrequencySection => '画像生成の頻度';

  @override
  String get settings_limitGenerationIntervalTitle => '画像生成の頻度を制限';

  @override
  String get settings_limitGenerationIntervalSubtitle =>
      '前の生成が終わってから次の生成を始めるまで、設定した秒数以上あけます。手動のクリック、バッチ、自動再試行、キュー、エージェント、Krita、NovelAI の一括拡大に適用され、保護モードのオン・オフには影響されません。1 枚だけのアップスケール、ディレクターツール、Vibe エンコードは対象外です。';

  @override
  String get settings_generationIntervalTitle => '画像生成の間隔';

  @override
  String settings_generationIntervalValue(Object min, Object max) {
    return 'ランダム $min～$max 秒';
  }

  @override
  String get settings_setGenerationIntervalTitle => '画像生成の間隔を設定';

  @override
  String get settings_generationIntervalHelper =>
      '1～3600 秒で設定できます。前の生成が終わった時点から計測します。待ち時間は毎回ランダムに最大 2 割長くなります。';

  @override
  String get settings_selectLocalOnnxTaggerFolder =>
      'ONNX タガー モデル フォルダーを選択してください';

  @override
  String get settings_localOnnxTaggerFolderSaved =>
      'ONNX タガー モデル フォルダーが保存されました';

  @override
  String get settings_localOnnxTaggerFolder => 'ローカル ONNX タガー モデル';

  @override
  String get settings_notConfigured => '未構成';

  @override
  String get settings_confirmExternalSendTitle => '保護モード: 外部送信の確認';

  @override
  String settings_confirmExternalSendContent(Object count, Object target) {
    return '$count 枚のローカル画像を $target に送信しようとしています。画像データはローカル アプリの外部に送信されます。これが想定どおりであることを確認してください。';
  }

  @override
  String get settings_confirmExternalSend => '送信';

  @override
  String get settings_highAnlasCostTitle => '保護モード: 高 Anlas コスト';

  @override
  String settings_highAnlasCostContent(Object cost, Object threshold) {
    return 'このリクエストには $cost Anlas の費用がかかると推定されており、$threshold Anlas の警告しきい値に達するか超えています。生成を継続しますか?';
  }

  @override
  String settings_highAnlasCostUnverifiedContent(
    Object cost,
    Object threshold,
  ) {
    return 'サブスクリプションの状態をまだ確認できていません。Opus の無料枠を使い切っている場合、このリクエストには最大 $cost Anlas かかり、$threshold Anlas の警告しきい値に達するか超えています。生成を継続しますか?';
  }

  @override
  String get settings_continueGeneration => '生成を続行';

  @override
  String get settings_comfyUiEnable => 'ComfyUI 統合を有効にする';

  @override
  String get settings_comfyUiDisabledSubtitle =>
      '無効にすると、ローカル拡大およびその他の ComfyUI 機能が非表示になります';

  @override
  String get settings_comfyUiServerUrl => 'サーバー URL';

  @override
  String get settings_comfyUiConnectionSuccess => '接続に成功しました';

  @override
  String get settings_comfyUiConnectionSuccessFull => 'ComfyUI への接続に成功しました';

  @override
  String settings_comfyUiConnectionFailed(Object error) {
    return '接続に失敗しました: $error';
  }

  @override
  String get settings_comfyUiConnected => '接続されました';

  @override
  String get settings_comfyUiDisconnect => '切断';

  @override
  String get settings_comfyUiWorkflowManagement => 'ワークフロー管理';

  @override
  String get settings_comfyUiBuiltinWorkflows => '組み込みワークフロー';

  @override
  String get settings_comfyUiCustomWorkflows => 'カスタム ワークフロー';

  @override
  String get settings_comfyUiNoCustomWorkflows =>
      'カスタム ワークフローはまだありません。 「インポート」をクリックして ComfyUI ワークフローを追加します。';

  @override
  String settings_comfyUiSlotCount(Object count) {
    return '$count スロット';
  }

  @override
  String get settings_comfyUiBuiltin => '内蔵';

  @override
  String get settings_comfyUiDeleteWorkflowTitle => 'ワークフローの削除';

  @override
  String settings_comfyUiDeleteWorkflowContent(Object name) {
    return 'ワークフロー「$name」を削除しますか?これを元に戻すことはできません。';
  }

  @override
  String settings_comfyUiDeleted(Object name) {
    return '削除されました: $name';
  }

  @override
  String get settings_comfyUiNoResponse => 'サーバーが応答しませんでした';

  @override
  String get settings_comfyUiStatusDisconnected => '切断されました';

  @override
  String get settings_comfyUiStatusConnecting => '接続中...';

  @override
  String get settings_comfyUiStatusConnected => '接続されました';

  @override
  String get settings_comfyUiStatusError => '接続エラー';

  @override
  String get settings_comfyUiCategoryEnhance => '品質向上/拡大';

  @override
  String get settings_comfyUiCategoryImg2Img => 'Image2Image';

  @override
  String get settings_comfyUiCategoryInpaint => 'インペイント';

  @override
  String get settings_comfyUiCategoryTxt2Img => 'テキストから画像へ';

  @override
  String get settings_comfyUiCategoryCustom => 'カスタム';

  @override
  String get comfyWorkflow_seedvr2UpscaleName => 'SeedVR2 拡大';

  @override
  String get comfyWorkflow_seedvr2UpscaleDescription =>
      'SeedVR2 AI モデルで拡大します。高品質な結果を生成します。';

  @override
  String get comfyWorkflow_seedvr2LegacyUpscaleName => 'SeedVR2 互換ノード拡大';

  @override
  String get comfyWorkflow_seedvr2LegacyUpscaleDescription =>
      'インストール済みの SeedVR2VideoUpscaler カスタムノードで拡大します。';

  @override
  String get comfyWorkflow_seedvr2TiledUpscaleName => 'SeedVR2 タイル拡大';

  @override
  String get comfyWorkflow_seedvr2TiledUpscaleDescription =>
      '大きな画像の VRAM 負荷を軽減するため、タイル状の拡大に SeedVR2TilingUpscaler を使用します。';

  @override
  String get comfyWorkflow_modelUpscaleName => 'ComfyUI 標準拡大モデル';

  @override
  String get comfyWorkflow_modelUpscaleDescription =>
      'ComfyUI UpscaleModelLoader で標準の拡大モデルをロードし、Lanczos で最終スケールを修正します。';

  @override
  String get comfyWorkflow_rtxUpscaleName => 'RTX 拡大';

  @override
  String get comfyWorkflow_rtxUpscaleDescription =>
      'ローカル拡大には Nvidia RTX ビデオ超解像度ノードを使用します。';

  @override
  String get comfyWorkflowSlot_inputImage => '入力画像';

  @override
  String get comfyWorkflowSlot_targetShortSide => 'ターゲット短辺';

  @override
  String get comfyWorkflowSlot_targetLongSide => 'ターゲット長辺';

  @override
  String get comfyWorkflowSlot_upscaleModel => '拡大モデル';

  @override
  String get comfyWorkflowSlot_randomSeed => 'ランダムシード';

  @override
  String get comfyWorkflowSlot_outputImage => '出力画像';

  @override
  String get comfyWorkflowSlot_tileWidth => 'タイルの幅';

  @override
  String get comfyWorkflowSlot_tileHeight => 'タイルの高さ';

  @override
  String get comfyWorkflowSlot_tileUpscaleResolution => 'タイル拡大解像度';

  @override
  String get comfyWorkflowSlot_targetWidth => 'ターゲット幅';

  @override
  String get comfyWorkflowSlot_targetHeight => '目標高さ';

  @override
  String get comfyWorkflowSlot_scale => 'スケール';

  @override
  String get comfyWorkflow_parameters => 'パラメータ';

  @override
  String get comfyWorkflow_selectImage => 'クリックして画像を選択してください';

  @override
  String comfyWorkflow_pickImageFailed(Object error) {
    return '画像の選択に失敗しました: $error';
  }

  @override
  String get comfyWorkflow_useResult => '結果を使用';

  @override
  String get comfyWorkflow_execute => '実行';

  @override
  String get comfyWorkflow_uploadingImage => '画像をアップロードしています...';

  @override
  String get comfyWorkflow_queued => 'キューに入れられました...';

  @override
  String comfyWorkflow_runningSteps(Object current, Object total) {
    return '$current/$total を処理しています';
  }

  @override
  String get comfyWorkflow_processing => '処理中...';

  @override
  String get comfyWorkflow_complete => '完了';

  @override
  String comfyWorkflow_imageCount(Object count) {
    return '$count 画像';
  }

  @override
  String get promptAssistant_defaultOptimizeRuleName => 'デフォルトの最適化ルール';

  @override
  String get promptAssistant_defaultOptimizeRuleContent =>
      'あなたはプロンプト最適化アシスタントです。ユーザーの意図を保持し、実用的な視覚的な詳細を追加し、カンマで区切られた単一のプロンプト行を出力します。';

  @override
  String get promptAssistant_defaultTranslateRuleName => 'デフォルトの翻訳ルール';

  @override
  String get promptAssistant_defaultTranslateRuleContent =>
      'あなたは翻訳アシスタントです。ソース言語を検出し、中国語と英語を自動的に翻訳し、説明なしで翻訳のみを返します。';

  @override
  String get promptAssistant_defaultReverseRuleName => 'デフォルトのリバースプロンプトルール';

  @override
  String get promptAssistant_defaultReverseRuleContent =>
      'あなたは画像のリバースプロンプトアシスタントです。画像と任意のタガー結果に基づいて、NovelAI に適した英語のカンマ区切りプロンプトを出力します。主題、キャラクター、スタイル、服装、アクション、構図、照明、背景を保持します。説明は不要です。';

  @override
  String get promptAssistant_defaultCharacterReplaceRuleName =>
      'デフォルトのキャラクター置換ルール';

  @override
  String get promptAssistant_defaultCharacterReplaceRuleContent =>
      'あなたはキャラクター置換アシスタントです。アクション、構成、背景、スタイル、カメラ、および品質タグを保持しながら、入力プロンプト内の元のキャラクターのアイデンティティ、髪型、衣装、外観をターゲット キャラクターに置き換えます。置換された単一行プロンプトのみを出力します。';

  @override
  String get promptAssistant_defaultCustomRuleName => 'デフォルトのカスタム ルール';

  @override
  String get promptAssistant_defaultCustomRuleContent =>
      'あなたはプロンプト書き換えアシスタントです。現在のプロンプト、ユーザー要求、およびオプションの参照イメージに従ってプロンプトを変更します。直接使用できる最後の 1 行プロンプトのみを説明なしで出力します。';

  @override
  String get localGallery_dateFilterButton => '日付フィルター';

  @override
  String get cacheStats_title => 'キャッシュ統計';

  @override
  String cacheStats_autoRefreshUpdated(Object time) {
    return '自動更新 · 最終更新日: $time';
  }

  @override
  String cacheStats_secondsAgo(Object seconds) {
    return '$seconds 秒前';
  }

  @override
  String get cacheStats_refreshNow => '今すぐ更新';

  @override
  String get cacheStats_refreshed => '更新されました';

  @override
  String get cacheStats_resetStats => '統計をリセット';

  @override
  String get cacheStats_statsReset => '統計をリセットしました';

  @override
  String get cacheStats_l1Memory => 'L1 メモリ キャッシュ';

  @override
  String get cacheStats_l2Hive => 'L2 Hive キャッシュ';

  @override
  String get cacheStats_l3Sqlite => 'L3 SQLite データベース';

  @override
  String cacheStats_recordCount(Object count) {
    return '$count レコード';
  }

  @override
  String cacheStats_databaseValue(Object imageCount, Object metadataCount) {
    return '$imageCount 画像 · $metadataCount メタデータ行';
  }

  @override
  String get galleryCache_rescanTitle => 'ギャラリーを再スキャン';

  @override
  String get galleryCache_rescanContent =>
      'これにより、次のことが行われます。\n\n1. データの整合性をチェックし、不足しているファイルにマークを付ける\n2. 新しいファイルと変更されたファイルをスキャンします\n3. 失敗したレコードを含め、以前に失敗したメタデータ抽出を再試行します。\n\nこれにより、既存のデータが消去されたり、画像ファイルが削除されたりすることはありません。';

  @override
  String get galleryCache_startScan => 'スキャンの開始';

  @override
  String get galleryCache_scanAlreadyRunning =>
      'スキャン タスクはすでに実行中です。完了するまでお待ちください。';

  @override
  String get galleryCache_preparing => '準備中...';

  @override
  String get galleryCache_noGalleryFolder => 'ギャラリーフォルダーが設定されていません';

  @override
  String get galleryCache_galleryFolderMissing => 'ギャラリー フォルダーが存在しません';

  @override
  String galleryCache_scanningPhase(Object processed, Object total) {
    return '$processed/$total をスキャンしています...';
  }

  @override
  String get galleryCache_scanComplete => 'スキャンが完了しました';

  @override
  String galleryCache_scanFailed(Object error) {
    return 'スキャンに失敗しました: $error';
  }

  @override
  String get galleryCache_rescan => '再スキャン';

  @override
  String get galleryCache_rescanSubtitle =>
      'データの整合性をチェックし、欠落しているファイルを見つけて、メタデータを抽出します';

  @override
  String get galleryCache_scanning => 'スキャン中...';

  @override
  String get galleryCache_scanAction => 'スキャン';

  @override
  String get workflowImport_title => 'ComfyUI ワークフローのインポート';

  @override
  String workflowImport_step(Object current, Object title) {
    return 'ステップ $current/4: $title';
  }

  @override
  String get workflowImport_stepFile => 'ワークフロー ファイルの選択';

  @override
  String get workflowImport_stepInfo => 'ワークフロー情報';

  @override
  String get workflowImport_stepSlots => 'スロット構成の確認';

  @override
  String get workflowImport_stepDone => 'インポート完了';

  @override
  String get workflowImport_previous => '前へ';

  @override
  String get workflowImport_next => '次へ';

  @override
  String get workflowImport_finish => 'インポートを完了する';

  @override
  String get workflowImport_defaultName => 'カスタム ワークフロー';

  @override
  String get workflowImport_fileInstructions =>
      'ComfyUI からエクスポートされた workflow_api.json ファイルを選択します。\n\nComfyUI でメニューを開き、[エクスポート (API 形式)] を選択してこのファイルを取得します。';

  @override
  String workflowImport_nodeCount(Object count) {
    return '$count ノード';
  }

  @override
  String get workflowImport_reselect => 'クリックして別のファイルを選択してください';

  @override
  String get workflowImport_selectWorkflowApi =>
      'クリックして workflow_api.json を選択します';

  @override
  String get workflowImport_invalidTopLevel =>
      '無効なファイル形式: 最上位は JSON オブジェクトである必要があります';

  @override
  String get workflowImport_noComfyNodes =>
      'ComfyUI ノードが検出されませんでした。これが API 形式のエクスポートであることを確認してください。';

  @override
  String workflowImport_readFailed(Object error) {
    return 'ファイルの読み取りに失敗しました: $error';
  }

  @override
  String get workflowImport_analysisResult => '自動解析結果';

  @override
  String get workflowImport_inputImageNodes => '入力画像ノード';

  @override
  String get workflowImport_adjustableParams => '調整可能なパラメータ';

  @override
  String get workflowImport_outputNodes => '出力ノード';

  @override
  String get workflowImport_totalNodes => '合計ノード数';

  @override
  String workflowImport_countUnit(Object count) {
    return '$count';
  }

  @override
  String get workflowImport_workflowName => 'ワークフロー名 *';

  @override
  String get workflowImport_description => '説明';

  @override
  String get workflowImport_category => 'カテゴリ';

  @override
  String get workflowImport_slotsHint =>
      'UI で公開するスロットを選択します。通常、入力スロットと出力スロットは有効のままにしておく必要があります。ユーザーが調整する必要のないパラメータは無効にすることができます。';

  @override
  String get workflowImport_inputSection => '入力';

  @override
  String get workflowImport_outputSection => '出力';

  @override
  String get workflowImport_parameterSection => 'パラメータ';

  @override
  String get workflowImport_noSlotsWarning =>
      '使用可能なスロットが検出されませんでした。このワークフローは正しく統合されない可能性があります。\nワークフローに LoadImage ノードと SaveImage/SaveImageWebsocket ノードが含まれていることを確認してください。';

  @override
  String workflowImport_nodeRef(Object node) {
    return 'ノード $node';
  }

  @override
  String get workflowImport_confirmTitle => 'このワークフローをインポートしようとしています';

  @override
  String get workflowImport_name => '名前';

  @override
  String get workflowImport_inputSlots => '入力スロット';

  @override
  String get workflowImport_parameterSlots => 'パラメータスロット';

  @override
  String get workflowImport_outputSlots => '出力スロット';

  @override
  String get workflowImport_afterImportHint =>
      'インポート後、生成画面のComfyUIワークフロー一覧から利用可能になります。';

  @override
  String workflowImport_success(Object name) {
    return 'ワークフロー「$name」がインポートされました';
  }

  @override
  String get shortcut_settings_help => 'ショートカットのヘルプを表示';

  @override
  String get shortcut_settings_show_in_menus => 'メニューに表示';

  @override
  String shortcut_settings_defaultShortcut(Object shortcut) {
    return 'デフォルト: $shortcut';
  }

  @override
  String get shortcut_settings_unassigned => '未設定';

  @override
  String get shortcut_settings_no_matches => '一致するショートカットが見つかりません';

  @override
  String get shortcut_settings_reset_all_title => 'すべてのショートカットをリセット';

  @override
  String get shortcut_settings_reset_all_confirm =>
      'すべてのショートカットをデフォルト設定にリセットしますか?これを元に戻すことはできません。';

  @override
  String get shortcut_settings_reset_to_default => 'デフォルトにリセット';

  @override
  String get toast_previewUpdated => 'プレビュー画像が更新されました';

  @override
  String toast_styleReferenceLimit(Object max) {
    return '絵柄参照が上限に達しました ($max 画像)';
  }

  @override
  String get toast_noValidPromptFound => '有効なプロンプトが見つかりません';

  @override
  String toast_addedToQueue(Object prompt) {
    return 'キューに追加されました: $prompt';
  }

  @override
  String get toast_noValidMaskIgnored => '有効なマスクが検出されませんでした。保存結果は無視されました。';

  @override
  String get toast_kritaBusy => 'Krita Bridge が生成されています。現在のタスクが完了するまで待ちます。';

  @override
  String get toast_kritaNotConnected =>
      'Krita が接続されていません。設定でブリッジを有効にし、最初にプラグインを接続します。';

  @override
  String get toast_sentToKrita => '画像が Krita に送信されました';

  @override
  String get toast_kritaUnsupportedImageFormat =>
      'この画像形式は Krita に送信できません。一般的な画像形式を使用します。';

  @override
  String toast_deletedNamed(Object name) {
    return '削除されました: $name';
  }

  @override
  String get toast_vibeParamSaveReencodeFailed =>
      'Vibe の再エンコードに失敗したため、パラメーターを保存できませんでした';

  @override
  String get toast_exportSuccess => 'エクスポートが成功しました';

  @override
  String toast_exportFailed(Object error) {
    return 'エクスポートに失敗しました: $error';
  }

  @override
  String get toast_selectVibeToExport => '先にエクスポートする Vibe を選択してください';

  @override
  String get toast_embedPngSingleVibeOnly =>
      'PNG への埋め込みでは、1 つの Vibe のエクスポートのみがサポートされます';

  @override
  String get toast_selectPngCarrier => 'エクスポートする PNG キャリア画像を選択してください';

  @override
  String get toast_renameSuccess => '名前が正常に変更されました';

  @override
  String get toast_paramsSaved => 'パラメータが保存されました';

  @override
  String get toast_paramsSaveFailed => 'パラメータの保存に失敗しました';

  @override
  String get toast_contentCannotBeEmpty => 'コンテンツを空にすることはできません';

  @override
  String get toast_addedToLibrary => 'ライブラリに追加されました';

  @override
  String toast_addFailed(Object error) {
    return '追加に失敗しました: $error';
  }

  @override
  String get toast_libraryNotLoaded => 'ライブラリがロードされていません';

  @override
  String get toast_noValidTagContent => '有効なタグの内容がありません';

  @override
  String get toast_allTagsAlreadyExist => 'すべてのタグはすでにライブラリに存在します';

  @override
  String get toast_noAddableTags => 'タグは追加できません';

  @override
  String toast_addedTagsSkippedDuplicates(Object added, Object skipped) {
    return '$added タグを追加し、$skipped 重複タグをスキップしました';
  }

  @override
  String get toast_favorited => 'お気に入りに登録しました';

  @override
  String get toast_unfavorited => 'お気に入りから削除しました';

  @override
  String toast_favoriteUpdateFailed(Object error) {
    return 'お気に入りの状態を更新できませんでした: $error';
  }

  @override
  String toast_packFailedWithError(Object error) {
    return 'パックに失敗しました: $error';
  }

  @override
  String get toast_saveDirNotSet => '保存ディレクトリが設定されていません';

  @override
  String toast_savedTo(Object path) {
    return '$path に保存されました';
  }

  @override
  String get toast_tagAlreadyExists => 'タグはすでに存在します';

  @override
  String get toast_nameRequired => '名前を入力してください';

  @override
  String get toast_savedToVibeLibrary => 'バイブライブラリに保存しました';

  @override
  String get toast_saveBundleFailed => 'バンドルの保存に失敗しました';

  @override
  String get toast_saveEntryFailed => 'エントリの保存に失敗しました';

  @override
  String get toast_presetNameRequired => 'プリセット名を入力してください';

  @override
  String get toast_selectPresetContent => '保存する項目を少なくとも 1 つ選択してください';

  @override
  String get toast_presetSaved => 'プリセットは正常に保存されました';

  @override
  String get toast_imagePromptCopied => 'プロンプトがコピーされました';

  @override
  String get toast_imageHasNoPrompt => 'この画像にはプロンプトがありません';

  @override
  String get toast_imageHasNoMetadata => 'この画像にはメタデータがありません';

  @override
  String get toast_imageDataUnavailable => '画像データが利用できないため、コピーできません';

  @override
  String get toast_vibeDataCopied => 'Vibe データをコピーしました';

  @override
  String get toast_tagCopied => 'タグがコピーされました';

  @override
  String get toast_characterPromptCopied => 'キャラクタープロンプトをコピーしました';

  @override
  String toast_copiedTitle(Object title) {
    return '$title がコピーされました';
  }

  @override
  String toast_replacedVibesCount(Object count, Object name) {
    return '$count 件の Vibe を置換しました: $name';
  }

  @override
  String toast_sentVibesCount(Object count, Object name) {
    return '$count 件の Vibe を生成に送信しました: $name';
  }

  @override
  String toast_replacedVibe(Object name) {
    return '$name に置き換えました';
  }

  @override
  String toast_sentVibeToGeneration(Object name) {
    return '生成に送信しました: $name';
  }

  @override
  String get toast_unreadableDroppedImageSource =>
      'ドロップ ソースは読み取り可能な画像ファイルまたは画像 URL を提供しませんでした';

  @override
  String toast_appendedStyleReferences(Object count) {
    return '$count 件の絵柄参照を追加しました';
  }

  @override
  String get toast_appendedPreencodedVibe => '1 つの絵柄参照を追加 (事前にエンコード済みのバイブを再利用)';

  @override
  String get toast_addedPreencodedVibe =>
      '絵柄参照を追加しました (事前にエンコード済みのバイブを再利用し、2 Anlas を節約)';

  @override
  String toast_vibesMissingEncoding(Object count) {
    return '$count 件の Vibe にはエンコード済みデータがないため保存できません';
  }

  @override
  String toast_savedBundle(Object count) {
    return 'バンドルを保存しました ($count 件の Vibe)';
  }

  @override
  String toast_extractMetadataFailed(Object error) {
    return 'メタデータの抽出に失敗しました: $error';
  }

  @override
  String toast_extractPromptFailed(Object error) {
    return 'プロンプトを抽出できませんでした: $error';
  }

  @override
  String get toast_smartDecomposeSent => 'スマートに分解して送信';

  @override
  String get toast_addedToFixedTags => '固定タグに追加しました';

  @override
  String get toast_renameNameRequired => '名前は必須です';

  @override
  String get toast_renameNameConflict => '名前はすでに存在します。別の名前を使用してください。';

  @override
  String get toast_renameEntryNotFound => 'エントリはもう存在しないため、削除された可能性があります';

  @override
  String get toast_renameFilePathMissing => 'このエントリにはファイル パスがないため、名前を変更できません';

  @override
  String get toast_renameFileFailed => 'ファイル名の変更に失敗しました。後でもう一度試してください。';

  @override
  String get toast_renameFailed => '名前の変更に失敗しました。後でもう一度試してください。';

  @override
  String toast_processImageFailed(Object error) {
    return '画像の処理に失敗しました: $error';
  }

  @override
  String get toast_savePreviewFailed => 'プレビュー画像の保存に失敗しました';

  @override
  String get common_justNow => 'たった今';

  @override
  String common_minutesAgo(Object minutes) {
    return '$minutes 分前';
  }

  @override
  String common_hoursAgo(Object hours) {
    return '$hours 時間前';
  }

  @override
  String get common_saving => '保存中...';

  @override
  String get common_pleaseWait => 'お待ちください';

  @override
  String get common_change => '変更';

  @override
  String get common_expand => '展開する';

  @override
  String get common_collapse => '折りたたむ';

  @override
  String get vibeLibrary_emptySearchTitle => '一致する Vibe がありません';

  @override
  String get vibeLibrary_emptySearchSubtitle => '別のキーワードを試してください';

  @override
  String get vibeLibrary_emptyFavoritesTitle => 'お気に入りの Vibe はまだありません';

  @override
  String get vibeLibrary_emptyFavoritesSubtitle =>
      'ハートのアイコンをクリックして Vibe をお気に入りに追加します';

  @override
  String get vibeLibrary_emptyCategoryTitle => 'このカテゴリには Vibe がありません';

  @override
  String get vibeLibrary_emptyCategorySubtitle =>
      'すべてのエントリを表示するには「すべての Vibe」に切り替えてください';

  @override
  String get vibeLibrary_emptyNoMatchesTitle => '一致する結果はありません';

  @override
  String get vibeLibrary_emptySaveFromGenerationHint =>
      'ファイルからインポートするか、生成ページから Vibe を保存できます';

  @override
  String get vibe_nameRequired => '名前は必須です';

  @override
  String get vibe_import_namingTitle => 'Vibe に名前を付ける';

  @override
  String get vibe_import_nameConflictOverwrite => 'この名前はすでに存在するため上書きされます';

  @override
  String get vibe_previewLoadFailed => 'プレビューのロードに失敗しました';

  @override
  String get vibe_import_applyToRemainingFiles => '残りのすべてのファイルに適用します';

  @override
  String get vibe_import_applyNamingToRemainingFiles => '残りのファイルにはこの命名規則を使用します';

  @override
  String get vibe_encodeImageTitle => '画像を Vibe としてエンコード';

  @override
  String get vibe_imagePreview => '画像プレビュー';

  @override
  String get vibe_encodeStartButton => 'エンコードの開始';

  @override
  String get vibe_encodeImageInProgress => '画像をエンコード中...';

  @override
  String vibe_encodeErrorImage(Object fileName) {
    return '画像: $fileName';
  }

  @override
  String vibe_encodeErrorMessage(Object error) {
    return 'エラー: $error';
  }

  @override
  String get vibe_encodeSkipImage => 'この画像をスキップ';

  @override
  String get detail_sendToImg2Img => 'Image2Image に送信';

  @override
  String get detail_sendToReversePrompt => '逆プロンプトに送信';

  @override
  String get detail_loadingImage => '画像を読み込み中...';

  @override
  String get detail_imageLoadFailed => '画像のロードに失敗しました';

  @override
  String get detail_lockZoom => 'ズームを固定';

  @override
  String get detail_unlockZoom => 'ズーム固定を解除';

  @override
  String get detail_noImage => '画像がありません';

  @override
  String get detail_parsingMetadata => 'メタデータを解析しています...';

  @override
  String get detail_noMetadata => 'この画像にはメタデータがありません';

  @override
  String get detail_metadata => 'メタデータ';

  @override
  String get detail_imageDetails => '画像の詳細';

  @override
  String get detail_basicInfo => '基本情報';

  @override
  String get detail_fileName => 'ファイル名';

  @override
  String get detail_modifiedTime => '更新日時';

  @override
  String get detail_fileSize => 'ファイルサイズ';

  @override
  String get detail_noContent => '(コンテンツなし)';

  @override
  String get detail_savePreset => 'プリセットの保存';

  @override
  String detail_copyLabel(Object label) {
    return '$label をコピーします';
  }

  @override
  String get detail_copyPromptTitle => 'ポジティブプロンプトをコピー';

  @override
  String get detail_copyPromptDescription =>
      'コピーするプロンプトのカテゴリを選択してください。固定タグには非公開文字列や個人用マーカーが含まれる場合があります。共有前に確認してください。';

  @override
  String get detail_promptCategoryMain => '主体プロンプト';

  @override
  String get detail_promptCategoryMainHint => '主体、シーン、一般的な説明';

  @override
  String get detail_promptCategoryCharacters => 'キャラクタープロンプト';

  @override
  String get detail_promptCategoryCharactersHint => '各キャラクターに割り当てられたプロンプト';

  @override
  String get detail_promptCategoryQuality => '品質タグ';

  @override
  String get detail_promptCategoryQualityHint => '公式品質プリセットと透明背景の自動タグ';

  @override
  String get detail_promptCategoryFixed => '固定タグ';

  @override
  String get detail_promptCategoryFixedHint => '非公開内容を含む可能性がある固定の接頭・接尾タグ';

  @override
  String get detail_promptCategoryUnavailable => 'このカテゴリは画像に記録されていません';

  @override
  String get detail_copyPromptDefaultHint =>
      '主体とキャラクターは既定で選択され、品質タグと固定タグは除外されます。';

  @override
  String get detail_copyCharacterPrompt => 'キャラクタープロンプトをコピー';

  @override
  String get detail_copyAllVibeData => 'すべての Vibe データをコピーします';

  @override
  String get detail_saveToVibeLibrary => 'バイブライブラリに保存';

  @override
  String get detail_collapseThumbnails => 'サムネイルを折りたたむ';

  @override
  String get detail_expandThumbnails => 'サムネイルを展開';

  @override
  String get pagination_firstPage => '最初のページ';

  @override
  String get pagination_previousPage => '前のページ';

  @override
  String get pagination_nextPage => '次のページ';

  @override
  String get pagination_lastPage => '最後のページ';

  @override
  String get pagination_jumpToPage => 'ページへジャンプ';

  @override
  String get pagination_jump => 'ジャンプ';

  @override
  String get pagination_itemsPerPage => 'ページごと';

  @override
  String get pagination_itemUnit => 'アイテム';

  @override
  String get comfyImport_detectedTitle => 'ComfyUI の複数キャラクタープロンプトを検出しました';

  @override
  String comfyImport_characterList(Object count) {
    return 'キャラクター一覧 ($count)';
  }

  @override
  String get comfyImport_usePositionInfo => '位置情報を利用する';

  @override
  String get comfyImport_usePositionInfoSubtitle =>
      'ComfyUI の領域を NAI のキャラクター位置にマップします';

  @override
  String comfyImport_convertCharacters(Object count) {
    return '$count 件のキャラクターを変換';
  }

  @override
  String get comfyImport_syntaxCouple => 'COUPLE 構文';

  @override
  String get comfyImport_syntaxAndMask => 'AND+MASK 構文';

  @override
  String get comfyImport_syntaxPipe => 'パイプ形式';

  @override
  String get comfyImport_syntaxUnknown => '不明な構文です';

  @override
  String get comfyImport_globalPrompt => 'グローバル プロンプト';

  @override
  String get danbooruPreview_noTagData => 'タグ データがありません';

  @override
  String get danbooruPreview_noPoolData => 'プール データがありません';

  @override
  String danbooruPreview_postCount(Object count) {
    return '$count 件の投稿';
  }

  @override
  String get checkForUpdate => 'アップデートを確認してください';

  @override
  String get neverChecked => 'チェックされていません';

  @override
  String lastCheckedAt(Object time) {
    return '最終チェック日: $time';
  }

  @override
  String get includePrereleaseUpdates => 'プレリリース バージョンを含む';

  @override
  String get includePrereleaseUpdatesDescription =>
      '更新をチェックするときにベータ/アルファ バージョンを含めます';

  @override
  String get updateAvailable => 'アップデートが利用可能です';

  @override
  String get updateChecking => 'アップデートをチェックしています...';

  @override
  String get updateDownloading => 'アップデートをダウンロードしています...';

  @override
  String get updateInstalling => 'インストーラーを起動しています...';

  @override
  String get updateUpToDate => 'すでに最新です';

  @override
  String get updateError => '更新の確認に失敗しました';

  @override
  String get updateErrorNetwork =>
      '更新サーバーに接続できません。ネットワークまたはプロキシ設定を確認して、もう一度お試しください。';

  @override
  String get updateErrorServerBusy => '更新サーバーが混み合っています。しばらくしてからもう一度お試しください。';

  @override
  String get updateErrorReleaseNotReady =>
      '最新バージョンのリリースファイルはまだ準備中です。しばらくしてからもう一度お試しください。';

  @override
  String get updateErrorServiceUnavailable =>
      '更新サーバーは一時的に利用できません。しばらくしてからもう一度お試しください。';

  @override
  String get updateErrorInvalidMetadata =>
      '更新情報を検証できませんでした。後でもう一度試すか、Release ページからダウンロードしてください。';

  @override
  String get updateErrorUnknown => '現在アップデートを確認できません。しばらくしてからもう一度お試しください。';

  @override
  String get updateInstallErrorPackageNotFound =>
      '自動インストールできる更新パッケージが見つかりません。Release ページから手動でダウンロードしてください。';

  @override
  String get updateInstallErrorIncompleteMetadata =>
      '更新パッケージに検証情報がないため、安全にインストールできません。Release ページから手動でダウンロードしてください。';

  @override
  String get updateInstallErrorDiskFull =>
      'ディスクの空き容量が不足しているため、更新パッケージを保存できません。空き容量を確保してから、もう一度お試しください。';

  @override
  String get updateInstallErrorFileSystem =>
      '更新パッケージを書き込めませんでした。ディスクを確認して、もう一度お試しください。';

  @override
  String get updateInstallErrorVerificationFailed =>
      '更新パッケージの検証に失敗しました。もう一度ダウンロードしてください。';

  @override
  String get updateInstallErrorResumeRejected =>
      'サーバーがダウンロードの再開要求を拒否しました。しばらくしてからもう一度お試しください。';

  @override
  String get updateInstallErrorEmptyResponse =>
      '更新サーバーから空の応答が返されました。しばらくしてからもう一度お試しください。';

  @override
  String get updateInstallErrorDownloadFailed =>
      '更新パッケージのダウンロードに失敗しました。しばらくしてからもう一度お試しください。';

  @override
  String get updateInstallErrorPackageMissing =>
      '更新パッケージは削除されています。もう一度ダウンロードしてください。';

  @override
  String get updateInstallErrorPackageCorrupted =>
      '更新パッケージが破損しています。もう一度ダウンロードしてください。';

  @override
  String get updateInstallErrorInvalidAndroidPackage =>
      'Android 更新パッケージの形式が正しくありません。Release ページから手動でダウンロードしてください。';

  @override
  String get updateInstallErrorAndroidInstaller =>
      'Android のシステムインストーラーを開けませんでした。もう一度お試しください。';

  @override
  String get updateInstallErrorUpdaterLaunchFailed =>
      '更新プログラムを起動できませんでした。現在のバージョンは変更されていません。もう一度試すか、新しいバージョンを手動でダウンロードしてください。';

  @override
  String get updateInstallErrorUpdaterNotStarted =>
      '更新プログラムが起動しませんでした。現在のバージョンは変更されていません。新しいバージョンを手動でダウンロードして更新してください。';

  @override
  String get updateInstallErrorInstallFailed =>
      '前回の更新はインストールされませんでした。もう一度試すか、新しいバージョンを手動でダウンロードしてインストールしてください。';

  @override
  String get updateInstallErrorInterrupted =>
      '前回の更新のインストールが完了しませんでした。もう一度試すか、新しいバージョンを手動でダウンロードしてインストールしてください。';

  @override
  String get updateInstallErrorUnknown => '更新を完了できませんでした。しばらくしてからもう一度お試しください。';

  @override
  String updateInstallLogPath(Object path) {
    return 'ログ: $path';
  }

  @override
  String get currentVersion => '現在のバージョン';

  @override
  String get latestVersion => '最新バージョン';

  @override
  String get releaseNotes => 'リリースノート';

  @override
  String get viewReleasePage => 'Release を表示';

  @override
  String get updatePortableManualHint =>
      'このビルドはアプリ内更新に対応していません。Release ページから新しいバージョンを手動でダウンロードしてください。';

  @override
  String updateDownloadingProgress(Object percent) {
    return '更新パッケージをダウンロードしています: $percent%';
  }

  @override
  String updateDownloadSizeSpeed(Object received, Object total, Object speed) {
    return '$received / $total · $speed';
  }

  @override
  String get updateDownloaded => '更新パッケージの準備ができました';

  @override
  String updateDownloadedHint(Object version) {
    return 'v$version をダウンロードし、検証が完了しました。インストールするとアプリが終了し、自動的に再起動します。';
  }

  @override
  String get updateInstallAndRestart => 'インストールして再起動';

  @override
  String get updateInstallNow => '今すぐインストール';

  @override
  String get updateInstallLater => '後でインストール';

  @override
  String get updateDownload => '更新をダウンロード';

  @override
  String get updateDownloadCancelled => 'ダウンロードをキャンセルしました。後で再開できます';

  @override
  String get updateDownloadFailed => '更新のダウンロードに失敗しました';

  @override
  String get updateInstallFailed => '更新のインストールに失敗しました';

  @override
  String get updateInstallingHint => 'インストーラーが起動しました。アプリは終了し、自動的に更新が完了します。';

  @override
  String get updateInstallConfirmationTitle => '今すぐ更新をインストールしますか？';

  @override
  String get updateInstallConfirmationBody =>
      'アプリを安全に終了して更新をインストールし、自動的に再起動します。実行中の生成・ダウンロードタスクは停止するため、必要な内容を先に保存してください。';

  @override
  String get updateActiveTasksWarning => 'キュータスクが実行中です。インストールすると現在のタスクは停止します。';

  @override
  String get remindMeLater => '4時間後に通知';

  @override
  String get skipThisVersion => 'このバージョンをスキップ';

  @override
  String updateNoticeAvailable(Object version) {
    return '新しいバージョン v$version があります';
  }

  @override
  String get updateNoticeAvailableSubtitle =>
      'アプリ内で更新をダウンロード、検証し、安全にインストールできます';

  @override
  String get updateNoticeManualSubtitle =>
      'このプラットフォームでは Release ページから手動で更新してください';

  @override
  String updateNoticeReady(Object version) {
    return 'バージョン v$version の準備ができました';
  }

  @override
  String get updateNoticeReadySubtitle => 'パッケージは検証済みで、インストールできます';

  @override
  String get updateNoticeFailed => '前回の更新は完了しませんでした';

  @override
  String get updateViewDetails => '更新を表示';

  @override
  String updateSettingsAvailable(Object version) {
    return 'v$version が利用可能です。選択して詳細を表示';
  }

  @override
  String updateSettingsReady(Object version) {
    return 'v$version はダウンロード済みです。選択してインストール';
  }

  @override
  String get goToDownload => 'ダウンロードに移動';

  @override
  String get versionSkipped => 'バージョンがスキップされました';

  @override
  String get cannotOpenUrl => 'リンクを開けません';

  @override
  String get model3d_editorTitle => '3Dモデルレイヤー';

  @override
  String get model3d_addMannequin => '内蔵マネキンを追加';

  @override
  String get model3d_importModel => 'モデルをインポート (.glb/.gltf)';

  @override
  String get model3d_emptyHint => 'シーンは空です。マネキンを追加するかモデルをインポートしてください';

  @override
  String get model3d_apply => 'レイヤーに適用';

  @override
  String get model3d_modeTransform => '変換';

  @override
  String get model3d_modePose => 'ポーズ';

  @override
  String get model3d_gizmoTranslate => '移動';

  @override
  String get model3d_gizmoRotate => '回転';

  @override
  String get model3d_gizmoScale => '拡縮';

  @override
  String get model3d_undo => '元に戻す';

  @override
  String get model3d_resetPose => 'ポーズをリセット';

  @override
  String get model3d_replaceConfirm => '現在のモデルを置き換えますか？未適用のポーズは失われます。';

  @override
  String get model3d_discardConfirm => '未適用の変更を破棄しますか？';

  @override
  String get model3d_missingModel => 'モデルファイルが見つかりません。再インポートできます';

  @override
  String get model3d_loadError => 'モデルの読み込みに失敗しました';

  @override
  String get model3d_light => 'ライティング';

  @override
  String get model3d_lightIntensity => '強度';

  @override
  String get model3d_lightAzimuth => '方位角';

  @override
  String get model3d_lightElevation => '仰角';

  @override
  String get model3d_addLayerTooltip => '3Dモデルレイヤーを追加';

  @override
  String get model3d_webview2Missing =>
      '3DエディタにはMicrosoft Edge WebView2ランタイムが必要です。Windows 10/11には通常同梱されています。無い場合はMicrosoftからEvergreen版をインストールして再試行してください。';

  @override
  String get nav_preciseRefLibrary => '精密参照ライブラリ';

  @override
  String get preciseRefLib_title => '精密参照ライブラリ';

  @override
  String get preciseRefLib_searchHint => '参照画像を検索...';

  @override
  String get preciseRefLib_empty => 'ここに画像をドロップまたは貼り付けてライブラリを作成';

  @override
  String get preciseRefLib_emptyHint => 'プレビュー・履歴・ギャラリーで右クリックして保存もできます';

  @override
  String get preciseRefLib_emptyTouch => '画像を読み込んで参照ライブラリを作成';

  @override
  String get preciseRefLib_emptyHintTouch => '生成結果、履歴、ローカルギャラリーから保存することもできます';

  @override
  String get preciseRefLib_import => '画像をインポート';

  @override
  String get preciseRefLib_exportTitle => '精密参照パッケージをエクスポート';

  @override
  String get preciseRefLib_exportSelectionHint =>
      '含める精密参照を選択してください。選択した項目は 1 つの .naipreciseref ファイルにまとめられます。';

  @override
  String preciseRefLib_exportConfirm(int count) {
    return '選択項目をエクスポート ($count)';
  }

  @override
  String preciseRefLib_exportedCount(Object count) {
    return '精密参照を $count 件エクスポートしました';
  }

  @override
  String preciseRefLib_exportFailed(Object error) {
    return '精密参照のエクスポートに失敗しました：$error';
  }

  @override
  String preciseRefLib_openFolderFailed(Object error) {
    return '精密参照フォルダーを開けませんでした：$error';
  }

  @override
  String get preciseRefLib_enterSelectionMode => '複数選択モードに入る';

  @override
  String get preciseRefLib_changeType => '種類を変更';

  @override
  String preciseRefLib_sentSelectedSummary(Object failed, Object success) {
    return '精密参照を $success 件送信しました。$failed 件失敗しました';
  }

  @override
  String preciseRefLib_failedItems(Object items) {
    return '失敗した項目: $items';
  }

  @override
  String preciseRefLib_confirmDeleteSelected(Object count) {
    return '選択した精密参照 $count 件を削除しますか？画像ファイルも削除されます。';
  }

  @override
  String preciseRefLib_deletedCount(Object count) {
    return '精密参照を $count 件削除しました';
  }

  @override
  String preciseRefLib_entryCount(int count) {
    return '$count 件';
  }

  @override
  String get preciseRefLib_sendToPreciseRef => '精密参照へ送る';

  @override
  String get preciseRefLib_sendToImg2Img => '画像から画像へ送る';

  @override
  String get preciseRefLib_editEntry => 'パラメータを編集';

  @override
  String get preciseRefLib_deleteEntry => '削除';

  @override
  String get preciseRefLib_confirmDeleteTitle => 'エントリを削除';

  @override
  String preciseRefLib_confirmDelete(String name) {
    return '「$name」を削除しますか？画像ファイルも削除されます。';
  }

  @override
  String preciseRefLib_saved(String name) {
    return '精密参照ライブラリに保存しました：$name';
  }

  @override
  String get preciseRefLib_savedHint => 'ライブラリでパラメータを編集できます';

  @override
  String preciseRefLib_sent(String name) {
    return '精密参照へ送信しました：$name';
  }

  @override
  String preciseRefLib_sentToImg2Img(String name) {
    return '画像から画像へ送信しました：$name';
  }

  @override
  String get preciseRefLib_imageMissing => '元画像ファイルが見つかりません';

  @override
  String get preciseRefLib_invalidImage => '画像形式を認識できないか、ファイルが破損しています';

  @override
  String get preciseRefLib_deleteFailed =>
      '削除に失敗しました。項目と元画像は保持されています。後でもう一度お試しください';

  @override
  String get preciseRefLib_sortBy => '並び替え';

  @override
  String get preciseRefLib_sortCreatedAt => '作成日時';

  @override
  String get preciseRefLib_sortLastUsed => '最終使用';

  @override
  String get preciseRefLib_sortUsedCount => '使用回数';

  @override
  String get preciseRefLib_sortName => '名前';

  @override
  String preciseRefLib_importedCount(int count) {
    return '$count 枚の画像をインポートしました';
  }

  @override
  String preciseRefLib_loadFailed(String error) {
    return '精密参照ライブラリを読み込めませんでした：$error';
  }

  @override
  String preciseRefLib_importFailed(String error) {
    return '精密参照ライブラリへの保存に失敗しました：$error';
  }

  @override
  String preciseRefLib_importFailedCount(int count) {
    return '$count 枚の画像を精密参照ライブラリにインポートできませんでした';
  }

  @override
  String get preciseRefLib_fromLibrary => 'ライブラリから';

  @override
  String get preciseRefLib_saveCurrentToLibrary => 'ライブラリへ保存';

  @override
  String preciseRefLib_saveCurrentCount(int count) {
    return '$count 件をライブラリへ保存しました';
  }

  @override
  String get preciseRefLib_selectorTitle => '精密参照ライブラリから選択';

  @override
  String preciseRefLib_selectorConfirm(int count) {
    return '選択を追加 ($count)';
  }

  @override
  String get preciseRefLib_nameLabel => '名前';

  @override
  String get preciseRefLib_typeFilterAll => 'すべて';

  @override
  String get img2img_fromPreciseRefLibrary => '精密参照ライブラリから';

  @override
  String get localGallery_saveToPreciseRefLibrary => '精密参照ライブラリへ保存';

  @override
  String get drop_saveToPreciseRefLibrary => '精密参照ライブラリへ保存';

  @override
  String get common_enabled => '有効';

  @override
  String get common_disabled => '無効';

  @override
  String bulkAction_selectedCount(int count) {
    return '$count 件を選択中';
  }

  @override
  String get comfyTask_errorConnectionFailed => 'ComfyUI サーバーに接続できません';

  @override
  String get comfyTask_errorConnectionUnavailable => 'ComfyUI 接続を利用できません';

  @override
  String get comfyTask_errorConnectionLost => 'ComfyUI との接続が切れました';

  @override
  String get comfyTask_errorExecutionFailedGeneric => 'ComfyUI の実行に失敗しました';

  @override
  String comfyTask_errorExecutionFailed(String error) {
    return 'ComfyUI の実行に失敗しました: $error';
  }

  @override
  String get comfyTask_errorTimeout => 'ComfyUI タスクが 10 分でタイムアウトしました';

  @override
  String comfyTask_errorWorkflowNotFound(String workflowId) {
    return 'ワークフローが見つかりません: $workflowId';
  }

  @override
  String get comfyWorkflowSlot_vaeEncodeTileSize => 'VAE エンコードのタイルサイズ';

  @override
  String get comfyWorkflowSlot_vaeDecodeTileSize => 'VAE デコードのタイルサイズ';

  @override
  String get comfyWorkflowSlot_blocksToSwap => 'スワップするブロック数';

  @override
  String get comfyWorkflowSlot_swapIoComponents => 'I/O コンポーネントをスワップ';

  @override
  String localGallery_firstIndexHint(int count) {
    return '$count 枚の画像を検出しました。初回のインデックス作成には数分かかる場合がありますが、アプリはそのまま使用できます。';
  }

  @override
  String get localGallery_errorPermissionDenied =>
      '画像フォルダーにアクセスできません。フォルダーの権限を確認してください。';

  @override
  String localGallery_errorScanFailed(String error) {
    return '画像のスキャンに失敗しました: $error';
  }

  @override
  String localGallery_errorInitializationFailed(String error) {
    return 'ギャラリーの初期化に失敗しました: $error';
  }

  @override
  String get localGallery_errorServiceInitializing =>
      'ギャラリーサービスを初期化しています。しばらくしてから再試行してください。';

  @override
  String localGallery_errorDatabaseFailed(String error) {
    return 'ギャラリーデータベースエラー: $error';
  }

  @override
  String localGallery_errorRefreshFailed(String error) {
    return 'ギャラリーの更新に失敗しました: $error';
  }

  @override
  String localGallery_errorFilterFailed(String error) {
    return 'ギャラリーフィルターの適用に失敗しました: $error';
  }

  @override
  String localGallery_errorFavoriteFailed(String error) {
    return 'お気に入り状態の更新に失敗しました: $error';
  }

  @override
  String localGallery_errorRebuildFailed(String error) {
    return 'ギャラリーインデックスの再構築に失敗しました: $error';
  }

  @override
  String get diy_dependencySubtitle => 'タグ選択間の依存関係を設定します';

  @override
  String get diy_dependencyType => '依存タイプ';

  @override
  String get diy_sourceCategory => 'ソースカテゴリ';

  @override
  String get diy_selectSourceCategory => 'ソースカテゴリを選択';

  @override
  String get diy_sourceCharacterCount => 'キャラクター数';

  @override
  String diy_categoryUnavailable(String reference) {
    return '無効：$reference';
  }

  @override
  String get diy_mappingRules => 'マッピングルール';

  @override
  String get diy_noMappingRules => 'マッピングルールはありません';

  @override
  String get diy_deleteRule => 'ルールを削除';

  @override
  String get diy_defaultValue => 'デフォルト値';

  @override
  String get diy_defaultValueHint => '一致するマッピングルールがない場合に使用します';

  @override
  String get diy_enableDependency => '依存関係を有効化';

  @override
  String get diy_enableDependencyHint => '無効にすると、この依存関係は適用されません';

  @override
  String get diy_addMappingRule => 'マッピングルールを追加';

  @override
  String get diy_sourceValue => 'ソース値';

  @override
  String get diy_sourceValueHint => '例: 1, 2, 3';

  @override
  String get diy_resultValue => '結果値';

  @override
  String get diy_resultValueHint => '例: 0-3, 0-2, 0-1';

  @override
  String get diy_dependencyCount => '数量';

  @override
  String get diy_dependencyExists => '存在';

  @override
  String get diy_dependencyValue => '値';

  @override
  String get diy_dependencyExcludes => '除外';

  @override
  String get diy_dependencyCountDescription => 'ソースカテゴリの選択数から結果数を決定します';

  @override
  String get diy_dependencyExistsDescription => 'ソースカテゴリでタグが選択されている場合のみ適用します';

  @override
  String get diy_dependencyValueDescription => 'ソースカテゴリで選択された特定のタグ値に依存します';

  @override
  String get diy_dependencyExcludesDescription => 'ソースカテゴリでタグが選択されている場合は適用しません';

  @override
  String get diy_dependencyCountCharacterCountDescription =>
      '今回生成するキャラクター数から結果数を決定します';

  @override
  String get diy_dependencyExistsCharacterCountDescription =>
      'キャラクターがいる（キャラクター数が 1 以上）場合のみ適用します';

  @override
  String get diy_dependencyValueCharacterCountDescription =>
      '今回生成するキャラクター数の値（1、2、3 など）に依存します';

  @override
  String get diy_dependencyExcludesCharacterCountDescription =>
      'キャラクターがいない（キャラクター数が 0）場合のみ適用します';

  @override
  String get diy_dependencyOverridesSelectionCount =>
      'このタググループの選択モードは「複数のカウント」ではありません。依存で得た数が選択モードの数を上書きします：重みに従って重複なくその数だけ抽選し、候補が足りない場合はすべて選びます。一致するマッピングも既定値もない場合は抽選しません。';

  @override
  String get diy_dependencyOverridesSequentialCount =>
      'このタググループの選択モードは「シーケンシャル」です。依存で得た数が選択モードの数を上書きします：ローテーション順にその数だけ取り、候補が足りない場合はすべて選びます。一致するマッピングも既定値もない場合は抽選しません。';

  @override
  String get diy_conditionalDefaultName => '条件分岐';

  @override
  String diy_branchDefaultName(int index) {
    return '分岐 $index';
  }

  @override
  String get diy_conditionalSubtitle => '確率に基づいて分岐を選択します';

  @override
  String diy_branchCount(int count) {
    return '$count 件の分岐';
  }

  @override
  String get diy_noConditionalBranches => '条件分岐はありません';

  @override
  String get diy_noConditionalBranchesHint => '分岐を追加して条件選択ロジックを作成します';

  @override
  String diy_conditionCount(int count) {
    return '$count 件の条件';
  }

  @override
  String get diy_deleteBranch => '分岐を削除';

  @override
  String get diy_addBranch => '分岐を追加';

  @override
  String diy_editBranch(String name) {
    return '編集: $name';
  }

  @override
  String get diy_branchName => '分岐名';

  @override
  String get diy_probability => '確率';

  @override
  String get diy_enableBranch => 'この分岐を有効化';

  @override
  String get diy_branchTargets => '出力するタググループ';

  @override
  String get diy_branchTargetsHint =>
      '選択したタググループはこの分岐が選ばれたときだけ出力され、このタググループの選択モードで抽選されます。未選択のときはこのタググループ自身のタグを出力します。';

  @override
  String get diy_branchTargetsEmpty => 'このカテゴリーに他のタググループはありません';

  @override
  String diy_branchTargetChild(String name) {
    return '子：$name';
  }

  @override
  String get diy_branchTargetCycle => '循環参照になります';

  @override
  String get diy_branchTargetCycleHint =>
      'グレーのタググループはすでにこのタググループを直接または間接に出力しているため、選ぶと循環参照になります';

  @override
  String diy_branchTargetCount(int count) {
    return '$count 個のタググループを出力';
  }

  @override
  String get diy_branchConditions => '条件';

  @override
  String get diy_branchConditionsHint =>
      'このタググループより前に生成されるカテゴリーと分岐のみ参照できます。値はタグとして比較され、大文字小文字・アンダースコア・重み記法は無視されます。条件のない分岐は常に選択対象です。';

  @override
  String get diy_addCondition => '条件を追加';

  @override
  String get diy_deleteCondition => '条件を削除';

  @override
  String get diy_conditionSource => '変数';

  @override
  String get diy_conditionValueRequired => '値を入力してください';

  @override
  String get diy_conditionLogicAll => 'すべて満たす';

  @override
  String get diy_conditionLogicAny => 'いずれかを満たす';

  @override
  String get diy_conditionSourceGender => 'キャラクターの性別';

  @override
  String diy_conditionSourceBranch(String name) {
    return '$name の分岐';
  }

  @override
  String get diy_conditionValueHintCategory => '例：blue eyes';

  @override
  String get diy_conditionValueHintGender => '例：girl、boy';

  @override
  String get diy_conditionValueHintCount => '例：1、2、3';

  @override
  String get diy_conditionValueHintBranch => '分岐名を入力';

  @override
  String diy_ruleDefaultName(int index) {
    return 'ルール $index';
  }

  @override
  String diy_ruleCount(int count) {
    return '$count 件のルール';
  }

  @override
  String get diy_addRule => 'ルールを追加';

  @override
  String get diy_editRule => 'ルールを編集';

  @override
  String get diy_ruleName => 'ルール名';

  @override
  String get diy_enableRule => 'このルールを有効化';

  @override
  String get diy_postProcessSubtitle => 'タグの競合を自動的に解決します';

  @override
  String get diy_sleepingRule => '睡眠ルール';

  @override
  String get diy_sleepingRuleDescription => 'キャラクターが眠っているときに目の色の記述を削除します';

  @override
  String get diy_mermaidRule => '人魚ルール';

  @override
  String get diy_mermaidRuleDescription => '人魚、ケンタウロス、ラミアなどから脚部衣装の記述を削除します';

  @override
  String get diy_presetRules => 'プリセットルール';

  @override
  String get diy_noPostProcessRules => '後処理ルールはありません';

  @override
  String get diy_noPostProcessRulesHint => 'ルールを追加してタグの競合を自動的に解決します';

  @override
  String get diy_actionType => 'アクションタイプ';

  @override
  String get diy_triggerTags => 'トリガータグ';

  @override
  String get diy_commaSeparatedTagsHint => 'カンマ区切りのタグリスト';

  @override
  String get diy_targetCategories => '対象カテゴリ';

  @override
  String get diy_targetTags => '対象タグ';

  @override
  String get diy_actionRemoveTags => 'タグを削除';

  @override
  String get diy_actionReplaceTags => 'タグを置換';

  @override
  String get diy_actionAddTags => 'タグを追加';

  @override
  String get diy_actionRemoveCategories => 'カテゴリを削除';

  @override
  String get diy_noTriggers => 'トリガーなし';

  @override
  String diy_actionSummary(String triggers, String action) {
    return '[$triggers] に一致した場合: $action';
  }

  @override
  String diy_presetExportFailed(String error) {
    return 'プリセットのエクスポートに失敗しました: $error';
  }

  @override
  String get diy_presetJsonRootObject => 'JSON のルートはオブジェクトである必要があります';

  @override
  String diy_presetInvalidData(String error) {
    return '無効なプリセットデータ: $error';
  }

  @override
  String diy_presetVersionTooNew(int version) {
    return 'このプリセットは新しいバージョンのアプリで書き出されています（データバージョン $version）。アプリを更新してからインポートしてください';
  }

  @override
  String get diy_presetExportTitle => 'プリセットをエクスポート';

  @override
  String get diy_presetImportTitle => 'プリセットをインポート';

  @override
  String get diy_unknown => '不明';

  @override
  String get diy_presetShareHint => '以下の内容をコピーして共有できます';

  @override
  String get diy_presetPasteJsonHint => 'プリセットの JSON データをここに貼り付け...';

  @override
  String get diy_presetPreview => 'プリセットのプレビュー';

  @override
  String get diy_name => '名前';

  @override
  String get diy_description => '説明';

  @override
  String get diy_categoryCount => 'カテゴリ数';

  @override
  String get diy_totalTagCount => 'タグ総数';

  @override
  String get diy_visibilitySubtitle => '条件に基づいてカテゴリの表示を制御します';

  @override
  String get diy_noVisibilityRules => '表示ルールはありません';

  @override
  String get diy_noVisibilityRulesHint => 'ルールを追加して現在の構成からカテゴリの表示を制御します';

  @override
  String get diy_notSet => '未設定';

  @override
  String get diy_targetCategory => '対象カテゴリ';

  @override
  String get diy_targetCurrentGroup => 'このタググループ';

  @override
  String get diy_conditionType => '条件タイプ';

  @override
  String get diy_conditionValue => '条件値';

  @override
  String get diy_conditionValueHint => 'タグ名または値';

  @override
  String get diy_visibleWhenMatched => '一致した場合に表示';

  @override
  String get diy_conditionTagExists => 'タグが存在する';

  @override
  String get diy_conditionTagNotExists => 'タグが存在しない';

  @override
  String get diy_conditionValueEquals => '値が等しい';

  @override
  String get diy_conditionValueNotEquals => '値が等しくない';

  @override
  String get diy_conditionValueInList => '値がリストに含まれる';

  @override
  String get diy_conditionValueNotInList => '値がリストに含まれない';

  @override
  String get diy_timeDefaultName => '時間条件';

  @override
  String get diy_timeSubtitle => '指定した日付範囲内で有効化します';

  @override
  String get diy_enableTimeCondition => '時間条件を有効化';

  @override
  String get diy_enableTimeConditionHint => '設定した日付範囲内でのみ適用します';

  @override
  String get diy_christmas => 'クリスマス';

  @override
  String get diy_christmasDescription => '12月1日から31日まで有効になるクリスマスタグ';

  @override
  String get diy_halloween => 'ハロウィン';

  @override
  String get diy_halloweenDescription => '10月1日から31日まで有効になるハロウィンタグ';

  @override
  String get diy_valentinesDay => 'バレンタインデー';

  @override
  String get diy_valentinesDescription => '2月1日から14日まで有効になるバレンタインタグ';

  @override
  String get diy_presetTemplates => 'プリセットテンプレート';

  @override
  String get diy_dateRange => '日付範囲';

  @override
  String get diy_startDate => '開始日';

  @override
  String get diy_endDate => '終了日';

  @override
  String get diy_crossYearUnsupported => '年をまたぐ日付範囲はまだサポートされていません';

  @override
  String get diy_month => '月';

  @override
  String get diy_day => '日';

  @override
  String get diy_conditionName => '条件名';

  @override
  String get diy_conditionNameHint => '条件名を入力';

  @override
  String get diy_repeatYearly => '毎年繰り返す';

  @override
  String get diy_repeatYearlyHint => '毎年同じ日付範囲で自動的に有効化します';

  @override
  String get diy_repeatOnceHint => '選択した年の日付範囲内でのみ有効化します';

  @override
  String get diy_year => '年';

  @override
  String get diy_yearUnsetHint => '年が未選択のため、現在は毎年有効化されます';

  @override
  String get diy_currentlyActive => '現在有効';

  @override
  String get diy_inactive => '無効';

  @override
  String diy_daysRemaining(int count) {
    return '残り $count 日';
  }

  @override
  String diy_timeRangeSummary(
    String name,
    int startMonth,
    int startDay,
    int endMonth,
    int endDay,
  ) {
    return '$name（$startMonth月$startDay日～$endMonth月$endDay日）';
  }

  @override
  String get diy_activeBadge => '有効';

  @override
  String get common_optional => '任意';

  @override
  String get common_emptyValue => '（空）';

  @override
  String get common_previewLoadFailed => 'プレビューを読み込めませんでした';

  @override
  String get common_clickToRetry => 'クリックして再試行';

  @override
  String get common_opening => '開いています...';

  @override
  String get common_swap => '入れ替え';

  @override
  String get common_prefix => 'プレフィックス';

  @override
  String get common_suffix => 'サフィックス';

  @override
  String get common_minimum => '最小';

  @override
  String get common_maximum => '最大';

  @override
  String get addToLibrary_displayNameHint => 'この項目を識別する名前を入力';

  @override
  String get addToLibrary_tagHint => 'タグを入力して Enter キーで追加';

  @override
  String get newPresetDialog_nameRequired => 'プリセット名を入力してください';

  @override
  String get newPresetDialog_nameLabel => 'プリセット名';

  @override
  String get newPresetDialog_nameHint => '新しいプリセットの名前を入力';

  @override
  String get newPresetDialog_creationMode => '作成方法';

  @override
  String get drop_saveVibeBundle => 'Vibe Bundleを保存';

  @override
  String drop_saveVibeBundleSubtitle(String name) {
    return '$name などのVibeをライブラリに保存';
  }

  @override
  String get drop_saveEncodedVibeSubtitle => 'エンコード済みVibeデータをライブラリに保存';

  @override
  String get history_dragFilePreparationFailed =>
      'ドラッグ用ファイルの準備に失敗しました。後でもう一度お試しください。';

  @override
  String get history_dragFilePreparing => 'ドラッグ用ファイルを準備しています...';

  @override
  String get history_dragFileNotReady => 'ドラッグ用ファイルはまだ準備できていません';

  @override
  String get vibe_import_overwriteOriginalParams => '元のVibeパラメータを置換';

  @override
  String vibe_import_overwriteOriginalParamsHint(String name) {
    return '$name のライブラリ内パラメータのみ置換します。初期状態では無効です';
  }

  @override
  String vibe_import_reencodeFailed(String name) {
    return 'Vibeの再エンコードに失敗しました: $name';
  }

  @override
  String galleryScan_skipped(int count) {
    return 'スキップ $count';
  }

  @override
  String galleryScan_withMetadata(int count) {
    return 'メタデータあり $count';
  }

  @override
  String galleryScan_failed(int count) {
    return '失敗 $count';
  }

  @override
  String get galleryScan_processing => '処理中';

  @override
  String get galleryScan_pending => '処理待ち';

  @override
  String get vibeDetail_useAll => 'すべて使用';

  @override
  String get vibeDetail_longPressSetCover => '長押ししてカバーに設定';

  @override
  String get vibeDetail_noPreviewImage => 'プレビュー画像がありません';

  @override
  String get vibeDetail_dropPreviewImage => 'ここに画像をドロップしてプレビューを設定';

  @override
  String get vibeDetail_releasePreviewImage => '離すとプレビュー画像を設定';

  @override
  String imagePicker_dropReadFailed(String error) {
    return 'ドロップした画像を読み込めませんでした: $error';
  }

  @override
  String get imagePicker_fileDataUnavailable => 'ファイルデータを読み込めません';

  @override
  String imagePicker_fileSelectionFailed(String error) {
    return 'ファイルの選択に失敗しました: $error';
  }

  @override
  String imagePicker_directorySelectionFailed(String error) {
    return 'フォルダーの選択に失敗しました: $error';
  }

  @override
  String get editor_effects => 'エフェクト';

  @override
  String get editor_shiftEdges => 'エッジをシフト';

  @override
  String editor_currentSize(int width, int height) {
    return '現在: $width x $height';
  }

  @override
  String get editor_edgeLeft => '左';

  @override
  String get editor_edgeRight => '右';

  @override
  String get editor_edgeTop => '上';

  @override
  String get editor_edgeBottom => '下';

  @override
  String get editor_enterNumber => '数値を入力してください';

  @override
  String get editor_nonNegativeNumber => '0以上の値を入力してください';

  @override
  String editor_requestedSize(int width, int height) {
    return '指定: $width x $height';
  }

  @override
  String get editor_requestedSizeInvalid => '指定: 無効';

  @override
  String editor_appliedSize(int width, int height) {
    return '適用: $width x $height';
  }

  @override
  String get editor_appliedSizeInvalid => '適用: 無効';

  @override
  String editor_appliedEdges(int left, int top, int right, int bottom) {
    return '適用エッジ: 左 $left、上 $top、右 $right、下 $bottom';
  }

  @override
  String get editor_appliedEdgesInvalid => '適用エッジ: 無効';

  @override
  String editor_appliedDimensionLimit(int max) {
    return '適用後の寸法は $max 以下である必要があります。';
  }

  @override
  String get editor_toolFrame => 'フレーム';

  @override
  String get editor_toolMove => '移動';

  @override
  String get editor_toolGroupInpaint => 'インペイント';

  @override
  String get editor_toolGroupEdit => '編集';

  @override
  String get editor_toolGroupCommon => '共通';

  @override
  String get editor_toolbarFlyoutExpand => '同じグループのツールを表示';

  @override
  String get editor_toolbarFlyoutHint => 'ホバー、右クリック、長押しで同じグループのツールを表示';

  @override
  String get editor_toolMaskBrush => 'マスクブラシ';

  @override
  String get editor_toolMaskEraser => 'マスク消しゴム';

  @override
  String get editor_toolMaskColorFill => '色でマスクを塗りつぶし';

  @override
  String get editor_toolMaskMagicWand => 'マスクマジックワンド';

  @override
  String get editor_moveLayerHint => 'ドラッグして現在のレイヤー全体を移動します。';

  @override
  String get editor_moveSelectionHint => 'ドラッグして現在のレイヤーの選択範囲内のピクセルを移動します。';

  @override
  String get editor_moveBaseLayerHint =>
      'ベース画像は全体を移動できません。先に範囲を選択してから、その中のピクセルを移動してください。';

  @override
  String get editor_moveNoLayer => '移動できるレイヤーがありません。';

  @override
  String get editor_moveNudgeHint => '矢印キーで 1 ピクセル、Shift を押しながらで 10 ピクセル移動します。';

  @override
  String get editor_shortcutNudge => '1 ピクセル移動';

  @override
  String get editor_shortcutNudgeFar => '10 ピクセル移動';

  @override
  String get editor_transformSection => '変形';

  @override
  String get editor_transformWidth => '幅';

  @override
  String get editor_transformHeight => '高さ';

  @override
  String get editor_transformAngle => '角度';

  @override
  String get editor_transformCenterX => '中心 X';

  @override
  String get editor_transformCenterY => '中心 Y';

  @override
  String get editor_transformKeepAspect => '縦横比を固定';

  @override
  String get editor_transformFlipHorizontal => '水平方向に反転';

  @override
  String get editor_transformFlipVertical => '垂直方向に反転';

  @override
  String get editor_transformApply => '変形を適用';

  @override
  String get editor_transformCancel => '変形をキャンセル';

  @override
  String editor_transformSizeReadout(int width, int height) {
    return '$width × $height ピクセル';
  }

  @override
  String get editor_transformHandlesHint =>
      '四隅または辺をドラッグして拡大縮小し、枠の上の丸をドラッグして回転します。';

  @override
  String get editor_transformKeysHint =>
      'Shift で 15° 単位にスナップ、または縦横比の固定を一時的に切り替え、Alt で中心を基準にします。Ctrl+T で変形を開始、Enter で適用、Esc でキャンセルします。';

  @override
  String get editor_transformTouchHint =>
      '変形中は 2 本指で拡大縮小・回転・移動できます。終わったら「変形を適用」をタップします。';

  @override
  String get editor_shortcutFreeTransform => '自由変形';

  @override
  String get editor_shortcutApplyTransform => '変形を適用';

  @override
  String get layer_importImage => '画像を読み込む';

  @override
  String get selection_clearPixels => '選択範囲の内容を削除';

  @override
  String selection_cutLayerName(Object name) {
    return '$name カット';
  }

  @override
  String layer_duplicateName(Object name) {
    return '$name のコピー';
  }

  @override
  String get layer_roleMask => 'マスク';

  @override
  String get layer_addImage => '画像レイヤーを追加';

  @override
  String get layer_addMask => 'マスクレイヤーを追加';

  @override
  String get img2img_inpaintSourceUpdated =>
      'ベース画像の編集を保存しました。マスクを塗るとインペイントできます。';

  @override
  String get editor_frameToolHint =>
      'フレーム内をドラッグすると全体を移動し、端をドラッグするとサイズを変更します。フレーム外の内容は暗く表示されたまま保持され、生成に送られるのはフレーム内だけです。移動後も元画像と 64 ピクセル以上重なるようにします。';

  @override
  String editor_frameSizeReadout(int width, int height) {
    return 'サイズ: $width × $height';
  }

  @override
  String editor_frameOffsetReadout(int x, int y) {
    return '元画像からの位置: X $x, Y $y';
  }

  @override
  String get editor_frameMoveLockedByView =>
      'ビューを回転・反転している間はフレームを移動できません。R でビューをリセットしてから再度お試しください。';

  @override
  String get editor_resetFrame => 'フレームをリセット';

  @override
  String get editor_cropToFrame => 'フレームで切り抜き';

  @override
  String get editor_cropToFrameHint => 'フレーム外の画像とマスクを破棄します。元に戻せます。';

  @override
  String editor_cropToFrameFailed(Object error) {
    return 'フレームでの切り抜きに失敗しました: $error';
  }

  @override
  String get editor_changeFrameSize => 'フレームのサイズを変更';

  @override
  String editor_frameResized(int width, int height) {
    return 'フレームのサイズを $width × $height に変更しました';
  }

  @override
  String get editor_frameToolHintPasteBack =>
      'フレーム内をドラッグすると 64 ピクセル単位で移動し、端をドラッグするとサイズを変更します。生成に送られるのはフレーム内だけです。フレーム外にも元画像がある場合、結果はマスクに沿って画像全体に貼り戻され、フレーム外はそのまま残ります。フレームは元画像と 64 ピクセル以上重なる必要があります。';

  @override
  String editor_frameRequestReadout(int width, int height) {
    return '送信: $width × $height';
  }

  @override
  String get editor_frameRequestFree => '無料';

  @override
  String editor_frameRequestCost(int cost) {
    return '約 $cost Anlas';
  }

  @override
  String editor_frameResizeRejected(int overlap, int max) {
    return 'フレームを変更できません：元画像と $overlap ピクセル以上重なり、元画像と合わせて各辺 $max ピクセル以内である必要があります。';
  }

  @override
  String get editor_compressionFrameLimited =>
      'フレームがリクエスト面積上限を超えるため、これ以上の解像度は選べません。';

  @override
  String get img2img_focusOutpaintHint =>
      'フォーカスアウトペイント：フレーム内だけを送信し、生成結果はマスクに沿って画像全体に貼り戻されます。位置はインペイント エディターのフレームツールで調整できます。';

  @override
  String get savePreset_title => 'プリセットとして保存';

  @override
  String get savePreset_nameHint => 'プリセット名を入力';

  @override
  String get savePreset_metadataDescription => '画像メタデータから保存';

  @override
  String savePreset_vibeData(int count) {
    return 'Vibeデータ（$count）';
  }

  @override
  String get onlineGallery_videoLoadFailed => '動画を読み込めませんでした';

  @override
  String get onlineGallery_videoPositionLabel => '再生位置';

  @override
  String get onlineGallery_videoPlay => '再生';

  @override
  String get onlineGallery_videoPause => '一時停止';

  @override
  String get vibe_releaseToAddStyleReference => '離すとスタイル参照を追加';

  @override
  String get router_backAgainToExit => 'もう一度スワイプするか戻るボタンを押すと終了します';

  @override
  String router_pageNotFound(String error) {
    return 'ページが見つかりません: $error';
  }

  @override
  String get autocomplete_translating => '翻訳中…';

  @override
  String get autocomplete_missingTranslation => '未翻訳';

  @override
  String autocomplete_translationCoverage(int translated, int total) {
    return '翻訳カバー率：$translated/$total';
  }

  @override
  String autocomplete_aliasMatch(String alias) {
    return '別名：$alias';
  }

  @override
  String get autocomplete_settingsTitle => 'オートコンプリート';

  @override
  String get autocomplete_enable => 'オートコンプリートを有効にする';

  @override
  String get autocomplete_resultLimit => '結果数';

  @override
  String get autocomplete_allResults => 'すべて';

  @override
  String get autocomplete_showAliases => '一致した別名を表示';

  @override
  String get autocomplete_showTranslations => '中国語訳を表示';

  @override
  String get autocomplete_autoComma => '挿入後にカンマを追加';

  @override
  String get autocomplete_openOnTagClick => 'タグのクリックで補完を表示';

  @override
  String get autocomplete_openOnTagClickSubtitle =>
      'オンにすると既存タグのクリックで通常の補完を開きます。Ctrl/Command＋クリックでは引き続き関連タグを表示します';

  @override
  String get autocomplete_replaceUnderscores => '挿入時と自動フォーマット時にアンダースコアを空白に置換';

  @override
  String get autocomplete_dataSourcesTitle => 'データソースとキャッシュ';

  @override
  String get autocomplete_relatedTagsTitle => '共起・関連タグ候補';

  @override
  String get autocomplete_relatedTagsSubtitle =>
      'タグ確定後に自動表示。タグ上で Ctrl+Shift+Space または Ctrl+クリックでも表示できます';

  @override
  String get autocomplete_danbooruApi => 'Danbooru オンライン補完';

  @override
  String get autocomplete_danbooruPrivacy => '現在の英語タグのみ送信し、プロンプト全体は送信しません';

  @override
  String get autocomplete_llmTranslation => '不足する翻訳に Prompt Assistant を使用';

  @override
  String get autocomplete_llmRouteMissing =>
      '先に Prompt Assistant で Translate ルートを設定してください';

  @override
  String autocomplete_llmRoute(String route) {
    return '現在のルート：$route。モデル利用料が発生する場合があります。';
  }

  @override
  String get autocomplete_cooccurrence => 'ローカル関連タグデータ';

  @override
  String autocomplete_entryCount(int count) {
    return '$count 件';
  }

  @override
  String get autocomplete_cooccurrenceAutoDownload => 'ローカル関連タグデータを自動ダウンロード';

  @override
  String get autocomplete_cooccurrenceAutoDownloadSubtitle =>
      '関連タグが有効な場合、ホーム画面表示後にバックグラウンドで取得します。基本補完はブロックされません';

  @override
  String get autocomplete_downloadNow => '今すぐダウンロード';

  @override
  String autocomplete_cooccurrenceUnavailable(String size) {
    return '未インストール · ダウンロード $size。オンライン関連タグは利用できます。';
  }

  @override
  String get autocomplete_cooccurrenceChecking => 'ローカルデータを確認中…';

  @override
  String autocomplete_cooccurrenceDownloading(
    String downloaded,
    String total,
    String speed,
  ) {
    return 'ダウンロード中 $downloaded / $total · $speed。オンライン結果は利用できます。';
  }

  @override
  String get autocomplete_cooccurrenceVerifying => 'ダウンロード完了。データパックを検証中…';

  @override
  String get autocomplete_cooccurrenceInstalling => 'データベースを安全にインストール・切り替え中…';

  @override
  String autocomplete_cooccurrenceReady(
    String version,
    int count,
    String size,
  ) {
    return 'バージョン $version · $count 組 · ディスク使用量 $size';
  }

  @override
  String autocomplete_cooccurrenceUpdateAvailable(String version) {
    return 'データバージョン $version を利用できます';
  }

  @override
  String autocomplete_cooccurrenceFailed(String reason) {
    return 'ローカルデータを利用できません：$reason。基本補完とオンライン関連タグには影響しません。';
  }

  @override
  String get autocomplete_cooccurrenceErrorNetwork =>
      'ネットワーク接続に失敗しました。後でもう一度お試しください';

  @override
  String get autocomplete_cooccurrenceErrorDiskFull => 'ディスクの空き容量が不足しています';

  @override
  String get autocomplete_cooccurrenceErrorArchive => 'ダウンロードが不完全、または検証に失敗しました';

  @override
  String get autocomplete_cooccurrenceErrorDatabase =>
      'データベースが破損しているか互換性がありません';

  @override
  String get autocomplete_cooccurrenceErrorManifest => '内蔵データマニフェストが無効です';

  @override
  String get autocomplete_cooccurrenceErrorInstall => 'データファイルを書き込み、または置換できません';

  @override
  String get autocomplete_cooccurrenceRemoveTitle => 'ローカル関連タグデータを削除しますか？';

  @override
  String get autocomplete_cooccurrenceRemoveConfirm =>
      '削除するとディスク容量が解放されます。オンライン関連タグは引き続き利用できます。';

  @override
  String get autocomplete_cooccurrenceStopAutoDownload =>
      '次回再インストールされないよう、自動ダウンロードもオフにする';

  @override
  String get autocomplete_cacheTitle => 'オンライン・AI キャッシュ';

  @override
  String get autocomplete_clearDanbooruCache => 'Danbooru キャッシュを消去';

  @override
  String get autocomplete_clearAiCache => 'AI 翻訳キャッシュを消去';

  @override
  String autocomplete_cacheCleared(int count) {
    return 'キャッシュを $count 件消去しました';
  }

  @override
  String get autocomplete_cacheClearFailed =>
      'キャッシュを消去できませんでした。しばらくしてから再試行してください。';

  @override
  String get autocomplete_baseCatalog => '基本 Danbooru カタログ';

  @override
  String autocomplete_catalogStatus(String count, String version) {
    return '$count タグ · データ版 $version';
  }

  @override
  String get autocomplete_zhDictionary => 'ffdkj 簡体字中国語辞書';

  @override
  String autocomplete_zhInstalled(int count, String version) {
    return '$count 件インストール済み · バージョン $version';
  }

  @override
  String get autocomplete_zhNotInstalled => '未インストール（英語補完は利用できます）';

  @override
  String get autocomplete_zhInstallPrompt =>
      '中国語表示と逆引き用の ffdkj 辞書を上流から直接インストールできます。';

  @override
  String get autocomplete_zhErrorMetadataRateLimited =>
      'GitHub へのリクエストが多いため、辞書の更新を確認できません。しばらくしてから再試行してください。';

  @override
  String get autocomplete_zhErrorMetadataAccessDenied =>
      'GitHub が辞書情報の取得を拒否しました。しばらくしてから再試行するか、ネットワークを切り替えてください。';

  @override
  String get autocomplete_zhErrorDownloadAccessDenied =>
      'GitHub が ffdkj 辞書のダウンロードを拒否しました。しばらくしてから再試行するか、ネットワークを切り替えてください。';

  @override
  String get autocomplete_zhErrorNetwork =>
      'ffdkj の GitHub アップストリームに接続できません。ネットワークを確認して再試行してください。';

  @override
  String get autocomplete_zhErrorIntegrity =>
      '辞書の整合性検証に失敗しました。ファイルはインストールされていません。';

  @override
  String get autocomplete_zhErrorUnknown =>
      'ffdkj 辞書の操作に失敗しました。しばらくしてから再試行してください。';

  @override
  String get autocomplete_checkUpdate => '更新を確認';

  @override
  String get autocomplete_update => '更新';

  @override
  String get autocomplete_repair => '修復';

  @override
  String get autocomplete_install => 'インストール';

  @override
  String get autocomplete_remove => '削除';

  @override
  String get autocomplete_removeConfirm =>
      'インストール済みの中国語翻訳辞書を削除しますか？後で再インストールできます。';

  @override
  String get autocomplete_sourceRelated => 'オフライン関連タグ';

  @override
  String get autocomplete_headerTitle => 'タグ補完';

  @override
  String get autocomplete_relatedHeaderTitle => '関連タグ';

  @override
  String get autocomplete_loading => 'ローカルカタログとオンラインタグを検索中…';

  @override
  String get autocomplete_empty => '一致するタグが見つかりません';

  @override
  String get autocomplete_relatedLoading => 'ローカル共起データとオンライン関連タグを検索中…';

  @override
  String get autocomplete_relatedEmpty => '利用可能な関連タグがありません';

  @override
  String autocomplete_relatedMetric(int count, String score) {
    return '共起 $count 回 · Jaccard $score';
  }

  @override
  String get autocomplete_relatedPin => 'このタグを固定して関連タグを連続挿入';

  @override
  String get autocomplete_relatedUnpin => '固定を解除して連鎖候補に戻す';

  @override
  String get autocomplete_statusBase => 'ローカル';

  @override
  String get autocomplete_statusRelated => '共起';

  @override
  String get autocomplete_statusOnlineOnly => 'オンラインのみ';

  @override
  String get autocomplete_statusOnlineOnlyTooltip =>
      'ローカル関連タグデータが未準備のため、Danbooru のオンライン結果のみ表示しています';

  @override
  String get autocomplete_statusDictionary => '翻訳';

  @override
  String get autocomplete_statusOnline => 'オンライン';

  @override
  String get autocomplete_statusAi => 'AI';

  @override
  String get autocomplete_statusReady => '準備完了';

  @override
  String get autocomplete_statusNotInstalled => '未導入';

  @override
  String autocomplete_statusDownloading(int progress) {
    return 'DL $progress%';
  }

  @override
  String get autocomplete_statusUpdateAvailable => '更新あり';

  @override
  String get autocomplete_statusError => 'エラー';

  @override
  String get autocomplete_statusDisabled => 'オフ';

  @override
  String get autocomplete_statusSearching => '検索中';

  @override
  String get autocomplete_statusTranslating => '翻訳中';

  @override
  String autocomplete_aiCacheEntries(int count) {
    return 'AI 翻訳キャッシュ：$count 件';
  }

  @override
  String get autocomplete_openSettings => '補完とデータソース設定を開く';

  @override
  String get randomManager_searchCategories => 'カテゴリ、グループ、タグを検索（Ctrl+F）';

  @override
  String get randomManager_searchCategoriesCompact => 'カテゴリ、グループ、タグを検索';

  @override
  String get randomManager_workspaceTitle => 'ランダムライブラリ';

  @override
  String get randomManager_recipeTitle => '生成レシピ';

  @override
  String get randomManager_recipeSubtitle => '各ステージで意味カテゴリごとの発動確率と抽出範囲を設定します';

  @override
  String get randomManager_inspectorTitle => '生成設定';

  @override
  String get randomManager_previewEmptyDescription =>
      'プロンプトのサンプルを生成して、現在のレシピの出力を確認します。';

  @override
  String get randomManager_category_composition => '構図';

  @override
  String get randomManager_category_camera => 'カメラアングル';

  @override
  String get randomManager_category_framing => 'フレーミング';

  @override
  String get randomManager_category_focus => 'フォーカス';

  @override
  String get randomManager_category_eyeFeature => '目の特徴';

  @override
  String get randomManager_category_hairLength => '髪の長さ';

  @override
  String get randomManager_category_hairTexture => '髪質';

  @override
  String get randomManager_category_bangs => '前髪';

  @override
  String get randomManager_category_skinTone => '肌の色';

  @override
  String get randomManager_category_species => '種族';

  @override
  String get randomManager_category_headwear => '帽子';

  @override
  String get randomManager_category_hairAccessory => '髪飾り';

  @override
  String get randomManager_category_prop => '小道具';

  @override
  String get randomManager_category_effect => 'エフェクト';

  @override
  String get randomManager_category_year => '年代';

  @override
  String get randomManager_category_detail => 'クリエイティブ詳細';

  @override
  String get randomManager_libraryUnavailable => 'ランダムライブラリを利用できません';

  @override
  String get randomManager_noCategoryResults => '一致するカテゴリ、グループ、タグがありません';

  @override
  String get common_share => '共有';

  @override
  String get common_moreActions => 'その他の操作';

  @override
  String get nav_more => 'その他';

  @override
  String get nav_explore => 'ギャラリー';

  @override
  String get image_savedToSystemGallery => 'システムギャラリーに保存しました';

  @override
  String get localGallery_saveToSystemGallery => 'システムギャラリーに保存';

  @override
  String localGallery_saveToSystemGalleryFailed(Object error) {
    return 'システムギャラリーに保存できませんでした: $error';
  }

  @override
  String image_savedAppOnly(Object error) {
    return 'アプリ内ギャラリーには保存しましたが、システムギャラリーに書き出せませんでした: $error';
  }

  @override
  String get image_savedToAppGallery => 'アプリ内ギャラリーに保存しました';

  @override
  String get image_saveAs => '名前を付けて保存…';

  @override
  String get image_saveAsDialogTitle => '画像に名前を付けて保存';

  @override
  String get image_saveAsToFolder => 'フォルダーに保存…';

  @override
  String get image_saveAsFolderDialogTitle => '保存先フォルダーを選択';

  @override
  String image_savedAs(Object path) {
    return '$path に保存しました';
  }

  @override
  String get image_savedAsToChosenLocation => '選択した場所に保存しました';

  @override
  String image_savedAsToFolder(int count, Object path) {
    return '$count 枚の画像を $path に保存しました';
  }

  @override
  String image_savedAsToChosenFolder(int count) {
    return '$count 枚の画像を選択したフォルダーに保存しました';
  }

  @override
  String image_savedAsPartial(int saved, int failed, Object error) {
    return '$saved 枚を保存、$failed 枚が失敗しました: $error';
  }

  @override
  String image_shareFailed(Object error) {
    return '共有に失敗しました: $error';
  }

  @override
  String onlineGallery_savedFiles(int count) {
    return '$count 個のファイルを保存しました';
  }

  @override
  String get statistics_exportJsonHint => 'すべての統計結果と分布データを構造化 JSON として書き出します。';

  @override
  String get statistics_exportCsvHint => 'セクション別の統計を表計算アプリで開ける CSV として書き出します。';

  @override
  String get queue_reorderTask => 'タスクの順序を変更';

  @override
  String get queue_moreTaskActions => 'その他のタスク操作';

  @override
  String get queue_selectTask => 'タスクを選択';

  @override
  String get settings_notificationSoundImportFailed =>
      'サウンドを読み込めませんでした。ファイルを選び直してください。';

  @override
  String get settings_androidManagedStorage =>
      'システムが安全に管理します。エクスポート時に保存先を選択できます';

  @override
  String get settings_importLocalOnnxTaggerFiles =>
      'ONNX モデル、ラベルファイル、ZIP をインポート';

  @override
  String settings_localOnnxFilesImported(int count) {
    return 'モデルファイルを $count 件インポートしました';
  }

  @override
  String settings_localOnnxManagedFiles(int count) {
    return 'アプリストレージ内のモデルファイル: $count 件';
  }

  @override
  String get settings_clearLocalOnnxModelsTitle => 'ローカル ONNX モデルを消去しますか？';

  @override
  String get settings_clearLocalOnnxModelsContent =>
      'この端末にインポートした ONNX モデルとラベルファイルを削除します。';

  @override
  String settings_clearLocalOnnxModelsFailed(Object error) {
    return 'ローカル ONNX モデルの削除に失敗しました: $error';
  }

  @override
  String updateAndroidDownloadedHint(Object version) {
    return 'v$version をダウンロードし、検証が完了しました。Android のシステムインストーラーを開いて更新を続行できます。';
  }

  @override
  String get updateAndroidInstallingHint =>
      'Android のシステムインストーラーを開いています。システムの案内に従って更新を確認してください。';

  @override
  String get updateAndroidInstallConfirmationBody =>
      'Android のシステムインストーラーを開きます。確認後、ローカルデータを消去せずにアプリが更新されます。実行中の生成・ダウンロードタスクが停止する場合があるため、必要な内容を先に保存してください。';

  @override
  String get vibeDetail_setAsCover => '選択した画像をカバーに設定';

  @override
  String vibeDetail_bundleChildParameters(int index) {
    return '子 Vibe $index のインポートパラメーターを表示しています。';
  }

  @override
  String get vibeDetail_bundleDefaultParameters =>
      'Bundle の既定パラメーターを表示しています。下の子項目を選択すると、そのパラメーターを確認できます。';

  @override
  String get vibeDetail_choosePreviewImage => '画像ボタンからプレビューを選択してください';

  @override
  String get cloudSync_title => 'バックアップと復元';

  @override
  String get cloudSync_description =>
      '設定やプロンプトなどを自分の WebDAV または GitHub へプッシュするか、クラウドのバックアップをこのデバイスへプルします。';

  @override
  String get cloudSync_restoringConnection => '接続を復元中';

  @override
  String get cloudSync_restoringConnectionDescription =>
      'この端末に保存されたアカウントを確認しています。再ログインせず、そのままお待ちください。';

  @override
  String get cloudSync_googleDriveUnavailable =>
      'Google Drive はアプリの認可審査が完了していないため、現在利用できません。';

  @override
  String get cloudSync_disconnected => '未接続';

  @override
  String get cloudSync_oneClickDescription =>
      '保存先とアカウント情報を入力します。保存は接続の確認と記憶だけを行い、データのプッシュやプルは行いません。';

  @override
  String get cloudSync_saveConnection => '接続を保存';

  @override
  String get cloudSync_operationInProgress =>
      '別のクラウド同期操作を実行中です。しばらくしてからもう一度お試しください。';

  @override
  String get cloudSync_fillRequiredFields => 'このプロバイダーの必須接続情報を入力してください。';

  @override
  String get cloudSync_advancedSettings => '詳細設定';

  @override
  String get cloudSync_connectionManagement => '保存先の接続';

  @override
  String get cloudSync_chooseBackend => 'バックアップ先';

  @override
  String get cloudSync_chooseBackendDescription =>
      '同期先を選び、アカウントを接続してから同期する内容を選択します。認証情報はこのデバイスの安全なストレージにのみ保存されます。';

  @override
  String cloudSync_oauthDescription(String provider) {
    return '$provider アカウントを接続';
  }

  @override
  String get cloudSync_oauthSystemBrowser =>
      'システムブラウザーで安全にログインします。アプリ内でプロバイダーのパスワードを入力する必要はありません。';

  @override
  String cloudSync_oauthUnavailable(String details) {
    return 'このビルドには OAuth のリリース設定がないため接続できません。次の診断情報を配布元に送ってください：\n$details';
  }

  @override
  String get cloudSync_errorOAuthAuthorizationFailed =>
      'このアプリはクラウドサービスへのアクセスをまだ許可されていません。認証ページの案内を確認して、もう一度お試しください。';

  @override
  String cloudSync_accountConnected(String provider) {
    return '$provider に接続済み';
  }

  @override
  String get cloudSync_connectAccount => 'アカウントを接続';

  @override
  String get cloudSync_changeAccount => 'アカウントを変更';

  @override
  String get cloudSync_connectedAccount => '接続中のアカウント';

  @override
  String get cloudSync_webDavUrl => 'WebDAV URL';

  @override
  String get cloudSync_allowInsecureHttp => '安全でない HTTP を許可';

  @override
  String get cloudSync_allowInsecureHttpWarning =>
      'HTTP では WebDAV 認証情報とバックアップデータがトランスポート暗号化なしで送信されます。信頼できるネットワークでリスクを理解している場合のみ有効にしてください。';

  @override
  String get cloudSync_username => 'ユーザー名';

  @override
  String get cloudSync_password => 'パスワード';

  @override
  String get cloudSync_remotePath => 'バックアップフォルダー';

  @override
  String get cloudSync_githubToken => 'GitHub アクセストークン';

  @override
  String get cloudSync_owner => 'GitHub ユーザーまたは組織';

  @override
  String get cloudSync_repository => 'リポジトリ';

  @override
  String get cloudSync_branch => 'ブランチ（通常は main）';

  @override
  String get cloudSync_operationFailed => 'クラウド同期操作に失敗しました';

  @override
  String get cloudSync_operationCancelled => 'キャンセルしました';

  @override
  String get cloudSync_manualBackupOnly => '手動プッシュとプルのみ';

  @override
  String get cloudSync_manualBackupOnlyDescription =>
      'このサービスでは複数デバイスからの同時変更を安全に処理できません。自動的な統合や上書きは行わず、選択したプッシュまたはプルだけを実行します。';

  @override
  String get cloudSync_chooseBackupContents => 'バックアップ内容を選択';

  @override
  String get cloudSync_backupContentDescription =>
      '復元に必要なデータだけを保存し、画像リソースはアップロード前に圧縮します。';

  @override
  String get cloudSync_lightweightData => '軽量データ（既定）';

  @override
  String get cloudSync_settingsDescription => 'テーマ、生成パラメータ、アプリ設定';

  @override
  String get cloudSync_promptsAndTags => 'プロンプトとタグライブラリ';

  @override
  String get cloudSync_promptsAndTagsDescription => '項目、分類、固定タグ、プリセット';

  @override
  String get cloudSync_tagThumbnails => 'タグライブラリのプレビュー';

  @override
  String get cloudSync_tagThumbnailsDescription => 'アップロード前に圧縮し、原画像は保存しません';

  @override
  String get cloudSync_onlineGallerySettings => 'オンラインギャラリー設定';

  @override
  String get cloudSync_onlineGallerySettingsDescription =>
      'ブラックリスト、フィルター、ユーザー分類';

  @override
  String get cloudSync_onlineGalleryFavorites => 'オンラインギャラリーのお気に入り';

  @override
  String get cloudSync_onlineGalleryFavoritesDescription =>
      'ソース ID と復元に必要な情報のみを保存し、原画像は保存しません';

  @override
  String get cloudSync_galleryAlbums => 'ローカルギャラリーのアルバム';

  @override
  String get cloudSync_galleryAlbumsDescription =>
      'アルバム構造と画像参照のみを保存し、原画像はアップロードしません';

  @override
  String get cloudSync_fixedTagUsage => '固定タグの使用記録';

  @override
  String get cloudSync_fixedTagUsageDescription =>
      '各画像がどの固定タグを使ったかの軽量な記録のみを保存し、画像はアップロードしません';

  @override
  String get cloudSync_optionalResources => '任意のリソース（既定はオフ）';

  @override
  String get cloudSync_vibes => 'Vibe';

  @override
  String get cloudSync_preciseReferences => '精密参照';

  @override
  String get cloudSync_largeResourceDescription =>
      '復元用リソースを含むため、サイズが大幅に増える場合があります';

  @override
  String get cloudSync_neverBackedUp =>
      'クラウド認証情報、キャッシュ、ログ、閲覧履歴、リモートギャラリーの原画像は常に除外されます。';

  @override
  String get cloudSync_restoreDefaults => '既定に戻す';

  @override
  String get cloudSync_saveSelection => '選択を保存';

  @override
  String cloudSync_selectedContentSummary(int count) {
    return '$count 件の内容を選択中';
  }

  @override
  String get cloudSync_rebuildCompactBackup => '古いバックアップを削除して再構築';

  @override
  String get cloudSync_rebuildCompactBackupDescription =>
      '現在のクラウド領域を削除し、現在の選択で新しい軽量バックアップをアップロードします。サービス側の履歴は書き換えません。';

  @override
  String get cloudSync_rebuildCompactBackupConfirm =>
      '現在のクラウドバックアップを削除し、新しい軽量バックアップを直ちにアップロードしますか？元に戻せません。';

  @override
  String get cloudSync_kindSettings => '設定';

  @override
  String get cloudSync_kindPrompts => 'プロンプトとプリセット';

  @override
  String get cloudSync_kindGalleries => 'オンラインギャラリーのお気に入り・分類・フィルター';

  @override
  String get cloudSync_kindLargeFiles => '画像などの大きなファイル';

  @override
  String get cloudSync_agentContentTitle => 'エージェント設定';

  @override
  String get cloudSync_agentSystemPrompt => 'カスタムシステムプロンプト';

  @override
  String get cloudSync_agentSystemPromptDescription =>
      '変更したプロンプトと適用方法を保存します。モデルとアカウント情報はこのデバイスに残ります。';

  @override
  String get cloudSync_skillsBackup => '選択した Skill をバックアップ';

  @override
  String get cloudSync_skillsBackupDescription =>
      'バックアップは既定でオンです。下で選択した Skill だけを保存します。';

  @override
  String get cloudSync_chooseSkills => 'Skill を選択';

  @override
  String cloudSync_skillsSelectedCount(Object count) {
    return '$count 件の Skill を選択中';
  }

  @override
  String cloudSync_missingSelectedSkills(Object count) {
    return '選択中の $count 件は現在利用できません';
  }

  @override
  String get cloudSync_removeMissingSkills => '利用不可の項目を削除';

  @override
  String get cloudSync_searchSkills => 'Skill を検索';

  @override
  String get cloudSync_noSkills => '一致する Skill はありません';

  @override
  String cloudSync_actionFailed(Object error) {
    return '操作に失敗しました：$error';
  }

  @override
  String get cloudSync_errorAuthentication =>
      'ログインの有効期限が切れました。アカウントを再接続してください。';

  @override
  String get cloudSync_errorAuthorization => 'このアカウントにはバックアップ先へのアクセス権がありません。';

  @override
  String get cloudSync_errorNotFound => 'クラウドのバックアップフォルダーまたはファイルが見つかりません。';

  @override
  String get cloudSync_errorConflict =>
      '別のデバイスでクラウドデータが更新されました。最新データを取得してから再試行してください。';

  @override
  String get cloudSync_errorQuota => 'クラウドストレージの空き容量が不足しています。';

  @override
  String get cloudSync_errorPayloadTooLarge =>
      'バックアップファイルの 1 つが許容サイズを超えているため、アップロードできませんでした。';

  @override
  String get cloudSync_errorRateLimited =>
      'ストレージサービスが混み合っているか、リクエストが多すぎます。しばらくしてから再試行してください。';

  @override
  String get cloudSync_errorRedirect => '信頼されていないアドレスへリダイレクトされたため、操作を停止しました。';

  @override
  String get cloudSync_errorInvalidResponse => 'ストレージサービスから検証できないデータが返されました。';

  @override
  String get cloudSync_errorNetwork =>
      'クラウドストレージに接続できません。ネットワークを確認して再試行してください。';

  @override
  String get cloudSync_errorPreviewStale =>
      'プレビュー後にデータが変更されました。更新された変更内容を確認してから続行してください。';

  @override
  String get cloudSync_errorFormat => 'バックアップ形式または整合性の検証に失敗しました。';

  @override
  String get cloudSync_errorLocalFile =>
      'ローカルファイルを読み書きできません。他のプログラムが使用中か、ディスクの空き容量が不足している可能性があります。';

  @override
  String get cloudSync_errorLocalSkill =>
      'この端末の Skill が見つからない、フォルダーを利用できない、または同名の Skill と競合しています。「バックアップ内容を選択」で Skill を確認してください。';

  @override
  String get cloudSync_errorConfiguration => '保存済みの同期設定を読み取れません。';

  @override
  String get cloudSync_errorState => '同期状態が変更されました。操作を再試行してください。';

  @override
  String get cloudSync_errorUnknown => '同期に失敗しました。接続を確認して再試行してください。';

  @override
  String get cloudSync_connectionDetails => '保存先情報';

  @override
  String get cloudSync_backend => '保存サービス';

  @override
  String get cloudSync_deviceName => 'このデバイス';

  @override
  String get cloudSync_lastSync => '最終完了';

  @override
  String get cloudSync_connectedDescription =>
      '接続は正常です。ローカルバックアップのプッシュまたはクラウドデータのプルを実行できます。';

  @override
  String get cloudSync_providerWarning => '保存サービスからのお知らせ';

  @override
  String get cloudSync_warningGoogleDriveWeakCas =>
      'Google Drive はファイル内容のアトミックな条件付き更新を保証できないため、この接続では明示的な手動プッシュとプルのみ利用できます。';

  @override
  String get cloudSync_warningGithubPublicRepository =>
      'この GitHub リポジトリは公開されています。バックアップ内容も公開されるため、非公開データにはプライベートリポジトリを使用してください。';

  @override
  String get cloudSync_warningWebDavWeakCas =>
      'このサーバーは安全な条件付き更新を保証できません。手動バックアップのみ利用でき、後続の書き込みで同じ HEAD が置き換わる可能性があります。';

  @override
  String get cloudSync_warningWebDavUnverifiedCas =>
      'WebDAV 接続の読み取り専用検証は完了しましたが、安全な条件付き書き込みは未検証です。手動プッシュとプルのみ利用できます。';

  @override
  String get cloudSync_githubHistoryRetention => 'GitHub の保存容量について';

  @override
  String get cloudSync_githubHistoryRetentionDescription =>
      'クラウドバックアップを削除しても、GitHub の以前のコミットはリポジトリ容量を使用します。完全に消去するには GitHub で新しいリポジトリを作成してください。';

  @override
  String get cloudSync_upToDate => '接続済み';

  @override
  String get cloudSync_syncing => '転送中';

  @override
  String get cloudSync_paused => '一時停止中';

  @override
  String get cloudSync_syncControls => 'プッシュとプル';

  @override
  String get cloudSync_pushLocal => 'クラウドへプッシュ';

  @override
  String get cloudSync_pullRemote => 'クラウドからプル';

  @override
  String get cloudSync_pushConfirmTitle => 'ローカルデータをプッシュしますか？';

  @override
  String get cloudSync_pushConfirmDescription =>
      '現在のローカルデータから新しいクラウドバックアップを作成し、クラウドの現在バージョンをこのバックアップに切り替えます。';

  @override
  String get cloudSync_pause => '一時停止';

  @override
  String get cloudSync_resume => '再開';

  @override
  String get cloudSync_cancel => 'キャンセル';

  @override
  String get cloudSync_progress => '進行状況';

  @override
  String get cloudSync_metricsDetails => '技術的な詳細';

  @override
  String get cloudSync_metricsElapsed => '合計時間';

  @override
  String get cloudSync_metricsRequests => 'サービスへのリクエスト';

  @override
  String get cloudSync_metricsRead => '受信済み';

  @override
  String get cloudSync_metricsWritten => '送信済み';

  @override
  String get cloudSync_metricsHashPasses => '整合性チェック';

  @override
  String get cloudSync_metricsPayloadReads => 'ペイロード読み取り回数';

  @override
  String get cloudSync_metricsLocalRead => 'ローカル読み取り';

  @override
  String get cloudSync_metricsLocalWritten => 'ローカル書き込み';

  @override
  String get cloudSync_metricsFlushes => 'ディスクフラッシュ';

  @override
  String get cloudSync_stage => '現在の進行状況';

  @override
  String get cloudSync_objects => '処理済み';

  @override
  String get cloudSync_reusedObjects => '再利用した未変更項目';

  @override
  String get cloudSync_bytes => '転送済み';

  @override
  String get cloudSync_stagePreparing => '準備中';

  @override
  String get cloudSync_stageScanning => '選択したデータを確認中';

  @override
  String get cloudSync_stageHashing => 'ローカル内容を検証中';

  @override
  String get cloudSync_stageDownloading => 'ダウンロード中';

  @override
  String get cloudSync_stageVerifying => 'ダウンロードしたデータを検証中';

  @override
  String get cloudSync_stageMerging => '変更を整理中';

  @override
  String get cloudSync_stageReusing => '未変更データを再利用中';

  @override
  String get cloudSync_stageUploading => 'アップロード中';

  @override
  String get cloudSync_stageCommitting => 'バックアップを公開中';

  @override
  String get cloudSync_stageApplying => '変更を保存中';

  @override
  String get cloudSync_stageSaving => '復元状態を保存中';

  @override
  String get cloudSync_stageRetryWaiting => '再試行を待機中';

  @override
  String get cloudSync_stageRollingBack => '元の状態に復元中';

  @override
  String get cloudSync_stageCompleted => '完了';

  @override
  String get cloudSync_stageWorking => '処理中';

  @override
  String get cloudSync_snapshotHistory => '以前のバックアップ';

  @override
  String get cloudSync_snapshotHistoryDescription =>
      '復元前に変更内容を確認できます。現在のデータがすぐに上書きされることはありません。';

  @override
  String get cloudSync_noSnapshots => '復元できるバックアップはまだありません。';

  @override
  String cloudSync_backupItemCount(int count) {
    return '$count 件の内容';
  }

  @override
  String get cloudSync_previewRestore => '確認して復元';

  @override
  String get cloudSync_restorePreviewTitle => '復元前の確認';

  @override
  String get cloudSync_restorePreviewDescription =>
      '追加・変更・削除される内容を確認します。確定するまで現在のデータは変更されません。';

  @override
  String get cloudSync_mergePreviewTitle => '統合内容の確認';

  @override
  String get cloudSync_mergePreviewDescription =>
      'このデバイスとクラウドのデータが異なります。変更内容と残すバージョンを確認してください。確定するまでデータは変更されません。';

  @override
  String get cloudSync_previewAwaitingConfirmation => '先に以下の変更内容を確認してください。';

  @override
  String get cloudSync_previewDeletesTitle => 'このデバイスの内容が削除されます';

  @override
  String cloudSync_previewDeletesDescription(Object count) {
    return '復元するとこのデバイスから $count 件が削除されます。意図した変更か確認してください。';
  }

  @override
  String cloudSync_previewCounts(
    Object added,
    Object modified,
    Object deleted,
  ) {
    return '追加 $added・変更 $modified・削除 $deleted';
  }

  @override
  String get cloudSync_previewNoChanges => '適用する変更はありません。';

  @override
  String get cloudSync_confirmMerge => '変更を適用';

  @override
  String get cloudSync_syncControlsDescription =>
      'プルの前にこのデバイスと比較します。上書きや削除が必要な場合は一覧から選択できます。';

  @override
  String get cloudSync_pullReviewTitle => 'プル前の確認';

  @override
  String get cloudSync_pullReviewDescription =>
      'クラウドとこのデバイスで異なる内容があります。更新する項目を選ぶまで、このデバイスは変更されません。';

  @override
  String get cloudSync_reviewOpen => '確認して選択';

  @override
  String get cloudSync_cancelPull => 'プルを中止';

  @override
  String get cloudSync_cancelRestore => '復元を中止';

  @override
  String get cloudSync_reviewPullTitle => '更新する内容を選択';

  @override
  String get cloudSync_reviewRestoreTitle => '復元する内容を選択';

  @override
  String get cloudSync_reviewPullHint =>
      'チェックした項目はクラウドの版になり、チェックしない項目はこのデバイスの版を残します。このデバイスで変更した内容とすべての削除は、最初はチェックされていません。';

  @override
  String get cloudSync_reviewRestoreHint =>
      'チェックした項目はバックアップの版に戻り、チェックしない項目はこのデバイスの版を残します。未プッシュの変更とすべての削除は、最初はチェックされていません。';

  @override
  String get cloudSync_reviewBaseLostHint =>
      'この端末の同期記録が破損しているため、どちら側で変更されたか判別できません。変更と削除は既定では選択されません。この端末で削除した項目は新規として表示されるので、不要なものは選択を外してください。';

  @override
  String get cloudSync_reviewSearch => '名前や内容を検索';

  @override
  String get cloudSync_reviewAllKinds => 'すべて';

  @override
  String cloudSync_reviewSelectedCount(int selected, int total) {
    return '$selected / $total 件を選択中';
  }

  @override
  String get cloudSync_reviewRestoreDefaults => '選択を初期状態に戻す';

  @override
  String get cloudSync_reviewNoMatches => '一致する項目はありません';

  @override
  String get cloudSync_reviewCompare => '両方の内容を比較';

  @override
  String get cloudSync_reviewKeepAll => 'このデバイスの版をすべて残す';

  @override
  String cloudSync_reviewPullCount(int count) {
    return '$count 件を更新';
  }

  @override
  String cloudSync_reviewRestoreCount(int count) {
    return '$count 件を復元';
  }

  @override
  String get cloudSync_reviewLocal => 'このデバイス';

  @override
  String get cloudSync_reviewBackup => 'バックアップ';

  @override
  String get cloudSync_pullUpToDate => 'このデバイスはすでにクラウドと一致しています';

  @override
  String cloudSync_pullApplied(int count) {
    return 'クラウドから $count 件を更新しました';
  }

  @override
  String get cloudSync_restoreUpToDate => 'このデバイスはすでにこのバックアップと一致しています';

  @override
  String cloudSync_restoreApplied(int count) {
    return '$count 件を復元しました';
  }

  @override
  String get cloudSync_reviewKeptAll => 'このデバイスの内容をそのまま残しました';

  @override
  String cloudSync_reviewKeptEdited(int count) {
    return '選択中に変更された $count 件は、このデバイスの版を残しました';
  }

  @override
  String get cloudSync_changeOverwrite => '上書き';

  @override
  String get cloudSync_changeDelete => '削除';

  @override
  String get cloudSync_changeAdd => '追加';

  @override
  String get cloudSync_originCloudEdited => 'クラウドで更新';

  @override
  String get cloudSync_originLocalEdited => 'このデバイスだけで変更';

  @override
  String get cloudSync_originBothEdited => '両方で変更';

  @override
  String get cloudSync_originNeverSynced => '比較できる同期記録なし';

  @override
  String get cloudSync_originCloudDeleted => 'クラウドで削除済み';

  @override
  String get cloudSync_originOnlyLocal => 'このデバイスにのみ存在';

  @override
  String get cloudSync_originCloudDeletedLocalEdited => 'クラウドで削除、このデバイスで変更';

  @override
  String get cloudSync_originNotInCloud => 'クラウドにない';

  @override
  String get cloudSync_originLocalDeleted => 'このデバイスで削除済み';

  @override
  String get cloudSync_originLocalDeletedCloudEdited => 'このデバイスで削除、クラウドで更新';

  @override
  String get cloudSync_originNotInBackup => 'このバックアップにない';

  @override
  String get cloudSync_originUnpushed => '未プッシュの変更あり';

  @override
  String get cloudSync_valueDiffers => '内容が異なります（表示できません）';

  @override
  String get cloudSync_valueNone => 'なし';

  @override
  String get cloudSync_valuePresent => 'あり';

  @override
  String get cloudSync_valueYes => 'はい';

  @override
  String get cloudSync_valueNo => 'いいえ';

  @override
  String get cloudSync_valueOn => 'オン';

  @override
  String get cloudSync_valueOff => 'オフ';

  @override
  String get cloudSync_categoryTagLibrary => 'タグライブラリ';

  @override
  String get cloudSync_categoryTagFavorites => 'お気に入りのタグ';

  @override
  String get cloudSync_categoryTagTemplates => 'タグテンプレート';

  @override
  String get cloudSync_categoryAssistants => 'アシスタントとエージェント';

  @override
  String get cloudSync_itemUntitled => '名称なし';

  @override
  String cloudSync_itemCategory(String name) {
    return 'カテゴリ: $name';
  }

  @override
  String cloudSync_itemFixedTagLink(String names) {
    return 'リンク: $names';
  }

  @override
  String get cloudSync_itemSelectedPreset => '使用中のプリセット';

  @override
  String get cloudSync_itemAssistantRules => 'プロンプトアシスタントのルール';

  @override
  String get cloudSync_itemCodexAccess => '法典のレーティング設定';

  @override
  String get cloudSync_itemCodexFilters => '法典の閲覧フィルター';

  @override
  String get cloudSync_itemOrder => '並び順';

  @override
  String get cloudSync_itemTheme => 'テーマ';

  @override
  String get cloudSync_itemGenerationDefaults => '生成パラメータ';

  @override
  String get cloudSync_itemPromptEditing => 'プロンプト入力';

  @override
  String get cloudSync_itemTagLibraryView => 'タグライブラリの表示';

  @override
  String get cloudSync_itemWatermark => '透かし';

  @override
  String get cloudSync_itemTagData => 'タグデータの更新';

  @override
  String get cloudSync_itemOther => 'その他の内容';

  @override
  String get cloudSync_fieldName => '名前';

  @override
  String get cloudSync_fieldContent => '内容';

  @override
  String get cloudSync_fieldDescription => '説明';

  @override
  String get cloudSync_fieldNotes => 'メモ';

  @override
  String get cloudSync_fieldTags => 'タグ';

  @override
  String get cloudSync_fieldCategory => 'カテゴリ';

  @override
  String get cloudSync_fieldFavorite => 'お気に入り';

  @override
  String get cloudSync_fieldPreview => 'サムネイル';

  @override
  String get cloudSync_fieldWeight => '重み';

  @override
  String get cloudSync_fieldPosition => '位置';

  @override
  String get cloudSync_fieldEnabled => '有効';

  @override
  String get cloudSync_fieldType => '種類';

  @override
  String get cloudSync_fieldStrength => '強度';

  @override
  String get cloudSync_fieldFidelity => '忠実度';

  @override
  String get cloudSync_fieldImageCount => '画像数';

  @override
  String get cloudSync_fieldCover => 'カバー';

  @override
  String get cloudSync_fieldFile => 'ファイル';

  @override
  String get cloudSync_fieldRules => 'ルール';

  @override
  String get cloudSync_fieldOther => 'その他の情報';

  @override
  String get cloudSync_ffdkjIntentTitle => '辞書設定が見つかりました';

  @override
  String get cloudSync_ffdkjIntentDescription =>
      '別のデバイスに ffdkj 中国語辞書がインストールされています。辞書ファイルはクラウド経由では転送されません。';

  @override
  String get cloudSync_ffdkjInstallWarning =>
      'ffdkj の公式配布元から中国語辞書をダウンロードしてインストールしますか？';

  @override
  String get cloudSync_clearInstallIntent => '今回はインストールせず通知を消去';

  @override
  String get cloudSync_deleteRemoteNamespace => 'クラウドバックアップを削除';

  @override
  String get cloudSync_deleteRemoteNamespaceDescription =>
      'このサービスに Aaalice が保存したすべてのバックアップを削除します。このデバイスのデータは削除されません。';

  @override
  String get cloudSync_deleteRemoteConfirm =>
      'クラウドバックアップをすべて削除しますか？このデバイスのデータは保持されます。';

  @override
  String get cloudSync_disconnect => '接続を解除';

  @override
  String get cloudSync_disconnectDescription =>
      'このデバイスに保存した接続を削除し、クラウドの既存バックアップは保持します。';

  @override
  String get cloudSync_disconnectConfirm =>
      'このデバイスの接続を解除しますか？クラウドの既存バックアップは保持されます。';

  @override
  String get cloudSync_confirm => '確認';

  @override
  String get cloudSync_conflictCenter => '内容が一致しません';

  @override
  String get cloudSync_conflictDescription =>
      '同じ内容がこのデバイスとクラウドの両方で変更されました。残すバージョンを選択してください。';

  @override
  String get cloudSync_needsConflictResolution => '残す内容を選択してください';

  @override
  String get cloudSync_deferredConflictWarning => '未選択の内容があります。すべて選ぶと続行できます。';

  @override
  String get cloudSync_applyAll => 'すべて選択：';

  @override
  String get cloudSync_base => '前回の保存';

  @override
  String get cloudSync_local => 'このデバイス';

  @override
  String get cloudSync_remote => 'クラウド';

  @override
  String get cloudSync_chooseLocal => 'このデバイスの版を残す';

  @override
  String get cloudSync_chooseRemote => 'クラウドの版を残す';

  @override
  String get cloudSync_keepBoth => '両方を保持';

  @override
  String get cloudSync_largeBinaryKeepBothDefault =>
      '大きなファイルはデータ損失を防ぐため、既定で両方の版を残します。';

  @override
  String get settings_agent => 'エージェント';

  @override
  String get agentSettings_subtitle =>
      'チャットモデル、ツール権限、Web 接続、システムプロンプト、Skills を管理します。';

  @override
  String get agentSettings_readingAppearance => '読みやすさと密度';

  @override
  String get agentSettings_readingTextSize => '閲覧文字サイズ';

  @override
  String get agentSettings_readingTextSizeDescription =>
      'エージェントパネルだけに適用し、全体の文字倍率に重ねて調整します。';

  @override
  String get agentSettings_density => '表示密度';

  @override
  String get agentSettings_densityDescription =>
      '快適はタッチ領域と余白を保ち、コンパクトはデスクトップで多くの情報を表示します。';

  @override
  String get agentSettings_densityComfortable => '快適';

  @override
  String get agentSettings_densityCompact => 'コンパクト';

  @override
  String get agentSettings_chatPlacement => 'チャットの配置';

  @override
  String get agentSettings_chatPlacementDescription =>
      'ワイド表示でのみ有効です。狭い画面では全画面チャットのままです。';

  @override
  String get agentSettings_dockLayout => '右パネルのレイアウト';

  @override
  String get agentSettings_dockLayoutDescription =>
      '切り替えでは右パネルにチャットか履歴の一方を表示し、分割では両方を同時に表示します。';

  @override
  String get agentSettings_dockExclusive => '切り替え';

  @override
  String get agentSettings_dockStacked => '上下に分割';

  @override
  String get agentSettings_dockSideBySide => '左右に分割';

  @override
  String get agentSettings_floatingWindow => 'チャットをフローティングウィンドウで表示';

  @override
  String get agentSettings_floatingWindowDescription =>
      'フローティングウィンドウはすべてのページに常駐し、移動とサイズ変更ができます。有効にすると右パネルには履歴のみ表示されます。';

  @override
  String get agentSettings_chatModel => 'チャットモデル';

  @override
  String get agentSettings_providerModel => 'プロバイダー / モデル';

  @override
  String get agentSettings_modelManagedInIntegrations =>
      'プロバイダー、API キー、モデルは「連携 → モデルサービス」で管理します。';

  @override
  String get agentSettings_manageProviders => 'プロバイダーを管理';

  @override
  String get agentSettings_noModel =>
      '利用可能なチャットモデルがありません。先に「連携 → モデルサービス」でプロバイダーとモデルを追加してください。';

  @override
  String get agentSettings_pendingMatch => '照合待ち';

  @override
  String get agentSettings_contextWindow => 'コンテキストウィンドウ（トークン）';

  @override
  String agentSettings_contextWindowKnown(String value) {
    return '空欄なら内蔵値 $value を使用します。中継サービスや独自デプロイで実際の値が異なる場合はここで上書きしてください。';
  }

  @override
  String get agentSettings_contextWindowUnknown =>
      'このモデルは内蔵カタログに未収録のため、ウィンドウを自動判定できません。未入力のままではコンテキスト使用量を表示できず、圧縮も実行できません。';

  @override
  String get agentSettings_contextWindowUnknownHint => '例：128000';

  @override
  String get agentSettings_contextWindowReset => '内蔵値に戻す';

  @override
  String get agentSettings_contextWindowInvalid =>
      '1 から 20000000 までの整数を入力してください';

  @override
  String get agentSettings_toolPermission => 'ツール権限';

  @override
  String get agentSettings_permissionSafe => '安全';

  @override
  String get agentSettings_permissionSafeDescription =>
      '読み取り専用および低リスクの操作だけを実行します。';

  @override
  String get agentSettings_permissionAsk => '機密操作の前に確認';

  @override
  String get agentSettings_permissionAskDescription =>
      '既定。ファイル書き込みや画像生成などの前に確認します。';

  @override
  String get agentSettings_permissionFull => 'フルアクセス';

  @override
  String get agentSettings_permissionFullDescription =>
      'ワークスペース外のファイルとツールの直接実行を許可します。保存済みデータの削除と Anlas の消費は引き続き確認します。信頼できるタスクにのみ使用してください。';

  @override
  String get agentSettings_permissionAutopilot => '全自動';

  @override
  String get agentSettings_permissionAutopilotDescription =>
      'フルアクセスのすべての権限に加え、生成など Anlas を消費する操作も直接実行します。1 回の消費が保護モードの高コストしきい値に達した場合と、保存済みデータの削除のみ確認します。無人のバッチ作業向けです。';

  @override
  String get agentSettings_autopilotConfirmTitle => '全自動をオンにしますか？';

  @override
  String agentSettings_autopilotConfirmThreshold(Object threshold) {
    return '生成、インペイント、キューの開始など Anlas を消費する操作は、毎回確認せずに直接実行されます。1 回の推定消費が $threshold Anlas（保護モードの高コストしきい値）に達した場合と、保存済みデータの削除は引き続き確認します。';
  }

  @override
  String get agentSettings_autopilotConfirmUnlimited =>
      '生成、インペイント、キューの開始など Anlas を消費する操作は、毎回確認せずに直接実行されます。保護モードの高コスト警告がオフのため、金額にかかわらず直接消費されます。保存済みデータの削除は引き続き確認します。';

  @override
  String get agentSettings_autopilotConfirmAction => 'オンにする';

  @override
  String get agentSettings_webPreference => 'Web 接続設定';

  @override
  String get agentSettings_webEnabled => 'エージェントによる Web ツールの使用を許可';

  @override
  String get agentSettings_webDescription =>
      '有効にすると公開ページを検索・閲覧できます。無効にすると実行時ツールから Web 機能が削除されます。';

  @override
  String get agentSettings_systemPrompt => 'システムプロンプト';

  @override
  String get agentSettings_edit => '編集';

  @override
  String get agentSettings_previewFinalPrompt => '最終プロンプトをプレビュー';

  @override
  String get agentSettings_systemPromptDescription =>
      '希望する動作を自然な言葉で記入してください。プレースホルダーは不要です。作業ディレクトリ、Web の利用可否、Skills、アプリの実行ルールは自動で追加されます。送信内容全体をプレビューできます。';

  @override
  String get agentSettings_promptModeAppend => '指示を追加';

  @override
  String get agentSettings_promptModeAppendDescription =>
      '推奨：組み込みの本文を維持し、希望を追加します。空欄なら組み込みの本文を使用します。';

  @override
  String get agentSettings_promptModeOverride => '本文を置換';

  @override
  String get agentSettings_promptModeOverrideDescription =>
      '以下の内容で組み込みの本文を置き換え、役割、作業方針、応答スタイルをカスタマイズします。作業ディレクトリ、Skills、アプリの実行ルールは引き続き自動で追加され、構造化されたツール定義も通常どおり送信されます。';

  @override
  String get agentSettings_systemPromptHint =>
      '例：最初に簡潔な結論を示し、プロンプト編集前に影響を説明する。';

  @override
  String get agentSettings_restoreDefault => '既定に戻す';

  @override
  String get agentSettings_promptSaved => 'システムプロンプトを保存しました';

  @override
  String get agentSettings_discardPromptTitle => '未保存のシステムプロンプトを破棄しますか？';

  @override
  String get agentSettings_discardPromptBody => 'このセクションを離れると未保存の変更は失われます。';

  @override
  String get agentSettings_keepEditing => '編集を続ける';

  @override
  String get agentSettings_discardChanges => '変更を破棄';

  @override
  String get agentSettings_importProfile => '設定をインポート';

  @override
  String get agentSettings_exportProfile => '設定をエクスポート';

  @override
  String get agentSettings_profilePrivacy =>
      'このファイルには API キー、トークン、チャット履歴、ローカルパスは含まれません。';

  @override
  String get agentSettings_profilePending =>
      '未導入のモデルや Skill を利用可能とは表示しません。設定は導入後に有効になるまで保持されます。';

  @override
  String get agentSettings_reloadSkills => '再スキャン';

  @override
  String get agentSettings_importSkills => 'ZIP からインポート';

  @override
  String get agentSettings_exportSkills => '選択した Skills をエクスポート';

  @override
  String get agentSettings_searchSkills => '名前または説明を検索';

  @override
  String get agentSettings_filterAll => 'すべて';

  @override
  String get agentSettings_filterEnabled => '有効';

  @override
  String get agentSettings_filterDisabled => '無効';

  @override
  String agentSettings_skillEnabledCount(int enabled, int total) {
    return '有効 $enabled/$total';
  }

  @override
  String get agentSettings_diagnostics => '診断';

  @override
  String get agentSettings_noMatchingSkill => '一致する Skill はありません';

  @override
  String get agentSettings_noDiagnostics => '診断上の問題はありません';

  @override
  String get agentSettings_skillExplicitOnly =>
      'この Skill はユーザーが明示的に呼び出す場合のみ利用でき、モデル向け一覧には表示されません';

  @override
  String get agentSettings_exportPrivacy =>
      '明示的に選択した Skill のみをエクスポートします。.env、鍵、トークン、Git、依存フォルダーは除外されます。';

  @override
  String get agentSettings_continueExport => 'エクスポートを続行';

  @override
  String get agentSettings_install => 'インストール';

  @override
  String get agentSettings_apply => '適用';

  @override
  String agentSettings_operationFailed(String error) {
    return '操作に失敗しました：$error';
  }

  @override
  String get agentSettings_skillsTitle => 'Skills';

  @override
  String get agentSettings_skillsSourceHint =>
      '現在の画像プロジェクト内の Skill は自動的に有効になります。Pi ユーザーとユーザー共通の Skill は、手動で有効にした場合のみ使用されます。';

  @override
  String get agentSettings_skillTransfer => 'インポートまたはエクスポート';

  @override
  String get agentSettings_skillsRescanned => 'Skills を再スキャンしました';

  @override
  String agentSettings_skillScanFailed(String error) {
    return '再スキャンに失敗しました：$error';
  }

  @override
  String get agentSettings_exportSkillsTitle => 'Skills をエクスポート';

  @override
  String get agentSettings_skillsExported => 'Skills をエクスポートしました';

  @override
  String get agentSettings_skillZipReadFailed => 'ZIP ファイルを読み取れませんでした';

  @override
  String get agentSettings_confirmSkillsImport => 'Skills のインポートを確認';

  @override
  String agentSettings_skillArchiveStats(int files, int bytes) {
    return '$files ファイル · $bytes バイト';
  }

  @override
  String get agentSettings_skillConflictReplace =>
      '同名の Skill があります。置き換えるには選択してください。';

  @override
  String get agentSettings_skillConflictUnsafe =>
      '対象はファイル、リンク、または特殊なエンティティのため置き換えできません。';

  @override
  String get agentSettings_skillsInstalled => 'Skills をインストールしました';

  @override
  String agentSettings_skillShadowed(String name) {
    return '$name は優先度の高いソースに上書きされています';
  }

  @override
  String agentSettings_preferredSource(String source) {
    return '優先ソース：$source';
  }

  @override
  String get agentSettings_sourceWorkspace => '現在の画像プロジェクト';

  @override
  String get agentSettings_sourcePiUser => 'Pi ユーザー';

  @override
  String get agentSettings_sourceCommonUser => 'ユーザー共通';

  @override
  String get agentSettings_exportProfileTitle => 'エージェント設定をエクスポート';

  @override
  String get agentSettings_profileExported => 'エージェント設定をエクスポートしました';

  @override
  String get agentSettings_profileReadFailed => '設定ファイルを読み取れませんでした';

  @override
  String get agentSettings_confirmProfileImport => 'エージェント設定のインポートを確認';

  @override
  String get agentSettings_profileNoChanges => '現在の設定は変更されません';

  @override
  String agentSettings_profileChanges(String changes) {
    return '変更：$changes';
  }

  @override
  String get agentSettings_listSeparator => '、';

  @override
  String get agentSettings_pendingPreferences => '保留中の設定';

  @override
  String agentSettings_missingModel(String model) {
    return '現在利用できないモデル：$model';
  }

  @override
  String agentSettings_missingSkill(String skill) {
    return '現在利用できない Skill：$skill';
  }

  @override
  String get agentSettings_profileImported => 'エージェント設定をインポートしました';

  @override
  String get settings_derivativeSubtitle =>
      '元画像を変更せず、モザイクや透かしを入れたコピーをローカルで作成します。両方を同時に使えます。';

  @override
  String get settings_derivativeEnable => '透かし・モザイクツールを有効にする';

  @override
  String get settings_derivativeEnableHint => '画像メニュー、詳細画面、複数選択の操作に項目を表示します。';

  @override
  String get settings_derivativeAddWatermark => '既定で透かしを追加';

  @override
  String get settings_derivativeAddWatermarkHint =>
      '編集画面を開いたとき、保存済みの透かしを最初から入れます。コピーごとにオフにもできます。';

  @override
  String get settings_derivativePickImages => '処理する画像を選択…';

  @override
  String get settings_derivativeEditDefaults => '既定のスタイルを編集';

  @override
  String get settings_derivativeConfigMigrated =>
      '古い透かし・モザイク設定を更新しました。現在の既定スタイルを保存して確定してください。';

  @override
  String get settings_derivativeConfigCorrupted =>
      '透かし・モザイク設定を読み込めませんでした。安全な既定値を表示しています。保存すると破損データを置き換えます。';

  @override
  String get derivative_preserveMetadata => 'コピーにメタデータを保持';

  @override
  String get derivative_preserveMetadataHint =>
      'オフでは PNG テキスト、EXIF、NovelAI ステルス情報、プロンプト、シードを削除します。オンでは対応する元メタデータを新しい PNG に安全に書き戻します。';

  @override
  String get settings_watermarkLayoutByOrientation => '画像の向き別にレイアウトを記憶';

  @override
  String get settings_watermarkLayoutByOrientationHint =>
      '文字とスタイルを共有し、縦・正方形・横の配置を個別に保存します。';

  @override
  String get derivative_action => '透かし・モザイク…';

  @override
  String get derivative_actionDownload => 'ダウンロードして透かし・モザイク…';

  @override
  String get derivative_editorTitle => '透かし・モザイク';

  @override
  String get derivative_toolMosaic => 'モザイク';

  @override
  String get derivative_toolWatermark => '透かし';

  @override
  String get derivative_addWatermark => '透かしを追加';

  @override
  String get derivative_addWatermarkHint =>
      'オフにするとコピーに透かしは入りません。調整した透かしのスタイルは残ります。';

  @override
  String get derivative_skipWatermark => 'この画像には透かしを入れない';

  @override
  String get derivative_applyRegionsToAll => 'この領域をすべての画像に適用';

  @override
  String get derivative_sharedStyleHint =>
      'スタイルは全画像で共通です。領域と「透かしを入れない」は画像ごとに設定します。';

  @override
  String derivative_imagePosition(int current, int total) {
    return '$total 枚中 $current 枚目';
  }

  @override
  String get derivative_output => '出力';

  @override
  String get watermark_textLayer => 'テキスト';

  @override
  String get watermark_logoLayer => 'ロゴ';

  @override
  String get watermark_enableLayer => 'レイヤーを表示';

  @override
  String get watermark_text => 'ウォーターマーク文字';

  @override
  String get watermark_alignment => '文字揃え';

  @override
  String get editor_colorHex => '16 進カラー値';

  @override
  String get editor_colorSaturationBrightness => '彩度と明度';

  @override
  String get editor_colorHue => '色相';

  @override
  String get watermark_alignLeft => '左揃え';

  @override
  String get watermark_alignCenter => '中央揃え';

  @override
  String get watermark_alignRight => '右揃え';

  @override
  String get watermark_font => 'フォント';

  @override
  String get watermark_color => '文字色';

  @override
  String get watermark_chooseLogo => 'ロゴを選択';

  @override
  String get watermark_replaceLogo => 'ロゴを変更';

  @override
  String get watermark_logoMissing => '保存済みロゴが見つかりません。保存前に再選択してください。';

  @override
  String get watermark_logoImportFailed =>
      'ロゴを読み込めませんでした。対応サイズ内の有効な静止 PNG、JPEG、または WebP 画像を選択してください。';

  @override
  String get watermark_opacity => '不透明度';

  @override
  String get watermark_size => 'サイズ';

  @override
  String get watermark_letterSpacing => '文字間隔';

  @override
  String get watermark_stroke => 'アウトライン';

  @override
  String get watermark_shadow => '柔らかい影';

  @override
  String get watermark_margin => '余白';

  @override
  String get watermark_anchor => 'アンカー';

  @override
  String get watermark_anchorTopLeft => '左上';

  @override
  String get watermark_anchorTopCenter => '上中央';

  @override
  String get watermark_anchorTopRight => '右上';

  @override
  String get watermark_anchorCenterLeft => '左中央';

  @override
  String get watermark_anchorCenter => '中央';

  @override
  String get watermark_anchorCenterRight => '右中央';

  @override
  String get watermark_anchorBottomLeft => '左下';

  @override
  String get watermark_anchorBottomCenter => '下中央';

  @override
  String get watermark_anchorBottomRight => '右下';

  @override
  String get watermark_layerArrangement => 'レイヤー配置';

  @override
  String get watermark_arrangementIndependent => '個別';

  @override
  String get watermark_arrangementHorizontal => '横にグループ化';

  @override
  String get watermark_arrangementVertical => '縦にグループ化';

  @override
  String get watermark_zOrder => '選択レイヤーを前面へ';

  @override
  String get watermark_ratioOriginal => '元画像';

  @override
  String get watermark_ratioPortrait => '縦';

  @override
  String get watermark_ratioSquare => '正方形';

  @override
  String get watermark_ratioLandscape => '横';

  @override
  String get watermark_layoutUniversal => '共通レイアウト';

  @override
  String get watermark_content => '透かしの内容';

  @override
  String get watermark_placement => 'サイズと位置';

  @override
  String get watermark_layoutPortrait => '縦画像レイアウト';

  @override
  String get watermark_layoutSquare => '正方形レイアウト';

  @override
  String get watermark_layoutLandscape => '横画像レイアウト';

  @override
  String get derivative_saveDefaults => '既定に設定';

  @override
  String get derivative_defaultsSaved => '既定のスタイルを更新しました';

  @override
  String get derivative_saveCopy => 'コピーを保存';

  @override
  String derivative_saveCopies(int count) {
    return '$count 枚のコピーを保存';
  }

  @override
  String get derivative_nothingToSave =>
      '保存する内容がありません。モザイク領域を描くか、透かしをオンにしてください。';

  @override
  String get derivative_previewFailed => 'モザイクのプレビューを作成できませんでした。';

  @override
  String get derivative_copyTitle => 'この画像は処理済みのコピーです';

  @override
  String derivative_copyContent(String applied) {
    return '適用済み：$applied。このコピーで続けると処理が重なります。元画像からやり直す場合は、モザイクと透かしをもう一度設定します。';
  }

  @override
  String get derivative_originalMissing =>
      '関連付けられた元画像が元の場所にありません。やり直すには選び直してください。';

  @override
  String get derivative_redoFromOriginal => '元画像からやり直す';

  @override
  String get derivative_continueOnCopy => 'このコピーで続ける';

  @override
  String derivative_unredactedTitle(int count) {
    return 'モザイクのない画像が $count 枚あります';
  }

  @override
  String derivative_unredactedWatermarked(int count) {
    return 'うち $count 枚には透かしだけが入ります。';
  }

  @override
  String derivative_unredactedSkipped(int count) {
    return 'うち $count 枚は処理がないため、コピーを作成しません。';
  }

  @override
  String get derivative_saveAnyway => 'このまま保存';

  @override
  String get derivative_watermarkUnavailable => '透かしをまだ追加できません';

  @override
  String get derivative_saveRedactionOnly => 'モザイクだけ保存';

  @override
  String get derivative_saved => 'コピーを保存しました';

  @override
  String get derivative_openCopy => '開く';

  @override
  String get watermark_noLayer => '保存前にテキストまたはロゴを有効にしてください。';

  @override
  String get derivative_failed => 'コピーを作成できませんでした。画像を確認して再試行してください。';

  @override
  String get derivative_systemGalleryFailed =>
      'コピーは Aaalice に保存されましたが、システムギャラリーに追加できませんでした。';

  @override
  String get derivative_galleryIndexFailed =>
      'コピーは保存されましたが、ギャラリーを更新できませんでした。ギャラリーを開き直して再試行してください。';

  @override
  String get derivative_chooseOriginal => '元画像を選択';

  @override
  String get watermark_dragHint =>
      '選択したレイヤーをドラッグします。矢印キーで微調整し、Shift キーで大きく移動します。';

  @override
  String get derivative_moveLeft => '左へ移動';

  @override
  String get derivative_moveRight => '右へ移動';

  @override
  String get derivative_moveUp => '上へ移動';

  @override
  String get derivative_moveDown => '下へ移動';

  @override
  String get derivative_sourceLoadFailed =>
      'この画像を開けませんでした。有効な静止 PNG、JPEG、WebP、または BMP 画像であることを確認して、もう一度お試しください。';

  @override
  String get watermark_autoPlacement => '自動配置';

  @override
  String get watermark_autoPlacementHint =>
      '設定したアンカーを優先します。別の隅のほうが明らかに空いている場合は、ウォーターマーク全体をそちらへ反転します。';

  @override
  String get watermark_autoPlacementKept => '自動配置：優先位置のまま';

  @override
  String get watermark_autoPlacementMirroredHorizontal => '自動配置：左右反転';

  @override
  String get watermark_autoPlacementMirroredVertical => '自動配置：上下反転';

  @override
  String get watermark_autoPlacementMirroredBoth => '自動配置：対角へ移動';

  @override
  String get watermark_autoAnalyzing => '画像を解析中…';

  @override
  String get watermark_autoAnalysisFailed =>
      '画像を解析できなかったため、プレビューには自動調整が反映されていません。保存時に再解析します。';

  @override
  String get watermark_autoTone => '自動グレースケール';

  @override
  String get watermark_autoToneTextHint =>
      'テキスト下の背景の明るさからグレーを選び、アウトラインと影は反対側のグレーにします。';

  @override
  String get watermark_autoToneLogoHint =>
      'ロゴを下の背景の明るさに合わせたグレーに変換し、ロゴ自体の濃淡は保ちます。';

  @override
  String get watermark_toneContrast => '明暗差';

  @override
  String get watermark_colorFromAutoTone => '色は自動グレースケールで決まります';

  @override
  String get promptAssistant_responseTimeoutTitle => '応答待機タイムアウト';

  @override
  String get promptAssistant_responseTimeoutDescription =>
      '画像からのプロンプト作成、最適化、翻訳、キャラクター置換、カスタム書き換えで共通です。既定は5分。応答が遅いモデルでは延長でき、いつでもキャンセルできます。接続タイムアウトとエージェントチャットには影響しません。';

  @override
  String get tagMode_label => 'タグモード';

  @override
  String get tagMode_enter => 'タグモードに切り替え';

  @override
  String get tagMode_exit => 'テキストモードに切り替え';

  @override
  String get tagMode_add => 'タグを追加…';

  @override
  String get tagMode_missingTranslation => '翻訳なし';

  @override
  String get tagMode_translationFailed => '翻訳失敗 · 再試行';

  @override
  String get tagMode_loadingTranslation => '翻訳を検索中…';

  @override
  String get tagMode_invalidSyntax => '構文が未完成です。編集を完了してから並べ替えや重みの調整を行ってください';

  @override
  String get tagMode_enable => '有効にする';

  @override
  String get tagMode_deleteTags => 'タグを削除';

  @override
  String get tagMode_disable => '無効にする';

  @override
  String get tagMode_cut => '切り取り';

  @override
  String get tagMode_movePrevious => '前へ移動';

  @override
  String get tagMode_moveNext => '後ろへ移動';

  @override
  String get tagMode_moveFirst => '先頭に移動';

  @override
  String get tagMode_moveLast => '末尾に移動';

  @override
  String get tagMode_copyEffective => '有効なプロンプトをコピー';

  @override
  String get tagMode_weight => '重み';

  @override
  String get tagMode_mixedWeights => '複数の重み';

  @override
  String get tagMode_dictionaryMissing => '中国語の翻訳にはローカル辞書が必要です。タグは引き続き編集できます。';

  @override
  String get tagMode_dictionaryAction => '辞書設定を開く';

  @override
  String get tagMode_group => 'プロンプトグループ';

  @override
  String get tagMode_drag => 'タグを長押ししてドラッグで並べ替え';

  @override
  String get settings_mosaicRememberStyle => '最後のスタイルを記憶';

  @override
  String get settings_mosaicRememberStyleHint => '最後に保存した効果設定を次回も使用します。';

  @override
  String get derivative_defaultsTitle => '透かし・モザイクの既定スタイル';

  @override
  String get derivative_sourceMissing => '画像ファイルが見つかりません';

  @override
  String get derivative_sourceMissingHint => 'ファイルが元の場所にありません。画像を選び直して続けられます。';

  @override
  String get mosaic_drawTool => 'マスク描画ツール';

  @override
  String get mosaic_shapeRectangle => '矩形';

  @override
  String get mosaic_shapeEllipse => '楕円';

  @override
  String get mosaic_shapeBrush => 'ブラシ';

  @override
  String get mosaic_drawHint =>
      'プレビューの空白部分をドラッグして追加します。領域をドラッグして移動し、角のハンドルでサイズを変更できます。';

  @override
  String get mosaic_addRegion => '領域を追加';

  @override
  String get mosaic_fullImage => '画像全体';

  @override
  String get mosaic_clearAll => 'すべて消去';

  @override
  String get mosaic_effect => '処理効果';

  @override
  String get mosaic_effectPixelate => 'モザイク';

  @override
  String get mosaic_effectBlur => 'ぼかし';

  @override
  String get mosaic_effectSolid => '単色塗り';

  @override
  String get mosaic_pixelSize => 'ブロックサイズ';

  @override
  String get mosaic_blurStrength => 'ぼかし強度';

  @override
  String get mosaic_opacity => '効果の不透明度';

  @override
  String get mosaic_color => '塗りつぶし色';

  @override
  String get mosaic_cornerRadius => '角の丸み';

  @override
  String get mosaic_brushSize => 'ブラシサイズ';

  @override
  String get mosaic_invertMask => '領域の外側を処理';

  @override
  String get mosaic_invertMaskHint => 'マスクを反転し、選択領域を見える状態にして外側を処理します。';

  @override
  String get mosaic_showLabels => '領域番号を表示';

  @override
  String get mosaic_regions => '領域';

  @override
  String get mosaic_selectedRegion => '選択中の領域';

  @override
  String get mosaic_noRegions => '領域がありません。プレビュー上でドラッグするか、上のボタンで追加してください。';

  @override
  String get mosaic_regionEnabled => 'この領域を有効化';

  @override
  String get mosaic_regionLocked => 'この領域をロック';

  @override
  String get mosaic_positionX => '横位置';

  @override
  String get mosaic_positionY => '縦位置';

  @override
  String get mosaic_width => '幅';

  @override
  String get mosaic_height => '高さ';

  @override
  String get mosaic_duplicate => '複製';

  @override
  String get mosaic_delete => '領域を削除';

  @override
  String get mosaic_keyboardHint =>
      'キー操作：矢印で移動、Shift+矢印で高速移動、Deleteで削除、Ctrl+Dで複製、Ctrl+Z/Yで元に戻す・やり直す。';

  @override
  String get mosaic_canvasHint => '空白部分で描画できます。領域は選択、移動、サイズ変更、ロック、複製、無効化が可能です。';

  @override
  String get derivative_saving => '保存中…';

  @override
  String get imageBatch_title => '一括処理';

  @override
  String get imageBatch_upscaleTitle => '一括拡大';

  @override
  String get imageBatch_enhanceTitle => '一括 DLSSNR 画像強化';

  @override
  String get imageBatch_watermarkTitle => '一括 透かし・モザイク';

  @override
  String get imageBatch_toolsMenu => '画像処理';

  @override
  String get imageBatch_output => '結果は別ファイルとしてローカルライブラリに保存され、元の画像は変わりません。';

  @override
  String get imageBatch_outputWithHistory =>
      '結果は別ファイルとしてローカルライブラリに保存され、履歴にも追加されます。元の画像は変わりません。';

  @override
  String imageBatch_leftOutOfHistory(int count) {
    return '$count 枚の結果は履歴に追加されず、ローカルライブラリにのみ保存されました。履歴がいっぱいの場合は、最も古い画像を先に保存してください。';
  }

  @override
  String imageBatch_cost(int cost) {
    return '推定消費: $cost Anlas';
  }

  @override
  String get imageBatch_costFree => 'Opus の無料範囲内のため、Anlas は消費しません';

  @override
  String get imageBatch_costCalculating => '費用を計算中…';

  @override
  String imageBatch_skippedSources(int count) {
    return '$count 枚は読み込めないか、NovelAI の拡大サイズ上限を超えているため処理されません。';
  }

  @override
  String get imageBatch_oneByOneNotice =>
      'NovelAI はリクエストごとに人の操作を求めているため、1 回のクリックで拡大するのは 1 枚だけです。';

  @override
  String get imageBatch_allowContinuous => '自動連続を許可…';

  @override
  String get imageBatch_continuousNotice =>
      '自動連続が許可されているため、1 枚ずつ続けて送信します。エラーが起きるとその時点で止まり、自動で再送することはありません。';

  @override
  String imageBatch_start(int count) {
    return '$count 枚を処理';
  }

  @override
  String get imageBatch_startFirst => '最初の 1 枚を拡大';

  @override
  String get imageBatch_next => '次の 1 枚を拡大';

  @override
  String get imageBatch_stop => '停止';

  @override
  String get imageBatch_stopping => '停止しています…';

  @override
  String get imageBatch_stoppingAfterCurrent => 'リクエストは送信済みです。この画像の完了後に停止します…';

  @override
  String imageBatch_progress(int done, int total) {
    return '$done / $total 枚完了';
  }

  @override
  String imageBatch_failedCount(int count) {
    return '$count 枚失敗';
  }

  @override
  String imageBatch_remainingCount(int count) {
    return '未処理 $count 枚';
  }

  @override
  String get imageBatch_closeHint =>
      'このパネルを閉じても処理は続きます。ナビゲーションの「一括処理」からいつでも確認できます。';

  @override
  String imageBatch_continueRemaining(int count) {
    return '残り $count 枚を続行';
  }

  @override
  String imageBatch_retryFailed(int count) {
    return '失敗した $count 枚を再試行';
  }

  @override
  String get imageBatch_discardRest => '残りは処理しない';

  @override
  String get imageBatch_statusPending => '待機中';

  @override
  String get imageBatch_statusRunning => '処理中…';

  @override
  String imageBatch_statusSaved(int width, int height) {
    return '保存済み · $width × $height';
  }

  @override
  String imageBatch_waitingForInterval(int seconds) {
    return '生成間隔のため、あと $seconds 秒待機します';
  }

  @override
  String imageBatch_finishedToast(String title, int count) {
    return '$title：$count 枚をローカルライブラリに保存しました';
  }

  @override
  String imageBatch_pausedToast(String title, int done, int total) {
    return '$title：$done / $total 枚完了。「一括処理」を開いて確認または続行できます。';
  }

  @override
  String get imageBatch_alreadyRunning => '一括処理が進行中です。完了または停止してから新しく開始してください。';

  @override
  String get imageBatch_unsavedResults =>
      '前回の一括処理に保存できていない結果があります。保存を再試行するか、「残りは処理しない」を選んでください。';

  @override
  String get imageBatch_saveFailed =>
      '結果をライブラリに書き込めませんでした。再試行すると再処理せずに保存だけやり直します。';

  @override
  String get imageBatch_sourceUnreadable => 'この画像ファイルを読み込めませんでした';

  @override
  String get imageBatch_sourceTooLarge => 'NovelAI の拡大サイズ上限を超えています';

  @override
  String get imageBatch_noResult => '拡大結果を取得できませんでした';

  @override
  String get promptAssistant_concurrencyMode => '同時リクエストモード';

  @override
  String get promptAssistant_concurrencyAuto => '自動';

  @override
  String get promptAssistant_concurrencyManual => '手動';

  @override
  String get promptAssistant_concurrencyCount => '最大同時リクエスト数';

  @override
  String get promptAssistant_concurrencyInvalid => '1 以上の整数を入力してください';

  @override
  String get promptAssistant_concurrencyAutoDescription =>
      '同時リクエスト数 5 から開始し、応答に応じて自動調整します。このプロバイダーのすべてのプロンプトアシスタントタスクで上限を共有します。';

  @override
  String get promptAssistant_thinkingLevel => '思考レベル';

  @override
  String get promptAssistant_thinkingDefault => 'モデルの既定値';

  @override
  String get promptAssistant_configureReasoning => '推論を設定';

  @override
  String get promptAssistant_reasoningFormat => '推論パラメーターの形式';

  @override
  String get promptAssistant_reasoningLevelFormat => 'レベル';

  @override
  String get promptAssistant_reasoningBudgetFormat => 'トークン予算';

  @override
  String get promptAssistant_reasoningAdaptiveFormat => '適応型';

  @override
  String get promptAssistant_reasoningRejectedHint =>
      '「モデルの既定値」に戻してから再試行してください。';

  @override
  String get promptAssistant_thinkingUnavailable =>
      '調整可能な思考レベルが確認できないため、モデルの既定動作を使用します。';

  @override
  String get promptAssistant_thinkingReset =>
      '保存されたレベルはこのモデルでは使用できないため、既定値を使用します。';

  @override
  String get promptAssistant_thinkingEnabled => 'オン';

  @override
  String get userQuestion_title => '質問に回答';

  @override
  String get userQuestion_waiting => '回答待ち';

  @override
  String userQuestion_progress(int current, int total) {
    return '質問 $current / $total';
  }

  @override
  String get userQuestion_review => '回答を確認';

  @override
  String get userQuestion_previous => '前の質問';

  @override
  String get userQuestion_next => '次へ';

  @override
  String get userQuestion_submit => '回答を送信';

  @override
  String get userQuestion_custom => '自由入力';

  @override
  String get userQuestion_customDescription => 'ご希望の方針や条件を入力してください';

  @override
  String get userQuestion_recommended => 'おすすめ';

  @override
  String userQuestion_timeout(String time) {
    return '$time 後にすべての推奨選択肢を自動送信します。';
  }

  @override
  String get userQuestion_notification => 'エージェントから質問があります。会話を開いて回答してください。';

  @override
  String get userQuestion_notificationUnavailable =>
      '質問通知を表示できません。システムの通知権限を確認してください。';

  @override
  String agentTool_resultCount(String kind, int count) {
    String _temp0 = intl.Intl.selectLogic(kind, {
      'results': '$count 件の結果',
      'sites': '$count サイトから取得',
      'read': '$count 文字を読み取り',
      'displayed': '$count 枚の画像を表示',
      'inspected': '$count 枚の画像を確認',
      'pendingPreview': '保留中のタスクを $count 件取得',
      'failedPreview': '失敗したタスクを $count 件取得',
      'prepared': '$count 件のタスクを準備、確認待ち',
      'retried': '$count 件を再キュー',
      'updatedText': 'テキストを更新：$count 文字',
      'tags': '$count 件のタグを取得',
      'entries': '$count 件の項目を取得',
      'categories': '$count 件のカテゴリを取得',
      'sources': '$count 件のソースを取得',
      'images': '$count 枚の画像を取得',
      'characters': '$count 人のキャラクターを取得',
      'skills': '$count 件のスキルを読み込み',
      'diagnostics': '$count 件の診断を取得',
      'other': '$count 件を取得',
    });
    return '$_temp0';
  }

  @override
  String get agentTool_resultTruncated => '内容は切り詰められています';

  @override
  String get dlss_activate => 'このバージョンに切り替え';

  @override
  String get dlss_automatic => '生成後に自動強化';

  @override
  String get dlss_automaticHint => '既定ではオフ。生成完了後、履歴と自動保存の前に強化します。';

  @override
  String get dlss_color => 'NR の色の寄与';

  @override
  String get dlss_current => '使用中';

  @override
  String get dlss_openPage => 'DLSSNR ページを開く';

  @override
  String get dlss_description => 'ローカルで画像を強化し、ランタイムと既定値を管理します。';

  @override
  String get dlss_detail => '出力ブレンド';

  @override
  String get dlss_enabled => 'DLSS 強化を有効にする';

  @override
  String get dlss_failed => 'DLSS 強化に失敗しました。元画像は保持されています';

  @override
  String get dlss_install => 'インストールして使用';

  @override
  String get dlss_installed => 'インストール済み';

  @override
  String get dlss_intensity => 'NR 全体強度';

  @override
  String get dlss_latest => '最新の安定版';

  @override
  String get dlss_noReleases => 'インストール可能なバージョンがありません。一覧を更新してください。';

  @override
  String get dlss_notInstalled => '未インストール';

  @override
  String get dlss_original => '元画像';

  @override
  String get dlss_prerelease => 'プレリリース';

  @override
  String get dlss_previewHint =>
      'パラメーターを調整して実行します。毎回元画像から処理し、保存時は新しいファイルを作成して最新の結果として履歴に追加します。';

  @override
  String get dlss_result => '強化結果';

  @override
  String get dlss_run => '強化を実行';

  @override
  String get dlss_running => 'DLSS 強化を実行中…';

  @override
  String get dlss_runtime => 'ランタイムのバージョン';

  @override
  String get dlss_saveCopy => '強化画像を別名保存';

  @override
  String get dlss_source =>
      '公開 video2dlssnr Release から完全版をダウンロードし、必要なファイルを抽出して実際の強化テストを行います。';

  @override
  String get dlss_structure => '構造の強度';

  @override
  String get dlss_style => 'スタイル';

  @override
  String get dlss_styleCinematic => 'シネマティック';

  @override
  String get dlss_styleDefault => '既定';

  @override
  String get dlss_styleNatural => 'ナチュラル';

  @override
  String get dlss_title => 'DLSSNR 画像強化';

  @override
  String get dlss_tone => '照明と色調の強度';

  @override
  String get dlss_advanced => '詳細パラメーター';

  @override
  String get dlss_cancelled => '強化をキャンセルしました。元画像は保持されています';

  @override
  String get dlss_checking => '検出中';

  @override
  String get dlss_detect => '再検出';

  @override
  String get dlss_diskUsage => 'インストール済み容量';

  @override
  String get dlss_driver => 'ドライバー';

  @override
  String get dlss_environment => '実行環境';

  @override
  String get dlss_gpuAutomatic => '利用可能な GPU を自動選択';

  @override
  String get dlss_initializationFailed => '強化の初期化に失敗しました。診断情報を確認してください';

  @override
  String get dlss_invalidComponents =>
      'ランタイムが破損または変更されています。切り替えまたは再インストールしてください';

  @override
  String get dlss_loadingReleases => 'バージョン一覧を取得中…';

  @override
  String get dlss_maintenance => '試用と管理';

  @override
  String get dlss_menu => 'DLSSNR 画像強化…';

  @override
  String get dlss_missingRuntime => '先にランタイムをインストールしてください';

  @override
  String get dlss_noGpu => '利用可能な NVIDIA D3D12 デバイスがありません';

  @override
  String get dlss_notChecked => '未検出';

  @override
  String get dlss_ready => '実際の強化テストに成功';

  @override
  String get dlss_tryImage => 'ローカル画像で試す';

  @override
  String get dlss_unknown => '不明';

  @override
  String get dlss_downloading => 'コンポーネントをダウンロード中…';

  @override
  String get dlss_extracting => 'コンポーネントを検証・展開中…';

  @override
  String get dlss_probing => 'GPU 強化をテスト中…';

  @override
  String get dlss_activating => 'インストールを完了中…';

  @override
  String get dlss_diagnostics => '診断の詳細';

  @override
  String get dlss_operationFailed => '操作に失敗しました。診断の詳細を確認して再試行してください';

  @override
  String get dlss_downloadFailed => 'ダウンロードに失敗しました。接続を確認して再試行してください';

  @override
  String get dlss_operationCancelled => '操作をキャンセルしました';

  @override
  String get dlss_disabled => '強化が無効です。設定で有効にしてください';

  @override
  String get dlss_timeout => '強化がタイムアウトしました。再試行するか GPU を確認してください';

  @override
  String get dlss_outOfMemory => 'GPU メモリが不足しています。他の GPU アプリを閉じて再試行してください';

  @override
  String get dlss_saveFailed => '保存に失敗しました。画像フォルダーと空き容量を確認してください';

  @override
  String get dlss_compareHint =>
      '比較画像はフル解像度で読み込み、最初はウィンドウに合わせて表示します。100% で等倍表示し、画像をドラッグして移動、分割線をドラッグして比較できます。';

  @override
  String get dlss_skin => '肌の構造の強度';

  @override
  String get dlss_modelDefault => 'モデル既定値';

  @override
  String get dlss_autoMask => '自動マスク';

  @override
  String get dlss_styleHint =>
      'サイズを変えずにランタイムのスタイル 0 / 1 / 2 を選択します。「デフォルト・ナチュラル・シネマティック」は上流の名称を使用しており、公式 Model A/B/C との対応は未検証です。';

  @override
  String get dlss_intensityHint =>
      'NR 全体の効果を 0～1 で調整します。0 は NR 効果なし、1 は最大強度です。現在のランタイムでは 1 を超えても出力は同じです。SR 拡大と出力ブレンドは別の設定です。';

  @override
  String get dlss_detailHint =>
      'NR の効果全体を調整します。質感のディテールだけを制御するものではありません。0 は NR 入力（SR 有効時は拡大後の画像）を保持し、1 は色の混合設定に従って強化結果を適用します。1 を超えると差分を増幅し、過剰な表現や歪みが生じる場合があります。';

  @override
  String get dlss_colorHint =>
      '0 は強化後の明暗と元画像の色相を使い、1 は強化後の色を使います。低いほど元画像の配色に近づきます。';

  @override
  String get dlss_structureHint =>
      '通常のシャープ化とは異なり、材質の質感、局所的な陰影、構造の変化を調整します。1 が基準で、通常のスライダー範囲は 0～2 です。1 を超えても効果がありますが、高い値では粒状感、色ずれ、細部の乱れが生じる場合があります。';

  @override
  String get dlss_toneHint =>
      '広い範囲の照明、明暗、色の変化を調整します。1 が基準で、通常のスライダー範囲は 0～2 です。一定の明るさやコントラストの調整ではありません。0 でも構造の効果は残り、元画像と完全に同じ色になるとは限りません。';

  @override
  String get dlss_skinHint =>
      '自動マスクが識別した領域の肌の構造を調整します。自動マスクが必要です。-1 はモデルの既定値、0 以上は明示的な強度です。負の値はすべて既定値になります。現在のランタイムでは自動マスクをオフにすると出力に影響しません。';

  @override
  String get dlss_autoMaskHint =>
      'モデル内部の領域マスクと肌の構造の調整を有効にします。識別された領域は現在プレビューできません。オフにすると局所的な効果が変わる場合がありますが、NR 全体は無効になりません。';

  @override
  String get dlss_invalidNumber => 'このパラメーターで使用できる有効な数値を入力してください。';

  @override
  String get dlss_scale => 'SR 拡大倍率';

  @override
  String get dlss_scaleHint =>
      'DLSS SR で拡大してから NR を適用します。既定は 2 倍、1 倍は SR をスキップし、元のサイズで NR のみ実行します。小数を入力できます。出力の各辺は 16384 ピクセル以内で、実際の上限は GPU メモリに依存します。';

  @override
  String get dlss_finalizing => 'NR 完了・比較画像を準備中…';

  @override
  String get dlss_processing => '処理';

  @override
  String get dlss_appearance => '仕上がり';

  @override
  String get dlss_parameterPreset => 'パラメータープリセット';

  @override
  String get dlss_managePresets => 'プリセットを管理';

  @override
  String get dlss_createPreset => '新しいプリセットとして保存';

  @override
  String get dlss_savePreset => 'このプリセットに保存';

  @override
  String get dlss_renamePreset => 'プリセット名を変更';

  @override
  String get dlss_presetName => 'プリセット名';

  @override
  String get dlss_invalidPresetName => '既存のカスタムプリセットと重複しない名前を入力してください。';

  @override
  String get dlss_deletePresetHint => 'このカスタムプリセットを削除しますか？現在のパラメーター調整は保持されます。';

  @override
  String get dlss_draftSaved => '調整済み · 現在の値は自動保存されます';

  @override
  String get dlss_builtinPreset => '内蔵 · 読み取り専用。調整後に別名で保存できます';

  @override
  String get dlss_customPreset => 'カスタムプリセット';

  @override
  String get dlss_restorePreset => 'このプリセットを復元';

  @override
  String get dlss_presetSoft => 'ソフト';

  @override
  String get dlss_presetLight => '元の色を保つ強化';

  @override
  String get dlss_presetNatural => 'ナチュラル';

  @override
  String get dlss_presetCinema => 'シネマ';

  @override
  String get dlss_presetMaterial => '質感と光';

  @override
  String get dlss_presetCrisp => 'ディテール';

  @override
  String get dlss_presetVivid => '鮮やか';

  @override
  String get dlss_detailAndColor => '出力ブレンド';

  @override
  String get dlss_localAdjustments => '局所調整';

  @override
  String get dlss_modelStrengths => 'モデル強度';

  @override
  String get dlss_modelSwitches => 'モデルオプション';

  @override
  String get dlss_activation => '有効化と自動処理';

  @override
  String settings_subscriptionExpiresOn(DateTime date) {
    final intl.DateFormat dateDateFormat = intl.DateFormat.yMMMd(localeName);
    final String dateString = dateDateFormat.format(date);

    return 'メンバーシップ有効期限：$dateString';
  }

  @override
  String get nav_switchToLightMode => 'ライトに切替';

  @override
  String get nav_switchToDarkMode => 'ダークに切替';

  @override
  String get settings_themeMode => 'テーマモード';

  @override
  String get settings_themeModeLight => 'ライト';

  @override
  String get settings_themeModeDark => 'ダーク';

  @override
  String get settings_themeModeSystem => 'システム';

  @override
  String get settings_lightTheme => 'ライトテーマ';

  @override
  String get settings_darkTheme => 'ダークテーマ';

  @override
  String get settings_selectLightTheme => 'ライトテーマを選択';

  @override
  String get settings_selectDarkTheme => 'ダークテーマを選択';
}
