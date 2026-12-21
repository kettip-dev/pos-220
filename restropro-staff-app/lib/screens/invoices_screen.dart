import 'dart:async';
import '../l10n/l10n.dart';

import 'package:flutter/material.dart';
import '../widgets/app_icon.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/receipt_printer.dart';
import '../core/staff_api.dart';
import '../models/pos_extras.dart';
import '../models/receipt.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'register_screen.dart' show askManagerPin;

/// Paid bills: today / this week / this month, search, reprint, void, refund.
class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key});
  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  String _range = 'today';
  String _q = '';
  Timer? _debounce;
  List<InvoiceRow>? _rows;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r =
          await context.read<StaffApi>().invoices(type: _range, search: _q);
      if (mounted) {
        setState(() {
          _rows = r;
          _error = null;
        });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = context.read<PosData>().money;
    final rows = _rows;
    final total =
        (rows ?? []).where((r) => !r.isVoid).fold(0.0, (s, r) => s + r.total);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Invoices'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: TextField(
            onChanged: (v) {
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 400), () {
                _q = v.trim();
                _load();
              });
            },
            decoration: InputDecoration(
                hintText: tr('Search invoice #, token or customer'),
                prefixIcon: AppIcon(Icons.search),
                isDense: true,
                border: OutlineInputBorder()),
          ),
        ),
        SizedBox(
          height: 50,
          child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              children: [
                for (final e in {
                  'today': 'Today',
                  'yesterday': 'Yesterday',
                  'this_week': 'This week',
                  'this_month': 'This month'
                }.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(e.value),
                      selected: _range == e.key && _q.isEmpty,
                      onSelected: (_) {
                        setState(() => _range = e.key);
                        _load();
                      },
                    ),
                  ),
              ]),
        ),
        if (rows != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: Row(children: [
              Text('${rows.length} bills',
                  style: TextStyle(color: Colors.grey.shade700)),
              const Spacer(),
              Text(m.format(total),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ]),
          ),
        Expanded(
          child: _error != null && rows == null
              ? ErrorView(message: _error!, onRetry: _load)
              : rows == null
                  ? const Center(child: CircularProgressIndicator())
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: rows.isEmpty
                          ? EmptyView(
                              icon: Icons.receipt_long_outlined,
                              text: tr('No invoices'))
                          : ListView.builder(
                              padding: EdgeInsets.fromLTRB(12, 8, 12,
                                  12 + MediaQuery.paddingOf(context).bottom),
                              itemCount: rows.length,
                              itemBuilder: (_, i) {
                                final r = rows[i];
                                return Card(
                                  child: ListTile(
                                    onTap: () async {
                                      await Navigator.of(context).push(
                                          MaterialPageRoute(
                                              builder: (_) =>
                                                  InvoiceDetailScreen(
                                                      invoice: r)));
                                      _load();
                                    },
                                    title: Text('Invoice #${r.id}',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            decoration: r.isVoid
                                                ? TextDecoration.lineThrough
                                                : null)),
                                    subtitle: Text([
                                      if (r.createdAt != null)
                                        DateFormat('dd/MM HH:mm')
                                            .format(r.createdAt!),
                                      if (r.tokens.isNotEmpty)
                                        'Token ${r.tokens.map((t) => '#$t').join(', ')}',
                                      if (r.customerName?.isNotEmpty == true)
                                        r.customerName!,
                                      if (r.createdBy != null) r.createdBy!,
                                    ].join(' · ')),
                                    trailing: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(m.format(r.total),
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w800)),
                                          if (r.isVoid)
                                            const Pill('VOID',
                                                color: Colors.red),
                                          if (!r.isVoid &&
                                              toDouble(
                                                      r.raw['refunded_total']) >
                                                  0)
                                            const Pill('Refunded',
                                                color: Colors.orange),
                                        ]),
                                  ),
                                );
                              },
                            ),
                    ),
        ),
      ]),
    );
  }
}

