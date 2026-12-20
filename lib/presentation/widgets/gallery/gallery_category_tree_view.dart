import '../../utils/gallery_drop_reader.dart';
export '../../utils/gallery_drop_reader.dart'
    show galleryInternalDragPathFromLocalData;

import 'package:flutter/material.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import '../../../core/platform/platform_capabilities.dart';
import '../../../core/utils/localization_extension.dart';
import '../../adaptive/interaction_policy.dart';
import '../../../data/models/gallery/gallery_category.dart';
import '../../../data/models/gallery/gallery_tree_drop_slot.dart';
import '../common/category_tree_row.dart';
import '../common/context_menu_anchor.dart';
import '../common/menu_action_label.dart';
import '../common/themed_divider.dart';
import 'gallery_scan_progress_panel.dart';
import 'library_sidebar_drag_item.dart';
import '../../utils/library_sidebar_sort.dart';

/// Gallery category tree view with drag-drop support
class GalleryCategoryTreeView extends StatefulWidget {
  final List<GalleryCategory> categories;
  final int totalImageCount;
  final int favoriteCount;
  final String? selectedCategoryId;
  final ValueChanged<String?> onCategorySelected;
  final void Function(String id, String newName)? onCategoryRename;
  final ValueChanged<String>? onCategoryDelete;
  final ValueChanged<String?>? onAddSubCategory;
  final void Function(String categoryId, String? newParentId)? onCategoryMove;
  final Future<bool> Function(
    String categoryId,
    String targetId,
    GalleryTreeDropSlot slot,
  )?
  onCategoryMoveToSlot;
  final Future<void> Function(List<String> imagePaths, String? categoryId)?
  onImagesDrop;

  /// 是否渲染顶部固定的「全部图片 / 收藏」节点；
  /// 与相簿区并列展示时传 false 避免入口重复。
  final bool includeRootNodes;
  final bool embedded;
  final bool showScanProgress;
  final LibrarySidebarSort sort;

  const GalleryCategoryTreeView({
    super.key,
    required this.categories,
    required this.totalImageCount,
    this.sort = LibrarySidebarSort.original,
    this.favoriteCount = 0,
    this.selectedCategoryId,
    required this.onCategorySelected,
    this.onCategoryRename,
    this.onCategoryDelete,
    this.onAddSubCategory,
    this.onCategoryMove,
    this.onCategoryMoveToSlot,
    this.onImagesDrop,
    this.includeRootNodes = true,
    this.embedded = false,
    this.showScanProgress = true,
  });

  @override
  State<GalleryCategoryTreeView> createState() =>
      _GalleryCategoryTreeViewState();
}

class _GalleryCategoryTreeViewState extends State<GalleryCategoryTreeView> {
  final Set<String> _expandedIds = {};
  final Set<String> _superDraggingCategoryIds = {};

