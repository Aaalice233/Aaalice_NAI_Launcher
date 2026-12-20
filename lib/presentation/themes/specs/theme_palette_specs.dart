/// Declarative const color palette specifications for all 16 theme presets.
library;

import 'package:flutter/material.dart';
import 'package:nai_launcher/presentation/themes/core/theme_modules.dart';

/// Const data specification implementing [ColorSchemeModule].
@immutable
class ColorPaletteSpec implements ColorSchemeModule {
  const ColorPaletteSpec({
    required this.lightScheme,
    required this.darkScheme,
    this.supportsDarkMode = true,
  });

  /// Light-only palette where dark mode falls back to [scheme].
  const ColorPaletteSpec.lightOnly(ColorScheme scheme)
    : lightScheme = scheme,
      darkScheme = scheme,
      supportsDarkMode = false;

  /// Dark-only palette where light requests also resolve to [scheme].
  const ColorPaletteSpec.darkOnly(ColorScheme scheme)
    : lightScheme = scheme,
      darkScheme = scheme,
      supportsDarkMode = true;

  @override
  final ColorScheme lightScheme;

  @override
  final ColorScheme darkScheme;

  @override
  final bool supportsDarkMode;
}

/// Grunge Collage (#F0EAD6, #1A1A1A, #DC143C).
const grungePaletteSpec = ColorPaletteSpec(
  lightScheme: ColorScheme.light(
    primary: Color(0xFF1A1A1A),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFE8E4DC),
    onPrimaryContainer: Color(0xFF1A1A1A),
    secondary: Color(0xFFDC143C),
    onSecondary: Colors.white,
    tertiary: Color(0xFF8B4513),
    surface: Color(0xFFF5F5F0),
    onSurface: Color(0xFF1A1A1A),
    onSurfaceVariant: Color(0xFF6B5B4F),
    surfaceContainerHighest: Color(0xFFE8E4D4),
    outline: Color(0xFFD4CFC0),
    error: Color(0xFFDC143C),
  ),
  darkScheme: ColorScheme.dark(
    primary: Color(0xFFF0EAD6),
    onPrimary: Color(0xFF1A1A1A),
    primaryContainer: Color(0xFF5C4A3D),
    onPrimaryContainer: Color(0xFFFFF5EE),
    secondary: Color(0xFFDC143C),
    onSecondary: Colors.white,
    tertiary: Color(0xFFD2691E),
    onTertiary: Color(0xFF281406),
    surface: Color(0xFF1A1A1A),
    onSurface: Color(0xFFF0EAD6),
    onSurfaceVariant: Color(0xFFD4CFC0),
    outline: Color(0xFF525252),
    error: Color(0xFFDC143C),
    onError: Color(0xFFFEF1F4),
    errorContainer: Color(0xFF5C1A1A),
    onErrorContainer: Color(0xFFFFDAD6),
  ),
);

/// Bold Retro (#BC2C2C, #5DA4C9, #FCD758) - light only.
const retroPaletteSpec = ColorPaletteSpec.lightOnly(
  ColorScheme.light(
    primary: Color(0xFFBC2C2C),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFFFE6E6),
    onPrimaryContainer: Color(0xFF5C1616),
    secondary: Color(0xFF5DA4C9),
    onSecondary: Color(0xFF173545),
    tertiary: Color(0xFFFCD758),
    onTertiary: Colors.black,
    surface: Color(0xFFFFFDF5),
    onSurface: Color(0xFF1A1A1A),
    onSurfaceVariant: Color(0xFF6D572C),
    surfaceContainerHighest: Color(0xFFF5F0E6),
    outline: Color(0xFFD6D3D1),
    error: Color(0xFFBA1A1A),
  ),
);

