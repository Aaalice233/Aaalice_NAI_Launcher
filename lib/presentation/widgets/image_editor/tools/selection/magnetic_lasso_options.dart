import 'package:flutter/material.dart';

import '../../../../../core/utils/localization_extension.dart';
import '../../core/editor_state.dart';
import '../tool_setting_rows.dart';
import 'magnetic_lasso_selection_tool.dart';

/// 磁性套索的吸附参数
class MagneticLassoOptions extends StatefulWidget {
  const MagneticLassoOptions({
    super.key,
    required this.tool,
    required this.state,
  });

  final MagneticLassoSelectionTool tool;
  final EditorState state;

  @override
  State<MagneticLassoOptions> createState() => _MagneticLassoOptionsState();
}

class _MagneticLassoOptionsState extends State<MagneticLassoOptions> {
  @override
  Widget build(BuildContext context) {
    final tool = widget.tool;
    final state = widget.state;
    final l10n = context.l10n;
    return ToolSettingRows(
      rows: [
        ToolSettingRow.slider(
          label: l10n.editor_magneticLassoWidth,
          value: tool.width.toDouble(),
          min: 1,
          max: 40,
          divisions: 39,
          onChanged: (value) =>
              setState(() => tool.updateOptions(state, width: value.round())),
        ),
        ToolSettingRow.slider(
          label: l10n.editor_magneticLassoContrast,
          value: tool.contrast.toDouble(),
          min: 1,
          max: 100,
          divisions: 99,
          suffix: '%',
          onChanged: (value) => setState(
            () => tool.updateOptions(state, contrast: value.round()),
          ),
        ),
        ToolSettingRow.slider(
          label: l10n.editor_magneticLassoFrequency,
          value: tool.frequency.toDouble(),
          min: 0,
          max: 100,
          divisions: 100,
          onChanged: (value) => setState(
            () => tool.updateOptions(state, frequency: value.round()),
          ),
        ),
      ],
    );
  }
}
