import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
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
      setState(() => _error = 'Enter your username and password.');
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

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    final session = context.watch<Session>();
    return Scaffold(
      appBar: session.profiles.isEmpty
          ? null
          : AppBar(
              backgroundColor: Colors.white,
              surfaceTintColor: Colors.white,
              leading: IconButton(
                  tooltip: tr('Back'),
                  onPressed: session.backToStaff,
                  icon: const AppIcon(Icons.arrow_back)),
              title: Text(tr('Add staff')),
            ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CircleAvatar(
                      radius: 36,
                      backgroundColor: brand.withValues(alpha: 0.12),
                      child:
                          AppIcon(Icons.point_of_sale, size: 36, color: brand),
                    ),
                    const SizedBox(height: 16),
                    Text(AppConfig.appName,
                        textAlign: TextAlign.center,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(tr('Sign in with your Bong POS staff account'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey.shade600)),
                    const SizedBox(height: 12),
                    Center(
                      child: SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 'en', label: Text('English')),
                          ButtonSegment(value: 'km', label: Text('ខ្មែរ')),
                        ],
                        selected: {AppLang.code},
                        onSelectionChanged: (v) async {
                          await AppLang.set(v.first);
                          if (mounted) setState(() {});
                        },
                      ),
                    ),
                    const SizedBox(height: 20),
                    TextField(
                      controller: _user,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const [AutofillHints.username],
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                          labelText: tr('Username / email'),
                          border: OutlineInputBorder(),
                          prefixIcon: AppIcon(Icons.person_outline)),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _pass,
                      obscureText: !_showPass,
                      autofillHints: const [AutofillHints.password],
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: tr('Password'),
                        border: const OutlineInputBorder(),
                        prefixIcon: const AppIcon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: AppIcon(_showPass
                              ? Icons.visibility_off
                              : Icons.visibility),
                          onPressed: () =>
                              setState(() => _showPass = !_showPass),
                        ),
                      ),
                    ),
                    if (_needPin) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: _pin,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: tr('Manager PIN (shift override)'),
                          border: OutlineInputBorder(),
                          prefixIcon: AppIcon(Icons.verified_user_outlined),
                        ),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!,
                          style: TextStyle(color: Colors.red.shade700)),
                    ],
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2.5))
                          : Text(tr('Sign in')),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _editServer,
                      icon: const AppIcon(Icons.dns_outlined, size: 18),
                      label:
                          Text(_server.text, overflow: TextOverflow.ellipsis),
                    ),
                  ]),
            ),
          ),
        ),
      ),
    );
  }
}
