import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/cloud_drive_provider.dart';
import 'package:nai_launcher/core/cloud_sync/coordinator.dart';
import 'package:nai_launcher/core/cloud_sync/content_selection.dart';
import 'package:nai_launcher/core/cloud_sync/data_source.dart';
import 'package:nai_launcher/core/cloud_sync/journal.dart';
import 'package:nai_launcher/core/cloud_sync/models.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_config.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_models.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_application_service.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_connection_store.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_ui_provider.dart';

import '../../core/cloud_sync/coordinator_test_backend.dart';
import '../../core/cloud_sync/record_review.dart';

void main() {
  test(
    'lifecycle without a saved account leaves the editable setup untouched',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      await fixture.service.restorePersisted();
      expect(fixture.states, isEmpty);
      expect(fixture.backend.headReads, 0);
    },
  );

  test(
    'connected lifecycle refresh does not replace the dashboard with setup',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      await fixture.service.connect(
        const CloudSyncConnectRequest(
          connection: _draft,
          dataKinds: {CloudSyncDataKind.settings},
        ),
      );
      fixture.states.clear();
      await fixture.service.restorePersisted();
      expect(fixture.states.every((state) => state.isConnected), isTrue);
    },
  );

  test(
    'restoration displays saved account before network and reads HEAD once',
    () async {
      final backend = _ApplicationBackend()..headReadGate = Completer<void>();
      final fixture = await _Fixture.create(backend: backend);
      addTearDown(fixture.dispose);
      await CloudSyncConnectionStore(
        localStorage: fixture.local,
        secureStorage: fixture.secure,
      ).save(
        const CloudSyncConnectionDraft(
          backend: CloudSyncBackendKind.oneDrive,
          accountId: 'saved-id',
          accountLabel: 'saved@example.test',
          path: 'backup',
        ),
        {CloudSyncDataKind.settings},
      );
      final restoration = fixture.service.restorePersisted();
      await backend.headReadStarted.future;
      expect(
        fixture.states.last.connectionStatus,
        CloudSyncConnectionStatus.restoring,
      );
      expect(fixture.states.last.accountLabel, 'saved@example.test');
      expect(fixture.states.last.isBusy, isTrue);
      expect(await fixture.service.restorePersisted(), isFalse);
      backend.headReadGate!.complete();
      expect(await restoration, isTrue);
      expect(backend.headReads, 1);
      expect(fixture.states.last.isConnected, isTrue);
      expect(fixture.states.last.isBusy, isFalse);
      expect(backend.events, isEmpty);
    },
  );

  test(
    'first push waits for foreground OneDrive check and uploads once',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      await fixture.service.connect(
        const CloudSyncConnectRequest(
          connection: CloudSyncConnectionDraft(
            backend: CloudSyncBackendKind.oneDrive,
            accountId: 'saved-id',
            path: 'backup',
          ),
          dataKinds: {CloudSyncDataKind.settings},
        ),
      );
      final backend = fixture.backend
        ..headReadGate = Completer<void>()
        ..headReadStarted = Completer<void>();
      final restoration = fixture.service.restorePersisted();
      await backend.headReadStarted.future;
      final push = fixture.service.pushNow();
      final completed = expectLater(push, completes);
      expect(backend.events, isEmpty);
      backend.headReadGate!.complete();
      await restoration;
      await completed;
      expect(fixture.states.last.remoteExists, isTrue);
      expect(fixture.states.last.error, isNull);
      expect(fixture.states.last.lastSync, isNotNull);
      expect(backend.events.where((event) => event == 'head'), hasLength(1));
    },
  );

  test(
    'successful lifecycle retry clears a previous connection error',
    () async {
      final backend = _ApplicationBackend()
        ..headReadError = const CloudBackendException(
          CloudBackendErrorKind.network,
          'offline',
        );
      final fixture = await _Fixture.create(backend: backend);
      addTearDown(fixture.dispose);
      await CloudSyncConnectionStore(
        localStorage: fixture.local,
        secureStorage: fixture.secure,
      ).save(_draft, {CloudSyncDataKind.settings});
      await expectLater(
        fixture.service.restorePersisted(),
        throwsA(isA<CloudBackendException>()),
      );
      expect(fixture.states.last.error, 'backend.network');
      expect(fixture.states.last.isBusy, isFalse);
      backend.headReadError = null;
      await fixture.service.restorePersisted();
      expect(fixture.states.last.isConnected, isTrue);
      expect(fixture.states.last.error, isNull);
      expect(
        fixture.local.values[StorageKeys.cloudSyncConfiguration],
        isNotNull,
      );
    },
  );

  test(
    'discarding a fresh authorization of the saved account keeps its session',
    () async {
      final backend = _ApplicationBackend()
        ..headReadError = const CloudBackendException(
          CloudBackendErrorKind.network,
          'offline',
        );
      final drive = _RecordingCloudDriveProvider();
      final fixture = await _Fixture.create(
        backend: backend,
        cloudDriveProviders: CloudDriveProviderRegistry([drive]),
      );
      addTearDown(fixture.dispose);
      await CloudSyncConnectionStore(
        localStorage: fixture.local,
        secureStorage: fixture.secure,
      ).save(
        const CloudSyncConnectionDraft(
          backend: CloudSyncBackendKind.oneDrive,
          accountId: 'saved-id',
          accountLabel: 'saved@example.test',
          path: 'backup',
        ),
        {CloudSyncDataKind.settings},
      );
      await expectLater(
        fixture.service.restorePersisted(),
        throwsA(isA<CloudBackendException>()),
      );

      await fixture.service.discardCloudDriveAuthorization(
        const CloudSyncConnectionDraft(
          backend: CloudSyncBackendKind.oneDrive,
          accountId: 'saved-id',
        ),
      );
      expect(drive.disconnectedAccounts, isEmpty);

      await fixture.service.discardCloudDriveAuthorization(
        const CloudSyncConnectionDraft(
          backend: CloudSyncBackendKind.oneDrive,
          accountId: 'other-id',
        ),
      );
      expect(drive.disconnectedAccounts, ['other-id']);
    },
  );

  test('new connection only saves configuration and does not upload', () async {
    final fixture = await _Fixture.create();
    addTearDown(fixture.dispose);

    await fixture.service.connect(
      const CloudSyncConnectRequest(
        connection: _draft,
        dataKinds: {CloudSyncDataKind.settings},
      ),
    );

    expect(
      fixture.states.last.connectionStatus,
      CloudSyncConnectionStatus.connected,
    );
    expect(fixture.backend.head, isNull);
    expect(fixture.backend.readOnlyValidationChecks, 1);
    expect(fixture.backend.capabilityChecks, 0);
    expect(
      fixture.states.last.capabilityMode,
      CloudSyncCapabilityMode.manualBackupOnly,
    );
    expect(fixture.secure.credentials, contains('provider-secret'));
    expect(fixture.local.values[StorageKeys.cloudSyncConfiguration], isNotNull);
  });

  test(
    'explicit WebDAV probe is retained by the backend saved read-only',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);

      final tested = await fixture.service.testConnection(_draft);
      await fixture.service.connect(
        const CloudSyncConnectRequest(
          connection: _draft,
          dataKinds: {CloudSyncDataKind.settings},
        ),
      );

      expect(tested.mode, CloudSyncCapabilityMode.bidirectional);
      expect(fixture.backend.capabilityChecks, 1);
      expect(fixture.backend.readOnlyValidationChecks, 0);
      expect(
        fixture.states.last.capabilityMode,
        CloudSyncCapabilityMode.bidirectional,
      );
      expect(fixture.backend.head, isNull);
    },
  );

  test('probe is not reused after WebDAV draft changes', () async {
    final fixture = await _Fixture.create();
    addTearDown(fixture.dispose);
    const changed = CloudSyncConnectionDraft(
      backend: CloudSyncBackendKind.webDav,
      serverUrl: 'https://other-dav.test',
      username: 'user',
      secret: 'provider-secret',
      path: 'backup',
    );

    await fixture.service.testConnection(_draft);
    await fixture.service.connect(
      const CloudSyncConnectRequest(
        connection: changed,
        dataKinds: {CloudSyncDataKind.settings},
      ),
    );

    expect(fixture.backend.capabilityChecks, 1);
    expect(fixture.backend.readOnlyValidationChecks, 1);
    expect(
      fixture.states.last.capabilityMode,
      CloudSyncCapabilityMode.manualBackupOnly,
    );
  });

  test(
    'saving connection preserves pending work without touching local or remote data',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      const operationId = 'pending-initial-upload';
      const snapshotId = 'pending-initial-snapshot';
      await fixture.source.stage(operationId, fixture.source.snapshot);
      await fixture.journal.write(
        SyncJournal(
          operationId: operationId,
          operation: JournalOperation.uploadLocal,
          phase: JournalPhase.prepared,
          updatedAt: DateTime.now().toUtc(),
          snapshotId: snapshotId,
          targetFingerprint: await fixture.source.stagedFingerprint(
            operationId,
          ),
          expectedRevision: null,
          uploadRequired: true,
        ),
      );

      await fixture.service.connect(
        const CloudSyncConnectRequest(
          connection: _draft,
          dataKinds: {CloudSyncDataKind.settings},
        ),
      );

      expect(fixture.backend.head, isNull);
      expect(fixture.backend.events.where((event) => event == 'head'), isEmpty);
      expect((await fixture.journal.read())?.operationId, operationId);
      expect(fixture.source.stages, contains(operationId));
    },
  );

  test(
    'restoring saved settings preserves pending work without syncing',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      final store = CloudSyncConnectionStore(
        localStorage: fixture.local,
        secureStorage: fixture.secure,
      );
      await store.save(_draft, {CloudSyncDataKind.settings});
      const operationId = 'pending-restored-upload';
      await fixture.source.stage(operationId, fixture.source.snapshot);
      await fixture.journal.write(
        SyncJournal(
          operationId: operationId,
          operation: JournalOperation.uploadLocal,
          phase: JournalPhase.prepared,
          updatedAt: DateTime.now().toUtc(),
          snapshotId: 'pending-restored-snapshot',
          targetFingerprint: await fixture.source.stagedFingerprint(
            operationId,
          ),
          expectedRevision: null,
          uploadRequired: true,
        ),
      );

      final restored = await fixture.service.restorePersisted();

      expect(restored, isTrue);
      expect(fixture.backend.head, isNull);
      expect((await fixture.journal.read())?.operationId, operationId);
      expect(fixture.source.stages, contains(operationId));
      expect(
        fixture.states.last.connectionStatus,
        CloudSyncConnectionStatus.connected,
      );
    },
  );

  test(
    'push does not block on history and explicit refresh loads it',
    () async {
      final fixture = await _Fixture.create();
      addTearDown(fixture.dispose);
      await fixture.service.connect(
        const CloudSyncConnectRequest(
          connection: CloudSyncConnectionDraft(
            backend: CloudSyncBackendKind.oneDrive,
            accountId: 'history-test-account',
            path: 'aaalice-sync',
          ),
          dataKinds: {CloudSyncDataKind.settings},
        ),
      );

      await fixture.service.pushNow();

      expect(fixture.backend.historyListCalls, 0);
      expect(fixture.states.last.snapshots, hasLength(1));
      final pushedRevision = fixture.states.last.remoteRevision;
      final pushedAt = fixture.states.last.lastSync;

      await fixture.service.refreshHistory();

      expect(fixture.backend.historyListCalls, 1);
      expect(fixture.states.last.snapshots, hasLength(1));
      expect(fixture.states.last.remoteRevision, pushedRevision);
      expect(fixture.states.last.lastSync, pushedAt);
    },
  );

  test('a pushed backup counts its items like the loaded history', () async {
    final fixture = await _Fixture.create();
    addTearDown(fixture.dispose);
    fixture.source.snapshot = CloudSyncSnapshotData([
      ...fixture.source.snapshot.records.values,
      CloudSyncRecord(
        id: 'removed',
        kind: 'settings',
        binary: false,
        deleted: true,
      ),
    ]);
    await fixture.service.connect(
      const CloudSyncConnectRequest(
        connection: CloudSyncConnectionDraft(
          backend: CloudSyncBackendKind.oneDrive,
          accountId: 'history-test-account',
          path: 'aaalice-sync',
        ),
        dataKinds: {CloudSyncDataKind.settings},
      ),
    );

    await fixture.service.pushNow();
    expect(fixture.states.last.snapshots.single.objectCount, 1);

    await fixture.service.refreshHistory();
    expect(fixture.states.last.snapshots.single.objectCount, 1);
  });

  test('cloud drives use plain snapshots without a key workflow', () async {
    const driveDraft = CloudSyncConnectionDraft(
      backend: CloudSyncBackendKind.oneDrive,
      accountId: 'tenant:account-a',
      accountLabel: 'user@example.test',
      path: 'aaalice-sync',
    );
    final first = await _Fixture.create();
    addTearDown(first.dispose);

    await first.service.connect(
      const CloudSyncConnectRequest(
        connection: driveDraft,
        dataKinds: {CloudSyncDataKind.settings},
      ),
    );

    expect(first.backend.head, isNull);
    expect(first.local.values[StorageKeys.cloudDriveConfiguration], isNotNull);
    expect(first.local.values[StorageKeys.cloudSyncConfiguration], isNull);

    await first.service.pushNow();
    expect(
      SnapshotHead.decode(first.backend.head!.bytes).version,
      cloudSyncSchemaVersion,
    );

    final second = await _Fixture.create(
      backend: first.backend,
      theme: 'light',
    );
    addTearDown(second.dispose);
    await second.service.connect(
      const CloudSyncConnectRequest(
        connection: driveDraft,
        dataKinds: {CloudSyncDataKind.settings},
      ),
    );
    expect(await second.service.pullNow(), isNull);
    expect(second.states.last.lastSync, isNull);
    await expectLater(() => second.service.pushNow(), throwsStateError);
    await second.service.confirmPreview({
      for (final item in second.states.last.pendingPreview!.items) item.id,
    });
    expect(second.states.last.pendingPreview, isNull);
    expect(second.states.last.lastSync, isNotNull);
  });

  test(
    'second device connection detects backup without changing remote data',
    () async {
      final first = await _Fixture.create();
      addTearDown(first.dispose);
      await first.service.connect(
        const CloudSyncConnectRequest(
          connection: _draft,
          dataKinds: {CloudSyncDataKind.settings},
        ),
      );
      await first.service.pushNow();
      final remoteBefore = Uint8List.fromList(first.backend.head!.bytes);
      final revisionBefore = first.backend.head!.revision;
      final second = await _Fixture.create(
        backend: first.backend,
        theme: 'light',
      );
      addTearDown(second.dispose);

      await second.service.connect(
        const CloudSyncConnectRequest(
          connection: _draft,
          dataKinds: {CloudSyncDataKind.settings},
        ),
      );

      expect(first.backend.readOnlyValidationChecks, 2);
      expect(first.backend.capabilityChecks, 0);
      expect(second.backend.head!.bytes, remoteBefore);
      expect(second.backend.head!.revision, revisionBefore);
      expect(second.states.last.remoteExists, isTrue);
      expect(second.states.last.conflicts, isEmpty);
      expect(second.states.last.pendingPreview, isNull);
      expect(second.states.last.lastSync, isNull);
    },
  );

  test('updating backup contents only persists configuration', () async {
    final fixture = await _Fixture.create();
    addTearDown(fixture.dispose);
    await fixture.service.connect(
      const CloudSyncConnectRequest(
        connection: _draft,
        dataKinds: cloudSyncSelectableDataKinds,
      ),
    );
    const selection = CloudSyncContentSelection(
      includeGalleryAlbums: false,
      includeVibes: true,
    );

    await fixture.service.updateContentSelection(selection);

    expect(fixture.backend.head, isNull);
    expect(fixture.backend.events, isEmpty);
    expect(fixture.states.last.contentSelection.includeGalleryAlbums, isFalse);
    expect(fixture.states.last.contentSelection.includeVibes, isTrue);
    final stored = await CloudSyncConnectionStore(
      localStorage: fixture.local,
      secureStorage: fixture.secure,
    ).load();
    expect(stored?.contentSelection.includeGalleryAlbums, isFalse);
    expect(stored?.contentSelection.includeVibes, isTrue);
  });

  test('a damaged HEAD blocks neither connecting nor pushing', () async {
    final fixture = await _Fixture.create();
    addTearDown(fixture.dispose);
    fixture.backend.head = CloudHeadRead(
      bytes: Uint8List(0),
      revision: 'damaged',
    );

    await fixture.service.connect(
      const CloudSyncConnectRequest(
        connection: _draft,
        dataKinds: cloudSyncSelectableDataKinds,
      ),
    );
    expect(fixture.states.last.remoteExists, isTrue);
    await expectLater(
      fixture.service.pullNow(),
      throwsA(isA<CloudFormatException>()),
    );
    await fixture.service.pushNow();

    expect(
      fixture.states.last.remoteRevision,
      SnapshotHead.decode(fixture.backend.head!.bytes).snapshotId,
    );
  });

  test('explicit compact rebuild clears the namespace then uploads', () async {
    final fixture = await _Fixture.create();
    addTearDown(fixture.dispose);
    await fixture.service.testConnection(_draft);
    await fixture.service.connect(
      const CloudSyncConnectRequest(
        connection: _draft,
        dataKinds: cloudSyncSelectableDataKinds,
      ),
    );
    await fixture.service.pushNow();
    final previousHead = fixture.backend.head;

    await fixture.service.rebuildCompactBackup();

    expect(fixture.backend.deleteCalls, 1);
    expect(fixture.backend.head, isNotNull);
    expect(fixture.backend.head!.revision, isNot(previousHead!.revision));
    expect(fixture.states.last.remoteExists, isTrue);
  });

  group('compact rebuild after a push that broke off before publishing', () {
    late _Fixture fixture;

    setUp(() async {
      fixture = await _Fixture.create();
      await fixture.service.testConnection(_draft);
      await fixture.service.connect(
        const CloudSyncConnectRequest(
          connection: _draft,
          dataKinds: cloudSyncSelectableDataKinds,
        ),
      );
      await fixture.service.pushNow();
      fixture.backend.disconnectAfterManifest = true;
      await expectLater(
        fixture.service.pushNow(),
        throwsA(isA<CloudBackendException>()),
      );
    });
    tearDown(() => fixture.dispose());

    test('publishes a new backup', () async {
      fixture.backend.headReadError = null;

      await fixture.service.rebuildCompactBackup();

      expect(fixture.backend.head, isNotNull);
      expect(await fixture.backend.listSnapshotIds(), hasLength(1));
      expect(fixture.states.last.remoteExists, isTrue);
    });

    test('keeps the old backup while the cloud is unreachable', () async {
      await fixture.service.refreshHistory();
      expect(fixture.states.last.error, isNull);

      await expectLater(
        fixture.service.rebuildCompactBackup(),
        throwsA(isA<CloudBackendException>()),
      );

      expect(fixture.backend.deleteCalls, 0);
      expect(fixture.backend.head, isNotNull);
      expect(fixture.states.last.error, 'backend.network');
    });
  });
}

