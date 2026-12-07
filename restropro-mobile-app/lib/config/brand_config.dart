import 'package:flutter/material.dart';

/// White-label per-restaurant compile-time configuration.
///
/// Build a branded restaurant app with:
/// `flutter run --dart-define-from-file=brands/demo_restaurant.json`
/// `flutter build apk --release --dart-define-from-file=brands/my_brand.json`
/// `flutter build ipa --release --dart-define-from-file=brands/my_brand.json`
class BrandConfig {
  static const String appName = String.fromEnvironment(
    'APP_NAME',
    defaultValue: 'Bong Kitchen',
  );

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:3000',
  );

  static const String storeCode = String.fromEnvironment(
    'STORE_CODE',
    defaultValue: '1',
  );

  static const String primaryColorHex = String.fromEnvironment(
    'PRIMARY_COLOR',
    defaultValue: '#E11D48',
  );

  static const String googleMapsApiKey = String.fromEnvironment(
    'GOOGLE_MAPS_API_KEY',
    defaultValue: '',
  );

  static Color parseColor(String? hex, {Color fallback = const Color(0xFFE11D48)}) {
    if (hex == null || hex.trim().isEmpty) return fallback;
    final clean = hex.replaceFirst('#', '').trim();
    if (clean.length == 6) {
      final value = int.tryParse('FF$clean', radix: 16);
      if (value != null) return Color(value);
    }
    if (clean.length == 8) {
      final value = int.tryParse(clean, radix: 16);
      if (value != null) return Color(value);
    }
    return fallback;
  }

  static Color get defaultPrimaryColor => parseColor(primaryColorHex);
}
