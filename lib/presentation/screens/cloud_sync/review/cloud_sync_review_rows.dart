import 'package:flutter/material.dart';

import '../../../../core/cloud_sync/change_review.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../themes/core/layered_surface_style.dart';
import '../../../themes/design_tokens.dart';
import '../../../widgets/common/heading_semantics.dart';
import 'cloud_sync_review_comparison.dart';
import 'cloud_sync_review_labels.dart';

/// Names a group of items and ticks all of them at once.
class CloudSyncReviewGroupHeader extends StatelessWidget {
  const CloudSyncReviewGroupHeader({
    super.key,
    required this.title,
    required this.selected,
    required this.total,
    required this.collapsed,
    required this.onSelected,
    required this.onCollapsed,
  });

  final String title;
  final int selected;
  final int total;
  final bool collapsed;
  final ValueChanged<bool> onSelected;
  final ValueChanged<bool> onCollapsed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _GroupSurface(
      isFirst: true,
      isLast: collapsed,
      child: _TickedRow(
        value: tickOf(selected, total),
        onSelected: onSelected,
        label: Wrap(
          spacing: DesignTokens.spacingXs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            HeadingSemantics(
              level: 3,
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              '$selected / $total',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        trailing: _ExpandButton(
          expanded: !collapsed,
          tooltip: collapsed
              ? context.l10n.common_expand
              : context.l10n.common_collapse,
          onPressed: () => onCollapsed(!collapsed),
        ),
      ),
    );
  }
}

/// One item with what happens to it once it is ticked.
class CloudSyncReviewItemRow extends StatelessWidget {
  const CloudSyncReviewItemRow({
    super.key,
    required this.change,
    required this.labels,
    required this.selected,
    required this.expanded,
    required this.isLast,
    required this.onSelected,
    required this.onExpanded,
  });

  final CloudSyncItemChange change;
  final CloudSyncReviewLabels labels;
  final bool selected;
  final bool expanded;
  final bool isLast;
  final ValueChanged<bool> onSelected;
  final ValueChanged<bool> onExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _GroupSurface(
      isLast: isLast,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TickedRow(
            value: selected,
            onSelected: onSelected,
            label: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  labels.title(change),
                  maxLines: expanded ? null : 2,
                  overflow: expanded ? null : TextOverflow.ellipsis,
                  style: theme.textTheme.bodyLarge,
                ),
                _summary(theme),
              ],
            ),
            trailing: change.details.isEmpty
                ? null
                : _ExpandButton(
                    expanded: expanded,
                    tooltip: expanded
                        ? context.l10n.common_collapse
                        : context.l10n.cloudSync_reviewCompare,
                    onPressed: () => onExpanded(!expanded),
                  ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                _TickedRow.labelInset,
                DesignTokens.spacingXs,
                DesignTokens.spacingMd,
                DesignTokens.spacingMd,
              ),
              child: CloudSyncReviewComparison(change: change, labels: labels),
            ),
        ],
      ),
    );
  }

  Widget _summary(ThemeData theme) {
    final colors = theme.colorScheme;
    final parts = labels.changedParts(change);
    return Text.rich(
      TextSpan(
        style: theme.textTheme.bodySmall?.copyWith(
          color: colors.onSurfaceVariant,
        ),
        children: [
          TextSpan(
            text: labels.kind(change.kind),
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: change.kind == CloudSyncItemChangeKind.deleted
                  ? colors.error
                  : colors.onSurface,
            ),
          ),
          if (labels.origin(change) case final origin?)
            TextSpan(text: ' · $origin'),
          if (parts.isNotEmpty) TextSpan(text: ' · $parts'),
        ],
      ),
    );
  }
}

/// Value of a checkbox that stands for [total] others.
bool? tickOf(int selected, int total) => switch (selected) {
  0 => false,
  _ when selected == total => true,
  _ => null,
};

/// Rows are built on demand, so each one paints its own piece of the card.
class _GroupSurface extends StatelessWidget {
  const _GroupSurface({
    required this.child,
    this.isFirst = false,
    this.isLast = false,
  });

  final Widget child;
  final bool isFirst;
  final bool isLast;

  static const _radius = Radius.circular(DesignTokens.radiusXl);

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: isLast ? DesignTokens.spacingMd : 0),
    child: Material(
      color: sectionSurfaceColor(Theme.of(context).colorScheme),
      borderRadius: BorderRadius.vertical(
        top: isFirst ? _radius : Radius.zero,
        bottom: isLast ? _radius : Radius.zero,
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class _TickedRow extends StatelessWidget {
  const _TickedRow({
    required this.value,
    required this.onSelected,
    required this.label,
    this.trailing,
  });

  final bool? value;
  final ValueChanged<bool> onSelected;
  final Widget label;
  final Widget? trailing;

  static const _controlExtent = 48.0;

  /// Where the label begins.
  static const labelInset = DesignTokens.spacingXxs + _controlExtent;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: MergeSemantics(
          child: InkWell(
            onTap: () => onSelected(value != true),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                children: [
                  const SizedBox(width: DesignTokens.spacingXxs),
                  SizedBox.square(
                    dimension: _controlExtent,
                    child: Checkbox(
                      value: value,
                      tristate: value == null,
                      onChanged: (_) => onSelected(value != true),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: DesignTokens.spacingXs,
                      ),
                      child: label,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      SizedBox(
        width: _controlExtent + DesignTokens.spacingXxs,
        child: trailing,
      ),
    ],
  );
}

class _ExpandButton extends StatelessWidget {
  const _ExpandButton({
    required this.expanded,
    required this.tooltip,
    required this.onPressed,
  });

  final bool expanded;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
  );
}
