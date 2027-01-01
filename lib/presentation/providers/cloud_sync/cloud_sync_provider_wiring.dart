import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/autocomplete/autocomplete_providers.dart';
import '../../../core/cloud_sync/backend/cloud_namespace.dart';
import '../../../core/cloud_sync/backend/github_cloud_sync_backend.dart';
import '../../../core/cloud_sync/backend/google_drive_cloud_sync_backend.dart';
import '../../../core/cloud_sync/backend/onedrive_cloud_sync_backend.dart';
import '../../../core/cloud_sync/backend/webdav_cloud_sync_backend.dart';
import '../../../core/cloud_sync/backend/webdav_backend_config.dart';
import '../../../core/cloud_sync/cloud_drive_provider.dart';
import '../../../core/cloud_sync/coordinator.dart';
import '../../../core/cloud_sync/content_selection.dart';
import '../../../core/cloud_sync/journal.dart';
import '../../../core/cloud_sync/oauth/cloud_drive_oauth_factory.dart';
import '../../../core/cloud_sync/oauth/cloud_drive_oauth_models.dart';
import '../../../core/constants/storage_keys.dart';
import '../../../core/services/android_foreground_task_service.dart';
import '../../../core/storage/local_storage_service.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../../data/cloud_sync/app_cloud_sync_adapters.dart';
import '../../../data/cloud_sync/app_cloud_sync_data_source.dart';
import '../../../data/cloud_sync/agent_cloud_sync_adapters.dart';
import '../../../data/cloud_sync/cloud_sync_data_adapter_registry.dart';
import '../../../data/cloud_sync/compressed_preview_cache.dart';
import '../../../data/cloud_sync/verified_blob_store.dart';
import '../../../data/services/precise_ref_library_storage_service.dart';
import '../../../data/services/tag_library_io_service.dart';
import '../../../data/services/vibe_library_storage_service.dart';
import '../online_gallery_local_favorites_provider.dart';
import '../../agent_settings/providers/agent_settings_provider.dart';
import 'cloud_sync_application_service.dart';
import 'cloud_sync_runtime_refresh.dart';
import 'cloud_sync_ui_provider.dart';

final cloudSyncApplicationStateProvider =
    NotifierProvider<CloudSyncApplicationStateNotifier, CloudSyncUiState>(
      CloudSyncApplicationStateNotifier.new,
    );

class CloudSyncApplicationStateNotifier extends Notifier<CloudSyncUiState> {
  @override
  CloudSyncUiState build() => const CloudSyncUiState();

  void setUiState(CloudSyncUiState next) {
    if (!ref.mounted) return;
    state = next;
  }
}

final cloudDriveOAuthRuntimeProvider = Provider<CloudDriveOAuthRuntime>((ref) {
  return createCloudDriveOAuthRuntime(ref.watch(secureStorageServiceProvider));
});

final cloudDriveProviderRegistryProvider = Provider<CloudDriveProviderRegistry>(
  (ref) {
    final runtime = ref.watch(cloudDriveOAuthRuntimeProvider);
    return CloudDriveProviderRegistry([
      OAuthCloudDriveProvider(
        id: CloudDriveOAuthProvider.googleDrive,
        config: runtime.config,
        tokens: runtime.tokens,
        backendBuilder: ({required accessTokenProvider, required namespace}) =>
            GoogleDriveCloudSyncBackend(
              accessTokenProvider: accessTokenProvider,
              namespace: namespace,
            ),
      ),
      OAuthCloudDriveProvider(
        id: CloudDriveOAuthProvider.oneDrive,
        config: runtime.config,
        tokens: runtime.tokens,
        backendBuilder: ({required accessTokenProvider, required namespace}) =>
            OneDriveCloudSyncBackend(
              accessTokenProvider: accessTokenProvider,
              namespace: namespace,
            ),
      ),
    ]);
  },
);

