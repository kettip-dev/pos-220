import 'package:flutter/material.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../models/orders.dart';
import '../state/pos_data.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/bill_print.dart';
import '../widgets/common.dart';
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
        _Tab.all => 'All Orders',
        _Tab.dineIn => 'Dine-In',
        _Tab.takeaway => 'Takeaway & Delivery',
        _Tab.unpaid => 'Unpaid',
        _Tab.paid => 'Paid',
      };
}

extension _GroupX on OrderGroup {
  bool get isDineIn => tableId != null;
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
  const OpenOrdersScreen({super.key});
  @override
  State<OpenOrdersScreen> createState() => _OpenOrdersScreenState();
}

class _OpenOrdersScreenState extends State<OpenOrdersScreen>
    with AutoRefresh<OpenOrdersScreen, List<OrderGroup>> {
  _Tab _tab = _Tab.all;
  String _q = '';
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

  @override
  Widget build(BuildContext context) {
    if (loadingFirst) return const Center(child: CircularProgressIndicator());
    if (loadError != null && value == null) {
      return ErrorView(message: loadError!, onRetry: refresh);
    }
    final money = context.read<PosData>().money;
    final all = value ?? [];
    final unpaid = all.where((g) => g.isUnpaid).toList();
    final paid = all.where((g) => !g.isUnpaid).toList();
    final dine = all.where((g) => g.isDineIn).length;
    OrderGroup? longest;
    for (final g in all) {
      if (g.started == null) continue;
      if (longest == null || g.started!.isBefore(longest.started!)) {
        longest = g;
      }
    }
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
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    final kpis = [
      _Kpi(
          icon: Icons.receipt_long,
          color: _slate500,
          label: 'Active Orders',
          value: '${all.length}',
          sub: '$dine Dine-In · ${all.length - dine} Take Away',
          onTap: () => setState(() => _tab = _Tab.all)),
      _Kpi(
          icon: Icons.payments_outlined,
          color: const Color(0xFFD97706),
          label: 'Unpaid Balance',
          value: money.format(unpaid.fold(0.0, (s, g) => s + g.amount)),
          valueColor: const Color(0xFFB45309),
          sub: '${unpaid.length} Unpaid',
          onTap: () => setState(() => _tab = _Tab.unpaid)),
      _Kpi(
          icon: Icons.task_alt,
          color: _green,
          label: 'Paid & In Kitchen',
          value: money.format(paid.fold(0.0, (s, g) => s + g.amount)),
          valueColor: _green,
          sub: '${paid.length} Paid',
          onTap: () => setState(() => _tab = _Tab.paid)),
      _Kpi(
          icon: Icons.timer_outlined,
          color: const Color(0xFFE11D48),
          label: 'Longest Wait',
          value: longest == null ? '–' : _elapsed(longest.started),
          valueColor: const Color(0xFFE11D48),
          sub: longest?.label ?? 'No orders'),
    ];

    final tabs = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
          color: _slate100, borderRadius: BorderRadius.circular(14)),
      child: SingleChildScrollView(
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
      ),
    );
    final search = SizedBox(
      height: 46,
      child: TextField(
        onChanged: (v) => setState(() => _q = v.trim()),
        decoration: InputDecoration(
          hintText: 'Search token #, table, customer',
          prefixIcon: const AppIcon(Icons.search, size: 20),
          contentPadding: EdgeInsets.zero,
          filled: true,
          fillColor: Colors.white,
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: _slate200)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: BorderSide(
                  color: Theme.of(context).colorScheme.primary, width: 2)),
        ),
      ),
    );

    return RefreshIndicator(
      onRefresh: refresh,
      child: CustomScrollView(slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          sliver: SliverToBoxAdapter(
            child: wide
                ? Row(children: [
                    for (var i = 0; i < kpis.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(child: kpis[i]),
                    ]
                  ])
                : SizedBox(
                    height: 92,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: kpis.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 10),
                      itemBuilder: (_, i) =>
                          SizedBox(width: 230, child: kpis[i]),
                    ),
                  ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          sliver: SliverToBoxAdapter(
            child: wide
                ? Row(children: [
                    Expanded(
                        child: Align(
                            alignment: Alignment.centerLeft, child: tabs)),
                    const SizedBox(width: 10),
                    SizedBox(width: 300, child: search),
                  ])
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [tabs, const SizedBox(height: 8), search]),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          sliver: SliverToBoxAdapter(
            child: Text('Showing ${shown.length} orders',
                style: const TextStyle(
                    color: _slate400, fontWeight: FontWeight.w600)),
          ),
        ),
        if (shown.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: EmptyView(
                icon: Icons.receipt_long_outlined, text: 'No orders here'),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(14, 4, 14, 20 + safeBottom),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 440,
                mainAxisExtent: 350,
                crossAxisSpacing: 14,
                mainAxisSpacing: 14,
              ),
              delegate: SliverChildBuilderDelegate(
                (_, i) => _OrderCard(
                  group: shown[i],
                  money: money,
                  busyItems: _busyItems,
                  onAdvance: _advance,
                  onPay: () => _pay(shown[i]),
                  onComplete: () => _complete(shown[i]),
                  onFire: _fire,
                  onPrint: () => printBill(
                      context,
                      shown[i].isUnpaid
                          ? shown[i].unpaidOrderIds
                          : shown[i].orders.map((o) => o.id).toList(),
                      shown[i].label),
                ),
                childCount: shown.length,
              ),
            ),
          ),
      ]),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi(
      {required this.icon,
      required this.color,
      required this.label,
      required this.value,
      required this.sub,
      this.valueColor = _slate900,
      this.onTap});
  final IconData icon;
  final Color color;
  final String label;
  final String value;
  final String sub;
  final Color valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: _slate200)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12)),
              child: AppIcon(icon, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(label,
                        style: const TextStyle(
                            fontSize: 12,
                            color: _slate500,
                            fontWeight: FontWeight.w600)),
                    Text(value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            color: valueColor)),
                    Text(sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11, color: _slate400)),
                  ]),
            ),
          ]),
        ),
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
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: selected
              ? const [BoxShadow(color: Color(0x14000000), blurRadius: 4)]
              : null,
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label,
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: selected ? _slate900 : _slate500)),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
            decoration: BoxDecoration(
                color: selected ? primary : _slate200,
                borderRadius: BorderRadius.circular(10)),
            child: Text('$count',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : _slate500)),
          ),
        ]),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.group,
    required this.money,
    required this.busyItems,
    required this.onAdvance,
    required this.onPay,
    required this.onComplete,
    required this.onPrint,
    required this.onFire,
  });
  final void Function(int orderId, int course) onFire;
  final OrderGroup group;
  final Money money;
  final Set<int> busyItems;
  final ValueChanged<OrderLine> onAdvance;
  final VoidCallback onPay;
  final VoidCallback onComplete;
  final VoidCallback onPrint;

  @override
  Widget build(BuildContext context) {
    final g = group;
    final unpaid = g.isUnpaid;
    final stripe = unpaid ? const Color(0xFFFBBF24) : const Color(0xFF10B981);
    final items = g.activeItems;
    final ready = g.readyCount;
    final first = g.orders.first;
    final type = first.deliveryType;
    final tokens = g.orders.map((o) => '#${o.tokenNo}').join(', ');

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
            color: unpaid ? const Color(0xFFFECACA) : _slate200, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(width: 5, color: stripe),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
              child: Row(children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                      color: g.isDineIn
                          ? const Color(0xFFECFDF5)
                          : const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(12)),
                  child: AppIcon(
                      g.isDineIn
                          ? Icons.chair
                          : type == 'delivery'
                              ? Icons.delivery_dining
                              : Icons.shopping_bag,
                      color: g.isDineIn
                          ? const Color(0xFF059669)
                          : const Color(0xFF3B82F6)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                            g.isDineIn
                                ? g.label
                                : (type == 'delivery'
                                    ? 'Delivery'
                                    : type == 'roomservice'
                                        ? 'Room Service'
                                        : 'Take Away'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w900,
                                color: _slate900)),
                        Text(
                            [
                              if (g.isDineIn && (g.floor ?? '').isNotEmpty)
                                g.floor!,
                              tokens,
                              if ((first.customerName ?? '').isNotEmpty)
                                first.customerName!,
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, color: _slate500)),
                      ]),
                ),
                if (g.started != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                        color: const Color(0xFFFFF1F2),
                        borderRadius: BorderRadius.circular(10)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const AppIcon(Icons.schedule,
                          size: 14, color: Color(0xFFE11D48)),
                      const SizedBox(width: 4),
                      Text(_elapsed(g.started),
                          style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFE11D48))),
                    ]),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: Row(children: [
                _tag(
                    unpaid ? 'UNPAID' : 'PAID',
                    unpaid ? _orange : const Color(0xFF059669),
                    unpaid ? const Color(0xFFFFF7ED) : const Color(0xFFECFDF5),
                    dot: true),
                if (!g.isDineIn) ...[
                  const SizedBox(width: 6),
                  _tag(type == 'delivery' ? 'Delivery' : 'Take Away', _slate500,
                      _slate100),
                ],
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              child: Row(children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: items.isEmpty ? 0 : ready / items.length,
                      minHeight: 6,
                      backgroundColor: _slate100,
                      color: const Color(0xFF10B981),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text('$ready/${items.length} ready',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _slate500)),
              ]),
            ),
            for (final h in {
              for (final o in g.orders)
                for (final l in o.items.where((l) => l.held))
                  (o.id, l.course ?? 2)
            })
              Container(
                margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
                decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFFCD34D))),
                child: Row(children: [
                  const AppIcon(Icons.pause_circle_outline,
                      size: 18, color: Color(0xFFB45309)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text('Course ${h.$2} on hold',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF92400E))),
                  ),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFEA580C),
                        visualDensity: VisualDensity.compact),
                    onPressed: () => onFire(h.$1, h.$2),
                    icon: const AppIcon(Icons.local_fire_department, size: 18),
                    label: Text('Fire C${h.$2}'),
                  ),
                ]),
              ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 0, 12, 8),
                children: [
                  for (final l in items)
                    _ItemRow(
                        line: l,
                        busy: busyItems.contains(l.id),
                        onTap: () => onAdvance(l)),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              decoration: const BoxDecoration(
                  color: Color(0xFFFAFAFA),
                  border: Border(top: BorderSide(color: _slate100))),
              child: SizedBox(
                height: 52,
                child: Row(children: [
                  SizedBox(
                    width: 56,
                    child: OutlinedButton(
                      onPressed: onPrint,
                      style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          side: const BorderSide(color: _slate200),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14))),
                      child:
                          const AppIcon(Icons.print_outlined, color: _slate500),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: unpaid
                        ? FilledButton(
                            onPressed: onPay,
                            style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF2E9B1E),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14))),
                            child: _payRow(Icons.payments, 'Pay & Complete',
                                money.format(g.amount),
                                filled: true),
                          )
                        : OutlinedButton(
                            onPressed: onComplete,
                            style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF15803D),
                                side:
                                    const BorderSide(color: Color(0xFF86EFAC)),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14))),
                            child: _payRow(Icons.task_alt, 'Complete',
                                money.format(g.amount)),
                          ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  static Widget _payRow(IconData icon, String label, String amount,
          {bool filled = false}) =>
      Row(children: [
        AppIcon(icon, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: filled
              ? BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8))
              : null,
          child: Text(amount,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
        ),
      ]);

  static Widget _tag(String t, Color fg, Color bg, {bool dot = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration:
            BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (dot) ...[
            Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: fg, shape: BoxShape.circle)),
            const SizedBox(width: 5),
          ],
          Text(t,
              style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: dot ? FontWeight.w900 : FontWeight.w600)),
        ]),
      );
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.line, required this.busy, required this.onTap});
  final OrderLine line;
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
      borderRadius: BorderRadius.circular(10),
      onTap: busy || l.status == 'delivered' ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Tooltip(
            message: tip,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: icon == null ? Colors.white : c.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                    color: icon == null ? _slate200 : c.withValues(alpha: 0.5),
                    width: 1.5),
              ),
              child: busy
                  ? const Padding(
                      padding: EdgeInsets.all(9),
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : (icon == null ? null : AppIcon(icon, size: 18, color: c)),
            ),
          ),
          const SizedBox(width: 10),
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
        ]),
      ),
    );
  }
}
