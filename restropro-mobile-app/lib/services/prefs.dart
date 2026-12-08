import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Small device-local UI preferences (onboarding seen, menu layout).
class AppPrefs {
  static const _storage = FlutterSecureStorage();
  static const _kOnboarded = 'ui_onboarding_seen';
  static const _kMenuGrid = 'ui_menu_grid';

  static Future<bool> onboardingSeen() async {
    try {
      return await _storage.read(key: _kOnboarded) == '1';
    } catch (_) {
      return false;
    }
  }

  static Future<void> markOnboardingSeen() async {
    try {
      await _storage.write(key: _kOnboarded, value: '1');
    } catch (_) {}
  }

  static Future<bool> menuGrid() async {
    try {
      return await _storage.read(key: _kMenuGrid) != '0';
    } catch (_) {
      return true;
    }
  }

  static Future<void> setMenuGrid(bool grid) async {
    try {
      await _storage.write(key: _kMenuGrid, value: grid ? '1' : '0');
    } catch (_) {}
  }
}
