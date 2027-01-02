import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timeago/timeago.dart' as timeago;

import '../../../../../core/utils/app_logger.dart';
import '../../../../../core/utils/localization_extension.dart';
import '../../../../../core/utils/nai_prompt_parser.dart';
import '../../../../../core/utils/nai_resolution_adapter.dart';
import '../../../../../data/models/fixed_tag/fixed_tag_entry.dart';
import '../../../../../data/models/gallery/nai_image_metadata.dart';
import '../../../../../data/models/gallery/nai_prompt_export_codec.dart';
import '../../../../../data/models/vibe/vibe_reference.dart';
import '../../../../adaptive/interaction_policy.dart';
import '../../../../providers/recognizable_fixed_tags_provider.dart';
import '../../../../utils/fixed_tag_metadata_matcher.dart';
import '../../add_to_library_dialog.dart';
import '../../app_toast.dart';
import '../../prompt_copy_split_button.dart';
import '../../save_as_preset_dialog.dart';
import '../../save_vibe_dialog.dart';
import '../../themed_divider.dart';
import '../../model_family_icon.dart';
import '../image_detail_data.dart';
import 'prompt_copy_dialog.dart';
import 'prompt_section.dart';
import 'selection_copy_shortcuts.dart';
import 'vibe_section.dart';

/// 元数据面板组件
///
/// 用于在全屏预览器右侧显示完整的图片元数据信息
/// 支持折叠/展开功能
class DetailMetadataPanel extends ConsumerStatefulWidget {
  /// 当前显示的图片数据
  final ImageDetailData? currentImage;

  /// 是否默认展开
  final bool initialExpanded;

  /// 面板宽度
  final double expandedWidth;

  /// 折叠宽度
  final double collapsedWidth;

  /// 嵌入移动端面板时由外层提供标题和关闭入口，不再显示折叠控件。
  final bool collapsible;

  /// 宽度由外层分栏约束直接驱动，不在面板内部执行宽度补间。
  final bool fillAvailableWidth;

  const DetailMetadataPanel({
    super.key,
    this.currentImage,
    this.initialExpanded = true,
    this.expandedWidth = 320,
    this.collapsedWidth = 40,
    this.collapsible = true,
    this.fillAvailableWidth = false,
  }) : assert(!fillAvailableWidth || !collapsible);

  @override
  ConsumerState<DetailMetadataPanel> createState() =>
      _DetailMetadataPanelState();
}

