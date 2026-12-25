import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../themes/core/layered_surface_style.dart';

/// 编辑器外框：标题、预览与参数面板的自适应分栏、底部操作栏。
class DerivativeEditorLayout extends StatelessWidget {
  const DerivativeEditorLayout({
    super.key,
    required this.title,
    required this.preview,
    required this.panel,
    required this.actions,
    this.subtitle,
    this.locked = false,
  });

  static const double _sidePanelBreakpoint = 880;
  static const double _shortSidePanelBreakpoint = 560;
  static const double _sidePanelWidth = 410;

  final String title;
  final String? subtitle;

  /// 正在保存：冻结编辑，标题栏的关闭仍可用。
  final bool locked;
  final Widget preview;
  final Widget panel;
  final Widget actions;

  @override
  Widget build(BuildContext context) {
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Material(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 软键盘弹出时把高度让给输入框与预览
            if (!keyboardVisible) _Header(title: title, subtitle: subtitle),
            Expanded(
              child: ExcludeFocus(
                excluding: locked,
                child: AbsorbPointer(absorbing: locked, child: _buildBody()),
              ),
            ),
            actions,
          ],
        ),
      ),
    );
  }

  Widget _buildBody() => LayoutBuilder(
    builder: (context, constraints) {
      final Size(:width, :height) = constraints.biggest;
      // 横屏手机上下分栏两边都太矮，改为左右分栏
      final isShort =
          width >= _shortSidePanelBreakpoint && width > height * 1.4;
      if (width >= _sidePanelBreakpoint || isShort) {
        return Row(
          children: [
            Expanded(child: preview),
            SizedBox(
              width: math.min(_sidePanelWidth, width * 0.5),
              child: panel,
            ),
          ],
        );
      }
      return Column(
        children: [
          Expanded(child: preview),
          SizedBox(height: math.min(390, height * 0.48), child: panel),
        ],
      );
    },
  );
}

class _Header extends StatelessWidget {
  const _Header({required this.title, required this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ColoredBox(
      color: sectionSurfaceColor(theme.colorScheme),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 大字号下整行缩到放得下，不让标题换行吃掉画布高度
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(title, style: theme.textTheme.titleLarge),
                  ),
                  if (subtitle case final subtitle?)
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: context.l10n.common_close,
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      ),
    );
  }
}
