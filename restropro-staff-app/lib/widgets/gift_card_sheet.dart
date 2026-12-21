import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import 'app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../models/pos_extras.dart';
import '../state/pos_data.dart';
import 'common.dart';

/// Web POS "Gift cards": sell or top up a card, or check its balance.
Future<void> showGiftCardSheet(BuildContext context, {Customer? customer}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _GiftCardSheet(customer: customer),
  );
}

class _GiftCardSheet extends StatefulWidget {
  const _GiftCardSheet({this.customer});
  final Customer? customer;

  @override
  State<_GiftCardSheet> createState() => _GiftCardSheetState();
}

class _GiftCardSheetState extends State<_GiftCardSheet> {
  static const _quick = [10, 20, 25, 50, 100];
  bool _sell = true;
  final _code = TextEditingController();
  final _amount = TextEditingController();
  final _lookup = TextEditingController();
  int? _tender;
  bool _link = true;
  bool _busy = false;
  Map<String, dynamic>? _issued;
  Map<String, dynamic>? _card;

  Future<void> _issue() async {
    final amount = double.tryParse(_amount.text) ?? 0;
    if (amount <= 0) {
      return showMessage(context, tr('Enter an amount'), error: true);
    }
    if (_tender == null) {
      return showMessage(context, tr('Choose how it is paid'), error: true);
    }
    setState(() => _busy = true);
    try {
      final card = await context.read<StaffApi>().issueGiftCard(
          code: _code.text,
          amount: amount,
          paymentTypeId: _tender!,
          customerPhone: _link ? widget.customer?.phone : null);
      setState(() => _issued = card);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _check() async {
    if (_lookup.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _card = null;
    });
    try {
      final c = await context.read<StaffApi>().lookupGiftCard(_lookup.text);
      setState(() => _card = c);
    } on ApiException catch (e) {
      if (mounted) {
        showMessage(
            context, e.message.isEmpty ? 'Gift card not found' : e.message,
            error: true);
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<PosData>();
    final m = data.money;
    final tenders = data.paymentTypes.where((p) => !p.isSpecial).toList();
    const pink = Color(0xFFDB2777);

    Widget sell;
    if (_issued != null) {
      final c = _issued!;
      sell = Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: const Color(0xFFFDF2F8),
            borderRadius: BorderRadius.circular(16)),
        child: Column(children: [
          Text(c['type'] == 'RELOAD' ? 'Card topped up' : 'Gift card issued',
              style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          SelectableText((c['display_code'] ?? c['code'] ?? '').toString(),
              style: const TextStyle(
                  fontSize: 26,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2)),
          Text('Balance ${m.format(toDouble(c['balance']))}'),
          const SizedBox(height: 4),
          Text(
              tr('Write this number on the card or give the guest a printout.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
          const SizedBox(height: 12),
          OutlinedButton(
              onPressed: () => setState(() {
                    _issued = null;
                    _code.clear();
                    _amount.clear();
                  }),
              child: Text(tr('Another card'))),
        ]),
      );
    } else {
      sell = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _code,
          decoration: InputDecoration(
              prefixIcon: AppIcon(Icons.qr_code_scanner),
              labelText: tr('Card number (optional)'),
              helperText:
                  tr('Scan a physical card, or leave empty to create one'),
              border: OutlineInputBorder()),
        ),
        const SizedBox(height: 14),
        Text(tr('Amount'),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700, color: Colors.grey)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final v in _quick)
            ChoiceChip(
              label: Text('${data.currency}$v',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              selected: double.tryParse(_amount.text) == v,
              selectedColor: pink,
              labelStyle: TextStyle(
                  color:
                      double.tryParse(_amount.text) == v ? Colors.white : null),
              onSelected: (_) => setState(() => _amount.text = '$v'),
            ),
          SizedBox(
            width: 110,
            child: TextField(
              controller: _amount,
              onChanged: (_) => setState(() {}),
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                  hintText: tr('Other'),
                  isDense: true,
                  border: OutlineInputBorder()),
            ),
          ),
        ]),
        const SizedBox(height: 14),
        Text(tr('Paid with'),
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700, color: Colors.grey)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in tenders)
            ChoiceChip(
              label: Text(p.title),
              selected: _tender == p.id,
              onSelected: (_) => setState(() => _tender = p.id),
            ),
        ]),
        if (widget.customer != null)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _link,
            onChanged: (v) => setState(() => _link = v ?? false),
            title: Text(
                'Link to ${widget.customer!.name.isEmpty ? widget.customer!.phone : widget.customer!.name}'),
          ),
        const SizedBox(height: 14),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: pink, minimumSize: const Size.fromHeight(54)),
          onPressed: _busy ? null : _issue,
          icon: const AppIcon(Icons.card_giftcard),
          label: Text(
              _code.text.trim().isEmpty ? 'Sell gift card' : 'Sell or top up'),
        ),
      ]);
    }

    final c = _card;
    final balance =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: TextField(
            controller: _lookup,
            onSubmitted: (_) => _check(),
            decoration: InputDecoration(
                prefixIcon: AppIcon(Icons.qr_code_scanner),
                hintText: tr('Card number'),
                border: OutlineInputBorder()),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
            height: 56,
            child: FilledButton(
                onPressed: _busy ? null : _check, child: Text(tr('Check')))),
      ]),
      if (c != null) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE2E8F0)),
              borderRadius: BorderRadius.circular(16)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text((c['display_code'] ?? c['code'] ?? '').toString(),
                  style: const TextStyle(
                      fontFamily: 'monospace', fontWeight: FontWeight.w900)),
              const Spacer(),
              Pill((c['status'] ?? '').toString(),
                  color: c['status'] == 'ACTIVE'
                      ? const Color(0xFF059669)
                      : const Color(0xFFE11D48)),
            ]),
            const SizedBox(height: 6),
            Text(m.format(toDouble(c['balance'])),
                style:
                    const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
            Text(
                [
                  'Issued at ${m.format(toDouble(c['initial_balance']))}',
                  if (c['customer_name'] != null) '${c['customer_name']}',
                  if (c['expires_at'] != null)
                    'Expires ${c['expires_at'].toString().substring(0, 10)}',
                ].join(' · '),
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            const Divider(height: 20),
            for (final tx
                in ((c['transactions'] as List?) ?? []).whereType<Map>())
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  Text(
                      '${tx['type']}${tx['invoice_id'] != null ? ' · #${tx['invoice_id']}' : ''}',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700)),
                  const Spacer(),
                  Text((tx['created_at'] ?? '').toString().split('T').first,
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  const SizedBox(width: 12),
                  Text(
                      '${toDouble(tx['amount']) > 0 ? '+' : ''}${toDouble(tx['amount']).toStringAsFixed(2)}',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: toDouble(tx['amount']) < 0
                              ? const Color(0xFFE11D48)
                              : const Color(0xFF059669))),
                ]),
              ),
          ]),
        ),
      ],
    ]);

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            AppIcon(Icons.card_giftcard, color: pink),
            SizedBox(width: 8),
            Text(tr('Gift cards'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text(tr('Sell / top up'))),
              ButtonSegment(value: false, label: Text(tr('Check balance'))),
            ],
            selected: {_sell},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _sell = s.first),
          ),
          const SizedBox(height: 16),
          _sell ? sell : balance,
        ]),
      ),
    );
  }
}
