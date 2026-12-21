import 'package:flutter/material.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../models/menu.dart';
import '../models/orders.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/bill_print.dart';
import '../widgets/common.dart';
import 'order_screen.dart';
import 'payment_screen.dart';

const _slate900 = Color(0xFF0F172A);
const _slate500 = Color(0xFF64748B);
const _slate400 = Color(0xFF94A3B8);
const _slate200 = Color(0xFFE2E8F0);
const _slate100 = Color(0xFFF1F5F9);
const _green = Color(0xFF16A34A);
const _orange = Color(0xFFEA580C);

enum _Tab { all, dineIn, takeaway, unpaid, paid }

extension on _Tab {
  String get label => switch (this) {
        _Tab.all => 'All',
        _Tab.dineIn => 'Dine-in',
        _Tab.takeaway => 'Takeaway',
        _Tab.unpaid => 'Unpaid',
        _Tab.paid => 'Paid',
      };
}

extension _GroupX on OrderGroup {
  bool get isDineIn => tableId != null;
  String get key => tableId != null ? 't$tableId' : 'o${orders.first.id}';
  bool get isUnpaid => unpaidOrderIds.isNotEmpty;
  List<OrderLine> get activeItems => orders
      .expand((o) => o.items)
      .where((l) => l.status != 'cancelled')
      .toList();
  double get amount =>
      round2(activeItems.fold(0.0, (s, l) => s + l.price * l.quantity));
  int get readyCount => activeItems
      .where((l) => l.status == 'completed' || l.status == 'delivered')
      .length;
  DateTime? get started {
    final ds = orders.map((o) => o.date).whereType<DateTime>().toList()..sort();
    return ds.isEmpty ? null : ds.first;
  }

  bool test(_Tab t) => switch (t) {
        _Tab.all => true,
        _Tab.dineIn => isDineIn,
        _Tab.takeaway => !isDineIn,
        _Tab.unpaid => isUnpaid,
        _Tab.paid => !isUnpaid,
      };
}

String _elapsed(DateTime? d) {
  if (d == null) return '';
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 1) return 'now';
  if (m < 60) return '${m}m';
  final h = m ~/ 60;
  return m % 60 == 0 || h >= 10 ? '${h}h ${m % 60}m' : '${h}h ${m % 60}m';
}

/// Cashier: every active order, laid out like the web Orders page.
class OpenOrdersScreen extends StatefulWidget {
  const OpenOrdersScreen({super.key, this.leading});

  /// Shown at the start of the header row (the Open / QR switch).
  final Widget? leading;
  @override
  State<OpenOrdersScreen> createState() => _OpenOrdersScreenState();
}

