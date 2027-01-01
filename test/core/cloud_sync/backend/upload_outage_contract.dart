import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/outage_wait.dart';

import '../virtual_clock.dart';
import 'fake_cloud_providers.dart';
import 'google_drive_fake_api.dart';
import 'lossy_connection.dart';

const _snapshotId = 'snapshot-1-abc';
final _bytes = Uint8List.fromList(List.generate(4096, (index) => index % 251));
final _hash = sha256.convert(_bytes).toString();

/// Whether [request] sends the content of a file.
bool _sendsFile(RequestOptions request) => switch (request.method) {
  'PUT' => true,
  'POST' =>
    request.uri.path.endsWith('/git/blobs') ||
        request.uri.path.startsWith('/upload/'),
  _ => false,
};

/// Uploading a file again must have the same result as uploading it once,
/// however the first attempt ended.
void runUploadOutageContract(FakeCloudProvider provider) =>
    group('${provider.name} uploads during an outage', () => _verify(provider));

void _verify(FakeCloudProvider provider) {
  late VirtualClock clock;
  late HttpClientAdapter api;
  late LossyConnection connection;
  late CloudSyncBackend backend;

  setUp(() async {
    clock = VirtualClock();
    api = provider.open(const {});
    connection = LossyConnection(api, clock);
    backend = await provider.connect(
      Dio()..httpClientAdapter = connection,
      sleeper: clock.sleep,
    );
  });

  Future<void> upload(String kind, {OutageWait? outage}) =>
      OperationToken().runInScope(
        () => (outage ?? clock.outageWait()).run(() async {
          await backend.readHead();
          await (kind == 'object'
              ? backend.putObject(
                  _hash,
                  _bytes,
                  sha256: _hash,
                  payloadVerified: true,
                )
              : backend.putSnapshotManifest(
                  _snapshotId,
                  _bytes,
                  sha256: _hash,
                  payloadVerified: true,
                ));
        }),
      );

  Future<Uint8List?> stored(String kind) async {
    // GitHub shows files only once they are committed.
    await backend.commitHead(
      Uint8List.fromList([1]),
      expectedRevision: (await backend.readHead())?.revision,
    );
    final reader = await provider.connect(
      Dio()..httpClientAdapter = api,
      sleeper: clock.sleep,
    );
    final read = await (kind == 'object'
        ? reader.readObject(_hash)
        : reader.readSnapshotManifest(_snapshotId));
    return read?.bytes;
  }

  for (final kind in ['object', 'manifest']) {
    for (final (loss, isSilent) in [
      for (final loss in Loss.values) (loss, false),
      (Loss.unsent, true),
    ]) {
      if (loss == Loss.halfStored && !provider.keepsHalves) continue;
      final where = isSilent ? ' in a silent network' : '';
      test('the $kind whose upload ${loss.description} arrives once'
          '$where', () async {
        connection
          ..isSilent = isSilent
          ..dropAt(_sendsFile, loss: loss);

        await upload(kind);

        expect(connection.lostRequest, isNotNull);
        expect(clock.now, greaterThanOrEqualTo(const Duration(seconds: 30)));
        expect(clock.now, lessThan(const Duration(seconds: 45)));
        expect(
          connection.requests.where(_sendsFile),
          hasLength(loss.isDone ? 1 : 2),
        );
        final lost = connection.requests.indexOf(connection.lostRequest!);
        expect(
          connection.requests[lost + 1].method,
          isIn(['GET', 'HEAD']),
          reason: 'the cloud is asked before anything is sent again',
        );
        expect(
          connection.pausesBetween(connection.sentOffline),
          allOf(
            isNotEmpty,
            everyElement(greaterThanOrEqualTo(const Duration(seconds: 1))),
          ),
        );
        expect(await stored(kind), _bytes);
        if (api case final FakeDriveApi drive) {
          final names = [for (final file in drive.files.values) file.name];
          expect(names.toSet(), hasLength(names.length));
        }
      });
    }
  }

  for (final (isSilent, seconds) in [(false, 60), (true, 90)]) {
    test('an upload fails after $seconds seconds offline', () async {
      connection
        ..isSilent = isSilent
        ..dropAt(
          _sendsFile,
          loss: Loss.unsent,
          lasting: const Duration(days: 1),
        );

      await expectLater(
        upload('object'),
        throwsA(isA<CloudConnectionLostException>()),
      );

      expect(clock.now, greaterThanOrEqualTo(const Duration(seconds: 60)));
      expect(clock.now, lessThan(Duration(seconds: seconds + 5)));
      expect(connection.requests.where(_sendsFile), hasLength(1));

      connection.reconnect();
      await upload('object');
      expect(await stored('object'), _bytes);
    });
  }

  test('a file that keeps breaking the connection is given up', () async {
    connection
      ..refuses = _sendsFile
      ..requests.clear();

    await expectLater(
      upload('object'),
      throwsA(isA<CloudConnectionLostException>()),
    );

    expect(
      connection.requests.where(_sendsFile).length,
      inInclusiveRange(5, 12),
    );
    expect(clock.now, lessThan(const Duration(seconds: 65)));
  });

  test('a file that cannot even be looked up again is given up', () async {
    final outage = clock.outageWait();
    var hasSent = false;
    connection
      ..refuses = ((request) => hasSent |= _sendsFile(request))
      ..requests.clear();

    await expectLater(
      clock.amongOthers(outage, upload('object', outage: outage)),
      throwsA(isA<CloudConnectionLostException>()),
    );

    final refused = connection.requests.skipWhile(
      (request) => !_sendsFile(request),
    );
    expect(refused.length, inInclusiveRange(5, 15));
  });
}
