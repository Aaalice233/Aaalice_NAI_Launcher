import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:nai_launcher/core/constants/api_constants.dart';
import 'package:nai_launcher/core/shortcuts/shortcut_config.dart';
import 'package:nai_launcher/data/datasources/remote/nai_image_enhancement_api_service.dart';
import 'package:nai_launcher/data/models/image/image_params.dart';
import 'package:nai_launcher/data/models/user/user_subscription.dart';
import 'package:nai_launcher/data/models/vibe/vibe_library_entry.dart';
import 'package:nai_launcher/data/services/auth_provider.dart';
import 'package:nai_launcher/data/services/vibe_library_storage_service.dart';
import 'package:nai_launcher/l10n/app_localizations.dart';
import 'package:nai_launcher/presentation/providers/generation/generation_params_notifier.dart';
import 'package:nai_launcher/presentation/providers/shortcuts_provider.dart';
import 'package:nai_launcher/presentation/providers/subscription_provider.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_category_provider.dart';
import 'package:nai_launcher/presentation/providers/vibe_library_provider.dart';
import 'package:nai_launcher/presentation/screens/vibe_library/vibe_library_screen.dart';
import 'package:nai_launcher/presentation/screens/vibe_library/widgets/vibe_image_encode_dialog.dart';

import '../../../helpers/pending_vibe_encoding_api.dart';

void main() {
  late PendingVibeEncodingApi api;
  late _Storage storage;

  /// 导入一张图并等到提示编码超时；请求仍在途。
  Future<void> importUntilTimeout(WidgetTester tester) async {
    api = PendingVibeEncodingApi();
    storage = _Storage();
    final bytes = img.encodePng(img.Image(width: 2, height: 2));
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          shortcutConfigNotifierProvider.overrideWith(_Shortcuts.new),
          authNotifierProvider.overrideWith(_Authenticated.new),
          generationParamsNotifierProvider.overrideWith(_Params.new),
          naiImageEnhancementApiServiceProvider.overrideWithValue(api),
          subscriptionNotifierProvider.overrideWith(_IdleSubscription.new),
          vibeLibraryNotifierProvider.overrideWith(_Library.new),
          vibeLibraryCategoryNotifierProvider.overrideWith(_Categories.new),
          vibeLibraryStorageServiceProvider.overrideWithValue(storage),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: VibeLibraryScreen(
            pickImportFiles: () async => [
              PlatformFile(name: 'raw.png', size: bytes.length, bytes: bytes),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('vibe-library-empty-import')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    final confirm = find.descendant(
      of: find.byType(VibeImageEncodeDialog),
      matching: find.byType(FilledButton),
    );
    await tester.ensureVisible(confirm);
    await tester.pump();
    await tester.tap(confirm);
    await tester.pump();
    await tester.pump(const Duration(seconds: 31));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(VibeImageEncodeErrorDialog), findsOneWidget);
    expect(api.requests, hasLength(1));
  }

  Future<void> retry(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(VibeImageEncodeErrorDialog),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(VibeImageEncodingDialog), findsOneWidget);
  }

  testWidgets('超时后重试接着等还没返回的那次请求，不再付费', (tester) async {
    await importUntilTimeout(tester);
    await retry(tester);
    expect(api.requests, hasLength(1));

    api.requests.single.response.complete('encoded');
    await tester.pumpAndSettle();
    expect(storage.saved.single.vibeEncoding, 'encoded');
    expect(api.requests, hasLength(1));
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('超时提示期间结果已返回，重试直接用它', (tester) async {
    await importUntilTimeout(tester);
    api.requests.single.response.complete('encoded');
    await tester.pump();

    await tester.tap(
      find.descendant(
        of: find.byType(VibeImageEncodeErrorDialog),
        matching: find.byType(FilledButton),
      ),
    );
    await tester.pumpAndSettle();
    expect(storage.saved.single.vibeEncoding, 'encoded');
    expect(api.requests, hasLength(1));
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('那次请求最终失败后，重试会重新发', (tester) async {
    await importUntilTimeout(tester);
    api.requests.single.response.completeError(StateError('rejected'));
    await tester.pump();
    await retry(tester);
    expect(api.requests, hasLength(2));

    api.requests.last.response.complete('encoded');
    await tester.pumpAndSettle();
    expect(storage.saved.single.vibeEncoding, 'encoded');
    await tester.pump(const Duration(seconds: 4));
  });
}

class _Authenticated extends AuthNotifier {
  @override
  AuthState build() => const AuthState(status: AuthStatus.authenticated);
}

class _Params extends GenerationParamsNotifier {
  @override
  ImageParams build() =>
      const ImageParams(model: ImageModels.animeDiffusionV45Full);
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
  Future<void> initialize() async {}

  @override
  Future<void> loadFromCache({bool showLoading = false}) async {}
}

class _Categories extends VibeLibraryCategoryNotifier {
  @override
  VibeLibraryCategoryState build() => const VibeLibraryCategoryState();
}

class _Storage extends VibeLibraryStorageService {
  final saved = <VibeLibraryEntry>[];

  @override
  Future<VibeLibraryEntry> saveEntry(VibeLibraryEntry entry) async {
    saved.add(entry);
    return entry;
  }
}

class _Shortcuts extends ShortcutConfigNotifier {
  @override
  Future<ShortcutConfig> build() async => ShortcutConfig.createDefault();
}
