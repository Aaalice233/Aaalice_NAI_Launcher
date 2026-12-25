import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/screens/generation/widgets/generation_controls/request_count_input.dart';

import '../../../../../helpers/memory_local_storage.dart';
import '../../../../../helpers/queue_execution_harness.dart';

const _hint = '自动连续生成已关闭，每次点击只发 1 个请求。可在「设置 > 生成」中打开。';

void main() {
  late ProviderContainer container;

  Future<void> pumpInput(
    WidgetTester tester, {
    required bool autoContinue,
  }) async {
    container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(MemoryLocalStorage()),
        generationParamsNotifierProvider.overrideWith(
          BatchGenerationParamsNotifier.new,
        ),
        autoContinueOverride(autoContinue),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(body: Center(child: RequestCountInput())),
        ),
      ),
    );
  }

  int requestedCount() =>
      container.read(generationParamsNotifierProvider).nSamples;

  final input = find.byType(RequestCountInput);

  testWidgets('不允许自动连续生成时锁在 1，点按说明原因，原来的张数留着', (tester) async {
    await pumpInput(tester, autoContinue: false);
    expect(find.text('1'), findsOneWidget);

    await tester.drag(input, const Offset(80, 0));
    await tester.pump();
    expect(find.text('1'), findsOneWidget);

    await tester.tap(input);
    await tester.pump();
    expect(find.byType(TextField), findsNothing);
    expect(find.text(_hint), findsOneWidget);
    expect(requestedCount(), 4);

    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('打开后恢复原来的张数并可以调整', (tester) async {
    await pumpInput(tester, autoContinue: false);
    await container
        .read(generationAutoContinueAllowedProvider.notifier)
        .set(true);
    await tester.pump();
    expect(find.text('4'), findsOneWidget);
    expect(find.byTooltip(_hint), findsNothing);

    await tester.drag(input, const Offset(80, 0));
    await tester.pump();
    expect(requestedCount(), greaterThan(4));
  });

  testWidgets('锁定时悬停也能看到说明', (tester) async {
    await pumpInput(tester, autoContinue: false);

    expect(find.byTooltip(_hint), findsOneWidget);
  });
}
