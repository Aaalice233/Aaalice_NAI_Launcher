import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/backend/webdav_cloud_sync_backend.dart';

import '../memory_sync_device.dart';
import '../packed_snapshot_contract.dart';
import 'backend_test_support.dart';
import 'webdav_fake_api.dart';

/// Some servers store a file while it arrives, so an interrupted upload leaves
/// its beginning behind.
void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-webdav-');
  });
  tearDown(() => root.delete(recursive: true));

  for (final (name, start, testsServer)
      in <(String, FakeWebDavApi Function(), bool)>[
        ('with conditional writes', FakeWebDavApi.new, true),
        ('without conditional writes', FakeWebDavApi.nutstore, false),
      ]) {
    group('on a server $name', () {
      late _InPlaceServer server;
      late MemorySyncDevice desktop;
      late MemorySyncDevice phone;

      setUp(() async {
        server = _InPlaceServer(start());
        Future<CloudSyncBackend> connect() async {
          final backend = WebDavCloudSyncBackend(
            baseUri: Uri.parse('https://dav.example/sync/'),
            username: 'alice',
            password: 'secret',
            namespace: 'cloud',
            dio: Dio()..httpClientAdapter = RecordingAdapter(server.handle),
          );
          testsServer
              ? await backend.testCapability()
              : await backend.validateConnectionReadOnly();
          return backend;
        }

        desktop = MemorySyncDevice(root, 'desktop', connect)
          ..put([configRecord('setting', 0)]);
        phone = MemorySyncDevice(root, 'phone', connect);
        await desktop.push();
        desktop.put([largeResource('image', 7)]);
      });

      for (final file in ['/objects/', '/snapshots/', '/HEAD.json']) {
        test('half of a file in $file blocks no later push', () async {
          server.cutOff(file);
          await expectLater(
            desktop.push(),
            throwsA(isA<CloudBackendException>()),
          );
          server.isOnline = true;

          desktop.put([configRecord('setting', 1)]);
          await desktop.push();

          await phone.pull();
          expect(phone.records, desktop.records);
        });
      }

      test('an object that lost its content is replaced', () async {
        await desktop.push();
        final image = desktop.records['image']!.payload!;
        server.api.putFile(
          '/sync/cloud/objects/${image.sha256}',
          Uint8List(image.length),
        );

        await desktop.push();

        await phone.pull();
        expect(phone.records, desktop.records);
      });

      for (final file in ['/objects/', '/snapshots/']) {
        test('half of a file in $file is completed at once', () async {
          server.cutOff(file, reconnects: true);

          await desktop.push();

          await phone.pull();
          expect(phone.records, desktop.records);
        });
      }
    });
  }
}

class _InPlaceServer {
  _InPlaceServer(this.api);

  final FakeWebDavApi api;
  String? _cutOffPath;
  var _reconnects = false;
  var isOnline = true;

  /// Breaks the connection halfway through the next upload to [path].
  void cutOff(String path, {bool reconnects = false}) {
    _cutOffPath = path;
    _reconnects = reconnects;
  }

  TestHttpResponse handle(RequestOptions request) {
    final path = request.uri.path;
    if (_cutOffPath case final cutOff?
        when request.method == 'PUT' &&
            path.contains(cutOff) &&
            !path.contains('capability-')) {
      final bytes = request.data as Uint8List;
      api.putFile(path, bytes.sublist(0, bytes.length ~/ 2));
      _cutOffPath = null;
      isOnline = false;
    }
    if (isOnline) return api.handle(request);
    isOnline = _reconnects;
    throw DioException.connectionError(
      requestOptions: request,
      reason: 'connection reset',
    );
  }
}
