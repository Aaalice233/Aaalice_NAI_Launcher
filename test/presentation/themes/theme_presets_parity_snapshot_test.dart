import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:nai_launcher/presentation/providers/font_provider.dart';
import 'package:nai_launcher/presentation/themes/app_theme.dart';
import 'package:nai_launcher/presentation/themes/core/input_surface_style.dart';
import 'package:nai_launcher/presentation/themes/core/layered_surface_style.dart';
import 'package:nai_launcher/presentation/themes/modules/color/palettes/grunge_palette.dart';
import 'package:nai_launcher/presentation/themes/prompt_semantic_colors.dart';
import 'package:nai_launcher/presentation/themes/theme_extension.dart';

/// Full-theme parity snapshot across all 16 presets x 2 brightnesses x 3
/// supported TargetPlatforms (96 configurations).
///
/// Baseline digests were recorded BEFORE consolidating theme presets/palettes
/// into const specs, guaranteeing bit-for-bit parity for ColorScheme (every M3
/// token including surfaceContainerLowest..surfaceContainerHighest),
/// typography, motion/page transitions, card/input/button/menu/dialog/chip
/// shapes, ThemeExtensions, and adaptive platform behavior.
const _supportedPlatforms = <TargetPlatform>[
  TargetPlatform.windows,
  TargetPlatform.macOS,
  TargetPlatform.android,
];

