import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/network/generation_rate_limit_provider.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';

import '../../helpers/memory_local_storage.dart';

void main() {
  ProviderContainer launch(LocalStorageService storage) {
    final container = ProviderContainer(
      overrides: [localStorageServiceProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    return container;
  }

  GenerationRateLimit limitOf(ProviderContainer container) =>
      container.read(generationRateLimitProvider);

  test('默认不限制，间隔预设 5 秒', () {
    final limit = limitOf(launch(MemoryLocalStorage()));

    expect(limit.enabled, isFalse);
    expect(limit.intervalSeconds, 5);
    expect(limit.interval, Duration.zero);
  });

  test('随机加长后最长是设置值的 1.2 倍', () {
    for (final (seconds, longest) in [
      (1, 1.2),
      (5, 6),
      (7, 8.4),
      (3600, 4320),
    ]) {
      expect(
        GenerationRateLimit(intervalSeconds: seconds).longestIntervalSeconds,
        longest,
      );
    }
  });

  test('沿用以前随保护模式保存的开关与秒数', () {
    final limit = limitOf(
      launch(
        MemoryLocalStorage()
          ..values.addAll({
            StorageKeys.protectionMode: false,
            StorageKeys.protectionLimitGenerationInterval: true,
            StorageKeys.protectionGenerationIntervalSeconds: 30,
          }),
      ),
    );

    expect(limit.interval, const Duration(seconds: 30));
  });

  test('修改后重启仍然生效，超出范围的秒数收回到 1–3600', () async {
    final storage = MemoryLocalStorage();
    final notifier = launch(storage).read(generationRateLimitProvider.notifier);

    await notifier.setEnabled(true);
    await notifier.setIntervalSeconds(9999);
    expect(
      limitOf(launch(storage)).interval,
      const Duration(seconds: GenerationRateLimit.maxIntervalSeconds),
    );

    await notifier.setIntervalSeconds(0);
    expect(
      limitOf(launch(storage)).interval,
      const Duration(seconds: GenerationRateLimit.minIntervalSeconds),
    );
  });

  test('没存上时退回原来的值并报告失败', () async {
    final container = launch(_ReadOnlyStorage());
    final notifier = container.read(generationRateLimitProvider.notifier);

    await expectLater(notifier.setEnabled(true), throwsStateError);
    await expectLater(notifier.setIntervalSeconds(60), throwsStateError);

    expect(limitOf(container).enabled, isFalse);
    expect(limitOf(container).intervalSeconds, 5);
  });
}

class _ReadOnlyStorage extends MemoryLocalStorage {
  @override
  Future<void> setSetting<T>(String key, T value) async =>
      throw StateError('read-only');
}
