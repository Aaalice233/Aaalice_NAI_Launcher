import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comfyui/comfyui.dart';

import '../../helpers/fake_comfy_server.dart';

void main() {
  late FakeComfyServer server;
  late ComfyUIConnectionManager manager;

  setUp(() async {
    server = await FakeComfyServer.start();
    manager = ComfyUIConnectionManager(serverUrl: server.url);
  });

  tearDown(() async {
    manager.dispose();
    await server.close();
  });

  test('服务器断开进度通道后，HTTP 仍然能通也不算已连接', () async {
    expect(await manager.connect(), isTrue);
    final statuses = <ComfyUIConnectionStatus>[];
    manager.statusStream.listen(statuses.add);
    final ws = manager.ws!;

    await server.sockets.moveNext();
    await server.sockets.current.close();
    await ws.closed;
    await pumpEventQueue();

    expect(statuses, [ComfyUIConnectionStatus.disconnected]);
    expect(await manager.api!.testConnection(), isTrue);
  });

  test('重新连接时旧通道关闭，不影响新的连接状态', () async {
    await manager.connect();
    final previous = manager.ws!;

    expect(await manager.connect(), isTrue);
    await previous.closed;
    await pumpEventQueue();

    expect(manager.status, ComfyUIConnectionStatus.connected);
  });

  test('主动断开后，等着进度的一方也能得知', () async {
    await manager.connect();
    final ws = manager.ws!;

    manager.disconnect();

    await expectLater(ws.closed, completes);
  });

  test('探测途中释放，不再建立进度通道', () async {
    final gate = server.probeGate = Completer();
    final probed = server.nextProbe;
    final connecting = manager.connect();
    await probed;

    manager.dispose();
    gate.complete();

    expect(await connecting, isFalse);
    expect(manager.status, ComfyUIConnectionStatus.disconnected);
    expect(server.socketCount, 0);
  });

  test('进度通道建立途中释放，通道随后关闭', () async {
    final gate = server.socketGate = Completer();
    final connecting = manager.connect();
    await _until(() => manager.ws != null);

    manager.dispose();
    gate.complete();

    expect(await connecting, isFalse);
    expect(manager.status, ComfyUIConnectionStatus.disconnected);
    await server.sockets.moveNext();
    await expectLater(server.sockets.current.drain<void>(), completes);
  });

  test('断开后马上重连，前一次的结果不算数', () async {
    final gate = server.probeGate = Completer();
    final probed = server.nextProbe;
    final first = manager.connect();
    await probed;
    manager.disconnect();
    final second = manager.connect();
    gate.complete();

    expect(await first, isFalse);
    expect(await second, isTrue);
    expect(manager.status, ComfyUIConnectionStatus.connected);
  });
}

Future<void> _until(bool Function() ready) async {
  while (!ready()) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}
