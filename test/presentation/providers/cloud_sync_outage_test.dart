import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/operation.dart';
import 'package:nai_launcher/core/cloud_sync/outage_wait.dart';
import 'package:nai_launcher/core/cloud_sync/snapshot_object_packer.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_application_service.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_ui_provider.dart';

import '../../core/cloud_sync/backend/fake_cloud_providers.dart';
import '../../core/cloud_sync/backend/lossy_connection.dart';
import '../../core/cloud_sync/coordinator_test_source.dart';
import '../../core/cloud_sync/virtual_clock.dart';

const _outage = Duration(seconds: 30);
const _noTime = Duration(seconds: 3);
const _waiting = 'retryWaiting';

void main() {
  late Directory root;
  late _App app;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-outage-');
    app = _App(root);
    await app.open();
  });
  tearDown(() => root.delete(recursive: true));

  void expectIdle() {
    expect(app.state.activityStatus, CloudSyncActivityStatus.idle);
    expect(app.state.progress, isNull);
  }

  group('sits out an outage and shows it:', () {
    /// Runs [operation] while the network is away from the request that
    /// [number] counts among those chosen by [matches].
    Future<T> interrupted<T>(
      Future<T> Function() operation, {
      bool Function(RequestOptions request)? matches,
      int number = 1,
    }) async {
      app.shown.clear();
      app.loseNetwork(after: number, among: matches);
      final startedAt = app.clock.now;
      Duration? shownAfter;
      app.onShown = (state) {
        if (state.progress?.stage != _waiting) return;
        shownAfter ??= app.clock.now - startedAt;
      };

      final result = await operation();

      app.onShown = null;
      expect(app.connection.lostRequest, isNotNull);
      expect(app.clock.now - startedAt, greaterThanOrEqualTo(_outage));
      // It takes a while to notice that nobody answers.
      expect(
        shownAfter,
        lessThanOrEqualTo(Duration(seconds: app.connection.isSilent ? 15 : 2)),
      );
      expect(app.state.error, isNull);
      expectIdle();
      return result;
    }

    /// Whatever comes after the wait continues what was shown before it.
    void expectNothingLost() {
      final progress = app.progress;
      final start = progress.indexWhere((view) => view.stage == _waiting);
      final end = progress.lastIndexWhere((view) => view.stage == _waiting) + 1;
      expect(start, greaterThan(0));
      final before = progress[start - 1];
      for (final view in progress.sublist(start, end + 1)) {
        expect(view.stage, anyOf(_waiting, before.stage));
        expect(view.objectName, isNotNull);
        expect(view.totalObjects, before.totalObjects);
        expect(view.totalBytes, before.totalBytes);
        expect(
          view.completedObjects,
          greaterThanOrEqualTo(before.completedObjects),
        );
        expect(
          view.completedBytes,
          greaterThanOrEqualTo(before.completedBytes),
        );
      }
      expect(progress[end].stage, before.stage);
    }

    for (final isSilent in [false, true]) {
      test('a push${isSilent ? ' in a silent network' : ''}', () async {
        app.connection.isSilent = isSilent;
        app.edit(1);

        await interrupted(
          app.service.pushNow,
          matches: fakeOneDrive.isUpload,
          number: 5,
        );

        expectNothingLost();
        expect(
          app.progress.firstWhere((view) => view.stage == _waiting),
          isA<CloudSyncProgressView>()
              .having((view) => view.completedObjects, 'completed', isPositive)
              .having((view) => view.fraction, 'fraction', isPositive),
        );
        expect(app.state.remoteExists, isTrue);
      });
    }

    for (final isSilent in [false, true]) {
      test('a pull${isSilent ? ' in a silent network' : ''}', () async {
        app.edit(1);
        await app.service.pushNow();
        app
          ..clear()
          ..connection.isSilent = isSilent;

        final report = await interrupted(
          app.service.pullNow,
          matches: fakeOneDrive.isDownload,
          number: 6,
        );

        expectNothingLost();
        expect(report!.applied, app.storage.local.records.length);
      });
    }

    test('a pull and a restore with their confirmation', () async {
      app.edit(1);
      await app.service.pushNow();
      final older = app.state.remoteRevision!;
      final original = app.storage.local.records;
      app.edit(2);
      await app.service.pushNow();
      final newer = app.storage.local.records;
      app.storage.local = CloudSyncSnapshotData(original.values);

      expect(await interrupted(app.service.pullNow), isNull);
      expect(app.stages, contains(_waiting));
      Set<String> everything() => {
        for (final item in app.state.pendingPreview!.items) item.id,
      };
      await interrupted(() => app.service.confirmPreview(everything()));
      expect(app.stages, contains(_waiting));
      expect(app.storage.local.records, newer);

      expect(
        await interrupted(() => app.service.previewRestoreSnapshot(older)),
        isNull,
      );
      expect(app.stages, contains(_waiting));
      await interrupted(() => app.service.confirmPreview(everything()));
      expect(app.stages, contains(_waiting));
      expect(app.storage.local.records, original);
    });
  });

  test('cancelling a waiting push ends it at once and for good', () async {
    app
      ..edit(1)
      ..loseNetwork(after: 5, among: fakeOneDrive.isUpload);
    app.onShown = (state) {
      if (state.progress?.stage != _waiting) return;
      app.onShown = null;
      unawaited(
        app.clock.sleep(const Duration(seconds: 5)).then((_) {
          app.service.cancel();
        }),
      );
    };

    await expectLater(
      app.service.pushNow(),
      throwsA(isA<OperationCancelledException>()),
    );

    expect(app.clock.now, lessThan(const Duration(seconds: 10)));
    expect(app.state.error, isNull);
    expectIdle();
    await app.clock.sleep(_outage);
    expectIdle();

    await app.service.pushNow();
    expect(app.state.remoteExists, isTrue);
  });

  test('whatever outlives a transfer no longer shows', () async {
    app.edit(1);
    await app.service.pushNow();
    app.shown.clear();

    // Renewing a login goes on although the user has cancelled.
    await expectLater(
      app.lastWait!.run(
        () => OutageWait.retry<void>(
          (_) => throw const CloudConnectionLostException(''),
        ),
      ),
      throwsA(isA<CloudConnectionLostException>()),
    );

    expect(app.shown, isEmpty);
  });

  test('a paused push neither tries nor gives up', () async {
    const outage = Duration(minutes: 5, seconds: 30);
    app
      ..edit(1)
      ..loseNetwork(after: 5, among: fakeOneDrive.isUpload, lasting: outage);
    Future<void> pauseForFiveMinutes() async {
      await app.service.pause();
      // Requests that were on their way still end.
      await app.clock.sleep(const Duration(seconds: 5));
      app.connection.requests.clear();
      await app.clock.sleep(const Duration(minutes: 4, seconds: 55));
      expect(app.state.activityStatus, CloudSyncActivityStatus.paused);
      expect(app.connection.requests, isEmpty);
      await app.service.resume();
    }

    app.onShown = (state) {
      if (state.progress?.stage != _waiting) return;
      app.onShown = null;
      unawaited(pauseForFiveMinutes());
    };

    await app.service.pushNow();

    expect(app.clock.now, greaterThanOrEqualTo(outage));
    expect(app.state.remoteExists, isTrue);
    expectIdle();
  });

  test('a paused push outlives what runs out of time meanwhile', () async {
    app
      ..edit(1)
      ..connection.isSilent = true
      ..loseNetwork(
        after: 5,
        among: fakeOneDrive.isUpload,
        lasting: const Duration(minutes: 5),
      );
    Future<void> pauseWhileConnecting() async {
      // The attempts that are on their way then end after the minute is over.
      await app.clock.sleep(const Duration(seconds: 60));
      await app.service.pause();
      app.connection.requests.clear();
      await app.clock.sleep(const Duration(minutes: 5));
      expect(app.state.activityStatus, CloudSyncActivityStatus.paused);
      expect(app.connection.requests, isEmpty);
      await app.service.resume();
    }

    app.onShown = (state) {
      if (state.progress?.stage != _waiting) return;
      app.onShown = null;
      unawaited(pauseWhileConnecting());
    };

    await app.service.pushNow();

    expect(app.state.remoteExists, isTrue);
    expect(app.state.error, isNull);
    expectIdle();
  });

  test('a network that stays away fails the push after a minute', () async {
    app
      ..edit(1)
      ..loseNetwork(
        after: 5,
        among: fakeOneDrive.isUpload,
        lasting: const Duration(days: 1),
      );

    await expectLater(
      app.service.pushNow(),
      throwsA(isA<CloudConnectionLostException>()),
    );

    expect(app.clock.now, greaterThanOrEqualTo(const Duration(seconds: 60)));
    expect(app.clock.now, lessThan(const Duration(seconds: 65)));
    expect(app.state.error, 'backend.network');
    expectIdle();

    app.connection.reconnect();
    await app.service.pushNow();
    expect(app.state.error, isNull);
  });

  group('without a network, nothing waits:', () {
    setUp(() async {
      app.edit(1);
      await app.service.pushNow();
      app
        ..loseNetwork(lasting: const Duration(days: 1))
        ..shown.clear();
    });

    for (final (name, operation) in <(String, Future<void> Function(_App))>[
      ('push', (app) => app.service.pushNow()),
      ('pull', (app) => app.service.pullNow()),
      ('history', (app) => app.service.refreshHistory()),
      (
        'check of the saved connection',
        (app) => app.service.restorePersisted(),
      ),
      ('saving a connection', (app) => app.connect()),
    ]) {
      test(name, () async {
        final startedAt = app.clock.now;

        await expectLater(
          operation(app),
          throwsA(isA<CloudConnectionLostException>()),
        );

        expect(app.clock.now - startedAt, lessThan(_noTime));
        expect(app.stages, isNot(contains(_waiting)));
        expect(app.state.error, 'backend.network');
        expectIdle();
      });
    }

    test('history after its first page', () async {
      app
        ..connection.reconnect()
        ..loseNetwork(after: 2, lasting: const Duration(days: 1));
      final startedAt = app.clock.now;

      await expectLater(
        app.service.refreshHistory(),
        throwsA(isA<CloudConnectionLostException>()),
      );

      expect(app.clock.now - startedAt, lessThan(_noTime));
    });
  });

  group('keeps the app in the foreground', () {
    setUp(() async {
      app.edit(1);
      await app.service.pushNow();
      app.foreground.clear();
    });

    test('from the first request of a transfer to its last', () async {
      final older = app.state.remoteRevision!;
      app.edit(2);

      for (final operation in <Future<void> Function()>[
        app.service.pushNow,
        () => app.service.previewRestoreSnapshot(older),
        () => app.service.confirmPreview({'setting'}),
        app.service.pullNow,
        app.service.rebuildCompactBackup,
      ]) {
        app.foreground.clear();
        app.connection.requests.clear();

        await operation();

        expect(app.foreground.first.entered, isTrue);
        expect(app.foreground.first.requests, 0);
        expect(app.foreground.last.entered, isFalse);
        expect(app.foreground.last.requests, app.connection.requests.length);
        expect(app.connection.requests, isNotEmpty);
        expect(app.isInForeground, isFalse);
      }
    });

    test('until a transfer has failed', () async {
      app
        ..edit(2)
        ..loseNetwork(lasting: const Duration(days: 1));

      await expectLater(
        app.service.pushNow(),
        throwsA(isA<CloudConnectionLostException>()),
      );

      expect(app.foreground, hasLength(2));
      expect(app.isInForeground, isFalse);
    });

    test('for nothing else', () async {
      await app.service.refreshHistory();
      await app.service.restorePersisted();
      await app.connect();

      expect(app.foreground, isEmpty);
    });
  });
}

