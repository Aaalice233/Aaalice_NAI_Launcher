import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/shortcuts/default_shortcuts.dart';
import '../../../core/utils/app_logger.dart';
import '../../../core/windowing/workspace_side_panel_contract.dart';
import '../../agent_chat/providers/agent_chat_dock_provider.dart';
import '../../providers/layout_state_provider.dart';
import '../../providers/prompt_maximize_provider.dart';
import '../../widgets/common/owned_scroll_controller.dart';
import '../../widgets/shortcuts/shortcut_aware_widget.dart';
import 'handlers/generation_shortcut_bindings.dart';
import 'widgets/resize_handle.dart';
import 'widgets/left_panel.dart';
import 'widgets/fixed_tags_sidebar_slot.dart';
import 'widgets/generation_workspace_row.dart';
import 'widgets/main_workspace.dart';
import 'widgets/prompt_input_controller.dart';
import 'widgets/right_panel.dart';

/// 桌面端三栏布局
class DesktopGenerationLayout extends ConsumerStatefulWidget {
  const DesktopGenerationLayout({
    super.key,
    required this.historyViewport,
    required this.promptInputController,
    required this.promptInputKey,
  });

  final OwnedViewportOffset historyViewport;
  final PromptInputController promptInputController;
  final GlobalKey promptInputKey;

  @override
  ConsumerState<DesktopGenerationLayout> createState() =>
      _DesktopGenerationLayoutState();
}

class _DesktopGenerationLayoutState
    extends ConsumerState<DesktopGenerationLayout> {
  // 面板宽度常量
  static const double _leftPanelMinWidth = 250;
  static const double _leftPanelMaxWidth = 450;
  static const double _rightPanelMinWidth = 200;

  // 拖拽状态（拖拽时禁用动画以避免粘滞感）
  bool _isResizingLeft = false;
  bool _isResizingRight = false;

  // 回调只在触发时取当前状态，快捷键表因此可以建一次复用，不随生成帧重建。
  late final Map<String, VoidCallback> _shortcuts =
      buildGenerationWorkspaceShortcuts(
        context: context,
        ref: ref,
        // 桌面端切换提示词区域最大化状态
        onTogglePromptMode: () =>
            ref.read(promptMaximizeNotifierProvider.notifier).toggle(),
      );

  /// 切换提示词区域最大化状态
  void _togglePromptMaximize() {
    final newValue = !ref.read(promptMaximizeNotifierProvider);
    ref.read(promptMaximizeNotifierProvider.notifier).setMaximized(newValue);
    AppLogger.d('Prompt area maximize toggled', 'DesktopLayout');
  }

  @override
  Widget build(BuildContext context) {
    // 从 Provider 读取布局状态
    final layoutState = ref.watch(layoutStateNotifierProvider);

    final leftWidth = layoutState.leftPanelExpanded
        ? layoutState.leftPanelWidth
        : 40.0;
    final handleExtent = ResizeHandle.extentOf(context);
    final fixedTagsWidth = layoutState.fixedTagsSidebarExpanded
        ? layoutState.fixedTagsSidebarWidth + handleExtent
        : 0.0;
    final occupiedLeadingWidth =
        leftWidth + (layoutState.leftPanelExpanded ? handleExtent : 0.0);
    final sideBySideChatWidth = ref.watch(
      agentChatDockProvider.select((dock) => dock.sideBySideChatWidthDemand),
    );

    return GenerationWorkspaceRow(
      occupiedLeadingWidth: occupiedLeadingWidth,
      overlayableLeading: const FixedTagsSidebarSlot(),
      overlayableLeadingWidth: fixedTagsWidth,
      leading: [
        LeftPanel(isResizing: _isResizingLeft),
        if (layoutState.leftPanelExpanded)
          ResizeHandle(
            onDragStart: () => setState(() => _isResizingLeft = true),
            onDragEnd: () => setState(() => _isResizingLeft = false),
            onDrag: (dx) {
              final currentWidth = ref
                  .read(layoutStateNotifierProvider)
                  .leftPanelWidth;
              final newWidth = (currentWidth + dx).clamp(
                _leftPanelMinWidth,
                _leftPanelMaxWidth,
              );
              ref
                  .read(layoutStateNotifierProvider.notifier)
                  .setLeftPanelWidth(newWidth);
            },
          ),
      ],
      main: PageShortcuts(
        contextType: ShortcutContext.generation,
        shortcuts: _shortcuts,
        child: MainWorkspace(
          onToggleMaximize: _togglePromptMaximize,
          promptInputController: widget.promptInputController,
          promptInputKey: widget.promptInputKey,
        ),
      ),
      rightPanelExpanded: layoutState.rightPanelExpanded,
      preferredRightPanelWidth: layoutState.rightPanelWidth,
      sideBySideChatWidth: sideBySideChatWidth,
      rightHandle: ResizeHandle(
        onDragStart: () => setState(() => _isResizingRight = true),
        onDragEnd: () => setState(() => _isResizingRight = false),
        onDrag: (dx) {
          final currentWidth = ref
              .read(layoutStateNotifierProvider)
              .rightPanelWidth;
          final newWidth = (currentWidth - dx).clamp(
            _rightPanelMinWidth,
            WorkspaceSidePanelContract.maximumWidth,
          );
          ref
              .read(layoutStateNotifierProvider.notifier)
              .setRightPanelWidth(newWidth);
        },
      ),
      rightPanelBuilder: (allocation) => RightPanel(
        isResizing: _isResizingRight,
        allocation: allocation,
        historyViewport: widget.historyViewport,
      ),
    );
  }
}