/// Fluid Saturated (#FDE047, #0A0A0A).
const fluidPaletteSpec = ColorPaletteSpec(
  lightScheme: ColorScheme.light(
    primary: Color(0xFFEAB308),
    onPrimary: Colors.black,
    primaryContainer: Color(0xFFFFF8DC),
    onPrimaryContainer: Color(0xFF5C4A00),
    secondary: Color(0xFF0891B2),
    onSecondary: Color(0xFF011418),
    tertiary: Color(0xFFDB2777),
    onTertiary: Colors.white,
    surface: Colors.white,
    onSurface: Colors.black87,
    onSurfaceVariant: Color(0xFF59606D),
    outline: Color(0xFFD1D5DB),
  ),
  darkScheme: ColorScheme.dark(
    primary: Color(0xFFFDE047),
    onPrimary: Colors.black,
    primaryContainer: Color(0xFF5C4A00),
    onPrimaryContainer: Color(0xFFFFF8DC),
    secondary: Color(0xFF22D3EE),
    onSecondary: Colors.black,
    tertiary: Color(0xFFF472B6),
    surface: Color(0xFF1A1A1A),
    onSurface: Colors.white,
    onSurfaceVariant: Color(0xFFA1A1AA),
    surfaceContainerHighest: Color(0xFF0A0A0A),
    outline: Color(0xFF525252),
  ),
);

/// Material You (MD3 #6750A4).
const materialYouPaletteSpec = ColorPaletteSpec(
  lightScheme: ColorScheme.light(
    primary: Color(0xFF6750A4),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFEADDFF),
    onPrimaryContainer: Color(0xFF21005D),
    secondary: Color(0xFF625B71),
    onSecondary: Colors.white,
    secondaryContainer: Color(0xFFE8DEF8),
    onSecondaryContainer: Color(0xFF1D192B),
    tertiary: Color(0xFF7D5260),
    onTertiary: Colors.white,
    tertiaryContainer: Color(0xFFFFD8E4),
    onTertiaryContainer: Color(0xFF31111D),
    surface: Color(0xFFFFFBFE),
    onSurface: Color(0xFF1C1B1F),
    surfaceContainerHighest: Color(0xFFE6E0E9),
    outline: Color(0xFF79747E),
    error: Color(0xFFB3261E),
  ),
  darkScheme: ColorScheme.dark(
    primary: Color(0xFFD0BCFF),
    onPrimary: Color(0xFF381E72),
    primaryContainer: Color(0xFF4F378B),
    onPrimaryContainer: Color(0xFFEADDFF),
    secondary: Color(0xFFCCC2DC),
    onSecondary: Color(0xFF332D41),
    secondaryContainer: Color(0xFF4A4458),
    onSecondaryContainer: Color(0xFFE8DEF8),
    tertiary: Color(0xFFEFB8C8),
    onTertiary: Color(0xFF492532),
    tertiaryContainer: Color(0xFF633B48),
    onTertiaryContainer: Color(0xFFFFD8E4),
    surface: Color(0xFF1C1B1F),
    onSurface: Color(0xFFE6E1E5),
    surfaceContainerHighest: Color(0xFF49454F),
    outline: Color(0xFF938F99),
    error: Color(0xFFF2B8B5),
  ),
);

/// Flat Design (#3B82F6, #FFFFFF).
const flatPaletteSpec = ColorPaletteSpec(
  lightScheme: ColorScheme.light(
    primary: Color(0xFF3B82F6),
    onPrimary: Color(0xFF03183B),
    primaryContainer: Color(0xFFDCE7FF),
    onPrimaryContainer: Color(0xFF0C3170),
    secondary: Color(0xFF10B981),
    onSecondary: Color(0xFF053827),
    tertiary: Color(0xFFF59E0B),
    onTertiary: Colors.black,
    surface: Colors.white,
    onSurface: Color(0xFF1F2937),
    surfaceContainerHighest: Color(0xFFF3F4F6),
    outline: Color(0xFFD1D5DB),
    error: Color(0xFFEF4444),
    onError: Color(0xFF380505),
  ),
  darkScheme: ColorScheme.dark(
    primary: Color(0xFF60A5FA),
    onPrimary: Color(0xFF03336D),
    primaryContainer: Color(0xFF1A3A6E),
    onPrimaryContainer: Color(0xFFDCE7FF),
    secondary: Color(0xFF34D399),
    onSecondary: Color(0xFF064E3B),
    tertiary: Color(0xFFFBBF24),
    surface: Color(0xFF111827),
    onSurface: Color(0xFFF9FAFB),
    surfaceContainerHighest: Color(0xFF1F2937),
    outline: Color(0xFF4B5563),
    error: Color(0xFFF87171),
  ),
);

