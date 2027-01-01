import '../../../core/cloud_sync/backend/cloud_sync_backend.dart';
import '../../../core/cloud_sync/cloud_drive_provider.dart';
import '../../../core/cloud_sync/coordinator.dart';
import '../../../core/cloud_sync/content_selection.dart';
import '../../../core/cloud_sync/oauth/cloud_drive_oauth_client.dart';
import '../../../core/cloud_sync/operation.dart';
import '../../../core/cloud_sync/outage_wait.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/utils/app_logger.dart';
import 'cloud_sync_connection_store.dart';
import 'cloud_sync_capability_mapper.dart';
import 'cloud_sync_conflict_selections.dart';
import 'cloud_sync_ui_provider.dart';
import 'cloud_sync_factories.dart';
import 'cloud_sync_error_reporter.dart';
import 'cloud_sync_flight_gate.dart';
import 'cloud_sync_head_reader.dart';
import 'cloud_sync_pending_intent_store.dart';
import 'cloud_sync_operation_runner.dart';

class CloudSyncApplicationService implements CloudSyncUiPort {
  CloudSyncApplicationService({
    required CloudBackendFactory backendFactory,
    required CloudCoordinatorFactory coordinatorFactory,
    required SecureStorageService secureStorage,
    required LocalStorageService localStorage,
    required void Function(CloudSyncUiState state) onState,
    Future<void> Function()? installFfdkjDictionary,
    CloudDriveProviderRegistry? cloudDriveProviders,
    String Function()? deviceIdFactory,
    CloudSyncForegroundRunner runInForeground = runCloudSyncTransfer,
    OutageWaitFactory createOutageWait = OutageWait.new,
  }) : _backendFactory = backendFactory,
       _cloudDriveProviders = cloudDriveProviders,
       _coordinatorFactory = coordinatorFactory,
       _installFfdkjDictionary =
           installFfdkjDictionary ??
           (() => Future.error(StateError('ffdkj installer is unavailable.'))),
       _onState = onState,
       _connectionStore = CloudSyncConnectionStore(
         localStorage: localStorage,
         secureStorage: secureStorage,
         deviceIdFactory: deviceIdFactory,
       ) {
    _pendingIntents = CloudSyncPendingIntentStore(
      localStorage: localStorage,
      readState: () => _state,
      writeState: _set,
    );
    _errorReporter = CloudSyncErrorReporter(
      readState: () => _state,
      writeState: _set,
    );
    _operations = CloudSyncOperationRunner(
      coordinator: () => _coordinator,
      readState: () => _state,
      writeState: _set,
      recordError: _errorReporter.record,
      readPendingFfdkjIntent: _pendingIntents.readPendingFfdkjIntent,
      persistSyncState: (revision, lastSync) => _connectionStore.saveSyncState(
        remoteRevision: revision,
        lastSync: lastSync,
      ),
      runInForeground: runInForeground,
      createOutageWait: createOutageWait,
    );
  }

  final CloudBackendFactory _backendFactory;
  final CloudCoordinatorFactory _coordinatorFactory;
  final CloudDriveProviderRegistry? _cloudDriveProviders;
  final Future<void> Function() _installFfdkjDictionary;
  final void Function(CloudSyncUiState state) _onState;
  final CloudSyncConnectionStore _connectionStore;
  CloudSyncUiState _state = const CloudSyncUiState();
  CloudSyncBackend? _backend;
  SyncCoordinator? _coordinator;
  _TestedWebDavBackend? _testedWebDavBackend;
  final CloudSyncFlightGate _gate = CloudSyncFlightGate();
  late final CloudSyncOperationRunner _operations;
  late final CloudSyncPendingIntentStore _pendingIntents;
  late final CloudSyncErrorReporter _errorReporter;
  final CloudSyncConflictSelections _conflictSelections =
      CloudSyncConflictSelections();

  void dispose() {}

  Future<void> initialize() async {
    if (_state.deviceName != null) return;
    _set(await _connectionStore.initializeState(_state));
  }

  void _set(CloudSyncUiState value) {
    _state = value;
    _onState(value);
  }

