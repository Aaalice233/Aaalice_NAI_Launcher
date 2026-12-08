/// Grunge Collage color palette compatibility wrapper.
///
/// Preserves the `const GrungePalette()` import path consumed by existing
/// widget and surface-style tests while sourcing tokens from [grungePaletteSpec].
library;

import 'package:flutter/material.dart';
import 'package:nai_launcher/presentation/themes/core/theme_modules.dart';
import 'package:nai_launcher/presentation/themes/specs/theme_palette_specs.dart';

/// Grunge Collage color palette - distressed, punk aesthetic.
class GrungePalette implements ColorSchemeModule {
  const GrungePalette();

  @override
  ColorScheme get lightScheme => grungePaletteSpec.lightScheme;

  @override
  ColorScheme get darkScheme => grungePaletteSpec.darkScheme;

  @override
  bool get supportsDarkMode => grungePaletteSpec.supportsDarkMode;
}
