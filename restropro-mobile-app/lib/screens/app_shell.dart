import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'order_tracking_screen.dart';
import 'otp_login_sheet.dart';

/// Bottom navigation: Home · Menu · Orders · Account.
class AppShell extends ConsumerWidget {
  final StatefulNavigationShell shell;
  const AppShell({super.key, required this.shell});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = Theme.of(context).colorScheme.primary;
    final cartCount = ref.watch(cartProvider).totalCount;

    Widget tab(int i, IconData off, IconData on, String label, {int badge = 0}) {
      final selected = shell.currentIndex == i;
      return Expanded(
        child: InkResponse(
          onTap: () => shell.goBranch(i, initialLocation: i == shell.currentIndex),
          radius: 36,
          child: SizedBox(
            height: 64,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Badge(
                  isLabelVisible: badge > 0,
                  label: Text('$badge'),
                  backgroundColor: brand,
                  child: Icon(selected ? on : off, size: 26, color: selected ? brand : AppTheme.muted),
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? brand : AppTheme.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: shell,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
          boxShadow: [BoxShadow(color: Color(0x12000000), blurRadius: 20, offset: Offset(0, -4))],
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              tab(0, Icons.home_outlined, Icons.home_rounded, 'Home'),
              tab(1, Icons.restaurant_menu_outlined, Icons.restaurant_menu_rounded, 'Menu', badge: cartCount),
              tab(2, Icons.shopping_bag_outlined, Icons.shopping_bag_rounded, 'Orders'),
              tab(3, Icons.person_outline_rounded, Icons.person_rounded, 'Account'),
            ],
          ),
        ),
      ),
    );
  }
}

/// Orders tab: list when signed in, sign-in prompt otherwise.
class OrdersTab extends ConsumerWidget {
  const OrdersTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(authProvider).isLoggedIn) return const OrderListScreen();
    return Scaffold(
      appBar: AppBar(title: const Text('My Orders')),
      body: const _SignInPrompt(
        icon: Icons.receipt_long_rounded,
        title: 'Your orders live here',
        body: 'Sign in with your phone number to track current orders and see past ones.',
      ),
    );
  }
}

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final store = ref.watch(storeInitProvider).valueOrNull?.store;
    final loyalty = ref.watch(customerLoyaltyProvider).valueOrNull;
    final brand = Theme.of(context).colorScheme.primary;

    if (!auth.isLoggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('Account')),
        body: const _SignInPrompt(
          icon: Icons.person_rounded,
          title: 'Welcome',
          body: 'Sign in to save addresses, earn points and check out faster.',
        ),
      );
    }

    final c = auth.customer!;
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: AppTheme.tint(brand, 0.14),
                child: Text(
                  c.name.isEmpty ? '?' : c.name[0].toUpperCase(),
                  style: TextStyle(color: brand, fontSize: 24, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    Text(c.phone, style: const TextStyle(color: AppTheme.muted)),
                  ],
                ),
              ),
            ],
          ),
          if (loyalty != null && loyalty.enabled) ...[
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: AppTheme.tint(brand), borderRadius: BorderRadius.circular(16)),
              child: Row(
                children: [
                  Icon(Icons.card_giftcard_rounded, color: brand),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text('${loyalty.pointsBalance} points · ${loyalty.membershipTier}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  Text('≈ ${money(loyalty.redeemableValue)}', style: TextStyle(color: brand, fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          _AccountTile(icon: Icons.receipt_long_rounded, label: 'My orders', onTap: () => context.go('/orders')),
          _AccountTile(
            icon: Icons.location_on_outlined,
            label: 'Delivery addresses',
            onTap: () => context.push('/address-picker'),
          ),
          if (store != null && store.phone.isNotEmpty)
            _AccountTile(icon: Icons.call_outlined, label: 'Call ${store.name}', trailing: store.phone),
          const SizedBox(height: 8),
          _AccountTile(
            icon: Icons.logout_rounded,
            label: 'Sign out',
            danger: true,
            onTap: () => ref.read(authProvider.notifier).logout(),
          ),
        ],
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? trailing;
  final bool danger;
  final VoidCallback? onTap;

  const _AccountTile({required this.icon, required this.label, this.trailing, this.danger = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = danger ? Colors.red.shade700 : AppTheme.ink;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      minTileHeight: 56,
      leading: Icon(icon, color: color),
      title: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
      trailing: trailing != null
          ? Text(trailing!, style: const TextStyle(color: AppTheme.muted))
          : (onTap != null && !danger ? const Icon(Icons.chevron_right_rounded, color: AppTheme.muted) : null),
      onTap: onTap,
    );
  }
}

class _SignInPrompt extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const _SignInPrompt({required this.icon, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: AppTheme.tint(brand, 0.12), shape: BoxShape.circle),
              child: Icon(icon, color: brand, size: 34),
            ),
            const SizedBox(height: 16),
            Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(body, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.muted, height: 1.4)),
            const SizedBox(height: 20),
            FilledButton(onPressed: () => showOtpLoginSheet(context), child: const Text('Sign in with phone')),
          ],
        ),
      ),
    );
  }
}
