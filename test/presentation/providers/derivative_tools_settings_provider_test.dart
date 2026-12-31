import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/data/models/mosaic/mosaic_settings.dart';
import 'package:nai_launcher/data/models/watermark/watermark_settings.dart';
import 'package:nai_launcher/presentation/providers/derivative_tools_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/mosaic_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/watermark_settings_provider.dart';

import '../../helpers/memory_local_storage.dart';

void main() {
  late MemoryLocalStorage storage;

  ProviderContainer open({
    WatermarkSettings watermark = const WatermarkSettings(),
    MosaicSettings mosaic = const MosaicSettings(),
    MemoryLocalStorage Function() createStorage = MemoryLocalStorage.new,
  }) {
    storage = createStorage()
      ..values[StorageKeys.watermarkConfigV1] = watermark.encode()
      ..values[StorageKeys.mosaicConfigV1] = mosaic.encode();
    final container = ProviderContainer(
      overrides: [localStorageServiceProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    return container;
  }

  WatermarkSettings watermarkOf(ProviderContainer container) =>
      container.read(watermarkSettingsProvider).configuration;
  MosaicSettings mosaicOf(ProviderContainer container) =>
      container.read(mosaicSettingsProvider).configuration;

  group('merging the two stored settings', () {
    for (final (watermarkOn, mosaicOn, watermarkKeeps, mosaicKeeps, keeps) in [
      (true, false, true, false, true),
      (false, true, true, false, false),
      (false, true, false, true, true),
      (true, true, true, false, false),
      (true, true, true, true, true),
      (false, false, true, false, false),
    ]) {
      test('watermark $watermarkOn/$watermarkKeeps, '
          'redaction $mosaicOn/$mosaicKeeps', () {
        final container = open(
          watermark: WatermarkSettings(
            enabled: watermarkOn,
            preserveMetadata: watermarkKeeps,
          ),
          mosaic: MosaicSettings(
            enabled: mosaicOn,
            preserveMetadata: mosaicKeeps,
          ),
        );

        expect(
          container.read(derivativeToolsSettingsProvider),
          DerivativeToolsSettings(
            enabled: watermarkOn || mosaicOn,
            addsWatermark: watermarkOn,
            preservesMetadata: keeps,
          ),
        );
      });
    }
  });

  test('turning the default watermark off keeps the tools and the metadata '
      'choice', () async {
    final container = open(
      watermark: const WatermarkSettings(enabled: true, preserveMetadata: true),
    );

    await container
        .read(derivativeToolsSettingsProvider.notifier)
        .setAddsWatermark(false);

    expect(
      container.read(derivativeToolsSettingsProvider),
      const DerivativeToolsSettings(
        enabled: true,
        addsWatermark: false,
        preservesMetadata: true,
      ),
    );
    expect(watermarkOf(container).enabled, isFalse);
    expect(mosaicOf(container).enabled, isTrue);
  });

  for (final (watermarkOn, mosaicOn) in [
    (true, true),
    (true, false),
    (false, true),
  ]) {
    test('switching off and on again restores watermark $watermarkOn, '
        'redaction $mosaicOn', () async {
      final container = open(
        watermark: WatermarkSettings(enabled: watermarkOn),
        mosaic: MosaicSettings(enabled: mosaicOn, opacity: 0.4),
      );
      final notifier = container.read(derivativeToolsSettingsProvider.notifier);

      await notifier.setEnabled(false);
      final paused = container.read(derivativeToolsSettingsProvider);
      expect(paused.enabled, isFalse);
      expect(paused.addsWatermark, watermarkOn);
      expect(watermarkOf(container).enabled, isFalse);
      expect(mosaicOf(container).enabled, isFalse);

      // 停用期间重启过应用也一样
      container.invalidate(derivativeToolsSettingsProvider);
      await container
          .read(derivativeToolsSettingsProvider.notifier)
          .setEnabled(true);
      expect(watermarkOf(container).enabled, watermarkOn);
      expect(mosaicOf(container).enabled, mosaicOn);
      expect(mosaicOf(container).opacity, 0.4);
    });
  }

  test('enabling for the first time adds no watermark by default', () async {
    final container = open();
    await container
        .read(derivativeToolsSettingsProvider.notifier)
        .setEnabled(true);

    expect(
      container.read(derivativeToolsSettingsProvider),
      const DerivativeToolsSettings(
        enabled: true,
        addsWatermark: false,
        preservesMetadata: false,
      ),
    );
  });

  test('metadata preservation is stored in both settings', () async {
    final container = open(watermark: const WatermarkSettings(enabled: true));

    await container
        .read(derivativeToolsSettingsProvider.notifier)
        .setPreservesMetadata(true);

    for (final key in [
      StorageKeys.watermarkConfigV1,
      StorageKeys.mosaicConfigV1,
    ]) {
      expect(storage.values[key], contains('"preserveMetadata":true'));
    }
    expect(mosaicOf(container).enabled, isFalse, reason: '只用水印的人仍从水印页开始');
  });

  test(
    'both settings are stored even if a listener rebuilds in between',
    () async {
      final container = open(createStorage: _SlowStorage.new);
      var rebuilds = 0;
      container.listen(derivativeToolsSettingsProvider, (_, _) => rebuilds++);

      await container
          .read(derivativeToolsSettingsProvider.notifier)
          .setAddsWatermark(true);
      await container
          .read(derivativeToolsSettingsProvider.notifier)
          .setPreservesMetadata(true);

      expect(rebuilds, greaterThan(1));
      for (final key in [
        StorageKeys.watermarkConfigV1,
        StorageKeys.mosaicConfigV1,
      ]) {
        expect(storage.values[key], contains('"preserveMetadata":true'));
      }
      expect(watermarkOf(container).enabled, isTrue);
    },
  );
}

/// 每次写入都让出一段真实时间，写完一份后状态会先重建一轮。
class _SlowStorage extends MemoryLocalStorage {
  @override
  Future<void> setSetting<T>(String key, T value) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await super.setSetting(key, value);
  }
}
