import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_object_packer.dart';

import '../memory_sync_device.dart';
import '../packed_snapshot_contract.dart';
import 'fake_cloud_providers.dart';

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-refused-');
  });
  tearDown(() => root.delete(recursive: true));

  final failures = <(String, CloudBackendErrorKind, _Failure)>[
    (
      'is refused',
      CloudBackendErrorKind.payloadTooLarge,
      (_) => ResponseBody.fromBytes(const [], 413),
    ),
    (
      'never gets through',
      CloudBackendErrorKind.network,
      (request) => throw DioException.connectionError(
        requestOptions: request,
        reason: 'connection reset',
      ),
    ),
  ];
  for (final provider in fakeCloudProviders) {
    for (final (description, kind, failure) in failures) {
      test(
        '${provider.name}: a file that $description blocks no later push',
        () async {
          final api = _LargeUploadFailure(provider.open(const {}), failure);
          Future<CloudSyncBackend> connect() =>
              provider.connect(Dio()..httpClientAdapter = api);

          final desktop = MemorySyncDevice(root, 'desktop', connect)
            ..put([configRecord('setting', 0), largeResource('large', 1)]);
          await expectLater(
            desktop.push(),
            throwsA(
              isA<CloudBackendException>().having(
                (error) => error.kind,
                'kind',
                kind,
              ),
            ),
          );

          desktop
            ..remove('large')
            ..put([configRecord('setting', 1)]);
          await desktop.push();

          final phone = MemorySyncDevice(root, 'phone', connect);
          await phone.pull();
          expect(phone.records, desktop.records);
        },
      );
    }
  }
}

typedef _Failure = ResponseBody Function(RequestOptions request);

/// Fails every request that uploads more than a pack member may hold.
class _LargeUploadFailure implements HttpClientAdapter {
  _LargeUploadFailure(this._api, this._failure);

  final HttpClientAdapter _api;
  final _Failure _failure;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final length = switch (options.data) {
      final List<int> bytes => bytes.length,
      final String text => text.length,
      _ => 0,
    };
    return length > SnapshotObjectPacker.smallResourceBytes
        ? _failure(options)
        : _api.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => _api.close(force: force);
}