class _OpenOrdersScreenState extends State<OpenOrdersScreen>
    with AutoRefresh<OpenOrdersScreen, List<OrderGroup>> {
  _Tab _tab = _Tab.all;
  String _q = '';
  String? _sel;
  final Set<int> _busyItems = {};

  @override
  Future<List<OrderGroup>> fetch() => context.read<StaffApi>().activeOrders();

  Future<void> _pay(OrderGroup g) async {
    await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => PaymentScreen.openOrders(
            orderIds: g.unpaidOrderIds, label: g.label)));
    refresh(silent: true);
  }

  Future<void> _complete(OrderGroup g) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Complete ${g.label}?'),
        content: const Text(
            'The order is paid. Completing it closes it and frees the table.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Back')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Complete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context
          .read<StaffApi>()
          .completeOrders(g.orders.map((o) => o.id).toList());
      if (mounted) showMessage(context, '${g.label} completed');
      refresh(silent: true);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  Future<void> _fire(int orderId, int course) async {
    try {
      final n =
          await context.read<StaffApi>().fireCourse(orderId, course: course);
      if (mounted) {
        showMessage(context,
            n > 0 ? 'Course $course sent to the kitchen' : 'Nothing on hold');
      }
      refresh(silent: true);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  Future<void> _advance(OrderLine l) async {
    final next = switch (l.status) {
      'created' => 'preparing',
      'preparing' => 'completed',
      'completed' => 'delivered',
      _ => null,
    };
    if (next == null) return;
    setState(() => _busyItems.add(l.id));
    try {
      await context.read<StaffApi>().setItemStatus(l.id, next);
      await refresh(silent: true);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busyItems.remove(l.id));
    }
  }

  void _addItems(OrderGroup g) async {
    if (!g.isDineIn) return;
    await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => OrderScreen(
            table:
                StoreTable(id: g.tableId!, title: g.label, floor: g.floor))));
    refresh(silent: true);
  }

  void _print(OrderGroup g) => printBill(
      context,
      g.isUnpaid ? g.unpaidOrderIds : g.orders.map((o) => o.id).toList(),
      g.label);

  @override
  Widget build(BuildContext context) {
    if (loadingFirst) return const Center(child: CircularProgressIndicator());
    if (loadError != null && value == null) {
      return ErrorView(message: loadError!, onRetry: refresh);
    }
    final money = context.read<PosData>().money;
    final canAdd = context.watch<Session>().canTakeOrders;
    final all = [...(value ?? <OrderGroup>[])]..sort((a, b) {
        final x = a.started, y = b.started;
        if (x == null) return y == null ? 0 : 1;
        if (y == null) return -1;
        return x.compareTo(y); // longest wait first
      });
    final unpaid = all.where((g) => g.isUnpaid).toList();
    final paid = all.where((g) => !g.isUnpaid).toList();
    var shown = all.where((g) => g.test(_tab)).toList();
    if (_q.isNotEmpty) {
      final q = _q.toLowerCase();
      shown = shown
          .where((g) =>
              g.label.toLowerCase().contains(q) ||
              g.orders.any((o) =>
                  o.tokenNo.contains(q) ||
                  (o.customerName ?? '').toLowerCase().contains(q)))
          .toList();
    }
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 900;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    OrderGroup? selected = shown.where((g) => g.key == _sel).firstOrNull;
    if (wide && selected == null && shown.isNotEmpty) selected = shown.first;

    final tabs = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final t in _Tab.values)
          _TabButton(
            label: t.label,
            count: all.where((g) => g.test(t)).length,
            selected: _tab == t,
            onTap: () => setState(() => _tab = t),
          ),
      ]),
    );
    final search = SizedBox(
      height: 44,
      child: TextField(
        onChanged: (v) => setState(() => _q = v.trim()),
        decoration: const InputDecoration(
          hintText: 'Search token, table, customer',
          prefixIcon: AppIcon(Icons.search, size: 20, color: _slate500),
          contentPadding: EdgeInsets.zero,
          filled: true,
          fillColor: _slate100,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(8)),
              borderSide: BorderSide.none),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(8)),
              borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(8)),
              borderSide: BorderSide.none),
        ),
      ),
    );

    // Thin stats strip instead of four big KPI cards.
    final longest = all.where((g) => g.started != null).firstOrNull;
    final stats = Wrap(spacing: 18, runSpacing: 4, children: [
      _Stat('Active', '${all.length}', _slate900,
          onTap: () => setState(() => _tab = _Tab.all)),
      _Stat('Unpaid', money.format(unpaid.fold(0.0, (s, g) => s + g.amount)),
          const Color(0xFFB45309),
          onTap: () => setState(() => _tab = _Tab.unpaid)),
      _Stat(
          'Paid', money.format(paid.fold(0.0, (s, g) => s + g.amount)), _green,
          onTap: () => setState(() => _tab = _Tab.paid)),
      _Stat(
          'Longest wait',
          longest == null
              ? '–'
              : '${_elapsed(longest.started)} · ${longest.label}',
          longest == null ? _slate500 : _ageColor(longest.started)),
    ]);

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        wide
            ? Row(children: [
                if (widget.leading != null) ...[
                  widget.leading!,
                  const SizedBox(width: 12),
                ],
                Expanded(child: tabs),
                const SizedBox(width: 12),
                SizedBox(width: 280, child: search),
              ])
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  if (widget.leading != null) ...[
                    widget.leading!,
                    const SizedBox(width: 10),
                  ],
                  Expanded(child: search),
                ]),
                const SizedBox(height: 6),
                tabs,
              ]),
        Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 8), child: stats),
        const Divider(height: 1),
      ]),
    );

    Widget detailFor(OrderGroup g, {bool inline = false}) => _OrderDetail(
          group: g,
          money: money,
          inline: inline,
          busyItems: _busyItems,
          onAdvance: _advance,
          onFire: _fire,
          onPay: () => _pay(g),
          onComplete: () => _complete(g),
          onPrint: () => _print(g),
          onAddItems: g.isDineIn && canAdd ? () => _addItems(g) : null,
        );

    final empty = const EmptyView(
        icon: Icons.receipt_long_outlined, text: 'No orders here');

    if (!wide) {
      return Column(children: [
        header,
        Expanded(
          child: RefreshIndicator(
            onRefresh: refresh,
            child: shown.isEmpty
                ? ListView(children: [
                    SizedBox(height: 300, child: empty),
                  ])
                : ListView.separated(
                    padding: EdgeInsets.only(bottom: 20 + safeBottom),
                    itemCount: shown.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final g = shown[i];
                      final open = g.key == _sel;
                      return Column(children: [
                        _OrderRow(
                          group: g,
                          money: money,
                          selected: open,
                          onTap: () =>
                              setState(() => _sel = open ? null : g.key),
                        ),
                        if (open) detailFor(g, inline: true),
                      ]);
                    },
                  ),
          ),
        ),
      ]);
    }

    return Column(children: [
      header,
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: width >= 1200 ? 400 : 340,
            child: RefreshIndicator(
              onRefresh: refresh,
              child: shown.isEmpty
                  ? ListView(children: [SizedBox(height: 300, child: empty)])
                  : ListView.separated(
                      padding: EdgeInsets.only(bottom: 12 + safeBottom),
                      itemCount: shown.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) => _OrderRow(
                        group: shown[i],
                        money: money,
                        selected: shown[i].key == selected?.key,
                        onTap: () => setState(() => _sel = shown[i].key),
                      ),
                    ),
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: selected == null
                ? const EmptyView(
                    icon: Icons.receipt_long_outlined,
                    text: 'Pick an order to see it')
                : detailFor(selected),
          ),
        ]),
      ),
    ]);
  }
}

