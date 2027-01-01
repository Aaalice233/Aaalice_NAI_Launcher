import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/services/android_foreground_task_service.dart';

/// 真实的前台服务接一个假的安卓端；[calls] 形如 `start imageProcessing`、`stop`。
class RecordingForegroundService {
  RecordingForegroundService() {
    TestWidgetsFlutterBinding.ensureInitialized();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      final arguments = call.arguments as Map<Object?, Object?>?;
      final tasks = arguments?['tasks'] as List<Object?>? ?? const [];
      calls.add([call.method, ...tasks].join(' '));
      if (failsToStart && call.method == 'start') {
        throw PlatformException(code: 'start_failed');
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
  }

  static const _channel = MethodChannel('test/foreground');

  final calls = <String>[];
  bool failsToStart = false;

  /// 非空时，任务要等它完成才拿到通知权限的答复。
  Completer<void>? permission;

  late final service = AndroidForegroundTaskService(
    supported: true,
    channel: _channel,
    requestNotificationPermission: () async => permission?.future,
  );
}
