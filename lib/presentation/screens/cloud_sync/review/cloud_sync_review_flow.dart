import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/localization_extension.dart';
import '../../../providers/cloud_sync/cloud_sync_review_selection_provider.dart';
import '../../../providers/cloud_sync/cloud_sync_ui_provider.dart';
import '../../../widgets/app_branch_visibility.dart';
import '../../../widgets/common/app_toast.dart';
import '../cloud_sync_widgets.dart';
import 'cloud_sync_review_dialog.dart';

/// Pulls the latest backup, asking first if it would change anything here.
Future<void> pullCloudBackup(BuildContext context, WidgetRef ref) => _compare(
  context,
  ref,
  CloudSyncPreviewPurpose.pull,
  ref.read(cloudSyncUiPortProvider).pullNow,
);

/// Shows what restoring an earlier backup would change.
Future<void> restoreCloudBackup(
  BuildContext context,
  WidgetRef ref,
  String snapshotId,
) => _compare(
  context,
  ref,
  CloudSyncPreviewPurpose.restore,
  () => ref.read(cloudSyncUiPortProvider).previewRestoreSnapshot(snapshotId),
);

Future<void> _compare(
  BuildContext context,
  WidgetRef ref,
  CloudSyncPreviewPurpose purpose,
  Future<CloudSyncPullReport?> Function() start,
) => runCloudSyncAction(context, () async {
  final report = await start();
  if (!context.mounted) return;
  if (report != null) {
    _announce(context, purpose, report);
  } else if (AppBranchVisibility.of(context) &&
      (ModalRoute.of(context)?.isCurrent ?? true)) {
    await decideOnCloudSyncReview(context, ref);
  }
});

/// Lets the user choose from the pending pull or restore and carries it out.
Future<void> decideOnCloudSyncReview(
  BuildContext context,
  WidgetRef ref,
) async {
  final preview = ref.read(cloudSyncUiStateProvider).pendingPreview;
  if (preview == null) return;
  final goesAhead = await showCloudSyncReviewDialog(
    context: context,
    preview: preview,
  );
  if (goesAhead == null || !context.mounted) return;
  if (!goesAhead) return discardCloudSyncReview(context, ref);
  await runCloudSyncAction(context, () async {
    final selection = ref.read(cloudSyncReviewSelectionProvider);
    final report = await ref
        .read(cloudSyncUiPortProvider)
        .confirmPreview(selection);
    if (context.mounted) {
      _announce(context, preview.purpose, report, keptAll: selection.isEmpty);
    }
  });
}

Future<void> discardCloudSyncReview(BuildContext context, WidgetRef ref) =>
    runCloudSyncAction(
      context,
      ref.read(cloudSyncUiPortProvider).discardPreview,
    );

void _announce(
  BuildContext context,
  CloudSyncPreviewPurpose purpose,
  CloudSyncPullReport report, {
  bool keptAll = false,
}) {
  final l10n = context.l10n;
  final restores = purpose == CloudSyncPreviewPurpose.restore;
  final CloudSyncPullReport(:applied, :kept) = report;
  if (kept > 0) {
    AppToast.warning(context, l10n.cloudSync_reviewKeptEdited(kept));
  }
  if (applied > 0) {
    AppToast.success(
      context,
      restores
          ? l10n.cloudSync_restoreApplied(applied)
          : l10n.cloudSync_pullApplied(applied),
    );
  } else if (keptAll) {
    AppToast.info(context, l10n.cloudSync_reviewKeptAll);
  } else if (kept == 0) {
    AppToast.info(
      context,
      restores ? l10n.cloudSync_restoreUpToDate : l10n.cloudSync_pullUpToDate,
    );
  }
}
