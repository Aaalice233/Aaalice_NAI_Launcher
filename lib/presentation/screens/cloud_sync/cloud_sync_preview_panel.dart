import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/localization_extension.dart';
import '../../providers/cloud_sync/cloud_sync_ui_provider.dart';
import 'cloud_sync_widgets.dart';

/// Sums up a merge, which is confirmed as a whole.
class CloudSyncPreviewPanel extends ConsumerWidget {
  const CloudSyncPreviewPanel({super.key, required this.state});

  final CloudSyncUiState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = state.pendingPreview!;
    final hasUnresolved = state.conflicts.any((item) => item.choice == null);
    return CloudSyncSection(
      title: context.l10n.cloudSync_mergePreviewTitle,
      subtitle: context.l10n.cloudSync_mergePreviewDescription,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (preview.conflictSafeDeletionCount > 0) ...[
            CloudSyncStatusBanner(
              icon: Icons.warning_amber_rounded,
              title: context.l10n.cloudSync_previewDeletesTitle,
              message: context.l10n.cloudSync_previewDeletesDescription(
                preview.conflictSafeDeletionCount,
              ),
              warning: true,
            ),
            const SizedBox(height: 12),
          ],
          if (preview.changes.isEmpty)
            Text(context.l10n.cloudSync_previewNoChanges)
          else
            for (final row in preview.changes)
              ListTile(
                key: ValueKey('cloud-sync-preview-${row.kind.name}'),
                contentPadding: EdgeInsets.zero,
                title: Text(_kindLabel(context, row.kind)),
                subtitle: Text(
                  context.l10n.cloudSync_previewCounts(
                    row.added,
                    row.modified,
                    row.deleted,
                  ),
                ),
              ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              key: const ValueKey('cloud-sync-confirm-preview'),
              onPressed: state.isBusy || hasUnresolved
                  ? null
                  : () => runCloudSyncAction(
                      context,
                      ref.read(cloudSyncUiPortProvider).applyPendingPreview,
                    ),
              icon: const Icon(Icons.merge_outlined),
              label: Text(context.l10n.cloudSync_confirmMerge),
            ),
          ),
        ],
      ),
    );
  }
}

String _kindLabel(BuildContext context, CloudSyncDataKind kind) =>
    switch (kind) {
      CloudSyncDataKind.settings => context.l10n.cloudSync_kindSettings,
      CloudSyncDataKind.prompts => context.l10n.cloudSync_kindPrompts,
      CloudSyncDataKind.galleries => context.l10n.cloudSync_kindGalleries,
      CloudSyncDataKind.largeBinary => context.l10n.cloudSync_kindLargeFiles,
    };