const _draft = CloudSyncConnectionDraft(
  backend: CloudSyncBackendKind.webDav,
  serverUrl: 'https://dav.test',
  username: 'user',
  secret: 'provider-secret',
  path: 'backup',
);

class _Fixture {
  _Fixture({
    required this.directory,
    required this.backend,
    required this.local,
    required this.secure,
    required this.states,
    required this.source,
    required this.journal,
    required this.service,
  });

  final Directory directory;
  final _ApplicationBackend backend;
  final _MemoryLocalStorage local;
  final _MemorySecureStorage secure;
  final List<CloudSyncUiState> states;
  final _MemorySource source;
  final JournalStore journal;
  final CloudSyncApplicationService service;

  static Future<_Fixture> create({
    _ApplicationBackend? backend,
    CloudDriveProviderRegistry? cloudDriveProviders,
    String theme = 'dark',
  }) async {
    final directory = await Directory.systemTemp.createTemp('cloud-sync-app-');
    final effectiveBackend = backend ?? _ApplicationBackend();
    final local = _MemoryLocalStorage();
    final secure = _MemorySecureStorage();
    final states = <CloudSyncUiState>[];
    final source = _MemorySource(theme);
    final journal = JournalStore(File('${directory.path}/journal.json'));
    final service = CloudSyncApplicationService(
      backendFactory: (_) => effectiveBackend,
      coordinatorFactory: (_, _, _, _) async {
        return SyncCoordinator(
          backend: effectiveBackend,
          dataSource: source,
          journalStore: journal,
        );
      },
      secureStorage: secure,
      localStorage: local,
      onState: states.add,
      cloudDriveProviders: cloudDriveProviders,
      deviceIdFactory: () => 'test-device',
    );
    return _Fixture(
      directory: directory,
      backend: effectiveBackend,
      local: local,
      secure: secure,
      states: states,
      source: source,
      journal: journal,
      service: service,
    );
  }

