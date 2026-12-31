import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../data/models/mosaic/mosaic_settings.dart';
import '../../widgets/common/horizontal_segmented_control.dart';
import '../../widgets/common/labeled_slider_rows.dart';
import 'derivative_editor_session.dart';
import 'derivative_editor_state.dart';
import 'derivative_panel_controls.dart';

const _shapeIcons = {
  MosaicShape.roundedRectangle: Icons.rectangle_outlined,
  MosaicShape.ellipse: Icons.circle_outlined,
  MosaicShape.brush: Icons.brush_outlined,
};

class _MosaicShapeSelector extends StatelessWidget {
  const _MosaicShapeSelector({required this.selected, required this.onChanged});

  final MosaicShape selected;
  final ValueChanged<MosaicShape>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final onChanged = this.onChanged;
    return HorizontalSegmentedControl(
      child: SegmentedButton<MosaicShape>(
        showSelectedIcon: false,
        segments: [
          for (final shape in MosaicShape.values)
            ButtonSegment(
              value: shape,
              icon: Icon(_shapeIcons[shape]),
              label: Text(switch (shape) {
                MosaicShape.roundedRectangle => l10n.mosaic_shapeRectangle,
                MosaicShape.ellipse => l10n.mosaic_shapeEllipse,
                MosaicShape.brush => l10n.mosaic_shapeBrush,
              }),
            ),
        ],
        selected: {selected},
        onSelectionChanged: onChanged == null
            ? null
            : (value) => onChanged(value.first),
      ),
    );
  }
}

/// 新增与挑选打码区域。
class MosaicDrawCard extends StatelessWidget {
  const MosaicDrawCard({super.key, required this.session});

  final DerivativeEditorSession session;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = session.state;
    final hint = Theme.of(context).textTheme.bodySmall;
    return DerivativePanelCard(
      title: l10n.mosaic_drawTool,
      icon: Icons.draw_outlined,
      children: [
        _MosaicShapeSelector(
          selected: state.mosaic.defaultShape,
          onChanged: (shape) => session.editMosaic(
            (settings) => settings.copyWith(defaultShape: shape),
          ),
        ),
        const SizedBox(height: 8),
        if (state.mosaic.defaultShape == MosaicShape.brush)
          LabeledSliderRows(
            sliders: [
              derivativeRatioSlider(
                label: l10n.mosaic_brushSize,
                value: state.mosaic.brushSizeRatio,
                min: 0.01,
                max: 0.16,
                onDragStart: session.beginDrag,
                onChanged: session.changeBrushSize,
              ),
            ],
          ),
        Text(l10n.mosaic_drawHint, style: hint),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: session.addCenteredRegion,
              icon: const Icon(Icons.add_box_outlined),
              label: Text(l10n.mosaic_addRegion),
            ),
            OutlinedButton.icon(
              onPressed: session.addFullImageRegion,
              icon: const Icon(Icons.fullscreen),
              label: Text(l10n.mosaic_fullImage),
            ),
            OutlinedButton.icon(
              onPressed: state.regions.isEmpty ? null : session.clearRegions,
              icon: const Icon(Icons.layers_clear_outlined),
              label: Text(l10n.mosaic_clearAll),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          '${l10n.mosaic_regions} · ${state.regions.length}',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        if (state.regions.isEmpty)
          Text(l10n.mosaic_noRegions, style: hint)
        else
          _buildRegionChips(state),
        DerivativePanelSwitch(
          title: l10n.mosaic_invertMask,
          subtitle: Text(l10n.mosaic_invertMaskHint),
          value: state.mosaic.invertMask,
          onChanged: session.setInvertsMask,
        ),
        if (state.isBatch) ...[
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              // 空着时覆盖过去，等于清掉所有已画好的区域
              onPressed: state.regions.isEmpty
                  ? null
                  : session.applyRegionsToAllImages,
              icon: const Icon(Icons.copy_all_outlined),
              label: Text(l10n.derivative_applyRegionsToAll),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRegionChips(DerivativeEditorState state) => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final (index, region) in state.regions.indexed)
        ChoiceChip(
          selected: region.id == state.selectedRegionId,
          avatar: Icon(_shapeIcons[region.shape], size: 16),
          label: Text('#${index + 1}'),
          onSelected: (_) => session.selectRegion(region.id),
        ),
    ],
  );
}

/// 当前选中的一个区域。
class MosaicRegionCard extends StatelessWidget {
  const MosaicRegionCard({
    super.key,
    required this.session,
    required this.region,
  });

