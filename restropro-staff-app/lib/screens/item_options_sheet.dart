import 'package:cached_network_image/cached_network_image.dart';
import '../l10n/l10n.dart';
import 'package:flutter/material.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../models/cart.dart';
import '../models/menu.dart';
import '../state/pos_data.dart';

const _presetNotes = [
  'Less sweet',
  'No sugar',
  'Extra shot',
  'No ice',
  'Less ice',
  'Extra ice',
  'Sauce on side',
  'Allergy alert',
];

String _norm(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

/// Opens the item options like the web POS modifier: a centred dialog on a
/// tablet, a full-height sheet on a phone. Returns the [CartLine] to add.
Future<CartLine?> showItemOptions(BuildContext context, MenuItem item) {
  final wide = MediaQuery.sizeOf(context).width >= 760;
  if (wide) {
    return showDialog<CartLine>(
      context: context,
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(32),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxWidth: item.addons.isEmpty ? 560 : 960, maxHeight: 760),
          child: ItemOptionsSheet(item: item, wide: true),
        ),
      ),
    );
  }
  return showModalBottomSheet<CartLine>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => FractionallySizedBox(
        heightFactor: 0.92, child: ItemOptionsSheet(item: item)),
  );
}

/// Variant + add-on picker. Pops with a [CartLine].
class ItemOptionsSheet extends StatefulWidget {
  const ItemOptionsSheet({super.key, required this.item, this.wide = false});
  final MenuItem item;
  final bool wide;
  @override
  State<ItemOptionsSheet> createState() => _ItemOptionsSheetState();
}