/// grey < 15 min, amber 15–30 min, red > 30 min.
Color _ageColor(DateTime? d) {
  if (d == null) return _slate400;
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 15) return _slate500;
  if (m <= 30) return const Color(0xFFD97706);
  return const Color(0xFFE11D48);
}

String _typeLabel(OrderGroup g) {
  if (g.isDineIn) return g.label;
  return switch (g.orders.first.deliveryType) {
    'delivery' => 'Delivery',
    'roomservice' => 'Room Service',
    _ => 'Take Away',
  };
}

IconData _typeIcon(OrderGroup g) {
  if (g.isDineIn) return Icons.chair;
  return switch (g.orders.first.deliveryType) {
    'delivery' => Icons.delivery_dining,
    'roomservice' => Icons.room_service,
    _ => Icons.shopping_bag,
  };
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value, this.color, {this.onTap});
  final String label;
  final String value;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Text.rich(
        TextSpan(children: [
          TextSpan(text: '$label  ', style: const TextStyle(color: _slate500)),
          TextSpan(
              text: value,
              style: TextStyle(color: color, fontWeight: FontWeight.w800)),
        ]),
        style: const TextStyle(fontSize: 13),
      ),
    );
  }
}

class _TabButton extends StatelessWidget {
  const _TabButton(
      {required this.label,
      required this.count,
      required this.selected,
      required this.onTap});
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          border: Border(
              bottom: BorderSide(
                  color: selected ? primary : Colors.transparent, width: 3)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label,
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: selected ? _slate900 : _slate500)),
          const SizedBox(width: 6),
          Text('$count',
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: selected ? primary : _slate400)),
        ]),
      ),
    );
  }
}

/// One line per order: type icon, name, tokens, wait, total, paid dot.
class _OrderRow extends StatelessWidget {
  const _OrderRow(
      {required this.group,
      required this.money,
      required this.selected,
      required this.onTap});
  final OrderGroup group;
  final Money money;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = group;
    final items = g.activeItems;
    final allReady = items.isNotEmpty && g.readyCount == items.length;
    final first = g.orders.first;
    final sub = [
      if (g.isDineIn && (g.floor ?? '').isNotEmpty) g.floor!,
      g.orders.map((o) => '#${o.tokenNo}').join(', '),
      if ((first.customerName ?? '').isNotEmpty) first.customerName!,
    ].join(' · ');
    final bg = selected
        ? const Color(0xFFEAF5E8)
        : allReady
            ? const Color(0xFFF0FDF4)
            : Colors.white;
    return Material(
      color: bg,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
          decoration: BoxDecoration(
            border: Border(
                left: BorderSide(
                    color: selected ? _green : Colors.transparent, width: 3)),
          ),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              color: _slate100,
              alignment: Alignment.center,
              child: AppIcon(_typeIcon(g), size: 22, color: _slate500),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_typeLabel(g),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: _slate900)),
                    const SizedBox(height: 2),
                    Text(sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: _slate500)),
                    const SizedBox(height: 6),
                    Row(children: [
                      SizedBox(
                        width: 60,
                        child: LinearProgressIndicator(
                          value:
                              items.isEmpty ? 0 : g.readyCount / items.length,
                          minHeight: 3,
                          backgroundColor: _slate200,
                          color: const Color(0xFF10B981),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                          allReady
                              ? 'All ready'
                              : '${g.readyCount}/${items.length} ready',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: allReady ? _green : _slate400)),
                    ]),
                  ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(money.format(g.amount),
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: _slate900)),
              const SizedBox(height: 4),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (g.started != null)
                  Text(_elapsed(g.started),
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: _ageColor(g.started))),
                const SizedBox(width: 8),
                Tooltip(
                  message: g.isUnpaid ? 'Unpaid' : 'Paid',
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                        color: g.isUnpaid ? _orange : _green,
                        shape: BoxShape.circle),
                  ),
                ),
              ]),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// The selected order, laid out like the POS ticket.
