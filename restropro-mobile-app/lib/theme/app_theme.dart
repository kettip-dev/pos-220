import 'package:flutter/material.dart';

/// White and flat: no borders, lines or shadows. Areas are separated by space
/// and one light fill; the store's brand colour marks what can be acted on.
class AppTheme {
  static const fill = Color(0xFFF4F6F4);
  static const ink = Color(0xFF1A1F1B);
  static const muted = Color(0xFF667068);
  static const danger = Color(0xFFC0342B);
  static const warning = Color(0xFF8A5A00);
  static const radius = 14.0;

  static ThemeData build(Color brand) {
    final primary = _readableOnWhite(brand);
    final scheme = ColorScheme.fromSeed(
      seedColor: brand,
      primary: primary,
      onPrimary: Colors.white,
      surface: Colors.white,
      onSurface: ink,
      error: danger,
    );
    final base = ThemeData(useMaterial3: true, colorScheme: scheme, fontFamily: 'KantumruyPro');
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    const buttonText = TextStyle(fontFamily: 'KantumruyPro', fontWeight: FontWeight.w600, fontSize: 16);

    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      scaffoldBackgroundColor: Colors.white,
      dividerTheme: const DividerThemeData(color: Colors.transparent),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 20,
        foregroundColor: ink,
        titleTextStyle:
            TextStyle(fontFamily: 'KantumruyPro', color: ink, fontWeight: FontWeight.w700, fontSize: 20),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 52), shape: shape, textStyle: buttonText),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          shape: shape,
          textStyle: buttonText.copyWith(fontSize: 15),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: fill,
        hintStyle: const TextStyle(color: muted, fontWeight: FontWeight.w400),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide.none),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      ),
      dialogTheme: const DialogThemeData(backgroundColor: Colors.white, surfaceTintColor: Colors.white),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        shape: shape,
        contentTextStyle: const TextStyle(fontFamily: 'KantumruyPro', color: Colors.white, fontSize: 15),
      ),
    );
  }

  /// Restaurants pick any brand colour; darken it until white text on it, and
  /// it on white, can be read (WCAG 4.5:1).
  static Color _readableOnWhite(Color brand) {
    var hsl = HSLColor.fromColor(brand);
    while (1.05 / (hsl.toColor().computeLuminance() + 0.05) < 4.5 && hsl.lightness > 0.05) {
      hsl = hsl.withLightness(hsl.lightness - 0.01);
    }
    return hsl.toColor();
  }

  /// Very light brand tint for selected areas.
  static Color tint(Color brand, [double amount = 0.1]) =>
      Color.alphaBlend(brand.withValues(alpha: amount), Colors.white);
}
