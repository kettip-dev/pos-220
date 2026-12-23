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
    defaultValue: 'POS AllKh',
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
    defaultValue: '#44A13D',
  );

  /// Web page with the privacy policy; the app shows a link when it is set.
  static const String privacyPolicyUrl = String.fromEnvironment('PRIVACY_POLICY_URL');

  static Color parseColor(String? hex, {Color fallback = const Color(0xFF44A13D)}) {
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
