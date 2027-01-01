import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/storage_keys.dart';
import '../../core/storage/local_storage_service.dart';

typedef QueueRetrySettings = ({int count, double intervalSeconds});

final queueRetrySettingsProvider =
    NotifierProvider<QueueRetrySettingsNotifier, QueueRetrySettings>(
      QueueRetrySettingsNotifier.new,
    );

/// 队列任务失败后的重试次数与间隔。
class QueueRetrySettingsNotifier extends Notifier<QueueRetrySettings> {
  static const int minCount = 1;
  static const int maxCount = 30;
  static const double minIntervalSeconds = 0.5;
  static const double maxIntervalSeconds = 10.0;

  static const int _defaultCount = 10;
  static const double _defaultIntervalSeconds = 1.0;

  LocalStorageService get _storage => ref.read(localStorageServiceProvider);

  @override
  QueueRetrySettings build() => (
    count:
        _storage.getSetting<int>(
          StorageKeys.queueRetryCount,
          defaultValue: _defaultCount,
        ) ??
        _defaultCount,
    intervalSeconds:
        _storage.getSetting<double>(
          StorageKeys.queueRetryInterval,
          defaultValue: _defaultIntervalSeconds,
        ) ??
        _defaultIntervalSeconds,
  );

  Future<void> setCount(int value) {
    final count = value.clamp(minCount, maxCount);
    state = (count: count, intervalSeconds: state.intervalSeconds);
    return _save(StorageKeys.queueRetryCount, count);
  }

  Future<void> setIntervalSeconds(double value) {
    final intervalSeconds = value.clamp(minIntervalSeconds, maxIntervalSeconds);
    state = (count: state.count, intervalSeconds: intervalSeconds);
    return _save(StorageKeys.queueRetryInterval, intervalSeconds);
  }

  Future<void> _save(String key, Object value) async {
    try {
      await _storage.setSetting(key, value);
    } catch (_) {
      // 两项共用一份状态，按存储里的实际值恢复才不会撤掉另一项的改动
      if (ref.mounted) ref.invalidateSelf();
      rethrow;
    }
  }
}
