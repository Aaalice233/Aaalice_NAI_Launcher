import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/data/services/account_manager_provider.dart';
import 'package:nai_launcher/presentation/image_batch/image_batch_notifier.dart';
import 'package:nai_launcher/presentation/image_batch/widgets/image_batch_progress_panel.dart';
import 'package:nai_launcher/presentation/providers/theme_provider.dart';
import 'package:nai_launcher/presentation/router/mobile_more_panel.dart';

import '../../helpers/memory_local_storage.dart';
import '../../helpers/scripted_batch_operation.dart';

class _MockNavigationShell extends Mock implements StatefulNavigationShell {
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) =>
      '_MockNavigationShell';
}

void main() {
  testWidgets(
    'mobile more panel exposes one single-line metadata entry and wires tap',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      tester.view.padding = const FakeViewPadding(bottom: 32);
      addTearDown(() {
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
        tester.view.resetPadding();
      });

      final navigationShell = _MockNavigationShell();
      var importCalls = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(MemoryLocalStorage()),
            accountManagerNotifierProvider.overrideWith(
              _EmptyAccountManagerNotifier.new,
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Consumer(
              builder: (context, ref, child) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showMobileMorePanel(
                      context: context,
                      ref: ref,
                      navigationShell: navigationShell,
                      onImportImageMetadata: (context, ref) async {
                        importCalls++;
                      },
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('mobile-more-account')), findsOneWidget);
      const entryKey = ValueKey('mobile-more-read-image-metadata');
      final entry = find.byKey(entryKey);
      expect(entry, findsOneWidget);
      expect(find.text('读取图片元数据'), findsOneWidget);

      final tile = tester.widget<ListTile>(
        find.descendant(of: entry, matching: find.byType(ListTile)),
      );
      expect(tile.subtitle, isNull);
      final title = tile.title! as Text;
      expect(title.maxLines, 1);
      expect(find.byType(Scrollbar), findsOneWidget);
      final settings = find.byKey(const ValueKey('mobile-more-settings'));
      await tester.scrollUntilVisible(
        settings,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(settings.hitTestable(), findsOneWidget);

      for (final key in const [
        ValueKey('mobile-more-discord'),
        ValueKey('mobile-more-github'),
      ]) {
        final button = find.byKey(key);
        expect(button.hitTestable(), findsOneWidget);
        expect(tester.getRect(button).bottom, lessThanOrEqualTo(768));
      }

      await tester.scrollUntilVisible(
        entry,
        -100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(importCalls, 1);
      expect(find.byKey(entryKey), findsNothing);
    },
  );

  testWidgets('a running image batch can be reopened from the more panel', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(MemoryLocalStorage()),
        accountManagerNotifierProvider.overrideWith(
          _EmptyAccountManagerNotifier.new,
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Consumer(
            builder: (context, ref, child) => Scaffold(
              body: TextButton(
                onPressed: () => showMobileMorePanel(
                  context: context,
                  ref: ref,
                  navigationShell: _MockNavigationShell(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    final entry = find.byKey(const ValueKey('mobile-more-image-batch'));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(entry, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    container
        .read(imageBatchProvider.notifier)
        .start((_) => ScriptedBatchOperation(4));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: entry, matching: find.text('4')),
      findsOneWidget,
    );
    await tester.tap(entry);
    for (var round = 0; round < 8; round++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(ImageBatchProgressPanel), findsOneWidget);
    expect(entry, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mobile more panel exposes instant light/dark theme mode toggle',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(400, 800);
      addTearDown(() {
        tester.view.resetDevicePixelRatio();
        tester.view.resetPhysicalSize();
      });

      final navigationShell = _MockNavigationShell();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(MemoryLocalStorage()),
            accountManagerNotifierProvider.overrideWith(
              _EmptyAccountManagerNotifier.new,
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Consumer(
              builder: (context, ref, child) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showMobileMorePanel(
                      context: context,
                      ref: ref,
                      navigationShell: navigationShell,
                      onImportImageMetadata: (context, ref) async {},
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final themeToggle = find.byKey(const ValueKey('mobile-more-theme-toggle'));
      await tester.scrollUntilVisible(
        themeToggle,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(themeToggle, findsOneWidget);
      expect(find.text('切换浅色模式'), findsOneWidget);
      expect(
        find.descendant(
          of: themeToggle,
          matching: find.byIcon(Icons.light_mode_outlined),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: themeToggle,
          matching: find.byIcon(Icons.chevron_right),
        ),
        findsNothing,
      );

      final container = ProviderScope.containerOf(tester.element(themeToggle));
      expect(container.read(themeNotifierProvider).themeMode, ThemeMode.dark);

      await tester.tap(themeToggle);
      await tester.pumpAndSettle();

      expect(container.read(themeNotifierProvider).themeMode, ThemeMode.light);
      expect(themeToggle, findsOneWidget);
      expect(find.text('切换深色模式'), findsOneWidget);
      expect(
        find.descendant(
          of: themeToggle,
          matching: find.byIcon(Icons.dark_mode_outlined),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

class _EmptyAccountManagerNotifier extends AccountManagerNotifier {
  @override
  AccountManagerState build() => const AccountManagerState();
}