class InvoiceDetailScreen extends StatefulWidget {
  const InvoiceDetailScreen({super.key, required this.invoice});
  final InvoiceRow invoice;
  @override
  State<InvoiceDetailScreen> createState() => _InvoiceDetailScreenState();
}

class _InvoiceDetailScreenState extends State<InvoiceDetailScreen> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _busy = false;

  InvoiceRow get inv => widget.invoice;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await context.read<StaffApi>().invoiceDetail(inv);
      if (mounted) setState(() => _d = d);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  List<Map<String, dynamic>> get _items => [
        for (final o in ((_d?['orders'] as List?) ?? []))
          for (final it in ((o['items'] as List?) ?? []))
            Map<String, dynamic>.from(it),
      ];

  bool get _isVoid =>
      (_d?['status'] ?? inv.status).toString().toUpperCase() == 'VOID';

  Future<void> _reprint() async {
    final data = context.read<PosData>();
    final api = context.read<StaffApi>();
    final session = context.read<Session>();
    final printer = data.defaultPrinter;
    if (printer == null) {
      return showMessage(context, tr('No receipt printer is set up.'),
          error: true);
    }
    final d = _d!;
    setState(() => _busy = true);
    try {
      await api.recordReprint(inv.id);
      final receipt = ReceiptData(
        storeName: data.storeName,
        storeAddress: data.storeAddress,
        storePhone: data.storePhone,
        tokenNo: inv.tokens.join(', '),
        invoiceNo: '${inv.id} (COPY)',
        diningLabel: 'Reprint',
        cashier: session.name?.isNotEmpty == true
            ? session.name!
            : (session.username ?? ''),
        date: inv.createdAt ?? DateTime.now(),
        lines: [
          for (final it in _items)
            ReceiptLine(
              qty: toInt(it['quantity']),
              title: (it['item_title'] ?? '').toString(),
              detail: it['variant_title']?.toString(),
              amount: toDouble(it['price']) * toInt(it['quantity']),
            ),
        ],
        subtotal: toDouble(d['subtotal']),
        tax: toDouble(d['taxTotal']),
        serviceCharge: toDouble(d['serviceChargeTotal']),
        discount: toDouble(d['discountTotal']),
        total: toDouble(d['total']),
        payments: const [],
        changeDue: 0,
      );
      final wide = (printer['paper_size']?.toString() ?? '').contains('80');
      await api.printRaw(
          toInt(printer['id']),
          ReceiptPrinter.escPosBase64(receipt, data.money,
              width: wide ? 48 : 32),
          'reprint-${inv.id}');
      if (mounted) showMessage(context, tr('Reprinted'));
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _void() async {
    final reason = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Void invoice #${inv.id}?'),
        content: TextField(
            controller: reason,
            autofocus: true,
            decoration: InputDecoration(
                labelText: tr('Reason (required)'),
                border: OutlineInputBorder())),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Back'))),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Void'))),
        ],
      ),
    );
    if (ok != true || reason.text.trim().isEmpty || !mounted) return;
    final api = context.read<StaffApi>();
    String? pin;
    while (true) {
      try {
        await api.voidInvoice(inv.id, reason.text.trim(), managerPin: pin);
        if (!mounted) return;
        showMessage(context, tr('Invoice voided'));
        Navigator.of(context).pop();
        return;
      } on ApiException catch (e) {
        if (!mounted) return;
        if ((e.statusCode == 403 || e.code == 'MANAGER_PIN_REQUIRED') &&
            pin == null) {
          pin = await askManagerPin(context, 'Voiding needs a manager.');
          if (pin == null || !mounted) return;
          continue;
        }
        showMessage(context, e.message, error: true);
        return;
      }
    }
  }

  Future<void> _refund() async {
    final api = context.read<StaffApi>();
    Map<String, dynamic> info;
    try {
      info = await api.refundable(inv.id);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
      return;
    }
    if (!mounted) return;
    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(
          heightFactor: 0.9,
          child: _RefundSheet(invoiceId: inv.id, info: info)),
    );
    if (done == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final m = context.read<PosData>().money;
    final d = _d;
    Widget row(String l, String r, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(
                child: Text(l,
                    style:
                        TextStyle(fontWeight: bold ? FontWeight.w800 : null))),
            Text(r,
                style: TextStyle(
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
          ]),
        );
    return Scaffold(
      appBar: AppBar(title: Text('Invoice #${inv.id}')),
      body: d == null
          ? (_error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : const Center(child: CircularProgressIndicator()))
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (_isVoid)
                Card(
                  color: Colors.red.shade50,
                  child: ListTile(
                    leading: const AppIcon(Icons.block, color: Colors.red),
                    title: Text(tr('Voided')),
                    subtitle: Text([d['voidedBy'], d['voidReason']]
                        .whereType<Object>()
                        .join(' · ')),
                  ),
                ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(children: [
                    for (final it in _items)
                      row(
                          '${toInt(it['quantity'])} × ${it['item_title']}${it['variant_title'] != null ? ' (${it['variant_title']})' : ''}',
                          m.format(
                              toDouble(it['price']) * toInt(it['quantity']))),
                    const Divider(),
                    row('Subtotal', m.format(toDouble(d['subtotal']))),
                    if (toDouble(d['taxTotal']) > 0)
                      row('Tax', m.format(toDouble(d['taxTotal']))),
                    if (toDouble(d['serviceChargeTotal']) > 0)
                      row('Service charge',
                          m.format(toDouble(d['serviceChargeTotal']))),
                    if (toDouble(d['discountTotal']) > 0)
                      row(tr('Discount'),
                          '-${m.format(toDouble(d['discountTotal']))}'),
                    if (toDouble(d['promotion_discount_total']) > 0)
                      row('Promotions',
                          '-${m.format(toDouble(d['promotion_discount_total']))}'),
                    row(tr('Total'), m.format(toDouble(d['total'])),
                        bold: true),
                  ]),
                ),
              ),
            ]),
      bottomNavigationBar: d == null || _isVoid
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Expanded(
                      child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 52)),
                          onPressed: _busy ? null : _reprint,
                          icon: const AppIcon(Icons.print_outlined),
                          label: Text(tr('Reprint')))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 52)),
                          onPressed: _refund,
                          icon: const AppIcon(Icons.undo),
                          label: Text(tr('Refund')))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: Colors.red.shade700),
                      onPressed: _void,
                      icon: const AppIcon(Icons.block),
                      label: Text(tr('Void')),
                    ),
                  ),
                ]),
              ),
            ),
    );
  }
}

