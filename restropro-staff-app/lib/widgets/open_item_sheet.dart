import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import 'app_icon.dart';
import 'package:provider/provider.dart';

import '../models/cart.dart';
import '../models/menu.dart';
import '../state/pos_data.dart';
import 'common.dart';

/// Web POS "Open item": sell something that is not on the menu.
Future<CartLine?> showOpenItemSheet(BuildContext context) {
  final data = context.read<PosData>();
  if (data.openItemId == null) {
    showMessage(context, tr('Open items are not available right now'),
        error: true);
    return Future.value(null);
  }
  return showModalBottomSheet<CartLine>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => const _OpenItemSheet(),
  );
}

class _OpenItemSheet extends StatefulWidget {
  const _OpenItemSheet();

  @override
  State<_OpenItemSheet> createState() => _OpenItemSheetState();
}

class _OpenItemSheetState extends State<_OpenItemSheet> {
  final _name = TextEditingController();
  final _price = TextEditingController();
  final _notes = TextEditingController();
  int _qty = 1;

  void _add() {
    final name = _name.text.trim();
    final price = double.tryParse(_price.text) ?? 0;
    if (name.isEmpty)
      return showMessage(context, tr('Enter a name'), error: true);
    final data = context.read<PosData>();
    Navigator.pop(
        context,
        CartLine(
            item: MenuItem.openItem(data.openItemId!, name, price),
            quantity: _qty,
            notes: _notes.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final m = context.watch<PosData>().money;
    final total = (double.tryParse(_price.text) ?? 0) * _qty;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Open item'),
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          Text(tr('Sell something that is not on the menu'),
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                labelText: tr('Item name'),
                hintText: tr('e.g. Birthday cake service'),
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _price,
                onChanged: (_) => setState(() {}),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    labelText: tr('Price'),
                    prefixText: m.symbol,
                    border: const OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 12),
            QtyStepper(
                canRemove: false,
                value: _qty,
                onChanged: (v) => setState(() => _qty = v < 1 ? 1 : v)),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            decoration: InputDecoration(
                labelText: tr('Note for the kitchen (optional)'),
                border: OutlineInputBorder()),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2CA01C),
                minimumSize: const Size.fromHeight(54)),
            onPressed: _add,
            icon: const AppIcon(Icons.add_circle),
            label: Text('Add to Order  ${m.format(total)}'),
          ),
        ]),
      ),
    );
  }
}
