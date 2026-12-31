import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/storage_keys.dart';
import '../../core/storage/local_storage_service.dart';
import '../../core/watermark/watermark_logo_service.dart';
import '../../data/models/watermark/watermark_settings.dart';

class WatermarkSettingsState {
  const WatermarkSettingsState({
    required this.configuration,
    this.localLogoPath,
    this.loadIssue,
  });

  final WatermarkSettings configuration;
  final String? localLogoPath;
  final WatermarkSettingsLoadIssue? loadIssue;
}

final watermarkLogoServiceProvider = Provider<WatermarkLogoService>(
  (ref) => const WatermarkLogoService(),
);

/// 默认水印 logo 是否已丢失；随启用状态与路径变化重新探测，不在 build 内做文件 IO。
final watermarkLocalLogoMissingProvider = FutureProvider<bool>((ref) async {
  final (enabled, path) = ref.watch(
    watermarkSettingsProvider.select(
      (state) => (state.configuration.logoStyle.enabled, state.localLogoPath),
    ),
  );
  if (!enabled) return false;
  if (path == null || path.isEmpty) return true;
  try {
    return !await File(path).exists();
  } on FileSystemException {
    return true;
  }
});

final watermarkSettingsProvider =
    NotifierProvider<WatermarkSettingsNotifier, WatermarkSettingsState>(
      WatermarkSettingsNotifier.new,
    );

class WatermarkSettingsNotifier extends Notifier<WatermarkSettingsState> {
  LocalStorageService get _storage => ref.read(localStorageServiceProvider);

  @override
  WatermarkSettingsState build() {
    final encoded = _storage.getSetting<Object?>(StorageKeys.watermarkConfigV1);
    final result = WatermarkSettings.decode(encoded is String ? encoded : null);
    final storedLogoPath = _storage.getSetting<Object?>(
      StorageKeys.watermarkLogoPathV1,
    );
    return WatermarkSettingsState(
      configuration: result.settings,
      localLogoPath: storedLogoPath is String && storedLogoPath.isNotEmpty
          ? storedLogoPath
          : null,
      loadIssue: encoded == null || encoded is String
          ? result.issue
          : WatermarkSettingsLoadIssue.corrupted,
    );
  }

  Future<void> saveDefaults([WatermarkSettings? configuration]) =>
      _persistConfiguration(configuration ?? state.configuration);

  /// 只存水印样式；编辑器打开后启用或元数据开关可能已经改过，不能用旧值盖回去。
  Future<void> saveStyle(WatermarkSettings style) => _persistConfiguration(
    style.copyWith(
      enabled: state.configuration.enabled,
      preserveMetadata: state.configuration.preserveMetadata,
    ),
  );

  Future<void> updateConfiguration(WatermarkSettings configuration) async {
    if (state.loadIssue != null) return;
    await _persistConfiguration(configuration);
  }

  Future<void> _persistConfiguration(WatermarkSettings configuration) async {
    final normalized = WatermarkSettings.decode(
      configuration.encode(),
    ).settings;
    await _storage.setSetting(
      StorageKeys.watermarkConfigV1,
      normalized.encode(),
    );
    state = WatermarkSettingsState(
      configuration: normalized,
      localLogoPath: state.localLogoPath,
    );
  }

  Future<void> updateLocalLogoPath(String path) async {
    if (path.isEmpty) {
      await clearLocalLogoPath();
      return;
    }
    await _storage.setSetting(StorageKeys.watermarkLogoPathV1, path);
    state = WatermarkSettingsState(
      configuration: state.configuration,
      localLogoPath: path,
      loadIssue: state.loadIssue,
    );
  }

  Future<void> clearLocalLogoPath() async {
    final previousPath = state.localLogoPath;
    if (previousPath != null) {
      await ref.read(watermarkLogoServiceProvider).deleteManaged(previousPath);
    }
    await _storage.deleteSetting(StorageKeys.watermarkLogoPathV1);
    state = WatermarkSettingsState(
      configuration: state.configuration,
      loadIssue: state.loadIssue,
    );
  }
}