/// The service behind the screen, with OneDrive over a network that can go
/// away.
class _App {
  _App(Directory root) : _journal = JournalStore(File('${root.path}/j.json'));

  final clock = VirtualClock();
  late final connection = LossyConnection(fakeOneDrive.open(const {}), clock);
  final storage = MemorySyncSource(CloudSyncSnapshotData(const []));
  final JournalStore _journal;
  final shown = <CloudSyncUiState>[];
  void Function(CloudSyncUiState state)? onShown;
  var state = const CloudSyncUiState();

  /// When the app entered and left the foreground, counted in requests.
  final foreground = <({bool entered, int requests})>[];
  int _foregroundOwners = 0;
  OutageWait? lastWait;
  late CloudSyncBackend _backend;

  bool get isInForeground => _foregroundOwners > 0;

  Iterable<String> get stages => progress.map((view) => view.stage);

  /// What the progress card has shown one after the other.
  List<CloudSyncProgressView> get progress {
    final views = <CloudSyncProgressView>[];
    for (final state in shown) {
      final view = state.progress;
      if (view != null && (views.isEmpty || !identical(views.last, view))) {
        views.add(view);
      }
    }
    return views;
  }

  late final service = CloudSyncApplicationService(
    backendFactory: (_) => _backend,
    coordinatorFactory: (backend, _, _, _) async => SyncCoordinator(
      backend: backend,
      dataSource: storage,
      journalStore: _journal,
    ),
    secureStorage: _SecureStorage(),
    localStorage: _LocalStorage(),
    onState: (next) {
      state = next;
      shown.add(next);
      onShown?.call(next);
    },
    deviceIdFactory: () => 'device',
    runInForeground: _runInForeground,
    createOutageWait: ({onChanged}) =>
        lastWait = clock.outageWait(onChanged: onChanged),
  );

