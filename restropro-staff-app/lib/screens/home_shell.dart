import 'package:flutter/material.dart';
import '../widgets/loading.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../core/staff_api.dart';
import '../core/offline_queue.dart';
import 'dart:async';

import '../core/print_agent.dart';
import '../widgets/staff_pin.dart';
import 'print_agent_screen.dart';
import 'owner_screen.dart';
import '../widgets/attendance.dart';
import '../core/updater.dart';
import '../state/alerts.dart';
import '../widgets/offline_banner.dart';
import '../state/background_alerts.dart';
import '../state/cart.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'customers_screen.dart';
import 'more_screen.dart';
import 'orders_tab.dart';
import 'order_screen.dart';
import 'pickup_screen.dart';
import 'requests_screen.dart';
import 'tables_screen.dart';

/// Last time anyone touched the screen (for auto-lock).
DateTime lastStaffTouch = DateTime.now();

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.mode});
  final StaffMode mode;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  bool _onScreen = true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _onScreen = state == AppLifecycleState.resumed;
  }

  int _tab = 0;

  /// The New sale ticket, owned here so the rail can attach a customer.
  final Cart _sale = Cart();

  AlertWatcher? _alerts;
  int _openRequests = 0;
  int _pendingQr = 0;

  void _startAlerts() {
    _alerts = AlertWatcher(
      api: context.read<StaffApi>(),
      watchRequests: true,
      watchQr: _cashier,
      onCounts: (r, q) {
        if (!mounted) return;
        if (r != _openRequests || q != _pendingQr) {
          setState(() {
            _openRequests = r;
            _pendingQr = q;
          });
        }
      },
      onAlert: _showAlert,
      isForeground: () => _onScreen,
    )..start();
    WidgetsBinding.instance.addObserver(this);
    BackgroundAlerts.start();
    OfflineQueue.instance.start(context.read<StaffApi>().api);
    PrintAgent.instance.load(context.read<StaffApi>().api.baseUrl);
    _idleTimer =
        Timer.periodic(const Duration(seconds: 15), (_) => _checkIdle());
    _maybeAskPin();
    _checkClock();
    _checkUpdate();
    if (context.read<Session>().canSeeOwner) {
      _checkLowStock();
      _lowStockTimer =
          Timer.periodic(const Duration(minutes: 10), (_) => _checkLowStock());
    }
  }

  // ── In-app update: the server's /staff-app/latest.json ──
  Future<void> _checkUpdate({bool force = false}) async {
    final server = context.read<StaffApi>().api.baseUrl;
    final rel = await Updater.check(server, force: force);
    if (!mounted) return;
    if (rel == null) {
      if (force) showMessage(context, tr('This app is up to date.'));
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 15),
      content: Text('${tr('A new version is ready')}'
          '${rel['version'] != null ? ' (${rel['version']})' : ''}'
          '${rel['notes'] != null ? ' · ${rel['notes']}' : ''}'),
      action: SnackBarAction(
          label: tr('Update'),
          onPressed: () => Updater.install(context, server)),
    ));
  }

  // ── Low stock: managers get a heads-up when an ingredient runs low ──
  Timer? _lowStockTimer;
  static final _lowSeen = <String>{};

  Future<void> _checkLowStock() async {
    try {
      final d = await context.read<StaffApi>().api.get('/dashboard');
      final low = ((d is Map ? d['lowStockAlerts'] : null) as List? ?? [])
          .whereType<Map>()
          .toList();
      final today = DateTime.now().toIso8601String().substring(0, 10);
      final fresh = low
          .where((e) => _lowSeen.add('$today-${e['id']}-${e['status']}'))
          .toList();
      if (fresh.isEmpty || !mounted) return;
      final names = fresh.map((e) => '${e['title']}').take(3).join(', ');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: const Color(0xFFEA580C),
        duration: const Duration(seconds: 10),
        content: Text('${tr('Low stock')}: $names'
            '${fresh.length > 3 ? ' +${fresh.length - 3}' : ''}'),
        action: SnackBarAction(
            label: tr('View'),
            textColor: Colors.white,
            onPressed: () => Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const OwnerScreen()))),
      ));
    } catch (_) {}
  }

  /// After sign-in or a staff switch, remind a person who has a shift today
  /// but hasn't clocked in.
  Future<void> _checkClock() async {
    await Attendance.refresh(context.read<StaffApi>());
    if (!mounted || Attendance.clockedIn || Attendance.shiftName == null) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('${tr('Not clocked in')} · ${Attendance.subtitle()}'),
      duration: const Duration(seconds: 8),
      action: SnackBarAction(
          label: tr('Clock in'), onPressed: () => Attendance.toggle(context)),
    ));
  }

  // ── Staff PIN: ask once after a password sign-in; lock when idle ──
  static final _askedPin = <String>{};
  Timer? _idleTimer;

  Future<void> _maybeAskPin() async {
    final s = context.read<Session>();
    if (s.hasPin || s.username == null || _askedPin.contains(s.username)) {
      return;
    }
    _askedPin.add(s.username!);
    await Future.delayed(const Duration(milliseconds: 600));
    if (mounted) await setPinFlow(context, firstTime: true);
  }

  void _checkIdle() {
    final s = context.read<Session>();
    if (s.autoLockMinutes <= 0 || !s.hasPin) return;
    if (DateTime.now().difference(lastStaffTouch).inMinutes >=
        s.autoLockMinutes) {
      s.lock();
    }
  }

  void _showAlert(StaffAlert a) {
    if (!mounted) return;
    final req = a.kind == 'request';
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 8),
      backgroundColor: req ? const Color(0xFFDC2626) : const Color(0xFFD97706),
      content: Row(children: [
        AppIcon(req ? Icons.notifications : Icons.qr_code_2,
            color: Colors.white),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.title,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: Colors.white)),
                Text(a.subtitle, style: const TextStyle(color: Colors.white)),
              ]),
        ),
      ]),
      action: SnackBarAction(
        label: tr('View'),
        textColor: Colors.white,
        onPressed: () => _openAlert(a),
      ),
    ));
  }

  void _openAlert(StaffAlert a) {
    if (!_cashier) {
      setState(() => _tab = 2);
    } else if (a.kind == 'qr') {
      setState(() => _tab = 2);
    } else {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Scaffold(
              appBar: AppBar(title: Text(tr('Guest requests'))),
              body: const RequestsScreen())));
    }
  }

  Future<void> _alertSettings() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('Alerts')),
          contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SwitchListTile(
              title: Text(tr('Sound')),
              subtitle: Text(tr('Chime for new guest requests and QR orders')),
              value: AlertWatcher.sound,
              onChanged: (v) async {
                await AlertWatcher.setPref('sound', v);
                setD(() {});
              },
            ),
            SwitchListTile(
              title: Text(tr('Vibration')),
              value: AlertWatcher.vibrate,
              onChanged: (v) async {
                await AlertWatcher.setPref('vibrate', v);
                setD(() {});
              },
            ),
            SwitchListTile(
              title: Text(tr('Repeat until handled')),
              subtitle: Text(tr('Every 30 seconds while a request is new')),
              value: AlertWatcher.repeat,
              onChanged: (v) async {
                await AlertWatcher.setPref('repeat', v);
                setD(() {});
              },
            ),
          ]),
          actions: [
            TextButton.icon(
                onPressed: () => _alerts?.ring(),
                icon: const AppIcon(Icons.volume_up),
                label: Text(tr('Test'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx), child: Text(tr('Done'))),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _alerts?.dispose();
    BackgroundAlerts.stop();
    OfflineQueue.instance.stop();
    PrintAgent.instance.disconnect();
    _idleTimer?.cancel();
    _lowStockTimer?.cancel();
    _sale.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<PosData>().load(force: true);
      _startAlerts();
    });
  }

  bool get _cashier => widget.mode == StaffMode.cashier;

  @override
  Widget build(BuildContext context) {
    final data = context.watch<PosData>();
    final session = context.watch<Session>();

    if (!data.isLoaded) {
      return Scaffold(
        appBar: AppBar(
            title: Text(_cashier ? tr('Cashier') : tr('Waiter')),
            actions: [_menu(session)]),
        body: data.error != null
            ? ErrorView(
                message: data.error!, onRetry: () => data.load(force: true))
            : const BrandLoader(message: 'Loading menu and tables'),
      );
    }

    final pages = _cashier
        ? <Widget>[
            OrderScreen(cart: _sale),
            TablesScreen(cashier: true),
            const OrdersTab(),
            CustomersScreen(onStartOrder: (c) {
              _sale.setCustomer(c);
              setState(() => _tab = 0);
              showMessage(context, '${c.displayName} is on the ticket');
            }),
            const MoreScreen()
          ]
        : <Widget>[
            TablesScreen(cashier: false),
            const PickupScreen(),
            const RequestsScreen()
          ];
    final titles = _cashier
        ? ['New sale', tr('Tables'), tr('Orders'), tr('Customers'), tr('More')]
            .map(tr)
            .toList()
        : ['Tables', 'Ready to serve', 'Guest requests'].map(tr).toList();
    final destinations = _cashier
        ? [
            NavigationDestination(
                icon: AppIcon(Icons.add_shopping_cart_outlined),
                selectedIcon: AppIcon(Icons.add_shopping_cart),
                label: tr('New sale')),
            NavigationDestination(
                icon: AppIcon(Icons.table_restaurant_outlined),
                selectedIcon: AppIcon(Icons.table_restaurant),
                label: tr('Tables')),
            NavigationDestination(
                icon: _badge(AppIcon(Icons.receipt_long_outlined), _pendingQr),
                selectedIcon: _badge(AppIcon(Icons.receipt_long), _pendingQr),
                label: tr('Orders')),
            NavigationDestination(
                icon: AppIcon(Icons.person_outline),
                selectedIcon: AppIcon(Icons.person),
                label: tr('Customers')),
            NavigationDestination(
                icon: AppIcon(Icons.more_horiz),
                selectedIcon: AppIcon(Icons.more_horiz),
                label: tr('More')),
          ]
        : [
            NavigationDestination(
                icon: AppIcon(Icons.table_restaurant_outlined),
                selectedIcon: AppIcon(Icons.table_restaurant),
                label: tr('Tables')),
            NavigationDestination(
                icon: AppIcon(Icons.room_service_outlined),
                selectedIcon: AppIcon(Icons.room_service),
                label: tr('Pickup')),
            NavigationDestination(
                icon: _badge(AppIcon(Icons.notifications_none), _openRequests),
                selectedIcon:
                    _badge(AppIcon(Icons.notifications), _openRequests),
                label: tr('Requests')),
          ];

    final wide = MediaQuery.sizeOf(context).width >= 900;
    // Pages whose own header row carries the ⋮ menu on phones/portrait.
    final ownHeader = _cashier ? const {0, 1, 2, 3} : const {0};
    final who =
        session.name?.isNotEmpty == true ? session.name! : session.username;
    return Scaffold(
      // Tablet: no top header, the rail carries store, user and the menu.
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
                    selectedIndex: _tab,
                    onDestinationSelected: (i) => setState(() => _tab = i),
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
                      for (final d in destinations)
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
                Expanded(
                  child: Column(children: [
                    const OfflineBanner(),
                    Expanded(child: IndexedStack(index: _tab, children: pages)),
                  ]),
                ),
              ]),
            )
          : SafeArea(
              bottom: false,
              child: Column(children: [
                const OfflineBanner(),
                Expanded(
                    child: ShellMenu(
                  menu: _menu(session),
                  child: IndexedStack(index: _tab, children: [
                    for (var i = 0; i < pages.length; i++)
                      ownHeader.contains(i)
                          ? pages[i]
                          : Column(children: [
                              _slimTitle(titles[i], session),
                              Expanded(child: pages[i]),
                            ]),
                  ]),
                )),
              ]),
            ),
      bottomNavigationBar: wide
          ? null
          : _PillNavBar(
              selected: _tab,
              onTap: (i) => setState(() => _tab = i),
              items: destinations,
            ),
    );
  }

  static Widget _badge(Widget icon, int n) => n == 0
      ? icon
      : Badge(
          label: Text('$n'),
          backgroundColor: const Color(0xFFDC2626),
          child: icon);

  /// Phone/portrait title row for pages without a header of their own.
  Widget _slimTitle(String title, Session session) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 4, 0),
        child: Row(children: [
          Expanded(
            child: Text(title,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          ),
          _menu(session),
        ]),
      );

  Widget _menu(Session session) {
    final data = context.read<PosData>();
    final who =
        session.name?.isNotEmpty == true ? session.name! : session.username;
    final both = session.canCashier && session.canWaiter;
    return PopupMenuButton<String>(
      onSelected: (v) async {
        switch (v) {
          case 'refresh':
            await context.read<PosData>().load(force: true);
            if (mounted) showMessage(context, tr('Menu and tables refreshed'));
          case 'owner':
            await Navigator.of(context)
                .push(MaterialPageRoute(builder: (_) => const OwnerScreen()));
          case 'update':
            if (Updater.available.value != null) {
              await Updater.install(
                  context, context.read<StaffApi>().api.baseUrl);
            } else {
              await _checkUpdate(force: true);
            }
          case 'clock':
            await Attendance.toggle(context);
            if (mounted) setState(() {});
          case 'lock':
            if (!session.hasPin) {
              final ok = await setPinFlow(context, firstTime: true);
              if (!ok) return;
            }
            session.lock();
          case 'pin':
            await staffPinSettings(context);
            if (mounted) setState(() {});
          case 'agent':
            await Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const PrintAgentScreen()));
            if (mounted) setState(() {});
          case 'alerts':
            await _alertSettings();
          case 'lang':
            await AppLang.set(AppLang.isKhmer ? 'en' : 'km');
            if (mounted) setState(() {});
          case 'switch':
            session.chooseMode(null);
          case 'signout':
            session.signOut();
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          enabled: false,
          child: ListTile(
              leading: CircleAvatar(
                radius: 16,
                backgroundColor: const Color(0xFF44A13D),
                child: Text(
                    data.storeName.isEmpty
                        ? 'P'
                        : data.storeName.characters.first.toUpperCase(),
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w900)),
              ),
              title: Text(data.storeName,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, color: Colors.black87)),
              subtitle: Text('$who')),
        ),
        const PopupMenuDivider(),
        if (session.canSeeOwner)
          PopupMenuItem(
              value: 'owner',
              child: ListTile(
                  leading: const AppIcon(Icons.insights),
                  title: Text(tr('Owner view')),
                  subtitle: Text(tr('Today at a glance')))),
        PopupMenuItem(
            value: 'clock',
            child: ListTile(
                leading: AppIcon(Icons.timer_outlined,
                    color:
                        Attendance.clockedIn ? const Color(0xFF44A13D) : null),
                title: Text(
                    Attendance.clockedIn ? tr('Clock out') : tr('Clock in')),
                subtitle: Text(Attendance.subtitle()))),
        PopupMenuItem(
            value: 'lock',
            child: ListTile(
                leading: const AppIcon(Icons.switch_account),
                title: Text(tr('Switch staff')),
                subtitle: Text(tr('Lock and pick a person')))),
        PopupMenuItem(
            value: 'pin',
            child: ListTile(
                leading: const AppIcon(Icons.pin),
                title: Text(tr('Staff PIN')),
                subtitle: Text(session.autoLockMinutes > 0
                    ? '${tr('Auto-lock')} ${session.autoLockMinutes} ${tr('min')}'
                    : (session.hasPin ? tr('PIN is set') : tr('No PIN yet'))))),
        PopupMenuItem(
            value: 'lang',
            child: ListTile(
                leading: const AppIcon(Icons.translate),
                title: Text(AppLang.isKhmer ? 'English' : 'ខ្មែរ (Khmer)'),
                subtitle: Text(tr('Language')))),
        PopupMenuItem(
            value: 'alerts',
            child: ListTile(
                leading: const AppIcon(Icons.notifications),
                title: Text(tr('Alerts')),
                subtitle: Text(
                    AlertWatcher.sound ? tr('Sound on') : tr('Sound off')))),
        PopupMenuItem(
            value: 'update',
            child: ListTile(
                leading: AppIcon(Icons.system_update,
                    color: Updater.available.value != null
                        ? const Color(0xFF44A13D)
                        : null),
                title: Text(Updater.available.value != null
                    ? tr('Update app')
                    : tr('Check for updates')),
                subtitle: Text(Updater.available.value != null
                    ? '${tr('New version')} ${Updater.available.value!['version'] ?? ''}'
                    : tr('Get the newest version from your server')))),
        PopupMenuItem(
            value: 'agent',
            child: ListTile(
                leading: const AppIcon(Icons.print_outlined),
                title: Text(tr('Print agent')),
                subtitle: Text(tr(PrintAgent.instance.enabled
                    ? (PrintAgent.instance.status.value == 'connected'
                        ? 'Connected · printing'
                        : 'Connecting…')
                    : 'Off')))),
        PopupMenuItem(
            value: 'refresh',
            child: ListTile(
                leading: AppIcon(Icons.refresh),
                title: Text(tr('Refresh menu')))),
        if (both || session.canKitchen)
          PopupMenuItem(
            value: 'switch',
            child: ListTile(
              leading: const AppIcon(Icons.swap_horiz),
              title: Text(session.canKitchen
                  ? tr('Change mode')
                  : (_cashier
                      ? tr('Switch to waiter')
                      : tr('Switch to cashier'))),
            ),
          ),
        PopupMenuItem(
            value: 'signout',
            child: ListTile(
                leading: AppIcon(Icons.logout), title: Text(tr('Sign out')))),
      ],
    );
  }
}