final cloudSyncApplicationServiceProvider =
    Provider<CloudSyncApplicationService>((ref) {
      // A rebuild would drop the connection and any transfer in progress.
      final local = ref.read(localStorageServiceProvider);
      final driveProviders = ref.watch(cloudDriveProviderRegistryProvider);
      final foreground = ref.watch(androidForegroundTaskServiceProvider);
      final service = CloudSyncApplicationService(
        secureStorage: ref.watch(secureStorageServiceProvider),
        cloudDriveProviders: driveProviders,
        localStorage: local,
        installFfdkjDictionary: () =>
            ref.read(zhDictionaryServiceProvider).installOrUpdate(),
        runInForeground: <T>(transfer) =>
            foreground.run<T>(AndroidForegroundTask.cloudBackup, transfer),
        onState: (state) =>
            ref.read(cloudSyncApplicationStateProvider.notifier).setUiState(
              state,
            ),
        backendFactory: (draft) {
          final namespace = cloudSyncV3Namespace(draft.path);
          return switch (draft.backend) {
            CloudSyncBackendKind.webDav => _createWebDavBackend(
              draft,
              namespace,
            ),
            CloudSyncBackendKind.github => GitHubCloudSyncBackend(
              owner: draft.owner,
              repository: draft.repository,
              branch: draft.branch,
              token: draft.secret,
              namespace: namespace,
            ),
            CloudSyncBackendKind.googleDrive || CloudSyncBackendKind.oneDrive =>
              driveProviders
                  .require(draft.backend.oauthProvider)
                  .createBackend(
                    accountId: draft.accountId,
                    namespace: namespace,
                  ),
          };
        },
        coordinatorFactory:
            (backend, scope, contentSelection, connection) async {
              final support = await getApplicationSupportDirectory();
              final root = _cloudSyncLocalRoot(support, connection);
              final blobs = VerifiedBlobStore(root);
              final agentSkills = AgentSkillsCloudSyncAdapter(
                roots: await ref
                    .read(agentSettingsProvider.notifier)
                    .skillBackupRoots(),
                selectedSkillIds: contentSelection.selectedSkillIds,
              );
              final all = createAppCloudSyncAdapterRegistry(
                localStorage: local,
                vibeLibrary: ref.read(vibeLibraryStorageServiceProvider),
                preciseRefLibrary: ref.read(
                  preciseRefLibraryStorageServiceProvider,
                ),
                onlineFavorites: ref.read(
                  onlineGalleryLocalFavoritesRepositoryProvider,
                ),
                tagLibraryIO: TagLibraryIOService(),
                tagPreviewCache: CompressedPreviewCache(root, blobs),
                isFfdkjInstalled: () =>
                    ref.read(zhDictionaryServiceProvider).state.isInstalled,
                recordPendingFfdkjInstallIntent: () => local.setSetting(
                  StorageKeys.cloudSyncPendingFfdkjInstall,
                  true,
                ),
                contentSelection: contentSelection.copyWith(
                  includeSettings:
                      contentSelection.includeSettings &&
                      scope.contains(CloudSyncDataKind.settings),
                  includePromptsAndTags:
                      contentSelection.includePromptsAndTags &&
                      scope.contains(CloudSyncDataKind.prompts),
                  includeOnlineGallerySettings:
                      contentSelection.includeOnlineGallerySettings &&
                      scope.contains(CloudSyncDataKind.galleries),
                  includeOnlineGalleryFavorites:
                      contentSelection.includeOnlineGalleryFavorites &&
                      scope.contains(CloudSyncDataKind.galleries),
                  includeGalleryAlbums:
                      contentSelection.includeGalleryAlbums &&
                      scope.contains(CloudSyncDataKind.galleries),
                  includeFixedTagUsage:
                      contentSelection.includeFixedTagUsage &&
                      scope.contains(CloudSyncDataKind.galleries),
                ),
                agentSkills: agentSkills,
              );
              final registry = CloudSyncDataAdapterRegistry(
                all.adapters,
                activeAdapterIds: {
                  for (final adapter in all.adapters)
                    if (isCloudSyncAdapterInScope(
                      adapter.id,
                      scope,
                      contentSelection,
                    ))
                      adapter.id,
                },
                afterApply: (adapterIds) =>
                    refreshCloudSyncRuntime(ref, adapterIds),
              );
              return SyncCoordinator(
                backend: backend,
                dataSource: AppCloudSyncDataSource(
                  registry: registry,
                  root: root,
                  blobs: blobs,
                ),
                journalStore: JournalStore(File('${root.path}/journal.json')),
              );
            },
      );
      ref.onDispose(service.dispose);
      return service;
    });

