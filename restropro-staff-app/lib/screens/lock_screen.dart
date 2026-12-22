import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/l10n.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/app_icon.dart';
import '../widgets/pin_pad.dart';

/// Shared-tablet staff picker: tap your name, enter your PIN.
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  static const _ink = Color(0xFF0F172A);
  static const _slate = Color(0xFF64748B);
  static const _soft = Color(0xFFF1F5F9);
  static const _green = Color(0xFF44A13D);

  StaffProfile? _picked;
  final _tries = <String, int>{};

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    if (s.profiles.length == 1) _picked = s.profiles.first;
  }

  Widget _avatar(StaffProfile p, {double size = 64}) => CircleAvatar(
        radius: size / 2,
        backgroundColor: const Color(0xFFDCF2D8),
        child: Text(p.display.characters.first.toUpperCase(),
            style: TextStyle(
                fontSize: size * 0.4,
                fontWeight: FontWeight.w900,
                color: const Color(0xFF2E7D32))),
      );

  String _roleLabel(StaffProfile p) {
    if (p.role == 'admin' || p.role == 'group_owner') return tr('Manager');
    if (p.scopes.contains('POS')) return tr('Cashier');
    return tr('Waiter');
  }

  Widget _picker(Session s) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(tr('Who is working?'),
              style: const TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 4),
          Text(tr('Tap your name and enter your PIN'),
              style: const TextStyle(color: _slate)),
          const SizedBox(height: 24),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              for (final p in s.profiles)
                Material(
                  color: _soft,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => p.pinHash == null
                        ? _noPin(s, p)
                        : setState(() => _picked = p),
                    onLongPress: () => _forget(s, p),
                    child: SizedBox(
                      width: 140,
                      height: 150,
                      child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _avatar(p),
                            const SizedBox(height: 10),
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              child: Text(p.display,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: _ink)),
                            ),
                            Text(
                                p.pinHash == null
                                    ? tr('No PIN yet')
                                    : _roleLabel(p),
                                style: const TextStyle(
                                    fontSize: 12, color: _slate)),
                          ]),
                    ),
                  ),
                ),
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: s.addPerson,
                  child: SizedBox(
                    width: 140,
                    height: 150,
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const CircleAvatar(
                              radius: 32,
                              backgroundColor: _soft,
                              child: AppIcon(Icons.add, color: _ink)),
                          const SizedBox(height: 10),
                          Text(tr('Add staff'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800, color: _ink)),
                          Text(tr('Sign in with password'),
                              style:
                                  const TextStyle(fontSize: 12, color: _slate)),
                        ]),
                  ),
                ),
              ),
            ],
          ),
        ],
      );

  Future<void> _noPin(Session s, StaffProfile p) async {
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(p.display),
        content: Text(tr(
            'No PIN is set for this person on this tablet. Sign in with the password once, then set a PIN.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                s.addPerson();
              },
              child: Text(tr('Sign in with password'))),
        ],
      ),
    );
  }

  Future<void> _forget(Session s, StaffProfile p) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${tr('Remove')} ${p.display}?'),
        content: Text(tr(
            'They will need their password to sign in on this tablet again.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Remove'))),
        ],
      ),
    );
    if (yes == true) {
      await s.forget(p.username);
      setState(() => _picked = null);
    }
  }

  Widget _pinFor(Session s, StaffProfile p) {
    final tries = _tries[p.username] ?? 0;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      _avatar(p, size: 72),
      const SizedBox(height: 10),
      Text(p.display,
          style: const TextStyle(
              fontSize: 22, fontWeight: FontWeight.w900, color: _ink)),
      Text(tr('Enter your PIN'), style: const TextStyle(color: _slate)),
      const SizedBox(height: 18),
      if (tries >= 5)
        Column(children: [
          Text(tr('Too many wrong PINs. Sign in with the password.'),
              style: const TextStyle(color: Colors.red)),
          const SizedBox(height: 12),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _green),
              onPressed: s.addPerson,
              child: Text(tr('Sign in with password'))),
        ])
      else
        PinPad(
          error: tr('Wrong PIN'),
          onDone: (pin) async {
            final ok = await s.unlock(p, pin);
            if (!ok) setState(() => _tries[p.username] = tries + 1);
            return ok;
          },
        ),
      const SizedBox(height: 8),
      TextButton(
          onPressed: () => setState(() => _picked = null),
          child: Text(tr('Not you? Choose another person'))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final store = context.watch<PosData>().storeName;
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (store.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const AppIcon(Icons.lock_outline, color: _slate, size: 18),
                    const SizedBox(width: 6),
                    Text(store,
                        style: const TextStyle(
                            color: _slate, fontWeight: FontWeight.w700)),
                  ]),
                ),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: _picked == null ||
                        !s.profiles.any((p) => p.username == _picked!.username)
                    ? _picker(s)
                    : _pinFor(s, _picked!),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
