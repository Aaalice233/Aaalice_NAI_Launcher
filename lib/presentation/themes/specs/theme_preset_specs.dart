/// Declarative const specifications for all 16 application theme presets.
library;

import 'package:flutter/material.dart';
import 'package:nai_launcher/presentation/themes/core/theme_composer.dart';
import 'package:nai_launcher/presentation/themes/specs/theme_module_specs.dart';
import 'package:nai_launcher/presentation/themes/specs/theme_palette_specs.dart';

/// Complete const metadata + module composition spec for a single theme preset.
@immutable
class ThemePresetSpec {
  const ThemePresetSpec({
    required this.displayName,
    required this.description,
    required this.supportsLightMode,
    required this.supportsDarkMode,
    required this.composer,
  });

  final String displayName;
  final String description;
  final bool supportsLightMode;
  final bool supportsDarkMode;
  final ThemeComposer composer;

  ThemeData buildTheme(Brightness brightness) =>
      composer.buildTheme(brightness);
}

const grungeCollagePresetSpec = ThemePresetSpec(
  displayName: 'Grunge Collage',
  description: '复古拼贴风格 - 高对比色块与错位排版的朋克美学',
  supportsLightMode: true,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: grungePaletteSpec,
    typography: grungeTypographySpec,
    shape: standardShapeSpec,
    motion: jitterMotionSpec,
  ),
);

const boldRetroPresetSpec = ThemePresetSpec(
  displayName: 'Bold Retro',
  description: '复古现代主义风格 - 温暖的红黄蓝配色，怀旧而不失现代感',
  supportsLightMode: true,
  supportsDarkMode: false,
  composer: ThemeComposer(
    color: retroPaletteSpec,
    typography: retroTypographySpec,
    shape: standardShapeSpec,
    motion: snappyMotionSpec,
  ),
);

const fluidSaturatedPresetSpec = ThemePresetSpec(
  displayName: 'Fluid Saturated',
  description: '流体饱和风格 - 大圆角、饱和色彩与渐进色面的未来感设计',
  supportsLightMode: true,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: fluidPaletteSpec,
    typography: interTypographySpec,
    shape: fluidShapeSpec,
    motion: zenMotionSpec,
  ),
);

const materialYouPresetSpec = ThemePresetSpec(
  displayName: 'Material You',
  description: 'Material Design 3 - Google 最新设计语言，圆润的形状与和谐的色彩',
  supportsLightMode: true,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: materialYouPaletteSpec,
    typography: materialTypographySpec,
    shape: pillShapeSpec,
    motion: materialMotionSpec,
  ),
);

const flatDesignPresetSpec = ThemePresetSpec(
  displayName: 'Flat Design',
  description: '扁平设计风格 - 锐利转角与纯色块的简约美学',
  supportsLightMode: true,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: flatPaletteSpec,
    typography: flatTypographySpec,
    shape: sharpShapeSpec,
    motion: snappyMotionSpec,
  ),
);

const handDrawnPresetSpec = ThemePresetSpec(
  displayName: 'Hand-Drawn',
  description: '手绘风格 - 非对称轮廓与可爱手写字体的温馨设计',
  supportsLightMode: true,
  supportsDarkMode: false,
  composer: ThemeComposer(
    color: handDrawnPaletteSpec,
    typography: handDrawnTypographySpec,
    shape: wobblyShapeSpec,
    motion: jitterMotionSpec,
  ),
);

const midnightEditorialPresetSpec = ThemePresetSpec(
  displayName: 'Midnight Editorial',
  description: '午夜编辑风格 - 深黑背景配珊瑚色点缀，杂志般的优雅排版',
  supportsLightMode: true,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: editorialPaletteSpec,
    typography: interTypographySpec,
    shape: standardShapeSpec,
    motion: zenMotionSpec,
  ),
);

const zenMinimalistPresetSpec = ThemePresetSpec(
  displayName: 'Zen Minimalist',
  description: '禅意极简风格 - 柔和蓝色调、大量留白、平静冥想的设计哲学',
  supportsLightMode: true,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: zenPaletteSpec,
    typography: zenTypographySpec,
    shape: standardShapeSpec,
    motion: zenMotionSpec,
  ),
);

const minimalGlassPresetSpec = ThemePresetSpec(
  displayName: 'Minimal Layered',
  description: '金黄与深青的现代层叠风格',
  supportsLightMode: false,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: minimalGlassPaletteSpec,
    typography: materialTypographySpec,
    shape: standardShapeSpec,
    motion: zenMotionSpec,
  ),
);

const neoDarkPresetSpec = ThemePresetSpec(
  displayName: 'Neo Dark',
  description: 'Linear 风格极简深色主题，干净利落',
  supportsLightMode: false,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: neoDarkPaletteSpec,
    typography: materialTypographySpec,
    shape: sharpShapeSpec,
    motion: snappyMotionSpec,
  ),
);

const proAiPresetSpec = ThemePresetSpec(
  displayName: 'Pro AI',
  description: '专业 AI 工具风格，淡紫配色',
  supportsLightMode: false,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: proAiPaletteSpec,
    typography: materialTypographySpec,
    shape: standardShapeSpec,
    motion: snappyMotionSpec,
  ),
);

const socialPresetSpec = ThemePresetSpec(
  displayName: 'Social',
  description: '社交应用风格，Blurple 配色',
  supportsLightMode: false,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: socialPaletteSpec,
    typography: materialTypographySpec,
    shape: standardShapeSpec,
    motion: snappyMotionSpec,
  ),
);

const retroWavePresetSpec = ThemePresetSpec(
  displayName: 'Retro Wave',
  description: '复古未来主义风格，温暖的橙青黄配色',
  supportsLightMode: false,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: retroWavePaletteSpec,
    typography: materialTypographySpec,
    shape: standardShapeSpec,
    motion: snappyMotionSpec,
  ),
);

const brutalistPresetSpec = ThemePresetSpec(
  displayName: 'Brutalist',
  description: '复古 LCD 显示器风格，浅色硬朗设计',
  supportsLightMode: true,
  supportsDarkMode: false,
  composer: ThemeComposer(
    color: brutalistPaletteSpec,
    typography: flatTypographySpec,
    shape: sharpShapeSpec,
    motion: snappyMotionSpec,
  ),
);

const appleLightPresetSpec = ThemePresetSpec(
  displayName: 'Apple Light',
  description: '极简浅色主题，iOS 蓝配色',
  supportsLightMode: true,
  supportsDarkMode: false,
  composer: ThemeComposer(
    color: appleLightPaletteSpec,
    typography: materialTypographySpec,
    shape: pillShapeSpec,
    motion: zenMotionSpec,
  ),
);

const systemPresetSpec = ThemePresetSpec(
  displayName: 'System',
  description: '跟随系统亮度自动切换深浅模式',
  supportsLightMode: true,
  supportsDarkMode: true,
  composer: ThemeComposer(
    color: systemPaletteSpec,
    typography: materialTypographySpec,
    shape: standardShapeSpec,
    motion: zenMotionSpec,
  ),
);
