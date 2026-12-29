import '../../widgets/common/image_card_action.dart';
import '../../widgets/common/image_card_batch_scope.dart';
import '../../selection/card_selection_scope.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../../../core/constants/storage_keys.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/cache/local_gallery_thumbnail_provider.dart';
import '../../../core/platform/platform_capabilities.dart';
import '../../../core/utils/localization_extension.dart';
import '../../image_batch/image_batch_actions.dart';
import '../../providers/bulk_operation_provider.dart';
import '../../providers/gallery_album_provider.dart';
import '../../providers/gallery_category_provider.dart';
import '../../providers/local_gallery_provider.dart';
import '../../providers/selection_mode_provider.dart';
import '../../widgets/app_branch_visibility.dart';
import '../../widgets/common/app_toast.dart';
import '../../widgets/common/pagination_bar.dart';
import '../../widgets/gallery/gallery_content_view.dart';
import '../../widgets/gallery/gallery_sidebar.dart';
import '../../widgets/gallery/gallery_state_views.dart';
import '../../widgets/gallery/local_gallery_toolbar.dart';
import '../../widgets/grouped_grid_view.dart' show GroupedGridViewState;
import '../derivatives/derivative_editor_launcher.dart';
import 'local_gallery_action_coordinator.dart';
import 'local_gallery_screen_controller.dart';
import 'local_gallery_shortcuts.dart';
import 'local_gallery_view_model.dart';

/// Stable shell for the local gallery route.
class LocalGalleryScreen extends ConsumerStatefulWidget {
  const LocalGalleryScreen({super.key});

  @override
  ConsumerState<LocalGalleryScreen> createState() => _LocalGalleryScreenState();
}

class _LocalGalleryScreenState extends ConsumerState<LocalGalleryScreen> {
  final GlobalKey<GroupedGridViewState> _groupedGridViewKey =
      GlobalKey<GroupedGridViewState>();
  late final LocalGalleryActionCoordinator _actions;
  late final LocalGalleryScreenController _controller;
  bool? _branchVisible;

  @override
  void initState() {
    super.initState();
    _actions = LocalGalleryActionCoordinator(
      ref: ref,
      context: () => context,
      mounted: () => mounted,
    );
    _controller = LocalGalleryScreenController(
      ref: ref,
      context: () => context,
      mounted: () => mounted,
      groupedGridViewKey: _groupedGridViewKey,
      actions: _actions,
    )..start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = AppBranchVisibility.of(context);
    if (_branchVisible == visible) return;
    _branchVisible = visible;
    LocalGalleryThumbnailProvider.setGalleryVisible(visible);
  }

