import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../models/pos_extras.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/common.dart';

/// Orders guests placed from the table QR menu, waiting for staff approval.
class QrOrdersScreen extends StatefulWidget {
  const QrOrdersScreen({super.key});
  @override
  State<QrOrdersScreen> createState() => _QrOrdersScreenState();
}

class _QrOrdersScreenState extends State<QrOrdersScreen>
    with AutoRefresh<QrOrdersScreen, List<QrOrder>> {
  final Set<int> _busy = {};

  @override
  Duration get interval => const Duration(seconds: 10);

  @override
  Future<List<QrOrder>> fetch() => context.read<StaffApi>().qrOrders();

  Future<void> _act(QrOrder o, bool approve) async {
    if (!approve) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Reject this order?')),
          content: Text(
              'Order #${o.id}${o.tableTitle != null ? ' from ${o.tableTitle}' : ''} will be cancelled.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('Back'))),
            FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('Reject'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    final api = context.read<StaffApi>();
    setState(() => _busy.add(o.id));
    try {
      if (approve) {
        await api.approveQrOrder(o.id);
      } else {
        await api.rejectQrOrder(o.id);
      }
      if (mounted) {
        showMessage(
            context, approve ? 'Order sent to the kitchen' : 'Order rejected');
      }
      await refresh(silent: true);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(o.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loadingFirst) return const Center(child: CircularProgressIndicator());
    if (loadError != null && value == null) {
      return ErrorView(message: loadError!, onRetry: refresh);
    }
    final list = value ?? [];
    if (list.isEmpty) {
      return RefreshIndicator(
        onRefresh: refresh,
        child: ListView(children: [
          SizedBox(height: 120),
          EmptyView(
              icon: Icons.qr_code_2,
              text: tr('No QR orders waiting.\nNew guest orders appear here.')),
        ]),
      );
    }
    final time = DateFormat('HH:mm');
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(
            12, 12, 12, 12 + MediaQuery.paddingOf(context).bottom),
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) {
          final o = list[i];
          final busy = _busy.contains(o.id);
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const AppIcon(Icons.qr_code_2),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        [
                          'QR #${o.id}',
                          if (o.tableTitle != null) o.tableTitle!,
                          if (o.customerName != null) o.customerName!,
                        ].join(' · '),
                        style: const TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 16),
                      ),
                    ),
                    if (o.date != null)
                      Text(time.format(o.date!),
                          style: TextStyle(color: Colors.grey.shade600)),
                  ]),
                  const SizedBox(height: 4),
                  Pill(o.deliveryType == 'dinein' ? 'Dine in' : o.deliveryType,
                      color: Colors.blueGrey),
                  const Divider(),
                  for (final l in o.items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '${l.quantity} × ${l.title}${l.variant != null ? ' (${l.variant})' : ''}'
                        '${l.addons.isNotEmpty ? ' + ${l.addons.join(', ')}' : ''}'
                        '${(l.notes ?? '').isNotEmpty ? '\n   Note: ${l.notes}' : ''}',
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : () => _act(o, false),
                        icon: const AppIcon(Icons.close),
                        label: Text(tr('Reject')),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: busy ? null : () => _act(o, true),
                        icon: busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const AppIcon(Icons.check),
                        label: Text(tr('Approve')),
                      ),
                    ),
                  ]),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
