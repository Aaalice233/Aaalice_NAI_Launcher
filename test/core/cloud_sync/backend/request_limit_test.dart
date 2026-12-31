import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';

import '../memory_sync_device.dart';
import '../packed_snapshot_contract.dart';
import 'backend_test_support.dart';
import 'fake_cloud_providers.dart';

/// Four transfers run at a time and are tried three times each.
const _refusalsPerPush = 12;

/// Services answer only so many requests in a while and refuse the others.
void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-limit-');
  });
  tearDown(() => root.delete(recursive: true));

  for (final provider in fakeCloudProviders) {
    late _LimitedService service;
    late MemorySyncDevice desktop;
    late MemorySyncDevice phone;

    setUp(() {
      service = _LimitedService(provider.open(const {}), provider.refusal);
      Future<CloudSyncBackend> connect() =>
          provider.connect(Dio()..httpClientAdapter = service);
      desktop = MemorySyncDevice(root, 'desktop', connect);
      phone = MemorySyncDevice(root, 'phone', connect);
    });

    /// Returns whether the push got through with this many [requests].
    Future<bool> pushWithin(int requests) async {
      service
        ..requestsLeft = requests
        ..refusals = 0;
      try {
        await desktop.push();
        return true;
      } on CloudBackendException catch (error) {
        expect(error.statusCode, provider.refusal.status);
        expect(service.refusals, lessThanOrEqualTo(_refusalsPerPush));
        return false;
      } finally {
        service.requestsLeft = null;
      }
    }

    test('${provider.name}: a request limit only delays a backup', () async {
      desktop.put([
        for (var index = 0; index < 100; index++)
          largeResource('image-$index', index),
      ]);

      var pushes = 1;
      while (!await pushWithin(100)) {
        expect(++pushes, lessThan(6));
      }
      expect(pushes, greaterThan(1));

      await phone.pull();
      expect(phone.records, desktop.records);
    });

    test('${provider.name}: a limit may be reached at any request', () async {
      desktop.put([largeResource('image', 0)]);
      await desktop.push();

      var requests = 0;
      do {
        desktop.put([
          largeResource('image-$requests', requests),
          configRecord('setting', requests),
        ]);
      } while (!await pushWithin(requests++));
      expect(requests, greaterThan(5));

      await phone.pull();
      expect(phone.records, desktop.records);
    });
  }
}

class _LimitedService implements HttpClientAdapter {
  _LimitedService(this._api, this._refusal);

  final HttpClientAdapter _api;
  final TestHttpResponse _refusal;
  int? requestsLeft;
  int refusals = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestsLeft case final left?) {
      if (left == 0) {
        refusals++;
        return _refusal.toResponseBody();
      }
      requestsLeft = left - 1;
    }
    return _api.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => _api.close(force: force);
}
