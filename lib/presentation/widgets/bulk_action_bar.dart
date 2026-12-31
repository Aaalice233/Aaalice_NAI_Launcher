import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:nai_launcher/core/utils/localization_extension.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/themes/core/layered_surface_style.dart';
import 'package:nai_launcher/presentation/utils/single_line_text_width.dart';

/// 通用批量操作工具栏
///
/// 用于本地画廊、在线画廊和Vibe库的批量操作
class BulkActionBar extends StatelessWidget {
  /// 选中数量
  final int selectedCount;

  /// 是否已全选
  final bool isAllSelected;

  /// 是否已选中全部可用项目（例如全部搜索结果）
  final bool isAllAvailableSelected;

  /// 退出多选模式回调
  final VoidCallback? onExit;

  /// 全选/取消全选回调
  final VoidCallback? onSelectAll;

  /// 选择/取消全部可用项目回调
  final VoidCallback? onSelectAllAvailable;

  /// 操作按钮列表
  final List<BulkActionItem> actions;

  /// 当前范围选择标签
  final String? selectAllLabel;
  final String? deselectAllLabel;

  /// 全部可用项目选择标签
  final String? selectAllAvailableLabel;
  final String? deselectAllAvailableLabel;

  const BulkActionBar({
    super.key,
    required this.selectedCount,
    required this.isAllSelected,
    this.isAllAvailableSelected = false,
    this.onExit,
    this.onSelectAll,
    this.onSelectAllAvailable,
    this.actions = const [],
    this.selectAllLabel,
    this.deselectAllLabel,
    this.selectAllAvailableLabel,
    this.deselectAllAvailableLabel,
  });

  static const double _maxBadgeWidth = 180;
  static const double _badgePadding = 12;

