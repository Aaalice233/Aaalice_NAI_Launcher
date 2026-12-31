import 'dart:async';

import 'package:nai_launcher/core/storage/local_storage_service.dart';

class MemoryLocalStorage extends LocalStorageService {
  final values = <String, Object?>{};

  /// 非空时单项写入要等它放行，模拟磁盘慢。
  Completer<void>? writeGate;

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      values.containsKey(key) ? values[key] as T? : defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    if (writeGate case final gate?) await gate.future;
    values[key] = value;
  }

  @override
  Future<void> setSettings(Map<String, Object?> updates) async {
    values.addAll(updates);
  }

  @override
  Future<void> deleteSetting(String key) async {
    values.remove(key);
  }
}