  Future<T> _runInForeground<T>(Future<T> Function() transfer) async {
    _record(entered: true, owners: ++_foregroundOwners);
    try {
      return await transfer();
    } finally {
      _record(entered: false, owners: --_foregroundOwners);
    }
  }

  void _record({required bool entered, required int owners}) =>
      foreground.add((entered: entered, requests: connection.requests.length));

  Future<void> open() async {
    _backend = await fakeOneDrive.connect(
      Dio()..httpClientAdapter = connection,
      sleeper: clock.sleep,
    );
    await connect();
  }

  Future<void> connect() => service.connect(
    const CloudSyncConnectRequest(
      connection: CloudSyncConnectionDraft(
        backend: CloudSyncBackendKind.oneDrive,
        accountId: 'account',
        path: 'backup',
      ),
      dataKinds: {CloudSyncDataKind.settings},
    ),
  );

  /// Changes a setting and files that are too large to share an upload.
  void edit(int edition) => storage.local = CloudSyncSnapshotData([
    CloudSyncRecord(
      id: 'setting',
      kind: 'config',
      binary: false,
      deleted: false,
      bytes: Uint8List.fromList([edition]),
    ),
    for (var index = 0; index < 12; index++)
      CloudSyncRecord(
        id: 'file-$index',
        kind: 'metadata',
        binary: false,
        deleted: false,
        bytes: Uint8List(SnapshotObjectPacker.smallObjectBytes + 1)
          ..buffer.asByteData().setUint32(0, 100 * edition + index + 1),
      ),
  ]);

  /// Loses everything on this device, as after installing the app anew.
  void clear() => storage
    ..local = CloudSyncSnapshotData(const [])
    ..base = null
    ..verifiedObjects = {};

  /// Takes the network away once [after] requests [among] all have got through.
  void loseNetwork({
    int after = 0,
    bool Function(RequestOptions request)? among,
    Duration lasting = _outage,
  }) {
    var requests = 0;
    connection.dropAt(
      (request) => (among?.call(request) ?? true) && requests++ == after,
      loss: Loss.unsent,
      lasting: lasting,
    );
  }
}

class _LocalStorage extends LocalStorageService {
  final Map<String, Object?> _values = {};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      (_values[key] as T?) ?? defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async => _values[key] = value;

  @override
  Future<void> deleteSetting(String key) async => _values.remove(key);
}

class _SecureStorage extends SecureStorageService {
  String? _credentials;

  @override
  Future<void> saveCloudSyncCredentials(String encodedCredentials) async =>
      _credentials = encodedCredentials;

  @override
  Future<String?> getCloudSyncCredentials() async => _credentials;

  @override
  Future<void> clearCloudSyncSecrets() async => _credentials = null;
}