  static TextStyle? _badgeTextStyle(ThemeData theme) =>
      theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.onPrimaryContainer,
        fontWeight: FontWeight.w600,
      );

  String _selectAllText(AppLocalizations l10n) => isAllSelected
      ? deselectAllLabel ?? l10n.common_deselectAll
      : selectAllLabel ?? l10n.common_selectAll;

  String _selectAllAvailableText(AppLocalizations l10n) =>
      isAllAvailableSelected
      ? deselectAllAvailableLabel ?? l10n.common_deselectAll
      : selectAllAvailableLabel ?? l10n.common_selectAll;

  /// 单行放下全部控件需要的宽度；带文字时左侧的全选按钮也带文字。
  double _widthWith(BuildContext context, {required bool labelledActions}) {
    final l10n = context.l10n;
    double button(String label) => _ActionButton.widthFor(
      context,
      label: label,
      compact: !labelledActions,
    );
    final badge = singleLineTextWidth(
      context,
      l10n.bulkAction_selectedCount(selectedCount),
      _badgeTextStyle(Theme.of(context)),
    );
    var width =
        _ActionButton.widthFor(context, label: '', compact: true) +
        12 +
        math.min(badge + _badgePadding * 2, _maxBadgeWidth) +
        12 +
        button(_selectAllText(l10n)) +
        12 +
        4;
    if (onSelectAllAvailable != null) {
      width += 8 + button(_selectAllAvailableText(l10n));
    }
    for (final (index, action) in actions.indexed) {
      width += button(action.label);
      if (index > 0) width += action.showDividerBefore ? 9 : 2;
    }
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    final isDark = theme.brightness == Brightness.dark;
    final hasSelection = selectedCount > 0;

    return Container(
      padding: const EdgeInsets.only(left: 16, top: 10, right: 8, bottom: 10),
      color: sectionSurfaceColor(theme.colorScheme),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 700 ||
              _widthWith(context, labelledActions: false) >
                  constraints.maxWidth) {
            return _CompactBulkActions(
              selectedCount: selectedCount,
              isAllSelected: isAllSelected,
              isAllAvailableSelected: isAllAvailableSelected,
              onExit: onExit,
              onSelectAll: onSelectAll,
              onSelectAllAvailable: onSelectAllAvailable,
              selectAllLabel: selectAllLabel,
              deselectAllLabel: deselectAllLabel,
              selectAllAvailableLabel: selectAllAvailableLabel,
              deselectAllAvailableLabel: deselectAllAvailableLabel,
              actions: actions,
            );
          }

          final showSelectionLabels = constraints.maxWidth >= 1180;
          final compactActions =
              !showSelectionLabels ||
              _widthWith(context, labelledActions: true) > constraints.maxWidth;

          return Row(
            children: [
              // 退出按钮
              _ActionButton(
                icon: Icons.close,
                label: l10n.common_exit,
                onPressed: onExit,
                compact: true,
              ),
              const SizedBox(width: 12),

              // 选中数量徽章
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: _maxBadgeWidth),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: _badgePadding,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withValues(
                      alpha: 0.8,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    l10n.bulkAction_selectedCount(selectedCount),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _badgeTextStyle(theme),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // 全选/取消全选按钮
              _ActionButton(
                icon: isAllSelected
                    ? Icons.indeterminate_check_box_outlined
                    : Icons.check_box_outlined,
                label: _selectAllText(l10n),
                onPressed: onSelectAll,
                compact: !showSelectionLabels,
                isActive: isAllSelected,
              ),
              if (onSelectAllAvailable != null) ...[
                const SizedBox(width: 8),
                _ActionButton(
                  icon: isAllAvailableSelected
                      ? Icons.remove_done
                      : Icons.done_all,
                  label: _selectAllAvailableText(l10n),
                  onPressed: onSelectAllAvailable,
                  compact: !showSelectionLabels,
                  isActive: isAllAvailableSelected,
                ),
              ],

              const SizedBox(width: 12),

              // Expanded + Align makes the action group meet the trailing
              // edge instead of inheriting spare space from the left group.
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerLow.withValues(
                        alpha: isDark ? 0.56 : 0.72,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < actions.length; i++) ...[
                            if (i > 0) ...[
                              if (actions[i].showDividerBefore)
                                Container(
                                  width: 1,
                                  height: 22,
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  color: theme.colorScheme.outlineVariant
                                      .withValues(alpha: 0.55),
                                )
                              else
                                const SizedBox(width: 2),
                            ],
                            _ActionButton(
                              icon: actions[i].icon,
                              label: actions[i].label,
                              onPressed: hasSelection
                                  ? actions[i].onPressed
                                  : null,
                              color: actions[i].color,
                              isDanger: actions[i].isDanger,
                              compact: compactActions,
                              prominent: true,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CompactBulkActions extends StatelessWidget {
  const _CompactBulkActions({
    required this.selectedCount,
    required this.isAllSelected,
    required this.isAllAvailableSelected,
    required this.onExit,
    required this.onSelectAll,
    required this.onSelectAllAvailable,
    required this.selectAllLabel,
    required this.deselectAllLabel,
    required this.selectAllAvailableLabel,
    required this.deselectAllAvailableLabel,
    required this.actions,
  });

  final int selectedCount;
  final bool isAllSelected;
  final bool isAllAvailableSelected;
  final VoidCallback? onExit;
  final VoidCallback? onSelectAll;
  final VoidCallback? onSelectAllAvailable;
  final String? selectAllLabel;
  final String? deselectAllLabel;
  final String? selectAllAvailableLabel;
  final String? deselectAllAvailableLabel;
  final List<BulkActionItem> actions;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final hasSelection = selectedCount > 0;

    return Row(
      children: [
        IconButton(
          onPressed: onExit,
          tooltip: l10n.common_exit,
          icon: const Icon(Icons.close),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            l10n.bulkAction_selectedCount(selectedCount),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        PopupMenuButton<int>(
          tooltip: l10n.common_selectAll,
          icon: const Icon(Icons.library_add_check_outlined),
          onSelected: (value) {
            if (value == 0) {
              onSelectAll?.call();
            } else {
              onSelectAllAvailable?.call();
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 0,
              enabled: onSelectAll != null,
              child: ListTile(
                leading: Icon(
                  isAllSelected
                      ? Icons.indeterminate_check_box_outlined
                      : Icons.check_box_outlined,
                ),
                title: Text(
                  isAllSelected
                      ? deselectAllLabel ?? l10n.common_deselectAll
                      : selectAllLabel ?? l10n.common_selectAll,
                ),
              ),
            ),
            if (onSelectAllAvailable != null)
              PopupMenuItem(
                value: 1,
                child: ListTile(
                  leading: Icon(
                    isAllAvailableSelected ? Icons.remove_done : Icons.done_all,
                  ),
                  title: Text(
                    isAllAvailableSelected
                        ? deselectAllAvailableLabel ?? l10n.common_deselectAll
                        : selectAllAvailableLabel ?? l10n.common_selectAll,
                  ),
                ),
              ),
          ],
        ),
        PopupMenuButton<int>(
          enabled: hasSelection && actions.isNotEmpty,
          tooltip: l10n.nav_more,
          icon: const Icon(Icons.more_vert),
          onSelected: (index) => actions[index].onPressed?.call(),
          itemBuilder: (context) => [
            for (int index = 0; index < actions.length; index++)
              PopupMenuItem(
                value: index,
                enabled: actions[index].onPressed != null,
                child: ListTile(
                  leading: Icon(
                    actions[index].icon,
                    color: actions[index].isDanger
                        ? theme.colorScheme.error
                        : actions[index].color,
                  ),
                  title: Text(
                    actions[index].label,
                    style: actions[index].isDanger
                        ? TextStyle(color: theme.colorScheme.error)
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// 批量操作项配置
class BulkActionItem {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final bool isDanger;
  final bool showDividerBefore;

  /// 选中项的ID列表（用于需要上下文的操作）
  final List<String>? selectedIds;

  const BulkActionItem({
    required this.icon,
    required this.label,
    this.onPressed,
    this.color,
    this.isDanger = false,
    this.showDividerBefore = false,
    this.selectedIds,
  });
}

/// Action button with icon and optional label
/// 带图标和可选标签的操作按钮
class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final Color? color;
  final bool isDanger;
  final bool compact;
  final bool prominent;
  final bool isActive;

  const _ActionButton({
    required this.icon,
    required this.label,
    this.onPressed,
    this.color,
    this.isDanger = false,
    this.compact = false,
    this.prominent = false,
    this.isActive = false,
  });

  static const double _minWidth = 40;
  static const double _iconSize = 18;
  static const double _labelGap = 6;

  static double _horizontalPadding({required bool compact}) =>
      compact ? 10 : 11;

  static TextStyle? _textStyle(ThemeData theme) =>
      theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w500);

  static double widthFor(
    BuildContext context, {
    required String label,
    required bool compact,
  }) {
    final theme = Theme.of(context);
    final content = compact
        ? _iconSize
        : _iconSize +
              _labelGap +
              singleLineTextWidth(context, label, _textStyle(theme));
    // 触屏平台的按钮外侧会补足命中区
    final minWidth = switch (theme.materialTapTargetSize) {
      MaterialTapTargetSize.padded => kMinInteractiveDimension,
      MaterialTapTargetSize.shrinkWrap => _minWidth,
    };
    return math.max(
      minWidth,
      content + _horizontalPadding(compact: compact) * 2,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final accentColor = color ?? colorScheme.primary;

    Color foreground(Set<WidgetState> states) {
      if (states.contains(WidgetState.disabled)) {
        return colorScheme.onSurface.withValues(alpha: 0.32);
      }
      if (isDanger) return colorScheme.error;
      if (isActive) return colorScheme.onPrimaryContainer;
      if (prominent) return colorScheme.onSurfaceVariant;
      return colorScheme.onSurface;
    }

    Color background(Set<WidgetState> states) {
      if (states.contains(WidgetState.disabled)) return Colors.transparent;
      if (isActive) {
        return colorScheme.primaryContainer.withValues(
          alpha: states.contains(WidgetState.hovered) ? 1 : 0.82,
        );
      }
      if (states.contains(WidgetState.pressed)) {
        return isDanger
            ? colorScheme.errorContainer.withValues(alpha: 0.72)
            : colorScheme.surfaceContainerHighest;
      }
      if (states.contains(WidgetState.hovered)) {
        return isDanger
            ? colorScheme.errorContainer.withValues(alpha: 0.48)
            : colorScheme.surfaceContainerHigh;
      }
      return Colors.transparent;
    }

    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(_minWidth, 38)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(
          horizontal: _horizontalPadding(compact: compact),
          vertical: 8,
        ),
      ),
      foregroundColor: WidgetStateProperty.resolveWith(foreground),
      backgroundColor: WidgetStateProperty.resolveWith(background),
      overlayColor: WidgetStatePropertyAll(
        accentColor.withValues(alpha: isDanger ? 0.10 : 0.08),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      side: const WidgetStatePropertyAll(BorderSide.none),
      textStyle: WidgetStatePropertyAll(_textStyle(theme)),
      visualDensity: VisualDensity.standard,
    );

    return Tooltip(
      message: label,
      child: TextButton(
        onPressed: onPressed,
        style: style,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: _iconSize,
              color: prominent || isDanger || isActive ? null : accentColor,
            ),
            if (!compact) ...[const SizedBox(width: _labelGap), Text(label)],
          ],
        ),
      ),
    );
  }
}