// Recorded from the unmodified baseline before consolidating theme presets and
// palettes into const specs (16 presets x 2 brightnesses x 3 platforms = 96
// configs, plus brightness filtering and direct GrungePalette parity).
const _expectedPresetDigests = <String, String>{
  'grungeCollage/dark/windows': 'ff2ef9aafa73b9e012217bfbbeac17619a4c5e85b574893385853346c56f2d63',
  'grungeCollage/dark/macOS': 'b3077f616c47cad946fc07cf54a8c569af369ec75043deba5f346795698b9cbd',
  'grungeCollage/dark/android': '528887b22c24379a6eeecb8f433c944dc999679285dc38ff080468b2d1e68c83',
  'grungeCollage/light/windows': '5e005b314a73150f49b564788e1cbe0966f5b256347c45eda72e539f4d1f51ca',
  'grungeCollage/light/macOS': '3f043b7612e7f53dbbfb37a343a4c5e52997d4578272e8cfd598795dd1304d85',
  'grungeCollage/light/android': '82cf346752b9cf87f5a2471ad3e4b832090bd35811a51a5b28ed0790d9e28312',
  'boldRetro/dark/windows': '4518090195fb23e39f1d92a18ce566be6d5ce1eb2f2acf84490e22224c54fb17',
  'boldRetro/dark/macOS': '2e23827237538748315e4192ff09b16a7f8ed1ce20e79bf4a2abbdb91f2be1a7',
  'boldRetro/dark/android': 'b504514a5380812b2ce9adf9ecb1b0dd90824b16c61a02a17eb6ec60b19a4092',
  'boldRetro/light/windows': 'afee57054445139a89db97e75958028c4ccf6ece5a545190d86aed0baf0ffe97',
  'boldRetro/light/macOS': 'f38546d7cc79b6b40a568634d91233e50133e0a1d803972baaa322f6f8200707',
  'boldRetro/light/android': '9bf5a4bb833e1524e11a5cf538c4624a5c24c3e1fab4096469ea17a5d0d71931',
  'fluidSaturated/dark/windows': '95ab22308c6e85d2d314a1b5c7479dd08dbef11ea0c38fed56797df584a51319',
  'fluidSaturated/dark/macOS': '4476e2a6c07b0696a1b13614eeef79988f6df172224e7f5012656199bcc45cfa',
  'fluidSaturated/dark/android': '7d25d3067ea22b26419feca70ce34bf2a9159ba73eac2deaff286d1da81282ad',
  'fluidSaturated/light/windows': 'f6276c50686cc6fa60ef3646ab6d469b9b298262fa6d6baf1b80de2b8ddc90fc',
  'fluidSaturated/light/macOS': '9a9e7afdf8aa3f23d09a795ffc5d4ea0b7b71936071f1997c068eac7cd67855d',
  'fluidSaturated/light/android': '0241bc66ead9218dd080d0590e1273059a0e944275f5c699c2b576b967df6c76',
  'materialYou/dark/windows': 'f9bdcfa428c23d33443e6a2deb75dc192935e8b56ac7f03b2953e5f864013cd1',
  'materialYou/dark/macOS': '43d06c00b7004a405c64122c3dd5e468a99d100a7366864c07e5c72836adaaad',
  'materialYou/dark/android': 'bd9c1a15c090423d29a9fba5de2f76a1d75aa8f1da629aae03988db8a770f612',
  'materialYou/light/windows': '7b09267f39209cf1044bb11d9ceaccb0cb4014e1fa4ae83ecbb4d74053a33d48',
  'materialYou/light/macOS': '6cb5b7da83ff1541e02db1950a7861d0d1aa8537e465a6a24c1220aaaf0b9b16',
  'materialYou/light/android': 'c3dec88d8569057cf8c7ee250e2034ed300cd395965ed43eadfc70dd50b33b49',
  'flatDesign/dark/windows': '2f30aa885a92ef64c0a5441cb9931977fdc4c124cf741e7341d796013ac7b5b3',
  'flatDesign/dark/macOS': 'fc54aba2761261f307d20736fb8dbe01c5d7213e9f9f9969011c28db25f4c577',
  'flatDesign/dark/android': 'a4ffa438002b47d8f16122e11aa494ae080e5629c91782c05718a290a4090de3',
  'flatDesign/light/windows': '75c42b53ca2c617f9fa32fe69024508e1ebac970cc273bf7f47d9787ab0bd196',
  'flatDesign/light/macOS': 'be58cc7a4d25807b43d29c56d9847f3a7dc95db785a4bd4e05b5c8ed5be7b051',
  'flatDesign/light/android': 'd3346d20264d436a0185c660b6a21545f02aedc65a96fc15e76dd4dfadc20940',
  'handDrawn/dark/windows': '2599a80b8b7eb1d4ae34b7e65640e451f0e47af5582d0944fc2b885d688dc785',
  'handDrawn/dark/macOS': 'd887b4a711c314507033aaea82a11890330a413e06d687c958f59ebf11647572',
  'handDrawn/dark/android': '362c8b7c353de5dd1a1e6ee653143e858326b7cdd3556a4e00476e1b94237642',
  'handDrawn/light/windows': '069b1a759a030fdeeedee8afdfa67b9160b4ab567fac0226bd0f04db91d95a81',
  'handDrawn/light/macOS': 'c239d6536af51258d05ca62cd53a7eebc1bc02da8e0da612d6d42c27af231966',
  'handDrawn/light/android': '42f37656db72d2355c69b417de2876b125d5897874bcc03419ff69a696314e8e',
  'midnightEditorial/dark/windows': 'c4d41d4c405863f503498e204358701162ae5a587e1658e668f9afd8c52e12f3',
  'midnightEditorial/dark/macOS': 'de07da3e21fefa3ba1382fad8a04866d9488dfe754df6986fe75ae84010291cd',
  'midnightEditorial/dark/android': '8037b3fc203a757469bbc91a4aecdb6ccbb77c6700caff3f29f51fac798e7a47',
  'midnightEditorial/light/windows': '1540e4f96b86647d64b4ba0b4539324eec79029ceed5251e3684603e30862542',
  'midnightEditorial/light/macOS': '40ca67b3dee50f386b4086098244bc29ac9756fd04ff16c45d124474a338650f',
  'midnightEditorial/light/android': '39415578441e1ac428a084c50013a63280d147e7a9ca211271f1ee28ff45c471',
  'zenMinimalist/dark/windows': '6f4e24e84548a2367674d9e8ad5fbb77dcfba38ad93a21dc1dad7e2e25eaa261',
  'zenMinimalist/dark/macOS': '7b18081ee714f1540cdfae5bfbfdf68c18e4a3e4686bddb49a221c88f1d4fefe',
  'zenMinimalist/dark/android': '2c3f20f0bfeac3ad5a5376e358365fd399d3c7e4e9c56133eb0fb5b367cad29f',
  'zenMinimalist/light/windows': '952eb75f00e66b1e18cf6d2bed9b100b037147aa7ee9e245f66cb5a7983f1939',
  'zenMinimalist/light/macOS': '05550ac4f74a9e8c1a0ff2beb20cce360384134fd40e366c44588919ac565a73',
  'zenMinimalist/light/android': '7bdaa16bd0f6c55becb115f1c6cb8fe7d81e2de70420d42b52213575f54aa164',
  'minimalGlass/dark/windows': '6e46439548b2c375d70326f76316e0ea48cbf8997a4936b4b2da2d61c3ad99d9',
  'minimalGlass/dark/macOS': '4f2bb2ecf9ccfa19e202a1f8aec1bf136209cded279b1d15460564b66d726227',
  'minimalGlass/dark/android': 'ff4237f54f67eba5398a504bd4f5a0888ee66322dcbef0baf8294dc0da0fbd10',
  'minimalGlass/light/windows': '61dead85d2570c0663fe4dea1f9c283c013d85c2a3791ee69878001e5195d99a',
  'minimalGlass/light/macOS': 'da22de0ab6b27b955e8068d7ae960b77a040214a0b26d6a7f3b58594536cb687',
  'minimalGlass/light/android': '13fcf11a9f2c9bd0d210459f3018b01e942733163d09d7258f296eb1459a9747',
  'neoDark/dark/windows': '6d659f8193aafe1cd891d6c75da2b5888537a0a944f8ae987cbdf27ec5025ca0',
  'neoDark/dark/macOS': 'dcf58c61823ea55ba51c3f220ad6263012ef1c5e4e70c4286b040cd31143d864',
  'neoDark/dark/android': '51d2e8f2336e30bbbbd54548c015fe50dbd5cdf571115b5137345c4c4fea31d0',
  'neoDark/light/windows': 'f99b9bf1f1510eb52f1e341dd13df447654b0d15633a0f73e58592c21bf31e86',
  'neoDark/light/macOS': '22e6738f1ecd6eec3e5b4a2d2182e04735d2a00b297613c1b8bc3f287baf7b0b',
  'neoDark/light/android': '40fa62b4c308f9477f6eeecc22c6100aa62b895e8564065b2e9d86c5f6d2ed94',
  'proAi/dark/windows': '44a8d16287b025c756794fecd320db80009becbfcd43e50e446a0e03fea6f5da',
  'proAi/dark/macOS': '7ee448a24fee382e206a86c3cfffaf638baa1055f8cecdc77f9c06a9a1a5ab0f',
  'proAi/dark/android': '1bb3848a37ba524ab109f822aa18f304e43bb38a1d4b52311fe46bc8d348b475',
  'proAi/light/windows': '806b6000211ddd6f96c8c5fe1c9c9c61069664def32bcc2f0619ca301603cba5',
  'proAi/light/macOS': '3d838f01bcb2b2d5263b58cfbcbd84b1c193e54cc4c681f42cfeee383d3a4035',
  'proAi/light/android': '10d924e2f48c7e66f0e6ec6b02c9a0f9cb1e0f8d5bf40a34def3c4c617436ecc',
  'social/dark/windows': 'aa055bf083360e01fcc68d063815f3cfa7069681075c3aeafe4d6db89c621db0',
  'social/dark/macOS': 'c10d85d5752da27f1d3d689c9d057811db51791cbdde87b40936f10e04216a07',
  'social/dark/android': '280ccd2c4b5e019cdce859a4352433c9b5e329da7a609add595bb66b2cf8002f',
  'social/light/windows': '535f3c39e10a6fea670acdaa027f7f9bb11c635e8a52d46e5d2b232e8bc5e376',
  'social/light/macOS': '3cdf3768106d606c0e55b66980796e938259d266a664e46a6d1cea34390aa419',
  'social/light/android': '78e0b9d2241b51a43daa7cce85d81d2184b3b897c8778e8b46a4ad085832cf7c',
  'retroWave/dark/windows': '538e49b4ebd762519bd8c141f7e58a7f342d0679d4d01dc03323f04a01e711db',
  'retroWave/dark/macOS': '480b0a91fbf0da519fbc30d565cc30b3d60f589b9f8f4861c85ef0b69589e89b',
  'retroWave/dark/android': 'b7c9d464b502d1f36a9ed7b902a0bb3a3bd1a747d601fd9c5cf76b69d7e2da3b',
  'retroWave/light/windows': '6039180a0aa3081821dff4c7355152f86dd8786c87b97408567ef1fa7d2fd5c2',
  'retroWave/light/macOS': '022907374edb9faacd2faab55d0a967ba4d0ba7f21df0db0547e07aff01ef702',
  'retroWave/light/android': '8faf3a60a56b2318d3f7057132fd8b93cd9ee2d0bdc15deddab9a43373e25f2a',
  'brutalist/dark/windows': '00c02d744eefd505ae1cc9d2c00affaf2e7ddd38e51ac8d05f478b0451a4a865',
  'brutalist/dark/macOS': 'ba710de79e31cdeee3e3941f594af58e7b208c1da912172d85bf8831de03185a',
  'brutalist/dark/android': 'bf24c95b0ac9161a9eae0bea212b9a8dc05f111f10eb1797f342639f3e2ea26e',
  'brutalist/light/windows': 'b841d0588eb256af9b64953312df8ea3350e0119c7442e909efae78a684a9c2e',
  'brutalist/light/macOS': '1db2de16d67d4214b9df0734f092b93fd80f4265d639b160bf458c4c5426ff89',
  'brutalist/light/android': '69c086adc742c85820e43f3d1a1db97e044811b78341076ba9a641a5d42b0d37',
  'appleLight/dark/windows': 'c5ebf7e37cbb7ef7289021835ede3cf780d62909fe3c3bc8f3cfb54592d71794',
  'appleLight/dark/macOS': 'cd593a74aadf684d6da622ea5c66d6c10a5fb983830ffc284764eca6e8e53573',
  'appleLight/dark/android': '8d8995c27e14b14da6fe8378cb052574ad7fccafcfaa7c56bb10664d9c346e00',
  'appleLight/light/windows': '85338e766bcb5242f63da8416f843671c2cd359c90106d209c1b2cc5939a2f78',
  'appleLight/light/macOS': 'af3dce06ceea8f16bbd1db02e26c30f5064eae88c49b50aabadd87104feb8971',
  'appleLight/light/android': 'ccc839a64b1d7da7b229c71e5f2d63f4f03b8cd3d151033b741ff0dc04ca65ba',
  'system/dark/windows': '1dd279be78534fbdda03267a30e8e4356c8abc33d71f1359dffc00d7d1054982',
  'system/dark/macOS': 'b669eb63003a1c032efb35ca94f0178df7cd8ad3c4a5a922e19793a8a195d4d5',
  'system/dark/android': '16ac570af0dce3176736f6386091829855e5da5a49884ff25b9d9393bfaf2a61',
  'system/light/windows': '7cce19c9640532b9690dea38cbfe757197b6ff3636c2b0061c0c222b823187ab',
  'system/light/macOS': '5067852a36670929f63209fcf46be74bfe5dea95dbfa4558f51d845c4716b8e8',
  'system/light/android': '2ca1b922a406016c6bf2cfa960ec5eb3b46a4ad42bec6dad9762b4b4aee03fa2',
  '__stylesForBrightness__': '004e75511d16e6f79bdc53335ad415385dbc16436ac188f8f07f9a9ddcf5fabb',
  '__grungePaletteDirect__': '036e6cde02f9864150d7982031475c1d93f7648f28dd5df85134175c525511b0',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('verifies all 96 preset x brightness x platform snapshots', (
    tester,
  ) async {
    expect(AppStyle.values, hasLength(16));
    expect(Brightness.values, hasLength(2));
    expect(_supportedPlatforms, hasLength(3));

    final actualDigests = <String, String>{};
    for (final style in AppStyle.values) {
      for (final brightness in Brightness.values) {
        final perPlatform = <TargetPlatform, Map<String, Object?>>{};
        for (final platform in _supportedPlatforms) {
          final key = '${style.name}/${brightness.name}/${platform.name}';
          final snapshot = _captureThemeSnapshot(style, brightness, platform);
          perPlatform[platform] = snapshot;
          final digest = sha256.convert(utf8.encode(jsonEncode(snapshot))).toString();
          actualDigests[key] = digest;
        }

        // Neutral surface colors, extensions, shapes, and typography must stay
        // identical across Windows, macOS, and Android.
        final win = perPlatform[TargetPlatform.windows]!;
        for (final platform in [TargetPlatform.macOS, TargetPlatform.android]) {
          final other = perPlatform[platform]!;
          expect(other['colorScheme'], equals(win['colorScheme']), reason: '${style.name}/${brightness.name}/${platform.name} colorScheme');
          expect(other['layeredSurfaces'], equals(win['layeredSurfaces']), reason: '${style.name}/${brightness.name}/${platform.name} layeredSurfaces');
          expect(other['textTheme'], equals(win['textTheme']), reason: '${style.name}/${brightness.name}/${platform.name} textTheme');
          expect(other['primaryTextTheme'], equals(win['primaryTextTheme']), reason: '${style.name}/${brightness.name}/${platform.name} primaryTextTheme');
          expect(other['shapes'], equals(win['shapes']), reason: '${style.name}/${brightness.name}/${platform.name} shapes');
          expect(other['appThemeExtension'], equals(win['appThemeExtension']), reason: '${style.name}/${brightness.name}/${platform.name} appThemeExtension');
          expect(other['promptSemanticColors'], equals(win['promptSemanticColors']), reason: '${style.name}/${brightness.name}/${platform.name} promptSemanticColors');
          expect(other['pageTransitions'], equals(win['pageTransitions']), reason: '${style.name}/${brightness.name}/${platform.name} pageTransitions');
        }
      }
    }

    expect(actualDigests, hasLength(96));

    // Brightness filtering helpers parity.
    final brightnessMap = <String, List<String>>{
      for (final b in Brightness.values)
        b.name: AppTheme.stylesForBrightness(b).map((s) => s.name).toList(),
    };
    final grungeSnapshot = <String, Object?>{
      'supportsDarkMode': const GrungePalette().supportsDarkMode,
      'lightScheme': _serializeColorScheme(const GrungePalette().lightScheme),
      'darkScheme': _serializeColorScheme(const GrungePalette().darkScheme),
    };
    actualDigests['__stylesForBrightness__'] = sha256
        .convert(utf8.encode(jsonEncode(brightnessMap)))
        .toString();
    actualDigests['__grungePaletteDirect__'] = sha256
        .convert(utf8.encode(jsonEncode(grungeSnapshot)))
        .toString();

    expect(actualDigests.keys.toSet(), equals(_expectedPresetDigests.keys.toSet()));
    final mismatches = <String>[];
    for (final entry in _expectedPresetDigests.entries) {
      final actual = actualDigests[entry.key];
      if (actual != entry.value) {
        mismatches.add('${entry.key}: expected ${entry.value}, got $actual');
      }
    }
    expect(mismatches, isEmpty, reason: 'Mismatched theme snapshots:\n${mismatches.join('\n')}');
  });

  testWidgets('page transitions honor preset motion curves and disableAnimations across all 96 configs', (tester) async {
    const child = SizedBox(key: ValueKey('transition-child'));
    final route = MaterialPageRoute<void>(builder: (_) => child);
    final animation = AnimationController(vsync: tester, value: 0.5);
    final secondary = AnimationController(vsync: tester, value: 0.0);
    addTearDown(animation.dispose);
    addTearDown(secondary.dispose);

    for (final style in AppStyle.values) {
      for (final brightness in Brightness.values) {
        final baseTheme = AppTheme.getTheme(style, brightness);
        final ext = baseTheme.extension<AppThemeExtension>()!;
        for (final platform in _supportedPlatforms) {
          final theme = baseTheme.copyWith(platform: platform);
          final builder = theme.pageTransitionsTheme.builders[platform];
          expect(builder, isNotNull, reason: '${style.name}/${brightness.name}/${platform.name}');

          // Animated mode produces FadeTransition + SlideTransition using preset curves.
          late Widget animatedResult;
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Builder(
                  builder: (context) {
                    animatedResult = builder!.buildTransitions(
                      route,
                      context,
                      animation,
                      secondary,
                      child,
                    );
                    return animatedResult;
                  },
                ),
              ),
            ),
          );
          expect(animatedResult, isA<FadeTransition>());
          final fade = animatedResult as FadeTransition;
          final curved = fade.opacity as CurvedAnimation;
          expect(curved.curve, equals(ext.enterCurve));
          expect(curved.reverseCurve, equals(ext.exitCurve));
          expect(fade.child, isA<SlideTransition>());

          // Reduced motion returns child directly.
          late Widget reducedResult;
          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Builder(
                  builder: (context) {
                    reducedResult = builder!.buildTransitions(
                      route,
                      context,
                      animation,
                      secondary,
                      child,
                    );
                    return reducedResult;
                  },
                ),
              ),
            ),
          );
          expect(identical(reducedResult, child), isTrue);
        }
      }
    }
  });

  testWidgets(
    'custom system font override propagates consistently across all 16 presets',
    (tester) async {
    const customFont = FontConfig(
      displayName: 'Custom Test',
      fontFamily: 'CustomTestFont',
      source: FontSource.system,
    );
    for (final style in AppStyle.values) {
      for (final brightness in Brightness.values) {
        final themed = AppTheme.getTheme(style, brightness, fontConfig: customFont);
        expect(themed.textTheme.bodyMedium?.fontFamily, 'CustomTestFont');
        expect(themed.primaryTextTheme.bodyMedium?.fontFamily, 'CustomTestFont');
        expect(themed.tooltipTheme.textStyle?.fontFamily, 'CustomTestFont');
        expect(themed.chipTheme.labelStyle?.fontFamily, 'CustomTestFont');
        expect(themed.chipTheme.secondaryLabelStyle?.fontFamily, 'CustomTestFont');
      }
    }
  });
}

