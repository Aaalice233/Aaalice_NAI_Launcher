import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../../core/watermark/watermark_font_catalog.dart';
import '../../../core/watermark/watermark_scene.dart';
import '../../../data/models/watermark/watermark_settings.dart';
import '../../widgets/common/horizontal_segmented_control.dart';
import '../../widgets/common/labeled_slider_rows.dart';
import 'derivative_editor_session.dart';
import 'derivative_editor_state.dart';
import 'derivative_panel_controls.dart';

/// 这批副本是否加水印；关掉只影响本次，不清除水印设置。
class WatermarkSwitchCard extends StatelessWidget {
  const WatermarkSwitchCard({super.key, required this.session});

  final DerivativeEditorSession session;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final state = session.state;
    return DerivativePanelCard(
      children: [
        DerivativePanelSwitch(
          title: l10n.derivative_addWatermark,
          subtitle: Text(
            state.isBatch
                ? l10n.derivative_sharedStyleHint
                : l10n.derivative_addWatermarkHint,
          ),
          value: state.addsWatermark,
          onChanged: session.setAddsWatermark,
        ),
        if (state.isBatch && state.addsWatermark)
          DerivativePanelSwitch(
            title: l10n.derivative_skipWatermark,
            value: state.current.skipsWatermark,
            onChanged: session.setSkipsWatermark,
          ),
      ],
    );
  }
}

/// 水印的文字与 Logo 图层内容。
class WatermarkLayerCard extends StatelessWidget {
  const WatermarkLayerCard({
    super.key,
    required this.session,
    required this.logoAvailable,
    required this.onChooseLogo,
  });

  final DerivativeEditorSession session;
  final bool logoAvailable;
  final VoidCallback onChooseLogo;

