import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comfyui/comfyui.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/presentation/providers/comfyui/comfyui_provider.dart';

import '../../../helpers/fake_comfy_server.dart';
import '../../../helpers/memory_local_storage.dart';

void main() {
  late FakeComfyServer server;
  late ProviderContainer container;

  setUp(() async {
    server = await FakeComfyServer.start();
    container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(MemoryLocalStorage()),
      ],
    );
    container.read(comfyUISettingsProvider.notifier).setServerUrl(server.url);
  });

  tearDown(() async {
    container.dispose();
    await server.close();
  });

  ComfyUIConnection connection() =>
      container.read(comfyUIConnectionProvider.notifier);
  ComfyUIConnectionStatus status() => container.read(comfyUIConnectionProvider);

  test('同时来连同一个服务器，大家等的是同一条连接', () async {
    final gate = server.probeGate = Completer();
    final fetchingModels = connection().connect();
    final runningTask = connection().connect();
    gate.complete();

    expect(await fetchingModels, isTrue);
    expect(await runningTask, isTrue);
    expect(server.probeCount, 1);
    expect(server.socketCount, 1);
    expect(status(), ComfyUIConnectionStatus.connected);
    expect(connection().manager?.ws, isNotNull);
  });

  test('连上之后断线，下一次仍会重新连接', () async {
    await connection().connect();
    await server.sockets.moveNext();
    await server.sockets.current.close();
    await connection().manager!.ws!.closed;
    await pumpEventQueue();
    expect(status(), ComfyUIConnectionStatus.disconnected);

    expect(await connection().connect(), isTrue);
    expect(status(), ComfyUIConnectionStatus.connected);
    expect(server.socketCount, 2);
  });

  test('连接途中断开，迟到的结果不会变回已连接', () async {
    final gate = server.probeGate = Completer();
    final probed = server.nextProbe;
    final connecting = connection().connect();
    await probed;

    connection().disconnect();
    gate.complete();

    expect(await connecting, isFalse);
    await pumpEventQueue();
    expect(status(), ComfyUIConnectionStatus.disconnected);
    expect(server.socketCount, 0);
  });

  test('途中换了服务器，旧服务器的结果不影响新连接', () async {
    final other = await FakeComfyServer.start();
    addTearDown(other.close);
    final gate = server.probeGate = Completer();
    final probed = server.nextProbe;
    final toOldServer = connection().connect();
    await probed;

    container.read(comfyUISettingsProvider.notifier).setServerUrl(other.url);
    expect(await connection().connect(), isTrue);
    gate.complete();

    expect(await toOldServer, isFalse);
    await pumpEventQueue();
    expect(status(), ComfyUIConnectionStatus.connected);
    expect(connection().manager?.serverUrl, other.url);
  });
}
