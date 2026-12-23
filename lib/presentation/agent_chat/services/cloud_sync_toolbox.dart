import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/agent/agent_types.dart';
import '../../../core/cloud_sync/content_selection.dart';
import '../../../core/cloud_sync/operation.dart';
import '../../providers/cloud_sync/cloud_sync_error_reporter.dart';
import '../../providers/cloud_sync/cloud_sync_flight_gate.dart';
import '../../providers/cloud_sync/cloud_sync_ui_provider.dart';
import 'defined_agent_tool.dart';
import 'toolbox_json.dart';

class CloudSyncToolbox {
  CloudSyncToolbox(this._ref);

  final Ref _ref;

  List<AgentTool> tools() => [_push()];

  DefinedAgentTool _push() => DefinedAgentTool(
    name: 'cloud_sync_push',
    label: 'Push Cloud Backup',
    description:
        'Upload current local data as a new cloud backup and advance the '
        'remote current version, equivalent to "Push to cloud" in '
        'Settings -> Backup & Restore. Replaces the current remote version with '
        'local data, including newer changes pushed from other devices, '
        'without downloading or merging. Connection and synced content '
        'selection can only be configured by the user in Settings. Call only '
        'when the user asks to upload or sync, and once after finishing a '
        'batch of edits rather than after each edit. Waits for the upload to '
        'complete before returning.',
    parameters: toolboxObject(),
    executionModeOverride: ToolExecutionMode.sequential,
    executeWithControl: (_, __, signal, ___) => _executePush(signal),
  );

  Future<AgentToolResult> _executePush(AbortSignal? signal) async {
    final state = _ref.read(cloudSyncUiStateProvider);
    if (state.connectionStatus == CloudSyncConnectionStatus.restoring) {
      return agentToolError(
        'cloud_sync_restoring',
        'Cloud sync is restoring its saved connection. Try again shortly.',
      );
    }
    if (!state.isConnected) {
      final reason = state.error;
      return agentToolError(
        'cloud_sync_not_connected',
        'Cloud sync is not connected. Connect a backend in Settings -> Backup & Restore first.',
        details: {if (reason != null && reason.isNotEmpty) 'reason': reason},
      );
    }
    if (state.needsPreviewConfirmation) {
      return agentToolError(
        'cloud_sync_preview_pending',
        'A cloud sync preview is awaiting confirmation in Settings -> Backup & Restore. Confirm or finish it first.',
      );
    }
    if (state.activityStatus != CloudSyncActivityStatus.idle) {
      return agentToolError(
        'cloud_sync_busy',
        'Another cloud sync operation is already in progress.',
      );
    }

    final port = _ref.read(cloudSyncUiPortProvider);
    void onAbort(String? _) => unawaited(port.cancel());

    try {
      // Register abort forwarding only after pushNow() claims its own flight so
      // an aborted call cannot cancel an unrelated operation.
      final push = port.pushNow();
      signal?.addListener(onAbort);
      await push;
    } on CloudSyncOperationInProgressException {
      return agentToolError(
        'cloud_sync_busy',
        'Another cloud sync operation is already in progress.',
      );
    } on OperationCancelledException {
      return agentToolError(
        'cloud_sync_cancelled',
        'Cloud backup upload was cancelled.',
      );
    } catch (error) {
      final reason = cloudSyncErrorMessage(error);
      return agentToolError(
        'cloud_sync_failed',
        'Cloud backup upload failed ($reason).',
        details: {'reason': reason},
      );
    } finally {
      signal?.removeListener(onAbort);
    }

    final completed = _ref.read(cloudSyncUiStateProvider);
    return agentToolJsonResult({
      'ok': true,
      'backend': completed.backend?.name,
      'snapshot_id': completed.remoteRevision,
      'last_sync': completed.lastSync?.toIso8601String(),
      'content': _contentJson(completed.contentSelection),
    });
  }

  static Map<String, bool> _contentJson(CloudSyncContentSelection selection) =>
      {
        'settings': selection.includeSettings,
        'prompts_and_tags': selection.includePromptsAndTags,
        'tag_thumbnails':
            selection.includePromptsAndTags && selection.includeTagThumbnails,
        'online_gallery_settings': selection.includeOnlineGallerySettings,
        'online_gallery_favorites': selection.includeOnlineGalleryFavorites,
        'gallery_albums': selection.includeGalleryAlbums,
        'fixed_tag_usage': selection.includeFixedTagUsage,
        'agent_system_prompt': selection.includeAgentSystemPrompt,
        'skills': selection.includeSkills,
        'vibes': selection.includeVibes,
        'precise_references': selection.includePreciseReferences,
      };
}