  @override
  Future<CloudSyncCapabilityResult> testConnection(
    CloudSyncConnectionDraft connection,
  ) => _gate.run((_) async {
    _testedWebDavBackend = null;
    try {
      final backend = _backendFactory(connection);
      final capability = await backend.testCapability();
      if (connection.backend == CloudSyncBackendKind.webDav) {
        // Keep the probe result attached to the exact backend and draft. Saving
        // can then remain read-only without discarding verified CAS semantics.
        _testedWebDavBackend = _TestedWebDavBackend(
          connection: connection,
          backend: backend,
          capability: capability,
        );
      }
      _set(_state.copyWith(clearError: true));
      return mapCloudSyncCapability(connection, capability);
    } catch (error) {
      _errorReporter.record(error);
      rethrow;
    }
  });

  @override
  Future<void> detectRemote(CloudSyncConnectionDraft connection) =>
      _gate.run((_) => _detectRemote(connection));

  _TestedWebDavBackend? _matchingTestedWebDavBackend(
    CloudSyncConnectionDraft connection,
  ) {
    final tested = _testedWebDavBackend;
    return tested != null && _sameConnection(tested.connection, connection)
        ? tested
        : null;
  }

  Future<void> _detectRemote(
    CloudSyncConnectionDraft connection, {
    bool readOnlyWebDavValidation = false,
  }) async {
    try {
      _backend = null;
      _coordinator = null;
      final tested = readOnlyWebDavValidation
          ? _matchingTestedWebDavBackend(connection)
          : null;
      final backend = tested?.backend ?? _backendFactory(connection);
      final useReadOnlyValidation =
          tested == null &&
          readOnlyWebDavValidation &&
          connection.backend == CloudSyncBackendKind.webDav &&
          backend is ReadOnlyCloudSyncBackendValidation;
      final CloudBackendCapability capability;
      if (tested != null) {
        capability = tested.capability;
      } else if (useReadOnlyValidation) {
        await (backend as ReadOnlyCloudSyncBackendValidation)
            .validateConnectionReadOnly();
        capability = const CloudBackendCapability(
          mode: CloudBackendMode.manualBackupOnly,
          message: 'WebDAV 连接已完成只读验证；服务端写入能力尚未验证。',
          supportsHistory: false,
          supportsDelete: false,
          warnings: [CloudBackendWarning.webDavUnverifiedCas],
        );
      } else {
        capability = await backend.testCapability();
      }
      final head = await backend.readHead();
      final remoteExists = head != null;
      final remoteRevision = cloudSyncSnapshotId(head);
      _backend = backend;
      _set(
        _state.copyWith(
          backend: connection.backend,
          accountId: connection.accountId.isEmpty ? null : connection.accountId,
          accountLabel: connection.accountLabel.isEmpty
              ? null
              : connection.accountLabel,
          capabilityMode: capability.supportsBidirectional
              ? CloudSyncCapabilityMode.bidirectional
              : CloudSyncCapabilityMode.manualBackupOnly,
          supportsHistory: capability.supportsHistory,
          supportsDelete: capability.supportsDelete,
          capabilityWarnings: capability.warnings,
          remoteExists: remoteExists,
          remoteRevision: remoteRevision,
          clearError: true,
        ),
      );
    } catch (error) {
      _errorReporter.record(error);
      rethrow;
    }
  }

  @override
  Future<void> connect(CloudSyncConnectRequest request) =>
      _gate.run((_) => _connect(request));

  @override
  Future<CloudSyncConnectionDraft> authorizeCloudDrive(
    CloudSyncBackendKind backend,
  ) => _gate.run((_) async {
    if (!backend.usesOAuth) {
      throw ArgumentError.value(backend, 'backend', 'must use OAuth');
    }
    final providers = _cloudDriveProviders;
    if (providers == null) {
      throw StateError('Cloud-drive OAuth is unavailable in this build.');
    }
    final stopwatch = Stopwatch()..start();
    AppLogger.i(
      'Cloud-drive authorization requested: backend=${backend.name}',
      'CloudSync',
    );
    try {
      final session = await providers.require(backend.oauthProvider).connect();
      AppLogger.i(
        'Cloud-drive authorization completed: backend=${backend.name}, '
            'elapsedMs=${stopwatch.elapsedMilliseconds}',
        'CloudSync',
      );
      return CloudSyncConnectionDraft(
        backend: backend,
        path: 'aaalice-sync',
        accountId: session.accountId,
        accountLabel: session.displayIdentifier,
      );
    } catch (error, stackTrace) {
      AppLogger.e(
        'Cloud-drive authorization failed: backend=${backend.name}, '
            'elapsedMs=${stopwatch.elapsedMilliseconds}',
        error,
        stackTrace,
        'CloudSync',
      );
      if (error is! CloudDriveOAuthException ||
          error.code != CloudDriveOAuthFailureCode.cancelled) {
        _errorReporter.record(error);
      }
      rethrow;
    }
  });

