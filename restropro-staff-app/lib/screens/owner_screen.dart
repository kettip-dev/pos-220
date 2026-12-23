import 'dart:async';

import 'package:flutter/material.dart';
import '../widgets/loading.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../l10n/l10n.dart';
import '../models/orders.dart';
import '../state/pos_data.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';

/// Owner view: today's sales, open bills, top items, payments and register
/// cash differences, from GET /dashboard, /orders and /register/sessions.
class OwnerScreen extends StatefulWidget {
  const OwnerScreen({super.key});

  @override
  State<OwnerScreen> createState() => _OwnerScreenState();
}

class _OwnerScreenState extends State<OwnerScreen> {
  static const _soft = Color(0xFFF1F5F9);
  static const _ink = Color(0xFF0F172A);
  static const _slate = Color(0xFF64748B);
  static const _green = Color(0xFF44A13D);

  Map<String, dynamic>? _dash;
  List<Map<String, dynamic>> _sessions = [];
  int _openCount = 0;
  double _openTotal = 0;
  String? _error;
  bool _loading = true;
  DateTime? _at;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final api = context.read<StaffApi>();
    try {
      final d = await api.api.get('/dashboard');
      final groups = await api.activeOrders().catchError((_) => <OrderGroup>[]);
      var count = 0;
      var total = 0.0;
      for (final g in groups) {
        for (final o in g.orders) {
          if (o.isPaid) continue;
          count++;
          total += o.items
              .where((l) => l.status != 'cancelled')
              .fold(0.0, (s, l) => s + l.price * l.quantity);
        }
      }
      var sessions = <Map<String, dynamic>>[];
      try {
        final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
        final s = await api.api
            .get('/register/sessions?from=$today&to=$today&limit=20');
        sessions =
            ((s is List ? s : (s is Map ? s['sessions'] : null)) as List? ?? [])
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _dash = d is Map ? Map<String, dynamic>.from(d) : {};
        _openCount = count;
        _openTotal = total;
        _sessions = sessions;
        _error = null;
        _loading = false;
        _at = DateTime.now();
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.statusCode == 403
            ? tr('Your account needs the Dashboard permission to see this.')
            : e.message;
        _loading = false;
      });
    }
  }

  Widget _block({required Widget child, EdgeInsets? padding}) => Container(
        padding: padding ?? const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: child,
      );

  Widget _title(String s, [String? right]) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          Expanded(
            child: Text(tr(s),
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w800, color: _ink)),
          ),
          if (right != null)
            Text(right, style: const TextStyle(fontSize: 12, color: _slate)),
        ]),
      );

  Widget _kpi(String label, String value,
          {String? sub, Color? subColor, IconData? icon, Color? tint}) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: Colors.white, borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            if (icon != null) ...[
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: (tint ?? _green).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8)),
                child: AppIcon(icon, size: 17, color: tint ?? _green),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(tr(label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: _slate)),
            ),
          ]),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: const TextStyle(
                    fontSize: 24, fontWeight: FontWeight.w900, color: _ink)),
          ),
          if (sub != null)
            Text(sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: subColor ?? _slate)),
        ]),
      );

  Widget _bar(double frac, Color c, {double h = 8}) => ClipRRect(
        borderRadius: BorderRadius.circular(h),
        child: Stack(children: [
          Container(height: h, color: _soft),
          FractionallySizedBox(
              widthFactor: frac.clamp(0, 1).toDouble(),
              child: Container(height: h, color: c)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final m = context.watch<PosData>().money;
    final d = _dash;
    return Scaffold(
      backgroundColor: _soft,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        scrolledUnderElevation: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Owner view'),
              style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(
              _at == null
                  ? tr('Today')
                  : '${tr('Today')} · ${tr('updated')} ${DateFormat('HH:mm').format(_at!)}',
              style: const TextStyle(fontSize: 12, color: _slate)),
        ]),
        actions: [
          IconButton(
              tooltip: tr('Refresh'),
              onPressed: _load,
              icon: const AppIcon(Icons.refresh)),
        ],
      ),
      body: _loading
          ? const SkeletonDetail()
          : _error != null && d == null
              ? ErrorView(message: _error!, onRetry: _load)
              : RefreshIndicator(
                  onRefresh: _load,
                  child: LayoutBuilder(builder: (context, c) {
                    final wide = c.maxWidth > 760;
                    return ListView(
                      padding: const EdgeInsets.all(12),
                      children: _content(d ?? {}, m, wide),
                    );
                  }),
                ),
    );
  }

  List<Widget> _content(Map<String, dynamic> d, Money m, bool wide) {
    final today = Map<String, dynamic>.from(d['todayRevenue'] ?? {});
    final yest = Map<String, dynamic>.from(d['yesterdayRevenue'] ?? {});
    final revenue = toDouble(today['total_revenue']);
    final yRevenue = toDouble(yest['total_revenue']);
    final invoices = toInt(today['invoice_count']);
    final avg = toDouble(today['average_order_value']);
    final orders = toInt(d['ordersCount']);
    final yOrders = toInt(d['yesterdayOrders']);
    final cancelled = toInt(d['cancelledOrders']);
    String delta(double now, double before) {
      if (before <= 0) return now > 0 ? tr('New today') : '';
      final p = ((now - before) / before * 100).round();
      return '${p >= 0 ? '▲' : '▼'} ${p.abs()}% ${tr('vs yesterday')}';
    }

    Color deltaColor(double now, double before) =>
        now >= before ? const Color(0xFF15803D) : const Color(0xFFDC2626);

    final kpis = [
      _kpi('Sales today', m.format(revenue),
          icon: Icons.payments_outlined,
          sub: delta(revenue, yRevenue),
          subColor: deltaColor(revenue, yRevenue)),
      _kpi('Orders', '$orders',
          icon: Icons.receipt_long,
          tint: const Color(0xFF2563EB),
          sub: delta(orders.toDouble(), yOrders.toDouble()),
          subColor: deltaColor(orders.toDouble(), yOrders.toDouble())),
      _kpi('Open bills', m.format(_openTotal),
          icon: Icons.table_restaurant,
          tint: const Color(0xFFEA580C),
          sub: '$_openCount ${tr('not paid yet')}'),
      _kpi('Average bill', m.format(avg),
          icon: Icons.attach_money,
          tint: const Color(0xFF7C3AED),
          sub: '$invoices ${tr('paid bills')}'
              '${cancelled > 0 ? ' · $cancelled ${tr('cancelled')}' : ''}'),
    ];

    final hours = ((d['salesByHour'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => (h: toInt(e['hour']), v: toDouble(e['revenue'])))
        .toList();
    final maxH = hours.fold(0.0, (s, e) => e.v > s ? e.v : s);
    final pay = ((d['paymentMix'] as List?) ?? []).whereType<Map>().toList();
    final payTotal = pay.fold(0.0, (s, e) => s + toDouble(e['total']));
    final top = ((d['topSellingItems'] as List?) ?? [])
        .whereType<Map>()
        .take(5)
        .toList();
    final topMax = top.isEmpty ? 1 : toInt(top.first['orders_count']);

    final hourBlock = _block(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Sales by hour'),
        if (hours.isEmpty)
          Text(tr('No sales yet today'), style: const TextStyle(color: _slate))
        else
          SizedBox(
            height: 140,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var h =
                      (hours.map((e) => e.h).reduce((a, b) => a < b ? a : b));
                  h <= hours.map((e) => e.h).reduce((a, b) => a > b ? a : b);
                  h++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Flexible(
                            child: FractionallySizedBox(
                              heightFactor: maxH <= 0
                                  ? 0
                                  : (hours
                                              .where((e) => e.h == h)
                                              .fold(0.0, (s, e) => s + e.v) /
                                          maxH)
                                      .clamp(0.02, 1),
                              child: Container(
                                decoration: BoxDecoration(
                                    color: _green,
                                    borderRadius: BorderRadius.circular(4)),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text('$h',
                              style:
                                  const TextStyle(fontSize: 10, color: _slate)),
                        ]),
                  ),
                ),
            ]),
          ),
      ]),
    );

    final topBlock = _block(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Top items today'),
        if (top.isEmpty)
          Text(tr('No items sold yet'), style: const TextStyle(color: _slate)),
        for (final (i, t) in top.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              SizedBox(
                width: 22,
                child: Text('${i + 1}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w900, color: _slate)),
              ),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text('${t['title'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, color: _ink)),
                        ),
                        Text('${toInt(t['orders_count'])} ${tr('sold')}',
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _slate)),
                      ]),
                      const SizedBox(height: 4),
                      _bar(
                          toInt(t['orders_count']) / (topMax <= 0 ? 1 : topMax),
                          const Color(0xFF2563EB)),
                    ]),
              ),
            ]),
          ),
      ]),
    );

    final payBlock = _block(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Payments'),
        if (pay.isEmpty)
          Text(tr('No payments yet today'),
              style: const TextStyle(color: _slate)),
        for (final p in pay)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text('${p['payment_type']}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, color: _ink)),
                ),
                Text('${m.format(toDouble(p['total']))} · ${toInt(p['count'])}',
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: _ink)),
              ]),
              const SizedBox(height: 4),
              _bar(payTotal <= 0 ? 0 : toDouble(p['total']) / payTotal,
                  const Color(0xFF7C3AED)),
            ]),
          ),
      ]),
    );

    final cashBlock = _block(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Cash drawers today'),
        if (_sessions.isEmpty)
          Text(tr('No register sessions today, or no permission to see them.'),
              style: const TextStyle(color: _slate)),
        for (final s in _sessions) _sessionRow(s, m),
      ]),
    );

    final low = ((d['lowStockAlerts'] as List?) ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final lowBlock = _block(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _title('Low stock'),
        if (low.isEmpty)
          Text(tr('Nothing is running low.'),
              style: const TextStyle(color: _slate)),
        for (final it in low) _lowRow(it),
      ]),
    );

    final gap = const SizedBox(height: 10, width: 10);
    return [
      if (wide)
        Row(children: [
          for (final (i, k) in kpis.indexed) ...[
            if (i > 0) gap,
            Expanded(child: k),
          ]
        ])
      else ...[
        Row(children: [
          Expanded(child: kpis[0]),
          gap,
          Expanded(child: kpis[1])
        ]),
        gap,
        Row(children: [
          Expanded(child: kpis[2]),
          gap,
          Expanded(child: kpis[3])
        ]),
      ],
      gap,
      if (wide)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(flex: 3, child: hourBlock),
            gap,
            Expanded(flex: 2, child: topBlock),
          ]),
        )
      else ...[
        hourBlock,
        gap,
        topBlock,
      ],
      gap,
      if (wide)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: payBlock),
            gap,
            Expanded(child: cashBlock),
          ]),
        )
      else ...[
        payBlock,
        gap,
        cashBlock,
      ],
      gap,
      lowBlock,
    ];
  }

  Widget _lowRow(Map<String, dynamic> it) {
    final qty = toDouble(it['quantity']);
    final min = toDouble(it['min_quantity_threshold']);
    final out = qty <= 0 || '${it['status']}' == 'out';
    final c = out ? const Color(0xFFDC2626) : const Color(0xFFEA580C);
    String n(double v) =>
        v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
    final unit = it['unit'] == null ? '' : ' ${it['unit']}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
          color: c.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Expanded(
          child: Text('${it['title'] ?? ''}',
              style: const TextStyle(fontWeight: FontWeight.w700, color: _ink)),
        ),
        Text(out ? tr('Out of stock') : '${n(qty)}$unit ${tr('left')}',
            style: TextStyle(fontWeight: FontWeight.w800, color: c)),
        Text('  / ${tr('min')} ${n(min)}',
            style: const TextStyle(fontSize: 12, color: _slate)),
      ]),
    );
  }

  Widget _sessionRow(Map<String, dynamic> s, Money m) {
    final open = '${s['status']}'.toUpperCase() == 'OPEN';
    final variance =
        s['variance_primary'] == null ? null : toDouble(s['variance_primary']);
    final vColor = variance == null
        ? _slate
        : variance.abs() < 0.005
            ? const Color(0xFF15803D)
            : const Color(0xFFDC2626);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration:
          BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
                color: open ? const Color(0xFFF59E0B) : _slate,
                shape: BoxShape.circle)),
        const SizedBox(width: 10),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${s['register_name'] ?? tr('Register')}',
                style:
                    const TextStyle(fontWeight: FontWeight.w800, color: _ink)),
            Text(
                [
                  open ? tr('Open') : tr('Closed'),
                  if ((s['current_cashier'] ?? s['opened_by']) != null)
                    '${s['current_cashier'] ?? s['opened_by']}',
                  if (s['net_sales'] != null)
                    '${tr('Sales')} ${m.format(toDouble(s['net_sales']))}',
                ].join(' · '),
                style: const TextStyle(fontSize: 12, color: _slate)),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(
              variance == null
                  ? (open ? tr('Not counted yet') : '—')
                  : variance.abs() < 0.005
                      ? tr('Exact')
                      : '${variance > 0 ? '+' : '-'}${m.format(variance.abs())}',
              style: TextStyle(fontWeight: FontWeight.w900, color: vColor)),
          if (variance != null && variance.abs() >= 0.005)
            Text(variance > 0 ? tr('over') : tr('short'),
                style: TextStyle(fontSize: 11, color: vColor)),
        ]),
      ]),
    );
  }
}
