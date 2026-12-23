import 'package:flutter/material.dart';
import '../widgets/loading.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../models/orders.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/common.dart';

/// Waiter pickup queue (/waiter/queue): food the kitchen marked ready.
class PickupScreen extends StatefulWidget {
  const PickupScreen({super.key});
  @override
  State<PickupScreen> createState() => _PickupScreenState();
}

class _PickupScreenState extends State<PickupScreen>
    with AutoRefresh<PickupScreen, List<KitchenOrder>> {
  @override
  Duration get interval => const Duration(seconds: 10);

  @override
  Future<List<KitchenOrder>> fetch() => context.read<StaffApi>().pickupQueue();

  Future<void> _run(Future<void> Function() f, String ok) async {
    try {
      await f();
      if (mounted) showMessage(context, ok);
      refresh(silent: true);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  static const _bg = Color(0xFFF1F5F9);
  static const _green = Color(0xFF16A34A);
  static const _slate = Color(0xFF64748B);

  String _age(DateTime? d) {
    if (d == null) return '';
    final m = DateTime.now().difference(d).inMinutes;
    if (m < 1) return tr('now');
    if (m < 60) return '${m}m';
    return '${m ~/ 60}h ${m % 60}m';
  }

  Widget _section(String label, int n, Color c) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Row(children: [
          Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Text(label,
              style: TextStyle(
                  fontWeight: FontWeight.w800, fontSize: 14, color: c)),
          const SizedBox(width: 6),
          Text('$n',
              style: const TextStyle(
                  fontWeight: FontWeight.w700, fontSize: 14, color: _slate)),
        ]),
      );

  Widget _order(KitchenOrder o, StaffApi api) {
    final readyLines = o.items.where((l) => l.status == 'completed').toList();
    final ready = readyLines.length;
    final mixed = ready > 0 && ready < o.items.length;
    final takeaway = o.tableTitle == null;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                color: ready > 0 ? const Color(0xFFDCF2D8) : _bg,
                borderRadius: BorderRadius.circular(10)),
            child: AppIcon(
                takeaway ? Icons.shopping_bag : Icons.table_restaurant,
                size: 20,
                color: ready > 0 ? _green : _slate),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              o.tableTitle ??
                  (o.deliveryType == 'takeaway'
                      ? tr('Takeaway')
                      : o.deliveryType),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
          ),
          Text('#${o.tokenNo}',
              style: const TextStyle(
                  fontWeight: FontWeight.w700, color: _slate, fontSize: 13)),
          if (o.date != null) ...[
            const SizedBox(width: 8),
            Text(_age(o.date),
                style: const TextStyle(color: _slate, fontSize: 13)),
          ],
        ]),
        const SizedBox(height: 8),
        for (final l in o.items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(children: [
              const SizedBox(width: 46),
              Text('${l.quantity}×',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: l.title),
                    if (l.variant != null)
                      TextSpan(
                          text: '  ${l.variant}',
                          style: const TextStyle(color: _slate, fontSize: 12)),
                    if (l.notes?.isNotEmpty == true)
                      TextSpan(
                          text: '\n“${l.notes}”',
                          style: const TextStyle(
                              color: Color(0xFFB45309), fontSize: 12)),
                  ]),
                  style: const TextStyle(fontSize: 14),
                ),
              ),
              if (mixed)
                l.status == 'completed'
                    ? InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _run(() => api.serveItem(l.id),
                            '${l.title} ${tr('served')}'),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: AppIcon(Icons.check_circle,
                              size: 24, color: _green),
                        ),
                      )
                    : Text(tr('Cooking'),
                        style: const TextStyle(fontSize: 12, color: _slate)),
            ]),
          ),
        if (ready > 0) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 46,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))),
              onPressed: () =>
                  _run(() => api.serveAllReady(o.id), '${tr('Served')} $ready'),
              icon: const AppIcon(Icons.check, color: Colors.white, size: 20),
              label: Text(
                  mixed ? '${tr('Serve ready')} ($ready)' : tr('Served'),
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 15)),
            ),
          ),
        ],
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loadingFirst) return const SkeletonList();
    if (loadError != null && value == null) {
      return ErrorView(message: loadError!, onRetry: refresh);
    }
    final api = context.read<StaffApi>();
    final all = value ?? [];
    final ready =
        all.where((o) => o.items.any((l) => l.status == 'completed')).toList();
    final cooking =
        all.where((o) => !o.items.any((l) => l.status == 'completed')).toList();
    return ColoredBox(
      color: _bg,
      child: RefreshIndicator(
        onRefresh: refresh,
        child: all.isEmpty
            ? EmptyView(
                icon: Icons.room_service_outlined,
                title: tr('Nothing to serve'),
                text: tr('Orders show up here while the kitchen works on them. '
                    'Ready ones go on top.'))
            : ListView(
                padding: EdgeInsets.only(
                    bottom: 16 + MediaQuery.paddingOf(context).bottom),
                children: [
                  if (ready.isNotEmpty) ...[
                    _section(tr('Ready'), ready.length, _green),
                    for (final o in ready) _order(o, api),
                  ],
                  if (cooking.isNotEmpty) ...[
                    _section(tr('In kitchen'), cooking.length, _slate),
                    for (final o in cooking) _order(o, api),
                  ],
                ],
              ),
      ),
    );
  }
}
