import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import 'app_icon.dart';

/// Shows the language it switches to.
class LanguageSwitch extends StatelessWidget {
  const LanguageSwitch({super.key});

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: () => AppLang.set(AppLang.isKhmer ? 'en' : 'km'),
        icon: const AppIcon(Solar.language, size: 22),
        label: Text(AppLang.isKhmer ? 'English' : 'ខ្មែរ'),
      );
}
