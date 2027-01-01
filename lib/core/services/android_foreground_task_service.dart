import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import '../utils/app_logger.dart';

final androidForegroundTaskServiceProvider = Provider(
  (ref) => AndroidForegroundTaskService(),
);

/// What the notification of the service names.
enum AndroidForegroundTask { ai, imageProcessing, cloudBackup }

/// Shares Android's foreground execution between generation, Agent runs, image
/// processing and cloud backups.
class AndroidForegroundTaskService {
  AndroidForegroundTaskService({
    bool? supported,
    MethodChannel channel = const MethodChannel(
      'com.aaalice.nai_launcher/generation_service',
    ),
    Future<void> Function()? requestNotificationPermission,
  }) : _supported = supported ?? (!kIsWeb && Platform.isAndroid),
       _channel = channel,
       _requestNotificationPermission =
           requestNotificationPermission ?? _requestPermission {
    if (_supported) _channel.setMethodCallHandler(_onPlatformCall);
  }

  static const _logTag = 'ForegroundTask';

  final bool _supported;
  final MethodChannel _channel;
  final Future<void> Function() _requestNotificationPermission;
  Future<void> _pending = Future<void>.value();

  /// The task of each owner.
  final List<AndroidForegroundTask> _tasks = [];

  /// The tasks that the notification names, none while the service is down.
  Set<AndroidForegroundTask> _shownTasks = const {};

  /// The returned release is idempotent and belongs to this invocation only.
  Future<Future<void> Function()> acquire([
    AndroidForegroundTask task = AndroidForegroundTask.ai,
  ]) async {
    if (!_supported) return () async {};
    await _serialize(() async {
      if (_tasks.isEmpty) await _requestNotificationPermission();
      final tasks = {..._tasks, task};
      await (_shownTasks.isEmpty ? _start(tasks) : _update(tasks));
      _tasks.add(task);
    });
    Future<void>? released;
    return () => released ??= _serialize(() async {
      _tasks.remove(task);
      if (_tasks.isEmpty) {
        _shownTasks = const {};
        await _channel.invokeMethod<void>('stop');
      } else if (_shownTasks.isNotEmpty) {
        await _update(_tasks.toSet());
      }
    });
  }

  /// Runs [action] as a foreground task. It also runs without the service, only
  /// not for long once the user has left the app.
  Future<T> run<T>(
    AndroidForegroundTask task,
    Future<T> Function() action,
  ) async {
    final release = await _logFailure('start', () => acquire(task));
    try {
      return await action();
    } finally {
      if (release != null) await _logFailure('stop', release);
    }
  }

  Future<void> _start(Set<AndroidForegroundTask> tasks) async {
    // Android may end the service again before this call returns.
    _shownTasks = tasks;
    try {
      await _channel.invokeMethod<void>('start', _arguments(tasks));
    } catch (_) {
      _shownTasks = const {};
      rethrow;
    }
  }

  Future<void> _update(Set<AndroidForegroundTask> tasks) async {
    if (setEquals(tasks, _shownTasks)) return;
    _shownTasks = tasks;
    await _logFailure(
      'update',
      () => _channel.invokeMethod<void>('update', _arguments(tasks)),
    );
  }

  static Map<String, Object> _arguments(Set<AndroidForegroundTask> tasks) => {
    'tasks': [for (final task in tasks) task.name],
  };

  Future<void> _onPlatformCall(MethodCall call) async {
    if (call.method != 'interrupted') throw MissingPluginException();
    AppLogger.w('Android interrupted the foreground service', _logTag);
    _shownTasks = const {};
  }

  static Future<T?> _logFailure<T>(
    String step,
    Future<T> Function() action,
  ) async {
    try {
      return await action();
    } catch (error, stackTrace) {
      AppLogger.e(
        'Android foreground service failed to $step',
        error,
        stackTrace,
        _logTag,
      );
      return null;
    }
  }

  Future<void> _serialize(Future<void> Function() operation) {
    final result = _pending.then((_) => operation());
    // A failed platform call must reach its caller without poisoning later
    // owners' cleanup or acquisition.
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  static Future<void> _requestPermission() async {
    final notificationStatus = await ph.Permission.notification.status;
    if (notificationStatus.isDenied) {
      await ph.Permission.notification.request();
    }
  }
}
