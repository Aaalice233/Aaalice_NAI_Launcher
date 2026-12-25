import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

import '../../../../../core/utils/localization_extension.dart';
import '../../../../adaptive/interaction_policy.dart';
import '../../../../widgets/common/image_card_action.dart';
import '../../../../widgets/common/image_card_action_dispatch.dart';
import '../../../../widgets/common/image_card_batch_scope.dart';
import '../../../../widgets/common/image_card_context_menu.dart';

class HistoryPanelBottomActions extends StatelessWidget {
  const HistoryPanelBottomActions({super.key});

  // 历史栏最窄时一行两个按钮仍放得下完整文字，再多就换行。
  static const _batchButtonsPerRow = 2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final batch = ImageCardBatchScope.maybeOf(context)!;
    final extent = context.interactionPolicy.minimumControlExtent;
    final height = extent < 44 ? 44.0 : extent;
    final count = batch.targetIds.length;
    final processing = batch.actions
        .where((action) => action.id.isImageProcessing)
        .toList();
    final rows = [
      ...batch.actions
          .where((action) => !action.isDanger && !processing.contains(action))
          .toList()
          .slices(_batchButtonsPerRow),
      if (processing.length == 1) processing,
    ];
    final dangerous = batch.actions.where((action) => action.isDanger).toList();

    Widget buildRow(List<ImageCardAction> actions) => Row(
      spacing: 8,
      children: [
        for (final action in actions)
          Expanded(child: _buildBatchButton(context, action, count, height)),
      ],
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          top: BorderSide(color: theme.dividerColor.withValues(alpha: 0.3)),
        ),
      ),
      // 危险动作单独占一行：与主要动作隔开，窄面板里也不挤压文字按钮。
      child: SingleChildScrollView(
        primary: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            for (final row in rows) buildRow(row),
            if (processing.length > 1)
              _ProcessingMenuButton(
                actions: processing,
                count: count,
                height: height,
              ),
            if (dangerous.isNotEmpty) buildRow(dangerous),
          ],
        ),
      ),
    );
  }

  Widget _buildBatchButton(
    BuildContext context,
    ImageCardAction action,
    int count,
    double height,
  ) {
    final onPressed = action.canInvoke
        ? () => unawaited(dispatchImageCardAction(context, action))
        : null;
    final key = ValueKey('history-batch-action-${action.id.name}');
    final label = Text(
      '${action.label} ($count)',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
    final icon = Icon(action.icon, size: 20);
    return action.isPrimary
        ? FilledButton.icon(
            key: key,
            onPressed: onPressed,
            icon: icon,
            label: label,
            style: FilledButton.styleFrom(minimumSize: Size(0, height)),
          )
        : OutlinedButton.icon(
            key: key,
            onPressed: onPressed,
            icon: icon,
            label: label,
            style: OutlinedButton.styleFrom(
              minimumSize: Size(0, height),
              foregroundColor: action.isDanger
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
          );
  }
}

/// 放大、增强、水印与打码收在一个按钮里，窄面板不会被一排处理按钮占满。
class _ProcessingMenuButton extends StatelessWidget {
  const _ProcessingMenuButton({
    required this.actions,
    required this.count,
    required this.height,
  });

  static const _menuGap = 8.0;

  final List<ImageCardAction> actions;
  final int count;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      key: const ValueKey('history-batch-processing'),
      onPressed: actions.any((action) => action.canInvoke)
          ? () => unawaited(_openMenu(context))
          : null,
      icon: const Icon(Icons.auto_fix_high_outlined, size: 20),
      label: Text(
        '${context.l10n.imageBatch_toolsMenu} ($count)',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      style: OutlinedButton.styleFrom(minimumSize: Size(0, height)),
    ),
  );

  // 按钮贴着窗口底边，菜单要从它上方展开；标题也占一行
  Future<void> _openMenu(BuildContext context) {
    final button = context.findRenderObject()! as RenderBox;
    final menuHeight =
        (actions.length + 1) * context.interactionPolicy.minimumControlExtent +
        _menuGap;
    return ImageCardContextMenu.show(
      context: context,
      position: button.localToGlobal(Offset(0, -menuHeight)),
      actions: actions,
      title: context.l10n.imageBatch_toolsMenu,
    );
  }
}