  final DerivativeEditorSession session;
  final MosaicRegion region;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DerivativePanelCard(
      title: l10n.mosaic_selectedRegion,
      icon: Icons.select_all,
      children: [
        DerivativePanelSwitch(
          title: l10n.mosaic_regionEnabled,
          value: region.enabled,
          onChanged: (value) =>
              session.updateRegion(region.copyWith(enabled: value)),
        ),
        DerivativePanelSwitch(
          title: l10n.mosaic_regionLocked,
          value: region.locked,
          onChanged: (value) =>
              session.updateRegion(region.copyWith(locked: value)),
        ),
        const SizedBox(height: 8),
        _MosaicShapeSelector(
          selected: region.shape,
          onChanged: region.locked ? null : session.changeSelectedShape,
        ),
        const SizedBox(height: 8),
        LabeledSliderRows(sliders: _sliders(context)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: session.duplicateSelectedRegion,
              icon: const Icon(Icons.copy_outlined),
              label: Text(l10n.mosaic_duplicate),
            ),
            OutlinedButton.icon(
              onPressed: session.deleteSelectedRegion,
              icon: const Icon(Icons.delete_outline),
              label: Text(l10n.mosaic_delete),
            ),
          ],
        ),
      ],
    );
  }

  List<LabeledSlider> _sliders(BuildContext context) {
    final l10n = context.l10n;
    LabeledSlider slider(
      String label,
      double value, {
      required double min,
      required double max,
      required ValueChanged<double> onChanged,
    }) => derivativeRatioSlider(
      label: label,
      value: value,
      min: min,
      max: max,
      onDragStart: session.beginDrag,
      onChanged: region.locked ? null : onChanged,
    );
    if (region.shape == MosaicShape.brush) {
      return [
        slider(
          l10n.mosaic_brushSize,
          region.brushSizeRatio,
          min: 0.01,
          max: 0.16,
          onChanged: session.resizeSelectedBrush,
        ),
      ];
    }
    void update(MosaicRegion next) =>
        session.updateRegion(next, step: DerivativeEditStep.drag);
    return [
      slider(
        l10n.mosaic_positionX,
        region.left,
        min: 0,
        max: math.max(0.001, 1 - region.width),
        onChanged: (value) => update(region.copyWith(left: value)),
      ),
      slider(
        l10n.mosaic_positionY,
        region.top,
        min: 0,
        max: math.max(0.001, 1 - region.height),
        onChanged: (value) => update(region.copyWith(top: value)),
      ),
      slider(
        l10n.mosaic_width,
        region.width,
        min: 0.02,
        max: math.max(0.02, 1 - region.left),
        onChanged: (value) => update(region.copyWith(width: value)),
      ),
      slider(
        l10n.mosaic_height,
        region.height,
        min: 0.02,
        max: math.max(0.02, 1 - region.top),
        onChanged: (value) => update(region.copyWith(height: value)),
      ),
    ];
  }
}

/// 全部区域共用的打码样式。
class MosaicEffectCard extends StatelessWidget {
  const MosaicEffectCard({super.key, required this.session});

  final DerivativeEditorSession session;

  MosaicSettings get _settings => session.state.mosaic;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = _settings;
    return DerivativePanelCard(
      title: l10n.mosaic_effect,
      icon: Icons.grid_on_rounded,
      children: [
        if (session.state.isBatch) ...[
          Text(
            l10n.derivative_sharedStyleHint,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
        ],
        HorizontalSegmentedControl(
          child: SegmentedButton<MosaicEffect>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: MosaicEffect.pixelate,
                icon: const Icon(Icons.grid_on_rounded),
                label: Text(l10n.mosaic_effectPixelate),
              ),
              ButtonSegment(
                value: MosaicEffect.blur,
                icon: const Icon(Icons.blur_on_outlined),
                label: Text(l10n.mosaic_effectBlur),
              ),
              ButtonSegment(
                value: MosaicEffect.solid,
                icon: const Icon(Icons.crop_square_rounded),
                label: Text(l10n.mosaic_effectSolid),
              ),
            ],
            selected: {settings.effect},
            onSelectionChanged: (value) =>
                _edit((settings) => settings.copyWith(effect: value.first)),
          ),
        ),
        const SizedBox(height: 8),
        if (settings.effect == MosaicEffect.solid)
          DerivativeColorTile(
            title: l10n.mosaic_color,
            color: Color(settings.fillColorArgb),
            onChanged: (color) => _edit(
              (settings) => settings.copyWith(fillColorArgb: color.toARGB32()),
            ),
          ),
        LabeledSliderRows(sliders: _sliders(context)),
        DerivativePanelSwitch(
          title: l10n.mosaic_showLabels,
          value: settings.showRegionLabels,
          onChanged: (value) =>
              _edit((settings) => settings.copyWith(showRegionLabels: value)),
        ),
        DerivativePanelSwitch(
          title: l10n.settings_mosaicRememberStyle,
          subtitle: Text(l10n.settings_mosaicRememberStyleHint),
          value: settings.rememberLastStyle,
          onChanged: (value) =>
              _edit((settings) => settings.copyWith(rememberLastStyle: value)),
        ),
      ],
    );
  }

  void _edit(MosaicSettings Function(MosaicSettings settings) change) =>
      session.editMosaic(change);

  List<LabeledSlider> _sliders(BuildContext context) {
    final l10n = context.l10n;
    final settings = _settings;
    LabeledSlider slider(
      String label,
      double value, {
      required double min,
      required double max,
      required MosaicSettings Function(MosaicSettings settings, double value)
      apply,
    }) => derivativeRatioSlider(
      label: label,
      value: value,
      min: min,
      max: max,
      onDragStart: session.beginDrag,
      onChanged: (value) => session.editMosaic(
        (settings) => apply(settings, value),
        step: DerivativeEditStep.drag,
      ),
    );
    return [
      if (settings.effect == MosaicEffect.pixelate)
        slider(
          l10n.mosaic_pixelSize,
          settings.pixelSizeRatio,
          min: 0.004,
          max: 0.08,
          apply: (settings, value) => settings.copyWith(pixelSizeRatio: value),
        ),
      if (settings.effect == MosaicEffect.blur)
        slider(
          l10n.mosaic_blurStrength,
          settings.blurSigmaRatio,
          min: 0.003,
          max: 0.06,
          apply: (settings, value) => settings.copyWith(blurSigmaRatio: value),
        ),
      slider(
        l10n.mosaic_opacity,
        settings.opacity,
        min: 0.1,
        max: 1,
        apply: (settings, value) => settings.copyWith(opacity: value),
      ),
      slider(
        l10n.mosaic_cornerRadius,
        settings.cornerRadiusRatio,
        min: 0,
        max: 0.5,
        apply: (settings, value) => settings.copyWith(cornerRadiusRatio: value),
      ),
    ];
  }
}
