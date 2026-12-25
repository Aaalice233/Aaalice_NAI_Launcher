import 'package:flutter/material.dart';

import '../../../../core/utils/localization_extension.dart';
import '../core/editor_state.dart';
import 'canvas_session_bar.dart';

/// 自由变换进行中时的取消与应用
class TransformSessionBar extends StatelessWidget {
  const TransformSessionBar({super.key, required this.state});

  final EditorState state;

  @override
  Widget build(BuildContext context) {
    final transformer = state.layerTransformer;
    return ListenableBuilder(
      listenable: transformer,
      builder: (context, _) {
        if (!transformer.isActive) return const SizedBox.shrink();
        final l10n = context.l10n;
        return CanvasSessionBar(
          key: const ValueKey('transform-session-bar'),
          children: [
            TextButton.icon(
              onPressed: transformer.isDragging ? null : transformer.cancel,
              icon: const Icon(Icons.close, size: 18),
              label: Text(l10n.editor_transformCancel),
            ),
            FilledButton.icon(
              onPressed: transformer.isDragging ? null : transformer.apply,
              icon: const Icon(Icons.check, size: 18),
              label: Text(l10n.editor_transformApply),
            ),
          ],
        );
      },
    );
  }
}