class _DetailMetadataPanelState extends ConsumerState<DetailMetadataPanel> {
  late bool _isExpanded;
  int _metadataRequest = 0;
  bool _isLoadingMetadata = false;
  NaiImageMetadata? _loadedMetadata;
  (int, int)? _actualImageSize;
  FileInfo? _fileInfo;

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.initialExpanded;
    _startMetadataLoading();
  }

  @override
  void didUpdateWidget(covariant DetailMetadataPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 当图片变化时重新加载元数据
    if (widget.currentImage?.identifier != oldWidget.currentImage?.identifier) {
      _startMetadataLoading();
    }
  }

  /// 同步读到有内容的元数据就直接用，否则交给数据源前台高优先级解析
  void _startMetadataLoading() {
    final request = ++_metadataRequest;
    final image = widget.currentImage;
    if (image == null) {
      _actualImageSize = null;
      _fileInfo = null;
      _loadedMetadata = null;
      _isLoadingMetadata = false;
      AppLogger.w(
        '[MetadataFlow] _startMetadataLoading: image is null',
        'DetailMetadataPanel',
      );
      return;
    }

    _actualImageSize = null;
    _fileInfo = image.fileInfo;
    unawaited(_loadActualImageSize(image));
    unawaited(_loadFileInfo(image));

    AppLogger.i(
      '[MetadataFlow] _startMetadataLoading: identifier=${image.identifier}, type=${image.runtimeType}',
      'DetailMetadataPanel',
    );

    final syncMetadata = image.metadata;
    AppLogger.d(
      '[MetadataFlow] syncMetadata check: hasData=${syncMetadata?.hasData}, has prompt="${syncMetadata?.fullPrompt.isNotEmpty == true}"',
      'DetailMetadataPanel',
    );

    if (syncMetadata != null && syncMetadata.hasData) {
      AppLogger.i(
        '[MetadataFlow] Using sync metadata (cache hit)',
        'DetailMetadataPanel',
      );
      _loadedMetadata = syncMetadata;
      _isLoadingMetadata = false;
      return;
    }

    AppLogger.i(
      '[MetadataFlow] Cache miss, starting async load...',
      'DetailMetadataPanel',
    );
    // 切图后加载期间不能沿用上一张的元数据，上一张晚到的结果也不能盖掉这一张
    _loadedMetadata = null;
    _isLoadingMetadata = true;
    unawaited(_loadMetadataAsync(image, request));
  }

  // 无元数据的图片解析结果就是 null，读取失败也按无元数据收尾
  Future<void> _loadMetadataAsync(ImageDetailData image, int request) async {
    NaiImageMetadata? metadata;
    try {
      metadata = await image.getMetadataAsync();
      AppLogger.i(
        '[MetadataFlow] Async load completed: hasData=${metadata?.hasData}, prompt length=${metadata?.fullPrompt.length ?? 0}',
        'DetailMetadataPanel',
      );
    } catch (error, stack) {
      AppLogger.e(
        '[MetadataFlow] Async load failed',
        error,
        stack,
        'DetailMetadataPanel',
      );
    }
    if (!mounted || request != _metadataRequest) return;
    setState(() {
      _loadedMetadata = metadata;
      _isLoadingMetadata = false;
    });
  }

  Future<void> _loadFileInfo(ImageDetailData image) async {
    final FileInfo? info;
    try {
      info = await image.getFileInfoAsync();
    } catch (error) {
      AppLogger.w(
        '[MetadataFlow] Failed to read file info: $error',
        'DetailMetadataPanel',
      );
      return;
    }
    if (info == null ||
        !mounted ||
        widget.currentImage?.identifier != image.identifier) {
      return;
    }
    setState(() => _fileInfo = info);
  }

  Future<void> _loadActualImageSize(ImageDetailData image) async {
    try {
      final filePath = image.fileInfo?.path;
      final headerSize = filePath == null
          ? null
          : await _tryReadImageHeaderSize(filePath);
      final size =
          headerSize ??
          NaiResolutionAdapter.readImageSize(await image.getImageBytes());
      if (!mounted || widget.currentImage?.identifier != image.identifier) {
        return;
      }
      setState(() => _actualImageSize = size);
    } catch (error) {
      AppLogger.w(
        '[MetadataFlow] Failed to read encoded image size: $error',
        'DetailMetadataPanel',
      );
    }
  }

  Future<(int, int)?> _tryReadImageHeaderSize(String path) async {
    try {
      return NaiResolutionAdapter.readImageSize(await _readImageHeader(path));
    } catch (_) {
      return null;
    }
  }

  Future<Uint8List> _readImageHeader(String path) async {
    const headerByteLimit = 64 * 1024;
    final handle = await File(path).open();
    try {
      return await handle.read(headerByteLimit);
    } finally {
      await handle.close();
    }
  }

  void _toggleExpanded() {
    setState(() => _isExpanded = !_isExpanded);
  }

  /// 获取当前可用的元数据（同步或已加载的异步）
  NaiImageMetadata? get _currentMetadata =>
      _loadedMetadata ?? widget.currentImage?.metadata;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    if (widget.fillAvailableWidth) {
      return ClipRRect(
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(16),
          bottomLeft: Radius.circular(16),
        ),
        child: ColoredBox(
          color: colorScheme.surface.withValues(alpha: 0.96),
          child: _buildExpandedPanel(theme),
        ),
      );
    }

    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      width: !widget.collapsible || _isExpanded
          ? widget.expandedWidth
          : widget.collapsedWidth,
      clipBehavior: Clip.hardEdge,
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(16),
          bottomLeft: Radius.circular(16),
        ),
      ),
      child: Container(
        // Windows Flutter 在大图预览 + 窗口焦点切换时对 BackdropFilter
        // 合成层存在原生崩溃风险；这里保留半透明面板，避免实时背景模糊。
        color: colorScheme.surface.withValues(alpha: 0.96),
        // 宽度拖拽和折叠动画会让父级短暂保留上一帧约束。这里解除横向
        // 最小约束，再由有限宽度的 SizedBox 决定内容宽度，避免新旧宽度
        // 交叉时生成 minWidth > maxWidth 的非法约束。
        child: OverflowBox(
          minWidth: 0,
          maxWidth: double.infinity,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: widget.expandedWidth,
            child: !widget.collapsible || _isExpanded
                ? _buildExpandedPanel(theme)
                : _buildCollapsedPanel(theme),
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedPanel(ThemeData theme) {
    final l10n = context.l10n;
    final metadata = _currentMetadata;
    final displayedMetadata =
        !_isLoadingMetadata && metadata != null && metadata.hasData
        ? metadata
        : null;
    final colorScheme = theme.colorScheme;

    return Column(
      children: [
        if (widget.collapsible) ...[
          _PanelHeader(isExpanded: true, onToggle: _toggleExpanded),
          const ThemedDivider(height: 1),
        ],
        Expanded(
          child: widget.currentImage == null
              ? Center(
                  child: Text(
                    l10n.detail_noImage,
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                )
              : _buildImageDetails(theme, displayedMetadata),
        ),
        // 只在有元数据时显示操作按钮
        if (displayedMetadata != null)
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ThemedDivider(height: 1),
              _ActionButtons(metadata: displayedMetadata),
            ],
          ),
      ],
    );
  }

  /// 基本信息不依赖元数据，解析中和无元数据时同样展示
  Widget _buildImageDetails(ThemeData theme, NaiImageMetadata? metadata) {
    final fixedTagsState = ref.watch(recognizableFixedTagsProvider);
    final basicInfo = _BasicInfoSection(
      fileInfo: _fileInfo,
      // 有元数据时分辨率归在生成参数里
      resolution: metadata == null ? _encodedSizeLabel(_actualImageSize) : null,
    );

    return CustomScrollView(
      slivers: [
        if (basicInfo.hasContent)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            sliver: SliverToBoxAdapter(child: basicInfo),
          ),
        if (metadata != null)
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverToBoxAdapter(
              child: _MetadataContent(
                metadata: metadata,
                positiveFixedTagEntries: fixedTagsState.positiveEntries,
                negativeFixedTagEntries: fixedTagsState.negativeEntries,
                actualImageSize: _actualImageSize,
              ),
            ),
          )
        else
          // 状态块要被量 intrinsic 高度，内部不能用 LayoutBuilder
          SliverFillRemaining(
            hasScrollBody: false,
            child: _isLoadingMetadata
                ? _buildLoadingState(theme)
                : _buildNoMetadataState(theme),
          ),
      ],
    );
  }

  /// 构建加载状态
  Widget _buildLoadingState(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 32,
            height: 32,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colorScheme.primary,
              value: MediaQuery.disableAnimationsOf(context) ? 0.72 : null,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            context.l10n.detail_parsingMetadata,
            style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }

  /// 构建无元数据状态
  Widget _buildNoMetadataState(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.info_outline,
              size: 48,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.detail_noMetadata,
              textAlign: TextAlign.center,
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCollapsedPanel(ThemeData theme) {
    final colorScheme = theme.colorScheme;

    return GestureDetector(
      onTap: _toggleExpanded,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: Container(
          alignment: Alignment.center,
          child: RotatedBox(
            quarterTurns: 1,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.chevron_left,
                  size: 16,
                  color: colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  context.l10n.detail_metadata,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 面板标题栏
class _PanelHeader extends StatelessWidget {
  final bool isExpanded;
  final VoidCallback onToggle;

  const _PanelHeader({required this.isExpanded, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Icon(Icons.info_outline, size: 20, color: colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            context.l10n.detail_imageDetails,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const Spacer(),
          IconButton(
            icon: Icon(
              isExpanded ? Icons.chevron_right : Icons.chevron_left,
              size: 20,
            ),
            onPressed: onToggle,
            tooltip: isExpanded
                ? context.l10n.common_collapse
                : context.l10n.common_expand,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

/// 编码后的实际像素尺寸，未读到时返回 null
String? _encodedSizeLabel((int, int)? size) =>
    size == null ? null : '${size.$1} × ${size.$2}';

/// 文件基本信息
class _BasicInfoSection extends StatelessWidget {
  final FileInfo? fileInfo;
  final String? resolution;

  const _BasicInfoSection({this.fileInfo, this.resolution});

  bool get hasContent =>
      fileInfo != null || (resolution != null && resolution!.isNotEmpty);

  @override
  Widget build(BuildContext context) {
    final info = fileInfo;
    final modifiedAt = info?.modifiedAt;
    final size = info?.size;

    return _InfoSection(
      title: context.l10n.detail_basicInfo,
      icon: Icons.insert_drive_file_outlined,
      children: [
        if (info != null)
          _InfoRow(label: context.l10n.detail_fileName, value: info.fileName),
        if (modifiedAt != null)
          _InfoRow(
            label: context.l10n.detail_modifiedTime,
            value: _formatTime(context, modifiedAt),
          ),
        if (size != null)
          _InfoRow(
            label: context.l10n.detail_fileSize,
            value: _formatSize(size),
          ),
        if (resolution != null)
          _InfoRow(
            label: context.l10n.gallery_metaResolution,
            value: resolution!,
          ),
      ],
    );
  }

  String _formatTime(BuildContext context, DateTime time) {
    final locale = context.timeagoLocaleCode;
    return '${timeago.format(time, locale: locale)} (${time.toString().substring(0, 16)})';
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}

/// 元数据内容
class _MetadataContent extends StatelessWidget {
  final NaiImageMetadata metadata;
  final List<FixedTagEntry> positiveFixedTagEntries;
  final List<FixedTagEntry> negativeFixedTagEntries;
  final (int, int)? actualImageSize;

  const _MetadataContent({
    required this.metadata,
    this.positiveFixedTagEntries = const [],
    this.negativeFixedTagEntries = const [],
    this.actualImageSize,
  });

  @override
  Widget build(BuildContext context) {
    final displayModel = metadata.effectiveModel ?? metadata.source;
    final resolution =
        _encodedSizeLabel(actualImageSize) ?? metadata.sizeString;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 生成参数
        _InfoSection(
          title: context.l10n.gallery_generationParams,
          icon: Icons.tune,
          children: [
            if (displayModel?.isNotEmpty == true)
              _InfoRow(
                label: context.l10n.gallery_metaModel,
                value: displayModel!,
                leading: ModelFamilyIcon(modelId: displayModel, size: 16),
              ),
            if (metadata.seed != null)
              _InfoRow(
                label: context.l10n.gallery_metaSeed,
                value: metadata.seed.toString(),
              ),
            if (metadata.steps != null)
              _InfoRow(
                label: context.l10n.gallery_metaSteps,
                value: metadata.steps.toString(),
              ),
            if (metadata.scale != null)
              _InfoRow(
                label: context.l10n.gallery_metaCfgScale,
                value: metadata.scale.toString(),
              ),
            if (metadata.sampler != null)
              _InfoRow(
                label: context.l10n.gallery_metaSampler,
                value: metadata.displaySampler,
              ),
            if (resolution.isNotEmpty)
              _InfoRow(
                label: context.l10n.gallery_metaResolution,
                value: resolution,
              ),
            if (metadata.smea == true || metadata.smeaDyn == true)
              _InfoRow(
                label: context.l10n.gallery_metaSmea,
                value: metadata.smeaDyn == true ? 'DYN' : 'ON',
              ),
            if (metadata.noiseSchedule != null)
              _InfoRow(label: 'Noise', value: metadata.noiseSchedule!),
            if (metadata.cfgRescale != null && metadata.cfgRescale! > 0)
              _InfoRow(
                label: 'CFG Rescale',
                value: metadata.cfgRescale.toString(),
              ),
            if (metadata.qualityToggle == true)
              _InfoRow(
                label: context.l10n.qualityTags_label,
                value: context.l10n.qualityTags_naiDefault,
              ),
          ],
        ),
        const SizedBox(height: 16),
        // 提示词分组展示
        _buildPromptSections(context),
      ],
    );
  }

  Widget _buildPromptSections(BuildContext context) {
    final resolvedMetadata = matchMetadataFixedTags(
      metadata: metadata,
      positiveEntries: positiveFixedTagEntries,
      negativeEntries: negativeFixedTagEntries,
    );
    final fixedTags = [
      ...resolvedMetadata.fixedPrefixTags,
      ...resolvedMetadata.fixedSuffixTags,
    ];
    final fixedNegativeTags = [
      ...resolvedMetadata.fixedNegativePrefixTags,
      ...resolvedMetadata.fixedNegativeSuffixTags,
    ];
    final characterTags = resolvedMetadata.characterInfos
        .expand((character) => _extractTags(character.prompt))
        .toList();
    final characterNegativeTags = resolvedMetadata.characterInfos
        .expand((character) => _extractTags(character.negativePrompt ?? ''))
        .toList();
    final mainPositiveTags = _extractTags(resolvedMetadata.prompt);
    final mainNegativeTags = _extractTags(
      resolvedMetadata.displayNegativePrompt,
    );
    final positiveTags = [...mainPositiveTags, ...characterTags];
    final negativeTags = [...mainNegativeTags, ...characterNegativeTags];
    final fixedPositiveIndexes = fixedPromptTagIndexes(
      promptTags: mainPositiveTags,
      prefixEntries: resolvedMetadata.fixedPrefixTags,
      suffixEntries: resolvedMetadata.fixedSuffixTags,
    );
    final fixedNegativeIndexes = fixedPromptTagIndexes(
      promptTags: mainNegativeTags,
      prefixEntries: resolvedMetadata.fixedNegativePrefixTags,
      suffixEntries: resolvedMetadata.fixedNegativeSuffixTags,
      leadingTagCount: _extractTags(
        resolvedMetadata.negativePresetSplit.preset,
      ).length,
    );
    final characterPositiveIndexes = {
      for (
        var index = mainPositiveTags.length;
        index < positiveTags.length;
        index++
      )
        index,
    };
    final characterNegativeIndexes = {
      for (
        var index = mainNegativeTags.length;
        index < negativeTags.length;
        index++
      )
        index,
    };
    final positivePrompt = positiveTags.join(', ');
    final negativePrompt = negativeTags.join(', ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PromptSection(
          title: context.l10n.prompt_positivePrompt,
          icon: Icons.add_circle_outline,
          content: positivePrompt,
          tags: positiveTags,
          initiallyExpanded: true,
          showAddToLibrary: positivePrompt.isNotEmpty,
          onAddToLibrary: () =>
              _showAddToLibraryDialog(context, positivePrompt),
          onCopy: () => _copyPositivePrompt(context, resolvedMetadata),
          fixedTags: fixedTags,
          characterTags: characterTags,
          fixedTagIndexes: fixedPositiveIndexes,
          characterTagIndexes: characterPositiveIndexes,
        ),
        if (negativePrompt.isNotEmpty) ...[
          const SizedBox(height: 12),
          PromptSection(
            title: context.l10n.prompt_negativePrompt,
            icon: Icons.remove_circle_outline,
            content: negativePrompt,
            tags: negativeTags,
            initiallyExpanded: false,
            showAddToLibrary: true,
            onAddToLibrary: () =>
                _showAddToLibraryDialog(context, negativePrompt),
            fixedTags: fixedNegativeTags,
            characterTags: characterNegativeTags,
            fixedTagIndexes: fixedNegativeIndexes,
            characterTagIndexes: characterNegativeIndexes,
            isNegative: true,
          ),
        ],
        if (metadata.vibeReferences.isNotEmpty) ...[
          const SizedBox(height: 12),
          VibeSection(
            vibes: metadata.vibeReferences,
            initiallyExpanded: true,
            onSaveToLibrary: (vibe) => _showSaveVibeDialog(context, vibe),
          ),
        ],
      ],
    );
  }

  /// 从提示词文本提取标签列表
  List<String> _extractTags(String prompt) {
    if (prompt.isEmpty) return [];
    return NaiPromptParser.splitSegments(prompt);
  }

  Future<void> _copyPositivePrompt(
    BuildContext context,
    NaiImageMetadata sourceMetadata,
  ) async {
    final prompt = await PromptCopyDialog.show(
      context,
      metadata: sourceMetadata,
    );
    if (prompt == null || !context.mounted) return;

    await Clipboard.setData(ClipboardData(text: prompt));
    if (context.mounted) {
      AppToast.success(context, context.l10n.gallery_promptCopied);
    }
  }

  /// 显示添加到词库对话框
  Future<void> _showAddToLibraryDialog(
    BuildContext context,
    String content,
  ) async {
    await AddToLibraryDialog.show(
      context,
      content: content,
      sourceTag: 'from_image',
    );
  }

  /// 显示保存 Vibe 对话框
  Future<void> _showSaveVibeDialog(
    BuildContext context,
    VibeReference vibe,
  ) async {
    await SaveVibeDialog.show(
      context,
      vibe: vibe,
      defaultName: vibe.displayName,
    );
  }
}

/// 信息区块
class _InfoSection extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _InfoSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // 过滤掉空内容
    final validChildren = children
        .whereType<_InfoRow>()
        .where((row) => row.value.isNotEmpty)
        .toList();
    if (validChildren.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: colorScheme.primary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: validChildren
                .map(
                  (child) => Padding(
                    padding: EdgeInsets.only(
                      bottom: child != validChildren.last ? 8 : 0,
                    ),
                    child: child,
                  ),
                )
                .toList(),
          ),
        ),
      ],
    );
  }
}

/// 信息行
class _InfoRow extends StatelessWidget {
  static const _minimumSideBySideWidth = 220.0;

  final String label;
  final String value;
  final Widget? leading;

  const _InfoRow({required this.label, required this.value, this.leading});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final labelWidget = Text(
      label,
      style: theme.textTheme.bodySmall?.copyWith(
        color: colorScheme.onSurfaceVariant,
        fontSize: 11,
      ),
    );
    final selectableValue = SelectionCopyShortcuts(
      child: SelectableText(
        value,
        style: theme.textTheme.bodySmall?.copyWith(
          fontWeight: FontWeight.w500,
          fontSize: 11,
        ),
      ),
    );
    final valueWidget = leading == null
        ? selectableValue
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              leading!,
              const SizedBox(width: 6),
              Flexible(child: selectableValue),
            ],
          );

    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < _minimumSideBySideWidth ||
            MediaQuery.textScalerOf(context).scale(1) >= 1.5;
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [labelWidget, const SizedBox(height: 2), valueWidget],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 70, child: labelWidget),
            const SizedBox(width: 4),
            Flexible(child: valueWidget),
          ],
        );
      },
    );
  }
}

