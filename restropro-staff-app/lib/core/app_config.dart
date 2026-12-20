import 'package:flutter/material.dart';

/// Compile-time defaults. Override with
/// `flutter run --dart-define-from-file=brands/local_android.json`.
/// The server address can also be changed on the login screen.
class AppConfig {
  static const String appName =
      String.fromEnvironment('APP_NAME', defaultValue: 'Bong POS Staff');

  static const String defaultApiBaseUrl = String.fromEnvironment('API_BASE_URL',
      defaultValue: 'http://10.0.2.2:3000');

  static const String primaryColorHex =
      String.fromEnvironment('PRIMARY_COLOR', defaultValue: '#44A13D');

  static Color get primaryColor {
    final clean = primaryColorHex.replaceFirst('#', '').trim();
    final value =
        int.tryParse(clean.length == 6 ? 'FF$clean' : clean, radix: 16);
    return value == null ? const Color(0xFF44A13D) : Color(value);
  }
}
