import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/cloud_sync/change_review.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../adaptive/adaptive_chrome_placement.dart';
import '../../../adaptive/adaptive_pinned_header_sliver.dart';
import '../../../adaptive/adaptive_presenter.dart';
import '../../../adaptive/content_sized_adaptive_form.dart';
import '../../../providers/cloud_sync/cloud_sync_review_selection_provider.dart';
import '../../../providers/cloud_sync/cloud_sync_ui_provider.dart';
import '../../../themes/design_tokens.dart';
import 'cloud_sync_review_controls.dart';
import 'cloud_sync_review_footer.dart';
import 'cloud_sync_review_labels.dart';
import 'cloud_sync_review_rows.dart';

/// Lets the user tick what a pull or restore may change. Completes with true
/// to go ahead, false to call it off, and null to decide later.
Future<bool?> showCloudSyncReviewDialog({
  required BuildContext context,
  required CloudSyncPreviewView preview,
}) => AdaptivePresenter.showForm<bool>(
  context: context,
  title: preview.purpose == CloudSyncPreviewPurpose.restore
      ? context.l10n.cloudSync_reviewRestoreTitle
      : context.l10n.cloudSync_reviewPullTitle,
  dialogWidth: 760,
  maxCenteredHeight: 800,
  headerScrollsWithContent: true,
  builder: (context, scrollController) => _CloudSyncReviewBody(
    preview: preview,
    scrollController: scrollController,
  ),
);

class _CloudSyncReviewBody extends ConsumerStatefulWidget {
  const _CloudSyncReviewBody({
    required this.preview,
    required this.scrollController,
  });

  final CloudSyncPreviewView preview;
  final ScrollController scrollController;

  @override
  ConsumerState<_CloudSyncReviewBody> createState() =>
      _CloudSyncReviewBodyState();
}

class _CloudSyncReviewBodyState extends ConsumerState<_CloudSyncReviewBody> {
  /// Longer lists keep their height, so that filtering does not resize the
  /// dialog under the pointer.
  static const _maxContentSizedItems = 12;

  final _footerKey = GlobalKey();
  final _searchKey = GlobalKey();
  final _search = TextEditingController();
  final _collapsed = <CloudSyncItemCategory>{};
  final _expanded = <String>{};
  CloudSyncItemChangeKind? _kind;

  late final List<CloudSyncItemChange> _items = widget.preview.items
      .sortedBy<num>((item) => item.kind.index)
      .sortedBy<num>((item) => item.category.index);

