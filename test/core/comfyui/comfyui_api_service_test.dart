import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/comfyui/comfyui_api_service.dart';

void main() {
  late HttpServer server;
  late ComfyUIApiService api;
  late List<String> requests;
  late List<String> running;

  setUp(() async {
    requests = [];
    running = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = await utf8.decodeStream(request);
      requests.add('${request.method} ${request.uri.path} $body'.trim());
      if (request.method == 'GET') {
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'queue_running': [
                for (final id in running) [1, id, <String, dynamic>{}],
              ],
              'queue_pending': <Object>[],
            }),
          );
      }
      await request.response.close();
    });
    api = ComfyUIApiService(baseUrl: 'http://127.0.0.1:${server.port}');
  });

  tearDown(() async {
    api.dispose();
    await server.close(force: true);
  });

  test(
    'a queued prompt is withdrawn without stopping the running one',
    () async {
      running = ['someone-else'];
      await api.cancelPrompt('mine');
      expect(requests, ['POST /queue {"delete":["mine"]}', 'GET /queue']);
    },
  );

  test('a running prompt is interrupted by its id', () async {
    running = ['mine'];
    await api.cancelPrompt('mine');
    expect(requests.last, 'POST /interrupt {"prompt_id":"mine"}');
  });

  test('an unreachable server is not an error for the caller', () async {
    await server.close(force: true);
    await expectLater(api.cancelPrompt('mine'), completes);
  });
}
