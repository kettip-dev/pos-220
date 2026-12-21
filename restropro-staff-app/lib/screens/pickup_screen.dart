import 'package:flutter/material.dart';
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

  @override
  Widget build(BuildContext context) {
    if (loadingFirst) return const Center(child: CircularProgressIndicator());
    if (loadError != null && value == null) {
      return ErrorView(message: loadError!, onRetry: refresh);
    }
    final api = context.read<StaffApi>();
    // Orders with something ready first.
    final orders = [...(value ?? [])]..sort((a, b) {
        final ra = a.items.where((l) => l.status == 'completed').length;
        final rb = b.items.where((l) => l.status == 'completed').length;
        return rb.compareTo(ra);
      });
    return RefreshIndicator(
      onRefresh: refresh,
      child: orders.isEmpty
          ? EmptyView(
              icon: Icons.room_service_outlined,
              text: tr('Nothing waiting in the kitchen'))
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: orders.length,
              itemBuilder: (_, i) {
                final o = orders[i];
                final ready =
                    o.items.where((l) => l.status == 'completed').length;
                return Card(
                  color: ready > 0 ? Colors.green.shade50 : null,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(
                              child: Text(
                                '${o.tableTitle ?? (o.deliveryType == 'takeaway' ? tr('Takeaway') : o.deliveryType)} · #${o.tokenNo}',
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 16),
                              ),
                            ),
                            if (ready > 0)
                              FilledButton.tonal(
                                onPressed: () => _run(
                                    () => api.serveAllReady(o.id),
                                    'Served $ready item(s)'),
                                child: Text('Serve $ready ready'),
                              ),
                          ]),
                          for (final l in o.items)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                  '${l.quantity} × ${l.title}${l.variant != null ? ' (${l.variant})' : ''}'),
                              subtitle: l.notes?.isNotEmpty == true
                                  ? Text('“${l.notes}”')
                                  : null,
                              trailing: l.status == 'completed'
                                  ? IconButton.filled(
                                      tooltip: tr('Mark served'),
                                      onPressed: () => _run(
                                          () => api.serveItem(l.id),
                                          '${l.title} served'),
                                      icon: const AppIcon(Icons.check),
                                    )
                                  : Pill(l.statusLabel,
                                      color: itemStatusColor(l.status)),
                            ),
                        ]),
                  ),
                );
              },
            ),
    );
  }
}
