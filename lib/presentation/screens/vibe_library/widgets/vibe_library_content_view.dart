import '../../../selection/card_selection.dart';
import '../../../selection/card_selection_scope.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;

import '../../../../core/utils/app_logger.dart';
import '../../../../core/agent/resources/agent_chat_resource_reference.dart';
import '../../../../core/utils/localization_extension.dart';
import '../../../../core/utils/vibe_file_parser.dart';
import '../../../../core/utils/vibe_performance_diagnostics.dart';
import '../../../../data/models/vibe/vibe_empty_state_info.dart';
import '../../../../data/models/vibe/vibe_library_category.dart';
import '../../../../data/models/vibe/vibe_library_entry.dart';
import '../../../../data/models/vibe/vibe_reference.dart';
import '../../../../data/services/vibe_library_storage_service.dart';
import '../../../providers/generation/generation_params_notifier.dart';
import '../../../providers/vibe_library_category_provider.dart';
import '../../../providers/vibe_library_provider.dart';
import '../../../providers/vibe_library_selection_provider.dart';
import '../../../router/app_routes.dart';
import '../../../utils/asset_protection_guard.dart';
import '../../../widgets/common/app_toast.dart';
import '../../../widgets/common/frame_staggered_builder.dart';
import '../../../widgets/common/themed_confirm_dialog.dart';
import '../../../agent_chat/widgets/agent_resource_drop_region.dart';
import 'vibe_card.dart';
import 'category/vibe_category_destination_panel.dart';
import 'vibe_detail_viewer.dart';
import 'vibe_export_dialog.dart';
import 'vibe_library_empty_view.dart';

const vibeLibraryGridSpacing = 16.0;

Map<String, String> buildVibeCategoryLabels(
  List<VibeLibraryCategory> categories,
) {
  assert(() {
    VibeLibraryContentView.debugCategoryLabelBuildCount++;
    return true;
  }());
  return categories.buildPathLabelMap();
}

/// Vibe 库内容视图
///
/// 显示 Vibe 条目的网格视图，支持选择模式、右键菜单和操作
class VibeLibraryContentView extends ConsumerStatefulWidget {
  final int columns;
  final double itemWidth;

  const VibeLibraryContentView({
    super.key,
    required this.columns,
    required this.itemWidth,
  });

  @visibleForTesting
  static int debugContentBuildCount = 0;

  @visibleForTesting
  static int debugCategoryLabelBuildCount = 0;

  @visibleForTesting
  static bool debugTrackCardBuilds = false;

  @visibleForTesting
  static final Map<String, int> debugCardBuildCounts = <String, int>{};

  @visibleForTesting
  static void resetDebugCounters({bool trackCardBuilds = false}) {
    debugContentBuildCount = 0;
    debugCategoryLabelBuildCount = 0;
    debugTrackCardBuilds = trackCardBuilds;
    debugCardBuildCounts.clear();
  }

  @override
  ConsumerState<VibeLibraryContentView> createState() =>
      _VibeLibraryContentViewState();
}