/// Hand-Drawn (#FDFBF7, #2D2D2D, #FF4D4D) - light only.
const handDrawnPaletteSpec = ColorPaletteSpec.lightOnly(
  ColorScheme.light(
    primary: Color(0xFF2D2D2D),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFE8E4DC),
    onPrimaryContainer: Color(0xFF2D2D2D),
    secondary: Color(0xFFFF4D4D),
    onSecondary: Color(0xFF4D0000),
    tertiary: Color(0xFF4D79FF),
    onTertiary: Color(0xFF00134D),
    surface: Color(0xFFFDFBF7),
    onSurface: Color(0xFF2D2D2D),
    surfaceContainerHighest: Color(0xFFF5F3EF),
    outline: Color.from(
      alpha: 0.3,
      red: 0x2D / 255,
      green: 0x2D / 255,
      blue: 0x2D / 255,
    ),
    error: Color(0xFFFF4D4D),
    onError: Color(0xFF4D0000),
  ),
);

/// Midnight Editorial (#050505, #FF6B50).
const editorialPaletteSpec = ColorPaletteSpec(
  lightScheme: ColorScheme.light(
    primary: Color(0xFFDC4A30),
    onPrimary: Color(0xFF160604),
    primaryContainer: Color(0xFFFFE6DE),
    onPrimaryContainer: Color(0xFF5C1A10),
    secondary: Color(0xFF2563EB),
    onSecondary: Colors.white,
    tertiary: Color(0xFFD97706),
    onTertiary: Color(0xFF3C2102),
    surface: Color(0xFFFAFAFA),
    onSurface: Color(0xFF171717),
  ),
  darkScheme: ColorScheme.dark(
    primary: Color(0xFFFF6B50),
    onPrimary: Colors.black,
    primaryContainer: Color(0xFF5C2A20),
    onPrimaryContainer: Color(0xFFFFE6DE),
    secondary: Color(0xFF60A5FA),
    onSecondary: Colors.black,
    tertiary: Color(0xFFFBBF24),
    surface: Color(0xFF0A0A0A),
    onSurface: Color(0xFFE5E5E5),
    onSurfaceVariant: Color(0xFF9CA3AF),
    surfaceContainerHighest: Color(0xFF050505),
    outline: Color(0xFF525252),
  ),
);

/// Zen Minimalist (#050505, #0E0E0F, #60A5FA).
const zenPaletteSpec = ColorPaletteSpec(
  lightScheme: ColorScheme.light(
    primary: Color(0xFF3B82F6),
    onPrimary: Color(0xFF03183B),
    primaryContainer: Color(0xFFDCE7FF),
    onPrimaryContainer: Color(0xFF0C3170),
    secondary: Color(0xFF64748B),
    onSecondary: Colors.white,
    tertiary: Color(0xFF8B5CF6),
    onTertiary: Color(0xFF0F022B),
    surface: Color(0xFFFAFAFA),
    onSurface: Color(0xFF27272A),
    surfaceContainerHighest: Color(0xFFF4F4F5),
    outline: Color(0xFFE4E4E7),
  ),
  darkScheme: ColorScheme.dark(
    primary: Color(0xFF60A5FA),
    onPrimary: Colors.black,
    primaryContainer: Color(0xFF1A3A6E),
    onPrimaryContainer: Color(0xFFDCE7FF),
    secondary: Color(0xFF94A3B8),
    onSecondary: Colors.black,
    tertiary: Color(0xFFA78BFA),
    surface: Color(0xFF0E0E0F),
    onSurface: Color(0xFFFCFCFC),
    onSurfaceVariant: Color(0xFF9CA3AF),
    surfaceContainerHighest: Color(0xFF151517),
    surfaceContainerLowest: Color(0xFF050505),
    outline: Color(0xFF52525B),
  ),
);