Map<String, Object?> _captureThemeSnapshot(
  AppStyle style,
  Brightness brightness,
  TargetPlatform platform,
) {
  debugDefaultTargetPlatformOverride = platform;
  try {
    final theme = AppTheme.getTheme(style, brightness).copyWith(platform: platform);
    final cs = theme.colorScheme;
    final appExt = theme.extension<AppThemeExtension>()!;
    final promptExt = theme.extension<PromptSemanticColors>()!;
    return <String, Object?>{
      'metadata': <String, Object?>{
        'name': style.name,
        'displayName': style.displayName,
        'description': style.description,
        'supportsLightMode': style.supportsLightMode,
        'supportsDarkMode': style.supportsDarkMode,
        'supportsRequestedBrightness': style.supportsBrightness(brightness),
      },
      'core': <String, Object?>{
        'useMaterial3': theme.useMaterial3,
        'brightness': theme.brightness.name,
        'platform': theme.platform.name,
        'materialTapTargetSize': theme.materialTapTargetSize.name,
        'dividerColor': _colorHex(theme.dividerColor),
        'dividerTheme': <String, Object?>{
          'color': _colorHex(theme.dividerTheme.color),
          'thickness': theme.dividerTheme.thickness,
          'space': theme.dividerTheme.space,
        },
        'iconTheme': <String, Object?>{
          'color': _colorHex(theme.iconTheme.color),
          'size': theme.iconTheme.size,
        },
        'iconButtonMinSize': _sizeJson(
          theme.iconButtonTheme.style?.minimumSize?.resolve(const <WidgetState>{}),
        ),
        'sliderTickMarkShape': theme.sliderTheme.tickMarkShape.runtimeType.toString(),
      },
      'colorScheme': _serializeColorScheme(cs),
      'layeredSurfaces': <String, Object?>{
        'section': _colorHex(sectionSurfaceColor(cs)),
        'control': _colorHex(controlSurfaceColor(cs)),
        'overlay': _colorHex(overlaySurfaceColor(cs)),
        'inputDefault': _colorHex(inputSurfaceFillColor(cs)),
        'inputProminent': _colorHex(inputSurfaceFillColor(cs, prominent: true)),
      },
      'textTheme': _serializeTextTheme(theme.textTheme),
      'primaryTextTheme': _serializeTextTheme(theme.primaryTextTheme),
      'shapes': <String, Object?>{
        'cardTheme': <String, Object?>{
          'shape': _serializeShape(theme.cardTheme.shape),
          'elevation': theme.cardTheme.elevation,
          'color': _colorHex(theme.cardTheme.color),
          'surfaceTintColor': _colorHex(theme.cardTheme.surfaceTintColor),
          'shadowColor': _colorHex(theme.cardTheme.shadowColor),
          'margin': _edgeInsetsJson(theme.cardTheme.margin),
        },
        'elevatedButton': _serializeButtonStyle(theme.elevatedButtonTheme.style),
        'filledButton': _serializeButtonStyle(theme.filledButtonTheme.style),
        'outlinedButton': _serializeButtonStyle(theme.outlinedButtonTheme.style),
        'textButton': _serializeButtonStyle(theme.textButtonTheme.style),
        'inputDecoration': <String, Object?>{
          'filled': theme.inputDecorationTheme.filled,
          'fillColor': _colorHex(theme.inputDecorationTheme.fillColor),
          'border': _serializeInputBorder(theme.inputDecorationTheme.border),
          'enabledBorder': _serializeInputBorder(theme.inputDecorationTheme.enabledBorder),
          'disabledBorder': _serializeInputBorder(theme.inputDecorationTheme.disabledBorder),
          'focusedBorder': _serializeInputBorder(theme.inputDecorationTheme.focusedBorder),
          'errorBorder': _serializeInputBorder(theme.inputDecorationTheme.errorBorder),
          'focusedErrorBorder': _serializeInputBorder(theme.inputDecorationTheme.focusedErrorBorder),
          'hintStyle': _serializeTextStyle(theme.inputDecorationTheme.hintStyle),
          'contentPadding': _edgeInsetsJson(theme.inputDecorationTheme.contentPadding),
        },
        'dropdownMenu': _serializeMenuStyle(theme.dropdownMenuTheme.menuStyle),
        'popupMenu': <String, Object?>{
          'shape': _serializeShape(theme.popupMenuTheme.shape),
          'color': _colorHex(theme.popupMenuTheme.color),
          'elevation': theme.popupMenuTheme.elevation,
          'shadowColor': _colorHex(theme.popupMenuTheme.shadowColor),
          'surfaceTintColor': _colorHex(theme.popupMenuTheme.surfaceTintColor),
        },
        'menuTheme': _serializeMenuStyle(theme.menuTheme.style),
        'menuButton': _serializeButtonStyle(theme.menuButtonTheme.style),
        'dialog': <String, Object?>{
          'shape': _serializeShape(theme.dialogTheme.shape),
          'backgroundColor': _colorHex(theme.dialogTheme.backgroundColor),
          'elevation': theme.dialogTheme.elevation,
          'shadowColor': _colorHex(theme.dialogTheme.shadowColor),
          'surfaceTintColor': _colorHex(theme.dialogTheme.surfaceTintColor),
        },
        'bottomSheet': <String, Object?>{
          'shape': _serializeShape(theme.bottomSheetTheme.shape),
          'backgroundColor': _colorHex(theme.bottomSheetTheme.backgroundColor),
          'elevation': theme.bottomSheetTheme.elevation,
          'shadowColor': _colorHex(theme.bottomSheetTheme.shadowColor),
          'surfaceTintColor': _colorHex(theme.bottomSheetTheme.surfaceTintColor),
        },
        'chip': <String, Object?>{
          'shape': _serializeShape(theme.chipTheme.shape),
          'side': _borderSideJson(theme.chipTheme.side),
          'backgroundColor': _colorHex(theme.chipTheme.backgroundColor),
          'selectedColor': _colorHex(theme.chipTheme.selectedColor),
          'surfaceTintColor': _colorHex(theme.chipTheme.surfaceTintColor),
          'labelStyle': _serializeTextStyle(theme.chipTheme.labelStyle),
          'secondaryLabelStyle': _serializeTextStyle(theme.chipTheme.secondaryLabelStyle),
          'checkmarkColor': _colorHex(theme.chipTheme.checkmarkColor),
        },
        'tooltip': <String, Object?>{
          'decoration': _serializeDecoration(theme.tooltipTheme.decoration),
          'textStyle': _serializeTextStyle(theme.tooltipTheme.textStyle),
          'padding': _edgeInsetsJson(theme.tooltipTheme.padding),
          'waitDurationMs': theme.tooltipTheme.waitDuration?.inMilliseconds,
        },
      },
      'pageTransitions': <String, Object?>{
        'platforms': (theme.pageTransitionsTheme.builders.keys.map((p) => p.name).toList()..sort()),
        'builderForPlatform': theme.pageTransitionsTheme.builders[platform].runtimeType.toString(),
      },
      'appThemeExtension': <String, Object?>{
        'borderColor': _colorHex(appExt.borderColor),
        'dividerColor': _colorHex(appExt.dividerColor),
        'dividerThickness': appExt.dividerThickness,
        'useDivider': appExt.useDivider,
        'controlRadius': appExt.controlRadius,
        'cardRadius': appExt.cardRadius,
        'dialogRadius': appExt.dialogRadius,
        'menuRadius': appExt.menuRadius,
        'fastDurationMs': appExt.fastDuration.inMilliseconds,
        'normalDurationMs': appExt.normalDuration.inMilliseconds,
        'slowDurationMs': appExt.slowDuration.inMilliseconds,
        'standardCurve': _sampleCurve(appExt.standardCurve),
        'enterCurve': _sampleCurve(appExt.enterCurve),
        'exitCurve': _sampleCurve(appExt.exitCurve),
      },
      'promptSemanticColors': <String, Object?>{
        'mainPrompt': _colorHex(promptExt.mainPrompt),
        'positiveQuality': _colorHex(promptExt.positiveQuality),
        'negativeQuality': _colorHex(promptExt.negativeQuality),
        'positiveFixedTag': _colorHex(promptExt.positiveFixedTag),
        'negativeFixedTag': _colorHex(promptExt.negativeFixedTag),
        'positivePrompt': _colorHex(promptExt.positivePrompt),
        'negativePrompt': _colorHex(promptExt.negativePrompt),
        'fixedTag': _colorHex(promptExt.fixedTag),
      },
    };
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }
}

