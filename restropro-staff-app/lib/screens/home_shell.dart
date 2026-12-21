import 'package:flutter/material.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../state/cart.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/customer_sheet.dart';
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

  /// The New sale ticket, owned here so the rail can attach a customer.
  final Cart _sale = Cart();

  @override
  void dispose() {
    _sale.dispose();
    super.dispose();
  }

  Future<void> _pickCustomer() async {
    setState(() => _tab = 0);
    final c = await pickCustomer(context);
    if (c != null) _sale.setCustomer(c);
  }

  static const _custSlot = 3;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => context.read<PosData>().load(force: true));
  }

  bool get _cashier => widget.mode == StaffMode.cashier;

  /// Person icon, or the attached customer's initial in a green circle.
  Widget _customerIcon({double size = 32}) => ListenableBuilder(
        listenable: _sale,
        builder: (context, _) {
          final c = _sale.customer;
          return Tooltip(
            message: c == null ? 'Customer' : 'Customer: ${c.displayName}',
            child: c == null
                ? AppIcon(Icons.person,
                    size: size, color: const Color(0xFF64748B))
                : CircleAvatar(
                    radius: size / 2 + 1,
                    backgroundColor: const Color(0xFF44A13D),
                    child: Text(
                        c.displayName.isEmpty
                            ? '?'
                            : c.displayName[0].toUpperCase(),
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 16)),
                  ),
          );
        },
      );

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
            OrderScreen(cart: _sale),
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

    final wide = MediaQuery.sizeOf(context).width >= 900;
    final who =
        session.name?.isNotEmpty == true ? session.name! : session.username;
    return Scaffold(
      // Tablet: no top header, the rail carries store, user and the menu.
      appBar: wide
          ? null
          : AppBar(
              title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titles[_tab],
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                        '${data.storeName} · ${session.name?.isNotEmpty == true ? session.name : session.username}',
                        style: TextStyle(
                            fontSize: 12, color: Colors.grey.shade600)),
                  ]),
              actions: [
                if (_cashier)
                  IconButton(
                      onPressed: _pickCustomer, icon: _customerIcon(size: 26)),
                _menu(session)
              ],
            ),
      // Tablet: navigation on a slim left rail like the web POS, so the
      // menu and ticket get the full height. Phone: bottom bar.
      body: wide
          ? SafeArea(
              child: Row(children: [
                Container(
                  decoration: const BoxDecoration(
                      border:
                          Border(right: BorderSide(color: Color(0xFFE3E5E8)))),
                  child: NavigationRail(
                    backgroundColor: Colors.white,
                    // Cashier rail: New sale, Tables, Orders, Customer, More.
                    // Customer is an action (pick for the ticket), not a page.
                    selectedIndex:
                        _cashier && _tab >= _custSlot ? _tab + 1 : _tab,
                    onDestinationSelected: (i) {
                      if (_cashier && i == _custSlot) {
                        _pickCustomer();
                      } else {
                        setState(
                            () => _tab = _cashier && i > _custSlot ? i - 1 : i);
                      }
                    },
                    labelType: NavigationRailLabelType.none,
                    minWidth: 72,
                    groupAlignment: -1,
                    leading: Tooltip(
                      message: '${data.storeName} · $who',
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12, bottom: 8),
                        child: CircleAvatar(
                          radius: 20,
                          backgroundColor: const Color(0xFF44A13D),
                          child: Text(
                              data.storeName.isEmpty
                                  ? 'P'
                                  : data.storeName.characters.first
                                      .toUpperCase(),
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900)),
                        ),
                      ),
                    ),
                    trailing: Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _menu(session),
                        ),
                      ),
                    ),
                    indicatorColor: const Color(0xFFDCF2D8),
                    selectedIconTheme:
                        const IconThemeData(color: Color(0xFF2E7D25), size: 34),
                    unselectedIconTheme:
                        const IconThemeData(color: Color(0xFF64748B), size: 32),
                    selectedLabelTextStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF2E7D25)),
                    unselectedLabelTextStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B)),
                    destinations: [
                      for (final d in _cashier
                          ? [
                              ...destinations.take(_custSlot),
                              NavigationDestination(
                                  icon: _customerIcon(), label: 'Customer'),
                              ...destinations.skip(_custSlot),
                            ]
                          : destinations)
                        NavigationRailDestination(
                          // Icon only; the name shows on long-press.
                          icon: Tooltip(message: d.label, child: d.icon),
                          selectedIcon:
                              Tooltip(message: d.label, child: d.selectedIcon),
                          label: Text(d.label),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                    ],
                  ),
                ),
                Expanded(child: IndexedStack(index: _tab, children: pages)),
              ]),
            )
          : IndexedStack(index: _tab, children: pages),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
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
