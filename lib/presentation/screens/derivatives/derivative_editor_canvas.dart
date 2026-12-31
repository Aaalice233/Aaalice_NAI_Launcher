import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../core/watermark/watermark_scene.dart';
import 'derivative_canvas_painter.dart';
import 'derivative_editor_session.dart';
import 'derivative_editor_state.dart';
import 'mosaic_canvas_gestures.dart';

/// 预览画布及其指针、键盘与读屏操作；当前工具决定拖动改的是打码区域还是水印位置。
class DerivativeEditorCanvas extends StatefulWidget {
  const DerivativeEditorCanvas({
    super.key,
    required this.session,
    required this.source,
    required this.processed,
    required this.logo,
    required this.decision,
    required this.aspectRatio,
    required this.layoutKind,
    required this.focusNode,
  });

  final DerivativeEditorSession session;
  final ui.Image source;
  final ui.Image? processed;
  final ui.Image? logo;
  final WatermarkAutoDecision decision;

  /// 编辑默认样式时会把示例图拉伸到所选比例。
  final double aspectRatio;
  final WatermarkLayoutKind layoutKind;

  /// 由页面持有：断点切换会把画布挂到别的父节点下，焦点不能跟着重建丢失。
  final FocusNode focusNode;

  @override
  State<DerivativeEditorCanvas> createState() => _DerivativeEditorCanvasState();
}

class _DerivativeEditorCanvasState extends State<DerivativeEditorCanvas> {
  static const double _semanticsStep = 0.01;
  static const double _keyStep = 0.002;
  static const double _shiftKeyStep = 0.01;

  late MosaicCanvasGestures _gestures = MosaicCanvasGestures(widget.session);
  late DerivativeEditorTool _tool = widget.session.tool;
  late int _imageIndex = widget.session.state.imageIndex;

  /// 拖动中的水印位置；没有在拖时为空。
  Offset? _watermarkOffset;

  DerivativeEditorSession get _session => widget.session;

