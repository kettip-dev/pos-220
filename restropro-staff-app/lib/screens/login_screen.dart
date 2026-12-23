import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import '../widgets/brand_logo.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/app_config.dart';
import '../state/session.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _pin = TextEditingController();
  late final TextEditingController _server;
  bool _busy = false;
  bool _showPass = false;
  bool _needPin = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _server = TextEditingController(text: context.read<Session>().serverUrl);
  }

  Future<void> _submit() async {
    if (_user.text.trim().isEmpty || _pass.text.isEmpty) {
      setState(() => _error = 'Enter your Allkh ID/Email and password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final s = context.read<Session>();
    try {
      if (_server.text.trim() != s.serverUrl) {
        await s.setServerUrl(_server.text);
      }
      await s.signIn(_user.text, _pass.text,
          managerPin: _needPin ? _pin.text : null);
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        // Staff outside their rostered shift need a manager's Quick PIN.
        if (e.statusCode == 403 && e.message.toLowerCase().contains('shift')) {
          _needPin = true;
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editServer() async {
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Server address')),
        content: TextField(
          controller: _server,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            hintText: 'https://pos.example.com',
            helperText:
                'Emulator: http://10.0.2.2:3000\nPhone on Wi-Fi: http://<PC LAN IP>:3000',
            helperMaxLines: 3,
          ),
        ),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('Done')))
        ],
      ),
    );
    setState(() {});
  }

  static const _soft = Color(0xFFF1F5F9);
  static const _ink = Color(0xFF0F172A);
  static const _slate = Color(0xFF64748B);
  static const _green = Color(0xFF44A13D);

  InputDecoration _field(String label, IconData icon, {Widget? suffix}) =>
      InputDecoration(
        hintText: tr(label),
        filled: true,
        fillColor: _soft,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        prefixIcon: Padding(
          padding: const EdgeInsets.only(left: 14, right: 10),
          child: AppIcon(icon, size: 22, color: _slate),
        ),
        prefixIconConstraints: const BoxConstraints(minWidth: 46),
        suffixIcon: suffix,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _green, width: 1.6)),
      );

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 2),
        child: Text(tr(s),
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w700, color: _ink)),
      );

  Widget _langToggle() => Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
            color: _soft, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (code, label) in const [('en', 'EN'), ('km', 'ខ្មែរ')])
            GestureDetector(
              onTap: () async {
                await AppLang.set(code);
                if (mounted) setState(() {});
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                    color: AppLang.code == code ? Colors.white : _soft,
                    borderRadius: BorderRadius.circular(999)),
                child: Text(label,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppLang.code == code ? _ink : _slate)),
              ),
            ),
        ]),
      );

  Widget _form(bool showLogo) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (showLogo) ...[
        const Center(child: BrandLogo(size: 76)),
        const SizedBox(height: 20),
      ],
      Text(tr('Welcome back'),
          textAlign: showLogo ? TextAlign.center : TextAlign.start,
          style: const TextStyle(
              fontSize: 28, fontWeight: FontWeight.w900, color: _ink)),
      const SizedBox(height: 6),
      Text(tr('Sign in with your POS AllKh staff account'),
          textAlign: showLogo ? TextAlign.center : TextAlign.start,
          style: const TextStyle(fontSize: 15, color: _slate)),
      const SizedBox(height: 28),
      _label('Allkh ID/Email'),
      TextField(
        controller: _user,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.username],
        textInputAction: TextInputAction.next,
        decoration: _field('you@store.com', Icons.person_outline),
      ),
      const SizedBox(height: 16),
      _label('Password'),
      TextField(
        controller: _pass,
        obscureText: !_showPass,
        autofillHints: const [AutofillHints.password],
        onSubmitted: (_) => _submit(),
        decoration: _field('••••••••', Icons.lock_outline,
            suffix: IconButton(
              icon: AppIcon(_showPass ? Icons.visibility_off : Icons.visibility,
                  color: _slate),
              onPressed: () => setState(() => _showPass = !_showPass),
            )),
      ),
      if (_needPin) ...[
        const SizedBox(height: 16),
        _label('Manager PIN (shift override)'),
        TextField(
          controller: _pin,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: _field('••••', Icons.verified_user_outlined),
        ),
      ],
      if (_error != null) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            const AppIcon(Icons.error_outline,
                size: 20, color: Color(0xFFDC2626)),
            const SizedBox(width: 10),
            Expanded(
                child: Text(tr(_error!),
                    style: const TextStyle(
                        color: Color(0xFFB91C1C),
                        fontWeight: FontWeight.w600))),
          ]),
        ),
      ],
      const SizedBox(height: 24),
      SizedBox(
        height: 56,
        child: FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: _green,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14))),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  height: 22,
                  width: 22,
                  child: CircularProgressIndicator(
                      strokeWidth: 2.5, color: Colors.white))
              : Text(tr('Sign in'),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800)),
        ),
      ),
      const SizedBox(height: 18),
      Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: _editServer,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                      color: _green, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                    _server.text.replaceFirst(RegExp(r'^https?://'), ''),
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: _slate)),
              ),
              const SizedBox(width: 6),
              const AppIcon(Icons.edit_outlined, size: 15, color: _slate),
            ]),
          ),
        ),
      ),
    ]);
  }

  Widget _brandPanel() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF4FB347), Color(0xFF2F7F2A)]),
        ),
        child: Stack(children: [
          Positioned(
            right: -120,
            bottom: -120,
            child: Opacity(opacity: 0.08, child: const BrandLogo(size: 420)),
          ),
          Padding(
            padding: const EdgeInsets.all(40),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const BrandLogo(size: 44, inverted: true),
                const SizedBox(width: 12),
                Text(AppConfig.appName,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800)),
              ]),
              const Spacer(),
              const BrandLogo(size: 96, inverted: true),
              const SizedBox(height: 28),
              Text(tr('Take orders, print and get paid.'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 34,
                      height: 1.15,
                      fontWeight: FontWeight.w900)),
              const SizedBox(height: 12),
              Text(tr('Cashier and waiter app for your store.'),
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontSize: 16)),
              const Spacer(),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final adding = session.profiles.isNotEmpty;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 900 && c.maxWidth > c.maxHeight;
          final top = Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 16, 0),
            child: Row(children: [
              if (adding) ...[
                IconButton(
                    tooltip: tr('Back'),
                    onPressed: session.backToStaff,
                    icon: const AppIcon(Icons.arrow_back)),
                Text(tr('Add staff'),
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: _ink)),
              ],
              const Spacer(),
              _langToggle(),
            ]),
          );
          final form = Column(children: [
            top,
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: _form(!wide),
                  ),
                ),
              ),
            ),
          ]);
          if (!wide) return form;
          return Row(children: [
            Expanded(
              flex: 5,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: _brandPanel()),
              ),
            ),
            Expanded(flex: 5, child: form),
          ]);
        }),
      ),
    );
  }
}
