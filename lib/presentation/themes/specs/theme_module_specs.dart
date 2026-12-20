/// Declarative const specifications for theme motion, shape, and typography
/// modules consumed by [ThemeComposer].
library;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:nai_launcher/presentation/themes/core/theme_modules.dart';

// ============================================================================
// Motion Specs
// ============================================================================

/// Const data specification implementing [MotionModule].
@immutable
class MotionSpec implements MotionModule {
  const MotionSpec({
    required this.fastDuration,
    required this.normalDuration,
    required this.slowDuration,
    required this.enterCurve,
    required this.exitCurve,
    required this.standardCurve,
  });

  @override
  final Duration fastDuration;

  @override
  final Duration normalDuration;

  @override
  final Duration slowDuration;

  @override
  final Curve enterCurve;

  @override
  final Curve exitCurve;

  @override
  final Curve standardCurve;
}

const _zenCurve = Cubic(0.2, 0.8, 0.2, 1.0);

/// Brisk motion without overshooting control geometry.
const jitterMotionSpec = MotionSpec(
  fastDuration: Duration(milliseconds: 100),
  normalDuration: Duration(milliseconds: 200),
  slowDuration: Duration(milliseconds: 300),
  enterCurve: Curves.easeOutCubic,
  exitCurve: Curves.easeInCubic,
  standardCurve: Curves.easeInOutCubic,
);

/// Material Design 3 standard motion curves.
const materialMotionSpec = MotionSpec(
  fastDuration: Duration(milliseconds: 150),
  normalDuration: Duration(milliseconds: 240),
  slowDuration: Duration(milliseconds: 280),
  enterCurve: Cubic(0.2, 0, 0, 1),
  exitCurve: Cubic(0.4, 0, 1, 1),
  standardCurve: Cubic(0.2, 0, 0, 1),
);

/// Quick, responsive animations.
const snappyMotionSpec = MotionSpec(
  fastDuration: Duration(milliseconds: 100),
  normalDuration: Duration(milliseconds: 150),
  slowDuration: Duration(milliseconds: 200),
  enterCurve: Curves.easeOutExpo,
  exitCurve: Curves.easeInExpo,
  standardCurve: Curves.easeOutExpo,
);

/// Calm, meditative animations with restrained timing.
const zenMotionSpec = MotionSpec(
  fastDuration: Duration(milliseconds: 180),
  normalDuration: Duration(milliseconds: 260),
  slowDuration: Duration(milliseconds: 300),
  enterCurve: _zenCurve,
  exitCurve: Curves.easeInCubic,
  standardCurve: _zenCurve,
);

// ============================================================================
// Shape Specs
// ============================================================================

/// Const data specification implementing [ShapeModule].
@immutable
class ShapeSpec implements ShapeModule {
  const ShapeSpec({
    required this.smallRadius,
    required this.mediumRadius,
    required this.largeRadius,
    required this.menuRadius,
    required this.cardShape,
    required this.buttonShape,
    required this.inputShape,
    required this.menuShape,
  });

  @override
  final double smallRadius;

  @override
  final double mediumRadius;

  @override
  final double largeRadius;

  @override
  final double menuRadius;

  @override
  final ShapeBorder cardShape;

  @override
  final ShapeBorder buttonShape;

  @override
  final ShapeBorder inputShape;

  @override
  final ShapeBorder menuShape;
}

/// Small layered radii (4-8px).
const standardShapeSpec = ShapeSpec(
  smallRadius: 4.0,
  mediumRadius: 6.0,
  largeRadius: 8.0,
  menuRadius: 4.0,
  cardShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(8.0)),
  ),
  buttonShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(6.0)),
  ),
  inputShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(6.0)),
  ),
  menuShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(4.0)),
  ),
);

/// Flat minimal corners with sharp 0px menus.
const sharpShapeSpec = ShapeSpec(
  smallRadius: 4.0,
  mediumRadius: 6.0,
  largeRadius: 8.0,
  menuRadius: 0.0,
  cardShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(8.0)),
  ),
  buttonShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(4.0)),
  ),
  inputShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(4.0)),
  ),
  menuShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(0.0)),
  ),
);

/// Material You pill-button shapes.
const pillShapeSpec = ShapeSpec(
  smallRadius: 20.0,
  mediumRadius: 24.0,
  largeRadius: 28.0,
  menuRadius: 0.0,
  cardShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(28.0)),
  ),
  buttonShape: StadiumBorder(),
  inputShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(20.0)),
  ),
  menuShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(0.0)),
  ),
);

