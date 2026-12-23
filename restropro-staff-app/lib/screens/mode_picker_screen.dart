import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../state/session.dart';

/// Shown when an account can work as both cashier and waiter.
class ModePickerScreen extends StatelessWidget {
  const ModePickerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    return Scaffold(
      appBar: AppBar(
        title: Text('Hi ${s.name?.isNotEmpty == true ? s.name : s.username}'),
        actions: [
          TextButton(onPressed: () => s.signOut(), child: Text(tr('Sign out'))),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: ListView(
              padding: const EdgeInsets.all(20),
              shrinkWrap: true,
              children: [
                Text(tr('How are you working today?'),
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 16),
                if (s.canCashier)
                  _ModeCard(
                    icon: Icons.point_of_sale,
                    title: tr('Cashier'),
                    subtitle:
                        tr('Quick sales, table bills, payments and receipts'),
                    onTap: () => s.chooseMode(StaffMode.cashier),
                  ),
                if (s.canWaiter)
                  _ModeCard(
                    icon: Icons.room_service_outlined,
                    title: tr('Waiter'),
                    subtitle: tr(
                        'Tables, take orders, serve ready food, guest requests'),
                    onTap: () => s.chooseMode(StaffMode.waiter),
                  ),
                if (s.canKitchen)
                  _ModeCard(
                    icon: Icons.soup_kitchen_outlined,
                    title: tr('Kitchen'),
                    subtitle: tr('Kitchen screen: new tickets, cooking, ready'),
                    onTap: () => s.chooseMode(StaffMode.kitchen),
                  ),
              ]),
        ),
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard(
      {required this.icon,
      required this.title,
      required this.subtitle,
      required this.onTap});
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(children: [
              CircleAvatar(
                  radius: 28,
                  backgroundColor: Colors.white,
                  child: AppIcon(icon, color: c, size: 28)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      Text(subtitle,
                          style: TextStyle(color: Colors.grey.shade600)),
                    ]),
              ),
              const AppIcon(Icons.chevron_right),
            ]),
          ),
        ),
      ),
    );
  }
}
