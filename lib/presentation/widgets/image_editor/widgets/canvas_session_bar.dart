import 'package:flutter/material.dart';

import '../../../themes/core/layered_surface_style.dart';

/// 浮在画布底部的操作条：进行中的变换、描边不依赖键盘也能结束
class CanvasSessionBar extends StatelessWidget {
  const CanvasSessionBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: overlaySurfaceColor(colorScheme),
      elevation: 4,
      shadowColor: colorScheme.shadow.withValues(alpha: 0.22),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: children,
        ),
      ),
    );
  }
}