  Future<void> dispose() async {
    service.dispose();
    await directory.delete(recursive: true);
  }
}

class _ApplicationBackend extends CoordinatorTestBackend
    implements ReadOnlyCloudSyncBackendValidation {
  Completer<void>? headReadGate;
  var headReadStarted = Completer<void>();
  Object? headReadError;
  int headReads = 0;

  @override
  Future<CloudHeadRead?> readHead() async {
    headReads++;
    if (!headReadStarted.isCompleted) headReadStarted.complete();
    await headReadGate?.future;
    if (headReadError case final error?) throw error;
    return super.readHead();
  }

  int capabilityChecks = 0;
  int readOnlyValidationChecks = 0;
  int historyListCalls = 0;
  int deleteCalls = 0;
  bool disconnectAfterManifest = false;

  @override
  Future<CloudCommitResult> putSnapshotManifest(
    String snapshotId,
    Uint8List bytes, {
    required String sha256,
    bool payloadVerified = false,
  }) async {
    final result = await super.putSnapshotManifest(
      snapshotId,
      bytes,
      sha256: sha256,
      payloadVerified: payloadVerified,
    );
    if (disconnectAfterManifest) {
      disconnectAfterManifest = false;
      headReadError = const CloudBackendException(
        CloudBackendErrorKind.network,
        'simulated connection loss',
      );
    }
    return result;
  }

  @override
  Future<CloudBackendCapability> testCapability() async {
    capabilityChecks++;
    return super.testCapability();
  }

  @override
  Future<void> validateConnectionReadOnly() async {
    readOnlyValidationChecks++;
  }

  @override
  Future<List<String>> listSnapshotIds({int limit = 20}) {
    historyListCalls++;
    return super.listSnapshotIds(limit: limit);
  }

  @override
  Future<void> deleteNamespace() async {
    deleteCalls++;
    await super.deleteNamespace();
  }
}