class _ItemOptionsSheetState extends State<ItemOptionsSheet> {
  Variant? _variant;
  final Set<int> _addons = {};
  final Set<String> _presets = {};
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
        notes: [..._presets, _notes.text.trim()]
            .where((s) => s.isNotEmpty)
            .join(', '),
      );

  @override
  Widget build(BuildContext context) {
    final data = context.read<PosData>();
    final money = data.money;
    final item = widget.item;
    final img = data.imageUrl(item.image);
    final addonNames = item.addons.map((a) => _norm(a.title)).toSet();
    final presets =
        _presetNotes.where((p) => !addonNames.contains(_norm(p))).toList();
    const green = Color(0xFF059669);

    Widget sectionTitle(String t, {String? badge, Color? badgeColor}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(children: [
            Text(t,
                style: const TextStyle(
                    fontSize: 12,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF64748B))),
            const Spacer(),
            if (badge != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                    color: (badgeColor ?? Colors.grey).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10)),
                child: Text(badge,
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: badgeColor ?? Colors.grey.shade700)),
              ),
          ]),
        );

    final left = <Widget>[
      if (item.variants.isNotEmpty) ...[
        sectionTitle('SELECT SIZE / VARIANT',
            badge: 'Required', badgeColor: green),
        for (final v in item.variants)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => setState(() => _variant = v),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  color: _variant?.id == v.id
                      ? const Color(0xFFECFDF5)
                      : Colors.white,
                  border: Border.all(
                      color: _variant?.id == v.id
                          ? green
                          : const Color(0xFFE2E8F0),
                      width: _variant?.id == v.id ? 2 : 1),
                ),
                child: Row(children: [
                  AppIcon(
                      _variant?.id == v.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                      color: _variant?.id == v.id
                          ? green
                          : const Color(0xFF94A3B8)),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Text(v.title,
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: _variant?.id == v.id
                                  ? FontWeight.w800
                                  : FontWeight.w500))),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                        color: _variant?.id == v.id
                            ? green
                            : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8)),
                    child: Text(money.format(v.price),
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _variant?.id == v.id
                                ? Colors.white
                                : const Color(0xFF334155))),
                  ),
                ]),
              ),
            ),
          ),
        const SizedBox(height: 10),
      ],
      sectionTitle('KITCHEN INSTRUCTIONS'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final p in presets)
          FilterChip(
            label: Text(p),
            selected: _presets.contains(p),
            showCheckmark: false,
            avatar: AppIcon(
                _presets.contains(p) ? Icons.check_circle : Icons.add_circle,
                size: 18,
                color: _presets.contains(p) ? green : const Color(0xFFCBD5E1)),
            shape:
                const StadiumBorder(side: BorderSide(color: Color(0xFFE2E8F0))),
            backgroundColor: Colors.white,
            selectedColor: const Color(0xFFECFDF5),
            onSelected: (on) =>
                setState(() => on ? _presets.add(p) : _presets.remove(p)),
          ),
      ]),
      const SizedBox(height: 10),
      TextField(
        controller: _notes,
        decoration: InputDecoration(
          hintText: tr('Other instructions for the kitchen…'),
          prefixIcon: const AppIcon(Icons.edit_note),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    ];

    final addonGrid = item.addons.isEmpty
        ? const <Widget>[]
        : <Widget>[
            sectionTitle('ADD-ONS & EXTRAS  ${item.addons.length}',
                badge: 'Optional', badgeColor: green),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 190,
                  mainAxisExtent: 98,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10),
              itemCount: item.addons.length,
              itemBuilder: (_, i) {
                final a = item.addons[i];
                final on = _addons.contains(a.id);
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => setState(
                      () => on ? _addons.remove(a.id) : _addons.add(a.id)),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      color: on ? const Color(0xFFECFDF5) : Colors.white,
                      border: Border.all(
                          color: on ? green : const Color(0xFFE2E8F0),
                          width: on ? 2 : 1),
                    ),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(a.title,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          height: 1.2)),
                                ),
                                AppIcon(
                                    on
                                        ? Icons.check_box
                                        : Icons.check_box_outline_blank,
                                    color:
                                        on ? green : const Color(0xFFCBD5E1)),
                              ]),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                                color: const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(6)),
                            child: Text(
                                a.price > 0
                                    ? '+${money.format(a.price)}'
                                    : 'Free',
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF475569))),
                          ),
                        ]),
                  ),
                );
              },
            ),
          ];

    final header = Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0)))),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            width: 60,
            height: 60,
            color: const Color(0xFFF1F5F9),
            child: img == null
                ? const AppIcon(Icons.local_cafe, color: Color(0xFF94A3B8))
                : CachedNetworkImage(
                    imageUrl: img,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => const AppIcon(Icons.local_cafe,
                        color: Color(0xFF94A3B8))),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.title,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            Row(children: [
              Text(money.format(_line.unitPrice),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800, color: green)),
              if (_variant != null) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                      borderRadius: BorderRadius.circular(6)),
                  child: Text(_variant!.title,
                      style: const TextStyle(fontSize: 12)),
                ),
              ],
            ]),
          ]),
        ),
        IconButton.filledTonal(
            onPressed: () => Navigator.pop(context),
            icon: const AppIcon(Icons.close)),
      ]),
    );

    final footer = Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0xFFE2E8F0)))),
      child: SafeArea(
        top: false,
        child: Row(children: [
          Container(
            decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(16)),
            child: Row(children: [
              IconButton(
                  onPressed: _qty > 1 ? () => setState(() => _qty--) : null,
                  icon: const AppIcon(Icons.remove_circle)),
              SizedBox(
                  width: 32,
                  child: Text('$_qty',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w800))),
              IconButton(
                  onPressed: () => setState(() => _qty++),
                  icon: const AppIcon(Icons.add_circle)),
            ]),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: SizedBox(
              height: 56,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: green,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16))),
                onPressed: () => Navigator.pop(context, _line),
                child: Row(children: [
                  const AppIcon(Icons.add_circle),
                  const SizedBox(width: 10),
                  Text(tr('Add to Order'),
                      style:
                          TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10)),
                    child: Text(money.format(_line.lineTotal),
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w900)),
                  ),
                ]),
              ),
            ),
          ),
        ]),
      ),
    );

    final body = widget.wide
        ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (addonGrid.isEmpty)
              Expanded(
                  child: ListView(
                      padding: const EdgeInsets.all(20), children: left))
            else
              SizedBox(
                width: 360,
                child:
                    ListView(padding: const EdgeInsets.all(20), children: left),
              ),
            if (addonGrid.isNotEmpty)
              Expanded(
                child: Container(
                  color: const Color(0xFFF8FAFC),
                  child: ListView(
                      padding: const EdgeInsets.all(20), children: addonGrid),
                ),
              ),
          ])
        : ListView(padding: const EdgeInsets.all(16), children: [
            ...left,
            const SizedBox(height: 18),
            ...addonGrid,
          ]);

    return Material(
      color: Colors.white,
      child: Column(children: [
        header,
        Expanded(child: body),
        footer,
      ]),
    );
  }
}
