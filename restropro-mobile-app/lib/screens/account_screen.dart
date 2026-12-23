import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/brand_config.dart';
import '../l10n/l10n.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import 'home_screen.dart' show PointsPanel;
import 'login_screen.dart';

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: tr('Sign out?'),
      body: tr('You will need a new Telegram code to sign in again.'),
      action: tr('Sign out'),
    );
    if (ok) await ref.read(authProvider.notifier).signOut();
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final ok = await confirm(
      context,
      title: tr('Delete your account?'),
      body: tr('Your saved addresses and devices are removed. The restaurant keeps its records of past orders.'),
      action: tr('Delete account'),
      danger: true,
    );
    if (!ok) return;
    try {
      await ref.read(authProvider.notifier).deleteAccount();
      ref.read(cartProvider.notifier).setDeliveryAddress(null);
      if (context.mounted) showMessage(context, tr('Your account was deleted.'));
    } catch (e) {
      if (context.mounted) showMessage(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = ref.watch(authProvider).customer;
    final loyalty = ref.watch(customerLoyaltyProvider).valueOrNull;
    final store = ref.watch(storeInitProvider).valueOrNull?.store;
    final several = (ref.watch(branchesProvider).valueOrNull?.length ?? 1) > 1;

    return Scaffold(
      appBar: AppBar(title: Text(tr('Account'))),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            if (customer == null)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Sign in with Telegram'),
                        style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(tr('Save addresses, follow your orders and collect points.'),
                        style: const TextStyle(fontSize: 15, height: 1.45, color: AppTheme.muted)),
                    const SizedBox(height: 14),
                    PrimaryButton(label: tr('Sign in'), onPressed: () => signIn(context)),
                  ],
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(customer.hasName ? customer.name : tr('Add your name'),
                            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                        Text(customer.phone, style: const TextStyle(fontSize: 16, color: AppTheme.muted)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr('Change name'),
                    onPressed: () => showDialog<void>(context: context, builder: (_) => const _NameDialog()),
                    icon: const AppIcon(Solar.pen, color: AppTheme.muted),
                  ),
                ],
              ),
            if (loyalty != null && loyalty.enabled) ...[const SizedBox(height: 16), PointsPanel(loyalty: loyalty)],
            const SizedBox(height: 16),
            _Item(Solar.heart, tr('Favourites'), onTap: () => context.push('/favourites')),
            _Item(Solar.pin, tr('Delivery addresses'), onTap: () => context.push('/addresses')),
            if (several)
              _Item(Solar.shop, tr('Branch'), value: store?.name, onTap: () => context.push('/branches')),
            _Item(
              Solar.language,
              tr('Language'),
              value: AppLang.isKhmer ? 'ខ្មែរ' : 'English',
              onTap: () => AppLang.set(AppLang.isKhmer ? 'en' : 'km'),
            ),
            if (store != null && store.phone.isNotEmpty)
              _Item(Solar.phone, tr('Call the restaurant'),
                  value: store.phone, onTap: () => launchUrl(Uri(scheme: 'tel', path: store.phone))),
            if (BrandConfig.privacyPolicyUrl.isNotEmpty)
              _Item(Solar.document, tr('Privacy policy'),
                  onTap: () => launchUrl(Uri.parse(BrandConfig.privacyPolicyUrl),
                      mode: LaunchMode.externalApplication)),
            if (customer != null) ...[
              _Item(Solar.logout, tr('Sign out'), onTap: () => _signOut(context, ref)),
              _Item(Solar.trash, tr('Delete account'), color: AppTheme.danger, onTap: () => _delete(context, ref)),
            ],
          ],
        ),
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item(this.icon, this.label, {this.value, this.color, required this.onTap});
  final Solar icon;
  final String label;
  final String? value;
  final Color? color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(
            children: [
              AppIcon(icon, size: 26, color: color ?? Theme.of(context).colorScheme.primary),
              const SizedBox(width: 14),
              Text(label, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: color)),
              const SizedBox(width: 12),
              Expanded(
                child: Text(value ?? '',
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, color: AppTheme.muted)),
              ),
              const SizedBox(width: 6),
              const AppIcon(Solar.next, size: 18, color: AppTheme.muted),
            ],
          ),
        ),
      );
}

class _NameDialog extends ConsumerStatefulWidget {
  const _NameDialog();

  @override
  ConsumerState<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends ConsumerState<_NameDialog> {
  late final _name = TextEditingController(
    text: ref.read(authProvider).customer?.hasName ?? false ? ref.read(authProvider).customer!.name : '',
  );
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      await ref.read(authProvider.notifier).updateName(_name.text.trim());
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(tr('Your name'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
        content: TextField(
          controller: _name,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(counterText: '', errorText: _error),
          onSubmitted: (_) => _save(),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(tr('Go back'))),
          TextButton(onPressed: _saving ? null : _save, child: Text(tr('Save name'))),
        ],
      );
}
