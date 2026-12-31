import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/derivatives/derivative_copy_renderer.dart';
import '../../../core/derivatives/derivative_source_decoder.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/utils/localization_extension.dart';
import '../../../core/watermark/watermark_auto_placement.dart';
import '../../../core/watermark/watermark_scene.dart';
import '../../../core/watermark/watermark_source_analysis.dart';
import '../../../core/watermark/watermark_tone.dart';
import '../../../data/models/watermark/watermark_settings.dart';
import '../../providers/derivative_tools_settings_provider.dart';
import '../../providers/mosaic_settings_provider.dart';
import '../../providers/watermark_settings_provider.dart';
import '../../widgets/common/app_toast.dart';
import '../../widgets/common/themed_confirm_dialog.dart';
import 'derivative_copy_save_run.dart';
import 'derivative_copy_saved_dialog.dart';
import 'derivative_copy_saver.dart';
import 'derivative_editor_actions_bar.dart';
import 'derivative_editor_layout.dart';
import 'derivative_editor_panel.dart';
import 'derivative_editor_preview.dart';
import 'derivative_editor_session.dart';
import 'derivative_copy_task.dart';
import 'derivative_source.dart';
import 'derivative_editor_state.dart';
import 'derivative_preview_images.dart';
import 'watermark_logo_draft.dart';

/// 水印与打码编辑器：一张图时保存副本，多张图时把逐张的处理交给批量任务。
class DerivativeEditorScreen extends ConsumerStatefulWidget {
  const DerivativeEditorScreen({
    super.key,
    required this.sources,
    required this.initialState,
    this.initialTool = DerivativeEditorTool.mosaic,
    this.defaultsOnly = false,
    this.onChooseSource,
    this.onSubmitBatch,
    this.decodePreview = DerivativeSourceDecoder.decodePreview,
    this.renderCopy = DerivativeCopyRenderer.render,
  }) : assert(sources.length > 0),
       assert(sources.length == 1 || onSubmitBatch != null);

  final List<DerivativeSource> sources;
  final DerivativeEditorState initialState;
  final DerivativeEditorTool initialTool;

  /// 只调整默认样式，来源是示例图。
  final bool defaultsOnly;

  /// 单张来源读不出来时，让用户另选一张。
  final Future<DerivativeSource?> Function()? onChooseSource;

  /// 批量编辑完成后接手全部图片；调用前编辑器已关闭。
  final ValueChanged<List<DerivativeCopyTask>>? onSubmitBatch;
  final DerivativePreviewDecoder decodePreview;
  final DerivativeRenderOperation renderCopy;

  @override
  ConsumerState<DerivativeEditorScreen> createState() =>
      _DerivativeEditorScreenState();
}

typedef _DecisionKey = (
  WatermarkSettings,
  WatermarkSourceAnalysis,
  ui.Image?,
  WatermarkLogoLuminance?,
  Size,
);

