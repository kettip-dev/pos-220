import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/cart.dart';
import '../models/menu.dart';
import '../state/pos_data.dart';
import '../widgets/common.dart';

/// Variant + add-on picker. Returns a [CartLine].
class ItemOptionsSheet extends StatefulWidget {
  const ItemOptionsSheet({super.key, required this.item, this.initial});
  final MenuItem item;
  final CartLine? initial;
  @override
  State<ItemOptionsSheet> createState() => _ItemOptionsSheetState();
}

class _ItemOptionsSheetState extends State<ItemOptionsSheet> {
  Variant? _variant;
  final Set<int> _addons = {};
  int _qty = 1;
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    final i = widget.item;
    if (i.variants.isNotEmpty) _variant = i.variants.first;
  }

  CartLine get _line => CartLine(
        item: widget.item,
        variant: _variant,
        addons:
            widget.item.addons.where((a) => _addons.contains(a.id)).toList(),
        quantity: _qty,
        notes: _notes.text.trim(),
      );

  @override
  Widget build(BuildContext context) {
    final money = context.read<PosData>().money;
    final item = widget.item;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        maxChildSize: 0.95,
        builder: (context, scroll) => Column(children: [
          Expanded(
            child: ListView(
                controller: scroll,
                padding: const EdgeInsets.all(20),
                children: [
                  Text(item.title,
                      style: Theme.of(context)
                          .textTheme
                          .titleLarge
                          ?.copyWith(fontWeight: FontWeight.w800)),
                  if (item.variants.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    const Text('Choose one',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    for (final v in item.variants)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        onTap: () => setState(() => _variant = v),
                        leading: Icon(
                          _variant?.id == v.id
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: _variant?.id == v.id
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                        title: Text(v.title),
                        trailing: Text(money.format(v.price)),
                      ),
                  ],
                  if (item.addons.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text('Add-ons',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    for (final a in item.addons)
                      CheckboxListTile(
                        value: _addons.contains(a.id),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        onChanged: (on) => setState(() => on == true
                            ? _addons.add(a.id)
                            : _addons.remove(a.id)),
                        title: Text(a.title),
                        secondary: Text('+${money.format(a.price)}'),
                      ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _notes,
                    decoration: const InputDecoration(
                        labelText: 'Note for kitchen (optional)',
                        border: OutlineInputBorder()),
                  ),
                ]),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(children: [
                QtyStepper(
                    value: _qty,
                    canRemove: false,
                    onChanged: (v) => setState(() => _qty = v < 1 ? 1 : v)),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context, _line),
                    child: Text('Add · ${money.format(_line.lineTotal)}'),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
