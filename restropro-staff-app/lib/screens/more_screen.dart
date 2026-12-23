import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'print_agent_screen.dart';
import 'owner_screen.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../models/menu.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'invoices_screen.dart';
import 'pos_layout_screen.dart';
import 'register_screen.dart';

/// Cashier "More" tab: register, invoices, sold-out board, account.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    void open(Widget w) =>
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));
    return ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      children: [
        if (session.canSeeOwner)
          ListTile(
            leading: const AppIcon(Icons.insights),
            title: Text(tr('Owner view')),
            subtitle:
                Text(tr('Today\'s sales, open bills, top items, cash drawers')),
            trailing: const AppIcon(Icons.chevron_right),
            onTap: () => open(const OwnerScreen()),
          ),
        ListTile(
          leading: const AppIcon(Icons.point_of_sale),
          title: Text(tr('Register')),
          subtitle: Text(tr('Open, cash in / out, close and count')),
          trailing: const AppIcon(Icons.chevron_right),
          onTap: () => open(const RegisterScreen()),
        ),
        ListTile(
          leading: const AppIcon(Icons.receipt),
          title: Text(tr('Invoices')),
          subtitle: Text(tr('Reprint, refund or void past sales')),
          trailing: const AppIcon(Icons.chevron_right),
          onTap: () => open(const InvoicesScreen()),
        ),
        ListTile(
          leading: const AppIcon(Icons.block),
          title: Text(tr('Sold-out board')),
          subtitle: Text(tr('Mark items sold out (86) or available')),
          trailing: const AppIcon(Icons.chevron_right),
          onTap: () => open(const SoldOutScreen()),
        ),
        ListTile(
          leading: const AppIcon(Icons.dashboard_customize_outlined),
          title: Text(tr('POS Layout')),
          subtitle: Text(tr('Tile size, photos, price, ticket side')),
          trailing: const AppIcon(Icons.chevron_right),
          onTap: () => open(const PosLayoutScreen()),
        ),
        ListTile(
          leading: const AppIcon(Icons.print_outlined),
          title: Text(tr('Print agent')),
          subtitle: Text(tr('Print web and app orders from this tablet')),
          trailing: const AppIcon(Icons.chevron_right),
          onTap: () => open(const PrintAgentScreen()),
        ),
        const Divider(),
        if (session.availableModes.length > 1)
          ListTile(
            leading: const AppIcon(Icons.swap_horiz),
            title: Text(session.canKitchen
                ? tr('Change mode')
                : tr('Switch to waiter')),
            onTap: () => session.chooseMode(null),
          ),
        ListTile(
          leading: const AppIcon(Icons.logout),
          title: Text(tr('Sign out')),
          onTap: session.signOut,
        ),
      ],
    );
  }
}

class SoldOutScreen extends StatefulWidget {
  const SoldOutScreen({super.key});
  @override
  State<SoldOutScreen> createState() => _SoldOutScreenState();
}

class _SoldOutScreenState extends State<SoldOutScreen> {
  String _q = '';
  bool _onlySoldOut = false;
  final Set<int> _busy = {};

  Future<void> _toggle(MenuItem item, bool soldOut) async {
    final api = context.read<StaffApi>();
    final data = context.read<PosData>();
    setState(() => _busy.add(item.id));
    try {
      await api.setSoldOut(item.id, soldOut);
      await data.load(force: true);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(item.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<PosData>();
    final q = _q.toLowerCase();
    final items = data.items
        .where((i) => !_onlySoldOut || i.isSoldOut)
        .where((i) => q.isEmpty || i.title.toLowerCase().contains(q))
        .toList();
    final count = data.items.where((i) => i.isSoldOut).length;
    return Scaffold(
      appBar: AppBar(title: Text('Sold-out board ($count)')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            decoration: InputDecoration(
                prefixIcon: AppIcon(Icons.search),
                hintText: tr('Search items')),
            onChanged: (v) => setState(() => _q = v),
          ),
        ),
        SwitchListTile(
          title: Text(tr('Show only sold out')),
          value: _onlySoldOut,
          onChanged: (v) => setState(() => _onlySoldOut = v),
        ),
        Expanded(
          child: ListView.builder(
            padding:
                EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final it = items[i];
              final busy = _busy.contains(it.id);
              return SwitchListTile(
                title: Text(it.title),
                subtitle: Text(it.isSoldOut ? 'Sold out' : tr('Available'),
                    style: TextStyle(
                        color: it.isSoldOut ? Colors.red : Colors.green)),
                value: !it.isSoldOut,
                onChanged: busy ? null : (v) => _toggle(it, !v),
              );
            },
          ),
        ),
      ]),
    );
  }
}
