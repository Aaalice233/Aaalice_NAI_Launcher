import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_object_packer.dart';

import '../memory_sync_device.dart';
import '../packed_snapshot_contract.dart';
import '../virtual_clock.dart';
import 'fake_cloud_providers.dart';
import 'lossy_connection.dart';

const _outage = Duration(seconds: 30);

/// Interrupts whole transfers at each of their requests in turn. The very first
/// push uses the service that [openUntouched] starts, if it differs from one
/// without files.
void runTransferOutageContract(
  FakeCloudProvider provider, {
  HttpClientAdapter Function()? openUntouched,
}) {
  group('${provider.name} transfers during an outage', () {
    late Directory root;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('cloud-sync-outage-');
    });
    tearDown(() => root.delete(recursive: true));

    for (final (loss, isSilent) in [
      for (final loss in Loss.values) (loss, false),
      (Loss.unsent, true),
    ]) {
      if (loss == Loss.halfStored && !provider.keepsHalves) continue;
      final where = isSilent ? ' in a silent network' : '';
      test('a push completes when a request ${loss.description}'
          '$where', () async {
        final cloud = _Cloud(
          provider,
          provider.open(const {}),
          root,
          isSilent: isSilent,
        )..edit(0);
        await cloud.desktop.push();

        var number = cloud.firstLoss;
        do {
          cloud.edit(number + 1);
        } while (await cloud.pushLosing(number++, loss));
        expect(number, greaterThan(10));
      });
    }

    test('a first push completes when any request gets lost', () async {
      var number = 0;
      _Cloud cloud;
      do {
        cloud = _Cloud(
          provider,
          openUntouched?.call() ?? provider.open(const {}),
          await root.createTemp(),
        )..edit(0, files: 0);
      } while (await cloud.pushLosing(number++, Loss.unanswered));
      expect(number, greaterThan(3));
    });

    for (final (loss, isSilent) in [
      (Loss.unanswered, false),
      (Loss.cutOff, false),
      (Loss.unsent, true),
    ]) {
      final where = isSilent ? ' in a silent network' : '';
      test('a pull completes when a request ${loss.description}'
          '$where', () async {
        final cloud = _Cloud(
          provider,
          provider.open(const {}),
          root,
          isSilent: isSilent,
        )..edit(0);
        await cloud.desktop.push();

        var number = cloud.firstLoss;
        while (await cloud.pullLosing(number, loss)) {
          number++;
        }
        expect(number, greaterThan(3));
      });
    }
  });
}

/// A service and two devices that use it over a network that can go away.
class _Cloud {
  _Cloud(
    this._provider,
    HttpClientAdapter api,
    this._root, {
    bool isSilent = false,
  }) {
    _connection = LossyConnection(api, _clock)..isSilent = isSilent;
    desktop = _device('desktop');
    phone = _device('phone');
  }

  final FakeCloudProvider _provider;
  final Directory _root;
  final _clock = VirtualClock();
  late final LossyConnection _connection;
  late final MemorySyncDevice desktop;
  late final MemorySyncDevice phone;

  MemorySyncDevice _device(String name) => MemorySyncDevice(
    _root,
    name,
    () => _provider.connect(
      Dio()..httpClientAdapter = _connection,
      sleeper: _clock.sleep,
    ),
  );

  /// The first request fails at once unless the network is silent. Then its
  /// three attempts take longer than the outage.
  int get firstLoss => _connection.isSilent ? 1 : 0;

  /// Nobody waits for the network, but noticing that it is silent takes a while.
  Matcher get _failsAtOnce =>
      lessThan(Duration(seconds: _connection.isSilent ? 18 : 3));

  /// Changes a setting and [files] that are too large to share an upload.
  void edit(int edition, {int files = 5}) => desktop.put([
    configRecord('setting', edition),
    for (var index = 0; index < files; index++)
      CloudSyncRecord(
        id: 'file-$index',
        kind: 'metadata',
        binary: false,
        deleted: false,
        bytes: Uint8List(SnapshotObjectPacker.smallObjectBytes + 1)
          ..buffer.asByteData().setUint32(0, 10 * edition + index + 1),
      ),
  ]);

  /// Pushes while the network goes away at request [number]. Completes with
  /// false once the push takes fewer requests than that.
  Future<bool> pushLosing(int number, Loss loss) async {
    final (:lost, :failure, :elapsed) = await _losing(
      number,
      loss,
      (within) => desktop.push(within: within),
    );
    if (lost == null) {
      expect(failure, isNull);
      return false;
    }
    final reason = 'lost ${lost.method} ${lost.uri}, failure: $failure';
    if (number == 0) {
      // Nothing had been reached yet.
      expect(failure, isNotNull, reason: reason);
      expect(elapsed, _failsAtOnce, reason: reason);
    } else if (_provider.isHeadWrite(lost)) {
      expect(failure, isNotNull, reason: reason);
      expect(elapsed, _failsAtOnce, reason: reason);
      expect(_connection.requests.last, same(lost), reason: reason);
      final journal = await JournalStore(
        File('${_root.path}/desktop.json'),
      ).read();
      expect(journal!.phase, JournalPhase.committingHead, reason: reason);
    } else {
      expect(failure, isNull, reason: reason);
      expect(elapsed, greaterThanOrEqualTo(_outage), reason: reason);
      expect(elapsed, lessThan(_outage * 1.7), reason: reason);
    }

    // Files that exist twice would make this push fail.
    await desktop.push();
    await phone.pull();
    expect(phone.records, desktop.records, reason: reason);
    return true;
  }

  Future<bool> pullLosing(int number, Loss loss) async {
    final reader = _device('reader-$number');
    final (:lost, :failure, :elapsed) = await _losing(
      number,
      loss,
      (within) => reader.pull(within: within),
    );
    if (lost == null) return false;
    final reason = 'lost ${lost.method} ${lost.uri}, failure: $failure';
    if (number == 0) {
      expect(failure, isNotNull, reason: reason);
      expect(elapsed, _failsAtOnce, reason: reason);
    } else {
      expect(failure, isNull, reason: reason);
      expect(elapsed, greaterThanOrEqualTo(_outage), reason: reason);
      expect(reader.records, desktop.records, reason: reason);
    }
    return true;
  }

  Future<({RequestOptions? lost, Object? failure, Duration elapsed})> _losing(
    int number,
    Loss loss,
    Future<void> Function(OperationScope within) operation,
  ) async {
    var requests = 0;
    late Duration startedAt;
    Object? failure;
    try {
      await operation((transfer) {
        startedAt = _clock.now;
        _connection.dropAt(
          (_) => requests++ == number,
          loss: loss,
          lasting: _outage,
        );
        return _clock.outageWait().run(transfer);
      });
    } on CloudConnectionLostException catch (error) {
      failure = error;
    }
    final elapsed = _clock.now - startedAt;
    final lost = _connection.lostRequest;
    _connection.reconnect();
    return (lost: lost, failure: failure, elapsed: elapsed);
  }
}