  @override
  void dispose() {
    LocalGalleryThumbnailProvider.setGalleryVisible(false);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final galleryState = ref.watch(localGalleryNotifierProvider);
    ref.listen(localGalleryNotifierProvider.select((s) => s.filterCriteria), (
      _,
      _,
    ) {
      ref.read(localGallerySelectionNotifierProvider.notifier).exit();
    });
    final bulkOperation = ref.watch(bulkOperationNotifierProvider);
    final categoryState = ref.watch(galleryCategoryNotifierProvider);
    final isSelectionMode = ref.watch(
      localGallerySelectionNotifierProvider.select((value) => value.isActive),
    );
    ref.listen(galleryCategoryNotifierProvider.select((value) => value.error), (
      previous,
      error,
    ) {
      if (error == null) return;
      AppToast.error(context, error.localized(context.l10n));
      ref.read(galleryCategoryNotifierProvider.notifier).clearError();
    });

    final selection = ref.watch(localGallerySelectionNotifierProvider);
    final albumId = ref.watch(
      galleryAlbumNotifierProvider.select((s) => s.selectedAlbumId),
    );
    return ImageCardBatchScope(
      targetIds: selection.selectedIds,
      actions: _buildBatchActions(selection.selectedIds, albumId),
      child: CardSelectionScope(
        selection: ref.watch(localGallerySelectionNotifierProvider),
        commands: ref.read(localGallerySelectionNotifierProvider.notifier),
        orderedIds:
            (galleryState.isGroupedView
                    ? galleryState.groupedImages
                    : galleryState.currentImages)
                .map((e) => e.path)
                .toList(),
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => PopScope<void>(
            canPop: !isSelectionMode,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && isSelectionMode) {
                ref.read(localGallerySelectionNotifierProvider.notifier).exit();
              }
            },
            child: LocalGalleryShortcuts(
              shortcuts: _controller.shortcuts,
              canUndo: bulkOperation.canUndo,
              canRedo: bulkOperation.canRedo,
              onUndo: _actions.undo,
              onRedo: _actions.redo,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final viewModel = LocalGalleryViewModel.fromStates(
                    gallery: galleryState,
                    bulkOperation: bulkOperation,
                    categories: categoryState,
                    isSelectionMode: isSelectionMode,
                    categoryPanelRequested: _controller.showCategoryPanel,
                    isPackingImages: _controller.isPackingImages,
                    maxWidth: constraints.maxWidth,
                  );
                  return _LocalGalleryShell(
                    viewModel: viewModel,
                    controller: _controller,
                    actions: _actions,
                    groupedGridViewKey: _groupedGridViewKey,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<ImageCardAction> _buildBatchActions(Set<String> ids, String? albumId) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return [
      ImageCardAction(
        id: ImageCardActionId.classify,
        supportsBatch: true,
        icon: Icons.drive_file_move_outline,
        label: l10n.localGallery_moveSelected,
        invoke: () => _actions.moveSelectedToCategory(ids),
        iconColor: theme.colorScheme.secondary,
      ),
      ImageCardAction(
        id: ImageCardActionId.export,
        isLoading: _controller.isPackingImages,
        supportsBatch: true,
        icon: Icons.archive_outlined,
        label: l10n.localGallery_packSelected,
        invoke: () =>
            _controller.runPacking(() => _actions.packSelectedImages(ids)),
        iconColor: theme.colorScheme.tertiary,
      ),
      ImageCardAction(
        id: ImageCardActionId.edit,
        supportsBatch: true,
        icon: Icons.edit_outlined,
        label: l10n.localGallery_editMetadata,
        invoke: () => _actions.editSelectedMetadata(ids),
        iconColor: theme.colorScheme.primary,
      ),
      ImageCardAction(
        id: ImageCardActionId.addToAlbum,
        supportsBatch: true,
        icon: Icons.playlist_add,
        label: l10n.localGallery_addToAlbum,
        invoke: () => _actions.addSelectedToAlbum(ids),
        iconColor: theme.colorScheme.secondary,
      ),
      if (albumId != null && albumId != 'favorites')
        ImageCardAction(
          id: ImageCardActionId.removeFromAlbum,
          supportsBatch: true,
          icon: Icons.playlist_remove,
          label: l10n.localGallery_removeFromAlbum,
          invoke: () => _actions.removeSelectedFromAlbum(ids, albumId),
          iconColor: theme.colorScheme.secondary,
        ),
      ...imageBatchActions(
        context: context,
        ref: ref,
        resolveSources: () async =>
            DerivativeEditorLauncher.sourcesOf(context, ids),
        addsToHistory: false,
        onStarted: ref
            .read(localGallerySelectionNotifierProvider.notifier)
            .exit,
      ),
      ImageCardAction(
        id: ImageCardActionId.delete,
        supportsBatch: true,
        icon: Icons.delete_outline,
        label: l10n.common_delete,
        invoke: () => _actions.deleteSelectedImages(ids),
        iconColor: theme.colorScheme.error,
        isDanger: true,
      ),
    ];
  }
}

class _LocalGalleryShell extends ConsumerWidget {
  const _LocalGalleryShell({
    required this.viewModel,
    required this.controller,
    required this.actions,
    required this.groupedGridViewKey,
  });

  final LocalGalleryViewModel viewModel;
  final LocalGalleryScreenController controller;
  final LocalGalleryActionCoordinator actions;
  final GlobalKey<GroupedGridViewState> groupedGridViewKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gallery = viewModel.gallery;
    return Scaffold(
      body: GalleryCollectionWorkspace(
        sidebarWidthKey: StorageKeys.localGallerySidebarWidth,
        toolbar: _buildToolbar(context, ref),
        sidebar: viewModel.showPersistentCategories
            ? controller.buildCategoryPanel(
                galleryState: gallery,
                categoryState: viewModel.categories,
                albumState: ref.watch(galleryAlbumNotifierProvider),
              )
            : null,
        body: _buildBody(context, ref),
        footer:
            !gallery.isGroupedView &&
                !gallery.isIndexing &&
                gallery.currentImages.isNotEmpty &&
                gallery.totalPages > 0
            ? PaginationBar(
                currentPage: gallery.currentPage,
                totalPages: gallery.totalPages,
                totalItems: gallery.filteredCount,
                itemsPerPage: gallery.pageSize,
                onPageChanged: (page) => ref
                    .read(localGalleryNotifierProvider.notifier)
                    .loadPage(page),
                onItemsPerPageChanged: (size) => ref
                    .read(localGalleryNotifierProvider.notifier)
                    .setPageSize(size),
                showItemsPerPage: true,
                showTotalInfo: true,
                compact: viewModel.contentWidth < 680,
                tonalCard: true,
              )
            : null,
      ),
    );
  }

  Widget _buildToolbar(BuildContext context, WidgetRef ref) {
    final bulk = viewModel.bulkOperation;
    return LocalGalleryToolbar(
      showPageTitle: true,
      searchFocusNode: controller.searchFocusNode,
      onRefresh: controller.refreshGallery,
      onEnterSelectionMode: () =>
          ref.read(localGallerySelectionNotifierProvider.notifier).enter(),
      canUndo: bulk.canUndo,
      canRedo: bulk.canRedo,
      onUndo: bulk.canUndo ? actions.undo : null,
      onRedo: bulk.canRedo ? actions.redo : null,
      groupedGridViewKey: groupedGridViewKey,
      showCategoryPanel: viewModel.showPersistentCategories,
      onToggleCategoryPanel: viewModel.usePersistentCategories
          ? controller.toggleCategoryPanel
          : () => unawaited(controller.showCategoryPanelSheet()),
      onOpenFolder: PlatformCapabilities.current.supportsOpenFolder
          ? controller.openGalleryFolder
          : null,
    );
  }

  Widget _buildBody(BuildContext context, WidgetRef ref) {
    final gallery = viewModel.gallery;
    final error = gallery.error;
    if (error != null || (!gallery.isGroupedView && gallery.pageNeedsRetry)) {
      return GalleryErrorView(
        error: error?.localized(context.l10n),
        onRetry: () {
          final notifier = ref.read(localGalleryNotifierProvider.notifier);
          final onlyReadFailed =
              error == null ||
              (error.code == LocalGalleryErrorCode.databaseFailed &&
                  gallery.isInitialized);
          if (!onlyReadFailed) {
            notifier.refresh();
          } else if (gallery.isGroupedView) {
            notifier
              ..clearError()
              ..loadGroupedImages();
          } else {
            notifier.loadPage(gallery.currentPage);
          }
        },
      );
    }
    final images = gallery.isGroupedView
        ? gallery.groupedImages
        : gallery.currentImages;
    final loading =
        gallery.isLoading ||
        (gallery.isGroupedView && gallery.isGroupedLoading);
    if (loading && images.isEmpty) {
      return const GalleryLoadingView();
    }
    if (images.isEmpty) {
      if (gallery.filterCriteria.hasClearableFilters) {
        return const GalleryNoResultsView();
      }
      if (gallery.filterCriteria.hasBrowsingScope) {
        return GalleryEmptyView(
          title: context.l10n.localGallery_emptyScopeTitle,
          subtitle: '',
        );
      }
      return const GalleryEmptyView();
    }

    return LocalGalleryContentView(
      columns: viewModel.columns,
      itemWidth: viewModel.itemWidth,
      groupedGridViewKey: groupedGridViewKey,
      onReuseMetadata: actions.importImageMetadata,
      onDelete: actions.confirmDeleteImage,
      onSendAction: (record, action, {onSent}) => actions.routeImageAction(
        LocalGalleryImageAction(record: record, action: action),
        onSent: onSent,
      ),
      onContextMenu: actions.showImageContextMenu,
      inAlbum: ref.watch(
        galleryAlbumNotifierProvider.select((s) => s.isInRegularAlbum),
      ),
    );
  }
}
