import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import 'app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../models/cart.dart';
import '../screens/register_screen.dart' show askManagerPin;
import '../state/cart.dart';
import '../state/pos_data.dart';
import 'common.dart';

const _reasons = {
  'comp': [
    'QUALITY',
    'LONG_WAIT',
    'MANAGER_COMP',
    'STAFF_MEAL',
    'VIP_GUEST',
    'BIRTHDAY',
    'OTHER'
  ],
  'discount': [
    'QUALITY',
    'LONG_WAIT',
    'LOYAL_GUEST',
    'STAFF_DISCOUNT',
    'PRICE_MATCH',
    'OTHER'
  ],
};

const reasonLabels = {
  'WRONG_ITEM': 'Wrong item',
  'CUSTOMER_CHANGED_MIND': 'Guest changed mind',
  'KITCHEN_ERROR': 'Kitchen error',
  'LONG_WAIT': 'Long wait',
  'QUALITY': 'Quality issue',
  'DUPLICATE': 'Entered twice',
  'MANAGER_COMP': 'Manager comp',
  'STAFF_MEAL': 'Staff meal',
  'VIP_GUEST': 'VIP guest',
  'BIRTHDAY': 'Birthday',
  'LOYAL_GUEST': 'Regular guest',
  'STAFF_DISCOUNT': 'Staff discount',
  'PRICE_MATCH': 'Price match',
  'OTHER': 'Other',
};

/// Comp or discount one unsent ticket line, like the web POSLineAdjustDrawer.
Future<void> showLineAdjustSheet(
    BuildContext context, Cart cart, CartLine line) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _LineAdjust(cart: cart, line: line),
  );
}

class _LineAdjust extends StatefulWidget {
  const _LineAdjust({required this.cart, required this.line});
  final Cart cart;
  final CartLine line;
  @override
  State<_LineAdjust> createState() => _LineAdjustState();
}

class _LineAdjustState extends State<_LineAdjust> {
  String _action = 'comp';
  bool _percent = true;
  final _value = TextEditingController(text: '10');
  final _note = TextEditingController();
  String? _reason;
  bool _busy = false;

  CartLine get l => widget.line;
  double get _base => l.basePrice;
  double get _preview {
    if (_action == 'comp') return 0;
    final v = double.tryParse(_value.text) ?? 0;
    return _percent
        ? (_base * (1 - v.clamp(0, 100) / 100)).clamp(0, _base)
        : (_base - v).clamp(0, _base);
  }

