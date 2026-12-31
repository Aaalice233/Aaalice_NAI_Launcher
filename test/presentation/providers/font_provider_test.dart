import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:nai_launcher/core/platform/platform_capabilities.dart';
import 'package:nai_launcher/presentation/providers/font_provider.dart';
import 'package:nai_launcher/presentation/themes/modules/typography/typography_module.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  const channel = MethodChannel('com.nailauncher/system_fonts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    PlatformCapabilities.debugOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'unsupported platforms omit the system font group and channel call',
    () async {
      PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
        TargetPlatform.android,
      );
      var invocationCount = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        invocationCount++;
        return ['Should not be returned'];
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final groups = await container.read(allFontsProvider.future);

      expect(groups.keys, ['应用默认', 'Google Fonts']);
      expect(groups, isNot(contains('系统字体')));
      expect(invocationCount, 0);
    },
  );

  test('Windows exposes sorted system fonts', () async {
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.windows,
    );
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => ['Segoe UI', 'Arial'],
    );
    final container = ProviderContainer(retry: (retryCount, error) => null);
    addTearDown(container.dispose);

    final groups = await container.read(allFontsProvider.future);

    expect(groups['系统字体']?.map((font) => font.displayName), [
      'Arial',
      'Segoe UI',
    ]);
  });

  test('Windows bridge failures propagate through the font provider', () async {
    PlatformCapabilities.debugOverride = PlatformCapabilities.forPlatform(
      TargetPlatform.windows,
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'enumeration_failed');
    });
    final container = ProviderContainer(retry: (retryCount, error) => null);
    addTearDown(container.dispose);

    await expectLater(
      container.read(allFontsProvider.future),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'enumeration_failed',
        ),
      ),
    );
  });

  test('FontConfig.fromKey migrates legacy Saira Condensed to Barlow Condensed', () {
    final config = FontConfig.fromKey('google:Saira Condensed');

    expect(config.source, FontSource.google);
    expect(config.fontFamily, 'Barlow Condensed');
    expect(config.displayName, '现代窄体');
    expect(config.key, 'google:Barlow Condensed');
  });

  // testWidgets keeps GoogleFonts async loads inside FakeAsync so offline
  // asset fetch attempts do not leak past the test boundary.
  testWidgets(
    'all GoogleFontPresets and theme typography presets resolve via GoogleFonts.getFont',
    (tester) async {
      for (final preset in GoogleFontPresets.all) {
        expect(
          () => GoogleFonts.getFont(preset.fontFamily),
          returnsNormally,
          reason: 'GoogleFontPresets entry "${preset.fontFamily}" should resolve',
        );
      }

      const typographyModules = [
        RetroTypography(),
        GrungeTypography(),
        FluidTypography(),
        MaterialTypography(),
        FlatTypography(),
        HandDrawnTypography(),
        EditorialTypography(),
        ZenTypography(),
      ];

      for (final module in typographyModules) {
        expect(
          () => GoogleFonts.getFont(module.displayFontFamily),
          returnsNormally,
          reason:
              '${module.runtimeType}.displayFontFamily "${module.displayFontFamily}" should resolve',
        );
        expect(
          () => GoogleFonts.getFont(module.bodyFontFamily),
          returnsNormally,
          reason:
              '${module.runtimeType}.bodyFontFamily "${module.bodyFontFamily}" should resolve',
        );
        expect(
          () => module.textTheme,
          returnsNormally,
          reason: '${module.runtimeType}.textTheme should build without throwing',
        );
      }
    },
  );
}
