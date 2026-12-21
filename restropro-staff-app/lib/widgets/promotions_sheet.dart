import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import 'app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../state/cart.dart';
import '../state/pos_data.dart';
import 'common.dart';

/// Web POS "Promotions & Coupons": what applies now, what is running today,
/// and a voucher code box.
Future<void> showPromotionsSheet(BuildContext context, Cart cart) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _PromotionsSheet(cart: cart),
  );
}

class _PromotionsSheet extends StatefulWidget {
  const _PromotionsSheet({required this.cart});
  final Cart cart;

  @override
  State<_PromotionsSheet> createState() => _PromotionsSheetState();
}

class _PromotionsSheetState extends State<_PromotionsSheet> {
  final _code = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _code.text = widget.cart.couponCode;
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      await context.read<StaffApi>().evaluatePromotions(widget.cart);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } catch (_) {}
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _apply() async {
    final code = _code.text.trim().toUpperCase();
    if (code.isEmpty) return;
    widget.cart.setCoupon(code);
    await _refresh();
    if (!mounted) return;
    final hit = widget.cart.appliedPromotions
        .any((p) => (p['promo_code'] ?? '').toString().toUpperCase() == code);
    showMessage(
        context,
        hit
            ? 'Voucher $code applied'
            : 'Voucher $code does not apply to this ticket',
        error: !hit);
  }

  Future<void> _removeCode() async {
    _code.clear();
    widget.cart.setCoupon('');
    await _refresh();
  }

  String _typeLabel(String? t) => switch (t) {
        'ORDER_PERCENTAGE' => '% off the order',
        'ORDER_FIXED' => 'Amount off the order',
        'ITEM_PERCENTAGE' => '% off items',
        'ITEM_FIXED' => 'Amount off items',
        'BOGO' => 'Buy one get one',
        _ => (t ?? '').replaceAll('_', ' ').toLowerCase(),
      };

  @override
  Widget build(BuildContext context) {
    final m = context.watch<PosData>().money;
    return ListenableBuilder(
      listenable: widget.cart,
      builder: (context, _) {
        final cart = widget.cart;
        final appliedIds =
            cart.appliedPromotions.map((p) => toInt(p['id'])).toSet();
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  const AppIcon(Icons.local_offer, color: Color(0xFFDB2777)),
                  const SizedBox(width: 8),
                  Text(tr('Promotions & Coupons'),
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                  const Spacer(),
                  if (_busy)
                    const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2)),
                ]),
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _code,
                      textCapitalization: TextCapitalization.characters,
                      onSubmitted: (_) => _apply(),
                      decoration: InputDecoration(
                        prefixIcon: const AppIcon(Icons.confirmation_number),
                        hintText: tr('Voucher / coupon code'),
                        border: const OutlineInputBorder(),
                        suffixIcon: cart.couponCode.isEmpty
                            ? null
                            : IconButton(
                                tooltip: tr('Remove code'),
                                onPressed: _removeCode,
                                icon: const AppIcon(Icons.close)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    height: 56,
                    child: FilledButton(
                        onPressed: _busy ? null : _apply,
                        child: Text(tr('Apply'))),
                  ),
                ]),
                const SizedBox(height: 16),
                if (cart.appliedPromotions.isNotEmpty) ...[
                  const _Label('APPLIED TO THIS TICKET'),
                  for (final p in cart.appliedPromotions)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF86EFAC))),
                      child: Row(children: [
                        const AppIcon(Icons.check_circle,
                            color: Color(0xFF16A34A)),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                              [
                                (p['title'] ?? 'Promotion').toString(),
                                if ((p['promo_code'] ?? '')
                                    .toString()
                                    .isNotEmpty)
                                  '· ${p['promo_code']}'
                              ].join(' '),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        Text('-${m.format(toDouble(p['discount_amount']))}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w900,
                                color: Color(0xFF16A34A))),
                      ]),
                    ),
                  const SizedBox(height: 8),
                ],
                const _Label('RUNNING NOW'),
                if (cart.eligiblePromotions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                        _busy
                            ? 'Checking…'
                            : 'No promotions are running right now.',
                        style: TextStyle(color: Colors.grey.shade600)),
                  ),
                Flexible(
                  child: ListView(shrinkWrap: true, children: [
                    for (final p in cart.eligiblePromotions)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: AppIcon(
                            appliedIds.contains(toInt(p['id']))
                                ? Icons.check_circle
                                : Icons.local_offer_outlined,
                            color: appliedIds.contains(toInt(p['id']))
                                ? const Color(0xFF16A34A)
                                : const Color(0xFFDB2777)),
                        title: Text((p['title'] ?? '').toString(),
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text([
                          _typeLabel(p['promo_type']?.toString()),
                          if ((p['description'] ?? '').toString().isNotEmpty)
                            p['description'].toString(),
                        ].join(' · ')),
                        trailing: (p['promo_code'] ?? '').toString().isEmpty
                            ? Chip(label: Text(tr('Automatic')))
                            : ActionChip(
                                label: Text(p['promo_code'].toString()),
                                onPressed: () {
                                  _code.text = p['promo_code'].toString();
                                  _apply();
                                }),
                      ),
                  ]),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text,
            style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: Color(0xFF64748B))),
      );
}
