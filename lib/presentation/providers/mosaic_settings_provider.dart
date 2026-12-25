import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/storage_keys.dart';
import '../../core/storage/local_storage_service.dart';
import '../../data/models/mosaic/mosaic_settings.dart';

class MosaicSettingsState {
  const MosaicSettingsState({required this.configuration, this.loadIssue});

  final MosaicSettings configuration;
  final MosaicSettingsLoadIssue? loadIssue;
}

final mosaicSettingsProvider =
    NotifierProvider<MosaicSettingsNotifier, MosaicSettingsState>(
      MosaicSettingsNotifier.new,
    );

class MosaicSettingsNotifier extends Notifier<MosaicSettingsState> {
  LocalStorageService get _storage => ref.read(localStorageServiceProvider);

  @override
  MosaicSettingsState build() {
    final encoded = _storage.getSetting<Object?>(StorageKeys.mosaicConfigV1);
    final result = MosaicSettings.decode(encoded is String ? encoded : null);
    return MosaicSettingsState(
      configuration: result.settings,
      loadIssue: encoded == null || encoded is String
          ? result.issue
          : MosaicSettingsLoadIssue.corrupted,
    );
  }

  Future<void> saveDefaults([MosaicSettings? configuration]) =>
      _persistConfiguration(configuration ?? state.configuration);

  /// 只存打码样式；编辑器打开后启用或元数据开关可能已经改过，不能用旧值盖回去。
  Future<void> saveStyle(MosaicSettings style) => _persistConfiguration(
    style.copyWith(
      enabled: state.configuration.enabled,
      preserveMetadata: state.configuration.preserveMetadata,
    ),
  );

  /// 保存副本后顺手记住样式；原配置读不出来时要留给用户确认，不能顺手盖掉。
  Future<void> rememberStyle(
    MosaicSettings style, {
    required bool keepsMask,
  }) async {
    final MosaicSettingsState(:configuration, :loadIssue) = state;
    if (loadIssue != null) return;
    await saveStyle(
      keepsMask ? style.copyWith(invertMask: configuration.invertMask) : style,
    );
  }

  Future<void> updateConfiguration(MosaicSettings configuration) async {
    if (state.loadIssue != null) return;
    await _persistConfiguration(configuration);
  }

  Future<void> _persistConfiguration(MosaicSettings configuration) async {
    final normalized = MosaicSettings.decode(configuration.encode()).settings;
    await _storage.setSetting(StorageKeys.mosaicConfigV1, normalized.encode());
    state = MosaicSettingsState(configuration: normalized);
  }
}