/// Phone / portrait bottom bar: the current tab is a green pill with its
/// icon and name; the others are icons only (name on long-press).
class _PillNavBar extends StatelessWidget {
  const _PillNavBar(
      {required this.selected, required this.onTap, required this.items});
  final int selected;
  final ValueChanged<int> onTap;
  final List<NavigationDestination> items;

  static const _green = Color(0xFF2E7D25);
  static const _grey = Color(0xFF94A3B8);

  @override
  Widget build(BuildContext context) {
    // Floating rounded bar, clear of the screen edges and system bar.
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x1F0F172A),
                  blurRadius: 24,
                  offset: Offset(0, 6))
            ],
          ),
          child: SizedBox(
            height: 64,
            child: Row(children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  flex: i == selected ? 2 : 1,
                  child: Tooltip(
                    message: items[i].label,
                    child: Semantics(
                      button: true,
                      selected: i == selected,
                      label: items[i].label,
                      excludeSemantics: true,
                      child: InkResponse(
                        onTap: () => onTap(i),
                        radius: 32,
                        highlightColor: Colors.transparent,
                        child: Center(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                            height: 44,
                            padding: EdgeInsets.symmetric(
                                horizontal: i == selected ? 16 : 10),
                            decoration: BoxDecoration(
                              color: i == selected
                                  ? const Color(0xFFDCF2D8)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(22),
                            ),
                            child: IconTheme(
                              data: IconThemeData(
                                  size: 26,
                                  color: i == selected ? _green : _grey),
                              child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    i == selected
                                        ? (items[i].selectedIcon ??
                                            items[i].icon)
                                        : items[i].icon,
                                    if (i == selected) ...[
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(items[i].label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                height: 1.6,
                                                fontSize: 14,
                                                fontWeight: FontWeight.w800,
                                                color: _green)),
                                      ),
                                    ],
                                  ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
