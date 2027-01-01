import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/models/vibe/vibe_reference.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_params_notifier.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_provider.dart';
import 'package:nai_launcher/presentation/screens/generation/handlers/vibe_import_handler.dart';

import '../../../../helpers/pending_vibe_encoding_api.dart';

const _model = ImageModels.animeDiffusionV45Full;

void main() {
  late PendingVibeEncodingApi api;
  late _MemoryStorage storage;

  VibeReference vibe(int id, {String encodingModel = _model}) => VibeReference(
    displayName: 'Vibe $id',
    vibeEncoding: 'before-$id',
    rawImageData: Uint8List.fromList([id]),
    infoExtracted: 0.5,
    encodingModel: encodingModel,
    sourceType: VibeSourceType.naiv4vibe,
  );

  Future<void> pumpButton(
    WidgetTester tester,
    List<VibeReference> vibes, {
    Size size = const Size(1000, 900),
  }) async {
    api = PendingVibeEncodingApi();
    storage = _MemoryStorage();
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authNotifierProvider.overrideWith(_Authenticated.new),
          generationParamsNotifierProvider.overrideWith(_Params.new),
          naiImageEnhancementApiServiceProvider.overrideWithValue(api),
          subscriptionNotifierProvider.overrideWith(_IdleSubscription.new),
          vibeLibraryNotifierProvider.overrideWith(_Library.new),
          vibeLibraryStorageServiceProvider.overrideWithValue(storage),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => FilledButton(
                onPressed: () => unawaited(
                  VibeImportHandler(
                    ref: ref,
                    context: context,
                  ).saveToLibrary(vibes),
                ),
                child: const Text('保存到库'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> openForm(WidgetTester tester, String name) async {
    await tester.tap(find.text('保存到库'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('vibe-library-save-name')),
      name,
    );
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('vibe-library-save-confirm')));
    await tester.pumpAndSettle();
  }

  testWidgets('重新编码期间再提交一次，每张 Vibe 仍只付费一次', (tester) async {
    await pumpButton(tester, [
      vibe(1, encodingModel: 'another-model'),
      vibe(2, encodingModel: 'another-model'),
    ]);
    await openForm(tester, 'first');
    await submit(tester);
    await openForm(tester, 'second');
    await submit(tester);
    expect(api.requests.map((request) => request.image.single), [1]);

    api.requests.first.response.complete('after-1');
    await tester.pumpAndSettle();
    expect(api.requests.map((request) => request.image.single), [1, 2]);

    api.requests.last.response.complete('after-2');
    await tester.pumpAndSettle();
    expect(api.requests, hasLength(2));
    for (final name in ['first', 'second']) {
      expect(
        storage.saved
            .where((entry) => entry.name.startsWith('$name - '))
            .map((entry) => entry.vibeEncoding),
        ['after-1', 'after-2'],
        reason: name,
      );
    }
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });

  for (final (layout, size) in const [
    ('居中弹窗', Size(1000, 900)),
    ('底部面板', Size(400, 800)),
  ]) {
    group('$layout退场', () {
      testWidgets('不用编码时保存先于退场动画完成，也不报错', (tester) async {
        await pumpButton(tester, [vibe(1)], size: size);
        await openForm(tester, '  renamed  ');
        await submit(tester);
        expect(tester.takeException(), isNull);
        expect(storage.saved.single.name, 'renamed');
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('取消时不报错也不保存', (tester) async {
        await pumpButton(tester, [vibe(1)], size: size);
        await openForm(tester, 'renamed');
        await tester.tap(
          find.byKey(const ValueKey('vibe-library-save-cancel')),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(storage.saved, isEmpty);
      });
    });
  }

  testWidgets('名称默认取单张 Vibe 的名字，清空后不能保存', (tester) async {
    await pumpButton(tester, [vibe(7)]);
    await tester.tap(find.text('保存到库'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Vibe 7'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('vibe-library-save-name')),
      '   ',
    );
    await submit(tester);
    expect(
      find.byKey(const ValueKey('vibe-library-save-name')),
      findsOneWidget,
    );
    expect(storage.saved, isEmpty);
  });
}

class _Authenticated extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

class _Params extends GenerationParamsNotifier {
  @override
  ImageParams build() => const ImageParams(model: _model);
}

class _IdleSubscription extends SubscriptionNotifier {
  @override
  SubscriptionState build() => const SubscriptionState.initial();

  @override
  void schedulePostBillingRefresh({
    Duration delay = SubscriptionNotifier.postBillingRefreshDelay,
  }) {}
}

class _Library extends VibeLibraryNotifier {
  @override
  VibeLibraryState build() => const VibeLibraryState();

  @override
  Future<void> reload({
    bool syncFileSystem = false,
    bool showLoading = false,
  }) async {}
}

class _MemoryStorage extends VibeLibraryStorageService {
  final saved = <VibeLibraryEntry>[];

  @override
  Future<VibeLibraryEntry?> findOverwriteCandidate(
    List<VibeReference> vibes,
  ) async => null;

  @override
  Future<VibeLibraryEntry?> findEntryByName(String name) async => null;

  @override
  Future<VibeLibraryEntry> saveEntry(VibeLibraryEntry entry) async {
    saved.add(entry);
    return entry;
  }
}