  WatermarkSettings get _settings => session.state.watermark;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return DerivativePanelCard(
      title: l10n.watermark_content,
      icon: Icons.branding_watermark_outlined,
      children: [
        HorizontalSegmentedControl(
          child: SegmentedButton<WatermarkEditableLayer>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(
                value: WatermarkEditableLayer.text,
                icon: const Icon(Icons.text_fields),
                label: Text(l10n.watermark_textLayer),
              ),
              ButtonSegment(
                value: WatermarkEditableLayer.logo,
                icon: const Icon(Icons.image_outlined),
                label: Text(l10n.watermark_logoLayer),
              ),
            ],
            selected: {session.layer},
            onSelectionChanged: (value) => session.selectLayer(value.first),
          ),
        ),
        const SizedBox(height: 8),
        ...switch (session.layer) {
          WatermarkEditableLayer.text => _buildText(context),
          WatermarkEditableLayer.logo => _buildLogo(context),
        },
      ],
    );
  }

  void _editText(
    WatermarkTextStyle Function(WatermarkTextStyle style) change, {
    DerivativeEditStep step = DerivativeEditStep.discrete,
  }) => session.editWatermark(
    (settings) => settings.copyWith(textStyle: change(settings.textStyle)),
    step: step,
  );

  void _editLogo(
    WatermarkLogoStyle Function(WatermarkLogoStyle style) change, {
    DerivativeEditStep step = DerivativeEditStep.discrete,
  }) => session.editWatermark(
    (settings) => settings.copyWith(logoStyle: change(settings.logoStyle)),
    step: step,
  );

  LabeledSlider _slider(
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
    onChanged: onChanged,
  );

  List<Widget> _buildText(BuildContext context) {
    final l10n = context.l10n;
    final text = _settings.textStyle;
    LabeledSlider slider(
      String label,
      double value, {
      required double min,
      required double max,
      required WatermarkTextStyle Function(
        WatermarkTextStyle style,
        double value,
      )
      apply,
    }) => _slider(
      label,
      value,
      min: min,
      max: max,
      onChanged: (value) => _editText(
        (style) => apply(style, value),
        step: DerivativeEditStep.drag,
      ),
    );
    return [
      DerivativePanelSwitch(
        title: l10n.watermark_enableLayer,
        value: text.enabled,
        onChanged: (value) =>
            _editText((style) => style.copyWith(enabled: value)),
      ),
      const SizedBox(height: 4),
      _WatermarkTextField(
        value: text.text,
        label: l10n.watermark_text,
        onChanged: (value) => _editText(
          (style) => style.copyWith(text: value),
          step: DerivativeEditStep.typing,
        ),
      ),
      const SizedBox(height: 12),
      _buildFontPicker(context, text),
      const SizedBox(height: 4),
      DerivativeColorTile(
        title: l10n.watermark_color,
        color: Color(text.colorArgb),
        disabledReason: text.autoTone ? l10n.watermark_colorFromAutoTone : null,
        onChanged: (color) =>
            _editText((style) => style.copyWith(colorArgb: color.toARGB32())),
      ),
      DerivativePanelSwitch(
        title: l10n.watermark_autoTone,
        subtitle: Text(l10n.watermark_autoToneTextHint),
        value: text.autoTone,
        onChanged: (value) =>
            _editText((style) => style.copyWith(autoTone: value)),
      ),
      const SizedBox(height: 8),
      _buildAlignment(context, text),
      const SizedBox(height: 8),
      LabeledSliderRows(
        sliders: [
          if (text.autoTone)
            slider(
              l10n.watermark_toneContrast,
              text.toneContrast,
              min: 0,
              max: 1,
              apply: (style, value) => style.copyWith(toneContrast: value),
            ),
          slider(
            l10n.watermark_opacity,
            text.opacity,
            min: 0.05,
            max: 1,
            apply: (style, value) => style.copyWith(opacity: value),
          ),
          slider(
            l10n.watermark_letterSpacing,
            text.letterSpacingRatio,
            min: -0.02,
            max: 0.08,
            apply: (style, value) => style.copyWith(letterSpacingRatio: value),
          ),
          slider(
            l10n.watermark_stroke,
            text.strokeWidthRatio,
            min: 0,
            max: 0.012,
            apply: (style, value) => style.copyWith(strokeWidthRatio: value),
          ),
          slider(
            l10n.watermark_shadow,
            text.shadowBlurRatio,
            min: 0,
            max: 0.04,
            apply: (style, value) => style.copyWith(shadowBlurRatio: value),
          ),
        ],
      ),
    ];
  }

  Widget _buildFontPicker(BuildContext context, WatermarkTextStyle text) {
    final families = [
      for (final option in WatermarkFontCatalog.options) option.family,
    ];
    final samples = {
      for (final option in WatermarkFontCatalog.options)
        option.family: option.sample,
    };
    final label = context.l10n.watermark_font;
    return DerivativePanelDropdown<String>(
      label: label,
      value: WatermarkFontCatalog.contains(text.fontFamily)
          ? text.fontFamily
          : families.first,
      options: families,
      labelOf: (family) => family,
      itemBuilder: (family) => Semantics(
        label: '$label: $family',
        child: ExcludeSemantics(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  family,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text.text.trim().isEmpty ? samples[family]! : text.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: family,
                    fontFamilyFallback: WatermarkFontCatalog.fallbackFamilies,
                    fontSize: 20,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      onChanged: (family) =>
          _editText((style) => style.copyWith(fontFamily: family)),
    );
  }

  Widget _buildAlignment(BuildContext context, WatermarkTextStyle text) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.watermark_alignment,
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        HorizontalSegmentedControl(
          child: SegmentedButton<WatermarkTextAlignment>(
            showSelectedIcon: false,
            segments: [
              for (final (value, icon, label) in [
                (
                  WatermarkTextAlignment.left,
                  Icons.format_align_left,
                  l10n.watermark_alignLeft,
                ),
                (
                  WatermarkTextAlignment.center,
                  Icons.format_align_center,
                  l10n.watermark_alignCenter,
                ),
                (
                  WatermarkTextAlignment.right,
                  Icons.format_align_right,
                  l10n.watermark_alignRight,
                ),
              ])
                ButtonSegment(
                  value: value,
                  icon: Icon(icon),
                  label: Text(label),
                ),
            ],
            selected: {text.alignment},
            onSelectionChanged: (value) =>
                _editText((style) => style.copyWith(alignment: value.first)),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildLogo(BuildContext context) {
    final l10n = context.l10n;
    final logo = _settings.logoStyle;
    return [
      DerivativePanelSwitch(
        title: l10n.watermark_enableLayer,
        subtitle: !logoAvailable && logo.enabled
            ? Text(
                l10n.watermark_logoMissing,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              )
            : null,
        value: logo.enabled,
        onChanged: (value) =>
            _editLogo((style) => style.copyWith(enabled: value)),
      ),
      const SizedBox(height: 4),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton.tonalIcon(
          onPressed: onChooseLogo,
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: Text(
            logoAvailable
                ? l10n.watermark_replaceLogo
                : l10n.watermark_chooseLogo,
          ),
        ),
      ),
      const SizedBox(height: 8),
      DerivativePanelSwitch(
        title: l10n.watermark_autoTone,
        subtitle: Text(l10n.watermark_autoToneLogoHint),
        value: logo.autoTone,
        onChanged: (value) =>
            _editLogo((style) => style.copyWith(autoTone: value)),
      ),
      LabeledSliderRows(
        sliders: [
          if (logo.autoTone)
            _slider(
              l10n.watermark_toneContrast,
              logo.toneContrast,
              min: 0,
              max: 1,
              onChanged: (value) => _editLogo(
                (style) => style.copyWith(toneContrast: value),
                step: DerivativeEditStep.drag,
              ),
            ),
          _slider(
            l10n.watermark_opacity,
            logo.opacity,
            min: 0.05,
            max: 1,
            onChanged: (value) => _editLogo(
              (style) => style.copyWith(opacity: value),
              step: DerivativeEditStep.drag,
            ),
          ),
        ],
      ),
    ];
  }
}

/// 选中图层的大小与位置，以及两个图层之间的排列。
class WatermarkPlacementCard extends StatelessWidget {
  const WatermarkPlacementCard({
    super.key,
    required this.session,
    required this.layoutKind,
    this.autoPlacementStatus,
    this.onLayoutKindChanged,
  });

  final DerivativeEditorSession session;
  final WatermarkLayoutKind layoutKind;

  /// 自动调整在当前图片上的结果。
  final String? autoPlacementStatus;
  final ValueChanged<WatermarkLayoutKind>? onLayoutKindChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = session.state.watermark;
    final placement = session.placementFor(layoutKind);
    LabeledSlider slider(
      String label,
      double value, {
      required double min,
      required double max,
      required WatermarkPlacement Function(
        WatermarkPlacement placement,
        double value,
      )
      apply,
    }) => derivativeRatioSlider(
      label: label,
      value: value,
      min: min,
      max: max,
      onDragStart: session.beginDrag,
      onChanged: (value) => session.editPlacement(
        layoutKind,
        (placement) => apply(placement, value),
        step: DerivativeEditStep.drag,
      ),
    );
    return DerivativePanelCard(
      title: l10n.watermark_placement,
      icon: Icons.control_camera_outlined,
      children: [
        ..._buildLayoutKind(context),
        LabeledSliderRows(
          sliders: [
            slider(
              l10n.watermark_size,
              placement.sizeRatio,
              min: 0.02,
              max: session.layer == WatermarkEditableLayer.text ? 0.25 : 0.6,
              apply: (placement, value) => placement.copyWith(sizeRatio: value),
            ),
            slider(
              l10n.watermark_margin,
              placement.marginRatio,
              min: 0,
              max: 0.2,
              apply: (placement, value) =>
                  placement.copyWith(marginRatio: value),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _buildAnchorPicker(context, placement),
        DerivativePanelSwitch(
          title: l10n.watermark_autoPlacement,
          subtitle: Text(l10n.watermark_autoPlacementHint),
          value: settings.autoPlacement,
          onChanged: (value) => session.editWatermark(
            (settings) => settings.copyWith(autoPlacement: value),
          ),
        ),
        if (autoPlacementStatus case final status?)
          Text(status, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 8),
        DerivativePanelDropdown<WatermarkLayerArrangement>(
          label: l10n.watermark_layerArrangement,
          value: settings.composition.arrangement,
          options: WatermarkLayerArrangement.values,
          labelOf: (arrangement) => switch (arrangement) {
            WatermarkLayerArrangement.independent =>
              l10n.watermark_arrangementIndependent,
            WatermarkLayerArrangement.horizontal =>
              l10n.watermark_arrangementHorizontal,
            WatermarkLayerArrangement.vertical =>
              l10n.watermark_arrangementVertical,
          },
          onChanged: (arrangement) => session.editWatermark(
            (settings) => settings.copyWith(
              composition: settings.composition.copyWith(
                arrangement: arrangement,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _bringForward,
            icon: const Icon(Icons.flip_to_front_outlined),
            label: Text(l10n.watermark_zOrder),
          ),
        ),
      ],
    );
  }

  /// 按方向分别记忆时说明正在改哪一份布局；编辑默认样式时可切换示例比例。
  List<Widget> _buildLayoutKind(BuildContext context) {
    final l10n = context.l10n;
    final onChanged = onLayoutKindChanged;
    final byOrientation = session.state.watermark.rememberLayoutsByOrientation;
    if (onChanged == null) {
      if (!byOrientation) return const [];
      return [
        Text(switch (layoutKind) {
          WatermarkLayoutKind.portrait => l10n.watermark_layoutPortrait,
          WatermarkLayoutKind.square => l10n.watermark_layoutSquare,
          WatermarkLayoutKind.landscape => l10n.watermark_layoutLandscape,
          WatermarkLayoutKind.universal => l10n.watermark_layoutUniversal,
        }, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
      ];
    }
    return [
      HorizontalSegmentedControl(
        child: SegmentedButton<WatermarkLayoutKind>(
          showSelectedIcon: false,
          segments: [
            for (final (kind, label) in [
              // 分方向记忆后通用布局不再使用，留着会改了却看不出变化
              if (!byOrientation)
                (WatermarkLayoutKind.universal, l10n.watermark_ratioOriginal),
              (WatermarkLayoutKind.portrait, l10n.watermark_ratioPortrait),
              (WatermarkLayoutKind.square, l10n.watermark_ratioSquare),
              (WatermarkLayoutKind.landscape, l10n.watermark_ratioLandscape),
            ])
              ButtonSegment(value: kind, label: Text(label)),
          ],
          selected: {layoutKind},
          onSelectionChanged: (value) => onChanged(value.first),
        ),
      ),
      const SizedBox(height: 12),
    ];
  }

  Widget _buildAnchorPicker(
    BuildContext context,
    WatermarkPlacement placement,
  ) => DerivativePanelDropdown<WatermarkAnchor>(
    label: context.l10n.watermark_anchor,
    value: placement.anchor,
    options: WatermarkAnchor.values,
    labelOf: (anchor) => _anchorName(context, anchor),
    itemBuilder: (anchor) => Row(
      children: [
        Icon(_anchorIcon(anchor), size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            _anchorName(context, anchor),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
    onChanged: (anchor) => session.editPlacement(
      layoutKind,
      (placement) =>
          placement.copyWith(anchor: anchor, offsetXRatio: 0, offsetYRatio: 0),
    ),
  );

  void _bringForward() {
    final layout = session.layoutFor(layoutKind);
    final other = session.layer == WatermarkEditableLayer.text
        ? layout.logoPlacement
        : layout.textPlacement;
    session.editPlacement(
      layoutKind,
      (placement) => placement.copyWith(zIndex: other.zIndex + 1),
    );
  }

  static IconData _anchorIcon(WatermarkAnchor anchor) => switch (anchor) {
    WatermarkAnchor.topLeft => Icons.north_west,
    WatermarkAnchor.topCenter => Icons.north,
    WatermarkAnchor.topRight => Icons.north_east,
    WatermarkAnchor.centerLeft => Icons.west,
    WatermarkAnchor.center => Icons.center_focus_weak,
    WatermarkAnchor.centerRight => Icons.east,
    WatermarkAnchor.bottomLeft => Icons.south_west,
    WatermarkAnchor.bottomCenter => Icons.south,
    WatermarkAnchor.bottomRight => Icons.south_east,
  };

  static String _anchorName(BuildContext context, WatermarkAnchor anchor) {
    final l10n = context.l10n;
    return switch (anchor) {
      WatermarkAnchor.topLeft => l10n.watermark_anchorTopLeft,
      WatermarkAnchor.topCenter => l10n.watermark_anchorTopCenter,
      WatermarkAnchor.topRight => l10n.watermark_anchorTopRight,
      WatermarkAnchor.centerLeft => l10n.watermark_anchorCenterLeft,
      WatermarkAnchor.center => l10n.watermark_anchorCenter,
      WatermarkAnchor.centerRight => l10n.watermark_anchorCenterRight,
      WatermarkAnchor.bottomLeft => l10n.watermark_anchorBottomLeft,
      WatermarkAnchor.bottomCenter => l10n.watermark_anchorBottomCenter,
      WatermarkAnchor.bottomRight => l10n.watermark_anchorBottomRight,
    };
  }
}

class _WatermarkTextField extends StatefulWidget {
  const _WatermarkTextField({
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final String value;
  final String label;
  final ValueChanged<String> onChanged;

  @override
  State<_WatermarkTextField> createState() => _WatermarkTextFieldState();
}

class _WatermarkTextFieldState extends State<_WatermarkTextField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.value,
  );

  @override
  void didUpdateWidget(_WatermarkTextField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 撤销、重置会从外部改写文字
    if (widget.value != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    maxLines: 3,
    minLines: 1,
    decoration: derivativePanelInputDecoration(context, widget.label),
    onChanged: widget.onChanged,
  );
}
