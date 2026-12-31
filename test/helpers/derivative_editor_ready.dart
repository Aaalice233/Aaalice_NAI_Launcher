import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/presentation/screens/derivatives/derivative_editor_preview.dart';

import 'real_async_pump.dart';

/// 等编辑器打开，且原图、处理图与缩略图都读完；此后不再占用来源文件。
Future<void> pumpUntilDerivativeEditorReady(WidgetTester tester) async {
  final preview = find.byType(DerivativeEditorPreview);
  await pumpUntilRealAsync(
    tester,
    () => preview.evaluate().isNotEmpty,
    reason: 'the editor should open',
  );
  // 缩略图到绘制时才开始读，先走完入场动画
  await tester.pump(const Duration(seconds: 1));
  await pumpUntilRealAsync(tester, () {
    final images = tester.widget<DerivativeEditorPreview>(preview).images;
    return !images.isLoading &&
        !images.isProcessing &&
        imageCache.pendingImageCount == 0;
  }, reason: 'the editor should finish reading its sources');
}
