import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 本机的假 ComfyUI：只回答连通探测和进度通道，两步都可以先卡住再放行。
class FakeComfyServer {
  FakeComfyServer._(this._server) {
    _server.listen(_answer);
  }

  static Future<FakeComfyServer> start() async =>
      FakeComfyServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final _probes = StreamController<void>.broadcast();
  final _sockets = StreamController<WebSocket>();

  /// 非空时收到探测先不回答。
  Completer<void>? probeGate;

  /// 非空时收到进度通道的请求先不接受。
  Completer<void>? socketGate;

  /// 收到过几次请求；客户端可能比这里先知道通道已经建好。
  int probeCount = 0;
  int socketCount = 0;

  String get url => 'http://127.0.0.1:${_server.port}';

  /// 下一次探测到达；要在发起连接之前取。
  Future<void> get nextProbe => _probes.stream.first;

  /// 接受下来的进度通道，按先后取。
  late final sockets = StreamIterator(_sockets.stream);

  Future<void> close() async {
    for (final gate in [probeGate, socketGate]) {
      if (gate != null && !gate.isCompleted) gate.complete();
    }
    await _server.close(force: true);
    unawaited(_probes.close());
    unawaited(_sockets.close());
  }

  Future<void> _answer(HttpRequest request) async {
    if (request.uri.path == '/ws') {
      socketCount++;
      if (socketGate case final gate?) await gate.future;
      _sockets.add(await WebSocketTransformer.upgrade(request));
      return;
    }
    probeCount++;
    _probes.add(null);
    if (probeGate case final gate?) await gate.future;
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode({'system': <String, dynamic>{}}));
    await request.response.close();
  }
}
