import 'package:flutter/material.dart';

import '../../../../core/utils/localization_extension.dart';
import '../../../adaptive/interaction_policy.dart';
import '../core/editor_state.dart';
import '../tools/selection/magnetic_lasso_selection_tool.dart';
import '../tools/tool_base.dart';
import 'canvas_session_bar.dart';

/// 磁性套索的触屏操作：描边途中对应键盘的 Esc、Backspace 与 Enter，闭合后接着填入蒙版
class MagneticLassoSessionBar extends StatelessWidget {
  const MagneticLassoSessionBar({super.key, required this.state});

  final EditorState state;

  @override
  Widget build(BuildContext context) {
    // 鼠标移向按钮的途中会继续落锚，只用鼠标时不提供这些按钮
    if (!context.interactionPolicy.shouldExposeTouchAlternatives) {
      return const SizedBox.shrink();
    }
    return ValueListenableBuilder<EditorTool?>(
      valueListenable: state.toolChangeNotifier,
      builder: (context, tool, _) {
        if (tool is! MagneticLassoSelectionTool) return const SizedBox.shrink();
        return ListenableBuilder(
          listenable: Listenable.merge([
            tool.pathListenable,
            state.selectionManager.selectionNotifier,
          ]),
          builder: (context, _) {
            if (tool.anchorCount > 0) return _buildPathBar(context, tool);
            return state.selectionPath != null && state.canFillSelectionIntoMask
                ? _buildFillBar(context)
                : const SizedBox.shrink();
          },
        );
      },
    );
  }

  Widget _buildFillBar(BuildContext context) {
    final l10n = context.l10n;
    final minimumSize = _minimumSizeOf(context);
    return CanvasSessionBar(
      key: const ValueKey('magnetic-lasso-fill-bar'),
      children: [
        TextButton.icon(
          onPressed: state.clearSelection,
          style: TextButton.styleFrom(minimumSize: minimumSize),
          icon: const Icon(Icons.deselect, size: 18),
          label: Text(l10n.selection_clear_selection),
        ),
        FilledButton.icon(
          onPressed: state.fillSelectionIntoMask,
          style: FilledButton.styleFrom(minimumSize: minimumSize),
          icon: const Icon(Icons.format_color_fill, size: 18),
          label: Text(l10n.selection_fillIntoMask),
        ),
      ],
    );
  }

  Widget _buildPathBar(BuildContext context, MagneticLassoSelectionTool tool) {
    final l10n = context.l10n;
    final minimumSize = _minimumSizeOf(context);
    final preparing = tool.isPreparingEdges;
    return CanvasSessionBar(
      key: const ValueKey('magnetic-lasso-session-bar'),
      children: [
        TextButton.icon(
          onPressed: () => tool.onEscape(state),
          style: TextButton.styleFrom(minimumSize: minimumSize),
          icon: const Icon(Icons.close, size: 18),
          label: Text(l10n.common_cancel),
        ),
        TextButton.icon(
          onPressed: () => tool.onDeleteKey(state),
          style: TextButton.styleFrom(minimumSize: minimumSize),
          icon: const Icon(Icons.backspace_outlined, size: 18),
          label: Text(l10n.editor_magneticLassoRemoveAnchor),
        ),
        FilledButton.icon(
          onPressed: tool.canClose && !preparing
              ? () => tool.onConfirm(state)
              : null,
          style: FilledButton.styleFrom(minimumSize: minimumSize),
          icon: preparing
              ? const _PreparingIndicator()
              : const Icon(Icons.check, size: 18),
          label: Text(l10n.editor_magneticLassoClose),
        ),
      ],
    );
  }

  Size _minimumSizeOf(BuildContext context) =>
      Size.square(context.interactionPolicy.minimumControlExtent);
}

class _PreparingIndicator extends StatelessWidget {
  const _PreparingIndicator();

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 18,
    child: CircularProgressIndicator(
      strokeWidth: 2,
      value: MediaQuery.disableAnimationsOf(context) ? 0.75 : null,
      semanticsLabel: context.l10n.editor_magneticLassoPreparing,
    ),
  );
}
