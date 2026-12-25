import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/widgets/common/themed_divider.dart';
import 'package:nai_launcher/presentation/widgets/image_editor/tools/selection/magnetic_lasso_options.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'tool_panel_matrix.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testToolPanelMatrix(
    'magnetic lasso options stay reachable and apart from selection actions',
    toolId: 'magnetic_lasso_selection',
    verify: (tester, scenario) async {
      final l10n = scenario.l10n;
      final panel = toolPanel(l10n.editor_toolMagneticLasso);
      expect(
        find.descendant(
          of: panel,
          matching: find.text(l10n.editor_magneticLassoHelp),
        ),
        findsOneWidget,
      );

      final options = find.descendant(
        of: panel,
        matching: find.byType(MagneticLassoOptions),
      );
      for (final (index, label) in [
        l10n.editor_magneticLassoWidth,
        l10n.editor_magneticLassoContrast,
        l10n.editor_magneticLassoFrequency,
      ].indexed) {
        expect(
          find.descendant(of: options, matching: find.text(label)),
          findsOneWidget,
        );
        await expectReachable(
          tester,
          find.descendant(of: options, matching: find.byType(Slider)).at(index),
          reason: '$scenario, $label',
        );
      }

      // 吸附参数与选区操作之间有分隔
      final action = find.descendant(
        of: panel,
        matching: find.text(l10n.selection_clear_selection),
      );
      final dividers = find.descendant(
        of: panel,
        matching: find.byType(ThemedDivider),
      );
      final top = tester.getBottomLeft(options).dy;
      final bottom = tester.getTopLeft(action).dy;
      final between = [
        for (var i = 0; i < dividers.evaluate().length; i++)
          tester.getCenter(dividers.at(i)).dy,
      ].where((dy) => dy >= top && dy <= bottom);
      expect(between, hasLength(1), reason: '$scenario');
    },
  );
}
