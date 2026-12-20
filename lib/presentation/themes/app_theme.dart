import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../providers/font_provider.dart';
import 'specs/theme_preset_specs.dart';

/// 风格类型枚举 - 16 套主题
enum AppStyle {
  // 8 套新设计主题
  grungeCollage, // 拼贴朋克 (默认)
  boldRetro, // 复古现代主义
  fluidSaturated, // 流体饱和
  materialYou, // Material You
  flatDesign, // 扁平设计
  handDrawn, // 手绘风格
  midnightEditorial, // 午夜编辑
  zenMinimalist, // 禅意极简
  // 8 套重构主题 (原 styles/ 目录)
  minimalGlass, // 原 herdingStyle - 金黄深青层叠
  neoDark, // 原 linearStyle - Linear 风格
  proAi, // 原 invokeStyle - InvokeAI 风格
  social, // 原 discordStyle - Discord 风格
  retroWave, // 原 cassetteFuturism - 复古未来
  brutalist, // 原 motorolaFixBeeper - LCD 电子
  appleLight, // 原 pureLight - 纯净白
  system, // 跟随系统
}

const _presetSpecs = <AppStyle, ThemePresetSpec>{
  AppStyle.grungeCollage: grungeCollagePresetSpec,
  AppStyle.boldRetro: boldRetroPresetSpec,
  AppStyle.fluidSaturated: fluidSaturatedPresetSpec,
  AppStyle.materialYou: materialYouPresetSpec,
  AppStyle.flatDesign: flatDesignPresetSpec,
  AppStyle.handDrawn: handDrawnPresetSpec,
  AppStyle.midnightEditorial: midnightEditorialPresetSpec,
  AppStyle.zenMinimalist: zenMinimalistPresetSpec,
  AppStyle.minimalGlass: minimalGlassPresetSpec,
  AppStyle.neoDark: neoDarkPresetSpec,
  AppStyle.proAi: proAiPresetSpec,
  AppStyle.social: socialPresetSpec,
  AppStyle.retroWave: retroWavePresetSpec,
  AppStyle.brutalist: brutalistPresetSpec,
  AppStyle.appleLight: appleLightPresetSpec,
  AppStyle.system: systemPresetSpec,
};

extension AppStyleExtension on AppStyle {
  ThemePresetSpec get _spec => _presetSpecs[this]!;

  String get displayName => _spec.displayName;
  String get description => _spec.description;
  bool get supportsLightMode => _spec.supportsLightMode;
  bool get supportsDarkMode => _spec.supportsDarkMode;
  bool supportsBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? supportsDarkMode : supportsLightMode;
}

/// 应用主题管理器
class AppTheme {
  AppTheme._();

  static List<AppStyle> stylesForBrightness(Brightness brightness) =>
      AppStyle.values
          .where((style) => style.supportsBrightness(brightness))
          .toList(growable: false);

  /// 延迟构建缓存：仅在首次访问对应预设与亮度时初始化字体与样式。
  static final _themeBuilders = <AppStyle, _ThemeBuilder>{
    for (final entry in _presetSpecs.entries)
      entry.key: _ThemeBuilder(entry.value),
  };

  /// 获取指定风格的主题
  ///
  /// [fontConfig] 为 null 或系统默认时，保留主题原生字体；
  /// 有值时用用户选择覆盖主题字体。
  static ThemeData getTheme(
    AppStyle style,
    Brightness brightness, {
    FontConfig? fontConfig,
  }) {
    final builder = _themeBuilders[style]!;
    final baseTheme = brightness == Brightness.light
        ? builder.light
        : builder.dark;

    // 使用主题原生字体
    if (fontConfig == null || fontConfig.fontFamily.isEmpty) {
      return baseTheme.copyWith(
        tooltipTheme: _buildTooltipTheme(baseTheme, null),
      );
    }

    // 应用用户选择的字体
    return _applyFontConfig(baseTheme, fontConfig);
  }

