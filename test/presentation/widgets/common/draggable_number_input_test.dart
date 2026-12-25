import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/widgets/common/draggable_number_input.dart';

void main() {
  late List<int> changes;
  late int disabledTaps;

  setUp(() {
    changes = [];
    disabledTaps = 0;
  });

  Future<void> pumpInput(WidgetTester tester, {required bool enabled}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: DraggableNumberInput(
                value: 3,
                enabled: enabled,
                onChanged: changes.add,
                onDisabledTap: () => disabledTaps++,
              ),
            ),
          ),
        ),
      );

  final input = find.byType(DraggableNumberInput);

  Future<void> scrollOver(WidgetTester tester) => tester.sendEventToBinding(
    PointerScrollEvent(
      position: tester.getCenter(input),
      scrollDelta: const Offset(0, -20),
    ),
  );

  testWidgets('拖拽、滚轮和点按输入都能改数值', (tester) async {
    await pumpInput(tester, enabled: true);

    await tester.drag(input, const Offset(60, 0));
    expect(changes, isNotEmpty);

    changes.clear();
    await scrollOver(tester);
    expect(changes, [4]);

    changes.clear();
    await tester.tap(input);
    await tester.pump();
    await tester.enterText(find.byType(TextField), '7');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(changes, contains(7));
    expect(disabledTaps, 0);
  });

  testWidgets('关闭后只显示数值，点按转交给说明', (tester) async {
    await pumpInput(tester, enabled: false);

    await tester.drag(input, const Offset(60, 0));
    await scrollOver(tester);
    expect(changes, isEmpty);
    expect(disabledTaps, 0);

    await tester.tap(input);
    await tester.pump();
    expect(find.text('3'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(changes, isEmpty);
    expect(disabledTaps, 1);
  });

  testWidgets('编辑到一半被关闭时放弃输入', (tester) async {
    await pumpInput(tester, enabled: true);
    await tester.tap(input);
    await tester.pump();
    await tester.enterText(find.byType(TextField), '9');

    await pumpInput(tester, enabled: false);
    await tester.pump();

    expect(find.byType(TextField), findsNothing);
    expect(find.text('3'), findsOneWidget);
    expect(changes, isEmpty);
  });
}