class _VibeLibraryContentViewState
    extends ConsumerState<VibeLibraryContentView> {
  /// GridView 的 PageStorageKey，用于保持滚动位置
  static const String _vibeLibraryGridKey = 'vibe_library_3d_grid';
  final FrameStaggerController _frameStaggerController =
      FrameStaggerController();
  late final _LiveVibeSelectionState _liveSelection;
  late final _LiveVibeSelectionCommands _liveCommands;
  List<VibeLibraryCategory>? _lastCategories;
  Map<String, String> _categoryLabels = const {};
  List<VibeLibraryEntry>? _lastOrderedEntries;
  List<String> _orderedIds = const [];
  bool _exportDialogLocked = false;

  @override
  void initState() {
    super.initState();
    _liveSelection = _LiveVibeSelectionState(
      () => mounted
          ? ref.read(vibeLibrarySelectionNotifierProvider)
          : const SelectionModeState(),
    );
    _liveCommands = _LiveVibeSelectionCommands(
      () => mounted
          ? ref.read(vibeLibrarySelectionNotifierProvider.notifier)
          : null,
    );
  }

  @override
  void dispose() {
    _lastCategories = null;
    _categoryLabels = const {};
    _lastOrderedEntries = null;
    _orderedIds = const [];
    _frameStaggerController.dispose();
    super.dispose();
  }

  Map<String, String> _resolveCategoryLabels(
    List<VibeLibraryCategory> categories,
  ) {
    if (identical(categories, _lastCategories)) {
      return _categoryLabels;
    }
    _lastCategories = categories;
    final labels = buildVibeCategoryLabels(categories);
    _categoryLabels = labels;
    return labels;
  }

  List<String> _resolveOrderedIds(List<VibeLibraryEntry> entries) {
    if (identical(entries, _lastOrderedEntries)) {
      return _orderedIds;
    }
    _lastOrderedEntries = entries;
    final ids = List<String>.unmodifiable(entries.map((e) => e.id));
    _orderedIds = ids;
    return ids;
  }

  @override
  Widget build(BuildContext context) {
    assert(() {
      VibeLibraryContentView.debugContentBuildCount++;
      return true;
    }());
    // 保持 autoDispose 的选择态在首帧错峰占位期间存活，但不订阅其变更以避免网格整批重建。
    ref.listen<bool>(
      vibeLibrarySelectionNotifierProvider.select((_) => false),
      (_, _) {},
    );
    final state = ref.watch(vibeLibraryNotifierProvider);
    final categories = ref.watch(
      vibeLibraryCategoryNotifierProvider.select((state) => state.categories),
    );
    final categoryLabels = _resolveCategoryLabels(categories);
    final entries = state.currentEntries;

    // 使用 3D 卡片视图模式
    return CardSelectionScope(
      selection: _liveSelection,
      commands: _liveCommands,
      orderedIds: _resolveOrderedIds(entries),
      child: CardSelectionShortcuts(
        reclaimFallbackFocus: true,
        child: _build3DCardView(state, entries, categoryLabels),
      ),
    );
  }

  /// 构建 3D 卡片视图
  Widget _build3DCardView(
    VibeLibraryState state,
    List<VibeLibraryEntry> entries,
    Map<String, String> categoryLabels,
  ) {
    // 加载中状态
    if (state.isLoading) {
      return Center(
        child: CircularProgressIndicator(
          value: MediaQuery.disableAnimationsOf(context) ? 0.5 : null,
        ),
      );
    }

    // 空状态处理
    if (entries.isEmpty) {
      final emptyInfo = _getEmptyStateInfo(state);
      final l10n = context.l10n;
      return VibeLibraryEmptyView(
        title: switch (emptyInfo.reason) {
          EmptyStateReason.searchNoResults => l10n.vibeLibrary_emptySearchTitle,
          EmptyStateReason.noFavorites => l10n.vibeLibrary_emptyFavoritesTitle,
          EmptyStateReason.noItemsInCategory =>
            l10n.vibeLibrary_emptyCategoryTitle,
          EmptyStateReason.defaultEmpty => l10n.vibeLibrary_emptyNoMatchesTitle,
        },
        subtitle: switch (emptyInfo.reason) {
          EmptyStateReason.searchNoResults =>
            l10n.vibeLibrary_emptySearchSubtitle,
          EmptyStateReason.noFavorites =>
            l10n.vibeLibrary_emptyFavoritesSubtitle,
          EmptyStateReason.noItemsInCategory =>
            l10n.vibeLibrary_emptyCategorySubtitle,
          EmptyStateReason.defaultEmpty => '',
        },
        iconName: emptyInfo.iconName,
      );
    }

    return GridView.builder(
      key: const PageStorageKey<String>(_vibeLibraryGridKey),
      padding: const EdgeInsets.all(16),
      scrollCacheExtent: ScrollCacheExtent.pixels(
        computeVibeGridCacheExtent(widget.itemWidth),
      ),
      addAutomaticKeepAlives: false,
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: widget.columns,
        mainAxisSpacing: vibeLibraryGridSpacing,
        crossAxisSpacing: vibeLibraryGridSpacing,
        childAspectRatio: vibeCardAspectRatio,
      ),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];

        return FrameStaggeredChild(
          key: ValueKey<String>('vibe-grid-${entry.id}'),
          controller: _frameStaggerController,
          placeholder: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: _VibeLibraryCardTile(
            entry: entry,
            itemWidth: widget.itemWidth,
            categoryLabel: categoryLabels[entry.categoryId],
            onOpenDetail: () => _showVibeDetail(context, entry),
            onFavoriteToggle: () {
              ref
                  .read(vibeLibraryNotifierProvider.notifier)
                  .toggleFavorite(entry.id);
            },
            onSendToGeneration: () async {
              final physicalKeys =
                  HardwareKeyboard.instance.physicalKeysPressed;
              final isShiftPressed =
                  physicalKeys.contains(PhysicalKeyboardKey.shiftLeft) ||
                  physicalKeys.contains(PhysicalKeyboardKey.shiftRight);
              await _sendEntryToGeneration(context, entry, isShiftPressed);
            },
            onExport: () => _exportSingleEntry(context, entry),
            onClassify: () => _classifyEntry(entry),
            onDelete: () => _deleteSingleEntry(context, entry),
          ),
        );
      },
    );
  }

  Future<void> _classifyEntry(VibeLibraryEntry entry) async {
    final categories = ref.read(vibeLibraryCategoryNotifierProvider).categories;
    final destination = await VibeCategoryDestinationPanel.show(
      context,
      categories: categories,
    );
    if (destination == null || !mounted) return;
    await ref
        .read(vibeLibraryNotifierProvider.notifier)
        .updateEntryCategory(
          entry.id,
          destination.isEmpty ? null : destination,
        );
  }

  /// 显示 Vibe 详情
  Future<void> _showVibeDetail(
    BuildContext context,
    VibeLibraryEntry entry,
  ) async {
    final span = VibePerformanceDiagnostics.start(
      'content.detailOpen',
      details: {'entryId': entry.id, 'isBundle': entry.isBundle},
    );
    var resolved = false;
    final storage = ref.read(vibeLibraryStorageServiceProvider);
    try {
      final detailDataFuture = resolveVibeDetailDataForOpen(storage, entry);

      VibeDetailViewer.show(
        context,
        entry: entry,
        detailDataFuture: detailDataFuture,
        heroTag: 'vibe_${entry.id}',
        callbacks: VibeDetailCallbacks(
          onSendToGeneration:
              (
                entry,
                strength,
                infoExtracted,
                isShiftPressed, {
                required bool applyParamOverrides,
                int? bundleChildParamOverrideIndex,
              }) async {
                await _sendEntryToGenerationWithParams(
                  context,
                  entry,
                  strength,
                  infoExtracted,
                  isShiftPressed,
                  applyParamOverrides: applyParamOverrides,
                  bundleChildParamOverrideIndex: bundleChildParamOverrideIndex,
                );
              },
          onExport: (entry) {
            unawaited(_exportSingleEntry(context, entry));
          },
          onDelete: (entry) {
            _deleteSingleEntry(context, entry);
          },
          onRename: (entry, newName) {
            return _renameSingleEntry(context, entry, newName);
          },
          onSaveParams:
              (entry, strength, infoExtracted, bundleChildIndex) async {
                return _updateEntryParams(
                  context,
                  entry,
                  strength,
                  infoExtracted,
                  bundleChildIndex: bundleChildIndex,
                );
              },
        ),
      );
      await detailDataFuture;
      resolved = true;
    } finally {
      span.finish(details: {'resolved': resolved});
    }
  }

  /// 发送单个条目到生成页面
  Future<void> _sendEntryToGeneration(
    BuildContext context,
    VibeLibraryEntry entry, [
    bool isShiftPressed = false,
  ]) async {
    final span = VibePerformanceDiagnostics.start(
      'content.sendEntryToGeneration',
      details: {
        'entryId': entry.id,
        'isBundle': entry.isBundle,
        'isShiftPressed': isShiftPressed,
      },
    );
    var hydrated = false;
    var bundleParsed = false;
    var sentVibeCount = 0;
    var abortedReason = '';
    try {
      final storage = ref.read(vibeLibraryStorageServiceProvider);
      final actualEntry = await storage.getEntry(entry.id) ?? entry;
      hydrated = true;
      final paramsNotifier = ref.read(
        generationParamsNotifierProvider.notifier,
      );
      final currentParams = ref.read(generationParamsNotifierProvider);

      // 处理 Bundle 条目：从文件读取所有 vibes
      if (actualEntry.isBundle &&
          actualEntry.filePath != null &&
          actualEntry.filePath!.isNotEmpty) {
        final file = File(actualEntry.filePath!);
        if (await file.exists()) {
          try {
            final bytes = await file.readAsBytes();
            final fileName = p.basename(actualEntry.filePath!);
            final vibes = await VibeFileParser.fromBundle(fileName, bytes);
            bundleParsed = true;

            final adjustedVibes = buildBundleVibesForGeneration(
              vibes,
              bundleSource: actualEntry.displayName,
            );

            // 检查是否超过16个限制（仅在追加模式下检查）
            if (!isShiftPressed &&
                currentParams.vibeReferencesV4.length + adjustedVibes.length >
                    16) {
              abortedReason = 'maxVibesReached';
              if (context.mounted) {
                AppToast.warning(
                  context,
                  context.l10n.vibeLibrary_maxVibesReached,
                );
              }
              return;
            }

            if (isShiftPressed) {
              // Shift+点击：替换现有 vibes
              paramsNotifier.setVibeReferences(adjustedVibes);
            } else {
              // 普通点击：追加 vibes
              paramsNotifier.addVibeReferences(
                adjustedVibes,
                recordUsage: false,
              );
            }
            sentVibeCount = adjustedVibes.length;

            ref
                .read(vibeLibraryNotifierProvider.notifier)
                .recordUsage(actualEntry.id);
            if (context.mounted) {
              final message = isShiftPressed
                  ? context.l10n.toast_replacedVibesCount(
                      adjustedVibes.length,
                      actualEntry.displayName,
                    )
                  : context.l10n.toast_sentVibesCount(
                      adjustedVibes.length,
                      actualEntry.displayName,
                    );
              AppToast.success(context, message);
              context.go(AppRoutes.home);
            }
            return;
          } catch (e, stackTrace) {
            AppLogger.e(
              '读取 Bundle 文件失败: ${actualEntry.filePath}',
              e,
              stackTrace,
              'VibeLibrary',
            );
            if (context.mounted) {
              AppToast.warning(
                context,
                context.l10n.vibeLibrary_bundleReadFailed,
              );
            }
            // 回退到单个 vibe 处理
          }
        }
      }

      // 检查是否超过16个限制（仅在追加模式下检查）
      if (!isShiftPressed && currentParams.vibeReferencesV4.length >= 16) {
        abortedReason = 'maxVibesReached';
        if (context.mounted) {
          AppToast.warning(context, context.l10n.vibeLibrary_maxVibesReached);
        }
        return;
      }

      // 普通条目或 Bundle 文件不存在时，使用单个 vibe
      final vibeReference = actualEntry.toVibeReference();
      if (isShiftPressed) {
        // Shift+点击：替换现有 vibes
        paramsNotifier.setVibeReferences([vibeReference]);
      } else {
        // 普通点击：追加 vibes
        paramsNotifier.addVibeReferences([vibeReference], recordUsage: false);
      }
      sentVibeCount = 1;

      ref
          .read(vibeLibraryNotifierProvider.notifier)
          .recordUsage(actualEntry.id);
      if (context.mounted) {
        final message = isShiftPressed
            ? context.l10n.toast_replacedVibe(actualEntry.displayName)
            : context.l10n.toast_sentVibeToGeneration(actualEntry.displayName);
        AppToast.success(context, message);
        context.go(AppRoutes.home);
      }
    } finally {
      span.finish(
        details: {
          'hydrated': hydrated,
          'bundleParsed': bundleParsed,
          'sentVibes': sentVibeCount,
          'abortedReason': abortedReason,
        },
      );
    }
  }

  /// 发送单个条目到生成页面（带参数）
  Future<void> _sendEntryToGenerationWithParams(
    BuildContext context,
    VibeLibraryEntry entry,
    double strength,
    double infoExtracted,
    bool isShiftPressed, {
    required bool applyParamOverrides,
    int? bundleChildParamOverrideIndex,
  }) async {
    final span = VibePerformanceDiagnostics.start(
      'content.sendEntryToGenerationWithParams',
      details: {
        'entryId': entry.id,
        'isBundle': entry.isBundle,
        'isShiftPressed': isShiftPressed,
      },
    );
    var bundleParsed = false;
    var sentVibeCount = 0;
    var abortedReason = '';
    try {
      final paramsNotifier = ref.read(
        generationParamsNotifierProvider.notifier,
      );
      final currentParams = ref.read(generationParamsNotifierProvider);

      // 检查是否超过16个限制（仅在追加模式下检查）
      if (!isShiftPressed && currentParams.vibeReferencesV4.length >= 16) {
        abortedReason = 'maxVibesReached';
        AppToast.warning(context, context.l10n.vibeLibrary_maxVibesReached);
        return;
      }

      // 处理 Bundle 条目：从文件读取所有 vibes
      if (entry.isBundle &&
          entry.filePath != null &&
          entry.filePath!.isNotEmpty) {
        final file = File(entry.filePath!);
        if (await file.exists()) {
          try {
            final bytes = await file.readAsBytes();
            final fileName = p.basename(entry.filePath!);
            final vibes = await VibeFileParser.fromBundle(fileName, bytes);
            bundleParsed = true;

            final adjustedVibes = buildBundleVibesForGeneration(
              vibes,
              bundleSource: entry.displayName,
              strengthOverride: applyParamOverrides ? strength : null,
              infoExtractedOverride: applyParamOverrides ? infoExtracted : null,
              overrideIndex: bundleChildParamOverrideIndex,
            );

            // 检查是否超过16个限制（仅在追加模式下检查）
            if (!isShiftPressed &&
                currentParams.vibeReferencesV4.length + adjustedVibes.length >
                    16) {
              abortedReason = 'maxVibesReached';
              if (context.mounted) {
                AppToast.warning(
                  context,
                  context.l10n.vibeLibrary_maxVibesReached,
                );
              }
              return;
            }

            if (isShiftPressed) {
              paramsNotifier.setVibeReferences(adjustedVibes);
            } else {
              paramsNotifier.addVibeReferences(
                adjustedVibes,
                recordUsage: false,
              );
            }
            sentVibeCount = adjustedVibes.length;
            ref
                .read(vibeLibraryNotifierProvider.notifier)
                .recordUsage(entry.id);
            if (context.mounted) {
              final message = isShiftPressed
                  ? context.l10n.toast_replacedVibesCount(
                      adjustedVibes.length,
                      entry.displayName,
                    )
                  : context.l10n.toast_sentVibesCount(
                      adjustedVibes.length,
                      entry.displayName,
                    );
              AppToast.success(context, message);
              context.go(AppRoutes.home);
            }
            return;
          } catch (e, stackTrace) {
            AppLogger.e(
              '读取 Bundle 文件失败: ${entry.filePath}',
              e,
              stackTrace,
              'VibeLibrary',
            );
            if (context.mounted) {
              AppToast.warning(
                context,
                context.l10n.vibeLibrary_bundleReadFailed,
              );
            }
            // 回退到单个 vibe 处理
          }
        }
      }

      // 普通条目或 Bundle 文件不存在时，使用单个 vibe
      final vibeRef = applyParamOverrides
          ? entry.toVibeReference().copyWith(
              strength: strength,
              infoExtracted: infoExtracted,
            )
          : entry.toVibeReference();

      if (isShiftPressed) {
        paramsNotifier.setVibeReferences([vibeRef]);
      } else {
        paramsNotifier.addVibeReferences([vibeRef], recordUsage: false);
      }
      sentVibeCount = 1;
      ref.read(vibeLibraryNotifierProvider.notifier).recordUsage(entry.id);
      if (context.mounted) {
        final message = isShiftPressed
            ? context.l10n.toast_replacedVibe(entry.displayName)
            : context.l10n.toast_sentVibeToGeneration(entry.displayName);
        AppToast.success(context, message);
        context.go(AppRoutes.home);
      }
    } finally {
      span.finish(
        details: {
          'bundleParsed': bundleParsed,
          'sentVibes': sentVibeCount,
          'abortedReason': abortedReason,
        },
      );
    }
  }

  /// 导出单个条目
  Future<void> _exportSingleEntry(
    BuildContext context,
    VibeLibraryEntry entry,
  ) async {
    if (_exportDialogLocked) return;
    _exportDialogLocked = true;
    final span = VibePerformanceDiagnostics.start(
      'content.exportSingleEntry',
      details: {'entryId': entry.id, 'isBundle': entry.isBundle},
    );
    var hydrated = false;
    var categoryCount = 0;
    try {
      final storage = ref.read(vibeLibraryStorageServiceProvider);
      final actualEntry = await storage.getEntry(entry.id) ?? entry;
      hydrated = true;
      if (!mounted || !context.mounted) {
        return;
      }
      final categories = ref
          .read(vibeLibraryCategoryNotifierProvider)
          .categories;
      categoryCount = categories.length;

      await VibeExportDialog.show(
        context,
        entries: [actualEntry],
        categories: categories,
      );
    } finally {
      _exportDialogLocked = false;
      span.finish(details: {'hydrated': hydrated, 'categories': categoryCount});
    }
  }

  /// 删除单个条目
  Future<void> _deleteSingleEntry(
    BuildContext context,
    VibeLibraryEntry entry,
  ) async {
    final confirmed = await ThemedConfirmDialog.show(
      context: context,
      title: context.l10n.common_confirmDelete,
      content: context.l10n.common_deleteItemConfirm(entry.displayName),
      confirmText: context.l10n.common_delete,
      cancelText: context.l10n.common_cancel,
      type: ThemedConfirmDialogType.danger,
      icon: Icons.delete_forever_outlined,
    );

    if (confirmed) {
      final deleted = await ref
          .read(vibeLibraryNotifierProvider.notifier)
          .deleteEntry(entry.id);
      if (deleted && context.mounted) {
        AppToast.success(
          context,
          context.l10n.toast_deletedNamed(entry.displayName),
        );
      }
    }
  }

  /// 重命名单个条目
  Future<String?> _renameSingleEntry(
    BuildContext context,
    VibeLibraryEntry entry,
    String newName,
  ) async {
    final l10n = context.l10n;
    final trimmedName = newName.trim();
    if (trimmedName.isEmpty) {
      return l10n.toast_renameNameRequired;
    }

    final result = await ref
        .read(vibeLibraryNotifierProvider.notifier)
        .renameEntry(entry.id, trimmedName);
    if (result.isSuccess) {
      return null;
    }

    switch (result.error) {
      case VibeEntryRenameError.invalidName:
        return l10n.toast_renameNameRequired;
      case VibeEntryRenameError.nameConflict:
        return l10n.toast_renameNameConflict;
      case VibeEntryRenameError.entryNotFound:
        return l10n.toast_renameEntryNotFound;
      case VibeEntryRenameError.filePathMissing:
        return l10n.toast_renameFilePathMissing;
      case VibeEntryRenameError.fileRenameFailed:
        return l10n.toast_renameFileFailed;
      case null:
        return l10n.toast_renameFailed;
    }
  }

  /// 更新条目参数
  Future<VibeLibraryEntry?> _updateEntryParams(
    BuildContext context,
    VibeLibraryEntry entry,
    double strength,
    double infoExtracted, {
    int? bundleChildIndex,
  }) async {
    if (entry.isBundle) {
      if (bundleChildIndex == null || bundleChildIndex < 0) {
        return null;
      }
      final filePath = entry.filePath;
      if (filePath == null || filePath.isEmpty) {
        return null;
      }

      final file = File(filePath);
      if (!await file.exists()) {
        return null;
      }

      final bytes = await file.readAsBytes();
      final childVibes = await VibeFileParser.fromBundle(
        p.basename(filePath),
        bytes,
      );
      if (bundleChildIndex >= childVibes.length) {
        return null;
      }
      if (!context.mounted) return null;

      final generationParams = ref.read(generationParamsNotifierProvider);
      final paramsNotifier = ref.read(
        generationParamsNotifierProvider.notifier,
      );
      final childVibe = childVibes[bundleChildIndex];
      final childAuth = await AssetProtectionGuard.confirmPaidDispatch(
        context: context,
        ref: ref,
        operation: PaidOperationKind.vibeEncoding,
        fingerprint: () =>
            'vibe-bundle-save|${entry.id}|$bundleChildIndex|'
            '${ref.read(generationParamsNotifierProvider).model}|$infoExtracted',
        estimate: (_) async => estimateVibeEncodingPaidCost(
          model: generationParams.model,
          vibes: [childVibe],
          hasCachedEncoding: paramsNotifier.hasCachedVibeEncoding,
          overrideInfoExtracted: infoExtracted,
        ),
        title: context.l10n.vibe_encodeDialogTitle,
        confirmText: context.l10n.vibe_encodeButton,
      );
      if (childAuth == null || !context.mounted) return null;

      final preparedVibeData = await paramsNotifier
          .prepareVibeForLibraryParamSave(
            childVibe,
            strength: strength,
            infoExtracted: infoExtracted,
            model: generationParams.model,
          );
      if (preparedVibeData == null) {
        if (context.mounted) {
          AppToast.error(
            context,
            context.l10n.toast_vibeParamSaveReencodeFailed,
          );
        }
        return null;
      }

      return ref
          .read(vibeLibraryNotifierProvider.notifier)
          .saveBundleChildParams(
            entry.id,
            childIndex: bundleChildIndex,
            strength: strength,
            infoExtracted: infoExtracted,
            persistedVibeData: preparedVibeData,
          );
    }

    final generationParams = ref.read(generationParamsNotifierProvider);
    final paramsNotifier = ref.read(generationParamsNotifierProvider.notifier);
    final entryVibe = entry.toVibeReference();
    final entryAuth = await AssetProtectionGuard.confirmPaidDispatch(
      context: context,
      ref: ref,
      operation: PaidOperationKind.vibeEncoding,
      fingerprint: () =>
          'vibe-entry-save|${entry.id}|'
          '${ref.read(generationParamsNotifierProvider).model}|$infoExtracted',
      estimate: (_) async => estimateVibeEncodingPaidCost(
        model: generationParams.model,
        vibes: [entryVibe],
        hasCachedEncoding: paramsNotifier.hasCachedVibeEncoding,
        overrideInfoExtracted: infoExtracted,
      ),
      title: context.l10n.vibe_encodeDialogTitle,
      confirmText: context.l10n.vibe_encodeButton,
    );
    if (entryAuth == null || !context.mounted) return null;

    final preparedVibeData = await paramsNotifier
        .prepareVibeForLibraryParamSave(
          entryVibe,
          strength: strength,
          infoExtracted: infoExtracted,
          model: generationParams.model,
        );
    if (preparedVibeData == null) {
      if (context.mounted) {
        AppToast.error(context, context.l10n.toast_vibeParamSaveReencodeFailed);
      }
      return null;
    }

    return ref
        .read(vibeLibraryNotifierProvider.notifier)
        .saveEntryParams(
          entry.id,
          strength: strength,
          infoExtracted: infoExtracted,
          persistedVibeData: preparedVibeData,
        );
  }

  /// 获取空状态提示信息
  EmptyStateInfo _getEmptyStateInfo(VibeLibraryState state) {
    // 搜索无结果
    if (state.searchQuery.isNotEmpty) {
      return EmptyStateInfo.searchNoResults();
    }

    // 收藏无结果
    if (state.favoritesOnly) {
      return EmptyStateInfo.noFavorites();
    }

    // 分类无结果
    if (state.selectedCategoryId != null) {
      return EmptyStateInfo.noItemsInCategory();
    }

    // 默认无结果
    return EmptyStateInfo.defaultEmpty();
  }
}