Map<String, Object?> _serializeColorScheme(ColorScheme cs) => <String, Object?>{
  'brightness': cs.brightness.name,
  'primary': _colorHex(cs.primary),
  'onPrimary': _colorHex(cs.onPrimary),
  'primaryContainer': _colorHex(cs.primaryContainer),
  'onPrimaryContainer': _colorHex(cs.onPrimaryContainer),
  'primaryFixed': _colorHex(cs.primaryFixed),
  'primaryFixedDim': _colorHex(cs.primaryFixedDim),
  'onPrimaryFixed': _colorHex(cs.onPrimaryFixed),
  'onPrimaryFixedVariant': _colorHex(cs.onPrimaryFixedVariant),
  'secondary': _colorHex(cs.secondary),
  'onSecondary': _colorHex(cs.onSecondary),
  'secondaryContainer': _colorHex(cs.secondaryContainer),
  'onSecondaryContainer': _colorHex(cs.onSecondaryContainer),
  'secondaryFixed': _colorHex(cs.secondaryFixed),
  'secondaryFixedDim': _colorHex(cs.secondaryFixedDim),
  'onSecondaryFixed': _colorHex(cs.onSecondaryFixed),
  'onSecondaryFixedVariant': _colorHex(cs.onSecondaryFixedVariant),
  'tertiary': _colorHex(cs.tertiary),
  'onTertiary': _colorHex(cs.onTertiary),
  'tertiaryContainer': _colorHex(cs.tertiaryContainer),
  'onTertiaryContainer': _colorHex(cs.onTertiaryContainer),
  'tertiaryFixed': _colorHex(cs.tertiaryFixed),
  'tertiaryFixedDim': _colorHex(cs.tertiaryFixedDim),
  'onTertiaryFixed': _colorHex(cs.onTertiaryFixed),
  'onTertiaryFixedVariant': _colorHex(cs.onTertiaryFixedVariant),
  'error': _colorHex(cs.error),
  'onError': _colorHex(cs.onError),
  'errorContainer': _colorHex(cs.errorContainer),
  'onErrorContainer': _colorHex(cs.onErrorContainer),
  'surface': _colorHex(cs.surface),
  'onSurface': _colorHex(cs.onSurface),
  'surfaceDim': _colorHex(cs.surfaceDim),
  'surfaceBright': _colorHex(cs.surfaceBright),
  'surfaceContainerLowest': _colorHex(cs.surfaceContainerLowest),
  'surfaceContainerLow': _colorHex(cs.surfaceContainerLow),
  'surfaceContainer': _colorHex(cs.surfaceContainer),
  'surfaceContainerHigh': _colorHex(cs.surfaceContainerHigh),
  'surfaceContainerHighest': _colorHex(cs.surfaceContainerHighest),
  'onSurfaceVariant': _colorHex(cs.onSurfaceVariant),
  'outline': _colorHex(cs.outline),
  'outlineVariant': _colorHex(cs.outlineVariant),
  'shadow': _colorHex(cs.shadow),
  'scrim': _colorHex(cs.scrim),
  'inverseSurface': _colorHex(cs.inverseSurface),
  'onInverseSurface': _colorHex(cs.onInverseSurface),
  'inversePrimary': _colorHex(cs.inversePrimary),
  'surfaceTint': _colorHex(cs.surfaceTint),
};

