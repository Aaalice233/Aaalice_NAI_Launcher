import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../core/watermark/watermark_scene.dart';
import '../../widgets/common/horizontal_segmented_control.dart';
import 'derivative_editor_session.dart';
import 'derivative_editor_state.dart';
import 'derivative_panel_controls.dart';
import 'mosaic_tool_cards.dart';
import 'watermark_tool_cards.dart';

/// 编辑器的参数面板：上方切换工具，下方是该工具的分组参数与共用的输出设置。
class DerivativeEditorPanel extends StatelessWidget {
  const DerivativeEditorPanel({
    super.key,
    required this.session,
    required this.defaultsOnly,
    required this.layoutKind,
    required this.logoAvailable,
    required this.onChooseLogo,
    this.autoPlacementStatus,
    this.onLayoutKindChanged,
  });

  final DerivativeEditorSession session;
  final bool defaultsOnly;
  final WatermarkLayoutKind layoutKind;
  final bool logoAvailable;
  final VoidCallback onChooseLogo;
  final String? autoPlacementStatus;

  /// 仅编辑默认样式时提供，用来切换示例图的比例。
  final ValueChanged<WatermarkLayoutKind>? onLayoutKindChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final canvasHint = switch (session.tool) {
      DerivativeEditorTool.mosaic => l10n.mosaic_keyboardHint,
      DerivativeEditorTool.watermark when session.state.showsWatermark =>
        l10n.watermark_dragHint,
      DerivativeEditorTool.watermark => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 正在输入时把高度让给输入框
        if (MediaQuery.viewInsetsOf(context).bottom == 0)
          _ToolSelector(session: session),
        Expanded(
          child: ListView(
            // 两个工具各自记住滚动位置
            key: PageStorageKey(session.tool),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            children: [
              ...switch (session.tool) {
                DerivativeEditorTool.mosaic => _buildMosaicCards(),
                DerivativeEditorTool.watermark => _buildWatermarkCards(),
              },
              _OutputCard(session: session),
              if (canvasHint != null)
                Text(canvasHint, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _buildMosaicCards() {
    final selected = session.state.selectedRegion;
    return [
      MosaicDrawCard(session: session),
      if (selected != null)
        MosaicRegionCard(session: session, region: selected),
      MosaicEffectCard(session: session),
    ];
  }

  List<Widget> _buildWatermarkCards() => [
    if (!defaultsOnly) WatermarkSwitchCard(session: session),
    if (session.state.addsWatermark) ...[
      WatermarkLayerCard(
        session: session,
        logoAvailable: logoAvailable,
        onChooseLogo: onChooseLogo,
      ),
      WatermarkPlacementCard(
        session: session,
        layoutKind: layoutKind,
        autoPlacementStatus: autoPlacementStatus,
        onLayoutKindChanged: onLayoutKindChanged,
      ),
    ],
  ];
}

class _ToolSelector extends StatelessWidget {
  const _ToolSelector({required this.session});

  final DerivativeEditorSession session;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: HorizontalSegmentedControl(
        child: SegmentedButton<DerivativeEditorTool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: DerivativeEditorTool.mosaic,
              icon: const Icon(Icons.grid_on_rounded),
              label: Text(l10n.derivative_toolMosaic),
            ),
            ButtonSegment(
              value: DerivativeEditorTool.watermark,
              icon: const Icon(Icons.branding_watermark_outlined),
              label: Text(l10n.derivative_toolWatermark),
            ),
          ],
          selected: {session.tool},
          onSelectionChanged: (value) => session.selectTool(value.first),
        ),
      ),
    );
  }
}

class _OutputCard extends StatelessWidget {
  const _OutputCard({required this.session});

  final DerivativeEditorSession session;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DerivativePanelCard(
      title: l10n.derivative_output,
      icon: Icons.save_alt,
      children: [
        DerivativePanelSwitch(
          title: l10n.derivative_preserveMetadata,
          subtitle: Text(l10n.derivative_preserveMetadataHint),
          value: session.state.preservesMetadata,
          onChanged: session.setPreservesMetadata,
        ),
      ],
    );
  }
}
