import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nai_launcher/core/enums/precise_ref_type.dart';
import 'package:nai_launcher/core/storage/local_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/image_generation_provider.dart';
import 'package:nai_launcher/presentation/utils/online_gallery_precise_reference_helper.dart';

final _samplePngBytes = Uint8List.fromList(const [
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

void main() {
  testWidgets(
    'closes detail modal, adds precise reference, and navigates home on success',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(_MemoryStorage()),
        ],
      );
      addTearDown(container.dispose);

      bool? result;
      final router = _buildRouter(
        onTrigger: (pageContext, dialogContext, ref) async {
          result = await sendOnlineGalleryImageToPreciseReference(
            context: pageContext,
            dialogContext: dialogContext,
            ref: ref,
            imageUrl: 'https://example.invalid/sample.png',
            loadImageBytes: (_) async => _samplePngBytes,
          );
        },
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(_buildApp(container, router));
      await tester.tap(find.text('Open detail'));
      await tester.pumpAndSettle();
      expect(find.text('Detail dialog'), findsOneWidget);

      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('precise-reference-type-character')),
      );
      await tester.pumpAndSettle();

      expect(result, isTrue);
      expect(find.text('Detail dialog'), findsNothing);
      expect(router.routeInformationProvider.value.uri.path, '/');
      final refs = container
          .read(generationParamsNotifierProvider)
          .preciseReferences;
      expect(refs, hasLength(1));
      expect(refs.single.type, PreciseRefType.character);
      expect(refs.single.image, _samplePngBytes);
      await tester.pump(const Duration(seconds: 3));
    },
  );

  testWidgets('cancelling type picker skips image download and keeps modal', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(_MemoryStorage()),
      ],
    );
    addTearDown(container.dispose);

    var downloadCalled = false;
    bool? result;
    final router = _buildRouter(
      onTrigger: (pageContext, dialogContext, ref) async {
        result = await sendOnlineGalleryImageToPreciseReference(
          context: pageContext,
          dialogContext: dialogContext,
          ref: ref,
          imageUrl: 'https://example.invalid/sample.png',
          loadImageBytes: (_) async {
            downloadCalled = true;
            return _samplePngBytes;
          },
        );
      },
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(_buildApp(container, router));
    await tester.tap(find.text('Open detail'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(downloadCalled, isFalse);
    expect(find.text('Detail dialog'), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/gallery');
    expect(
      container.read(generationParamsNotifierProvider).preciseReferences,
      isEmpty,
    );
  });

  testWidgets('keeps detail modal open and does not navigate on load failure', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(_MemoryStorage()),
      ],
    );
    addTearDown(container.dispose);

    bool? result;
    final router = _buildRouter(
      onTrigger: (pageContext, dialogContext, ref) async {
        result = await sendOnlineGalleryImageToPreciseReference(
          context: pageContext,
          dialogContext: dialogContext,
          ref: ref,
          imageUrl: 'https://example.invalid/broken.png',
          loadImageBytes: (_) async => throw StateError('network error'),
        );
      },
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(_buildApp(container, router));
    await tester.tap(find.text('Open detail'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('precise-reference-type-character')),
    );
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(find.text('Detail dialog'), findsOneWidget);
    expect(router.routeInformationProvider.value.uri.path, '/gallery');
    expect(
      container.read(generationParamsNotifierProvider).preciseReferences,
      isEmpty,
    );
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('empty image URL returns false without opening picker', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(_MemoryStorage()),
      ],
    );
    addTearDown(container.dispose);

    bool? result;
    final router = _buildRouter(
      onTrigger: (pageContext, dialogContext, ref) async {
        result = await sendOnlineGalleryImageToPreciseReference(
          context: pageContext,
          dialogContext: dialogContext,
          ref: ref,
          imageUrl: '   ',
        );
      },
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(_buildApp(container, router));
    await tester.tap(find.text('Open detail'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();

    expect(result, isFalse);
    expect(
      find.byKey(const ValueKey('precise-reference-type-character')),
      findsNothing,
    );
    await tester.pump(const Duration(seconds: 3));
  });
}

Widget _buildApp(ProviderContainer container, GoRouter router) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      locale: const Locale('en'),
      routerConfig: router,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
}

GoRouter _buildRouter({
  required Future<void> Function(
    BuildContext pageContext,
    BuildContext dialogContext,
    WidgetRef ref,
  )
  onTrigger,
}) {
  return GoRouter(
    initialLocation: '/gallery',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const Scaffold(body: Text('Home')),
      ),
      GoRoute(
        path: '/gallery',
        builder: (_, _) => Consumer(
          builder: (pageContext, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () {
                showDialog<void>(
                  context: pageContext,
                  useRootNavigator: true,
                  builder: (dialogContext) => Dialog(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Detail dialog'),
                        TextButton(
                          onPressed: () =>
                              onTrigger(pageContext, dialogContext, ref),
                          child: const Text('Send'),
                        ),
                      ],
                    ),
                  ),
                );
              },
              child: const Text('Open detail'),
            ),
          ),
        ),
      ),
    ],
  );
}

class _MemoryStorage extends LocalStorageService {
  final Map<String, Object?> _values = {};

  @override
  T? getSetting<T>(String key, {T? defaultValue}) =>
      (_values[key] ?? defaultValue) as T?;

  @override
  Future<void> setSetting<T>(String key, T value) async {
    _values[key] = value;
  }

  @override
  Future<void> setSettings(Map<String, Object?> values) async {
    _values.addAll(values);
  }

  @override
  Future<void> deleteSetting(String key) async {
    _values.remove(key);
  }
}