  @override
  Future<void> cancelCloudDriveAuthorization(
    CloudSyncBackendKind backend,
  ) async {
    if (!backend.usesOAuth) return;
    await _cloudDriveProviders?.require(backend.oauthProvider).cancelConnect();
  }

  @override
  Future<void> discardCloudDriveAuthorization(
    CloudSyncConnectionDraft connection,
  ) async {
    if (!connection.backend.usesOAuth || connection.accountId.isEmpty) return;
    // Sessions are keyed by account, so the saved connection shares this one.
    if (_state.backend == connection.backend &&
        _state.accountId == connection.accountId) {
      return;
    }
    final providers = _cloudDriveProviders;
    if (providers == null) return;
    await providers
        .require(connection.backend.oauthProvider)
        .disconnect(connection.accountId);
  }

  Future<void> _connect(CloudSyncConnectRequest request) async {
    try {
      _state.ensureNoPendingPreview();
      await initialize();
      // The one-page form remains editable after a failed attempt, so every
      // save must rebuild and verify the backend from the current draft.
      await _detectRemote(request.connection, readOnlyWebDavValidation: true);
      _coordinator = await _coordinatorFactory(
        _backend!,
        request.dataKinds,
        request.contentSelection,
        request.connection,
      );
      await _connectionStore.save(
        request.connection,
        request.dataKinds,
        contentSelection: request.contentSelection,
        remoteRevision: _state.remoteRevision,
        lastSync: _state.lastSync,
      );
      _set(
        _state.copyWith(
          connectionStatus: CloudSyncConnectionStatus.connected,
          backend: request.connection.backend,
          accountId: request.connection.accountId.isEmpty
              ? null
              : request.connection.accountId,
          accountLabel: request.connection.accountLabel.isEmpty
              ? null
              : request.connection.accountLabel,
          contentSelection: request.contentSelection,
          clearError: true,
        ),
      );
    } catch (error) {
      if (_state.error != '$error') _errorReporter.record(error);
      rethrow;
    }
  }

  Future<bool> restorePersisted() =>
      _gate.tryRunLifecycle((_) => _restorePersisted());

  Future<void> _restorePersisted() async {
    if (!_connectionStore.hasConfiguration) return;
    final previousStatus = _state.connectionStatus;
    if (!_state.isConnected) {
      _set(
        _state.copyWith(connectionStatus: CloudSyncConnectionStatus.restoring),
      );
    }
    try {
      await initialize();
      final persisted = await _connectionStore.load();
      if (persisted == null) {
        _set(_state.copyWith(connectionStatus: previousStatus));
        return;
      }
      _set(
        _state.copyWith(
          backend: persisted.draft.backend,
          accountId: persisted.draft.accountId,
          accountLabel: persisted.draft.accountLabel,
          lastSync: _state.lastSync ?? persisted.lastSync,
          contentSelection: persisted.contentSelection,
          clearError: true,
        ),
      );
      final knownRevision =
          previousStatus == CloudSyncConnectionStatus.connected
          ? _state.remoteRevision
          : persisted.remoteRevision;
      String? currentRevision;
      if (_backend == null || _coordinator == null) {
        await _detectRemote(persisted.draft, readOnlyWebDavValidation: true);
        currentRevision = _state.remoteRevision;
        _coordinator = await _coordinatorFactory(
          _backend!,
          persisted.dataKinds,
          persisted.contentSelection,
          persisted.draft,
        );
      } else {
        final head = await _backend!.readHead();
        currentRevision = cloudSyncSnapshotId(head);
        _set(_state.copyWith(remoteExists: head != null));
      }
      _set(
        _state.copyWith(
          connectionStatus: CloudSyncConnectionStatus.connected,
          remoteRevision: currentRevision ?? knownRevision,
          lastSync: _state.lastSync ?? persisted.lastSync,
          contentSelection: persisted.contentSelection,
          clearProgress: true,
          clearError: true,
        ),
      );
    } catch (error) {
      _set(_state.copyWith(connectionStatus: previousStatus));
      _errorReporter.record(error);
      rethrow;
    }
  }