  /// 应用字体配置到主题
  static ThemeData _applyFontConfig(
    ThemeData baseTheme,
    FontConfig fontConfig,
  ) {
    final result = switch (fontConfig.source) {
      FontSource.google => _buildGoogleFontTheme(
        baseTheme,
        fontConfig.fontFamily,
      ),
      FontSource.system => (
        baseTheme.textTheme.apply(fontFamily: fontConfig.fontFamily),
        baseTheme.primaryTextTheme.apply(fontFamily: fontConfig.fontFamily),
        fontConfig.fontFamily,
      ),
    };

    if (result == null) {
      return baseTheme.copyWith(
        tooltipTheme: _buildTooltipTheme(baseTheme, null),
      );
    }

    final (textTheme, primaryTextTheme, tooltipFontFamily) = result;

    return baseTheme.copyWith(
      textTheme: textTheme,
      primaryTextTheme: primaryTextTheme,
      tooltipTheme: _buildTooltipTheme(baseTheme, tooltipFontFamily),
      chipTheme: _applyFontToChipTheme(baseTheme.chipTheme, textTheme),
    );
  }

  /// 把用户字体同步到 Chip 的标签样式。
  ///
  /// Chip 对 `labelStyle` / `secondaryLabelStyle` 是"有则取之"而非合并：
  /// 主题一旦设了这两项，就不会再回退到 `textTheme.labelLarge`，
  /// 因此仅更新 textTheme 不足以让 Chip 跟随用户选择的字体。
  static ChipThemeData _applyFontToChipTheme(
    ChipThemeData chipTheme,
    TextTheme textTheme,
  ) {
    final fontFamily = textTheme.labelLarge?.fontFamily;
    if (fontFamily == null) return chipTheme;
    return chipTheme.copyWith(
      labelStyle: chipTheme.labelStyle?.copyWith(fontFamily: fontFamily),
      secondaryLabelStyle: chipTheme.secondaryLabelStyle?.copyWith(
        fontFamily: fontFamily,
      ),
    );
  }

  /// 构建 Google Font 主题，返回 null 如果字体无效
  static (TextTheme textTheme, TextTheme primaryTextTheme, String? fontFamily)?
  _buildGoogleFontTheme(ThemeData baseTheme, String fontName) {
    try {
      final fontFamily = GoogleFonts.getFont(fontName).fontFamily;
      return (
        _applyGoogleFont(baseTheme.textTheme, fontName),
        _applyGoogleFont(baseTheme.primaryTextTheme, fontName),
        fontFamily,
      );
    } catch (e) {
      return null;
    }
  }

  /// 使用 Google Font 应用到 TextTheme
  static TextTheme _applyGoogleFont(TextTheme base, String fontName) {
    final fontFamily = GoogleFonts.getFont(fontName).fontFamily;

    TextStyle? applyFont(TextStyle? style) =>
        style?.copyWith(fontFamily: fontFamily);

    return base.copyWith(
      displayLarge: applyFont(base.displayLarge),
      displayMedium: applyFont(base.displayMedium),
      displaySmall: applyFont(base.displaySmall),
      headlineLarge: applyFont(base.headlineLarge),
      headlineMedium: applyFont(base.headlineMedium),
      headlineSmall: applyFont(base.headlineSmall),
      titleLarge: applyFont(base.titleLarge),
      titleMedium: applyFont(base.titleMedium),
      titleSmall: applyFont(base.titleSmall),
      bodyLarge: applyFont(base.bodyLarge),
      bodyMedium: applyFont(base.bodyMedium),
      bodySmall: applyFont(base.bodySmall),
      labelLarge: applyFont(base.labelLarge),
      labelMedium: applyFont(base.labelMedium),
      labelSmall: applyFont(base.labelSmall),
    );
  }

  /// 保留主题预设的浮层样式，仅同步用户字体。
  static TooltipThemeData _buildTooltipTheme(
    ThemeData baseTheme,
    String? fontFamily,
  ) {
    final tooltipTheme = baseTheme.tooltipTheme;
    return tooltipTheme.copyWith(
      textStyle: (tooltipTheme.textStyle ?? baseTheme.textTheme.bodySmall)
          ?.copyWith(fontFamily: fontFamily),
      padding:
          tooltipTheme.padding ??
          const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      waitDuration:
          tooltipTheme.waitDuration ?? const Duration(milliseconds: 500),
    );
  }
}

class _ThemeBuilder {
  _ThemeBuilder(this._spec);

  final ThemePresetSpec _spec;

  // Only the selected preset and brightness should initialize fonts and styles.
  late final ThemeData light = _spec.buildTheme(Brightness.light);
  late final ThemeData dark = _spec.buildTheme(Brightness.dark);
}
