import 'package:flutter/material.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'more_screen.dart';
import 'orders_tab.dart';
import 'order_screen.dart';
import 'pickup_screen.dart';
import 'requests_screen.dart';
import 'tables_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.mode});
  final StaffMode mode;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => context.read<PosData>().load(force: true));
  }

  bool get _cashier => widget.mode == StaffMode.cashier;

  @override
  Widget build(BuildContext context) {
    final data = context.watch<PosData>();
    final session = context.watch<Session>();

    if (!data.isLoaded) {
      return Scaffold(
        appBar: AppBar(
            title: Text(_cashier ? 'Cashier' : 'Waiter'),
            actions: [_menu(session)]),
        body: data.error != null
            ? ErrorView(
                message: data.error!, onRetry: () => data.load(force: true))
            : const Center(child: CircularProgressIndicator()),
      );
    }

    final pages = _cashier
        ? <Widget>[
            const OrderScreen(),
            TablesScreen(cashier: true),
            const OrdersTab(),
            const MoreScreen()
          ]
        : <Widget>[
            TablesScreen(cashier: false),
            const PickupScreen(),
            const RequestsScreen()
          ];
    final titles = _cashier
        ? ['New sale', 'Tables', 'Orders', 'More']
        : ['Tables', 'Ready to serve', 'Guest requests'];
    final destinations = _cashier
        ? const [
            NavigationDestination(
                icon: AppIcon(Icons.add_shopping_cart_outlined),
                selectedIcon: AppIcon(Icons.add_shopping_cart),
                label: 'New sale'),
            NavigationDestination(
                icon: AppIcon(Icons.table_restaurant_outlined),
                selectedIcon: AppIcon(Icons.table_restaurant),
                label: 'Tables'),
            NavigationDestination(
                icon: AppIcon(Icons.receipt_long_outlined),
                selectedIcon: AppIcon(Icons.receipt_long),
                label: 'Orders'),
            NavigationDestination(
                icon: AppIcon(Icons.more_horiz),
                selectedIcon: AppIcon(Icons.more_horiz),
                label: 'More'),
          ]
        : const [
            NavigationDestination(
                icon: AppIcon(Icons.table_restaurant_outlined),
                selectedIcon: AppIcon(Icons.table_restaurant),
                label: 'Tables'),
            NavigationDestination(
                icon: AppIcon(Icons.room_service_outlined),
                selectedIcon: AppIcon(Icons.room_service),
                label: 'Pickup'),
            NavigationDestination(
                icon: AppIcon(Icons.notifications_none),
                selectedIcon: AppIcon(Icons.notifications),
                label: 'Requests'),
          ];

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(titles[_tab],
              style: const TextStyle(fontWeight: FontWeight.w700)),
          Text(
              '${data.storeName} · ${session.name?.isNotEmpty == true ? session.name : session.username}',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        ]),
        actions: [_menu(session)],
      ),
      body: IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: destinations,
      ),
    );
  }

  Widget _menu(Session session) {
    final both = session.canCashier && session.canWaiter;
    return PopupMenuButton<String>(
      onSelected: (v) async {
        switch (v) {
          case 'refresh':
            await context.read<PosData>().load(force: true);
            if (mounted) showMessage(context, 'Menu and tables refreshed');
          case 'switch':
            session.chooseMode(null);
          case 'signout':
            session.signOut();
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
            value: 'refresh',
            child: ListTile(
                leading: AppIcon(Icons.refresh), title: Text('Refresh menu'))),
        if (both)
          PopupMenuItem(
            value: 'switch',
            child: ListTile(
              leading: const AppIcon(Icons.swap_horiz),
              title: Text(_cashier ? 'Switch to waiter' : 'Switch to cashier'),
            ),
          ),
        const PopupMenuItem(
            value: 'signout',
            child: ListTile(
                leading: AppIcon(Icons.logout), title: Text('Sign out'))),
      ],
    );
  }
}
