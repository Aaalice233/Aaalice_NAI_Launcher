import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import 'context_menu_anchor.dart';
import 'inline_rename_field.dart';
import 'menu_action_label.dart';
import 'surface_ink_well.dart';

/// Declarative menu action shown in both the touch overflow menu and desktop
/// secondary-click context menu of [CategoryTreeRow].
class CategoryTreeRowAction {
  const CategoryTreeRowAction({
    required this.icon,
    required this.label,
    required this.onSelected,
    this.touchIcon,
    this.destructive = false,
  });

  final IconData icon;
  final IconData? touchIcon;
  final String label;
  final VoidCallback onSelected;
  final bool destructive;
}

/// Shared category-tree row chrome (indent, expand toggle, icon, inline rename,
/// hover feedback, count badge, touch overflow menu, and context menu).
///
/// Domain-specific drag/drop contracts and persistence stay in the calling tree
/// views (`GalleryCategoryTreeView`, `VibeCategoryTreeView`).
class CategoryTreeRow extends StatefulWidget {
  const CategoryTreeRow({
    super.key,
    required this.icon,
    this.iconColor,
    required this.label,
    required this.count,
    required this.isSelected,
    this.depth = 0,
    this.hasChildren = false,
    this.isExpanded = false,
    this.reserveExpansionSpace = true,
    required this.onTap,
    this.onExpand,
    this.onRename,
    this.actions = const [],
    this.showTouchMenu = false,
    this.isDropHighlighted = false,
    this.hoverBackgroundColor,
    this.hoverIndicatorIcon = Icons.drag_indicator,
    this.hoverIndicatorColor,
    this.countColor,
    this.framedRenameField = true,
    this.allowContextMenuWithoutRename = true,
  });

  final IconData icon;
  final Color? iconColor;
  final String label;
  final int count;
  final bool isSelected;
  final int depth;
  final bool hasChildren;
  final bool isExpanded;
  final bool reserveExpansionSpace;
  final VoidCallback onTap;
  final VoidCallback? onExpand;
  final ValueChanged<String>? onRename;
  final List<CategoryTreeRowAction> actions;
  final bool showTouchMenu;
  final bool isDropHighlighted;
  final Color? hoverBackgroundColor;
  final IconData hoverIndicatorIcon;
  final Color? hoverIndicatorColor;
  final Color? countColor;
  final bool framedRenameField;
  final bool allowContextMenuWithoutRename;

  @override
  State<CategoryTreeRow> createState() => _CategoryTreeRowState();
}

class _CategoryTreeRowState extends State<CategoryTreeRow> {
  static const double _controlExtent = 48.0;

  bool _isHovering = false;
  bool _isEditing = false;

  bool get _hasAnyMenuAction =>
      widget.onRename != null || widget.actions.isNotEmpty;

  bool get _canOpenContextMenu => widget.allowContextMenuWithoutRename
      ? _hasAnyMenuAction
      : widget.onRename != null;

  void _submitRename(String name) {
    widget.onRename?.call(name);
    _stopEditing();
  }