Map<String, Object?> _serializeTextTheme(TextTheme tt) => <String, Object?>{
  'displayLarge': _serializeTextStyle(tt.displayLarge),
  'displayMedium': _serializeTextStyle(tt.displayMedium),
  'displaySmall': _serializeTextStyle(tt.displaySmall),
  'headlineLarge': _serializeTextStyle(tt.headlineLarge),
  'headlineMedium': _serializeTextStyle(tt.headlineMedium),
  'headlineSmall': _serializeTextStyle(tt.headlineSmall),
  'titleLarge': _serializeTextStyle(tt.titleLarge),
  'titleMedium': _serializeTextStyle(tt.titleMedium),
  'titleSmall': _serializeTextStyle(tt.titleSmall),
  'bodyLarge': _serializeTextStyle(tt.bodyLarge),
  'bodyMedium': _serializeTextStyle(tt.bodyMedium),
  'bodySmall': _serializeTextStyle(tt.bodySmall),
  'labelLarge': _serializeTextStyle(tt.labelLarge),
  'labelMedium': _serializeTextStyle(tt.labelMedium),
  'labelSmall': _serializeTextStyle(tt.labelSmall),
};

Map<String, Object?>? _serializeTextStyle(TextStyle? style) {
  if (style == null) return null;
  return <String, Object?>{
    'fontFamily': style.fontFamily,
    'fontSize': style.fontSize,
    'fontWeight': style.fontWeight?.value,
    'letterSpacing': style.letterSpacing,
    'color': _colorHex(style.color),
  };
}

