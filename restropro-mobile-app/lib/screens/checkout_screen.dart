import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../l10n/l10n.dart';
import '../models/cart_models.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import 'home_screen.dart' show ClosedNotice, FulfillmentPicker;
import 'item_screen.dart';
import 'login_screen.dart';

/// The whole order on one page: dishes, how, when, payment, total.
class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  final _notes = TextEditingController();
  final _code = TextEditingController();
  ScheduledSlot? _slot; // null: as soon as possible
  String? _payment; // null: the store's first payment option
  OrderQuote? _quote;
  String? _quoteError;
  int _quoteRun = 0;
  bool _placing = false;
  String? _promo; // code the customer applied
  bool _usePoints = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshQuote());
  }

  @override
  void dispose() {
    _notes.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _refreshQuote() async {
    final run = ++_quoteRun;
    final cart = ref.read(cartProvider);
    if (cart.isEmpty || (cart.isDelivery && cart.deliveryAddress == null)) {
      setState(() => _quote = _quoteError = null);
      return;
    }
    try {
      final quote = await ref.read(apiClientProvider).fetchQuote(
            items: cart.items,
            fulfillmentType: cart.fulfillmentType,
            deliveryAddress: cart.deliveryAddress,
            promoCode: _promo,
            usePoints: _usePoints,
          );
      if (!mounted || run != _quoteRun) return;
      setState(() {
        _quote = quote;
        if ((quote.points?.canUse ?? 0) == 0) _usePoints = false;
        _quoteError = quote.deliverable
            ? null
            : tr('This address is {km} km away, outside the delivery area.',
                {'km': (quote.distanceKm ?? 0).toStringAsFixed(1)});
      });
    } catch (e) {
      if (mounted && run == _quoteRun) {
        setState(() {
          _quote = null;
          _quoteError = '$e';
        });
      }
    }
  }

  Future<void> _placeOrder(OrderingConfig ordering, String payment) async {
    if (!ref.read(authProvider).isLoggedIn) {
      final before = _quote!.grandTotal;
      if (!await signIn(context) || !mounted) return;
      await _refreshQuote();
      final quote = _quote;
      if (!mounted || quote == null) return;
      // Let them see their points or new price before the order goes out.
      final hasPoints = (quote.points?.canUse ?? 0) > 0;
      if (hasPoints || quote.grandTotal != before) {
        showMessage(
            context, hasPoints ? tr('You can use your points on this order.') : tr('Your price has changed. Please check it.'));
        return;
      }
    }
    final cart = ref.read(cartProvider);
    setState(() => _placing = true);
    try {
      final res = await ref.read(apiClientProvider).createOrder(
            items: cart.items,
            fulfillmentType: cart.fulfillmentType,
            scheduledForIso: _slot?.iso,
            deliveryAddress: cart.isDelivery ? cart.deliveryAddress : null,
            notes: _notes.text.trim(),
            paymentMethod: payment,
            promoCode: _promo,
            usePoints: _usePoints,
            expectedTotal: _quote!.grandTotal,
          );
      final store = ref.read(branchProvider)!;
      ref.read(cartProvider.notifier).clear();
      ref.invalidate(customerOrdersProvider);
      ref.invalidate(customerLoyaltyProvider);
      if (!mounted) return;
      context.go('/orders');
      res.payment != null
          ? context.push('/payment/${res.order.id}?store=$store', extra: res.payment)
          : context.push('/orders/${res.order.id}?store=$store');
    } catch (e) {
      if (mounted) showMessage(context, '$e');
      // The menu or opening hours may have changed while the cart was open.
      ref.invalidate(storeInitProvider);
      if (mounted) _refreshQuote();
    } finally {
      if (mounted) setState(() => _placing = false);
    }
  }

  void _setPromo(String? code) {
    final clean = code?.trim() ?? '';
    setState(() => _promo = clean.isEmpty ? null : clean);
    if (_promo == null) _code.clear();
    FocusScope.of(context).unfocus();
    _refreshQuote();
  }

  String? _promoMessage(PromoProblem? problem) => switch (problem?.reason) {
        null => null,
        'not_now' => tr('This code cannot be used right now.'),
        'min_order' => tr('This code needs an order of {min} or more.', {'min': riel(problem!.minOrderAmount)}),
        'no_saving' => tr('This code does not lower the price of this order.'),
        _ => tr('This code is not valid.'),
      };

  @override
  Widget build(BuildContext context) {
    ref.listen(cartProvider, (_, __) => _refreshQuote());
    // Points and member discounts appear once the customer signs in.
    ref.listen(authProvider, (_, __) => _refreshQuote());
    final cart = ref.watch(cartProvider);
    final data = ref.watch(storeInitProvider).valueOrNull;

    if (data == null || (cart.isEmpty && !_placing)) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Your order'))),
        body: data == null
            ? const Loading()
            : MessageView(
                icon: Solar.cart,
                title: tr('Your order is empty'),
                body: tr('Add a dish from the menu to get started.'),
                action: tr('See the menu'),
                onAction: () => context.go('/menu'),
              ),
      );
    }

    final ordering = data.ordering;
    if (_slot == null && !ordering.canOrderAsap) _slot = ordering.scheduledSlots.firstOrNull;
    final canOrder = ordering.isEnabled && !ordering.isPaused && (ordering.canOrderAsap || _slot != null);
    final methods = [
      if (ordering.codEnabled)
        ('cod', Solar.cash, cart.isDelivery ? tr('Cash to the driver') : tr('Pay at the counter')),
      if (ordering.onlinePaymentEnabled) (ordering.paymentProvider, Solar.qr, tr('KHQR or ABA Mobile')),
    ];
    final payment = _payment ?? methods.firstOrNull?.$1;
    final missing = ordering.minOrderAmount - cart.subtotal;
    final needsAddress = cart.isDelivery && cart.deliveryAddress == null;
    final total = _quote?.grandTotal ?? cart.subtotal;

    return Scaffold(
      appBar: AppBar(title: Text(tr('Your order'))),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          children: [
            Text(data.store.name, style: const TextStyle(fontSize: 15, color: AppTheme.muted)),
            if (!ordering.canOrderAsap) ...[const SizedBox(height: 10), ClosedNotice(ordering: ordering)],
            const SizedBox(height: 6),
            for (final line in cart.items) _CartLine(line: line, imageUrl: data.resolveImageUrl(line.item.image)),
            Align(
              alignment: Alignment.centerLeft,
              child: Transform.translate(
                offset: const Offset(-12, 0),
                child: TextButton.icon(
                  onPressed: () => context.go('/menu'),
                  icon: const AppIcon(Solar.plus, size: 22),
                  label: Text(tr('Add more dishes')),
                ),
              ),
            ),
            const SizedBox(height: 14),
            SectionTitle(tr('How do you want it?')),
            const SizedBox(height: 10),
            FulfillmentPicker(ordering: ordering),
            if (cart.isDelivery && cart.deliveryAddress != null) ...[
              const SizedBox(height: 10),
              _Row(
                icon: Solar.pin,
                title: cart.deliveryAddress!.addressText,
                detail: cart.deliveryAddress!.landmarkNote,
                action: tr('Change'),
                onTap: () => context.push('/addresses?pick=1'),
              ),
            ] else if (!cart.isDelivery && data.store.address.isNotEmpty) ...[
              const SizedBox(height: 10),
              _Row(icon: Solar.pin, title: data.store.address),
            ],
            const SizedBox(height: 10),
            _Row(
              icon: Solar.clock,
              title: _slot == null
                  ? tr('Now, about {n} min', {'n': ordering.prepTimeMinutes})
                  : slotLabel(_slot!),
              action: ordering.scheduledSlots.isEmpty ? null : tr('Change'),
              onTap: ordering.scheduledSlots.isEmpty ? null : () => _pickTime(ordering),
            ),
            const SizedBox(height: 24),
            if (total > 0) ...[SectionTitle(tr('Payment')), const SizedBox(height: 4)],
            for (final (id, icon, label) in total > 0 ? methods : methods.take(0))
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Semantics(
                  inMutuallyExclusiveGroup: true,
                  checked: id == payment,
                  child: Panel(
                    color: id == payment ? AppTheme.tint(Theme.of(context).colorScheme.primary) : AppTheme.fill,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    onTap: () => setState(() => _payment = id),
                    child: Row(
                      children: [
                        AppIcon(icon, color: Theme.of(context).colorScheme.primary),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Text(label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500))),
                        if (id == payment) AppIcon(Solar.check, color: Theme.of(context).colorScheme.primary),
                      ],
                    ),
                  ),
                ),
              ),
            if (total > 0) const SizedBox(height: 24),
            SectionTitle(tr('Note for the restaurant')),
            const SizedBox(height: 10),
            TextField(
              controller: _notes,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: cart.isDelivery ? tr('Call when you arrive') : tr('Anything we should know?'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 24),
            SectionTitle(tr('Promo code')),
            const SizedBox(height: 10),
            _promo != null && _quote != null && _quote!.promoProblem == null
                ? _Row(
                    icon: Solar.ticket,
                    title: _quote!.promoCode ?? _promo!,
                    action: tr('Remove'),
                    onTap: () => _setPromo(null),
                  )
                : TextField(
                    controller: _code,
                    maxLength: 40,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    textInputAction: TextInputAction.done,
                    onSubmitted: _setPromo,
                    decoration: InputDecoration(
                      hintText: tr('Enter a code'),
                      counterText: '',
                      errorText: _promoMessage(_quote?.promoProblem),
                      errorMaxLines: 3,
                      suffixIcon: TextButton(onPressed: () => _setPromo(_code.text), child: Text(tr('Apply'))),
                    ),
                  ),
            if (_quote?.points case final points? when points.balance > 0) ...[
              const SizedBox(height: 10),
              _PointsSwitch(
                points: points,
                value: _usePoints,
                onChanged: (on) {
                  setState(() => _usePoints = on);
                  _refreshQuote();
                },
              ),
            ],
            const SizedBox(height: 24),
            AmountRow.price(tr('Dishes'), _quote?.subtotal ?? cart.subtotal),
            if ((_quote?.taxTotal ?? 0) > 0) AmountRow.price(tr('Tax'), _quote!.taxTotal),
            if (cart.isDelivery && _quote != null)
              _quote!.deliveryFee == 0
                  ? AmountRow(tr('Delivery'), tr('Free'))
                  : AmountRow.price(tr('Delivery'), _quote!.deliveryFee),
            for (final d in _quote?.discounts ?? const <AppliedDiscount>[]) AmountRow.price(d.title, -d.amount),
            if ((_quote?.groupDiscount ?? 0) > 0)
              AmountRow.price(_quote!.groupName ?? tr('Member discount'), -_quote!.groupDiscount),
            if ((_quote?.points?.used ?? 0) > 0)
              AmountRow.price(tr('{n} points used', {'n': _quote!.points!.used}), -_quote!.points!.discount),
            AmountRow.price(tr('Total'), total, strong: true),
            if ((_quote?.points?.toEarn ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(tr('You earn {n} points with this order.', {'n': _quote!.points!.toEarn}),
                    style: TextStyle(fontSize: 15, color: Theme.of(context).colorScheme.primary)),
              ),
          ],
        ),
      ),
      bottomNavigationBar: BottomAction(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_quoteError != null || missing > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  missing > 0
                      ? tr('Add {amount} more. The minimum order is {min}.',
                          {'amount': riel(missing), 'min': riel(ordering.minOrderAmount)})
                      : _quoteError!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 15, height: 1.35, color: AppTheme.danger),
                ),
              ),
            needsAddress
                ? PrimaryButton(
                    label: tr('Choose delivery address'),
                    onPressed: () => context.push('/addresses?pick=1'),
                  )
                : PrimaryButton(
                    label: tr('Place order'),
                    trailing: riel(total),
                    busy: _placing,
                    onPressed: canOrder && payment != null && _quote != null && _quoteError == null && missing <= 0
                        ? () => _placeOrder(ordering, payment)
                        : null,
                  ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickTime(OrderingConfig ordering) async {
    final picked = await showModalBottomSheet<({ScheduledSlot? slot})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TimeSheet(ordering: ordering, selected: _slot),
    );
    if (picked != null && mounted) setState(() => _slot = picked.slot);
  }
}