double computeVibeGridCacheExtent(double itemWidth) =>
    computeVibeCardHeight(itemWidth) * 0.5;

Future<VibeLibraryDetailData> resolveVibeDetailDataForOpen(
  VibeLibraryStorageService storage,
  VibeLibraryEntry entry,
) async {
  try {
    return await VibePerformanceDiagnostics.measure(
      'content.resolveVibeDetailDataForOpen',
      () async =>
          await storage.getDetailData(entry.id) ??
          VibeLibraryDetailData(entry: entry),
      details: {'entryId': entry.id, 'isBundle': entry.isBundle},
      resultDetails: (data) => {
        'resolvedId': data.entry.id,
        'bundleVibes': data.bundleVibes.length,
      },
    );
  } catch (error, stackTrace) {
    AppLogger.e(
      'Failed to resolve Vibe detail data',
      error,
      stackTrace,
      'VibeLibraryContent',
    );
    return VibeLibraryDetailData(entry: entry);
  }
}

List<VibeReference> buildBundleVibesForGeneration(
  List<VibeReference> vibes, {
  required String bundleSource,
  double? strengthOverride,
  double? infoExtractedOverride,
  int? overrideIndex,
}) {
  return vibes.indexed
      .map((item) {
        final (index, vibe) = item;
        var next = vibe.copyWith(bundleSource: bundleSource);
        final shouldOverride =
            (strengthOverride != null || infoExtractedOverride != null) &&
            (overrideIndex == null || overrideIndex == index);
        if (shouldOverride) {
          next = next.copyWith(
            strength: strengthOverride ?? next.strength,
            infoExtracted: infoExtractedOverride ?? next.infoExtracted,
          );
        }
        return next;
      })
      .toList(growable: false);
}