  @override
  void didUpdateWidget(covariant GalleryCategoryTreeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 新出现的分类（新建子分类/同步入册）自动展开其祖先链，
    // 保证新节点立即可见；与相簿树行为保持一致
    if (oldWidget.categories == widget.categories) return;
    final oldIds = {for (final category in oldWidget.categories) category.id};
    final parentOf = {
      for (final category in widget.categories) category.id: category.parentId,
    };
    var changed = false;
    for (final category in widget.categories) {
      if (oldIds.contains(category.id)) continue;
      var parentId = category.parentId;
      while (parentId != null && !_expandedIds.contains(parentId)) {
        changed = true;
        _expandedIds.add(parentId);
        parentId = parentOf[parentId];
      }
    }
    if (changed) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final categoryList = ListView(
      shrinkWrap: widget.embedded,
      physics: widget.embedded ? const NeverScrollableScrollPhysics() : null,
      padding: EdgeInsets.symmetric(vertical: widget.embedded ? 0 : 8),
      children: [
        if (widget.includeRootNodes) ...[
          _buildImageDropTarget(
            categoryId: null,
            child: CategoryTreeRow(
              icon: Icons.photo_library_outlined,
              label: context.l10n.localGallery_allImages,
              count: widget.totalImageCount,
              isSelected: widget.selectedCategoryId == null,
              showTouchMenu: context.interactionPolicy.touchAvailable,
              onTap: () => widget.onCategorySelected(null),
            ),
          ),
          CategoryTreeRow(
            icon: widget.selectedCategoryId == 'favorites'
                ? Icons.favorite
                : Icons.favorite_border,
            iconColor: Colors.red.shade400,
            label: context.l10n.common_favorite,
            count: widget.favoriteCount,
            isSelected: widget.selectedCategoryId == 'favorites',
            showTouchMenu: context.interactionPolicy.touchAvailable,
            onTap: () => widget.onCategorySelected('favorites'),
          ),
        ],
        if (widget.includeRootNodes && widget.categories.isNotEmpty)
          const ThemedDivider(height: 16, indent: 12, endIndent: 12),
        ..._sorted(
          widget.categories.rootCategories,
        ).map((category) => _buildCategoryNode(theme, category, 0)),
      ],
    );

    return GestureDetector(
      onSecondaryTapUp: widget.onAddSubCategory != null
          ? (details) =>
                _showEmptyAreaContextMenu(context, details.globalPosition)
          : null,
      behavior: HitTestBehavior.translucent,
      child: Column(
        mainAxisSize: widget.embedded ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (widget.embedded) categoryList else Expanded(child: categoryList),
          if (widget.showScanProgress) const GalleryScanProgressPanel(),
        ],
      ),
    );
  }

  void _showEmptyAreaContextMenu(BuildContext context, Offset position) {
    showMenu(
      context: context,
      position: contextMenuAnchorAt(context, position),
      items: [
        PopupMenuItem(
          onTap: () => widget.onAddSubCategory?.call(null),
          child: MenuActionLabel(
            leading: const Icon(Icons.create_new_folder),
            label: context.l10n.localGallery_createCategoryTitle,
          ),
        ),
      ],
    );
  }

  int _depthOf(GalleryCategory category) {
    var depth = 0;
    String? currentId = category.parentId;
    while (currentId != null) {
      depth++;
      currentId = widget.categories.findById(currentId)?.parentId;
    }
    return depth;
  }

  Widget _buildCategoryNode(
    ThemeData theme,
    GalleryCategory category,
    int depth,
  ) {
    final children = _sorted(
      widget.categories.where((c) => c.parentId == category.id),
    );
    final hasChildren = children.isNotEmpty;
    final isExpanded = _expandedIds.contains(category.id);

    final l10n = context.l10n;
    Widget categoryItem = CategoryTreeRow(
      icon: hasChildren
          ? (isExpanded ? Icons.folder_open : Icons.folder)
          : Icons.folder_outlined,
      label: category.displayName,
      count: category.imageCount,
      isSelected: widget.selectedCategoryId == category.id,
      depth: depth,
      hasChildren: hasChildren,
      isExpanded: isExpanded,
      showTouchMenu: context.interactionPolicy.touchAvailable,
      allowContextMenuWithoutRename: false,
      onTap: () => widget.onCategorySelected(category.id),
      onExpand: hasChildren
          ? () => setState(() {
              if (isExpanded) {
                _expandedIds.remove(category.id);
              } else {
                _expandedIds.add(category.id);
              }
            })
          : null,
      onRename: widget.onCategoryRename != null
          ? (newName) => widget.onCategoryRename!(category.id, newName)
          : null,
      actions: [
        if (widget.onAddSubCategory != null)
          CategoryTreeRowAction(
            icon: Icons.create_new_folder,
            label: l10n.localGallery_createSubCategoryTitle,
            onSelected: () => widget.onAddSubCategory!(category.id),
          ),
        if (category.parentId != null &&
            _depthOf(category) >= 2 &&
            widget.onCategoryMove != null)
          CategoryTreeRowAction(
            icon: Icons.arrow_upward,
            label: l10n.localGallery_moveCategoryUp,
            onSelected: () {
              final parent = widget.categories.findById(category.parentId!);
              widget.onCategoryMove!(category.id, parent?.parentId);
            },
          ),
        if (category.parentId != null && widget.onCategoryMove != null)
          CategoryTreeRowAction(
            icon: Icons.drive_file_move_outline,
            label: l10n.localGallery_moveToRoot,
            onSelected: () => widget.onCategoryMove!(category.id, null),
          ),
        if (widget.onCategoryDelete != null)
          CategoryTreeRowAction(
            icon: Icons.delete,
            touchIcon: Icons.delete_outline,
            label: l10n.common_delete,
            destructive: true,
            onSelected: () => widget.onCategoryDelete!(category.id),
          ),
      ],
    );

    if (widget.onCategoryMoveToSlot != null) {
      categoryItem = LibrarySidebarDragItem<GalleryCategory>(
        key: ValueKey(('folder-drag', category.id)),
        item: category,
        label: category.displayName,
        icon: Icons.folder_outlined,
        canDrop: (source, slot) =>
            source.id != category.id &&
            !widget.categories.wouldCreateCycle(
              source.id,
              slot == GalleryTreeDropSlot.child
                  ? category.id
                  : category.parentId,
            ) &&
            !(slot == GalleryTreeDropSlot.child &&
                source.parentId == category.id),
        onDrop: (source, slot) =>
            widget.onCategoryMoveToSlot!(source.id, category.id, slot),
        onExpand: () => setState(() => _expandedIds.add(category.id)),
        child: categoryItem,
      );
    }

    categoryItem = _buildImageDropTarget(
      categoryId: category.id,
      child: categoryItem,
    );

    return Column(
      key: ValueKey(category.id),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        categoryItem,
        if (hasChildren && isExpanded)
          ...children.map(
            (child) => _buildCategoryNode(theme, child, depth + 1),
          ),
      ],
    );
  }

  List<GalleryCategory> _sorted(Iterable<GalleryCategory> categories) =>
      sortLibrarySidebarItems(
        categories,
        sort: widget.sort,
        idOf: (c) => c.id,
        nameOf: (c) => c.name,
        countOf: (c) => c.imageCount,
        orderOf: (c) => c.sortOrder,
      );

  Widget _buildImageDropTarget({
    required String? categoryId,
    required Widget child,
  }) {
    if (widget.onImagesDrop == null) return child;

    final dragTarget = Builder(
      builder: (context) {
        final showDropEffect = _superDraggingCategoryIds.contains(
          categoryId ?? '__root__',
        );
        return AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          decoration: BoxDecoration(
            gradient: showDropEffect
                ? LinearGradient(
                    colors: [
                      Colors.green.withValues(alpha: 0.15),
                      Colors.green.withValues(alpha: 0.05),
                    ],
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                  )
                : null,
            border: showDropEffect
                ? const Border(left: BorderSide(color: Colors.green, width: 4))
                : null,
            borderRadius: showDropEffect ? BorderRadius.circular(8) : null,
          ),
          child: child,
        );
      },
    );

    // Touch classification is available through the explicit card action.
    if (!PlatformCapabilities.current.supportsExternalFileDrop) {
      return dragTarget;
    }

    return DropRegion(
      formats: galleryDropFormats,
      onDropOver: (event) {
        if (event.session.allowedOperations.contains(DropOperation.copy) &&
            canAcceptGalleryDrop(event.session.items)) {
          final key = categoryId ?? '__root__';
          if (!_superDraggingCategoryIds.contains(key)) {
            setState(() => _superDraggingCategoryIds.add(key));
          }
          return DropOperation.copy;
        }
        return DropOperation.none;
      },
      onDropLeave: (event) {
        final key = categoryId ?? '__root__';
        if (_superDraggingCategoryIds.contains(key)) {
          setState(() => _superDraggingCategoryIds.remove(key));
        }
      },
      onPerformDrop: (event) {
        final key = categoryId ?? '__root__';
        if (_superDraggingCategoryIds.contains(key)) {
          setState(() => _superDraggingCategoryIds.remove(key));
        }

        return performGalleryDrop(
          context,
          event,
          (paths) => widget.onImagesDrop!(paths, categoryId),
        );
      },
      child: dragTarget,
    );
  }
}
