import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/services/android_foreground_task_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('test/foreground');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> calls;
  late AndroidForegroundTaskService service;

  setUp(() {
    calls = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    service = AndroidForegroundTaskService(
      supported: true,
      channel: channel,
      requestNotificationPermission: () async {},
    );
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'generation and Agent keep service until the last owner finishes',
    () async {
      final releases = await Future.wait([
        service.acquire(),
        service.acquire(),
      ]);
      expect(calls, ['start']);
      await releases.first();
      await releases.first();
      expect(calls, ['start']);
      await releases.last();
      expect(calls, ['start', 'stop']);
    },
  );

  test('only the first owner is asked for the notification', () async {
    var requests = 0;
    final service = AndroidForegroundTaskService(
      supported: true,
      channel: channel,
      requestNotificationPermission: () async => requests++,
    );

    final releases = await Future.wait([
      service.acquire(),
      service.acquire(AndroidForegroundTask.cloudBackup),
    ]);
    expect(requests, 1);

    for (final release in releases) {
      await release();
    }
    await service.acquire();
    expect(requests, 2);
  });

  test('new owner waits for pending stop before starting again', () async {
    final stop = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'stop') await stop.future;
      return null;
    });
    final release = await service.acquire();
    final stopping = release();
    final next = service.acquire();
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['start', 'stop']);
    stop.complete();
    await stopping;
    final releaseNext = await next;
    expect(calls, ['start', 'stop', 'start']);
    await releaseNext();
  });

  test('failed start is reported and does not acquire an owner', () async {
    var failed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (!failed) {
        failed = true;
        throw PlatformException(code: 'start_failed');
      }
      return null;
    });
    await expectLater(service.acquire(), throwsA(isA<PlatformException>()));
    final release = await service.acquire();
    await release();
    expect(calls, ['start', 'start', 'stop']);
  });

  test(
    'failed stop reaches the owner and a subsequent task can start',
    () async {
      var failed = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'stop' && !failed) {
          failed = true;
          throw PlatformException(code: 'stop_failed');
        }
        return null;
      });
      final release = await service.acquire();
      await expectLater(release(), throwsA(isA<PlatformException>()));
      final next = await service.acquire();
      await next();
      expect(calls, ['start', 'stop', 'start', 'stop']);
    },
  );

  test(
    'unsupported platforms do not invoke permissions or native methods',
    () async {
      final service = AndroidForegroundTaskService(
        supported: false,
        channel: channel,
        requestNotificationPermission: () async =>
            fail('unexpected permission request'),
      );
      final release = await service.acquire();
      await release();
      expect(calls, isEmpty);
    },
  );

  test('Android has its own notification for every task but generation', () {
    final native = File(
      'android/app/src/main/kotlin/com/aaalice/nai_launcher/'
      'GenerationForegroundService.kt',
    ).readAsStringSync();
    for (final task in AndroidForegroundTask.values) {
      if (task == AndroidForegroundTask.ai) continue;
      expect(native, contains('${task.name}Task = "${task.name}"'));
      expect(native, contains('${task.name}Task in tasks ->'));
    }
  });

  group('with a cloud backup', () {
    late Map<String, Object> failures;

    setUp(() {
      failures = {};
      messenger.setMockMethodCallHandler(channel, (call) async {
        final arguments = call.arguments as Map<Object?, Object?>?;
        final tasks = arguments?['tasks'] as List<Object?>? ?? const [];
        calls.add([call.method, ...tasks].join(' '));
        if (failures[call.method] case final failure?) throw failure;
        return null;
      });
    });

    Future<Future<void> Function()> acquireBackup() =>
        service.acquire(AndroidForegroundTask.cloudBackup);

    /// Android ends the service on its own.
    Future<void> interrupt() => messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('interrupted')),
      null,
    );

    test('the notification names what is still running', () async {
      final endBackup = await acquireBackup();
      final endGeneration = await service.acquire();
      final endAgent = await service.acquire();
      await endGeneration();
      await endBackup();
      await endAgent();

      expect(calls, [
        'start cloudBackup',
        'update cloudBackup ai',
        'update ai',
        'stop',
      ]);
    });

    test('a notification that cannot be changed disturbs no task', () async {
      failures['update'] = PlatformException(code: 'update_failed');
      final endGeneration = await service.acquire();
      final endBackup = await acquireBackup();
      await endBackup();
      await endGeneration();

      expect(calls, ['start ai', 'update ai cloudBackup', 'update ai', 'stop']);
    });

    test('an interrupted service starts again for the next task', () async {
      final endBackup = await acquireBackup();
      await interrupt();
      final endGeneration = await service.acquire();
      await endBackup();
      await endGeneration();

      expect(calls, [
        'start cloudBackup',
        'start cloudBackup ai',
        'update ai',
        'stop',
      ]);
    });

    test('an interrupted service lets its tasks end as usual', () async {
      final endGeneration = await service.acquire();
      final endBackup = await acquireBackup();
      await interrupt();
      await endGeneration();
      await endBackup();
      final endNext = await acquireBackup();
      await endNext();

      expect(calls, [
        'start ai',
        'update ai cloudBackup',
        'stop',
        'start cloudBackup',
        'stop',
      ]);
    });

    group('run', () {
      Future<T> backUp<T>(Future<T> Function() action) =>
          service.run(AndroidForegroundTask.cloudBackup, action);

      test('holds the service until the action has ended', () async {
        final result = await backUp(() async {
          await pumpEventQueue();
          expect(calls, ['start cloudBackup']);
          return 7;
        });

        expect(result, 7);
        expect(calls, ['start cloudBackup', 'stop']);
      });

      test('ends the service when the action fails or is cancelled', () async {
        final token = OperationToken();
        final cancelled = backUp(() => token.race(Completer<void>().future));
        final failed = backUp(() => Future<void>.error(StateError('offline')));
        await expectLater(failed, throwsStateError);
        expect(calls, ['start cloudBackup']);

        token.cancel();
        await expectLater(
          cancelled,
          throwsA(isA<OperationCancelledException>()),
        );
        expect(calls, ['start cloudBackup', 'stop']);
      });

      test('works without the service as well', () async {
        failures['start'] = PlatformException(code: 'not_allowed');
        expect(await backUp(() async => 7), 7);
        expect(calls, ['start cloudBackup']);

        calls.clear();
        failures
          ..clear()
          ..['stop'] = PlatformException(code: 'stop_failed');
        expect(await backUp(() async => 7), 7);
        expect(calls, ['start cloudBackup', 'stop']);
      });
    });
  });
}