/// 自定义上下文菜单路由

class _VibeLibraryCardTile extends ConsumerWidget {
  const _VibeLibraryCardTile({
    required this.entry,
    required this.itemWidth,
    required this.categoryLabel,
    required this.onOpenDetail,
    required this.onFavoriteToggle,
    required this.onSendToGeneration,
    required this.onExport,
    required this.onClassify,
    required this.onDelete,
  });

  final VibeLibraryEntry entry;
  final double itemWidth;
  final String? categoryLabel;
  final VoidCallback onOpenDetail;
  final VoidCallback onFavoriteToggle;
  final Future<void> Function() onSendToGeneration;
  final VoidCallback onExport;
  final VoidCallback onClassify;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    assert(() {
      if (VibeLibraryContentView.debugTrackCardBuilds) {
        VibeLibraryContentView.debugCardBuildCounts.update(
          entry.id,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
      return true;
    }());
    final selection = ref.watch(
      vibeLibrarySelectionNotifierProvider.select(
        (state) => (
          isActive: state.isActive,
          isSelected: state.selectedIds.contains(entry.id),
        ),
      ),
    );
    return AgentResourceDragSource(
      enableAddToAgentAction: !selection.isActive,
      reference: AgentChatResourceReference(
        kind: AgentChatResourceKind.vibeLibraryEntry,
        source: 'vibe_library',
        resourceId: entry.id,
        display: {'name': entry.displayName},
      ),
      child: VibeCard(
        entry: entry,
        width: itemWidth,
        height: computeVibeCardHeight(itemWidth),
        isSelected: selection.isSelected,
        selectionMode: selection.isActive,
        showFavoriteIndicator: true,
        categoryLabel: categoryLabel,
        onTap: () {
          if (ref.read(vibeLibrarySelectionNotifierProvider).isActive) {
            ref
                .read(vibeLibrarySelectionNotifierProvider.notifier)
                .toggle(entry.id);
          } else {
            onOpenDetail();
          }
        },
        onLongPress: () {
          if (!ref.read(vibeLibrarySelectionNotifierProvider).isActive) {
            ref
                .read(vibeLibrarySelectionNotifierProvider.notifier)
                .enterAndSelect(entry.id);
          }
        },
        onFavoriteToggle: onFavoriteToggle,
        onSendToGeneration: onSendToGeneration,
        onExport: onExport,
        onEdit: onOpenDetail,
        onClassify: onClassify,
        onDelete: onDelete,
      ),
    );
  }
}

/// 供 [CardSelectionScope] 持有的只读选择态代理。
///
/// 保持代理对象身份不变，避免任意卡片勾选变化通过 `InheritedWidget` 通知整棵网格重建；
/// 快捷键、点击与拖拽回调在触发时读取实时选择状态。
class _LiveVibeSelectionState implements SelectionModeState {
  const _LiveVibeSelectionState(this._read);

