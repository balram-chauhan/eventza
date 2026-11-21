import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';

/// Brand tokens from the Eventza design document.
class Brand {
  static const marigold = Color(0xFFF5A623);
  static const teal = Color(0xFF1F6F6B);
  static const charcoal = Color(0xFF2B2622);
  static const warmWhite = Color(0xFFFDFBF8);
  static const green = Color(0xFF2FA84F);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.marigold,
    brightness: Brightness.light,
  ).copyWith(
    primary: Brand.marigold,
    onPrimary: Brand.charcoal,
    secondary: Brand.teal,
    onSecondary: Colors.white,
    surface: Brand.warmWhite,
    onSurface: Brand.charcoal,
    tertiary: Brand.green,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  return base.copyWith(
    scaffoldBackgroundColor: Brand.warmWhite,
    textTheme: GoogleFonts.interTextTheme(base.textTheme)
        .apply(bodyColor: Brand.charcoal, displayColor: Brand.charcoal),
    appBarTheme: const AppBarTheme(
      backgroundColor: Brand.warmWhite,
      foregroundColor: Brand.charcoal,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Brand.marigold,
        foregroundColor: Brand.charcoal,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}