  @override
  void didUpdateWidget(DerivativeEditorCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session != _session) {
      _gestures.dispose();
      _gestures = MosaicCanvasGestures(_session);
    } else if (_tool != _session.tool ||
        _imageIndex != _session.state.imageIndex) {
      // 拖动途中换了工具或图片，剩下的指针移动不能落到新目标上
      _gestures.cancel();
      _watermarkOffset = null;
    }
    _tool = _session.tool;
    _imageIndex = _session.state.imageIndex;
  }

  @override
  void dispose() {
    _gestures.dispose();
    super.dispose();
  }

  void _nudge(Offset delta) {
    switch (_session.tool) {
      case DerivativeEditorTool.mosaic:
        _session.nudgeSelectedRegion(delta);
      case DerivativeEditorTool.watermark:
        if (!_session.state.showsWatermark) return;
        _session.moveWatermark(
          widget.layoutKind,
          _session.watermarkOffset(widget.layoutKind) +
              widget.decision.mirror.delta(delta),
          snaps: false,
        );
    }
  }

  void _nudgeOnce(Offset delta) {
    _session.beginDrag();
    _nudge(delta);
  }

  void _startWatermarkDrag() {
    _session.beginDrag();
    _watermarkOffset = _session.watermarkOffset(widget.layoutKind);
  }

  void _dragWatermark(DragUpdateDetails details, Rect imageRect) {
    final from = _watermarkOffset;
    if (from == null || !_session.state.showsWatermark) return;
    // 画面上看到的是镜像后的位置，位移换回布局坐标再累计
    final offset = _watermarkOffset =
        from +
        widget.decision.mirror.delta(details.delta / imageRect.shortestSide);
    _session.moveWatermark(widget.layoutKind, offset, snaps: true);
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final command = keyboard.isControlPressed || keyboard.isMetaPressed;
    final handled = command
        ? _handleCommand(event.logicalKey, shift: keyboard.isShiftPressed)
        : _handlePlainKey(event, shift: keyboard.isShiftPressed);
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool _handleCommand(LogicalKeyboardKey key, {required bool shift}) {
    switch (key) {
      case LogicalKeyboardKey.keyZ:
        shift ? _session.redo() : _session.undo();
      case LogicalKeyboardKey.keyY:
        _session.redo();
      case LogicalKeyboardKey.keyD
          when _session.tool == DerivativeEditorTool.mosaic:
        _session.duplicateSelectedRegion();
      default:
        return false;
    }
    return true;
  }

  bool _handlePlainKey(KeyEvent event, {required bool shift}) {
    final index = _session.state.imageIndex;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.pageUp:
        _session.showImage(index - 1);
        return true;
      case LogicalKeyboardKey.pageDown:
        _session.showImage(index + 1);
        return true;
      case LogicalKeyboardKey.delete || LogicalKeyboardKey.backspace
          when _session.tool == DerivativeEditorTool.mosaic:
        _session.deleteSelectedRegion();
        return true;
    }
    final step = shift ? _shiftKeyStep : _keyStep;
    final delta = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => Offset(-step, 0),
      LogicalKeyboardKey.arrowRight => Offset(step, 0),
      LogicalKeyboardKey.arrowUp => Offset(0, -step),
      LogicalKeyboardKey.arrowDown => Offset(0, step),
      _ => null,
    };
    if (delta == null) return false;
    // 按住不放只记一条撤销
    event is KeyDownEvent ? _nudgeOnce(delta) : _nudge(delta);
    return true;
  }

  Rect _imageRectIn(Size viewport) => Alignment.center.inscribe(
    applyBoxFit(
      BoxFit.contain,
      Size(widget.aspectRatio, 1),
      viewport,
    ).destination,
    Offset.zero & viewport,
  );

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: widget.focusNode,
    autofocus: true,
    onKeyEvent: _handleKey,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final imageRect = _imageRectIn(
          Size(
            math.max(1, constraints.maxWidth),
            math.max(1, constraints.maxHeight),
          ),
        );
        return _buildSemantics(
          context,
          child: _buildGestures(imageRect, child: _buildPaint(imageRect)),
        );
      },
    ),
  );

  Widget _buildSemantics(BuildContext context, {required Widget child}) {
    final l10n = context.l10n;
    return Semantics(
      label: switch (_session.tool) {
        DerivativeEditorTool.mosaic =>
          '${l10n.derivative_toolMosaic}. ${l10n.mosaic_canvasHint}',
        DerivativeEditorTool.watermark =>
          '${switch (_session.layer) {
            WatermarkEditableLayer.text => l10n.watermark_textLayer,
            WatermarkEditableLayer.logo => l10n.watermark_logoLayer,
          }}. ${l10n.watermark_dragHint}',
      },
      customSemanticsActions: {
        for (final (label, direction) in [
          (l10n.derivative_moveLeft, const Offset(-_semanticsStep, 0)),
          (l10n.derivative_moveRight, const Offset(_semanticsStep, 0)),
          (l10n.derivative_moveUp, const Offset(0, -_semanticsStep)),
          (l10n.derivative_moveDown, const Offset(0, _semanticsStep)),
        ])
          CustomSemanticsAction(label: label): () => _nudgeOnce(direction),
      },
      child: child,
    );
  }

  Widget _buildGestures(Rect imageRect, {required Widget child}) {
    final editsMosaic = _session.tool == DerivativeEditorTool.mosaic;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      // 触屏要移动一段才识别为拖动；从按下处算起，形状与水印才跟得上手指
      dragStartBehavior: DragStartBehavior.down,
      onTapDown: (_) => widget.focusNode.requestFocus(),
      onTapUp: editsMosaic
          ? (details) => _gestures.tap(details.localPosition, imageRect)
          : null,
      onPanStart: (details) {
        widget.focusNode.requestFocus();
        editsMosaic
            ? _gestures.start(details.localPosition, imageRect)
            : _startWatermarkDrag();
      },
      onPanUpdate: (details) => editsMosaic
          ? _gestures.update(details.localPosition, imageRect)
          : _dragWatermark(details, imageRect),
      onPanEnd: editsMosaic ? (_) => _gestures.end() : null,
      onPanCancel: editsMosaic ? _gestures.cancel : null,
      child: child,
    );
  }

  Widget _buildPaint(Rect imageRect) {
    final colors = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: DerivativeCanvasPainter(
        source: widget.source,
        processed: widget.processed,
        logo: widget.logo,
        state: _session.state,
        decision: widget.decision,
        tool: _session.tool,
        layer: _session.layer,
        gestures: _gestures,
        imageRect: imageRect,
        selectionColor: colors.primary,
        backgroundColor: colors.surfaceContainerLowest,
      ),
      child: const SizedBox.expand(),
    );
  }
}
