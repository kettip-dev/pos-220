import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/staff_api.dart';
import '../models/orders.dart';
import '../state/pos_data.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/common.dart';
import 'payment_screen.dart';

/// Cashier: every active order (tables and takeaway), ready to settle.
class OpenOrdersScreen extends StatefulWidget {
  const OpenOrdersScreen({super.key});
  @override
  State<OpenOrdersScreen> createState() => _OpenOrdersScreenState();
}

class _OpenOrdersScreenState extends State<OpenOrdersScreen>
    with AutoRefresh<OpenOrdersScreen, List<OrderGroup>> {
  @override
  Future<List<OrderGroup>> fetch() => context.read<StaffApi>().activeOrders();

  Future<void> _pay(OrderGroup g) async {
    final ids = g.unpaidOrderIds;
    if (ids.isEmpty) {
      return showMessage(
          context, 'Already paid. It closes when the kitchen completes it.');
    }
    await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) =>
            PaymentScreen.openOrders(orderIds: ids, label: g.label)));
    refresh(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    if (loadingFirst) return const Center(child: CircularProgressIndicator());
    if (loadError != null && value == null) {
      return ErrorView(message: loadError!, onRetry: refresh);
    }
    final money = context.read<PosData>().money;
    final groups = value ?? [];
    return RefreshIndicator(
      onRefresh: refresh,
      child: groups.isEmpty
          ? const EmptyView(
              icon: Icons.receipt_long_outlined, text: 'No open orders')
          : ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: groups.length,
              itemBuilder: (_, i) {
                final g = groups[i];
                final items = g.orders
                    .expand((o) => o.items)
                    .where((l) => l.status != 'cancelled')
                    .toList();
                final approx =
                    items.fold(0.0, (s, l) => s + l.price * l.quantity);
                final unpaid = g.unpaidOrderIds.isNotEmpty;
                final first = g.orders.first;
                return Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                    onTap: () => _pay(g),
                    leading: CircleAvatar(
                      child: Icon(g.tableId != null
                          ? Icons.table_restaurant
                          : (first.deliveryType == 'delivery'
                              ? Icons.delivery_dining
                              : Icons.shopping_bag_outlined)),
                    ),
                    title: Text(g.label,
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: Text([
                      '${items.fold(0, (s, l) => s + l.quantity)} items',
                      'Token ${g.orders.map((o) => '#${o.tokenNo}').join(', ')}',
                      if (first.date != null)
                        DateFormat('HH:mm').format(first.date!),
                    ].join(' · ')),
                    trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(money.format(approx),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          Pill(unpaid ? 'Unpaid' : 'Paid',
                              color: unpaid ? Colors.orange : Colors.green),
                        ]),
                  ),
                );
              },
            ),
    );
  }
}
