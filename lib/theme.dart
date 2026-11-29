import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Brand tokens from the Eventza Brand Guidelines.
class Brand {
  static const marigold = Color(0xFFF5A623); // primary accent, CTAs
  static const teal = Color(0xFF1F6F6B); // secondary accent, links
  static const charcoal = Color(0xFF2B2622); // text / ink
  static const warmWhite = Color(0xFFFDFBF8); // background / surface
  static const green = Color(0xFF2FA84F); // success states
  static const hairline = Color(0xFFE8E1D6); // borders, dividers
  static const muted = Color(0xFF6B6358); // secondary / caption text

  static const cardRadius = 14.0;
  static const buttonRadius = 12.0;
}

ThemeData buildTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: Brand.marigold,
        brightness: Brightness.light,
      ).copyWith(
        primary: Brand.marigold,
        onPrimary: Brand.charcoal,
        secondary: Brand.teal,
        onSecondary: Colors.white,
        tertiary: Brand.green,
        surface: Brand.warmWhite,
        onSurface: Brand.charcoal,
        outline: Brand.hairline,
        outlineVariant: Brand.hairline,
        onSurfaceVariant: Brand.muted,
      );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final text = GoogleFonts.interTextTheme(base.textTheme)
      .apply(bodyColor: Brand.charcoal, displayColor: Brand.charcoal);
  final shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(Brand.buttonRadius),
  );

  return base.copyWith(
    scaffoldBackgroundColor: Brand.warmWhite,
    dividerColor: Brand.hairline,
    textTheme: text.copyWith(
      // Screen title 26–28 / 700
      headlineMedium: text.headlineMedium?.copyWith(
        fontSize: 28,
        fontWeight: FontWeight.w700,
      ),
      // Card title 16 / 700
      titleMedium: text.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w700,
      ),
      // Body 14–15 / 400
      bodyMedium: text.bodyMedium?.copyWith(fontSize: 14.5),
      // Caption / label 12–13 / 500–600
      labelMedium: text.labelMedium?.copyWith(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Brand.warmWhite,
      foregroundColor: Brand.charcoal,
      elevation: 0,
      scrolledUnderElevation: 0,
      // App bar title 19 / 800
      titleTextStyle: GoogleFonts.inter(
        fontSize: 19,
        fontWeight: FontWeight.w800,
        color: Brand.charcoal,
      ),
    ),
    // Primary button: marigold, charcoal 700 text, no border, 12px radius.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Brand.marigold,
        foregroundColor: Brand.charcoal,
        minimumSize: const Size.fromHeight(48),
        shape: shape,
        textStyle: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w700),
      ),
    ),
    // Secondary button: white, charcoal 600 text, 1px hairline, 12px radius.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: Brand.charcoal,
        minimumSize: const Size.fromHeight(48),
        side: const BorderSide(color: Brand.hairline),
        shape: shape,
        textStyle: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    // Links (e.g. "Add to calendar"): Deep Teal, 600, no underline.
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Brand.teal,
        textStyle: GoogleFonts.inter(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          decoration: TextDecoration.none,
        ),
      ),
    ),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: Brand.marigold,
      foregroundColor: Brand.charcoal,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Brand.buttonRadius),
        borderSide: const BorderSide(color: Brand.hairline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Brand.buttonRadius),
        borderSide: const BorderSide(color: Brand.hairline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Brand.buttonRadius),
        borderSide: const BorderSide(color: Brand.teal, width: 1.5),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Brand.charcoal,
      contentTextStyle: GoogleFonts.inter(color: Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: shape,
    ),
  );
}