Directory _cloudSyncLocalRoot(
  Directory support,
  CloudSyncConnectionDraft connection,
) {
  if (connection.backend.usesOAuth && connection.accountId.isEmpty) {
    throw StateError('Cloud-drive account identity is missing.');
  }
  final namespace = cloudSyncV3Namespace(connection.path);
  final identity = switch (connection.backend) {
    CloudSyncBackendKind.webDav =>
      '${connection.serverUrl}\n${connection.username}\n$namespace',
    CloudSyncBackendKind.github =>
      '${connection.owner}\n${connection.repository}\n'
          '${connection.branch}\n$namespace',
    CloudSyncBackendKind.googleDrive ||
    CloudSyncBackendKind.oneDrive => '${connection.accountId}\n$namespace',
  };
  final connectionHash = sha256.convert(utf8.encode(identity));
  return Directory(
    '${support.path}/cloud-sync-v3/providers/'
    '${connection.backend.name}/$connectionHash',
  );
}

WebDavCloudSyncBackend _createWebDavBackend(
  CloudSyncConnectionDraft draft,
  String namespace,
) {
  final config = WebDavBackendConfig(
    baseUri: Uri.parse(draft.serverUrl),
    namespace: namespace,
    allowInsecureHttp: draft.allowInsecureHttp,
  );
  return WebDavCloudSyncBackend.fromConfig(
    config: config,
    username: draft.username,
    password: draft.secret,
  );
}

bool isCloudSyncAdapterInScope(
  String id,
  Set<CloudSyncDataKind> scope,
  CloudSyncContentSelection contentSelection,
) {
  if (id == 'agent-system-prompt') {
    return contentSelection.includeAgentSystemPrompt;
  }
  if (id == 'agent-skills') return contentSelection.includeSkills;
  if (id == 'vibe-library') return contentSelection.includeVibes;
  if (id == 'precise-ref-library') {
    return contentSelection.includePreciseReferences;
  }
  if (id == 'online-gallery-favorites') {
    return contentSelection.includeOnlineGalleryFavorites &&
        scope.contains(CloudSyncDataKind.galleries);
  }
  if (id == 'gallery-albums') {
    return contentSelection.includeGalleryAlbums &&
        scope.contains(CloudSyncDataKind.galleries);
  }
  if (id == 'fixed-tag-usage') {
    return contentSelection.includeFixedTagUsage &&
        scope.contains(CloudSyncDataKind.galleries);
  }
  if (id == 'gallery-blacklist') {
    return contentSelection.includeOnlineGallerySettings &&
        scope.contains(CloudSyncDataKind.galleries);
  }
  if (id == 'portable-settings') {
    return (contentSelection.includeSettings &&
            scope.contains(CloudSyncDataKind.settings)) ||
        (contentSelection.includePromptsAndTags &&
            scope.contains(CloudSyncDataKind.prompts)) ||
        (contentSelection.includeOnlineGallerySettings &&
            scope.contains(CloudSyncDataKind.galleries));
  }
  if (id == 'user-tag-library' ||
      id == 'tag-favorites' ||
      id == 'tag-templates' ||
      id == 'random-presets' ||
      id == 'prompt-assistant-profile' ||
      id == 'ffdkj-install-intent') {
    return contentSelection.includePromptsAndTags &&
        scope.contains(CloudSyncDataKind.prompts);
  }
  if (id.contains('prompt') ||
      id.contains('tag') ||
      id == 'random-presets' ||
      id == 'ffdkj-install-intent') {
    return scope.contains(CloudSyncDataKind.prompts);
  }
  return scope.contains(CloudSyncDataKind.settings);
}
