import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// App-wide visual language: soft neutral surfaces, brand-tinted accents,
/// rounded 16–24px cards and Plus Jakarta Sans typography.
class AppTheme {
  static const surface = Color(0xFFF7F7F8);
  static const ink = Color(0xFF1F1F23);
  static const muted = Color(0xFF8A8A93);
  static const line = Color(0xFFECECEF);

  static ThemeData build(Color brand) {
    final scheme = ColorScheme.fromSeed(seedColor: brand, primary: brand);
    final fontFamily = GoogleFonts.plusJakartaSans().fontFamily;
    final text = ThemeData(useMaterial3: true, fontFamily: fontFamily)
        .textTheme
        .apply(bodyColor: ink, displayColor: ink);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: fontFamily,
      textTheme: text,
      scaffoldBackgroundColor: Colors.white,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        foregroundColor: ink,
        titleTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontSize: 17),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontSize: 15),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
      ),
    );
  }

  /// Very light brand tint used for selected tiles and loyalty stamps.
  static Color tint(Color brand, [double amount = 0.08]) =>
      Color.alphaBlend(brand.withValues(alpha: amount), Colors.white);
}
