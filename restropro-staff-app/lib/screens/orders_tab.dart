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
    Widget btn(int v, IconData icon, String label) {
      final on = _seg == v;
      return Semantics(
        button: true,
        selected: on,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _seg = v),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: on ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              AppIcon(icon,
                  size: 20,
                  color:
                      on ? const Color(0xFF44A13D) : const Color(0xFF64748B)),
              const SizedBox(width: 6),
              Text(label,
                  style: TextStyle(
                      fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                      color: on
                          ? const Color(0xFF0F172A)
                          : const Color(0xFF64748B))),
            ]),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        btn(0, Icons.receipt_long, tr('Open')),
        btn(1, Icons.qr_code_2, tr('QR')),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IndexedStack(index: _seg, children: [
      OpenOrdersScreen(leading: _switch()),
      QrOrdersScreen(leading: _switch()),
    ]);
  }
}