class _MemorySource with RecordReview {
  _MemorySource(String theme)
    : snapshot = CloudSyncSnapshotData([
        CloudSyncRecord(
          id: 'settings',
          kind: 'settings',
          binary: false,
          deleted: false,
          bytes: Uint8List.fromList(utf8.encode('{"theme":"$theme"}')),
        ),
      ]);

  CloudSyncSnapshotData snapshot;
  final Map<String, CloudSyncSnapshotData> stages = {};
  final Map<String, CloudSyncSnapshotData> stagedBases = {};
  final Map<String, CloudSyncSnapshotData?> recoveryPoints = {};
  final Map<String, CloudSyncSnapshotData?> baseRecoveryPoints = {};
  CloudSyncSnapshotData? base;

  @override
  Future<CloudSyncSnapshotData> captureLocal() async => snapshot;
  @override
  Future<CloudSyncSnapshotData?> readBase() async => base;
  @override
  Future<void> stage(
    String operationId,
    CloudSyncSnapshotData value, {
    CloudSyncSnapshotData? recoveryPoint,
    CloudSyncSnapshotData? base,
  }) async {
    stages[operationId] = value;
    stagedBases[operationId] = base ?? value;
    recoveryPoints[operationId] = recoveryPoint;
    baseRecoveryPoints[operationId] = this.base;
  }

