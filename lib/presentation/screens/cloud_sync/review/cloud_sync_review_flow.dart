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
Future<void> pullCloudBackup(BuildContext context) =>
    _compare(context, CloudSyncPreviewPurpose.pull, (port) => port.pullNow());

/// Shows what restoring an earlier backup would change.
Future<void> restoreCloudBackup(BuildContext context, String snapshotId) =>
    _compare(
      context,
      CloudSyncPreviewPurpose.restore,
      (port) => port.previewRestoreSnapshot(snapshotId),
    );

Future<void> _compare(
  BuildContext context,
  CloudSyncPreviewPurpose purpose,
  Future<CloudSyncPullReport?> Function(CloudSyncUiPort port) start,
) {
  final page = cloudSyncPageOf(context);
  return runCloudSyncAction(page, () async {
    final report = await start(_portOf(page));
    if (!page.mounted) return;
    if (report != null) {
      _announce(page, purpose, report);
    } else if (AppBranchVisibility.of(page) &&
        (ModalRoute.of(page)?.isCurrent ?? true)) {
      await decideOnCloudSyncReview(page);
    }
  });
}

/// Lets the user choose from the pending pull or restore and carries it out.
Future<void> decideOnCloudSyncReview(BuildContext context) async {
  final page = cloudSyncPageOf(context);
  final container = ProviderScope.containerOf(page, listen: false);
  final preview = container.read(cloudSyncUiStateProvider).pendingPreview;
  if (preview == null) return;
  final goesAhead = await showCloudSyncReviewDialog(
    context: page,
    preview: preview,
  );
  if (goesAhead == null || !page.mounted) return;
  if (!goesAhead) return discardCloudSyncReview(page);
  await runCloudSyncAction(page, () async {
    final selection = container.read(cloudSyncReviewSelectionProvider);
    final report = await _portOf(page).confirmPreview(selection);
    if (page.mounted) {
      _announce(page, preview.purpose, report, keptAll: selection.isEmpty);
    }
  });
}

Future<void> discardCloudSyncReview(BuildContext context) =>
    runCloudSyncAction(context, _portOf(context).discardPreview);

CloudSyncUiPort _portOf(BuildContext context) => ProviderScope.containerOf(
  context,
  listen: false,
).read(cloudSyncUiPortProvider);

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