  static const _unchanged = Object();

  final SelectionModeState Function() _read;

  @override
  bool get isActive => _read().isActive;

  @override
  Set<String> get selectedIds => _read().selectedIds;

  @override
  String? get lastSelectedId => _read().lastSelectedId;

  @override
  int get selectedCount => _read().selectedCount;

  @override
  bool get hasSelection => _read().hasSelection;

  @override
  bool isSelected(String id) => _read().isSelected(id);

  @override
  SelectionModeState copyWith({
    bool? isActive,
    Set<String>? selectedIds,
    Object? lastSelectedId = _unchanged,
  }) {
    final current = _read();
    return identical(lastSelectedId, _unchanged)
        ? current.copyWith(isActive: isActive, selectedIds: selectedIds)
        : current.copyWith(
            isActive: isActive,
            selectedIds: selectedIds,
            lastSelectedId: lastSelectedId,
          );
  }
}

/// 供 [CardSelectionScope] 持有的实时命令代理，避免在 `autoDispose` 或外部失效后持有过期 Notifier。
class _LiveVibeSelectionCommands implements CardSelectionCommands {
  const _LiveVibeSelectionCommands(this._readNotifier);

  final CardSelectionCommands? Function() _readNotifier;

  @override
  SelectionModeState get state =>
      _readNotifier()?.state ?? const SelectionModeState();

  @override
  set state(SelectionModeState value) {
    _readNotifier()?.state = value;
  }

  @override
  void enter() => _readNotifier()?.enter();

  @override
  void exit() => _readNotifier()?.exit();

  @override
  void toggle(String id) => _readNotifier()?.toggle(id);

  @override
  void select(String id) => _readNotifier()?.select(id);

  @override
  void deselect(String id) => _readNotifier()?.deselect(id);

  @override
  void deselectAll(Iterable<String> ids) => _readNotifier()?.deselectAll(ids);

  @override
  void removeDeleted(Iterable<String> ids) =>
      _readNotifier()?.removeDeleted(ids);

  @override
  void selectAll(Iterable<String> ids) => _readNotifier()?.selectAll(ids);

  @override
  void replaceSelection(List<String> ids) =>
      _readNotifier()?.replaceSelection(ids);

  @override
  void clearSelection() => _readNotifier()?.clearSelection();

  @override
  void enterAndSelect(String id) => _readNotifier()?.enterAndSelect(id);

  @override
  void selectRange(String id, List<String> orderedIds) =>
      _readNotifier()?.selectRange(id, orderedIds);

  @override
  bool isSelected(String id) => _readNotifier()?.isSelected(id) ?? false;
}
