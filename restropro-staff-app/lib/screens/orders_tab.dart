import 'package:flutter/material.dart';
import '../widgets/app_icon.dart';

import 'open_orders_screen.dart';
import 'qr_orders_screen.dart';

/// Cashier "Orders" tab: open orders plus the QR order inbox.
class OrdersTab extends StatefulWidget {
  const OrdersTab({super.key});
  @override
  State<OrdersTab> createState() => _OrdersTabState();
}

class _OrdersTabState extends State<OrdersTab> {
  int _seg = 0;
  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: SegmentedButton<int>(
          segments: const [
            ButtonSegment(
                value: 0,
                icon: AppIcon(Icons.receipt_long),
                label: Text('Open orders')),
            ButtonSegment(
                value: 1,
                icon: AppIcon(Icons.qr_code_2),
                label: Text('QR orders')),
          ],
          selected: {_seg},
          onSelectionChanged: (s) => setState(() => _seg = s.first),
        ),
      ),
      Expanded(
        child: IndexedStack(index: _seg, children: const [
          OpenOrdersScreen(),
          QrOrdersScreen(),
        ]),
      ),
    ]);
  }
}