class _DerivativeEditorScreenState
    extends ConsumerState<DerivativeEditorScreen> {
  static const _logTag = 'DerivativeEditor';

  final _canvasFocus = FocusNode(debugLabel: 'derivative canvas');
  // 断点切换会换掉父节点，画布与面板的输入、焦点、滚动位置要跟着搬过去
  final _previewKey = GlobalKey();
  final _panelKey = GlobalKey();

  late List<DerivativeSource> _sources = widget.sources;
  late final DerivativeEditorSession _session;
  late final DerivativePreviewImages _images;
  late final WatermarkLogoDraft _logo;
  late final Listenable _changes;
  // 保存完成时编辑器可能已经卸载，届时不能再读 ref
  late final MosaicSettingsNotifier _mosaicSettings;
  late int _loadedIndex;
  WatermarkLayoutKind _sampleKind = WatermarkLayoutKind.universal;
  DerivativeCopySaveRun? _saveRun;
  ({_DecisionKey key, WatermarkAutoDecision value})? _decisionCache;

  bool get _isBatch => _sources.length > 1;
  bool get _saving => _saveRun != null;

  @override
  void initState() {
    super.initState();
    _mosaicSettings = ref.read(mosaicSettingsProvider.notifier);
    _session = DerivativeEditorSession(
      widget.initialState,
      tool: widget.initialTool,
    );
    _images = DerivativePreviewImages(decode: widget.decodePreview);
    _logo = WatermarkLogoDraft(
      service: ref.read(watermarkLogoServiceProvider),
      decode: widget.decodePreview,
      savedPath: ref.read(watermarkSettingsProvider).localLogoPath,
    );
    _changes = Listenable.merge([_session, _images, _logo]);
    _loadedIndex = _session.state.imageIndex;
    _session.addListener(_followSession);
    unawaited(_loadCurrent());
    unawaited(_logo.load());
  }

  @override
  void dispose() {
    _saveRun?.close();
    _session
      ..removeListener(_followSession)
      ..dispose();
    _images.dispose();
    _logo.dispose();
    _canvasFocus.dispose();
    super.dispose();
  }

  void _followSession() {
    final state = _session.state;
    if (state.imageIndex == _loadedIndex) {
      _images.sync(state);
    } else {
      _loadedIndex = state.imageIndex;
      // 载入时画布会先卸下；不清掉焦点记录，焦点就退回刚才的输入框，手机上键盘跟着弹出
      if (_canvasFocus.hasFocus) {
        _canvasFocus
          ..unfocus()
          ..requestFocus();
      }
      unawaited(_loadCurrent());
    }
  }

  Future<void> _loadCurrent() =>
      _images.load(_sources[_loadedIndex].readBytes, _session.state);

  Size? get _sourceSize {
    final source = _images.source;
    return source == null
        ? null
        : Size(source.width.toDouble(), source.height.toDouble());
  }

  WatermarkLayoutKind get _layoutKind {
    final byOrientation = _session.state.watermark.rememberLayoutsByOrientation;
    if (widget.defaultsOnly) {
      // 分方向记忆时没有“原图比例”这份布局，示例图本身是横图
      return byOrientation && _sampleKind == WatermarkLayoutKind.universal
          ? WatermarkLayoutKind.landscape
          : _sampleKind;
    }
    final size = _sourceSize;
    return byOrientation && size != null
        ? WatermarkScene.classify(size)
        : WatermarkLayoutKind.universal;
  }

  double get _previewAspect {
    final original = _sourceSize!.aspectRatio;
    if (!widget.defaultsOnly) return original;
    return switch (_layoutKind) {
      WatermarkLayoutKind.portrait => 9 / 16,
      WatermarkLayoutKind.square => 1,
      WatermarkLayoutKind.landscape => 16 / 9,
      WatermarkLayoutKind.universal => original,
    };
  }

  /// 在保存时的原尺寸上判定，预览只缩放绘制，选位与灰阶与保存结果一致。
  WatermarkAutoDecision get _autoDecision {
    final analysis = _images.analysis;
    if (analysis == null || !_session.state.showsWatermark) {
      return WatermarkAutoDecision.none;
    }
    final settings = _session.state.watermark;
    final canvasSize = _decisionCanvasSize(analysis.sourceSize);
    final key = (settings, analysis, _logo.image, _logo.luminance, canvasSize);
    final cached = _decisionCache;
    if (cached != null && cached.key == key) return cached.value;
    final value = WatermarkScene.decide(
      canvasSize: canvasSize,
      settings: settings,
      analysis: analysis,
      logo: _logo.image,
      logoLuminance: _logo.luminance,
    );
    _decisionCache = (key: key, value: value);
    return value;
  }

  // 示例图被拉伸到所选比例时，判定画布保持原图短边、换成预览比例
  Size _decisionCanvasSize(Size sourceSize) {
    if (!widget.defaultsOnly || _layoutKind == WatermarkLayoutKind.universal) {
      return sourceSize;
    }
    final aspect = _previewAspect;
    final shortEdge = sourceSize.shortestSide;
    return aspect >= 1
        ? Size(shortEdge * aspect, shortEdge)
        : Size(shortEdge, shortEdge / aspect);
  }

  String? _autoPlacementStatus(WatermarkAutoDecision decision) {
    final state = _session.state;
    final settings = state.watermark;
    if (!state.showsWatermark || !settings.usesSourceAnalysis) return null;
    final l10n = context.l10n;
    if (_images.analysisFailed) return l10n.watermark_autoAnalysisFailed;
    if (_images.analysis == null) return l10n.watermark_autoAnalyzing;
    if (!settings.autoPlacement) return null;
    return switch (decision.mirror) {
      WatermarkMirror.none => l10n.watermark_autoPlacementKept,
      WatermarkMirror.horizontal =>
        l10n.watermark_autoPlacementMirroredHorizontal,
      WatermarkMirror.vertical => l10n.watermark_autoPlacementMirroredVertical,
      WatermarkMirror.both => l10n.watermark_autoPlacementMirroredBoth,
    };
  }

  Future<void> _chooseLogo() async {
    try {
      final picked = await _logo.pick(context.l10n.watermark_chooseLogo);
      if (!picked || !mounted) return;
      if (!_session.state.watermark.logoStyle.enabled) {
        _session.editWatermark(
          (settings) => settings.copyWith(
            logoStyle: settings.logoStyle.copyWith(enabled: true),
          ),
        );
      }
    } on Object catch (error, stackTrace) {
      AppLogger.e(
        'Failed to import watermark logo',
        error,
        stackTrace,
        _logTag,
      );
      if (mounted) {
        AppToast.error(context, context.l10n.watermark_logoImportFailed);
      }
    }
  }

  Future<void> _chooseSource() async {
    final selected = await widget.onChooseSource!();
    if (selected == null || !mounted) return;
    _sources = [selected];
    _session.clearRegions();
    await _loadCurrent();
  }

  Future<void> _reset() async {
    _session.reset();
    await _logo.restoreSaved();
  }

  /// 平时只存当前工具的样式；专门编辑默认样式时两边一起存。
  Future<void> _saveDefaults() async {
    final tools = widget.defaultsOnly
        ? DerivativeEditorTool.values.toSet()
        : {_session.tool};
    final savesWatermark = tools.contains(DerivativeEditorTool.watermark);
    final state = _session.state;
    // 写盘期间编辑器可能被关掉：要用的先取好，新选的 Logo 也先收下，免得当草稿删了
    final toolsSettings = ref.read(derivativeToolsSettingsProvider.notifier);
    final watermarkSettings = ref.read(watermarkSettingsProvider.notifier);
    final logoService = ref.read(watermarkLogoServiceProvider);
    final logoPath = savesWatermark ? _logo.path : null;
    final replacedLogo = logoPath == null ? null : _logo.markSaved();
    if (tools.contains(DerivativeEditorTool.mosaic)) {
      await _mosaicSettings.saveStyle(state.mosaic);
    }
    if (savesWatermark) await watermarkSettings.saveStyle(state.watermark);
    if (logoPath != null) await watermarkSettings.updateLocalLogoPath(logoPath);
    if (replacedLogo != null) await logoService.deleteManaged(replacedLogo);
    await toolsSettings.setPreservesMetadata(state.preservesMetadata);
    _session.markDefaultsSaved(tools);
    if (mounted) {
      AppToast.success(context, context.l10n.derivative_defaultsSaved);
    }
  }

  DerivativeCopyTask _taskFor(int index) {
    final state = _session.state;
    return DerivativeCopyTask(
      source: _sources[index],
      preservesMetadata: state.preservesMetadata,
      mosaic: state.redactsImage(index)
          ? DerivativeMosaicLayer(
              settings: state.mosaicFor(index),
              regions: state.images[index].regions,
            )
          : null,
      watermark: state.watermarksImage(index)
          ? DerivativeWatermarkLayer(
              settings: state.watermark,
              logoBytes: _logo.bytes,
            )
          : null,
    );
  }

  Iterable<int> get _changedImages => Iterable<int>.generate(
    _sources.length,
  ).where(_session.state.changesImage);

  /// 水印还缺什么；画得出来或用不上时返回 null。
  String? _findWatermarkProblem() {
    final l10n = context.l10n;
    final state = _session.state;
    if (!_changedImages.any(state.watermarksImage)) return null;
    final WatermarkSettings(:textStyle, :logoStyle) = state.watermark;
    final hasText = textStyle.enabled && textStyle.text.trim().isNotEmpty;
    if (!hasText && !logoStyle.enabled) return l10n.watermark_noLayer;
    if (logoStyle.enabled && _logo.bytes == null) {
      return l10n.watermark_logoMissing;
    }
    return null;
  }

  /// 水印可能是默认带上的，它缺内容时不该拦住只想打码的人。
  Future<bool> _settleWatermark() async {
    final problem = _findWatermarkProblem();
    if (problem == null) return true;
    if (!_changedImages.any(_session.state.redactsImage)) {
      AppToast.warning(context, problem);
      return false;
    }
    final l10n = context.l10n;
    final redactsOnly = await ThemedConfirmDialog.show(
      context: context,
      title: l10n.derivative_watermarkUnavailable,
      content: problem,
      confirmText: l10n.derivative_saveRedactionOnly,
      type: ThemedConfirmDialogType.warning,
    );
    if (redactsOnly && mounted) _session.setAddsWatermark(false);
    return redactsOnly;
  }

  Future<void> _saveCopies() async {
    if (_saving) return;
    if (_changedImages.isEmpty) {
      AppToast.warning(context, context.l10n.derivative_nothingToSave);
      return;
    }
    if (!await _settleWatermark() || !mounted) return;
    if (_isBatch) {
      await _submitBatch();
    } else {
      await _saveSingle();
    }
  }

  Future<void> _submitBatch() async {
    if (!await _confirmUnredacted() || !mounted) return;
    final tasks = [for (final index in _changedImages) _taskFor(index)];
    if (tasks.any((task) => task.mosaic != null)) unawaited(_rememberStyle());
    final submit = widget.onSubmitBatch!;
    Navigator.of(context).pop();
    submit(tasks);
  }

  /// 打码最怕漏掉一张：只给部分图片画了区域时先说清楚其余图片会怎样。
  Future<bool> _confirmUnredacted() async {
    final state = _session.state;
    final indexes = Iterable<int>.generate(_sources.length);
    final untouched = indexes.where((index) => !state.redactsImage(index));
    if (untouched.isEmpty || untouched.length == _sources.length) return true;
    final skipped = untouched
        .where((index) => !state.watermarksImage(index))
        .length;
    final watermarked = untouched.length - skipped;
    final l10n = context.l10n;
    return ThemedConfirmDialog.show(
      context: context,
      title: l10n.derivative_unredactedTitle(untouched.length),
      content: [
        if (watermarked > 0) l10n.derivative_unredactedWatermarked(watermarked),
        if (skipped > 0) l10n.derivative_unredactedSkipped(skipped),
      ].join('\n'),
      confirmText: l10n.derivative_saveAnyway,
      type: ThemedConfirmDialogType.warning,
      icon: Icons.grid_off_outlined,
    );
  }

  /// 一次误触会丢掉多张图上画好的区域，离开前先问一声。
  Future<void> _confirmLeave() async {
    final l10n = context.l10n;
    final leaves = await ThemedConfirmDialog.show(
      context: context,
      title: l10n.editor_confirmExitTitle,
      content: l10n.editor_confirmExitContent,
      confirmText: l10n.editor_exit,
      type: ThemedConfirmDialogType.warning,
    );
    if (leaves && mounted) Navigator.of(context).pop();
  }

  Future<void> _saveSingle() async {
    final bytes = _images.bytes!;
    final task = _taskFor(0);
    final run = DerivativeCopySaveRun(
      saver: ref.read(derivativeCopySaverProvider),
      notices: DerivativeCopySaveNotices.capture(context),
    );
    setState(() => _saveRun = run);
    final outcome = await run.save(
      render: (cancellationToken) => widget.renderCopy(
        task.requestFor(bytes),
        cancellationToken: cancellationToken,
      ),
      sourceBytes: bytes,
      originalPath: task.source.originalPath,
    );
    if (outcome case DerivativeCopyFailed(:final error, :final stackTrace)) {
      AppLogger.e(
        'Failed to create derivative copy',
        error,
        stackTrace,
        _logTag,
      );
    }
    if (outcome is DerivativeCopySaved && task.mosaic != null) {
      unawaited(_rememberStyle());
    }
    if (run.isClosed || !mounted) return;
    setState(() => _saveRun = null);
    switch (outcome) {
      case DerivativeCopySaved(:final copy, :final outputPath):
        await showDialog<void>(
          context: context,
          builder: (_) =>
              DerivativeCopySavedDialog(copy: copy, outputPath: outputPath),
        );
        if (mounted) Navigator.of(context).pop(outputPath);
      case DerivativeCopyCancelled():
        return;
      case DerivativeCopyFailed(:final error):
        AppToast.error(context, '${context.l10n.derivative_failed}\n$error');
    }
  }

  Future<void> _rememberStyle() async {
    final style = _session.state.mosaic;
    if (!style.rememberLastStyle) return;
    try {
      // 批量时遮里还是遮外逐张不同，恰好停在哪张不该决定以后的默认值
      await _mosaicSettings.rememberStyle(style, keepsMask: _isBatch);
    } on Object catch (error, stackTrace) {
      AppLogger.e(
        'Copy saved but its redaction style was not remembered',
        error,
        stackTrace,
        _logTag,
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (context, _) => PopScope(
      canPop: !_isBatch || !(_session.canUndo || _logo.hasUnsavedPick),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _saveRun?.close();
        } else {
          unawaited(_confirmLeave());
        }
      },
      child: DerivativeEditorLayout(
        title: widget.defaultsOnly
            ? context.l10n.derivative_defaultsTitle
            : context.l10n.derivative_editorTitle,
        subtitle: _isBatch
            ? '${context.l10n.derivative_imagePosition(_loadedIndex + 1, _sources.length)} · '
                  '${_sources[_loadedIndex].fileName}'
            : null,
        locked: _saving,
        preview: KeyedSubtree(key: _previewKey, child: _buildPreview()),
        panel: KeyedSubtree(key: _panelKey, child: _buildPanel()),
        actions: _buildActions(),
      ),
    ),
  );

  Widget _buildPreview() => DerivativeEditorPreview(
    session: _session,
    images: _images,
    sources: _sources,
    logo: _logo.image,
    decision: _autoDecision,
    aspectRatio: _images.source == null ? 1 : _previewAspect,
    layoutKind: _layoutKind,
    focusNode: _canvasFocus,
    onRetryLoad: _loadCurrent,
    onChooseSource: widget.onChooseSource == null || _isBatch
        ? null
        : _chooseSource,
  );

  Widget _buildPanel() => DerivativeEditorPanel(
    session: _session,
    defaultsOnly: widget.defaultsOnly,
    layoutKind: _layoutKind,
    logoAvailable: _logo.image != null,
    onChooseLogo: _chooseLogo,
    autoPlacementStatus: _autoPlacementStatus(_autoDecision),
    onLayoutKindChanged: widget.defaultsOnly
        ? (kind) => setState(() => _sampleKind = kind)
        : null,
  );

  Widget _buildActions() {
    // 批量时单张读不出来不该拦住其余图片，失败的在任务结果里列出
    final ready = !_saving && (_isBatch || _images.isReady);
    VoidCallback? when(bool enabled, VoidCallback action) =>
        ready && enabled ? action : null;
    return DerivativeEditorActionsBar(
      onUndo: when(_session.canUndo, _session.undo),
      onRedo: when(_session.canRedo, _session.redo),
      onReset: when(true, _reset),
      onSaveDefaults: when(true, _saveDefaults),
      onSaveCopies: when(true, _saveCopies),
      defaultsOnly: widget.defaultsOnly,
      copyCount: math.max(1, _changedImages.length),
      saving: _saving,
    );
  }
}
