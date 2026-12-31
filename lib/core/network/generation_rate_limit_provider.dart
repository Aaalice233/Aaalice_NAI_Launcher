import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/storage_keys.dart';
import '../storage/local_storage_service.dart';
import '../utils/wait_jitter.dart';

/// 两次生图请求之间的最短间隔，实际等待会随机加长；对所有生图请求生效，不受保护模式开关影响。
class GenerationRateLimit {
  const GenerationRateLimit({this.enabled = false, this.intervalSeconds = 5});

  static const minIntervalSeconds = 1;
  static const maxIntervalSeconds = 3600;

  final bool enabled;
  final int intervalSeconds;

  /// 实际生效的间隔，未开启时为零。
  Duration get interval =>
      enabled ? Duration(seconds: intervalSeconds) : Duration.zero;

  /// 随机加长后最长要等的秒数。
  double get longestIntervalSeconds =>
      WaitJitter.longest(Duration(seconds: intervalSeconds)).inMilliseconds /
      Duration.millisecondsPerSecond;

  GenerationRateLimit copyWith({bool? enabled, int? intervalSeconds}) =>
      GenerationRateLimit(
        enabled: enabled ?? this.enabled,
        intervalSeconds: intervalSeconds ?? this.intervalSeconds,
      );
}

final generationRateLimitProvider =
    NotifierProvider<GenerationRateLimitNotifier, GenerationRateLimit>(
      GenerationRateLimitNotifier.new,
    );

class GenerationRateLimitNotifier extends Notifier<GenerationRateLimit> {
  LocalStorageService get _storage => ref.read(localStorageServiceProvider);

  @override
  GenerationRateLimit build() {
    const defaults = GenerationRateLimit();
    return GenerationRateLimit(
      enabled:
          _storage.getSetting<bool>(
            StorageKeys.protectionLimitGenerationInterval,
          ) ??
          defaults.enabled,
      intervalSeconds: _clampSeconds(
        _storage.getSetting<int>(
              StorageKeys.protectionGenerationIntervalSeconds,
            ) ??
            defaults.intervalSeconds,
      ),
    );
  }

  Future<void> setEnabled(bool value) => _save(
    state.copyWith(enabled: value),
    StorageKeys.protectionLimitGenerationInterval,
    value,
  );

  Future<void> setIntervalSeconds(int value) {
    final seconds = _clampSeconds(value);
    return _save(
      state.copyWith(intervalSeconds: seconds),
      StorageKeys.protectionGenerationIntervalSeconds,
      seconds,
    );
  }

  Future<void> _save(GenerationRateLimit next, String key, Object value) async {
    final previous = state;
    state = next;
    try {
      await _storage.setSetting(key, value);
    } catch (_) {
      state = previous;
      rethrow;
    }
  }

  static int _clampSeconds(int value) => value.clamp(
    GenerationRateLimit.minIntervalSeconds,
    GenerationRateLimit.maxIntervalSeconds,
  );
}
