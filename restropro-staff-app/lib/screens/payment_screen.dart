import 'package:flutter/material.dart';
import '../widgets/loading.dart';
import '../widgets/print_helpers.dart';
import '../widgets/staff_pin.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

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
        label = null,
        shares = null;
  const PaymentScreen.openOrders(
      {super.key,
      required List<int> this.orderIds,
      required String this.label,
      this.shares})
      : cart = null;

  /// Equal-share split: pay one guest's share of the bill split [shares] ways.
  final int? shares;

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

  /// Same id for every try at paying this bill, so it is only billed once.
  final String _paymentId = const Uuid().v4();

  /// How change is given back; the device remembers the last choice.
  ChangeMode _changeMode = ChangeMode.mixed;

  Future<void> _loadChangeMode() async {
    final p = await SharedPreferences.getInstance();
    final m = ChangeMode.values
        .where((e) => e.name == p.getString('changeMode'))
        .firstOrNull;
    if (m != null && mounted) setState(() => _changeMode = m);
  }

  Future<void> _setChangeMode(ChangeMode m) async {
    setState(() => _changeMode = m);
    final p = await SharedPreferences.getInstance();
    await p.setString('changeMode', m.name);
  }

  /// [change] as it leaves the drawer. Only dollar stores mix in riel.
  ({double usd, double khr}) _changeOut(PosData data, double change) =>
      data.currency == '\$'
          ? splitChange(change, data.usdToKhr, _changeMode)
          : (usd: change, khr: 0);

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
    _field = _type?.isCash == true ? 'usd' : 'amount';
    if (!_isNew) _loadSummary();
    _customer = widget.cart?.customer;
    _loadLoyalty();
    _loadChangeMode();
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

  bool _shareApplied = false;
  double? _share;

  void _resetAmount() {
    _replace = true;
    _amount.text = _remaining.toStringAsFixed(2);
    _received.clear();
    _receivedKhr.clear();
    _reference.clear();
    _gift = null;
    final n = widget.shares;
    if (n != null && n > 1 && !_shareApplied && _summary != null) {
      _shareApplied = true;
      _share = round2(_total / n);
      final v = round2(_share! < _remaining ? _share! : _remaining);
      _amount.text = v.toStringAsFixed(2);
      _received.text = v.toStringAsFixed(2);
    }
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
          final out = _changeOut(data, change);
          changeUsd = out.usd;
          changeKhr = out.khr;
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

  Future<void> _submit(double change, {Map<String, dynamic>? payLater}) async {
    final data = context.read<PosData>();
    final session = context.read<Session>();
    final api = context.read<StaffApi>();
    setState(() => _busy = true);
    try {
      ReceiptData receipt;
      final given = _changeOut(data, change);
      if (_isNew) {
        final cart = widget.cart!;
        final t = cart.totals(data.serviceChargePct);
        final kot = kitchenLinesFor(cart);
        final r = await api.payNewOrder(cart, t, _paid,
            loyaltyPoints: _redeem, payLater: payLater);
        if (!r.offline && mounted) {
          printKitchenAndReport(context,
              tokenNo: r.tokenNo,
              typeLabel: cart.dining.label,
              tableTitle: cart.table?.title,
              kot: kot);
        }
        if (r.offline) {
          if (!mounted) return;
          showMessage(context,
              tr('No connection. Sale saved on this tablet and will be sent automatically. Print the receipt from Orders later.'),
              error: true);
          Navigator.of(context).pop(true);
          return;
        }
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
            if (payLater != null)
              ReceiptPayment(
                  'Pay later${payLater['dueDate'] != null ? ' (due ${payLater['dueDate']})' : ''}',
                  _remaining),
          ],
          changeDue: given.usd,
          changeDueKhr: given.khr > 0 ? given.khr : null,
        );
      } else {
        final s = _summary!;
        dynamic invoiceNo;
        while (true) {
          try {
            invoiceNo = await api.payOrders(
                widget.orderIds!, s, _discount, _paid,
                paymentId: _paymentId,
                loyaltyPoints: _redeem,
                customer: _customer,
                payLater: payLater);
            break;
          } on ApiException catch (e) {
            if (!e.isUncertain) rethrow;
            if (!mounted) return;
            // The payment may already be saved. Only the very same payment can
            // be sent again from here, never a changed one.
            if (await _askCheckAgain() != true) {
              if (mounted) Navigator.of(context).pop(false);
              return;
            }
            if (!mounted) return;
          }
        }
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
            if (payLater != null)
              ReceiptPayment(
                  'Pay later${payLater['dueDate'] != null ? ' (due ${payLater['dueDate']})' : ''}',
                  _remaining),
          ],
          changeDue: given.usd,
          changeDueKhr: given.khr > 0 ? given.khr : null,
        );
      }
      if (!mounted) return;
      await Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => ReceiptScreen(receipt: receipt)));
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (e.code == 'ORDER_ALREADY_PAID' && mounted) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Already paid')),
            content:
                Text('${e.message}\n\n${tr('Do not take the money again.')}'),
            actions: [
              FilledButton(
                  onPressed: () => Navigator.pop(ctx), child: Text(tr('OK'))),
            ],
          ),
        );
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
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

  /// The reply to a payment never came: it may or may not be saved.
  Future<bool?> _askCheckAgain() => showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: Text(tr('Payment not confirmed')),
            content: Text(tr(
                'The server did not answer, so this bill may already be paid. Do not take the money again. Check the Wi-Fi, then tap Check again. It will never charge twice.')),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(tr('Close'))),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(tr('Check again'))),
            ],
          ),
        ),
      );

  /// Hotel room of a room-service bill (Charge to Room needs one).
  String? get _roomNumber => _isNew
      ? widget.cart?.room?.roomNumber
      : _summary?.orders
          .map((o) => o.roomNumber)
          .whereType<String>()
          .firstOrNull;

  /// The customer the bill belongs to: picked here, or saved on the order.
  String? get _billPhone =>
      _customer?.phone ??
      _summary?.orders
          .map((o) => o.customerPhone)
          .whereType<String>()
          .firstOrNull;

  /// Pay Later: put what is still owed on the customer's account.
  Future<void> _payLater() async {
    final data = context.read<PosData>();
    final m = data.money;
    if (_billPhone == null) {
      await _changeCustomer();
      if (_billPhone == null || !mounted) return;
    }
    final phone = _billPhone!;
    ({double outstanding, double? limit})? credit;
    try {
      credit = await context.read<StaffApi>().customerCredit(phone);
    } on ApiException catch (_) {}
    if (!mounted) return;
    final owed = _remaining;
    final available = credit?.limit == null
        ? null
        : (credit!.limit! - credit.outstanding).clamp(0, double.infinity);
    final tooMuch = available != null && owed > available + 0.004;
    int? days;
    final note = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 16, 20, 20 + MediaQuery.viewInsetsOf(ctx).bottom),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('Pay later'),
                    style: const TextStyle(
                        fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(
                    '${_customer?.displayName ?? _summary?.orders.first.customerName ?? phone} · ${tr('goes on their account')}',
                    style: const TextStyle(color: _slate)),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                      color: _soft, borderRadius: BorderRadius.circular(14)),
                  child: Column(children: [
                    _line(tr('Owed on this bill'), m.format(owed), bold: true),
                    if (credit != null)
                      _line(tr('Already owes'), m.format(credit.outstanding)),
                    if (available != null)
                      _line(tr('Credit available'), m.format(available),
                          color: tooMuch ? const Color(0xFFDC2626) : null),
                  ]),
                ),
                if (tooMuch)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                        tr(
                            'This is more than their credit limit allows. Take part of it now first.'),
                        style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontWeight: FontWeight.w600)),
                  ),
                const SizedBox(height: 14),
                _label(tr('Due')),
                Wrap(spacing: 8, children: [
                  for (final d in const [null, 7, 14, 30])
                    ChoiceChip(
                      label:
                          Text(d == null ? tr('No date') : '$d ${tr('days')}'),
                      selected: days == d,
                      onSelected: (_) => setS(() => days = d),
                    ),
                ]),
                const SizedBox(height: 12),
                TextField(
                  controller: note,
                  decoration: InputDecoration(
                      hintText: tr('Note (optional)'),
                      filled: true,
                      fillColor: _soft,
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none)),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 54,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFD97706),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14))),
                    onPressed: tooMuch ? null : () => Navigator.pop(ctx, true),
                    child: Text('${tr('Put on account')} · ${m.format(owed)}',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                ),
              ]),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    String? due;
    if (days != null) {
      final d = DateTime.now().add(Duration(days: days!));
      due =
          '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }
    await _submit(0, payLater: {
      'dueDate': due,
      if (note.text.trim().isNotEmpty) 'note': note.text.trim(),
    });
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
    if (v != null && mounted) {
      final sub = _summary?.subtotal ?? 0;
      final pct = sub > 0 ? v / sub * 100 : 0;
      if (pct >= bigDiscountPct &&
          !await managerApproves(context,
              '${tr('A discount of')} ${pct.round()}% ${tr('needs a manager PIN.')}')) {
        return;
      }
      setState(
          () => _discount = v.clamp(0, _summary?.subtotal ?? 0).toDouble());
      _resetAmount();
    }
  }

  // ---------- On-screen numpad (no phone keyboard) ----------

  /// Which amount the numpad types into: cash USD, cash KHR, or the amount
  /// for a non-cash method.
  String _field = 'usd';
  bool _showItems = false;
  // Card / QR: the keypad only opens when the cashier wants to split.
  bool _editAmount = false;

  /// The first key after a reset replaces the pre-filled amount.
  bool _replace = true;

  TextEditingController get _activeCtrl => switch (_field) {
        'khr' => _receivedKhr,
        'amount' => _amount,
        _ => _received,
      };

  void _key(String k) {
    final c = _activeCtrl;
    var t = c.text;
    final whole = _field == 'khr';
    if (_replace && k != 'back') t = '';
    _replace = false;
    switch (k) {
      case 'back':
        if (t.isNotEmpty) t = t.substring(0, t.length - 1);
      case 'clear':
        t = '';
      case '.':
        if (whole || t.contains('.')) return;
        t = t.isEmpty ? '0.' : '$t.';
      default:
        final dot = t.indexOf('.');
        if (dot >= 0 && t.length - dot - 1 + k.length > 2) return;
        if (t == '0') t = '';
        t = '$t$k';
        if (t.length > 12) return;
    }
    setState(() => c.text = t);
  }

  void _exact() {
    final data = context.read<PosData>();
    setState(() {
      if (_type?.isCash == true) {
        _receivedKhr.clear();
        if (_field == 'khr' && data.currency == '\$') {
          _receivedKhr.text =
              ((_remaining * data.usdToKhr / 100).ceil() * 100).toString();
          _received.clear();
        } else {
          _received.text = _remaining.toStringAsFixed(2);
        }
      } else {
        _amount.text = _remaining.toStringAsFixed(2);
      }
    });
  }

  /// Quick notes add to what is already tendered (tap $20 twice = $40).
  void _addNote(num v) {
    final c = _activeCtrl;
    final cur = double.tryParse(c.text) ?? 0;
    final next = cur + v;
    setState(() => c.text = _field == 'khr'
        ? next.toStringAsFixed(0)
        : (next == next.roundToDouble()
            ? next.toStringAsFixed(0)
            : next.toStringAsFixed(2)));
  }

  // ---------- Pieces ----------

  static const _green = Color(0xFF44A13D);
  static const _greenDark = Color(0xFF2E7D32);
  static const _soft = Color(0xFFF1F5F9);
  static const _slate = Color(0xFF64748B);
  static const _ink = Color(0xFF0F172A);

  Widget _label(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(t.toUpperCase(),
            style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: _slate)),
      );

  IconData _typeIcon(PaymentType t) => t.isCash
      ? Icons.payments_outlined
      : t.isGiftCard
          ? Icons.card_giftcard
          : t.isRoomCharge
              ? Icons.hotel
              : t.title.toLowerCase().contains('qr') ||
                      t.title.toLowerCase().contains('aba')
                  ? Icons.qr_code_2
                  : Icons.credit_card;

  Widget _methodTile(PaymentType t) {
    final on = _type?.id == t.id;
    final tile = Material(
      color: on ? const Color(0xFFDCF2D8) : _soft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _paid.isNotEmpty && on
            ? null
            : () => setState(() {
                  _type = t;
                  _field = t.isCash ? 'usd' : 'amount';
                  _editAmount = false;
                  _resetAmount();
                }),
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: [
            Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  color: on ? _green : Colors.white,
                  borderRadius: BorderRadius.circular(9)),
              child: AppIcon(_typeIcon(t),
                  size: 19, color: on ? Colors.white : _slate),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(t.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.15,
                      fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                      color: on ? _greenDark : _ink)),
            ),
          ]),
        ),
      ),
    );
    return tile;
  }

  Widget _totalBlock(PosData data) {
    final m = data.money;
    final usd = data.currency == '\$';
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration:
          BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            (_paid.isNotEmpty || _redeem > 0)
                ? tr('Still due')
                : tr('Payable total due'),
            style: const TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700, color: _slate)),
        const SizedBox(height: 2),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: FittedBox(
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text(m.format(_remaining),
                  style: const TextStyle(
                      fontSize: 40,
                      fontWeight: FontWeight.w900,
                      height: 1.1,
                      color: _ink)),
            ),
          ),
          if (usd)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                  '≈ ${m.khr((_remaining * data.usdToKhr / 100).round() * 100)}',
                  style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: _slate)),
            ),
        ]),
        if (_redeem > 0 || _paid.isNotEmpty) ...[
          const SizedBox(height: 6),
          if (_redeem > 0)
            _line(
                '${tr('Points')} · $_redeem', '-${m.format(_loyaltyDiscount)}'),
          for (final p in _paid)
            _line('${tr('Paid')} · ${p.title}', '-${m.format(p.amount)}'),
        ],
      ]),
    );
  }

  Widget _line(String l, String r,
          {bool bold = false, Color? color, VoidCallback? onTap}) =>
      InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(
                child: Text(l,
                    style: TextStyle(
                        fontSize: bold ? 16 : 14,
                        fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                        color: color ?? (bold ? _ink : _slate)))),
            Text(r,
                style: TextStyle(
                    fontSize: bold ? 16 : 14,
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                    color: color ?? _ink)),
          ]),
        ),
      );

  /// Order summary: items, then subtotal / tax / service / discount / total.
  Widget _summaryBlock(PosData data, {required bool collapsible}) {
    final m = data.money;
    final lines = <(int, String, String, double)>[];
    double subtotal, tax, service, discount;
    if (_isNew) {
      final cart = widget.cart!;
      final t = cart.totals(data.serviceChargePct);
      for (final l in cart.lines) {
        lines.add((l.quantity, l.item.title, l.optionsLabel, l.lineTotal));
      }
      subtotal = t.subtotal;
      tax = t.tax;
      service = t.serviceCharge;
      discount = t.discount;
    } else {
      final sm = _summary!;
      for (final o in sm.orders) {
        for (final l in o.items.where((l) => l.status != 'cancelled')) {
          lines.add((
            l.quantity,
            l.title,
            [if (l.variant != null) l.variant!, ...l.addons.map((a) => '+ $a')]
                .join(', '),
            l.price * l.quantity
          ));
        }
      }
      subtotal = sm.subtotal;
      tax = sm.tax;
      service = sm.serviceCharge;
      discount = _discount;
    }
    final count = lines.fold<int>(0, (a, l) => a + l.$1);
    final open = !collapsible || _showItems;
    if (!open) {
      // Phone / portrait: one slim row. The big total above already says
      // what is due, so details open only on tap.
      return Row(children: [
        Expanded(
          child: Material(
            color: _soft,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => setState(() => _showItems = true),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  const AppIcon(Icons.receipt_long, size: 18, color: _slate),
                  const SizedBox(width: 8),
                  Text('$count ${tr('items')}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, color: _ink)),
                  if ((tax > 0 || service > 0) &&
                      MediaQuery.sizeOf(context).width >= 500)
                    Flexible(
                      child: Text(' · ${tr('incl. tax & service')}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: _slate)),
                    ),
                  const Spacer(),
                  Text(tr('Details'),
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: _slate)),
                  const AppIcon(Icons.expand_more, size: 20, color: _slate),
                ]),
              ),
            ),
          ),
        ),
        if (!_isNew && _paid.isEmpty) ...[
          const SizedBox(width: 8),
          Material(
            color: const Color(0xFFDCF2D8),
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _editDiscount,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Text(
                    discount > 0
                        ? '${tr('Discount')} -${m.format(discount)}'
                        : '+ ${tr('Discount')}',
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: _greenDark)),
              ),
            ),
          ),
        ],
      ]);
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      decoration:
          BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(14)),
      child: Column(children: [
        InkWell(
          onTap: collapsible
              ? () => setState(() => _showItems = !_showItems)
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              Text(tr('Order summary').toUpperCase(),
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: _slate)),
              const Spacer(),
              Text('$count ${tr('items')}',
                  style: const TextStyle(fontSize: 13, color: _slate)),
              if (collapsible) ...[
                const SizedBox(width: 4),
                AppIcon(open ? Icons.expand_less : Icons.expand_more,
                    size: 20, color: _slate),
              ],
            ]),
          ),
        ),
        if (open)
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child:
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                  width: 30,
                  child: Text('${l.$1}×',
                      style: const TextStyle(color: _slate, fontSize: 14)),
                ),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.$2,
                            style: const TextStyle(
                                fontSize: 14, fontWeight: FontWeight.w600)),
                        if (l.$3.isNotEmpty)
                          Text(l.$3,
                              style:
                                  const TextStyle(fontSize: 12, color: _slate)),
                      ]),
                ),
                Text(m.format(l.$4),
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600)),
              ]),
            ),
        const SizedBox(height: 4),
        _line(tr('Subtotal'), m.format(subtotal)),
        if (tax > 0) _line(tr('Tax'), m.format(tax)),
        if (service > 0) _line(tr('Service charge'), m.format(service)),
        if (!_isNew)
          _line(tr('Discount'),
              discount > 0 ? '-${m.format(discount)}' : '+ ${tr('Add')}',
              color: _greenDark, onTap: _paid.isEmpty ? _editDiscount : null)
        else if (discount > 0)
          _line(tr('Discount'), '-${m.format(discount)}', color: _greenDark),
        _line(tr('Total'), m.format(_total), bold: true),
      ]),
    );
  }

  Widget _customerRow(Money m) {
    final enabled = _loyalty?.enabled ?? false;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration:
          BoxDecoration(color: _soft, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          AppIcon(_customer == null ? Icons.person_outline : Icons.person,
              size: 22, color: _green),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _customer == null
                  ? tr('Walk-in guest')
                  : '${_customer!.name.isEmpty ? _customer!.phone : _customer!.name} · $_points pts',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          if (_paid.isEmpty)
            TextButton(
                onPressed: _changeCustomer,
                child: Text(
                    _customer == null ? tr('Add customer') : tr('Change'))),
        ]),
        if (_customer != null &&
            enabled &&
            _maxRedeem > 0 &&
            _paid.isEmpty &&
            _points >= (_loyalty?.minRedeem ?? 0))
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              ChoiceChip(
                  label: Text(tr('No points')),
                  selected: _redeem == 0,
                  onSelected: (_) => _setRedeem(0)),
              ChoiceChip(
                  label: Text(
                      '${tr('Use')} $_maxRedeem pts (${m.format(round2(_maxRedeem * _pointValue))})'),
                  selected: _redeem == _maxRedeem,
                  onSelected: (_) => _setRedeem(_maxRedeem)),
            ]),
          ),
      ]),
    );
  }

  Widget _tenderCard(String key, String title, String value, String sub,
      {required Widget badge}) {
    final on = _field == key;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() {
          _field = key;
          _replace = true;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: on ? const Color(0xFFDCF2D8) : _soft,
            borderRadius: BorderRadius.circular(14),
          ),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              badge,
              const SizedBox(width: 8),
              Text(title,
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: on ? _greenDark : _slate)),
            ]),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w900,
                      color: on ? _ink : const Color(0xFF94A3B8))),
            ),
            Text(sub, style: const TextStyle(fontSize: 12, color: _slate)),
          ]),
        ),
      ),
    );
  }

  Widget _badge(String t, Color c) => Container(
        width: 22,
        height: 22,
        alignment: Alignment.center,
        decoration:
            BoxDecoration(color: c, borderRadius: BorderRadius.circular(6)),
        child: Text(t,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w900)),
      );

  Widget _numpad({double keyHeight = 60}) {
    Widget key(String label,
            {String? value, Color? bg, Color? fg, Widget? child}) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Material(
              color: bg ?? _soft,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => value == 'exact' ? _exact() : _key(value ?? label),
                child: SizedBox(
                  height: keyHeight,
                  child: Center(
                    child: child ??
                        Text(label,
                            style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w600,
                                color: fg ?? _ink)),
                  ),
                ),
              ),
            ),
          ),
        );
    final khr = _field == 'khr';
    return Column(children: [
      Row(children: [
        key('1'),
        key('2'),
        key('3'),
        key('',
            value: 'back',
            child: const AppIcon(Icons.backspace_outlined, color: _slate)),
      ]),
      Row(children: [
        key('4'),
        key('5'),
        key('6'),
        key(tr('Clear'),
            value: 'clear',
            bg: const Color(0xFFFEF2F2),
            child: Text(tr('Clear'),
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFDC2626)))),
      ]),
      Row(children: [
        key('7'),
        key('8'),
        key('9'),
        key('',
            value: 'exact',
            bg: const Color(0xFFDCF2D8),
            child: Text(tr('Exact'),
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: _greenDark))),
      ]),
      Row(children: [
        khr ? key('000', value: '000') : key('.', value: '.'),
        key('0'),
        key('00'),
        const Expanded(child: SizedBox()),
      ]),
    ]);
  }

  Widget _tender(PosData data, Money m, {double keyHeight = 60}) {
    final type = _type;
    if (type == null) return const SizedBox.shrink();
    final usdStore = data.currency == '\$';
    final notes = _field == 'khr'
        ? const [1000, 5000, 10000, 20000, 50000, 100000]
        : (usdStore
            ? const [1, 5, 10, 20, 50, 100]
            : const [1000, 5000, 10000, 20000, 50000, 100000]);
    String fmt(num v) =>
        _field == 'khr' || !usdStore ? m.khr(v) : '\$${v.toStringAsFixed(0)}';

    if (type.isCash) {
      final usd = double.tryParse(_received.text) ?? 0;
      final riel = double.tryParse(_receivedKhr.text) ?? 0;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _label(tr('Cash received')),
        Row(children: [
          _tenderCard(
              'usd',
              usdStore ? 'USD' : data.currency,
              m.format(usd),
              usdStore
                  ? '≈ ${m.khr((usd * data.usdToKhr / 100).round() * 100)}'
                  : '',
              badge: _badge(usdStore ? '\$' : '៛', const Color(0xFF0EA5E9))),
          if (usdStore) ...[
            const SizedBox(width: 10),
            _tenderCard('khr', 'KHR', m.khr(riel),
                '≈ ${m.format(riel / data.usdToKhr)}',
                badge: _badge('៛', const Color(0xFF94A3B8))),
          ],
        ]),
        const SizedBox(height: 10),
        Row(children: [
          for (final n in notes)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _addNote(n),
                    child: Container(
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          color: _soft),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(fmt(n),
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700, fontSize: 15)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 6),
        _numpad(keyHeight: keyHeight),
      ]);
    }

    // Card / QR / gift card: amount (for split bills) + reference.
    final amt = double.tryParse(_amount.text) ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _label(tr('Amount to charge')),
      Row(children: [
        _tenderCard(
            'amount',
            type.title,
            m.format(amt),
            amt + 0.001 < _remaining
                ? '${tr('Split')} · ${m.format(_remaining - amt)} ${tr('left after this')}'
                : tr('Full amount'),
            badge: AppIcon(_typeIcon(type), size: 20, color: _green)),
      ]),
      const SizedBox(height: 10),
      if (type.isGiftCard) ...[
        Row(children: [
          Expanded(
            child: TextField(
              controller: _reference,
              onSubmitted: (_) => _checkGift(),
              onChanged: (_) => setState(() => _gift = null),
              decoration: InputDecoration(
                  prefixIcon: const AppIcon(Icons.qr_code_scanner),
                  hintText: tr('Gift card number'),
                  filled: true,
                  fillColor: _soft,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none)),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 52,
            child: FilledButton.tonal(
                onPressed: _giftBusy ? null : _checkGift,
                child: Text(tr('Check'))),
          ),
        ]),
        if (_gift != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text(
                _gift!['status'] == 'ACTIVE'
                    ? '${tr('Balance')} ${m.format(toDouble(_gift!['balance']))}${_gift!['customer_name'] != null ? ' · ${_gift!['customer_name']}' : ''}'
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
              hintText: tr('Reference / approval code (optional)'),
              filled: true,
              fillColor: _soft,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none)),
        ),
      const SizedBox(height: 8),
      if (_editAmount)
        _numpad(keyHeight: keyHeight)
      else
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() {
              _editAmount = true;
              _field = 'amount';
              _replace = true;
            }),
            icon: const AppIcon(Icons.call_split, size: 18, color: _greenDark),
            label: Text(tr('Split or change amount'),
                style: const TextStyle(
                    fontWeight: FontWeight.w700, color: _greenDark)),
          ),
        ),
    ]);
  }

  Widget _footer(PosData data, Money m, double received, double change) {
    final usdStore = data.currency == '\$';
    final cash = _type?.isCash == true;
    final out = _changeOut(data, change);
    final changeText = m.change(out.usd, out.khr);
    final chargeAmount = cash
        ? (received > 0 && received < _remaining ? received : _remaining)
        : (double.tryParse(_amount.text) ?? _remaining);
    final last = !cash
        ? chargeAmount + 0.004 >= _remaining
        : received <= 0 || received + 0.004 >= _remaining;
    Widget stat(String label, String big, String? small, {Color? color}) =>
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 72),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            decoration: BoxDecoration(
                color: _soft, borderRadius: BorderRadius.circular(12)),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label.toUpperCase(),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: _slate)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(big,
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            color: color ?? _ink)),
                  ),
                  if (small != null)
                    Text(small,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: _slate)),
                ]),
          ),
        );
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final payLaterBtn = SizedBox(
      height: 58,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: const Color(0xFFB45309),
          backgroundColor: const Color(0xFFFFF7ED),
          side: BorderSide.none,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: _busy || _remaining <= 0.004 ? null : _payLater,
        icon: const AppIcon(Icons.schedule, size: 20, color: Color(0xFFB45309)),
        label: Text(tr('Pay later'),
            style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
    );
    final button = SizedBox(
      height: 58,
      width: double.infinity,
      child: FilledButton(
        style: FilledButton.styleFrom(
            backgroundColor: _green,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14))),
        onPressed: _busy || _type == null ? null : _charge,
        child: _busy
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                    strokeWidth: 2.5, color: Colors.white))
            : Row(children: [
                const AppIcon(Icons.receipt_long,
                    color: Colors.white, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                      last
                          ? (MediaQuery.sizeOf(context).width < 500
                              ? tr('Settle')
                              : tr('Settle & print receipt'))
                          : tr('Take part payment'),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w800)),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                      color: const Color(0x33000000),
                      borderRadius: BorderRadius.circular(10)),
                  child: Text(m.format(chargeAmount),
                      style: const TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w900)),
                ),
              ]),
      ),
    );
    // Give the change in dollars, riel, or whole dollars plus riel.
    final pickMode = cash && usdStore && change > 0.004;
    final modes = [
      for (final (mode, label) in const [
        (ChangeMode.mixed, '\$ + ៛'),
        (ChangeMode.riel, '៛'),
        (ChangeMode.dollars, '\$'),
      ])
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Material(
              color: wide
                  ? (_changeMode == mode ? const Color(0xFFDCF2D8) : _soft)
                  : (_changeMode == mode ? Colors.white : Colors.transparent),
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => _setChangeMode(mode),
                child: SizedBox(
                  height: 44,
                  child: Center(
                    child: Text(label,
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: _changeMode == mode ? _greenDark : _slate)),
                  ),
                ),
              ),
            ),
          ),
        ),
    ];
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(
          12, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (wide && pickMode) ...[
          Row(children: [
            Text(tr('Give change in'),
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w700, color: _slate)),
            const SizedBox(width: 8),
            ...modes,
          ]),
          const SizedBox(height: 8),
        ],
        wide
            ? IntrinsicHeight(
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                    if (cash) ...[
                      stat(tr('Change due'),
                          changeText.isEmpty ? '—' : changeText, null,
                          color: changeText.isEmpty ? null : _greenDark),
                      const SizedBox(width: 8),
                    ] else
                      const Spacer(),
                    Center(child: payLaterBtn),
                    const SizedBox(width: 8),
                    Expanded(flex: 2, child: Center(child: button)),
                  ]))
            : Column(mainAxisSize: MainAxisSize.min, children: [
                // The cash cards above already show what was received, so the
                // footer only adds the change to give back.
                if (cash && changeText.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                    decoration: BoxDecoration(
                        color: const Color(0xFFDCF2D8),
                        borderRadius: BorderRadius.circular(12)),
                    // One bar, so the keypad above keeps its last row.
                    child: Row(children: [
                      Expanded(
                        flex: 5,
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(tr('Change due'),
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: _greenDark)),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(changeText,
                                    style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w900,
                                        color: _greenDark)),
                              ),
                            ]),
                      ),
                      if (pickMode)
                        Expanded(flex: 6, child: Row(children: modes)),
                    ]),
                  ),
                  const SizedBox(height: 8),
                ],
                Row(children: [
                  payLaterBtn,
                  const SizedBox(width: 8),
                  Expanded(child: button),
                ]),
              ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<PosData>();
    final m = data.money;
    final types = data.paymentTypes
        .where((p) =>
            !p.isSpecial ||
            p.isGiftCard ||
            (p.isRoomCharge &&
                (widget.cart?.room?.canPostCharges == true ||
                    _roomNumber != null)))
        .toList();
    final subtitle = _isNew
        ? [
            widget.cart!.dining.label,
            if (widget.cart!.table != null) widget.cart!.table!.title
          ].join(' · ')
        : [
            widget.label ?? '',
            if (_share != null)
              '${tr('1 share of')} ${widget.shares} · ${context.read<PosData>().money.format(_share!)}',
          ].where((x) => x.isNotEmpty).join(' · ');

    final appBar = AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      titleSpacing: 0,
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr('Settle payment'),
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        if (subtitle.isNotEmpty)
          Text(subtitle, style: const TextStyle(fontSize: 13, color: _slate)),
      ]),
      actions: [
        if (data.currency == '\$')
          Container(
            margin: const EdgeInsets.only(right: 12),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
                color: _soft, borderRadius: BorderRadius.circular(10)),
            child: Text('\$1 = ${m.khr(data.usdToKhr)}',
                style:
                    const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          ),
      ],
    );

    if (!_isNew && _summary == null) {
      return Scaffold(
        appBar: appBar,
        body: _loadError != null
            ? ErrorView(
                message: _loadError!,
                onRetry: () {
                  setState(() => _loadError = null);
                  _loadSummary();
                })
            : const SkeletonDetail(),
      );
    }

    final received = _receivedTotal(data);
    final change = received > _remaining ? received - _remaining : 0.0;
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final methods = types.isEmpty
        ? Text(tr(
            'No payment methods are active. Add one in Settings → Payment types.'))
        : wide
            ? GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 4.2,
                children: [for (final t in types) _methodTile(t)],
              )
            : LayoutBuilder(builder: (context, box) {
                // Every method visible at once: 2 per row on phones, 3 on
                // tablets in portrait. No sideways scrolling.
                final cols = box.maxWidth < 520 ? 2 : 3;
                return GridView.count(
                  crossAxisCount: cols,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: (box.maxWidth - 8 * (cols - 1)) / cols / 52,
                  children: [for (final t in types) _methodTile(t)],
                );
              });

    final body = wide
        ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              flex: 5,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 16),
                children: [
                  _totalBlock(data),
                  const SizedBox(height: 16),
                  _label(tr('Select payment method')),
                  methods,
                  const SizedBox(height: 16),
                  _customerRow(m),
                  const SizedBox(height: 12),
                  _summaryBlock(data, collapsible: false),
                ],
              ),
            ),
            Expanded(
              flex: 6,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(8, 12, 16, 16),
                children: [_tender(data, m, keyHeight: 72)],
              ),
            ),
          ])
        : ListView(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            children: [
              _totalBlock(data),
              const SizedBox(height: 8),
              _summaryBlock(data, collapsible: true),
              const SizedBox(height: 14),
              _label(tr('Payment method')),
              methods,
              const SizedBox(height: 14),
              _tender(data, m,
                  keyHeight: MediaQuery.sizeOf(context).height < 900
                      ? 48
                      : MediaQuery.sizeOf(context).height > 1000
                          ? 68
                          : 58),
              const SizedBox(height: 14),
              _customerRow(m),
            ],
          );

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: appBar,
      body: body,
      bottomNavigationBar: _footer(data, m, received, change),
    );
  }

  void _setRedeem(int pts) {
    setState(() => _redeem = pts);
    _resetAmount();
  }
}
