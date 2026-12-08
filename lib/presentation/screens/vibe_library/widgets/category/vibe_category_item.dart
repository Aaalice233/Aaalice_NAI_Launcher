import 'package:flutter/material.dart';

import '../../../../../core/utils/localization_extension.dart';
import '../../../../adaptive/interaction_policy.dart';
import '../../../../widgets/common/category_tree_row.dart';
import '../../../../widgets/common/library_classification_drag.dart';

/// Vibe分类项组件
///
/// 用于在Vibe库侧边栏显示分类项，保留 Vibe 拖拽高亮契约并复用共享行控件。
class VibeCategoryItem extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String label;
  final int count;
  final bool isSelected;
  final int depth;
  final bool hasChildren;
  final bool isExpanded;
  final VoidCallback onTap;
  final VoidCallback? onExpand;
  final void Function(String)? onRename;
  final VoidCallback? onDelete;
  final VoidCallback? onAddSubCategory;
  final bool reserveExpansionSpace;

  const VibeCategoryItem({
    super.key,
    required this.icon,
    this.iconColor,
    required this.label,
    required this.count,
    required this.isSelected,
    this.depth = 0,
    this.hasChildren = false,
    this.isExpanded = false,
    required this.onTap,
    this.onExpand,
    this.onRename,
    this.onDelete,
    this.onAddSubCategory,
    this.reserveExpansionSpace = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = context.l10n;
    return CategoryTreeRow(
      icon: icon,
      iconColor: iconColor,
      label: label,
      count: count,
      isSelected: isSelected,
      depth: depth,
      hasChildren: hasChildren,
      isExpanded: isExpanded,
      reserveExpansionSpace: reserveExpansionSpace,
      onTap: onTap,
      onExpand: onExpand,
      onRename: onRename,
      showTouchMenu: context.interactionPolicy.shouldExposeTouchAlternatives,
      isDropHighlighted: LibraryClassificationDropTargetStatus.isAcceptingOf(
        context,
      ),
      hoverBackgroundColor: theme.colorScheme.surfaceContainerHighest,
      hoverIndicatorIcon: Icons.edit_outlined,
      hoverIndicatorColor: theme.colorScheme.outline.withAlpha(128),
      countColor: theme.colorScheme.outline,
      framedRenameField: false,
      actions: [
        if (onAddSubCategory != null)
          CategoryTreeRowAction(
            icon: Icons.create_new_folder,
            label: l10n.vibeLibrary_newSubCategory,
            onSelected: onAddSubCategory!,
          ),
        if (onDelete != null)
          CategoryTreeRowAction(
            icon: Icons.delete,
            label: l10n.common_delete,
            destructive: true,
            onSelected: onDelete!,
          ),
      ],
    );
  }
}