/// Minimal Glass (#D4A843, #1095C1) - dark only.
const minimalGlassPaletteSpec = ColorPaletteSpec.darkOnly(
  ColorScheme.dark(
    primary: Color(0xFFD4A843),
    onPrimary: Color(0xFF1A1A1A),
    primaryContainer: Color(0xFF3D3220),
    onPrimaryContainer: Color(0xFFFFECC0),
    secondary: Color(0xFF1095C1),
    onSecondary: Color(0xFF04212A),
    tertiary: Color(0xFFE1E6EB),
    onTertiary: Color(0xFF1A1A1A),
    surface: Color(0xFF141E26),
    onSurface: Color(0xFFA2AFB9),
    onSurfaceVariant: Color(0xFF8BA3B5),
    surfaceContainerHighest: Color(0xFF18232C),
    outline: Color(0xFF3D5A6C),
    error: Color(0xFFC62828),
    onError: Color(0xFFFAE6E6),
  ),
);

/// Neo Dark (#5E6AD2, #8B5CF6) - dark only.
const neoDarkPaletteSpec = ColorPaletteSpec.darkOnly(
  ColorScheme.dark(
    primary: Color(0xFF5E6AD2),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFF2A2855),
    onPrimaryContainer: Color(0xFFE0E0FF),
    secondary: Color(0xFF8B5CF6),
    onSecondary: Color(0xFF0F022B),
    tertiary: Color(0xFFF472B6),
    onTertiary: Color(0xFF68083A),
    surface: Color(0xFF111111),
    onSurface: Color(0xFFEDEDEF),
    onSurfaceVariant: Color(0xFFA1A1AA),
    surfaceContainerHighest: Color(0xFF1A1A1A),
    outline: Color(0xFF52525B),
    error: Color(0xFFEF4444),
  ),
);

/// Pro AI (#9B8AFF, #6366F1) - dark only.
const proAiPaletteSpec = ColorPaletteSpec.darkOnly(
  ColorScheme.dark(
    primary: Color(0xFF9B8AFF),
    onPrimary: Color(0xFF160099),
    primaryContainer: Color(0xFF3D3A6E),
    onPrimaryContainer: Color(0xFFE2E0FF),
    secondary: Color(0xFF6366F1),
    onSecondary: Color(0xFF020317),
    tertiary: Color(0xFF22D3EE),
    onTertiary: Color(0xFF1A1A1A),
    surface: Color(0xFF252542),
    onSurface: Colors.white,
    onSurfaceVariant: Color(0xFF9B9BC0),
    surfaceContainerHighest: Color(0xFF2D2D4A),
    outline: Color(0xFF4B4B6E),
    error: Color(0xFFEF4444),
  ),
);

/// Social (#5865F2, #57F287) - dark only.
const socialPaletteSpec = ColorPaletteSpec.darkOnly(
  ColorScheme.dark(
    primary: Color(0xFF5865F2),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFF2C2D5F),
    onPrimaryContainer: Color(0xFFD3D6FF),
    secondary: Color(0xFF57F287),
    onSecondary: Colors.black,
    tertiary: Color(0xFFFEE75C),
    onTertiary: Colors.black,
    surface: Color(0xFF2B2D31),
    onSurface: Colors.white,
    onSurfaceVariant: Color(0xFFB5BAC1),
    surfaceContainerHighest: Color(0xFF383A40),
    outline: Color(0xFF5C5E66),
    error: Color(0xFFED4245),
  ),
);