  @override
  Future<CloudSyncSnapshotData> readStagedBase(String operationId) async =>
      stagedBases[operationId]!;

  @override
  Future<CloudSyncSnapshotData> readStaged(String operationId) async =>
      stages[operationId]!;
  @override
  Future<String> stagedFingerprint(String operationId) async =>
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  @override
  Future<CloudSyncSnapshotData?> readRecoveryPoint(String operationId) async =>
      recoveryPoints[operationId];
  @override
  Future<void> preflight(String operationId) async {}
  @override
  Future<void> apply(
    String operationId, {
    Future<void> Function()? beforeWriting,
  }) async => beforeWriting?.call();
  @override
  Future<void> rollback(String operationId) async => stages.remove(operationId);
  @override
  Future<void> rollbackForRecovery(
    String operationId, {
    bool keepEdits = false,
  }) async {}
  @override
  Future<void> restoreBaseForRecovery(String operationId) async {
    if (!baseRecoveryPoints.containsKey(operationId)) {
      throw StateError('base recovery state is missing');
    }
    base = baseRecoveryPoints[operationId];
  }

  @override
  Future<void> saveBase(CloudSyncSnapshotData value, String snapshotId) async =>
      base = value;
  @override
  Future<void> completeOperation(
    String operationId, {
    required bool appliesLocally,
  }) async {
    stages.remove(operationId);
    recoveryPoints.remove(operationId);
    baseRecoveryPoints.remove(operationId);
  }
}