  /// What the search looks through, by item id.
  late final Map<String, String> _searchedTexts = {
    for (final item in _items)
      item.id: [
        item.title,
        for (final detail in item.details) ...[detail.local, detail.remote],
      ].whereType<String>().join('\n').toLowerCase(),
  };

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Without the review it was opened for, there is nothing left to decide.
    ref.listen(
      cloudSyncUiStateProvider.select((state) => state.pendingPreview),
      (_, preview) {
        if (!identical(preview, widget.preview) &&
            (ModalRoute.of(context)?.isCurrent ?? false)) {
          Navigator.of(context).pop();
        }
      },
    );
    final selection = ref.watch(cloudSyncReviewSelectionProvider);
    final choice = ref.read(cloudSyncReviewSelectionProvider.notifier);
    final labels = CloudSyncReviewLabels(context.l10n, widget.preview.purpose);
    final visible = _visibleItems(labels);
    final header = AdaptivePanelHeaderScope.maybeHeaderOf(context)!;
    final controls = CloudSyncReviewControls(
      hint: labels.hint(isBaseLost: widget.preview.isBaseLost),
      labels: labels,
      items: _items,
      kind: _kind,
      search: _search,
      searchKey: _searchKey,
      selected: visible.where((item) => selection.contains(item.id)).length,
      total: visible.length,
      isDefault: choice.isDefault,
      onKindChanged: (kind) => setState(() => _kind = kind),
      onSearchChanged: () => setState(() {}),
      onSelected: (selected) => _select(visible, selected),
      onRestoreDefaults: choice.restoreDefaults,
    );
    final footer = KeyedSubtree(
      key: _footerKey,
      child: CloudSyncReviewFooter(
        purpose: widget.preview.purpose,
        labels: labels,
        selected: [
          for (final item in _items)
            if (selection.contains(item.id)) item,
        ],
        onDecided: (goAhead) => Navigator.of(context).pop(goAhead),
      ),
    );
    return AdaptiveChromePlacementBuilder(
      builder: (context, placement, probes) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: CustomScrollView(
              key: const ValueKey('cloud-sync-review-list'),
              controller: widget.scrollController,
              shrinkWrap: _items.length <= _maxContentSizedItems,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                // The footer stays even where the title has to scroll away.
                SliverToBoxAdapter(
                  child: probes.header(const SizedBox.shrink()),
                ),
                AdaptivePinnedHeaderSliver(
                  trailingExtent: placement.trailingExtent,
                  child: header,
                ),
                AdaptivePinnedHeaderSliver(
                  trailingExtent: placement.trailingExtent,
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  child: controls,
                ),
                // The list can be long, so without room for a fixed footer the
                // decision is easier to reach above it.
                if (!placement.footerFixed)
                  SliverToBoxAdapter(child: probes.footer(footer)),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: DesignTokens.spacingMd,
                  ),
                  sliver: visible.isEmpty
                      ? const SliverToBoxAdapter(child: _NoMatches())
                      : _list(visible, selection, labels),
                ),
              ],
            ),
          ),
          if (placement.footerFixed) probes.footer(footer),
        ],
      ),
    );
  }

  List<CloudSyncItemChange> _visibleItems(CloudSyncReviewLabels labels) {
    final query = _search.text.trim().toLowerCase();
    return [
      for (final item in _items)
        if ((_kind == null || item.kind == _kind) &&
            (query.isEmpty ||
                _searchedTexts[item.id]!.contains(query) ||
                labels.title(item).toLowerCase().contains(query)))
          item,
    ];
  }

  Widget _list(
    List<CloudSyncItemChange> visible,
    Set<String> selection,
    CloudSyncReviewLabels labels,
  ) {
    final groups = visible.groupListsBy((item) => item.category);
    final rows = [
      for (final MapEntry(key: category, value: items) in groups.entries) ...[
        (category, null),
        if (!_collapsed.contains(category))
          for (final item in items) (category, item),
      ],
    ];
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final (category, item) = rows[index];
        final items = groups[category]!;
        return item == null
            ? CloudSyncReviewGroupHeader(
                key: ValueKey('cloud-sync-review-group-${category.name}'),
                title: labels.category(category),
                selected: items
                    .where((item) => selection.contains(item.id))
                    .length,
                total: items.length,
                collapsed: _collapsed.contains(category),
                onSelected: (selected) => _select(items, selected),
                onCollapsed: (collapsed) =>
                    setState(() => _set(_collapsed, category, collapsed)),
              )
            : CloudSyncReviewItemRow(
                key: ValueKey('cloud-sync-review-item-${item.id}'),
                change: item,
                labels: labels,
                selected: selection.contains(item.id),
                expanded: _expanded.contains(item.id),
                isLast: identical(item, items.last),
                onSelected: (selected) => _select([item], selected),
                onExpanded: (expanded) =>
                    setState(() => _set(_expanded, item.id, expanded)),
              );
      },
    );
  }

  void _select(List<CloudSyncItemChange> items, bool selected) => ref
      .read(cloudSyncReviewSelectionProvider.notifier)
      .setSelected(items.map((item) => item.id), selected: selected);

  void _set<T>(Set<T> values, T value, bool present) =>
      present ? values.add(value) : values.remove(value);
}

class _NoMatches extends StatelessWidget {
  const _NoMatches();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: DesignTokens.spacingXl),
    child: Text(
      context.l10n.cloudSync_reviewNoMatches,
      textAlign: TextAlign.center,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}