/// Retro Wave (#FF7043, #26A69A, #FFD54F) - dark only.
const retroWavePaletteSpec = ColorPaletteSpec.darkOnly(
  ColorScheme.dark(
    primary: Color(0xFFFF7043),
    onPrimary: Color(0xFF5C1600),
    primaryContainer: Color(0xFF5C3A30),
    onPrimaryContainer: Color(0xFFFFCCBC),
    secondary: Color(0xFF26A69A),
    onSecondary: Color(0xFF0B322E),
    tertiary: Color(0xFFFFD54F),
    onTertiary: Color(0xFF1A1A1A),
    surface: Color(0xFF373737),
    onSurface: Color(0xFFEEEEEE),
    onSurfaceVariant: Color(0xFFBDBDBD),
    surfaceContainerHighest: Color(0xFF424242),
    outline: Color(0xFF6B6B6B),
    error: Color(0xFFEF5350),
  ),
);

/// Brutalist (#212121, #809680) - light only.
const brutalistPaletteSpec = ColorPaletteSpec.lightOnly(
  ColorScheme.light(
    primary: Color(0xFF212121),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFF9AA99A),
    onPrimaryContainer: Color(0xFF0F1F0F),
    secondary: Color(0xFF455A64),
    onSecondary: Colors.white,
    tertiary: Color(0xFF37474F),
    onTertiary: Colors.white,
    surface: Color(0xFF809680),
    onSurface: Color(0xFF212121),
    onSurfaceVariant: Color(0xFF141C14),
    surfaceContainerHighest: Color(0xFF809680),
    outline: Color(0xFF607060),
    error: Color(0xFFB71C1C),
  ),
);

/// Apple Light (#0066FF, #00C853) - light only.
const appleLightPaletteSpec = ColorPaletteSpec.lightOnly(
  ColorScheme.light(
    primary: Color(0xFF0066FF),
    onPrimary: Colors.white,
    primaryContainer: Color(0xFFD1E2FF),
    onPrimaryContainer: Color(0xFF002D6F),
    secondary: Color(0xFF00C853),
    onSecondary: Color(0xFF004D20),
    tertiary: Color(0xFFFF6D00),
    onTertiary: Color(0xFF4D2100),
    surface: Color(0xFFF5F5F5),
    onSurface: Color(0xFF1A1A1A),
    onSurfaceVariant: Color(0xFF555F6F),
    surfaceContainerHighest: Color(0xFFFFFFFF),
    outline: Color(0xFFD1D5DB),
    error: Color(0xFFD32F2F),
  ),
);

/// System adaptive palette (#007AFF light / #6366F1 dark).
const systemPaletteSpec = ColorPaletteSpec(
  lightScheme: ColorScheme.light(
    primary: Color(0xFF007AFF),
    onPrimary: Color(0xFF00162E),
    primaryContainer: Color(0xFFD1E2FF),
    onPrimaryContainer: Color(0xFF00256A),
    secondary: Color(0xFF34C759),
    onSecondary: Color(0xFF134921),
    tertiary: Color(0xFFFF9500),
    onTertiary: Color(0xFF5C3600),
    surface: Color(0xFFF5F5F7),
    onSurface: Color(0xFF1D1D1F),
    onSurfaceVariant: Color(0xFF555F6F),
    surfaceContainerHighest: Color(0xFFFFFFFF),
    outline: Color(0xFFD1D5DB),
    error: Color(0xFFFF3B30),
    onError: Color(0xFF3D0300),
  ),
  darkScheme: ColorScheme.dark(
    primary: Color(0xFF6366F1),
    onPrimary: Color(0xFF020317),
    primaryContainer: Color(0xFF2A2A5E),
    onPrimaryContainer: Color(0xFFE0E0FF),
    secondary: Color(0xFF8B5CF6),
    onSecondary: Color(0xFF0F022B),
    tertiary: Color(0xFF22D3EE),
    onTertiary: Color(0xFF1A1A1A),
    surface: Color(0xFF12121A),
    onSurface: Color(0xFFA2AFB9),
    onSurfaceVariant: Color(0xFFA1A1AA),
    surfaceContainerHighest: Color(0xFF1A1A24),
    outline: Color(0xFF52525B),
    error: Color(0xFFEF4444),
  ),
);