class _OrderDetail extends StatelessWidget {
  const _OrderDetail({
    required this.group,
    required this.money,
    required this.busyItems,
    required this.onAdvance,
    required this.onPay,
    required this.onComplete,
    required this.onPrint,
    required this.onFire,
    this.onAddItems,
    this.inline = false,
  });
  final OrderGroup group;
  final Money money;
  final bool inline;
  final Set<int> busyItems;
  final ValueChanged<OrderLine> onAdvance;
  final void Function(int orderId, int course) onFire;
  final VoidCallback onPay;
  final VoidCallback onComplete;
  final VoidCallback onPrint;
  final VoidCallback? onAddItems;

  @override
  Widget build(BuildContext context) {
    final g = group;
    final unpaid = g.isUnpaid;
    final items = g.activeItems;
    final ready = g.readyCount;
    final allReady = items.isNotEmpty && ready == items.length;
    final first = g.orders.first;
    final held = {
      for (final o in g.orders)
        for (final l in o.items.where((l) => l.held)) (o.id, l.course ?? 2)
    };

    final head = Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Row(children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_typeLabel(g),
                style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: _slate900)),
            Text(
                [
                  if (g.isDineIn && (g.floor ?? '').isNotEmpty) g.floor!,
                  g.orders.map((o) => '#${o.tokenNo}').join(', '),
                  if ((first.customerName ?? '').isNotEmpty)
                    first.customerName!,
                ].join(' · '),
                style: const TextStyle(fontSize: 13, color: _slate500)),
          ]),
        ),
        if (g.started != null) ...[
          AppIcon(Icons.schedule, size: 16, color: _ageColor(g.started)),
          const SizedBox(width: 4),
          Text(_elapsed(g.started),
              style: TextStyle(
                  fontWeight: FontWeight.w800, color: _ageColor(g.started))),
          const SizedBox(width: 14),
        ],
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
              color: unpaid ? _orange : _green, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(unpaid ? 'Unpaid' : 'Paid',
            style: TextStyle(
                fontWeight: FontWeight.w800, color: unpaid ? _orange : _green)),
      ]),
    );

    final progress = Container(
      color: allReady ? const Color(0xFFF0FDF4) : null,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
      child: Row(children: [
        Expanded(
          child: LinearProgressIndicator(
            value: items.isEmpty ? 0 : ready / items.length,
            minHeight: 4,
            backgroundColor: _slate100,
            color: const Color(0xFF10B981),
          ),
        ),
        const SizedBox(width: 10),
        Text(allReady ? 'All ready · serve' : '$ready/${items.length} ready',
            style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: allReady ? _green : _slate500)),
      ]),
    );

    final heldBars = [
      for (final h in held)
        Container(
          color: const Color(0xFFFFFBEB),
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Row(children: [
            const AppIcon(Icons.pause_circle_outline,
                size: 18, color: Color(0xFFB45309)),
            const SizedBox(width: 6),
            Expanded(
              child: Text('Course ${h.$2} on hold',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: Color(0xFF92400E))),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFEA580C)),
              onPressed: () => onFire(h.$1, h.$2),
              icon: const AppIcon(Icons.local_fire_department, size: 18),
              label: Text('Fire C${h.$2}'),
            ),
          ]),
        ),
    ];

    final rows = [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
        _ItemRow(
            line: items[i],
            money: money,
            busy: busyItems.contains(items[i].id),
            onTap: () => onAdvance(items[i])),
      ]
    ];

    final iconBtn = ButtonStyle(
      backgroundColor: const WidgetStatePropertyAll(_slate100),
      foregroundColor: const WidgetStatePropertyAll(_slate900),
      shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
      minimumSize: const WidgetStatePropertyAll(Size(52, 52)),
      padding:
          const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 14)),
    );
    final footer = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFFE5E7EB)))),
      child: SizedBox(
        height: 52,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tooltip(
            message: 'Print bill',
            child: TextButton(
                style: iconBtn,
                onPressed: onPrint,
                child: const AppIcon(Icons.print_outlined, size: 22)),
          ),
          if (onAddItems != null) ...[
            const SizedBox(width: 8),
            TextButton.icon(
                style: iconBtn,
                onPressed: onAddItems,
                icon: const AppIcon(Icons.add, size: 22),
                label: const Text('Add items',
                    style: TextStyle(fontWeight: FontWeight.w700))),
          ],
          const SizedBox(width: 8),
          Expanded(
            child: SizedBox(
              height: 52,
              child: unpaid
                  ? FilledButton(
                      onPressed: onPay,
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF2E9B1E),
                          shape: const RoundedRectangleBorder()),
                      child: Text('Pay ${money.format(g.amount)}',
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800)),
                    )
                  : TextButton(
                      onPressed: onComplete,
                      style: TextButton.styleFrom(
                          backgroundColor: const Color(0xFFEAF5E8),
                          foregroundColor: const Color(0xFF15803D),
                          shape: const RoundedRectangleBorder()),
                      child: const Text('Complete',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
            ),
          ),
        ]),
      ),
    );

    if (inline) {
      return Container(
        color: const Color(0xFFFAFAFA),
        child: Column(children: [
          progress,
          ...heldBars,
          ...rows,
          footer,
        ]),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      head,
      progress,
      ...heldBars,
      const Divider(height: 1),
      Expanded(
        child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 4), children: rows),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Row(children: [
          const Text('Total',
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: _slate500)),
          const Spacer(),
          Text(money.format(g.amount),
              style: const TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w900, color: _slate900)),
        ]),
      ),
      footer,
    ]);
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow(
      {required this.line,
      required this.money,
      required this.busy,
      required this.onTap});
  final OrderLine line;
  final Money money;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = line;
    final (Color c, IconData? icon, String tip) = switch (l.status) {
      'preparing' => (
          const Color(0xFFF59E0B),
          Icons.local_fire_department,
          'Preparing – tap when ready'
        ),
      'completed' => (
          const Color(0xFF10B981),
          Icons.check,
          'Ready – tap when served'
        ),
      'delivered' => (const Color(0xFF0D9488), Icons.done_all, 'Served'),
      _ => (_slate400, null, 'In kitchen – tap to start preparing'),
    };
    final done = l.status == 'completed' || l.status == 'delivered';
    return InkWell(
      onTap: busy || l.status == 'delivered' ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Tooltip(
            message: tip,
            child: Container(
              width: 30,
              height: 30,
              color: icon == null ? _slate100 : c.withValues(alpha: 0.14),
              alignment: Alignment.center,
              child: busy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : (icon == null ? null : AppIcon(icon, size: 18, color: c)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: '${l.quantity}× ',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  TextSpan(text: l.title),
                  if (l.course != null || l.seat != null || l.held)
                    TextSpan(
                        text: [
                          '',
                          if (l.course != null) 'C${l.course}',
                          if (l.seat != null) 'S${l.seat}',
                          if (l.held) 'HELD',
                        ].join(' '),
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFB45309))),
                  if (l.variant != null)
                    TextSpan(
                        text: ' · ${l.variant}',
                        style: const TextStyle(color: _slate400)),
                ]),
                style: TextStyle(
                    fontSize: 15,
                    color: done ? _slate400 : _slate900,
                    decoration: l.status == 'delivered'
                        ? TextDecoration.lineThrough
                        : null),
              ),
              if (l.addons.isNotEmpty)
                Text('+ ${l.addons.join(', ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: _slate400)),
              if ((l.notes ?? '').isNotEmpty)
                Text('Note: ${l.notes}',
                    style: const TextStyle(
                        fontSize: 12, color: Color(0xFFB45309))),
            ]),
          ),
          Text(
              l.price * l.quantity == 0
                  ? ''
                  : money.format(l.price * l.quantity),
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: done ? _slate400 : _slate900)),
        ]),
      ),
    );
  }
}
