import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/offline_queue.dart';
import '../l10n/l10n.dart';
import '../state/pos_data.dart';
import 'staff_pin.dart';

/// Orders the server refused after the connection came back. Each one can be
/// sent again or removed; closing this list never deletes anything.
Future<void> showUnsentOrders(BuildContext context) => showDialog<void>(
      context: context,
      builder: (_) => const _UnsentOrders(),
    );

class _UnsentOrders extends StatefulWidget {
  const _UnsentOrders();
  @override
  State<_UnsentOrders> createState() => _UnsentOrdersState();
}

class _UnsentOrdersState extends State<_UnsentOrders> {
  static const _slate = Color(0xFF64748B);
  bool _busy = false;

  Future<void> _retry(List<Map<String, dynamic>> items) async {
    setState(() => _busy = true);
    for (final i in items) {
      await OfflineQueue.instance.retryFailed(i);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (OfflineQueue.instance.failed.value.isEmpty) Navigator.pop(context);
  }

  Future<void> _remove(SavedOrder o) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Remove this order?')),
        content: Text(o.isPaid
            ? tr(
                'The guest already paid for this order. If you remove it, the sale will be missing from your reports.')
            : tr('It will not be sent to the kitchen.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Back'))),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Remove'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    if (o.isPaid &&
        !await managerApproves(
            context, tr('Removing a paid sale needs a manager.'))) {
      return;
    }
    await OfflineQueue.instance.removeFailed(o.item);
    if (mounted && OfflineQueue.instance.failed.value.isEmpty) {
      Navigator.pop(context);
    }
  }

  String _when(DateTime? d) {
    if (d == null) return '';
    final l = d.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(l.day)}/${two(l.month)} ${two(l.hour)}:${two(l.minute)}';
  }

  Widget _tile(SavedOrder o) {
    final money = context.read<PosData>().money;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(o.label,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
          Text(money.format(o.total),
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
        ]),
        const SizedBox(height: 2),
        Text(
            '${_when(o.at)} · ${o.isPaid ? tr('Money already taken') : tr('Unpaid')}',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: o.isPaid ? const Color(0xFFB45309) : _slate)),
        const SizedBox(height: 6),
        Text(o.items.join(', ')),
        const SizedBox(height: 6),
        Text(o.error,
            style: const TextStyle(fontSize: 13, color: Color(0xFFB91C1C))),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(
              onPressed: _busy ? null : () => _remove(o),
              child: Text(tr('Remove'),
                  style: const TextStyle(color: Color(0xFFB91C1C)))),
          const SizedBox(width: 4),
          FilledButton(
              onPressed: _busy ? null : () => _retry([o.item]),
              child: Text(tr('Retry'))),
        ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = OfflineQueue.instance;
    return ValueListenableBuilder(
      valueListenable: q.failed,
      builder: (context, failed, _) => AlertDialog(
        backgroundColor: Colors.white,
        title: Text(tr('Not sent')),
        content: SizedBox(
          width: 460,
          child: ListView(shrinkWrap: true, children: [
            Text(tr(
                'The server refused these orders. They stay here until they are sent. Fix the problem, then tap Retry.')),
            for (final f in failed) _tile(SavedOrder(f)),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Close'))),
          if (failed.length > 1)
            FilledButton(
                onPressed: _busy ? null : () => _retry([...failed]),
                child: Text(tr('Retry all'))),
        ],
      ),
    );
  }
}
