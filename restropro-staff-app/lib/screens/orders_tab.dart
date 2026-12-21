import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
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

  Widget _switch() {
    Widget btn(int v, IconData icon, String tip) {
      final on = _seg == v;
      return Tooltip(
        message: tip,
        child: Semantics(
          button: true,
          selected: on,
          label: tip,
          child: InkWell(
            onTap: () => setState(() => _seg = v),
            child: Container(
              width: 48,
              height: 44,
              alignment: Alignment.center,
              color: on ? const Color(0xFFDCF2D8) : const Color(0xFFF1F5F9),
              child: AppIcon(icon,
                  size: 24,
                  color:
                      on ? const Color(0xFF2E7D32) : const Color(0xFF64748B)),
            ),
          ),
        ),
      );
    }

    return Row(mainAxisSize: MainAxisSize.min, children: [
      btn(0, Icons.receipt_long, tr('Open orders')),
      btn(1, Icons.qr_code_2, tr('QR orders')),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return IndexedStack(index: _seg, children: [
      OpenOrdersScreen(leading: _switch()),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: _switch()),
        const Expanded(child: QrOrdersScreen()),
      ]),
    ]);
  }
}
