import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'km.dart';

/// App language: English or Khmer, chosen per device.
class AppLang {
  static const _key = 'app_lang';
  static String code = 'en';

  static bool get isKhmer => code == 'km';

  static Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    code = p.getString(_key) ?? 'en';
  }

  /// Switches language and redraws every screen in place (state is kept).
  static Future<void> set(String c) async {
    code = c;
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, c);
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(mark);
  }
}

/// Translate a fixed UI string. English text is the key.
String tr(String en) => AppLang.isKhmer ? (km[en] ?? en) : en;
