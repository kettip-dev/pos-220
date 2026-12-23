import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/l10n.dart';
import '../models/order_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';

/// Opens sign-in. True once the customer is signed in.
Future<bool> signIn(BuildContext context) async =>
    await Navigator.of(context, rootNavigator: true)
        .push<bool>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const LoginScreen())) ??
    false;

enum _Step { phone, code, name }

/// Phone number, then a code from Telegram, then a name for new customers.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  static const _telegramBlue = Color(0xFF1F78B4);

  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _codeFocus = FocusNode();
  final _nameFocus = FocusNode();
  _Step _step = _Step.phone;
  OtpRequest? _request;
  bool _busy = false;
  String? _error;
  int _wait = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _phone.dispose();
    _code.dispose();
    _name.dispose();
    _codeFocus.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  /// Autofocus does nothing while the previous step's field has the focus.
  void _focusNext(FocusNode node) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) node.requestFocus();
      });

  /// "012 345 678" and "12345678" both become +85512345678; a number typed
  /// with its own + keeps its country.
  String get _fullPhone {
    final typed = _phone.text.trim();
    final digits = typed.replaceAll(RegExp(r'\D'), '');
    if (typed.startsWith('+')) return '+$digits';
    if (digits.startsWith('855') && digits.length >= 11) return '+$digits';
    return '+855${digits.replaceFirst(RegExp('^0'), '')}';
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode() => _run(() async {
        final digits = _phone.text.replaceAll(RegExp(r'\D'), '');
        if (digits.length < 8) throw tr('Enter your full phone number.');
        final request = await ref.read(apiClientProvider).requestOtp(_fullPhone);
        if (!mounted) return;
        _code.clear();
        setState(() {
          _request = request;
          _step = _Step.code;
          _wait = request.resendInSeconds;
        });
        _focusNext(_codeFocus);
        _timer?.cancel();
        _timer = Timer.periodic(const Duration(seconds: 1), (t) {
          setState(() => _wait--);
          if (_wait <= 0) t.cancel();
        });
      });

  Future<void> _verify() => _run(() async {
        if (_code.text.length != 6) throw tr('Enter the 6 digits from the message.');
        try {
          await ref.read(authProvider.notifier).verifyOtp(_fullPhone, _code.text);
        } catch (_) {
          _code.clear();
          rethrow;
        }
        if (!mounted) return;
        if (ref.read(authProvider).customer!.hasName) {
          Navigator.pop(context, true);
        } else {
          setState(() => _step = _Step.name);
          _focusNext(_nameFocus);
        }
      });

  Future<void> _saveName() => _run(() async {
        if (_name.text.trim().isEmpty) throw tr('Enter a name for your orders.');
        await ref.read(authProvider.notifier).updateName(_name.text.trim());
        if (mounted) Navigator.pop(context, true);
      });

  Future<void> _openTelegram() async {
    for (final link in ['tg://resolve?domain=VerificationCodes', 'https://t.me/VerificationCodes']) {
      try {
        if (await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        // Telegram is not installed on this phone: try the web link.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final byTelegram = _request?.channel != 'sms';
    final (title, body) = switch (_step) {
      _Step.phone => (
          tr('Sign in with your phone'),
          tr('We\'ll send a 6-digit code to this number on Telegram.'),
        ),
      _Step.code => (
          byTelegram ? tr('Check Telegram') : tr('Check your messages'),
          byTelegram
              ? tr('Telegram sent a code to {phone}.', {'phone': _fullPhone})
              : tr('We sent an SMS with a code to {phone}.', {'phone': _fullPhone}),
        ),
      _Step.name => (tr('What should we call you?'), tr('The restaurant uses this name for your orders.')),
    };

    return PopScope(
      // Closing at the name step still counts: the customer is signed in.
      canPop: _step != _Step.name,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) Navigator.pop(context, true);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: _step == _Step.code ? tr('Back') : tr('Close'),
            onPressed: () => switch (_step) {
              _Step.phone => Navigator.pop(context, false),
              _Step.code => setState(() {
                  _step = _Step.phone;
                  _error = null;
                }),
              _Step.name => Navigator.pop(context, true),
            },
            icon: AppIcon(_step == _Step.code ? Solar.back : Solar.close, color: AppTheme.ink),
          ),
        ),
        body: ContentWidth(
          max: 460,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
            children: [
              if (_step != _Step.name) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    width: 64,
                    height: 64,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFE3F1FA), borderRadius: BorderRadius.circular(20)),
                    child: const AppIcon(Solar.plane, size: 36, color: _telegramBlue),
                  ),
                ),
                const SizedBox(height: 20),
              ],
              Text(title, style: const TextStyle(fontSize: 26, height: 1.25, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text(body, style: const TextStyle(fontSize: 16, height: 1.45, color: AppTheme.muted)),
              const SizedBox(height: 24),
              ...switch (_step) {
                _Step.phone => _phoneStep(),
                _Step.code => _codeStep(byTelegram),
                _Step.name => [
                    TextField(
                      controller: _name,
                      focusNode: _nameFocus,
                      textCapitalization: TextCapitalization.words,
                      autofillHints: const [AutofillHints.name],
                      maxLength: 60,
                      style: const TextStyle(fontSize: 18),
                      decoration: InputDecoration(hintText: tr('Your name'), counterText: ''),
                      onSubmitted: (_) => _saveName(),
                    ),
                    ..._errorText(),
                    const SizedBox(height: 16),
                    PrimaryButton(label: tr('Save name'), busy: _busy, onPressed: _saveName),
                  ],
              },
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _errorText() => [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(_error!, style: const TextStyle(fontSize: 15, height: 1.4, color: AppTheme.danger)),
            ),
          ),
      ];

  List<Widget> _phoneStep() => [
        TextField(
          controller: _phone,
          autofocus: true,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d+ ]'))],
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, letterSpacing: 0.5),
          decoration: const InputDecoration(
            hintText: '12 345 678',
            prefixIcon: Padding(
              padding: EdgeInsets.only(left: 16, right: 10),
              child: Text('+855', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            ),
            prefixIconConstraints: BoxConstraints(),
          ),
          onSubmitted: (_) => _sendCode(),
        ),
        ..._errorText(),
        const SizedBox(height: 16),
        PrimaryButton(label: tr('Send code'), busy: _busy, onPressed: _sendCode),
      ];

  List<Widget> _codeStep(bool byTelegram) => [
        _CodeField(controller: _code, focus: _codeFocus, hasError: _error != null, onDone: _verify),
        ..._errorText(),
        if (_request?.devCode != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('Test server code: ${_request!.devCode}', style: const TextStyle(color: AppTheme.warning)),
          ),
        const SizedBox(height: 20),
        PrimaryButton(label: tr('Confirm'), busy: _busy, onPressed: _verify),
        if (byTelegram) ...[
          const SizedBox(height: 4),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: _telegramBlue, minimumSize: const Size.fromHeight(48)),
            onPressed: _openTelegram,
            child: Text(tr('Open Telegram')),
          ),
        ],
        TextButton(
          onPressed: _wait > 0 || _busy ? null : _sendCode,
          child: Text(_wait > 0 ? tr('Send again in {n}s', {'n': _wait}) : tr('Send a new code')),
        ),
      ];
}

/// Six boxes over one real text field, so paste and code autofill work.
class _CodeField extends StatelessWidget {
  const _CodeField({required this.controller, required this.focus, required this.hasError, required this.onDone});
  final TextEditingController controller;
  final FocusNode focus;
  final bool hasError;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return SizedBox(
      height: 60,
      child: Stack(
        children: [
          ExcludeSemantics(
            child: ListenableBuilder(
              listenable: Listenable.merge([controller, focus]),
              builder: (_, __) {
                final text = controller.text;
                return Row(
                  children: [
                    for (var i = 0; i < 6; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 120),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: hasError && text.isEmpty
                                ? const Color(0xFFFBE9E7)
                                : focus.hasFocus && i == text.length
                                    ? AppTheme.tint(brand, 0.22)
                                    : AppTheme.fill,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(i < text.length ? text[i] : '',
                              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          Positioned.fill(
            child: Opacity(
              opacity: 0,
              alwaysIncludeSemantics: true,
              child: TextField(
                controller: controller,
                focusNode: focus,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                decoration: InputDecoration(labelText: tr('6-digit code')),
                onChanged: (v) {
                  if (v.length == 6) onDone();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