class _MemoryLocalStorage extends LocalStorageService {
  final Map<String, Object?> values = {};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      (values[key] as T?) ?? defaultValue;

  @override
  Future<void> setSetting<T>(String key, T value) async => values[key] = value;

  @override
  Future<void> deleteSetting(String key) async => values.remove(key);
}

class _MemorySecureStorage extends SecureStorageService {
  String? credentials;

  @override
  Future<void> saveCloudSyncCredentials(String encodedCredentials) async =>
      credentials = encodedCredentials;
  @override
  Future<String?> getCloudSyncCredentials() async => credentials;
  @override
  Future<void> clearCloudSyncSecrets() async {
    credentials = null;
  }
}

class _RecordingCloudDriveProvider implements CloudDriveProvider {
  final disconnectedAccounts = <String>[];

  @override
  CloudDriveOAuthProvider get id => CloudDriveOAuthProvider.oneDrive;

  @override
  CloudDriveOAuthConfigDiagnostic diagnose() => CloudDriveOAuthConfigDiagnostic(
    provider: id,
    platform: CloudDriveOAuthPlatform.windows,
    isConfigured: true,
    reasons: const [],
  );

  @override
  Future<CloudDriveOAuthSession> connect() => throw UnimplementedError();

  @override
  Future<void> cancelConnect() async {}

  @override
  CloudSyncBackend createBackend({
    required String accountId,
    required String namespace,
  }) => throw UnimplementedError();

  @override
  Future<void> disconnect(String accountId) async {
    disconnectedAccounts.add(accountId);
  }
}
