import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/editor_state.dart';
import '../layers/layer_role.dart';

/// 同组内同族的工具在工具栏里收进一个按钮
enum EditorToolFamily {
  /// 点一下作用于一片连续区域
  region,

  /// 局部修饰图片
  retouch,

  selection,
}

/// 工具基类
/// 所有编辑器工具的抽象基类
abstract class EditorTool {
  /// 工具唯一标识
  String get id;

  /// 工具名称
  String get name;

  /// 工具图标
  IconData get icon;

  /// 工具提示
  String get tooltip => name;

  /// 快捷键
  LogicalKeyboardKey? get shortcutKey => null;

  /// 是否是选区工具
  bool get isSelectionTool => false;

  /// 是否是绘画工具
  bool get isPaintTool => false;

  /// 工具是否自行处理 Alt 键（跳过临时拾色器切换）
  bool get handlesAltKey => false;

  /// 当前编辑会话能否使用此工具，与当前图层无关
  bool isEnabledInSession(EditorState state) => true;

  /// 能否作用于该角色的图层
  bool supportsRole(LayerRole role) => true;

  /// 行为随图层角色改变：重绘会话里蒙版与图片各有一个入口，点入口会切到对应图层
  bool get followsLayerRole => false;

  /// 为空时单独占一个按钮
  EditorToolFamily? get family => null;

  /// 不改图层、只服务于重绘的工具；重绘会话里归入重绘组而不是通用组
  bool get belongsToInpaintGroup => false;

  /// 会话与当前图层都允许时才可用；不可用时不响应快捷键
  bool isAvailableIn(EditorState state) =>
      isEnabledInSession(state) && supportsRole(state.activeLayerRole);

  /// 指针按下
  void onPointerDown(PointerDownEvent event, EditorState state);

  /// 指针移动
  void onPointerMove(PointerMoveEvent event, EditorState state);

  /// 指针抬起
  void onPointerUp(PointerUpEvent event, EditorState state);

  /// 指针悬停（用于拾色器等需要实时预览的工具）
  void onPointerHover(PointerHoverEvent event, EditorState state) {}

  /// 指针取消
  void onPointerCancel(EditorState state) {
    state.cancelStroke();
  }

  /// 单指操作途中第二指落下，单指交给双指手势；默认与取消相同
  void onPointerHandoffToMultiTouch(EditorState state) =>
      onPointerCancel(state);

  /// 快速停用（同步，无异步操作）
  /// 仅清理内存中的临时状态，不触发任何异步操作
  /// 用于实现即时工具切换
  void onDeactivateFast(EditorState state) {}

  void dispose() {}

  /// 方向键微移；返回 true 表示工具已处理
  bool onArrowNudge(EditorState state, Offset delta) => false;

  /// Enter 确认工具的待定操作；返回 true 表示工具已处理
  bool onConfirm(EditorState state) => false;

  /// Delete / Backspace；返回 true 时不清除已有选区的像素。
  bool onDeleteKey(EditorState state) => false;

  /// 按 Esc；返回 true 表示工具已处理
  bool onEscape(EditorState state) => false;

  /// 跨多次手势、尚未完成的操作已走的步数；没有这类操作的工具为空
  ValueListenable<int>? get pendingSteps => null;

  /// 步数大于零时撤销只退一步，不越过它改动之前的内容
  void onUndoStep(EditorState state) {}

  /// 触屏双指落下；返回 true 时本次双指手势交给工具，否则照常平移缩放画布。
  /// [focal] 为文档坐标
  bool onMultiTouchStart(EditorState state, Offset focal) => false;

  /// [scale] 与 [rotation] 都相对手势开始时，[rotation] 已换算成文档坐标中的方向
  void onMultiTouchUpdate(
    EditorState state,
    Offset focal,
    double scale,
    double rotation,
  ) {}

  void onMultiTouchEnd(EditorState state) {}

  /// 延迟激活（在下一帧异步执行）
  /// 用于资源预热、缓存更新等耗时操作
  /// 不会阻塞工具切换
  void onActivateDeferred(EditorState state) {}

  /// 构建设置面板
  Widget buildSettingsPanel(BuildContext context, EditorState state);

  /// 构建光标预览
  /// [screenCursorPosition] 是屏幕坐标系中的光标位置，用于定位覆盖层UI
  Widget? buildCursor(EditorState state, {Offset? screenCursorPosition}) =>
      null;

  /// 获取光标半径（用于画布显示）
  double getCursorRadius(EditorState state) => 10.0;
}

/// 画笔设置
class BrushSettings {
  /// 画笔大小 (1-500)
  final double size;

  /// 不透明度 (0-1)
  final double opacity;

  /// 硬度 (0-1)
  final double hardness;

  /// 画笔间距 (0.01-1)
  final double spacing;

  const BrushSettings({
    this.size = 20.0,
    this.opacity = 1.0,
    this.hardness = 0.8,
    this.spacing = 0.1,
  });

  BrushSettings copyWith({
    double? size,
    double? opacity,
    double? hardness,
    double? spacing,
  }) {
    return BrushSettings(
      size: size ?? this.size,
      opacity: opacity ?? this.opacity,
      hardness: hardness ?? this.hardness,
      spacing: spacing ?? this.spacing,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'size': size,
      'opacity': opacity,
      'hardness': hardness,
      'spacing': spacing,
    };
  }

  factory BrushSettings.fromJson(Map<String, dynamic> json) {
    return BrushSettings(
      size: (json['size'] as num?)?.toDouble() ?? 20.0,
      opacity: (json['opacity'] as num?)?.toDouble() ?? 1.0,
      hardness: (json['hardness'] as num?)?.toDouble() ?? 0.8,
      spacing: (json['spacing'] as num?)?.toDouble() ?? 0.1,
    );
  }
}

/// 选区模式
enum SelectionMode {
  /// 新建（替换现有选区）
  replace,

  /// 添加
  add,

  /// 减去
  subtract,

  /// 交叉
  intersect,
}

/// 选区设置
class SelectionSettings {
  /// 选区模式
  final SelectionMode mode;

  /// 羽化半径
  final double featherRadius;

  /// 是否反转
  final bool invert;

  const SelectionSettings({
    this.mode = SelectionMode.replace,
    this.featherRadius = 0.0,
    this.invert = false,
  });

  SelectionSettings copyWith({
    SelectionMode? mode,
    double? featherRadius,
    bool? invert,
  }) {
    return SelectionSettings(
      mode: mode ?? this.mode,
      featherRadius: featherRadius ?? this.featherRadius,
      invert: invert ?? this.invert,
    );
  }
}
