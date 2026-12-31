import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/storage_keys.dart';
import '../../core/derivatives/derivative_kind.dart';
import '../../core/storage/local_storage_service.dart';
import '../../data/models/mosaic/mosaic_settings.dart';
import '../../data/models/watermark/watermark_settings.dart';
import 'mosaic_settings_provider.dart';
import 'watermark_settings_provider.dart';

/// 水印与打码共用的开关。
class DerivativeToolsSettings {
  const DerivativeToolsSettings({
    required this.enabled,
    required this.addsWatermark,
    required this.preservesMetadata,
  });

  /// 两个工具原本各有一套开关：任一开启都视为启用，元数据以更保守的一方为准。
  ///
  /// [paused] 是停用前开着的工具，停用期间仍如实显示“默认添加水印”的选择。
  factory DerivativeToolsSettings.merge(
    WatermarkSettings watermark,
    MosaicSettings mosaic, {
    Set<DerivativeKind> paused = const {},
  }) => DerivativeToolsSettings(
    enabled: watermark.enabled || mosaic.enabled,
    addsWatermark:
        watermark.enabled ||
        (!mosaic.enabled && paused.contains(DerivativeKind.watermark)),
    preservesMetadata: switch ((watermark.enabled, mosaic.enabled)) {
      (true, false) => watermark.preserveMetadata,
      (false, true) => mosaic.preserveMetadata,
      _ => watermark.preserveMetadata && mosaic.preserveMetadata,
    },
  );

  final bool enabled;

  /// 打开编辑器时水印是否默认带上。
  final bool addsWatermark;
  final bool preservesMetadata;

  @override
  bool operator ==(Object other) =>
      other is DerivativeToolsSettings &&
      other.enabled == enabled &&
      other.addsWatermark == addsWatermark &&
      other.preservesMetadata == preservesMetadata;

  @override
  int get hashCode => Object.hash(enabled, addsWatermark, preservesMetadata);
}

final derivativeToolsSettingsProvider =
    NotifierProvider<DerivativeToolsSettingsNotifier, DerivativeToolsSettings>(
      DerivativeToolsSettingsNotifier.new,
    );

/// 仍写回原来的两份设置：旧版本与云同步按各自的那份读取。
class DerivativeToolsSettingsNotifier
    extends Notifier<DerivativeToolsSettings> {
  LocalStorageService get _storage => ref.read(localStorageServiceProvider);

  @override
  DerivativeToolsSettings build() => DerivativeToolsSettings.merge(
    ref.watch(watermarkSettingsProvider.select((s) => s.configuration)),
    ref.watch(mosaicSettingsProvider.select((s) => s.configuration)),
    paused: _readPaused(),
  );

  Future<void> setEnabled(bool value) async {
    if (value == state.enabled) return;
    if (value) {
      final paused = _readPaused();
      final watermark = paused.contains(DerivativeKind.watermark);
      final mosaic = paused.contains(DerivativeKind.mosaic);
      await _write(watermark: watermark, mosaic: mosaic || !watermark);
    } else {
      await _storage.setSetting(StorageKeys.derivativePausedToolsV1, [
        if (state.addsWatermark) DerivativeKind.watermark.name,
        if (_mosaic.enabled) DerivativeKind.mosaic.name,
      ]);
      await _write(watermark: false, mosaic: false);
    }
  }

  /// 两份都关等于停用，不加水印时由打码那份留住“已启用”。
  Future<void> setAddsWatermark(bool value) =>
      _write(watermark: value, mosaic: _mosaic.enabled || !value);

  Future<void> setPreservesMetadata(bool value) =>
      _write(preservesMetadata: value);

  MosaicSettings get _mosaic => ref.read(mosaicSettingsProvider).configuration;

  Set<DerivativeKind> _readPaused() {
    final stored = _storage.getSetting<Object?>(
      StorageKeys.derivativePausedToolsV1,
    );
    return {
      if (stored is List)
        for (final kind in DerivativeKind.values)
          if (stored.contains(kind.name)) kind,
    };
  }

  /// 元数据开关总是两份一起写：只改一份会让另一份的旧值在合并时冒出来。
  Future<void> _write({
    bool? watermark,
    bool? mosaic,
    bool? preservesMetadata,
  }) async {
    final preserves = preservesMetadata ?? state.preservesMetadata;
    await ref
        .read(watermarkSettingsProvider.notifier)
        .updateConfiguration(
          ref
              .read(watermarkSettingsProvider)
              .configuration
              .copyWith(enabled: watermark, preserveMetadata: preserves),
        );
    await ref
        .read(mosaicSettingsProvider.notifier)
        .updateConfiguration(
          _mosaic.copyWith(enabled: mosaic, preserveMetadata: preserves),
        );
  }
}