/// Oversized rounded corners (cards capped at 40px so title glyphs stay clear).
const fluidShapeSpec = ShapeSpec(
  smallRadius: 24.0,
  mediumRadius: 32.0,
  largeRadius: 40.0,
  menuRadius: 0.0,
  cardShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(40.0)),
  ),
  buttonShape: StadiumBorder(),
  inputShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(32.0)),
  ),
  menuShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(0.0)),
  ),
);

/// Subtle asymmetric corners for the hand-drawn preset.
const wobblyShapeSpec = ShapeSpec(
  smallRadius: 8,
  mediumRadius: 12,
  largeRadius: 16,
  menuRadius: 8,
  cardShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(16),
      topRight: Radius.circular(10),
      bottomRight: Radius.circular(15),
      bottomLeft: Radius.circular(11),
    ),
  ),
  buttonShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(10),
      topRight: Radius.circular(7),
      bottomRight: Radius.circular(9),
      bottomLeft: Radius.circular(6),
    ),
  ),
  inputShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(9),
      topRight: Radius.circular(7),
      bottomRight: Radius.circular(8),
      bottomLeft: Radius.circular(6),
    ),
  ),
  menuShape: RoundedRectangleBorder(
    borderRadius: BorderRadius.only(
      topLeft: Radius.circular(10),
      topRight: Radius.circular(7),
      bottomRight: Radius.circular(9),
      bottomLeft: Radius.circular(8),
    ),
  ),
);

// ============================================================================
// Typography Specs
// ============================================================================

/// Const data specification implementing [TypographyModule].
@immutable
class TypographySpec implements TypographyModule {
  const TypographySpec({
    required this.displayFontFamily,
    String? bodyFontFamily,
  }) : bodyFontFamily = bodyFontFamily ?? displayFontFamily;

  @override
  final String displayFontFamily;

  @override
  final String bodyFontFamily;

  @override
  TextTheme get textTheme {
    final displayStyle = GoogleFonts.getFont(displayFontFamily);
    final bodyStyle = GoogleFonts.getFont(bodyFontFamily);

    return TextTheme(
      displayLarge: displayStyle.copyWith(
        fontSize: 57,
        fontWeight: FontWeight.w400,
        letterSpacing: -0.25,
      ),
      displayMedium: displayStyle.copyWith(
        fontSize: 45,
        fontWeight: FontWeight.w400,
      ),
      displaySmall: displayStyle.copyWith(
        fontSize: 36,
        fontWeight: FontWeight.w400,
      ),
      headlineLarge: displayStyle.copyWith(
        fontSize: 32,
        fontWeight: FontWeight.w600,
      ),
      headlineMedium: displayStyle.copyWith(
        fontSize: 28,
        fontWeight: FontWeight.w600,
      ),
      headlineSmall: displayStyle.copyWith(
        fontSize: 24,
        fontWeight: FontWeight.w600,
      ),
      titleLarge: displayStyle.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w500,
      ),
      titleMedium: bodyStyle.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.15,
      ),
      titleSmall: bodyStyle.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
      ),
      bodyLarge: bodyStyle.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.5,
      ),
      bodyMedium: bodyStyle.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.25,
      ),
      bodySmall: bodyStyle.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        letterSpacing: 0.4,
      ),
      labelLarge: bodyStyle.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.1,
      ),
      labelMedium: bodyStyle.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.5,
      ),
      labelSmall: bodyStyle.copyWith(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.5,
      ),
    );
  }
}

const interTypographySpec = TypographySpec(displayFontFamily: 'Inter');
const flatTypographySpec = TypographySpec(displayFontFamily: 'Outfit');
const grungeTypographySpec = TypographySpec(
  displayFontFamily: 'Oswald',
  bodyFontFamily: 'Courier Prime',
);
const handDrawnTypographySpec = TypographySpec(
  displayFontFamily: 'Kalam',
  bodyFontFamily: 'Patrick Hand',
);
const materialTypographySpec = TypographySpec(displayFontFamily: 'Roboto');
const retroTypographySpec = TypographySpec(
  displayFontFamily: 'Montserrat',
  bodyFontFamily: 'Open Sans',
);
const zenTypographySpec = TypographySpec(
  displayFontFamily: 'Plus Jakarta Sans',
);