  void _stopEditing() => setState(() => _isEditing = false);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isTouch = widget.showTouchMenu;
    // Preserve a usable label/action area for deeply nested trees.
    final indent = (12.0 + widget.depth * 16.0).clamp(12.0, 44.0).toDouble();
    final hoverFill =
        widget.hoverBackgroundColor ??
        theme.colorScheme.onSurface.withValues(alpha: 0.07);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovering = true),
      onExit: (_) => setState(() => _isHovering = false),
      child: GestureDetector(
        onSecondaryTapUp: _canOpenContextMenu
            ? (details) => _showContextMenu(context, details.globalPosition)
            : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          child: SurfaceInkWell(
            borderRadius: BorderRadius.circular(8),
            color: widget.isSelected
                ? theme.colorScheme.primaryContainer
                : widget.isDropHighlighted
                ? theme.colorScheme.primary.withValues(alpha: 0.12)
                : (_isHovering ? hoverFill : Colors.transparent),
            // 未选中时悬停由底色表达
            hoverColor: widget.isSelected ? null : Colors.transparent,
            duration: const Duration(milliseconds: 150),
            onTap: widget.onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _controlExtent),
              child: Padding(
                padding: EdgeInsets.only(left: indent, right: isTouch ? 0 : 8),
                child: Row(
                  children: [
                    if (widget.hasChildren)
                      IconButton(
                        onPressed: widget.onExpand,
                        tooltip: widget.isExpanded
                            ? context.l10n.common_collapse
                            : context.l10n.common_expand,
                        icon: Icon(
                          widget.isExpanded
                              ? Icons.expand_more
                              : Icons.chevron_right,
                          size: 18,
                          color: theme.colorScheme.outline,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints.tightFor(
                          width: _controlExtent,
                          height: _controlExtent,
                        ),
                      )
                    else if (widget.reserveExpansionSpace)
                      const SizedBox.square(dimension: _controlExtent),
                    Icon(
                      widget.icon,
                      size: 18,
                      color:
                          widget.iconColor ??
                          (widget.isSelected
                              ? theme.colorScheme.primary
                              : theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _isEditing
                          ? InlineRenameField(
                              name: widget.label,
                              framed: widget.framedRenameField,
                              style: const TextStyle(fontSize: 13),
                              decoration: widget.framedRenameField
                                  ? const InputDecoration(
                                      isDense: true,
                                      contentPadding: EdgeInsets.zero,
                                    )
                                  : const InputDecoration(
                                      filled: false,
                                      isDense: true,
                                      border: InputBorder.none,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                              onSubmit: _submitRename,
                              onCancel: _stopEditing,
                            )
                          : Text(
                              widget.label,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: widget.isSelected
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: widget.isSelected
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.onSurface,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                    ),
                    if (_isHovering && widget.onRename != null)
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          widget.hoverIndicatorIcon,
                          size: 14,
                          color:
                              widget.hoverIndicatorColor ??
                              theme.colorScheme.outline.withValues(alpha: 0.5),
                        ),
                      ),
                    Text(
                      widget.count.toString(),
                      style: TextStyle(
                        fontSize: 11,
                        color:
                            widget.countColor ??
                            theme.colorScheme.onSurfaceVariant.withValues(
                              alpha: 0.72,
                            ),
                      ),
                    ),
                    if (isTouch && _hasAnyMenuAction)
                      PopupMenuButton<int>(
                        tooltip: context.l10n.common_moreActions,
                        onSelected: (index) {
                          if (index == -1) {
                            setState(() => _isEditing = true);
                          } else {
                            widget.actions[index].onSelected();
                          }
                        },
                        itemBuilder: (context) => [
                          if (widget.onRename != null)
                            PopupMenuItem<int>(
                              value: -1,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const Icon(Icons.edit),
                                title: Text(context.l10n.common_rename),
                              ),
                            ),
                          for (var i = 0; i < widget.actions.length; i++)
                            PopupMenuItem<int>(
                              value: i,
                              child: ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(
                                  widget.actions[i].touchIcon ??
                                      widget.actions[i].icon,
                                  color: widget.actions[i].destructive
                                      ? theme.colorScheme.error
                                      : null,
                                ),
                                title: Text(widget.actions[i].label),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showContextMenu(BuildContext context, Offset position) {
    showMenu<void>(
      context: context,
      position: contextMenuAnchorAt(context, position),
      items: [
        if (widget.onRename != null)
          PopupMenuItem<void>(
            onTap: () => Future.delayed(const Duration(milliseconds: 100), () {
              if (mounted) setState(() => _isEditing = true);
            }),
            child: MenuActionLabel(
              leading: const Icon(Icons.edit),
              label: context.l10n.common_rename,
            ),
          ),
        for (final action in widget.actions)
          PopupMenuItem<void>(
            onTap: action.onSelected,
            child: MenuActionLabel(
              leading: Icon(action.icon),
              label: action.label,
              destructive: action.destructive,
            ),
          ),
      ],
    );
  }
}