  @override
  Future<void> pushNow() {
    _state.ensureNoPendingPreview();
    if (_coordinator == null) {
      return Future.error(StateError('Cloud sync connection is not ready.'));
    }
    return _gate.run(
      (operation) => _operations.runSync(
        operation,
        direction: CloudSyncInitialAction.upload,
      ),
    );
  }

  @override
  Future<CloudSyncPullReport?> pullNow() {
    _state.ensureNoPendingPreview();
    if (_coordinator == null) {
      return Future.error(StateError('Cloud sync connection is not ready.'));
    }
    if (_state.remoteExists != true) {
      return Future.error(StateError('Remote snapshot is missing.'));
    }
    return _gate.run(_operations.pull);
  }

  @override
  Future<void> applyPendingPreview() {
    if (_state.capabilityMode == CloudSyncCapabilityMode.manualBackupOnly) {
      return Future.error(
        StateError('Merge is unavailable in manual backup mode.'),
      );
    }
    if (_state.pendingPreview?.purpose != CloudSyncPreviewPurpose.merge) {
      return Future.error(
        StateError('No merge preview is awaiting confirmation.'),
      );
    }
    if (_state.conflicts.any((item) => item.choice == null)) {
      return Future.error(
        StateError('Resolve every conflict before applying.'),
      );
    }
    if (_state.conflicts.isEmpty) {
      return _gate.run(_operations.runSync);
    }
    return _runResolvedMerge();
  }

  Future<void> _runResolvedMerge() => _gate.run(
    (operation) =>
        _operations.runResolvedMerge(operation, _conflictSelections.choices),
  );

  @override
  Future<void> cancel() async => _gate.operation?.cancel();
  @override
  Future<void> pause() async {
    _gate.operation?.pause();
    _set(_state.copyWith(activityStatus: CloudSyncActivityStatus.paused));
  }

  @override
  Future<void> resume() async {
    _gate.operation?.resume();
    _set(_state.copyWith(activityStatus: CloudSyncActivityStatus.syncing));
  }

  @override
  Future<CloudSyncPullReport?> previewRestoreSnapshot(String snapshotId) async {
    _state.ensureRestoreAvailable();
    _state.ensureNoPendingPreview();
    return _gate.run(
      (operation) => _operations.previewRestore(snapshotId, operation),
    );
  }

  @override
  Future<CloudSyncPullReport> confirmPreview(Set<String> accepted) async {
    final preview = _state.pendingPreview;
    switch (preview?.purpose) {
      case CloudSyncPreviewPurpose.pull:
        break;
      case CloudSyncPreviewPurpose.restore:
        _state.ensureRestoreAvailable();
      case CloudSyncPreviewPurpose.merge || null:
        throw StateError('No pull or restore is awaiting confirmation.');
    }
    return _gate.run(
      (operation) => _operations.confirmPreview(preview!, accepted, operation),
    );
  }

  @override
  Future<void> discardPreview() =>
      _gate.run((_) => _operations.discardPreview());

  @override
  Future<void> refreshHistory() => _gate.run((_) => _operations.loadHistory());

  @override
  Future<void> deleteRemoteNamespace() => _gate.run((_) async {
    if (!_state.supportsDelete) {
      throw StateError('This backend does not support namespace deletion.');
    }
    try {
      await _backend!.deleteNamespace();
      await _clearConnection();
    } catch (error) {
      _errorReporter.record(error);
      rethrow;
    }
  });

  @override
  Future<void> updateContentSelection(CloudSyncContentSelection selection) =>
      _gate.run((_) async {
        final persisted = await _connectionStore.load();
        if (persisted == null || _backend == null) {
          throw StateError('Cloud sync connection is not ready.');
        }
        _state.ensureNoPendingPreview();
        final coordinator = await _coordinatorFactory(
          _backend!,
          persisted.dataKinds,
          selection,
          persisted.draft,
        );
        await _connectionStore.save(
          persisted.draft,
          persisted.dataKinds,
          contentSelection: selection,
          remoteRevision: _state.remoteRevision,
          lastSync: _state.lastSync,
        );
        _coordinator = coordinator;
        _set(_state.copyWith(contentSelection: selection, clearError: true));
      });

