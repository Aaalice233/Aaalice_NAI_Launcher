import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';

/// 编辑器底部操作栏；回调为空即不可用。
class DerivativeEditorActionsBar extends StatelessWidget {
  const DerivativeEditorActionsBar({
    super.key,
    required this.onUndo,
    required this.onRedo,
    required this.onReset,
    required this.onSaveDefaults,
    required this.onSaveCopies,
    required this.defaultsOnly,
    required this.copyCount,
    required this.saving,
  });

  final VoidCallback? onUndo;
  final VoidCallback? onRedo;
  final VoidCallback? onReset;
  final VoidCallback? onSaveDefaults;
  final VoidCallback? onSaveCopies;

  /// 只编辑默认样式，没有可保存的副本。
  final bool defaultsOnly;
  final int copyCount;
  final bool saving;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Theme.of(context).colorScheme.surfaceContainerLow,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 650 ||
            MediaQuery.textScalerOf(context).scale(14) > 21;
        final l10n = context.l10n;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          child: Wrap(
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 4,
            children: [
              IconButton(
                tooltip: l10n.common_undo,
                onPressed: onUndo,
                icon: const Icon(Icons.undo),
              ),
              IconButton(
                tooltip: l10n.common_redo,
                onPressed: onRedo,
                icon: const Icon(Icons.redo),
              ),
              IconButton(
                tooltip: l10n.common_reset,
                onPressed: onReset,
                icon: const Icon(Icons.restart_alt),
              ),
              _buildSaveDefaults(context, compact: compact),
              if (!defaultsOnly) ...[
                const SizedBox(width: 8),
                _buildSaveCopies(context, compact: compact),
              ],
            ],
          ),
        );
      },
    ),
  );

  Widget _buildSaveDefaults(BuildContext context, {required bool compact}) {
    final label = context.l10n.derivative_saveDefaults;
    const icon = Icon(Icons.bookmark_add_outlined);
    if (defaultsOnly) {
      return FilledButton.icon(
        onPressed: onSaveDefaults,
        icon: icon,
        label: Text(label),
      );
    }
    return compact
        ? IconButton(tooltip: label, onPressed: onSaveDefaults, icon: icon)
        : TextButton.icon(
            onPressed: onSaveDefaults,
            icon: icon,
            label: Text(label),
          );
  }

  Widget _buildSaveCopies(BuildContext context, {required bool compact}) {
    final l10n = context.l10n;
    final isBatch = copyCount > 1;
    return FilledButton.icon(
      onPressed: onSaveCopies,
      icon: saving
          ? SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: MediaQuery.disableAnimationsOf(context) ? 0.72 : null,
              ),
            )
          : const Icon(Icons.save_alt),
      // 手机上全部按钮要能排进一行，把高度留给画布
      label: Text(switch ((compact, isBatch)) {
        (true, true) => '${l10n.common_save} ($copyCount)',
        (true, false) => l10n.common_save,
        (false, _) when saving => l10n.derivative_saving,
        (false, true) => l10n.derivative_saveCopies(copyCount),
        (false, false) => l10n.derivative_saveCopy,
      }),
    );
  }
}
