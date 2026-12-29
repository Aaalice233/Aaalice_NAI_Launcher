import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/localization_extension.dart';
import '../../../providers/cloud_sync/cloud_sync_ui_provider.dart';
import '../../../themes/design_tokens.dart';
import '../cloud_sync_widgets.dart';
import 'cloud_sync_review_flow.dart';
import 'cloud_sync_review_footer.dart';
import 'cloud_sync_review_labels.dart';

/// Stands for a pull or restore that waits for the user to choose.
class CloudSyncReviewPanel extends ConsumerWidget {
  const CloudSyncReviewPanel({super.key, required this.state});

  final CloudSyncUiState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final preview = state.pendingPreview!;
    final restores = preview.purpose == CloudSyncPreviewPurpose.restore;
    return CloudSyncSection(
      title: restores
          ? l10n.cloudSync_restorePreviewTitle
          : l10n.cloudSync_pullReviewTitle,
      subtitle: restores
          ? l10n.cloudSync_restorePreviewDescription
          : l10n.cloudSync_pullReviewDescription,
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.end,
        spacing: DesignTokens.spacingMd,
        overflowSpacing: DesignTokens.spacingXs,
        children: [
          CloudSyncReviewSummary(
            items: preview.items,
            labels: CloudSyncReviewLabels(l10n, preview.purpose),
          ),
          OverflowBar(
            spacing: DesignTokens.spacingXs,
            overflowSpacing: DesignTokens.spacingXs,
            overflowAlignment: OverflowBarAlignment.end,
            children: [
              TextButton(
                key: const ValueKey('cloud-sync-review-discard'),
                onPressed: state.isBusy
                    ? null
                    : () => discardCloudSyncReview(context, ref),
                child: Text(
                  restores
                      ? l10n.cloudSync_cancelRestore
                      : l10n.cloudSync_cancelPull,
                ),
              ),
              FilledButton(
                key: const ValueKey('cloud-sync-review-open'),
                onPressed: state.isBusy
                    ? null
                    : () => decideOnCloudSyncReview(context, ref),
                child: Text(l10n.cloudSync_reviewOpen),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