class _RefundSheet extends StatefulWidget {
  const _RefundSheet({required this.invoiceId, required this.info});
  final int invoiceId;
  final Map<String, dynamic> info;
  @override
  State<_RefundSheet> createState() => _RefundSheetState();
}

class _RefundSheetState extends State<_RefundSheet> {
  String _type = 'FULL';
  final _amount = TextEditingController();
  final Map<int, int> _items = {};
  String _reasonCode = 'OTHER';
  final _reason = TextEditingController();
  int? _paymentTypeId;
  bool _busy = false;

  static const _reasons = {
    'WRONG_ITEM': 'Wrong item',
    'QUALITY': 'Quality issue',
    'LONG_WAIT': 'Long wait',
    'OVERCHARGED': 'Overcharged',
    'CUSTOMER_CHANGED_MIND': 'Changed mind',
    'DUPLICATE_PAYMENT': 'Duplicate payment',
    'OTHER': 'Other',
  };

  @override
  void initState() {
    super.initState();
    final cash =
        context.read<PosData>().paymentTypes.where((p) => p.isCash).firstOrNull;
    _paymentTypeId = cash?.id;
  }

  Future<void> _submit() async {
    final api = context.read<StaffApi>();
    String? pin;
    setState(() => _busy = true);
    while (true) {
      try {
        final msg = await api.refund(
          widget.invoiceId,
          refundType: _type,
          amount: _type == 'PARTIAL' ? double.tryParse(_amount.text) : null,
          items: _type == 'ITEMS'
              ? [
                  for (final e in _items.entries)
                    {'orderItemId': e.key, 'quantity': e.value}
                ]
              : null,
          reasonCode: _reasonCode,
          reason: _reason.text.trim().isEmpty ? null : _reason.text.trim(),
          paymentTypeId: _paymentTypeId,
          managerPin: pin,
        );
        if (!mounted) return;
        showMessage(context, msg ?? 'Refund recorded');
        Navigator.pop(context, true);
        return;
      } on ApiException catch (e) {
        if (!mounted) return;
        if (e.statusCode == 403 && pin == null) {
          pin = await askManagerPin(context, 'Refunds need a manager.');
          if (pin != null && mounted) continue;
        } else {
          showMessage(context, e.message, error: true);
        }
        setState(() => _busy = false);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = context.read<PosData>().money;
    final inv = Map<String, dynamic>.from(widget.info['invoice'] ?? {});
    final items = ((widget.info['items'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    final types = context
        .read<PosData>()
        .paymentTypes
        .where((p) => !p.isSpecial)
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(children: [
        ListTile(
          title: Text(tr('Refund'),
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          subtitle:
              Text('Refundable: ${m.format(toDouble(inv['refundable']))}'),
        ),
        Expanded(
          child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'FULL', label: Text(tr('Full'))),
                    ButtonSegment(value: 'ITEMS', label: Text(tr('Items'))),
                    ButtonSegment(value: 'PARTIAL', label: Text(tr('Amount'))),
                  ],
                  selected: {_type},
                  onSelectionChanged: (s) => setState(() => _type = s.first),
                ),
                const SizedBox(height: 12),
                if (_type == 'PARTIAL')
                  TextField(
                      controller: _amount,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                          labelText: tr('Amount'),
                          border: OutlineInputBorder())),
                if (_type == 'ITEMS')
                  for (final it in items)
                    Builder(builder: (_) {
                      final id = toInt(it['orderItemId']);
                      final left =
                          toInt(it['quantity']) - toInt(it['refundedQuantity']);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        enabled: left > 0,
                        leading: Checkbox(
                          value: _items.containsKey(id),
                          onChanged: left <= 0
                              ? null
                              : (v) => setState(() => v == true
                                  ? _items[id] = left
                                  : _items.remove(id)),
                        ),
                        title: Text(it['title'].toString()),
                        subtitle: Text(
                            '$left of ${toInt(it['quantity'])} refundable · ${m.format(toDouble(it['price']))}'),
                        trailing: _items.containsKey(id) && left > 1
                            ? QtyStepper(
                                value: _items[id]!,
                                canRemove: false,
                                onChanged: (v) => setState(
                                    () => _items[id] = v.clamp(1, left)))
                            : null,
                      );
                    }),
                const SizedBox(height: 12),
                Text(tr('Reason'),
                    style: TextStyle(fontWeight: FontWeight.w700)),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final e in _reasons.entries)
                    ChoiceChip(
                        label: Text(e.value),
                        selected: _reasonCode == e.key,
                        onSelected: (_) => setState(() => _reasonCode = e.key)),
                ]),
                const SizedBox(height: 8),
                TextField(
                    controller: _reason,
                    decoration: InputDecoration(
                        labelText: tr('Note (optional)'),
                        border: OutlineInputBorder())),
                const SizedBox(height: 12),
                Text(tr('Refund by'),
                    style: TextStyle(fontWeight: FontWeight.w700)),
                Wrap(spacing: 6, children: [
                  for (final p in types)
                    ChoiceChip(
                        label: Text(p.title),
                        selected: _paymentTypeId == p.id,
                        onSelected: (_) =>
                            setState(() => _paymentTypeId = p.id)),
                ]),
              ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52)),
              onPressed: _busy || (_type == 'ITEMS' && _items.isEmpty)
                  ? null
                  : _submit,
              child: Text(tr('Record refund')),
            ),
          ),
        ),
      ]),
    );
  }
}