String _dayLabel(String date) {
  final day = DateTime.parse('${date}T00:00:00Z');
  final now = cambodiaTime(DateTime.now());
  final days = day.difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  if (days == 0) return tr('Today');
  if (days == 1) return tr('Tomorrow');
  return '${day.day}/${day.month}';
}

String slotLabel(ScheduledSlot s) => '${_dayLabel(s.date)}, ${s.time}';

class _TimeSheet extends StatelessWidget {
  const _TimeSheet({required this.ordering, required this.selected});
  final OrderingConfig ordering;
  final ScheduledSlot? selected;

  @override
  Widget build(BuildContext context) {
    final days = <String, List<ScheduledSlot>>{};
    for (final s in ordering.scheduledSlots) {
      days.putIfAbsent(s.date, () => []).add(s);
    }
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
          children: [
            SectionTitle(tr('When do you want it?')),
            if (ordering.canOrderAsap) ...[
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: ChoicePill(
                  label: tr('As soon as possible'),
                  selected: selected == null,
                  onTap: () => Navigator.pop(context, (slot: null)),
                ),
              ),
            ],
            for (final MapEntry(key: day, value: slots) in days.entries) ...[
              const SizedBox(height: 20),
              Text(_dayLabel(day), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in slots)
                    ChoicePill(
                      label: s.time,
                      selected: s.iso == selected?.iso,
                      onTap: () => Navigator.pop(context, (slot: s)),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CartLine extends ConsumerWidget {
  const _CartLine({required this.line, required this.imageUrl});
  final CartItem line;
  final String? imageUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => openItem(context, line.item, imageUrl),
              child: NetImage(imageUrl, width: 68, height: 68, radius: 12),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.item.title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  if (line.choices.isNotEmpty)
                    Text(line.choices, style: const TextStyle(fontSize: 14, height: 1.35, color: AppTheme.muted)),
                  if (line.notes != null)
                    Text('“${line.notes}”',
                        style: const TextStyle(fontSize: 14, height: 1.35, color: AppTheme.muted)),
                  const SizedBox(height: 2),
                  PriceText(line.lineTotal, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            QuantityStepper(
              value: line.quantity,
              onChange: (d) => ref.read(cartProvider.notifier).changeQuantity(line.lineKey, d),
            ),
          ],
        ),
      );
}

class _PointsSwitch extends StatelessWidget {
  const _PointsSwitch({required this.points, required this.value, required this.onChanged});
  final QuotePoints points;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    final usable = points.canUse > 0;
    final left = points.minPoints - points.balance;
    return MergeSemantics(
      child: Panel(
        color: value ? AppTheme.tint(brand) : AppTheme.fill,
        padding: const EdgeInsets.fromLTRB(14, 9, 8, 9),
        onTap: usable ? () => onChanged(!value) : null,
        child: Row(
          children: [
            AppIcon(Solar.gift, color: brand),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Use points'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                  Text(
                    usable
                        ? tr('{n} points take off {amount}', {'n': points.canUse, 'amount': riel(points.canUseDiscount)})
                        : left > 0
                            ? tr('{n} more points until you can use them', {'n': left})
                            : tr('You have {n} points, but none can be used on this order.', {'n': points.balance}),
                    style: const TextStyle(fontSize: 14, height: 1.35, color: AppTheme.muted),
                  ),
                ],
              ),
            ),
            if (usable) Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.icon, required this.title, this.detail, this.action, this.onTap});
  final Solar icon;
  final String title;
  final String? detail;
  final String? action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Panel(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            AppIcon(icon, color: AppTheme.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 15.5, height: 1.35)),
                  if (detail != null && detail!.isNotEmpty)
                    Text(detail!, style: const TextStyle(fontSize: 14, color: AppTheme.muted)),
                ],
              ),
            ),
            if (action != null)
              Text(action!,
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.primary)),
          ],
        ),
      );
}

class AmountRow extends StatelessWidget {
  const AmountRow(this.label, String this.amount, {super.key, this.strong = false}) : usd = null;
  const AmountRow.price(this.label, double this.usd, {super.key, this.strong = false}) : amount = null;
  final String label;
  final String? amount;
  final double? usd;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final style = strong
        ? const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)
        : const TextStyle(fontSize: 15.5, color: AppTheme.muted);
    return Padding(
      padding: EdgeInsets.only(top: strong ? 8 : 4),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          usd == null ? Text(amount!, style: style) : PriceText(usd!, style: style),
        ],
      ),
    );
  }
}
