import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../models/menu.dart';
import '../models/pos_extras.dart';
import '../widgets/customer_sheet.dart';
import '../models/receipt.dart';
import '../state/cart.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'receipt_screen.dart';
import 'register_screen.dart';

/// Checkout. Either a new ticket from the cart ("Pay now"), or open orders
/// that were sent to the kitchen earlier (a table's bill).
/// Supports split tender: several payment lines until the total is covered.
class PaymentScreen extends StatefulWidget {
  const PaymentScreen.newOrder({super.key, required Cart this.cart})
      : orderIds = null,
        label = null;
  const PaymentScreen.openOrders(
      {super.key, required List<int> this.orderIds, required String this.label})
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
  LoyaltySettings? _loyalty;
  Customer? _customer;
  int _points = 0; // customer's balance
  int _redeem = 0; // points used on this bill

  bool get _isNew => widget.cart != null;

  /// Gift card tender: card looked up by number, balance caps the amount.
  Map<String, dynamic>? _gift;
  bool _giftBusy = false;

  Future<void> _checkGift() async {
    final code = _reference.text.trim();
    if (code.isEmpty) return;
    setState(() {
      _giftBusy = true;
      _gift = null;
    });
    try {
      final c = await context.read<StaffApi>().lookupGiftCard(code);
      if (!mounted) return;
      setState(() => _gift = c);
      final bal = toDouble(c['balance']);
      if (c['status'] == 'ACTIVE' && bal < _remaining) {
        _amount.text = bal.toStringAsFixed(2);
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
    if (mounted) setState(() => _giftBusy = false);
  }

  @override
  void initState() {
    super.initState();
    final data = context.read<PosData>();
    final usable = data.paymentTypes.where((p) => !p.isSpecial).toList();
    // Gift cards are offered as a tender too (room charge stays on the web).
    _type = usable.where((p) => p.isCash).firstOrNull ?? usable.firstOrNull;
    if (widget.cart?.room?.canPostCharges == true) {
      _type =
          data.paymentTypes.where((p) => p.isRoomCharge).firstOrNull ?? _type;
    }
    if (!_isNew) _loadSummary();
    _customer = widget.cart?.customer;
    _loadLoyalty();
    WidgetsBinding.instance.addPostFrameCallback((_) => _resetAmount());
  }

  Future<void> _loadLoyalty() async {
    final api = context.read<StaffApi>();
    final settings = await api.loyaltySettings();
    int? pts;
    if (_customer != null) pts = await api.customerPoints(_customer!.phone);
    if (!mounted) return;
    setState(() {
      _loyalty = settings;
      _points = pts ?? _customer?.points ?? 0;
    });
  }

  Future<void> _changeCustomer() async {
    final c = await pickCustomer(context);
    if (c == null || !mounted) return;
    widget.cart?.setCustomer(c);
    setState(() {
      _customer = c;
      _redeem = 0;
      _points = c.points;
    });
    _loadLoyalty();
    _resetAmount();
  }

  /// Value of one point in the store currency.
  double get _pointValue {
    final d = context.read<PosData>();
    final v = _loyalty?.valuePerPoint ?? 0.01;
    return d.currency == '\$' ? v : v * d.usdToKhr;
  }

  double get _loyaltyDiscount => round2(_redeem * _pointValue);

  int get _maxRedeem {
    if (_pointValue <= 0) return 0;
    final byTotal = (_total / _pointValue).floor();
    return _points < byTotal ? _points : byTotal;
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
      return widget.cart!
          .totals(context.read<PosData>().serviceChargePct)
          .total;
    }
    final s = _summary;
    if (s == null) return 0;
    return round2((s.total - _discount).clamp(0, double.infinity).toDouble());
  }

  double get _paidSum => _paid.fold(0.0, (s, p) => s + p.amount);
  double get _remaining => round2((_total - _loyaltyDiscount - _paidSum)
      .clamp(0, double.infinity)
      .toDouble());

  void _resetAmount() {
    _amount.text = _remaining.toStringAsFixed(2);
    _received.clear();
    _receivedKhr.clear();
    _reference.clear();
    _gift = null;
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
      if (amount <= 0) {
        return showMessage(context, tr('Enter an amount'), error: true);
      }
      if (amount > _remaining + 0.001) amount = _remaining;
      if (type.isGiftCard) {
        final g = _gift;
        if (_reference.text.trim().isEmpty || g == null) {
          return showMessage(context, tr('Check the gift card first'),
              error: true);
        }
        if (g['status'] != 'ACTIVE') {
          return showMessage(context, 'This gift card is ${g['status']}',
              error: true);
        }
        if (amount > toDouble(g['balance']) + 0.001) {
          return showMessage(context,
              'Only ${money(data).format(toDouble(g['balance']))} left on this card',
              error: true);
        }
      }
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
      giftCardCode: type.isGiftCard ? _reference.text.trim() : null,
    );
    _paid.add(line);
    _gift = null;

    if (_remaining > 0.004) {
      _resetAmount();
      showMessage(context,
          '${money(data).format(amount)} taken by ${type.title}. ${money(data).format(_remaining)} left.');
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
        final r = await api.payNewOrder(cart, t, _paid, loyaltyPoints: _redeem);
        receipt = ReceiptData(
          storeName: data.storeName,
          storeAddress: data.storeAddress,
          storePhone: data.storePhone,
          tokenNo: r.tokenNo,
          invoiceNo: r.invoiceId?.toString(),
          tableTitle: cart.table?.title,
          diningLabel: cart.dining.label,
          cashier: session.name?.isNotEmpty == true
              ? session.name!
              : (session.username ?? ''),
          date: DateTime.now(),
          lines: [
            for (final l in cart.lines)
              ReceiptLine(
                  qty: l.quantity,
                  title: l.item.title,
                  detail: l.optionsLabel,
                  amount: l.lineTotal),
          ],
          subtotal: t.subtotal,
          tax: t.tax,
          serviceCharge: t.serviceCharge,
          discount: t.discount,
          total: t.total,
          payments: [
            if (_redeem > 0)
              ReceiptPayment('Points ($_redeem)', _loyaltyDiscount),
            for (final p in _paid) ReceiptPayment(p.title, p.amount),
          ],
          changeDue: change,
          changeDueKhr: data.currency == '\$' && change > 0
              ? (change * data.usdToKhr / 100).round() * 100.0
              : null,
        );
      } else {
        final s = _summary!;
        final invoiceNo = await api.payOrders(
            widget.orderIds!, s, _discount, _paid,
            loyaltyPoints: _redeem, customer: _customer);
        final first = s.orders.isNotEmpty ? s.orders.first : null;
        receipt = ReceiptData(
          storeName: data.storeName,
          storeAddress: data.storeAddress,
          storePhone: data.storePhone,
          tokenNo: s.orders.map((o) => o.tokenNo).join(', '),
          invoiceNo: invoiceNo?.toString(),
          tableTitle: first?.tableTitle,
          diningLabel: first?.deliveryType == 'dinein'
              ? tr('Dine-in')
              : (first?.deliveryType ?? ''),
          cashier: session.name?.isNotEmpty == true
              ? session.name!
              : (session.username ?? ''),
          date: DateTime.now(),
          lines: [
            for (final o in s.orders)
              for (final l in o.items.where((l) => l.status != 'cancelled'))
                ReceiptLine(
                  qty: l.quantity,
                  title: l.title,
                  detail: [
                    if (l.variant != null) l.variant!,
                    ...l.addons.map((a) => '+ $a')
                  ].join(', '),
                  amount: l.price * l.quantity,
                ),
          ],
          subtotal: s.subtotal,
          tax: s.tax,
          serviceCharge: s.serviceCharge,
          discount: _discount,
          total: _total,
          payments: [
            if (_redeem > 0)
              ReceiptPayment('Points ($_redeem)', _loyaltyDiscount),
            for (final p in _paid) ReceiptPayment(p.title, p.amount),
          ],
          changeDue: change,
          changeDueKhr: data.currency == '\$' && change > 0
              ? (change * data.usdToKhr / 100).round() * 100.0
              : null,
        );
      }
      if (!mounted) return;
      await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => ReceiptScreen(receipt: receipt)));
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      _paid.clear();
      _resetAmount();
      if (!mounted) return;
      if (e.code == 'REGISTER_CLOSED') {
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Register is closed')),
            content: Text(
                tr('Open a register (cash drawer) before taking payments.')),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(tr('Later'))),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(tr('Open register'))),
            ],
          ),
        );
        if (go == true && mounted) {
          await Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const RegisterScreen()));
        }
      } else {
        showMessage(context, e.message, error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editDiscount() async {
    final c = TextEditingController(
        text: _discount > 0 ? _discount.toStringAsFixed(2) : '');
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Discount amount')),
        content: TextField(
            controller: c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, 0.0),
              child: Text(tr('Remove'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, double.tryParse(c.text) ?? 0),
              child: Text(tr('Apply'))),
        ],
      ),
    );
    if (v != null) {
      setState(
          () => _discount = v.clamp(0, _summary?.subtotal ?? 0).toDouble());
      _resetAmount();
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<PosData>();
    final m = data.money;
    final types = data.paymentTypes
        .where((p) =>
            !p.isSpecial ||
            p.isGiftCard ||
            (p.isRoomCharge && widget.cart?.room?.canPostCharges == true))
        .toList();

    if (!_isNew && _summary == null) {
      return Scaffold(
        appBar: AppBar(title: Text('Bill · ${widget.label}')),
        body: _loadError != null
            ? ErrorView(
                message: _loadError!,
                onRetry: () {
                  setState(() => _loadError = null);
                  _loadSummary();
                })
            : const Center(child: CircularProgressIndicator()),
      );
    }

    final received = _receivedTotal(data);
    final change = received > _remaining ? received - _remaining : 0.0;

    return Scaffold(
      appBar:
          AppBar(title: Text(_isNew ? 'Payment' : 'Bill · ${widget.label}')),
      body: ListView(
          padding: EdgeInsets.fromLTRB(
              16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  if (!_isNew) ...[
                    for (final o in _summary!.orders)
                      for (final l
                          in o.items.where((l) => l.status != 'cancelled'))
                        _row(
                            '${l.quantity} × ${l.title}${l.variant != null ? ' (${l.variant})' : ''}',
                            m.format(l.price * l.quantity)),
                    const Divider(),
                    _row('Subtotal', m.format(_summary!.subtotal)),
                    if (_summary!.tax > 0) _row('Tax', m.format(_summary!.tax)),
                    if (_summary!.serviceCharge > 0)
                      _row('Service charge', m.format(_summary!.serviceCharge)),
                    InkWell(
                      onTap: _paid.isEmpty ? _editDiscount : null,
                      child: _row(tr('Discount'),
                          _discount > 0 ? '-${m.format(_discount)}' : tr('Add'),
                          accent: true),
                    ),
                    const Divider(),
                  ],
                  _row(tr('Total'), m.format(_total), big: true),
                  if (data.currency == '\$')
                    _row('Total in riel',
                        m.khr((_total * data.usdToKhr / 100).round() * 100)),
                  if (_redeem > 0)
                    _row('Points · $_redeem', '-${m.format(_loyaltyDiscount)}'),
                  for (final p in _paid)
                    _row('Paid · ${p.title}', '-${m.format(p.amount)}'),
                  if (_paid.isNotEmpty || _redeem > 0)
                    _row('Still due', m.format(_remaining), big: true),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            _loyaltyCard(m),
            const SizedBox(height: 16),
            Text(tr('Payment method'),
                style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final t in types)
                ChoiceChip(
                  label: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(t.title)),
                  avatar: AppIcon(
                      t.isCash
                          ? Icons.payments_outlined
                          : t.isGiftCard
                              ? Icons.card_giftcard
                              : Icons.credit_card,
                      size: 18),
                  selected: _type?.id == t.id,
                  onSelected: (_) => setState(() {
                    _type = t;
                    _resetAmount();
                  }),
                ),
            ]),
            if (types.isEmpty)
              Text(tr(
                  'No payment methods are active. Add one in Settings → Payment types.')),
            const SizedBox(height: 16),
            if (_type?.isCash == true) ...[
              TextField(
                controller: _received,
                onChanged: (_) => setState(() {}),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Cash received (${data.currency})',
                  helperText: tr('Leave empty for exact cash'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final v in _quickAmounts(_remaining))
                  ActionChip(
                    label: Text(m.format(v)),
                    onPressed: () =>
                        setState(() => _received.text = v.toStringAsFixed(2)),
                  ),
              ]),
              if (data.currency == '\$') ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _receivedKhr,
                  onChanged: (_) => setState(() {}),
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText:
                        'Riel received (rate ${data.usdToKhr.toStringAsFixed(0)})',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ],
              if (change > 0) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: Colors.green.shade50,
                      borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    const AppIcon(Icons.change_circle_outlined,
                        color: Colors.green),
                    const SizedBox(width: 8),
                    Text('Change: ${m.format(change)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 18)),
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
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    labelText: 'Amount (${data.currency})',
                    border: const OutlineInputBorder(),
                    helperText:
                        tr('Lower it to split the bill across methods')),
              ),
              const SizedBox(height: 12),
              if (_type!.isGiftCard) ...[
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _reference,
                      onSubmitted: (_) => _checkGift(),
                      onChanged: (_) => setState(() => _gift = null),
                      decoration: InputDecoration(
                          prefixIcon: AppIcon(Icons.qr_code_scanner),
                          labelText: tr('Gift card number'),
                          border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 56,
                    child: FilledButton.tonal(
                        onPressed: _giftBusy ? null : _checkGift,
                        child: Text(tr('Check'))),
                  ),
                ]),
                if (_gift != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                        _gift!['status'] == 'ACTIVE'
                            ? 'Balance ${m.format(toDouble(_gift!['balance']))}${_gift!['customer_name'] != null ? ' · ${_gift!['customer_name']}' : ''}'
                            : 'Card is ${_gift!['status']}',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: _gift!['status'] == 'ACTIVE'
                                ? const Color(0xFF059669)
                                : const Color(0xFFE11D48))),
                  ),
              ] else
                TextField(
                  controller: _reference,
                  decoration: InputDecoration(
                      labelText: tr('Reference / approval code (optional)'),
                      border: OutlineInputBorder()),
                ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(58)),
              onPressed: _busy || _type == null ? null : _charge,
              child: _busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          strokeWidth: 2.5, color: Colors.white))
                  : Text(
                      'Charge ${m.format(_type?.isCash == true ? (received > 0 && received < _remaining ? received : _remaining) : (double.tryParse(_amount.text) ?? _remaining))}'),
            ),
          ]),
    );
  }

  Widget _loyaltyCard(Money m) {
    final enabled = _loyalty?.enabled ?? false;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            AppIcon(_customer == null ? Icons.person_outline : Icons.person,
                color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _customer == null
                    ? 'Walk-in guest'
                    : '${_customer!.name.isEmpty ? _customer!.phone : _customer!.name} · $_points pts',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (_paid.isEmpty)
              TextButton(
                  onPressed: _changeCustomer,
                  child: Text(_customer == null ? 'Add customer' : 'Change')),
          ]),
          if (_customer != null && enabled) ...[
            if (_points < (_loyalty?.minRedeem ?? 0))
              Padding(
                padding: const EdgeInsets.only(top: 4, right: 8),
                child: Text(
                    'Needs ${_loyalty!.minRedeem} points to redeem. This bill earns about ${(_remainingBase() * (_loyalty?.pointsPerDollar ?? 1)).floor()} points.',
                    style:
                        TextStyle(color: Colors.grey.shade600, fontSize: 12)),
              )
            else if (_maxRedeem > 0 && _paid.isEmpty) ...[
              const SizedBox(height: 6),
              Text('Redeem points (1 pt = ${m.format(_pointValue)})',
                  style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
              Wrap(spacing: 6, children: [
                ChoiceChip(
                    label: Text(tr('None')),
                    selected: _redeem == 0,
                    onSelected: (_) => _setRedeem(0)),
                if (_maxRedeem >= (_loyalty?.minRedeem ?? 0) &&
                    (_loyalty?.minRedeem ?? 0) > 0 &&
                    (_loyalty?.minRedeem ?? 0) < _maxRedeem)
                  ChoiceChip(
                      label: Text('${_loyalty!.minRedeem} pts'),
                      selected: _redeem == _loyalty!.minRedeem,
                      onSelected: (_) => _setRedeem(_loyalty!.minRedeem)),
                ChoiceChip(
                    label: Text(
                        'Use max · $_maxRedeem pts (${m.format(round2(_maxRedeem * _pointValue))})'),
                    selected: _redeem == _maxRedeem,
                    onSelected: (_) => _setRedeem(_maxRedeem)),
              ]),
            ],
          ],
        ]),
      ),
    );
  }

  double _remainingBase() {
    final d = context.read<PosData>();
    return d.currency == '\$' ? _remaining : _remaining / d.usdToKhr;
  }

  void _setRedeem(int pts) {
    setState(() => _redeem = pts);
    _resetAmount();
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
      child: Row(
          children: [Expanded(child: Text(l, style: st)), Text(r, style: st)]),
    );
  }
}
