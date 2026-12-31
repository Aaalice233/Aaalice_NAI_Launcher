import 'package:flutter/material.dart';

import '../../../../core/cloud_sync/change_review.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../providers/cloud_sync/cloud_sync_ui_provider.dart';
import '../../../themes/design_tokens.dart';
import '../../../widgets/common/horizontal_segmented_control.dart';
import 'cloud_sync_review_labels.dart';
import 'cloud_sync_review_rows.dart';

/// Explains what a tick means and narrows the list down.
class CloudSyncReviewControls extends StatelessWidget {
  const CloudSyncReviewControls({
    super.key,
    required this.purpose,
    required this.labels,
    required this.items,
    required this.kind,
    required this.search,
    required this.searchKey,
    required this.selected,
    required this.total,
    required this.isDefault,
    required this.onKindChanged,
    required this.onSearchChanged,
    required this.onSelected,
    required this.onRestoreDefaults,
  });

  final CloudSyncPreviewPurpose purpose;
  final CloudSyncReviewLabels labels;
  final List<CloudSyncItemChange> items;
  final CloudSyncItemChangeKind? kind;
  final TextEditingController search;

  /// Keeps the field and its focus when it moves to another row.
  final GlobalKey searchKey;

  /// Ticked ones among the [total] items the filters let through.
  final int selected;
  final int total;
  final bool isDefault;
  final ValueChanged<CloudSyncItemChangeKind?> onKindChanged;
  final VoidCallback onSearchChanged;
  final ValueChanged<bool> onSelected;
  final VoidCallback onRestoreDefaults;

  static const _maxItemsWithoutSearch = 8;

  /// From this width on, the search fits between the ends of the selection row.
  /// A phone held sideways has no height left for a row of its own.
  static const _sharedRowExtent = 560.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final kinds = {for (final item in items) item.kind};
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DesignTokens.spacingMd,
        DesignTokens.spacingSm,
        DesignTokens.spacingMd,
        DesignTokens.spacingXs,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: DesignTokens.spacingSm,
        children: [
          Text(
            purpose == CloudSyncPreviewPurpose.restore
                ? context.l10n.cloudSync_reviewRestoreHint
                : context.l10n.cloudSync_reviewPullHint,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          if (kinds.length > 1) _kinds(context, kinds),
          items.length > _maxItemsWithoutSearch
              ? _searchAndSelection(context)
              : _selectionRow(context),
        ],
      ),
    );
  }

  Widget _searchAndSelection(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return LayoutBuilder(
      builder: (context, constraints) =>
          constraints.maxWidth >= _sharedRowExtent * scale
          ? Row(
              spacing: DesignTokens.spacingMd,
              children: [
                _selectAll(context),
                Expanded(child: _searchField(context)),
                _restoreDefaults(context),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: DesignTokens.spacingSm,
              children: [_searchField(context), _selectionRow(context)],
            ),
    );
  }

  Widget _kinds(BuildContext context, Set<CloudSyncItemChangeKind> kinds) {
    ButtonSegment<CloudSyncItemChangeKind?> segment(
      CloudSyncItemChangeKind? kind,
      String label,
      int count,
    ) => ButtonSegment(value: kind, label: Text('$label $count'));
    return HorizontalSegmentedControl(
      child: SegmentedButton<CloudSyncItemChangeKind?>(
        key: const ValueKey('cloud-sync-review-kinds'),
        showSelectedIcon: false,
        segments: [
          segment(null, context.l10n.cloudSync_reviewAllKinds, items.length),
          for (final kind in CloudSyncItemChangeKind.values)
            if (kinds.contains(kind))
              segment(
                kind,
                labels.kind(kind),
                items.where((item) => item.kind == kind).length,
              ),
        ],
        selected: {kind},
        onSelectionChanged: (selection) => onKindChanged(selection.single),
      ),
    );
  }

  Widget _searchField(BuildContext context) => KeyedSubtree(
    key: searchKey,
    child: TextField(
      key: const ValueKey('cloud-sync-review-search'),
      controller: search,
      onChanged: (_) => onSearchChanged(),
      decoration: InputDecoration(
        // As high as the checkbox it shares a row with.
        contentPadding: const EdgeInsets.symmetric(
          vertical: DesignTokens.spacingSm,
        ),
        hintText: context.l10n.cloudSync_reviewSearch,
        prefixIcon: const Icon(Icons.search),
        suffixIcon: search.text.isEmpty
            ? null
            : IconButton(
                tooltip: context.l10n.common_clear,
                onPressed: () {
                  search.clear();
                  onSearchChanged();
                },
                icon: const Icon(Icons.close),
              ),
      ),
    ),
  );

  Widget _selectionRow(BuildContext context) => OverflowBar(
    alignment: MainAxisAlignment.spaceBetween,
    children: [_selectAll(context), _restoreDefaults(context)],
  );

  Widget _selectAll(BuildContext context) => MergeSemantics(
    child: InkWell(
      key: const ValueKey('cloud-sync-review-select-all'),
      onTap: total == 0 ? null : () => onSelected(selected != total),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: DesignTokens.spacingXxs),
          SizedBox.square(
            dimension: 48,
            child: Checkbox(
              value: tickOf(selected, total),
              tristate: true,
              onChanged: total == 0
                  ? null
                  : (_) => onSelected(selected != total),
            ),
          ),
          Flexible(
            child: Text(
              context.l10n.cloudSync_reviewSelectedCount(selected, total),
              key: const ValueKey('cloud-sync-review-selected-count'),
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          const SizedBox(width: DesignTokens.spacingXs),
        ],
      ),
    ),
  );

  Widget _restoreDefaults(BuildContext context) => TextButton(
    key: const ValueKey('cloud-sync-review-defaults'),
    onPressed: isDefault ? null : onRestoreDefaults,
    child: Text(context.l10n.cloudSync_reviewRestoreDefaults),
  );
}
