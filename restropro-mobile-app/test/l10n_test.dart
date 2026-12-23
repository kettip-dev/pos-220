import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:restropro_mobile_app/l10n/km.dart';

void main() {
  test('every fixed text has a Khmer translation with the same values', () {
    final call = RegExp(r"\btr\(\s*'((?:[^'\\]|\\.)*)'");
    final missing = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      for (final m in call.allMatches(f.readAsStringSync())) {
        final text = m[1]!.replaceAll(r"\'", "'");
        if (!km.containsKey(text)) missing.add(text);
      }
    }
    expect(missing, isEmpty);

    final value = RegExp(r'\{\w+\}');
    Set<String?> values(String s) => value.allMatches(s).map((m) => m[0]).toSet();
    for (final e in km.entries) {
      expect(values(e.value), values(e.key), reason: e.key);
    }
  });
}