Map<String, Object?>? _serializeShape(ShapeBorder? shape) {
  if (shape == null) return null;
  if (shape is RoundedRectangleBorder) {
    final resolved = shape.borderRadius.resolve(TextDirection.ltr);
    return <String, Object?>{
      'type': 'RoundedRectangleBorder',
      'topLeft': [resolved.topLeft.x, resolved.topLeft.y],
      'topRight': [resolved.topRight.x, resolved.topRight.y],
      'bottomRight': [resolved.bottomRight.x, resolved.bottomRight.y],
      'bottomLeft': [resolved.bottomLeft.x, resolved.bottomLeft.y],
      'side': _borderSideJson(shape.side),
    };
  }
  if (shape is StadiumBorder) {
    return <String, Object?>{
      'type': 'StadiumBorder',
      'side': _borderSideJson(shape.side),
    };
  }
  return <String, Object?>{'type': shape.runtimeType.toString()};
}

Map<String, Object?>? _serializeInputBorder(InputBorder? border) {
  if (border == null) return null;
  if (border is OutlineInputBorder) {
    return <String, Object?>{
      'type': 'OutlineInputBorder',
      'topLeft': [border.borderRadius.topLeft.x, border.borderRadius.topLeft.y],
      'topRight': [border.borderRadius.topRight.x, border.borderRadius.topRight.y],
      'bottomRight': [border.borderRadius.bottomRight.x, border.borderRadius.bottomRight.y],
      'bottomLeft': [border.borderRadius.bottomLeft.x, border.borderRadius.bottomLeft.y],
      'side': _borderSideJson(border.borderSide),
    };
  }
  return <String, Object?>{'type': border.runtimeType.toString()};
}

