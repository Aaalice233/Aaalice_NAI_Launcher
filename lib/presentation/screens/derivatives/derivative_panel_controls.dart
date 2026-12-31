import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/utils/localization_extension.dart';
import '../../adaptive/adaptive_form_footer.dart';
import '../../adaptive/adaptive_presenter.dart';
import '../../adaptive/content_sized_adaptive_form.dart';
import '../../widgets/common/labeled_slider_rows.dart';
import '../../widgets/image_editor/widgets/color_picker.dart';
import '../settings/widgets/settings_card.dart';

/// 编辑面板里的一组参数；标题与全部所属控件处于同一色面。
class DerivativePanelCard extends StatelessWidget {
  const DerivativePanelCard({
    super.key,
    required this.children,
    this.title,
    this.icon,
  });

  final String? title;
  final IconData? icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: SettingsCard(
      title: title,
      icon: icon,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

class DerivativePanelSwitch extends StatelessWidget {
  const DerivativePanelSwitch({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final Widget? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: subtitle,
    value: value,
    onChanged: onChanged,
  );
}

LabeledSlider derivativeRatioSlider({
  required String label,
  required double value,
  required double min,
  required double max,
  required VoidCallback onDragStart,
  required ValueChanged<double>? onChanged,
}) {
  // 选区贴边时可移动范围会收成一点，滑块区间不能为空
  final safeMax = math.max(min + 0.000001, max);
  return LabeledSlider(
    label: label,
    value: value.clamp(min, safeMax),
    min: min,
    max: safeMax,
    valueText: (value) => '${(value * 100).toStringAsFixed(0)}%',
    onChangeStart: onChanged == null ? null : (_) => onDragStart(),
    onChanged: onChanged,
  );
}

class DerivativePanelDropdown<T> extends StatelessWidget {
  const DerivativePanelDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
    this.itemBuilder,
  });

  final String label;
  final T value;
  final List<T> options;
  final String Function(T option) labelOf;
  final ValueChanged<T> onChanged;

  /// 展开列表里的条目；默认只显示名称。
  final Widget Function(T option)? itemBuilder;

  @override
  Widget build(BuildContext context) {
    Widget name(T option) =>
        Text(labelOf(option), maxLines: 1, overflow: TextOverflow.ellipsis);
    return DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      decoration: derivativePanelInputDecoration(context, label),
      selectedItemBuilder: (context) => [
        for (final option in options)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: name(option),
          ),
      ],
      items: [
        for (final option in options)
          DropdownMenuItem(
            value: option,
            child: itemBuilder?.call(option) ?? name(option),
          ),
      ],
      onChanged: (value) {
        if (value != null) onChanged(value);
      },
    );
  }
}

InputDecoration derivativePanelInputDecoration(
  BuildContext context,
  String label,
) => InputDecoration(
  labelText: label,
  filled: true,
  fillColor: Theme.of(context).colorScheme.surfaceContainerHighest,
  border: InputBorder.none,
  enabledBorder: InputBorder.none,
  focusedBorder: InputBorder.none,
);

class DerivativeColorTile extends StatelessWidget {
  const DerivativeColorTile({
    super.key,
    required this.title,
    required this.color,
    required this.onChanged,
    this.disabledReason,
  });

  final String title;
  final Color color;
  final ValueChanged<Color> onChanged;

  /// 非空时不可选择，并说明原因。
  final String? disabledReason;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    enabled: disabledReason == null,
    leading: CircleAvatar(
      backgroundColor: color,
      child: const Icon(Icons.palette_outlined),
    ),
    title: Text(title),
    subtitle: disabledReason == null ? null : Text(disabledReason!),
    trailing: const Icon(Icons.chevron_right),
    onTap: () async {
      final picked = await AdaptivePresenter.showForm<Color>(
        context: context,
        title: title,
        dialogWidth: 440,
        headerScrollsWithContent: true,
        builder: (context, scrollController) =>
            _ColorForm(initial: color, scrollController: scrollController),
      );
      if (picked != null) onChanged(picked);
    },
  );
}

class _ColorForm extends StatefulWidget {
  const _ColorForm({required this.initial, required this.scrollController});

  final Color initial;
  final ScrollController scrollController;

  @override
  State<_ColorForm> createState() => _ColorFormState();
}

class _ColorFormState extends State<_ColorForm> {
  late Color _selected = widget.initial;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ContentSizedAdaptiveForm(
      scrollViewKey: const ValueKey('derivative-color-form'),
      scrollController: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      content: [
        HSVColorPicker(
          color: widget.initial,
          hexLabel: l10n.editor_colorHex,
          saturationBrightnessLabel: l10n.editor_colorSaturationBrightness,
          hueLabel: l10n.editor_colorHue,
          hueHeight: 48,
          onColorChanged: (value) => _selected = value,
        ),
        // 随内容滚动：软键盘弹出时矮屏放不下固定页脚
        AdaptiveFormFooter(
          primary: FilledButton(
            onPressed: () => Navigator.of(context).pop(_selected),
            child: Text(l10n.common_confirm),
          ),
        ),
      ],
    );
  }
}
