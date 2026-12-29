import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/cloud_sync/change_review.dart';
import 'cloud_sync_ui_provider.dart';

/// Ids of the ticked items of the pending pull or restore. Kept outside the
/// dialog, so that closing it does not lose the choice.
final cloudSyncReviewSelectionProvider =
    NotifierProvider<CloudSyncReviewSelection, Set<String>>(
      CloudSyncReviewSelection.new,
    );

class CloudSyncReviewSelection extends Notifier<Set<String>> {
  late CloudSyncSelectionRules _rules;
  late Set<String> _defaults;

  @override
  Set<String> build() {
    final preview = ref.watch(
      cloudSyncUiStateProvider.select((state) => state.pendingPreview),
    );
    final items = preview?.items ?? const <CloudSyncItemChange>[];
    _rules = CloudSyncSelectionRules(items);
    _defaults = _rules.select(_rules.defaults, [
      // Bringing back what was deleted here is what a restore is for.
      if (preview?.purpose == CloudSyncPreviewPurpose.restore)
        for (final item in items)
          if (item.kind == CloudSyncItemChangeKind.added) item.id,
    ]);
    return _defaults;
  }

  bool get isDefault =>
      state.length == _defaults.length && state.containsAll(_defaults);

  void setSelected(Iterable<String> ids, {required bool selected}) => state =
      selected ? _rules.select(state, ids) : _rules.deselect(state, ids);

  void restoreDefaults() => state = _defaults;
}
