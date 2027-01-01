import 'package:flutter/material.dart';

import '../../../../core/cloud_sync/change_review.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../providers/cloud_sync/cloud_sync_ui_provider.dart';
import '../../../themes/design_tokens.dart';
import 'cloud_sync_review_labels.dart';

/// Sums up what the ticked items would do and takes the decision.
class CloudSyncReviewFooter extends StatelessWidget {
  const CloudSyncReviewFooter({
    super.key,
    required this.purpose,
    required this.labels,
    required this.selected,
    required this.onDecided,
  });

  final CloudSyncPreviewPurpose purpose;
  final CloudSyncReviewLabels labels;
  final List<CloudSyncItemChange> selected;

  /// Called with whether to go ahead.
  final ValueChanged<bool> onDecided;

  bool get _restores => purpose == CloudSyncPreviewPurpose.restore;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final deletes = selected.any(
      (item) => item.kind == CloudSyncItemChangeKind.deleted,
    );
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(
        DesignTokens.spacingMd,
        DesignTokens.spacingSm,
        DesignTokens.spacingMd,
        DesignTokens.spacingMd,
      ),
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.end,
        spacing: DesignTokens.spacingMd,
        overflowSpacing: DesignTokens.spacingXs,
        children: [
          CloudSyncReviewSummary(
            key: const ValueKey('cloud-sync-review-summary'),
            items: selected,
            labels: labels,
          ),
          OverflowBar(
            spacing: DesignTokens.spacingXs,
            overflowSpacing: DesignTokens.spacingXs,
            overflowAlignment: OverflowBarAlignment.end,
            children: [
              TextButton(
                key: const ValueKey('cloud-sync-review-cancel'),
                onPressed: () => onDecided(false),
                child: Text(
                  _restores
                      ? l10n.cloudSync_cancelRestore
                      : l10n.cloudSync_cancelPull,
                ),
              ),
              FilledButton(
                key: const ValueKey('cloud-sync-review-confirm'),
                style: deletes
                    ? FilledButton.styleFrom(
                        backgroundColor: colors.error,
                        foregroundColor: colors.onError,
                      )
                    : null,
                onPressed: _restores && selected.isEmpty
                    ? null
                    : () => onDecided(true),
                child: Text(
                  _restores
                      ? l10n.cloudSync_reviewRestoreCount(selected.length)
                      : selected.isEmpty
                      ? l10n.cloudSync_reviewKeepAll
                      : l10n.cloudSync_reviewPullCount(selected.length),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// How many items are overwritten, deleted and added.
class CloudSyncReviewSummary extends StatelessWidget {
  const CloudSyncReviewSummary({
    super.key,
    required this.items,
    required this.labels,
  });

  final List<CloudSyncItemChange> items;
  final CloudSyncReviewLabels labels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final counts = {
      for (final kind in CloudSyncItemChangeKind.values)
        kind: items.where((item) => item.kind == kind).length,
    }..removeWhere((_, count) => count == 0);
    return Text.rich(
      TextSpan(
        style: theme.textTheme.bodyMedium,
        children: [
          for (final (index, MapEntry(key: kind, value: count))
              in counts.entries.indexed) ...[
            if (index > 0) const TextSpan(text: ' · '),
            TextSpan(
              text: '${labels.kind(kind)} $count',
              style: kind == CloudSyncItemChangeKind.deleted
                  ? TextStyle(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w600,
                    )
                  : null,
            ),
          ],
        ],
      ),
    );
  }
}