  @override
  Future<void> rebuildCompactBackup() => _gate.run(
    (operation) =>
        _operations.runInForeground(() => _rebuildCompactBackup(operation)),
  );

  Future<void> _rebuildCompactBackup(OperationToken operation) async {
    _state.ensureNoPendingPreview();
    if (!_state.supportsDelete || _backend == null || _coordinator == null) {
      throw StateError('Cloud backup rebuild is unavailable.');
    }
    try {
      // Only the old backup can tell whether an interrupted operation published.
      await _coordinator!.recoverPending(token: operation);
      await _backend!.deleteNamespace();
    } catch (error) {
      _errorReporter.record(error);
      rethrow;
    }
    _set(
      _state.copyWith(
        remoteExists: false,
        clearRemoteRevision: true,
        snapshots: const [],
      ),
    );
    await _operations.runSync(
      operation,
      direction: CloudSyncInitialAction.upload,
    );
  }

  @override
  Future<void> disconnect() async {
    await _gate.cancelAndClose(_clearConnection);
  }

  Future<void> _clearConnection() async {
    final persisted = await _connectionStore.load();
    Object? cleanupError;
    StackTrace? cleanupStack;
    _backend = null;
    _coordinator = null;
    _testedWebDavBackend = null;
    _conflictSelections.clear();
    if (persisted != null &&
        persisted.draft.backend.usesOAuth &&
        persisted.draft.accountId.isNotEmpty) {
      try {
        final providers = _cloudDriveProviders;
        if (providers != null) {
          await providers
              .require(persisted.draft.backend.oauthProvider)
              .disconnect(persisted.draft.accountId);
        }
      } catch (error, stack) {
        cleanupError ??= error;
        cleanupStack ??= stack;
      }
    }
    await _connectionStore.clear();
    _set(CloudSyncUiState(deviceName: _state.deviceName));
    if (cleanupError != null) {
      Error.throwWithStackTrace(cleanupError, cleanupStack!);
    }
  }

  @override
  Future<void> resolveConflict(
    String conflictId,
    CloudSyncConflictChoice choice,
  ) async {
    if (_state.capabilityMode == CloudSyncCapabilityMode.manualBackupOnly) {
      throw StateError(
        'Conflict application is unavailable in manual backup mode.',
      );
    }
    _set(
      _state.copyWith(
        conflicts: _conflictSelections.chooseOne(
          _state.conflicts,
          conflictId,
          choice,
        ),
      ),
    );
  }

  @override
  Future<void> resolveAllConflicts(CloudSyncConflictChoice choice) async {
    if (_state.capabilityMode == CloudSyncCapabilityMode.manualBackupOnly) {
      throw StateError(
        'Conflict application is unavailable in manual backup mode.',
      );
    }
    _set(
      _state.copyWith(
        conflicts: _conflictSelections.chooseAll(_state.conflicts, choice),
      ),
    );
  }

  @override
  Future<void> respondToFfdkjInstallIntent({required bool install}) async {
    if (install) await _installFfdkjDictionary();
    await _pendingIntents.clearFfdkjIntent();
  }
}

bool _sameConnection(
  CloudSyncConnectionDraft left,
  CloudSyncConnectionDraft right,
) =>
    left.backend == right.backend &&
    left.serverUrl == right.serverUrl &&
    left.username == right.username &&
    left.secret == right.secret &&
    left.owner == right.owner &&
    left.repository == right.repository &&
    left.branch == right.branch &&
    left.path == right.path &&
    left.allowInsecureHttp == right.allowInsecureHttp &&
    left.accountId == right.accountId &&
    left.accountLabel == right.accountLabel;

class _TestedWebDavBackend {
  const _TestedWebDavBackend({
    required this.connection,
    required this.backend,
    required this.capability,
  });

  final CloudSyncConnectionDraft connection;
  final CloudSyncBackend backend;
  final CloudBackendCapability capability;
}
