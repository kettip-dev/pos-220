import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'km.dart';

/// App language: English or Khmer, chosen per device.
class AppLang {
  static const _key = 'app_lang';
  static String code = 'en';

  static bool get isKhmer => code == 'km';

  static Future<void> load() async {
    final saved = (await SharedPreferences.getInstance()).getString(_key);
    code = saved ?? (WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'km' ? 'km' : 'en');
  }

  /// Switches language and redraws every screen in place (state is kept).
  static Future<void> set(String c) async {
    code = c;
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(mark);
    await (await SharedPreferences.getInstance()).setString(_key, c);
  }
}

/// Translate a fixed UI string. English text is the key; {name} parts are
/// filled from [args] after translating.
String tr(String en, [Map<String, Object> args = const {}]) {
  var text = AppLang.isKhmer ? (km[en] ?? en) : en;
  args.forEach((k, v) => text = text.replaceAll('{$k}', '$v'));
  return text;
}

/// Menu text in the app language, or [fallback] when the restaurant has not
/// translated it.
String localized(Map<String, dynamic>? translations, String field, String fallback) {
  final entry = translations?[AppLang.code];
  final value = entry is Map ? entry[field]?.toString().trim() : null;
  return value == null || value.isEmpty ? fallback : value;
}