  Future<void> _submit({String? pin}) async {
    if (_reason == null) return showMessage(context, tr('Choose a reason'));
    if (_reason == 'OTHER' && _note.text.trim().isEmpty) {
      return showMessage(context, "Add a note for 'Other'");
    }
    setState(() => _busy = true);
    final api = context.read<StaffApi>();
    final unit = round2(_preview);
    try {
      final r = await api.authorizeLineAdjustment(
        action: _action,
        reasonCode: _reason!,
        note: _note.text.trim(),
        itemId: l.item.id,
        itemTitle: l.item.title,
        quantity: l.quantity,
        amount: round2((_base - unit) * l.quantity),
        discountType:
            _action == 'discount' ? (_percent ? 'percent' : 'amount') : null,
        discountValue:
            _action == 'discount' ? (double.tryParse(_value.text) ?? 0) : null,
        managerPin: pin,
      );
      widget.cart.setAdjust(
          l,
          {
            'type': _action,
            'approval': r['token'],
            'original_price': _base,
            'reason_code': _reason,
            'discount_type': _action == 'discount'
                ? (_percent ? 'percent' : 'amount')
                : null,
            'discount_value': _action == 'discount'
                ? (double.tryParse(_value.text) ?? 0)
                : null,
          },
          unit);
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'MANAGER_PIN_REQUIRED' || e.code == 'INVALID_MANAGER_PIN') {
        setState(() => _busy = false);
        final p = await askManagerPin(
            context,
            e.code == 'INVALID_MANAGER_PIN'
                ? 'That PIN didn\'t work. Try again.'
                : 'A manager needs to approve this.');
        if (p != null && mounted) return _submit(pin: p);
        return;
      }
      showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final money = context.read<PosData>().money;
    final color =
        _action == 'comp' ? const Color(0xFF7C3AED) : const Color(0xFFF59E0B);
    Widget seg(String label, IconData icon, bool sel, VoidCallback onTap,
            Color c) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Material(
              color: sel ? c : Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: sel ? c : const Color(0xFFE2E8F0))),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: SizedBox(
                  height: 52,
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppIcon(icon,
                            size: 18,
                            color:
                                sel ? Colors.white : const Color(0xFF475569)),
                        Text(label,
                            style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: sel
                                    ? Colors.white
                                    : const Color(0xFF334155))),
                      ]),
                ),
              ),
            ),
          ),
        );

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(l.item.title,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          Text('${l.quantity} × ${money.format(_base)}',
              style: const TextStyle(color: Color(0xFF64748B))),
          const SizedBox(height: 14),
          Row(children: [
            seg(
                'Comp',
                Icons.card_giftcard,
                _action == 'comp',
                () => setState(() {
                      _action = 'comp';
                      _reason = null;
                    }),
                const Color(0xFF7C3AED)),
            seg(
                tr('Discount'),
                Icons.percent,
                _action == 'discount',
                () => setState(() {
                      _action = 'discount';
                      _reason = null;
                    }),
                const Color(0xFFF59E0B)),
          ]),
          if (_action == 'discount') ...[
            const SizedBox(height: 12),
            Row(children: [
              seg(
                  '%',
                  Icons.percent,
                  _percent,
                  () => setState(() => _percent = true),
                  const Color(0xFF0F172A)),
              seg(
                  money.symbol,
                  Icons.attach_money,
                  !_percent,
                  () => setState(() => _percent = false),
                  const Color(0xFF0F172A)),
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (_percent)
                for (final v in ['10', '15', '20', '50'])
                  ChoiceChip(
                    label: Text('$v%'),
                    selected: _value.text == v,
                    onSelected: (_) => setState(() => _value.text = v),
                  ),
              SizedBox(
                width: 120,
                child: TextField(
                  controller: _value,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                      isDense: true,
                      suffixText: _percent ? '%' : null,
                      border: const OutlineInputBorder()),
                ),
              ),
            ]),
          ],
          const SizedBox(height: 14),
          Text(tr('Reason'),
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: Color(0xFF64748B))),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in _reasons[_action]!)
              ChoiceChip(
                label: Text(reasonLabels[r] ?? r),
                selected: _reason == r,
                selectedColor: color.withValues(alpha: 0.2),
                onSelected: (_) => setState(() => _reason = r),
              ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            decoration: InputDecoration(
                labelText: tr('Note (optional)'), border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFE2E8F0)),
                borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Text(tr('New price'), style: TextStyle(color: Color(0xFF64748B))),
              const Spacer(),
              Text(money.format(_base),
                  style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      decoration: TextDecoration.lineThrough)),
              const SizedBox(width: 8),
              Text(money.format(_preview),
                  style: const TextStyle(fontWeight: FontWeight.w900)),
            ]),
          ),
          const SizedBox(height: 14),
          if (l.adjust != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: OutlinedButton(
                onPressed: () {
                  widget.cart.setAdjust(l, null, null);
                  Navigator.pop(context);
                },
                child: Text(tr('Remove comp / discount')),
              ),
            ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: color, minimumSize: const Size(0, 54)),
            onPressed: _busy ? null : () => _submit(),
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : Text(_action == 'comp' ? 'Comp' : tr('Discount'),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 6),
          Text(
              tr('Needs a manager. You will be asked for a PIN if your role cannot approve.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
        ]),
      ),
    );
  }
}
