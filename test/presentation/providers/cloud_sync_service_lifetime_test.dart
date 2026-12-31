import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:nai_launcher/core/cloud_sync/backend/cloud_sync_backend.dart';
import 'package:nai_launcher/core/cloud_sync/cloud_drive_provider.dart';
import 'package:nai_launcher/core/cloud_sync/content_selection.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_config.dart';
import 'package:nai_launcher/core/cloud_sync/oauth/cloud_drive_oauth_models.dart';
import 'package:nai_launcher/core/constants/storage_keys.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/core/storage/secure_storage_service.dart';
import 'package:nai_launcher/presentation/agent_settings/providers/agent_settings_provider.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_provider_wiring.dart';
import 'package:nai_launcher/presentation/providers/cloud_sync/cloud_sync_ui_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../core/cloud_sync/coordinator_test_backend.dart';

void main() {
  late Directory root;
  late PathProviderPlatform originalPathProvider;
  late _GatedBackend cloud;
  late ProviderContainer container;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cloud-sync-lifetime-');
    originalPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _SupportPathProvider(root.path);
    Hive.init('${root.path}/hive');
    await Hive.openBox<dynamic>(StorageKeys.settingsBox);
    await Hive.openBox<dynamic>(StorageKeys.localFavoritesBox);
    cloud = _GatedBackend();
    container = ProviderContainer(
      overrides: [
        secureStorageServiceProvider.overrideWithValue(_MemorySecureStorage()),
        cloudDriveProviderRegistryProvider.overrideWithValue(
          CloudDriveProviderRegistry([_MemoryCloudDrive(cloud)]),
        ),
        agentSettingsProvider.overrideWith(
          () => AgentSettingsNotifier(
            supportDirectory: root,
            workspaceDirectory: root,
            environment: const {},
          ),
        ),
      ],
    );
    await container
        .read(cloudSyncUiPortProvider)
        .connect(
          const CloudSyncConnectRequest(
            connection: CloudSyncConnectionDraft(
              backend: CloudSyncBackendKind.oneDrive,
              accountId: 'memory-account',
              path: 'backup',
            ),
            dataKinds: {CloudSyncDataKind.settings},
            contentSelection: CloudSyncContentSelection(
              includePromptsAndTags: false,
              includeTagThumbnails: false,
              includeOnlineGallerySettings: false,
              includeOnlineGalleryFavorites: false,
              includeGalleryAlbums: false,
              includeFixedTagUsage: false,
              includeAgentSystemPrompt: false,
              includeSkills: false,
            ),
          ),
        );
  });

  tearDown(() async {
    container.dispose();
    await Hive.close();
    PathProviderPlatform.instance = originalPathProvider;
    await root.delete(recursive: true);
  });

  CloudSyncUiState uiState() => container.read(cloudSyncUiStateProvider);

  test('a rebuilt storage service leaves the connection usable', () async {
    expect(uiState().isConnected, isTrue);

    container.invalidate(localStorageServiceProvider);
    await container.read(cloudSyncUiPortProvider).pushNow();

    expect(cloud.head, isNotNull);
    expect(uiState().isConnected, isTrue);
    expect(uiState().lastSync, isNotNull);
  });

  test('a push in flight finishes across a storage service rebuild', () async {
    final gate = cloud.commitGate = Completer<void>();
    final push = container.read(cloudSyncUiPortProvider).pushNow();
    await Future.any([cloud.commitStarted.future, push]);
    expect(uiState().isBusy, isTrue);

    container.invalidate(localStorageServiceProvider);
    container.read(cloudSyncUiPortProvider);
    await container.pump();
    gate.complete();
    await push;

    expect(uiState().isBusy, isFalse);
    expect(uiState().error, isNull);
    expect(uiState().lastSync, isNotNull);
  });
}

class _GatedBackend extends CoordinatorTestBackend {
  Completer<void>? commitGate;
  final commitStarted = Completer<void>();

  @override
  Future<CloudCommitResult> commitHead(
    Uint8List bytes, {
    required String? expectedRevision,
  }) async {
    if (!commitStarted.isCompleted) commitStarted.complete();
    await commitGate?.future;
    return super.commitHead(bytes, expectedRevision: expectedRevision);
  }
}

class _MemoryCloudDrive implements CloudDriveProvider {
  _MemoryCloudDrive(this._backend);

  final CloudSyncBackend _backend;

  @override
  CloudDriveOAuthProvider get id => CloudDriveOAuthProvider.oneDrive;

  @override
  CloudDriveOAuthConfigDiagnostic diagnose() => throw UnimplementedError();

  @override
  Future<CloudDriveOAuthSession> connect() => throw UnimplementedError();

  @override
  Future<void> cancelConnect() async {}

  @override
  CloudSyncBackend createBackend({
    required String accountId,
    required String namespace,
  }) => _backend;

  @override
  Future<void> disconnect(String accountId) async {}
}

class _MemorySecureStorage extends SecureStorageService {
  String? _credentials;

  @override
  Future<void> saveCloudSyncCredentials(String encodedCredentials) async =>
      _credentials = encodedCredentials;

  @override
  Future<String?> getCloudSyncCredentials() async => _credentials;

  @override
  Future<void> clearCloudSyncSecrets() async => _credentials = null;
}

class _SupportPathProvider extends PathProviderPlatform {
  _SupportPathProvider(this._supportPath);

  final String _supportPath;

  @override
  Future<String?> getApplicationSupportPath() async => _supportPath;
}
