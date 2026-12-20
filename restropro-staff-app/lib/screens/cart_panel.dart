import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../models/cart.dart';
import '../models/menu.dart';
import '../state/cart.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/table_picker.dart';
import 'payment_screen.dart';

/// The ticket: lines, dining type / table, totals, and the two actions
/// (send to kitchen, or pay now for cashiers).
class CartPanel extends StatefulWidget {
  const CartPanel({super.key, required this.cart, this.closeOnDone = false, this.popOnDone = false});
  final Cart cart;

  /// Close the order screen too after sending (table flow).
  final bool closeOnDone;

  /// This panel is its own pushed route (phone layout).
  final bool popOnDone;

  @override
  State<CartPanel> createState() => _CartPanelState();
}

class _CartPanelState extends State<CartPanel> {
  bool _busy = false;

  Cart get cart => widget.cart;

  void _finish() {
    final nav = Navigator.of(context);
    if (widget.popOnDone) nav.pop();
    if (widget.closeOnDone) nav.pop(true);
  }

  Future<void> _sendToKitchen() async {
    final session = context.read<Session>();
    final api = context.read<StaffApi>();
    if (!session.canTakeOrders) {
      showMessage(context, 'Your account needs the POS permission to place orders. Ask a manager to add it.', error: true);
      return;
    }
    if (cart.dining == DiningType.dinein && cart.table == null) {
      final picked = await _pickTable();
      if (picked == null) return;
    }
    setState(() => _busy = true);
    try {
      final r = await api.sendToKitchen(cart);
      if (!mounted) return;
      final where = cart.table != null ? ' for ${cart.table!.title}' : '';
      showMessage(context, 'Order sent$where · Token #${r.tokenNo}');
      cart.clear();
      _finish();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _payNow() async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => PaymentScreen.newOrder(cart: cart)),
    );
    if (done == true && mounted) {
      cart.clear();
      _finish();
    }
  }

  Future<StoreTable?> _pickTable() async {
    final picked = await pickLiveTable(context, title: 'Pick a table', selectedId: cart.table?.id);
    if (picked == null) return null;
    final t = StoreTable(id: picked.id, title: picked.title, floor: picked.floor, seats: picked.seats);
    cart.setTable(t);
    return t;
  }

  Future<void> _editDiscount() async {
    final c = TextEditingController(text: cart.discount > 0 ? cart.discount.toStringAsFixed(2) : '');
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discount amount'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 0.0), child: const Text('Remove')),
          FilledButton(onPressed: () => Navigator.pop(ctx, double.tryParse(c.text) ?? 0), child: const Text('Apply')),
        ],
      ),
    );
    if (v != null) cart.setDiscount(v);
  }

  Future<void> _editNote(CartLine line) async {
    final c = TextEditingController(text: line.notes);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Note · ${line.item.title}'),
        content: TextField(controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. no ice, less spicy')),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Save'))],
      ),
    );
    if (v != null) cart.setNotes(line, v);
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<PosData>();
    final session = context.watch<Session>();
    final cashier = session.mode == StaffMode.cashier && session.canCashier;
    final money = data.money;

    return ListenableBuilder(
      listenable: cart,
      builder: (context, _) {
        final t = cart.totals(data.serviceChargePct);
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: SegmentedButton<DiningType>(
              segments: [for (final d in DiningType.values) ButtonSegment(value: d, label: Text(d.label))],
              selected: {cart.dining},
              onSelectionChanged: (s) => cart.setDining(s.first),
              showSelectedIcon: false,
            ),
          ),
          if (cart.dining == DiningType.dinein)
            ListTile(
              leading: const Icon(Icons.table_restaurant_outlined),
              title: Text(cart.table?.title ?? 'No table selected'),
              trailing: TextButton(onPressed: _pickTable, child: Text(cart.table == null ? 'Pick' : 'Change')),
            ),
          const Divider(height: 1),
          Expanded(
            child: cart.isEmpty
                ? Center(child: Text('Tap menu items to add them', style: TextStyle(color: Colors.grey.shade600)))
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    itemCount: cart.lines.length,
                    separatorBuilder: (_, __) => const Divider(height: 1, indent: 16, endIndent: 16),
                    itemBuilder: (_, i) {
                      final l = cart.lines[i];
                      return Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                        child: Row(children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => _editNote(l),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(l.item.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                                if (l.optionsLabel.isNotEmpty)
                                  Text(l.optionsLabel, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                                Text(l.notes.isEmpty ? 'Add note' : '“${l.notes}”',
                                    style: TextStyle(fontSize: 12, color: l.notes.isEmpty ? Colors.grey.shade400 : Colors.orange.shade800)),
                                Text(money.format(l.lineTotal), style: const TextStyle(fontWeight: FontWeight.w700)),
                              ]),
                            ),
                          ),
                          QtyStepper(value: l.quantity, onChanged: (v) => cart.setQty(l, v)),
                        ]),
                      );
                    },
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            decoration: BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Colors.grey.shade200))),
            child: SafeArea(
              top: false,
              child: Column(children: [
                _row('Subtotal', money.format(t.subtotal)),
                if (t.tax > 0) _row('Tax', money.format(t.tax)),
                if (t.serviceCharge > 0) _row('Service charge', money.format(t.serviceCharge)),
                if (cashier)
                  InkWell(
                    onTap: cart.isEmpty ? null : _editDiscount,
                    child: _row('Discount', t.discount > 0 ? '-${money.format(t.discount)}' : 'Add', accent: true),
                  ),
                const SizedBox(height: 4),
                _row('Total', money.format(t.total), big: true),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: cashier
                        ? OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                            onPressed: cart.isEmpty || _busy || !data.kitchenEnabled ? null : _sendToKitchen,
                            icon: _sendIcon(),
                            label: const Text('Send, pay later'),
                          )
                        : FilledButton.icon(
                            onPressed: cart.isEmpty || _busy ? null : _sendToKitchen,
                            icon: _sendIcon(),
                            label: const Text('Send to kitchen'),
                          ),
                  ),
                  if (cashier) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: cart.isEmpty || _busy ? null : _payNow,
                        icon: const Icon(Icons.payments_outlined),
                        label: const Text('Pay now'),
                      ),
                    ),
                  ],
                ]),
              ]),
            ),
          ),
        ]);
      },
    );
  }

  Widget _sendIcon() => _busy
      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
      : const Icon(Icons.soup_kitchen_outlined);

  Widget _row(String label, String value, {bool big = false, bool accent = false}) {
    final style = TextStyle(
      fontSize: big ? 20 : 14,
      fontWeight: big ? FontWeight.w800 : FontWeight.w500,
      color: accent ? Theme.of(context).colorScheme.primary : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [Text(label, style: style), const Spacer(), Text(value, style: style)]),
    );
  }
}