Map<String, Object?>? _serializeButtonStyle(ButtonStyle? style) {
  if (style == null) return null;
  const normal = <WidgetState>{};
  const disabled = <WidgetState>{WidgetState.disabled};
  return <String, Object?>{
    'shape': _serializeShape(style.shape?.resolve(normal)),
    'side': _borderSideJson(style.side?.resolve(normal)),
    'elevation': style.elevation?.resolve(normal),
    'shadowColor': _colorHex(style.shadowColor?.resolve(normal)),
    'foregroundColor': _colorHex(style.foregroundColor?.resolve(normal)),
    'backgroundColor': _colorHex(style.backgroundColor?.resolve(normal)),
    'disabledBackgroundColor': _colorHex(style.backgroundColor?.resolve(disabled)),
    'padding': _edgeInsetsJson(style.padding?.resolve(normal)),
  };
}

Map<String, Object?>? _serializeMenuStyle(MenuStyle? style) {
  if (style == null) return null;
  const normal = <WidgetState>{};
  return <String, Object?>{
    'shape': _serializeShape(style.shape?.resolve(normal)),
    'backgroundColor': _colorHex(style.backgroundColor?.resolve(normal)),
    'elevation': style.elevation?.resolve(normal),
    'shadowColor': _colorHex(style.shadowColor?.resolve(normal)),
    'surfaceTintColor': _colorHex(style.surfaceTintColor?.resolve(normal)),
  };
}

