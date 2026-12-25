import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';

import '../memory_sync_device.dart';
import '../packed_snapshot_contract.dart';
import 'fake_cloud_providers.dart';

/// Services answer only so many requests in a while, so that a large backup
/// takes several pushes. Each one has to get further than the last.
void main() {
  const requestsPerPush = 100;
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-limit-');
  });
  tearDown(() => root.delete(recursive: true));

  for (final provider in fakeCloudProviders) {
    test('${provider.name}: a request limit only delays a backup', () async {
      final service = _LimitedService(provider.open(const {}));
      Future<CloudSyncBackend> connect() =>
          provider.connect(Dio()..httpClientAdapter = service);
      final desktop = MemorySyncDevice(root, 'desktop', connect)
        ..put([
          for (var index = 0; index < 100; index++)
            largeResource('image-$index', index),
        ]);

      var pushes = 0;
      for (var isComplete = false; !isComplete; pushes++) {
        expect(pushes, lessThan(6));
        service.requestsLeft = requestsPerPush;
        try {
          await desktop.push();
          isComplete = true;
        } on CloudBackendException catch (error) {
          expect(error.statusCode, 503);
        }
      }
      expect(pushes, greaterThan(1));

      service.requestsLeft = null;
      final phone = MemorySyncDevice(root, 'phone', connect);
      await phone.pull();
      expect(phone.records, desktop.records);
    });
  }
}

class _LimitedService implements HttpClientAdapter {
  _LimitedService(this._api);

  final HttpClientAdapter _api;
  int? requestsLeft;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestsLeft case final left?) {
      if (left == 0) {
        return ResponseBody.fromBytes(
          const [],
          503,
          headers: {
            'retry-after': ['0'],
          },
        );
      }
      requestsLeft = left - 1;
    }
    return _api.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => _api.close(force: force);
}