/// 底部操作按钮
class _ActionButtons extends StatelessWidget {
  final NaiImageMetadata metadata;

  const _ActionButtons({required this.metadata});

  Future<void> _copyPositivePrompt(BuildContext context) async {
    final prompt = await PromptCopyDialog.show(context, metadata: metadata);
    if (!context.mounted) return;
    await _writePrompt(context, prompt);
  }

  Future<void> _copyAllTags(BuildContext context) =>
      _writePrompt(context, NaiPromptExportCodec.encode(metadata));

  Future<void> _customCopyTags(BuildContext context) async {
    final prompt = await PromptCopyDialog.showExport(
      context,
      metadata: metadata,
    );
    if (!context.mounted) return;
    await _writePrompt(context, prompt);
  }

  Future<void> _writePrompt(BuildContext context, String? prompt) async {
    if (prompt == null || prompt.trim().isEmpty || !context.mounted) return;
    await Clipboard.setData(ClipboardData(text: prompt));
    if (context.mounted) {
      AppToast.success(context, context.l10n.gallery_promptCopied);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 第一行：复制按钮
          Row(
            children: [
              Expanded(
                child: PromptCopySplitButton(
                  primaryLabel: context.l10n.onlineGallery_copyAllTags,
                  menuTooltip: context.l10n.common_copy,
                  onPressed: () => _copyAllTags(context),
                  menuChildren: [
                    MenuItemButton(
                      onPressed: () => _customCopyTags(context),
                      leadingIcon: const Icon(Icons.tune, size: 18),
                      child: Text(context.l10n.onlineGallery_customCopyTags),
                    ),
                    MenuItemButton(
                      onPressed: () => _copyPositivePrompt(context),
                      leadingIcon: const Icon(Icons.shield_outlined, size: 18),
                      child: Text(
                        context.l10n.detail_copyLabel(
                          context.l10n.prompt_positivePrompt,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (metadata.seed != null)
                Expanded(
                  child: _ActionButton(
                    icon: Icons.tag,
                    label: context.l10n.detail_copyLabel('Seed'),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: metadata.seed.toString()),
                      );
                      AppToast.success(
                        context,
                        context.l10n.gallery_seedCopied,
                      );
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          // 第二行：保存按钮
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  icon: Icons.bookmark_add,
                  label: context.l10n.detail_savePreset,
                  onPressed: () =>
                      SaveAsPresetDialog.show(context, metadata: metadata),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 操作按钮
class _ActionButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  @override
  State<_ActionButton> createState() => _ActionButtonState();
}

class _ActionButtonState extends State<_ActionButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
          constraints: BoxConstraints(
            minHeight: context.interactionPolicy.minimumControlExtent,
          ),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: _isHovered
                ? colorScheme.primary.withValues(alpha: 0.1)
                : colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                widget.icon,
                size: 16,
                color: _isHovered
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: _isHovered
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
