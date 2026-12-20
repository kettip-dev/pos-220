import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../models/menu.dart';
import '../models/receipt.dart';
import '../state/cart.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'receipt_screen.dart';

/// Checkout. Either a new ticket from the cart ("Pay now"), or open orders
/// that were sent to the kitchen earlier (a table's bill).
/// Supports split tender: several payment lines until the total is covered.
class PaymentScreen extends StatefulWidget {
  const PaymentScreen.newOrder({super.key, required Cart this.cart})
      : orderIds = null,
        label = null;
  const PaymentScreen.openOrders({super.key, required List<int> this.orderIds, required String this.label})
      : cart = null;

  final Cart? cart;
  final List<int>? orderIds;
  final String? label;

  @override
  State<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends State<PaymentScreen> {
  PaymentSummary? _summary;
  String? _loadError;
  double _discount = 0;
  final List<PaymentLine> _paid = [];
  PaymentType? _type;
  final _amount = TextEditingController();
  final _received = TextEditingController();
  final _receivedKhr = TextEditingController();
  final _reference = TextEditingController();
  bool _busy = false;

  bool get _isNew => widget.cart != null;

  @override
  void initState() {
    super.initState();
    final data = context.read<PosData>();
    final usable = data.paymentTypes.where((p) => !p.isSpecial).toList();
    _type = usable.where((p) => p.isCash).firstOrNull ?? usable.firstOrNull;
    if (!_isNew) _loadSummary();
    WidgetsBinding.instance.addPostFrameCallback((_) => _resetAmount());
  }

  Future<void> _loadSummary() async {
    try {
      final s = await context.read<StaffApi>().paymentSummary(widget.orderIds!);
      setState(() => _summary = s);
      _resetAmount();
    } on ApiException catch (e) {
      setState(() => _loadError = e.message);
    }
  }

  double get _total {
    if (_isNew) {
      return widget.cart!.totals(context.read<PosData>().serviceChargePct).total;
    }
    final s = _summary;
    if (s == null) return 0;
    return round2((s.total - _discount).clamp(0, double.infinity).toDouble());
  }

  double get _paidSum => _paid.fold(0.0, (s, p) => s + p.amount);
  double get _remaining => round2((_total - _paidSum).clamp(0, double.infinity).toDouble());

  void _resetAmount() {
    _amount.text = _remaining.toStringAsFixed(2);
    _received.clear();
    _receivedKhr.clear();
    _reference.clear();
    if (mounted) setState(() {});
  }

  double _receivedTotal(PosData data) {
    final r = double.tryParse(_received.text) ?? 0;
    final khr = double.tryParse(_receivedKhr.text) ?? 0;
    return r + (data.currency == '\$' && khr > 0 ? khr / data.usdToKhr : 0);
  }

  Future<void> _charge() async {
    final data = context.read<PosData>();
    final type = _type;
    if (type == null) return;
    double amount;
    double change = 0;
    double? usd, khr, changeUsd, changeKhr;
    if (type.isCash) {
      final received = _receivedTotal(data);
      if (received <= 0) {
        amount = _remaining; // exact cash
      } else {
        amount = received >= _remaining ? _remaining : round2(received);
        change = received > _remaining ? round2(received - _remaining) : 0;
        usd = double.tryParse(_received.text) ?? 0;
        khr = double.tryParse(_receivedKhr.text) ?? 0;
        if (data.currency == '\$') {
          changeUsd = change;
          changeKhr = 0;
        }
      }
    } else {
      amount = double.tryParse(_amount.text) ?? 0;
      if (amount <= 0) return showMessage(context, 'Enter an amount', error: true);
      if (amount > _remaining + 0.001) amount = _remaining;
    }

    final line = PaymentLine(
      paymentTypeId: type.id,
      title: type.title,
      amount: round2(amount),
      reference: _reference.text.trim(),
      tenderedUsd: usd,
      tenderedKhr: khr,
      changeUsd: changeUsd,
      changeKhr: changeKhr,
    );
    _paid.add(line);

    if (_remaining > 0.004) {
      _resetAmount();
      showMessage(context, '${money(data).format(amount)} taken by ${type.title}. ${money(data).format(_remaining)} left.');
      return;
    }
    await _submit(change);
  }

  Money money(PosData d) => d.money;

  Future<void> _submit(double change) async {
    final data = context.read<PosData>();
    final session = context.read<Session>();
    final api = context.read<StaffApi>();
    setState(() => _busy = true);
    try {
      ReceiptData receipt;
      if (_isNew) {
        final cart = widget.cart!;
        final t = cart.totals(data.serviceChargePct);
        final r = await api.payNewOrder(cart, t, _paid);
        receipt = ReceiptData(
          storeName: data.storeName,
          storeAddress: data.storeAddress,
          storePhone: data.storePhone,
          tokenNo: r.tokenNo,
          invoiceNo: r.invoiceId?.toString(),
          tableTitle: cart.table?.title,
          diningLabel: cart.dining.label,
          cashier: session.name?.isNotEmpty == true ? session.name! : (session.username ?? ''),
          date: DateTime.now(),
          lines: [
            for (final l in cart.lines)
              ReceiptLine(qty: l.quantity, title: l.item.title, detail: l.optionsLabel, amount: l.lineTotal),
          ],
          subtotal: t.subtotal,
          tax: t.tax,
          serviceCharge: t.serviceCharge,
          discount: t.discount,
          total: t.total,
          payments: [for (final p in _paid) ReceiptPayment(p.title, p.amount)],
          changeDue: change,
          changeDueKhr: data.currency == '\$' && change > 0 ? (change * data.usdToKhr / 100).round() * 100.0 : null,
        );
      } else {
        final s = _summary!;
        final invoiceNo = await api.payOrders(widget.orderIds!, s, _discount, _paid);
        final first = s.orders.isNotEmpty ? s.orders.first : null;
        receipt = ReceiptData(
          storeName: data.storeName,
          storeAddress: data.storeAddress,
          storePhone: data.storePhone,
          tokenNo: s.orders.map((o) => o.tokenNo).join(', '),
          invoiceNo: invoiceNo?.toString(),
          tableTitle: first?.tableTitle,
          diningLabel: first?.deliveryType == 'dinein' ? 'Dine-in' : (first?.deliveryType ?? ''),
          cashier: session.name?.isNotEmpty == true ? session.name! : (session.username ?? ''),
          date: DateTime.now(),
          lines: [
            for (final o in s.orders)
              for (final l in o.items.where((l) => l.status != 'cancelled'))
                ReceiptLine(
                  qty: l.quantity,
                  title: l.title,
                  detail: [if (l.variant != null) l.variant!, ...l.addons.map((a) => '+ $a')].join(', '),
                  amount: l.price * l.quantity,
                ),
          ],
          subtotal: s.subtotal,
          tax: s.tax,
          serviceCharge: s.serviceCharge,
          discount: _discount,
          total: _total,
          payments: [for (final p in _paid) ReceiptPayment(p.title, p.amount)],
          changeDue: change,
          changeDueKhr: data.currency == '\$' && change > 0 ? (change * data.usdToKhr / 100).round() * 100.0 : null,
        );
      }
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReceiptScreen(receipt: receipt)));
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      _paid.clear();
      _resetAmount();
      if (!mounted) return;
      final msg = e.code == 'REGISTER_CLOSED'
          ? 'The register is closed. Open a register on the web POS before taking payments.'
          : e.message;
      showMessage(context, msg, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editDiscount() async {
    final c = TextEditingController(text: _discount > 0 ? _discount.toStringAsFixed(2) : '');
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discount amount'),
        content: TextField(controller: c, autofocus: true, keyboardType: const TextInputType.numberWithOptions(decimal: true)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 0.0), child: const Text('Remove')),
          FilledButton(onPressed: () => Navigator.pop(ctx, double.tryParse(c.text) ?? 0), child: const Text('Apply')),
        ],
      ),
    );
    if (v != null) {
      setState(() => _discount = v.clamp(0, _summary?.subtotal ?? 0).toDouble());
      _resetAmount();
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<PosData>();
    final m = data.money;
    final types = data.paymentTypes.where((p) => !p.isSpecial).toList();

    if (!_isNew && _summary == null) {
      return Scaffold(
        appBar: AppBar(title: Text('Bill · ${widget.label}')),
        body: _loadError != null
            ? ErrorView(message: _loadError!, onRetry: () {
                setState(() => _loadError = null);
                _loadSummary();
              })
            : const Center(child: CircularProgressIndicator()),
      );
    }

    final received = _receivedTotal(data);
    final change = received > _remaining ? received - _remaining : 0.0;

    return Scaffold(
      appBar: AppBar(title: Text(_isNew ? 'Payment' : 'Bill · ${widget.label}')),
      body: ListView(padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              if (!_isNew) ...[
                for (final o in _summary!.orders)
                  for (final l in o.items.where((l) => l.status != 'cancelled'))
                    _row('${l.quantity} × ${l.title}${l.variant != null ? ' (${l.variant})' : ''}', m.format(l.price * l.quantity)),
                const Divider(),
                _row('Subtotal', m.format(_summary!.subtotal)),
                if (_summary!.tax > 0) _row('Tax', m.format(_summary!.tax)),
                if (_summary!.serviceCharge > 0) _row('Service charge', m.format(_summary!.serviceCharge)),
                InkWell(
                  onTap: _paid.isEmpty ? _editDiscount : null,
                  child: _row('Discount', _discount > 0 ? '-${m.format(_discount)}' : 'Add', accent: true),
                ),
                const Divider(),
              ],
              _row('Total', m.format(_total), big: true),
              if (data.currency == '\$') _row('Total in riel', m.khr((_total * data.usdToKhr / 100).round() * 100)),
              for (final p in _paid) _row('Paid · ${p.title}', '-${m.format(p.amount)}'),
              if (_paid.isNotEmpty) _row('Still due', m.format(_remaining), big: true),
            ]),
          ),
        ),
        const SizedBox(height: 16),
        const Text('Payment method', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in types)
            ChoiceChip(
              label: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(t.title)),
              avatar: Icon(t.isCash ? Icons.payments_outlined : Icons.credit_card, size: 18),
              selected: _type?.id == t.id,
              onSelected: (_) => setState(() {
                _type = t;
                _resetAmount();
              }),
            ),
        ]),
        if (types.isEmpty) const Text('No payment methods are active. Add one in Settings → Payment types.'),
        const SizedBox(height: 16),
        if (_type?.isCash == true) ...[
          TextField(
            controller: _received,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Cash received (${data.currency})',
              helperText: 'Leave empty for exact cash',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final v in _quickAmounts(_remaining))
              ActionChip(
                label: Text(m.format(v)),
                onPressed: () => setState(() => _received.text = v.toStringAsFixed(2)),
              ),
          ]),
          if (data.currency == '\$') ...[
            const SizedBox(height: 12),
            TextField(
              controller: _receivedKhr,
              onChanged: (_) => setState(() {}),
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Riel received (rate ${data.usdToKhr.toStringAsFixed(0)})',
                border: const OutlineInputBorder(),
              ),
            ),
          ],
          if (change > 0) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.green.shade50, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                const Icon(Icons.change_circle_outlined, color: Colors.green),
                const SizedBox(width: 8),
                Text('Change: ${m.format(change)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                if (data.currency == '\$') ...[
                  const Spacer(),
                  Text(m.khr((change * data.usdToKhr / 100).round() * 100)),
                ],
              ]),
            ),
          ],
        ] else if (_type != null) ...[
          TextField(
            controller: _amount,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Amount (${data.currency})', border: const OutlineInputBorder(), helperText: 'Lower it to split the bill across methods'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reference,
            decoration: const InputDecoration(labelText: 'Reference / approval code (optional)', border: OutlineInputBorder()),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(58)),
          onPressed: _busy || _type == null ? null : _charge,
          child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
              : Text('Charge ${m.format(_type?.isCash == true ? (received > 0 && received < _remaining ? received : _remaining) : (double.tryParse(_amount.text) ?? _remaining))}'),
        ),
      ]),
    );
  }

  List<double> _quickAmounts(double due) {
    if (due <= 0) return [];
    final set = <double>{due};
    for (final step in [1, 5, 10, 20, 50, 100]) {
      final v = (due / step).ceil() * step.toDouble();
      if (v > due) set.add(v);
      if (set.length >= 5) break;
    }
    return set.toList()..sort();
  }

  Widget _row(String l, String r, {bool big = false, bool accent = false}) {
    final st = TextStyle(
      fontSize: big ? 20 : 14,
      fontWeight: big ? FontWeight.w800 : FontWeight.w500,
      color: accent ? Theme.of(context).colorScheme.primary : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [Expanded(child: Text(l, style: st)), Text(r, style: st)]),
    );
  }
}