Map<String, Object?>? _serializeDecoration(Decoration? decoration) {
  if (decoration is BoxDecoration) {
    final radius = decoration.borderRadius?.resolve(TextDirection.ltr);
    return <String, Object?>{
      'type': 'BoxDecoration',
      'color': _colorHex(decoration.color),
      'borderRadius': radius == null
          ? null
          : [
              radius.topLeft.x,
              radius.topRight.x,
              radius.bottomRight.x,
              radius.bottomLeft.x,
            ],
      'shadows': decoration.boxShadow
          ?.map(
            (s) => <String, Object?>{
              'color': _colorHex(s.color),
              'blurRadius': s.blurRadius,
              'offset': [s.offset.dx, s.offset.dy],
            },
          )
          .toList(),
    };
  }
  return decoration == null ? null : <String, Object?>{'type': decoration.runtimeType.toString()};
}

Map<String, Object?>? _borderSideJson(BorderSide? side) {
  if (side == null) return null;
  return <String, Object?>{
    'color': _colorHex(side.color),
    'width': side.width,
    'style': side.style.name,
  };
}

List<double>? _edgeInsetsJson(EdgeInsetsGeometry? insets) {
  if (insets == null) return null;
  final resolved = insets.resolve(TextDirection.ltr);
  return [resolved.left, resolved.top, resolved.right, resolved.bottom];
}

List<double>? _sizeJson(Size? size) => size == null ? null : [size.width, size.height];

String? _colorHex(Color? color) =>
    color?.toARGB32().toRadixString(16).padLeft(8, '0');

List<String> _sampleCurve(Curve curve) => <String>[
  for (final t in const [0.1, 0.25, 0.5, 0.75, 0.9])
    curve.transform(t).toStringAsFixed(6),
];
