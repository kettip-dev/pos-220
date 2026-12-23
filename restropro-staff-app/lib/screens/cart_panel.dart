import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../widgets/print_helpers.dart';
import '../widgets/staff_pin.dart';
import '../models/cart.dart';
import '../models/menu.dart';
import '../state/cart.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../state/held_orders.dart';
import '../widgets/customer_sheet.dart';
import '../widgets/line_adjust_sheet.dart';
import '../widgets/promotions_sheet.dart';
import '../widgets/room_picker_sheet.dart';
import '../core/money.dart';
import '../widgets/table_picker.dart';
import 'payment_screen.dart';

/// The ticket: lines, dining type / table, totals, and the two actions
/// (send to kitchen, or pay now for cashiers).
class CartPanel extends StatefulWidget {
  const CartPanel(
      {super.key,
      required this.cart,
      this.closeOnDone = false,
      this.popOnDone = false,
      this.showSetup = true,
      this.header});
  final Cart cart;

  /// Shown above the ticket (tablet: table, guests and customer).
  final Widget? header;

  /// Show order type, table and customer here (off when the menu shows them).
  final bool showSetup;

  /// Close the order screen too after sending (table flow).
  final bool closeOnDone;

  /// This panel is its own pushed route (phone layout).
  final bool popOnDone;

  @override
  State<CartPanel> createState() => _CartPanelState();
}

class _CartPanelState extends State<CartPanel> {
  bool _busy = false;
  CartLine? _openLine;

  Cart get cart => widget.cart;

  void _finish() {
    final nav = Navigator.of(context);
    if (widget.popOnDone) nav.pop();
    if (widget.closeOnDone) nav.pop(true);
  }

  /// Room Service needs a room before anything goes out.
  Future<bool> _needsRoom() async {
    if (cart.dining != DiningType.roomservice || cart.room != null) {
      return false;
    }
    final r = await pickRoom(context, current: cart.room);
    if (r != null) cart.setRoom(r);
    return cart.room == null;
  }

  Future<void> _pickSeat(CartLine line) async {
    final n = cart.guests > 0 ? cart.guests : 8;
    final v = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Seat for ${line.item.title}',
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ChoiceChip(
                  label: Text(tr('Shared')),
                  selected: line.seat == null,
                  onSelected: (_) => Navigator.pop(ctx, 0)),
              for (var s = 1; s <= n; s++)
                ChoiceChip(
                    label: Text('Seat $s'),
                    selected: line.seat == s,
                    onSelected: (_) => Navigator.pop(ctx, s)),
            ]),
          ]),
        ),
      ),
    );
    if (v != null) cart.setSeat(line, v == 0 ? null : v);
  }

  Future<void> _pickCourse(CartLine line) async {
    final v = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (var c = 1; c <= 4; c++)
              ChoiceChip(
                  label: Text('Course $c'),
                  selected: line.course == c,
                  onSelected: (_) => Navigator.pop(ctx, c)),
          ]),
        ),
      ),
    );
    if (v != null) cart.setCourse(line, v);
  }

  Future<void> _sendToKitchen() async {
    final session = context.read<Session>();
    final api = context.read<StaffApi>();
    if (!session.canTakeOrders) {
      showMessage(context,
          tr('Your account needs the POS permission to place orders. Ask a manager to add it.'),
          error: true);
      return;
    }
    if (cart.dining == DiningType.dinein && cart.table == null) {
      final picked = await _pickTable();
      if (picked == null) return;
    }
    if (await _needsRoom()) return;
    setState(() => _busy = true);
    try {
      final kot = kitchenLinesFor(cart);
      final typeLabel = cart.dining.label;
      final tableTitle = cart.table?.title;
      final r = await api.sendToKitchen(cart);
      if (!mounted) return;
      final where = cart.table != null ? ' for ${cart.table!.title}' : '';
      if (r.offline) {
        showMessage(context,
            tr('No connection. Order saved on this tablet and will be sent automatically.'),
            error: true);
      } else {
        showMessage(context, 'Order sent$where · Token #${r.tokenNo}');
        printKitchenAndReport(context,
            tokenNo: r.tokenNo,
            typeLabel: typeLabel,
            tableTitle: tableTitle,
            kot: kot);
      }
      cart.clear();
      _finish();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _payNow() async {
    if (await _needsRoom()) return;
    if (!mounted) return;
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => PaymentScreen.newOrder(cart: cart)),
    );
    if (done == true && mounted) {
      cart.clear();
      _finish();
    }
  }

  Future<StoreTable?> _pickTable() async {
    final picked = await pickLiveTable(context,
        title: tr('Pick a table'), selectedId: cart.table?.id);
    if (picked == null) return null;
    final t = StoreTable(
        id: picked.id,
        title: picked.title,
        floor: picked.floor,
        seats: picked.seats);
    cart.setTable(t);
    return t;
  }

  Future<void> _editDiscount() async {
    final c = TextEditingController(
        text: cart.discount > 0
            ? cart.discount.toStringAsFixed(cart.discountPercent ? 0 : 2)
            : '');
    var percent = cart.discountPercent;
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('Discount')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                    value: false,
                    label:
                        Text('Amount (${context.read<PosData>().currency})')),
                ButtonSegment(value: true, label: Text(tr('Percent %'))),
              ],
              selected: {percent},
              onSelectionChanged: (s) => setD(() => percent = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: c,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  suffixText: percent ? '%' : null),
            ),
            if (percent)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(spacing: 6, children: [
                  for (final p in [5, 10, 15, 20, 50])
                    ActionChip(
                        label: Text('$p%'),
                        onPressed: () => setD(() => c.text = '$p')),
                ]),
              ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, 0.0),
                child: Text(tr('Remove'))),
            FilledButton(
                onPressed: () =>
                    Navigator.pop(ctx, double.tryParse(c.text) ?? 0),
                child: Text(tr('Apply'))),
          ],
        ),
      ),
    );
    if (v == null || !mounted) return;
    final sub = cart.totals(context.read<PosData>().serviceChargePct).subtotal;
    final pct = percent ? v : (sub > 0 ? v / sub * 100 : 0);
    if (pct >= bigDiscountPct &&
        !await managerApproves(context,
            '${tr('A discount of')} ${pct.round()}% ${tr('needs a manager PIN.')}')) {
      return;
    }
    cart.setDiscount(v, percent: percent);
  }

  Future<void> _hold() async {
    final c = TextEditingController(
        text: cart.table?.title ?? cart.customer?.name ?? '');
    final label = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Hold this order')),
        content: TextField(
            controller: c,
            autofocus: true,
            decoration:
                InputDecoration(labelText: tr('Name or note (optional)'))),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text.trim()),
              child: Text(tr('Hold')))
        ],
      ),
    );
    if (label == null || !mounted) return;
    await HeldOrders.hold(cart,
        label.isEmpty ? 'Order ${TimeOfDay.now().format(context)}' : label);
    if (!mounted) return;
    showMessage(context,
        tr('Order held. Recall it from “Held” on the New sale screen.'));
    cart.clear();
    _finish();
  }

  Future<void> _attachCustomer() async {
    final c = await pickCustomer(context);
    if (c != null) cart.setCustomer(c);
  }

  /// The ticket's customer as text in the ticket header; tap to change.
  Widget _customerInline() {
    final c = cart.customer;
    const grey = Color(0xFF64748B);
    return Row(children: [
      Expanded(
        child: InkWell(
          onTap: _attachCustomer,
          child: SizedBox(
            height: 48,
            child: Row(children: [
              AppIcon(Icons.person,
                  size: 18, color: c == null ? grey : const Color(0xFF2E7D25)),
              const SizedBox(width: 6),
              Expanded(
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(
                        text: c == null ? tr('Walk-in') : c.displayName,
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: c == null ? grey : const Color(0xFF0F172A))),
                    if (c != null)
                      TextSpan(
                          text: [
                            '',
                            if (c.points > 0) '${c.points} pts',
                            if (c.groupLabel != null) c.groupLabel!,
                            if (c.allergies?.isNotEmpty == true)
                              '⚠ ${c.allergies}',
                          ].join(' · '),
                          style: const TextStyle(color: grey)),
                  ]),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ]),
          ),
        ),
      ),
      if (c != null)
        IconButton(
          tooltip: tr('Back to walk-in'),
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          onPressed: () => cart.setCustomer(null),
          icon: const AppIcon(Icons.close, size: 18, color: Color(0xFF94A3B8)),
        ),
    ]);
  }

  Future<void> _editNote(CartLine line) async {
    final c = TextEditingController(text: line.notes);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Note · ${line.item.title}'),
        content: TextField(
            controller: c,
            autofocus: true,
            decoration:
                InputDecoration(hintText: tr('e.g. no ice, less spicy'))),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text),
              child: Text(tr('Save')))
        ],
      ),
    );
    if (v != null) cart.setNotes(line, v);
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<PosData>();
    final session = context.watch<Session>();
    final cashier = session.mode == StaffMode.cashier && session.canCashier;
    final money = data.money;

    return ListenableBuilder(
      listenable: cart,
      builder: (context, _) {
        final t = cart.totals(data.serviceChargePct);
        return Column(children: [
          if (widget.header != null) widget.header!,
          if (widget.showSetup) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: SegmentedButton<DiningType>(
                segments: [
                  for (final d in DiningType.values)
                    ButtonSegment(value: d, label: Text(d.label))
                ],
                selected: {cart.dining},
                onSelectionChanged: (s) => cart.setDining(s.first),
                showSelectedIcon: false,
              ),
            ),
            if (cart.dining == DiningType.dinein)
              ListTile(
                leading: const AppIcon(Icons.table_restaurant_outlined),
                title: Text(cart.table?.title ?? 'No table selected'),
                trailing: TextButton(
                    onPressed: _pickTable,
                    child: Text(cart.table == null ? 'Pick' : 'Change')),
              ),
            ListTile(
              leading: AppIcon(
                  cart.customer == null ? Icons.person_add_alt : Icons.person),
              title: Text(cart.customer == null
                  ? 'Walk-in guest'
                  : (cart.customer!.name.isEmpty
                      ? cart.customer!.phone
                      : cart.customer!.name)),
              subtitle: cart.customer == null
                  ? null
                  : Text([
                      cart.customer!.phone,
                      '${cart.customer!.points} pts',
                      if (cart.customer!.allergies?.isNotEmpty == true)
                        '⚠ ${cart.customer!.allergies}'
                    ].join(' · ')),
              trailing: cart.customer == null
                  ? TextButton(
                      onPressed: _attachCustomer, child: Text(tr('Add')))
                  : IconButton(
                      onPressed: () => cart.setCustomer(null),
                      icon: const AppIcon(Icons.close)),
            ),
          ],
          Container(
            height: widget.showSetup ? null : 68,
            padding: widget.showSetup
                ? const EdgeInsets.fromLTRB(14, 10, 8, 10)
                : const EdgeInsets.fromLTRB(14, 0, 4, 0),
            decoration: const BoxDecoration(
                color: Color(0xFFFFFFFF),
                border: Border(bottom: BorderSide(color: Color(0xFFE3E5E8)))),
            child: Row(children: [
              const AppIcon(Icons.receipt_long,
                  size: 20, color: Color(0xFF64748B)),
              const SizedBox(width: 6),
              Text(widget.showSetup ? 'ORDER TICKET' : tr('Ticket'),
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: Color(0xFF334155))),
              const SizedBox(width: 6),
              CircleAvatar(
                  radius: 11,
                  backgroundColor: cart.isEmpty
                      ? const Color(0xFFE2E8F0)
                      : const Color(0xFF44A13D),
                  child: Text('${cart.count}',
                      style: TextStyle(
                          fontSize: 11,
                          color: cart.isEmpty
                              ? const Color(0xFF64748B)
                              : Colors.white,
                          fontWeight: FontWeight.w800))),
              if (widget.showSetup)
                const Spacer()
              else ...[
                const SizedBox(width: 8),
                const SizedBox(
                    height: 24,
                    child:
                        VerticalDivider(width: 16, color: Color(0xFFE2E8F0))),
                Expanded(child: _customerInline()),
              ],
              IconButton(
                tooltip: tr('Clear ticket'),
                onPressed: cart.isEmpty ? null : () => _confirmClear(),
                icon: const AppIcon(Icons.delete_outline, color: Colors.red),
              ),
            ]),
          ),
          if (cart.usesCourses)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
              color: const Color(0xFFFFFBEB),
              child: Row(children: [
                for (var c = 1; c <= 4; c++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text('C$c',
                          style: const TextStyle(fontWeight: FontWeight.w900)),
                      selected: cart.activeCourse == c,
                      selectedColor: const Color(0xFFF59E0B),
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => cart.setActiveCourse(c),
                    ),
                  ),
                const Spacer(),
                Tooltip(
                  message: tr(
                      'Later courses wait in the kitchen until you fire them from Orders'),
                  child: Row(children: [
                    Text(tr('Hold later'),
                        style: TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700)),
                    Switch(value: cart.holdLater, onChanged: cart.setHoldLater),
                  ]),
                ),
              ]),
            ),
          Expanded(
            child: cart.isEmpty
                ? Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      CircleAvatar(
                          radius: 30,
                          backgroundColor: Color(0xFFF4F5F8),
                          child: AppIcon(Icons.shopping_cart_outlined,
                              color: Color(0xFF94A3B8))),
                      SizedBox(height: 10),
                      Text(tr('Ticket is empty'),
                          style: TextStyle(fontWeight: FontWeight.w800)),
                      Text(
                          tr('Tap menu items to add them to this order ticket'),
                          style: TextStyle(
                              fontSize: 12, color: Color(0xFF94A3B8))),
                    ]),
                  )
                : ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: cart.lines.length,
                    itemBuilder: (_, i) => _TicketLine(
                      line: cart.lines[i],
                      money: money,
                      open: _openLine == cart.lines[i],
                      cashier: cashier,
                      onTap: () => setState(() => _openLine =
                          _openLine == cart.lines[i] ? null : cart.lines[i]),
                      onQty: (v) => cart.setQty(cart.lines[i], v),
                      onNote: () => _editNote(cart.lines[i]),
                      onAdjust: () =>
                          showLineAdjustSheet(context, cart, cart.lines[i]),
                      onDuplicate: () => cart.duplicate(cart.lines[i]),
                      showCourse: cart.usesCourses,
                      onSeat: () => _pickSeat(cart.lines[i]),
                      onCourse: cart.usesCourses
                          ? () => _pickCourse(cart.lines[i])
                          : null,
                      onRemove: () {
                        final l = cart.lines[i];
                        setState(() => _openLine = null);
                        cart.remove(l);
                      },
                    ),
                  ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            decoration: const BoxDecoration(
                color: Color(0xFFFFFFFF),
                border: Border(top: BorderSide(color: Color(0xFFE3E5E8)))),
            child: SafeArea(
              top: false,
              child: Column(children: [
                _row(tr('Items Net Total'), money.format(t.subtotal)),
                if (cashier)
                  InkWell(
                    onTap: cart.isEmpty ? null : _editDiscount,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(children: [
                        Text(
                            cart.discountPercent && cart.discount > 0
                                ? 'Discount Total (${cart.discount.toStringAsFixed(0)}%)'
                                : tr('Discount Total'),
                            style: const TextStyle(
                                fontSize: 13, color: Color(0xFF64748B))),
                        const SizedBox(width: 4),
                        Text(t.discount > 0 ? '(edit)' : '(+ add)',
                            style: const TextStyle(
                                fontSize: 12, color: Color(0xFF0284C7))),
                        const Spacer(),
                        Text(
                            t.discount > 0
                                ? '-${money.format(t.discount)}'
                                : money.format(0),
                            style: TextStyle(
                                fontSize: 13,
                                color: t.discount > 0
                                    ? const Color(0xFFDC2626)
                                    : const Color(0xFF94A3B8))),
                      ]),
                    ),
                  ),
                InkWell(
                  onTap: cart.isEmpty
                      ? null
                      : () => showPromotionsSheet(context, cart),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      const AppIcon(Icons.local_offer_outlined,
                          size: 14, color: Color(0xFFDB2777)),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                            cart.appliedPromotions.isEmpty
                                ? tr('Promotions & Coupons')
                                : cart.appliedPromotions
                                    .map((p) => p['title'])
                                    .join(', '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, color: Color(0xFF64748B))),
                      ),
                      const SizedBox(width: 4),
                      Text(
                          cart.couponCode.isEmpty
                              ? '(voucher)'
                              : '(${cart.couponCode})',
                          style: const TextStyle(
                              fontSize: 12, color: Color(0xFF0284C7))),
                      const Spacer(),
                      Text(
                          t.promo > 0
                              ? '-${money.format(t.promo)}'
                              : money.format(0),
                          style: TextStyle(
                              fontSize: 13,
                              color: t.promo > 0
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFF94A3B8))),
                    ]),
                  ),
                ),
                _row(tr('Tax Total'), '+${money.format(t.tax)}'),
                if (t.serviceCharge > 0)
                  _row(tr('Service Charge'),
                      '+${money.format(t.serviceCharge)}'),
                const Divider(height: 14),
                Row(children: [
                  Text(tr('Payable Total'),
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  Text(money.format(t.total),
                      style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF2CA01C))),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          backgroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10))),
                      onPressed: cart.isEmpty || _busy ? null : _hold,
                      icon: const AppIcon(Icons.save_outlined, size: 18),
                      label: Text(tr('Draft')),
                    ),
                  ),
                  if (!cashier || !data.prepaidOnly) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 52,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF0D233A),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10))),
                          onPressed:
                              cart.isEmpty || _busy ? null : _sendToKitchen,
                          icon: _sendIcon(),
                          label: Text(
                              data.kitchenEnabled
                                  ? tr('Kitchen')
                                  : 'Place Order',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                  ],
                  if (cashier && !data.postpaidOnly) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: SizedBox(
                        height: 52,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF2CA01C),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10))),
                          onPressed: cart.isEmpty || _busy ? null : _payNow,
                          icon: const AppIcon(Icons.payments_outlined),
                          label: Text(tr('Pay'),
                              style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                  ],
                ]),
              ]),
            ),
          ),
        ]);
      },
    );
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Clear this ticket?')),
        content: Text(tr('All items on the ticket will be removed.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Back'))),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Clear'))),
        ],
      ),
    );
    if (ok == true) {
      setState(() => _openLine = null);
      cart.clear();
    }
  }

  Widget _sendIcon() => _busy
      ? const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2))
      : const AppIcon(Icons.soup_kitchen_outlined);

  Widget _row(String label, String value,
      {bool big = false, bool accent = false}) {
    final style = TextStyle(
      fontSize: big ? 20 : 13,
      fontWeight: big ? FontWeight.w800 : FontWeight.w500,
      color: accent
          ? Theme.of(context).colorScheme.primary
          : (big ? null : const Color(0xFF64748B)),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Text(label, style: style),
        const Spacer(),
        Text(value, style: style)
      ]),
    );
  }
}

/// One ticket line like the web: qty badge, name, options, price; tap to open
/// quantity, notes, comp / discount, duplicate and remove.
class _TicketLine extends StatelessWidget {
  const _TicketLine({
    required this.line,
    required this.money,
    required this.open,
    required this.cashier,
    required this.onTap,
    required this.onQty,
    required this.onNote,
    required this.onAdjust,
    required this.onDuplicate,
    required this.onRemove,
    required this.onSeat,
    this.onCourse,
    this.showCourse = false,
  });
  final VoidCallback onSeat;
  final VoidCallback? onCourse;
  final bool showCourse;
  final CartLine line;
  final Money money;
  final bool open;
  final bool cashier;
  final VoidCallback onTap;
  final ValueChanged<int> onQty;
  final VoidCallback onNote;
  final VoidCallback onAdjust;
  final VoidCallback onDuplicate;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l = line;
    final adj = l.adjust;
    Widget chip(String t, Color fg, Color bg) => Container(
          margin: const EdgeInsets.only(right: 4, top: 4),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration:
              BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5)),
          child: Text(t,
              style: TextStyle(
                  fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
        );
    Widget action(IconData icon, String label, VoidCallback onTap,
            {Color color = const Color(0xFF334155)}) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onTap,
                child: SizedBox(
                  height: 56,
                  child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppIcon(icon, size: 20, color: color),
                        const SizedBox(height: 2),
                        Text(label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: color)),
                      ]),
                ),
              ),
            ),
          ),
        );

    return Material(
      color: open ? const Color(0xFFEFF7FF) : Colors.white,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFECEEF1)))),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: open
                        ? const Color(0xFF0D233A)
                        : const Color(0xFFF4F5F8),
                    borderRadius: BorderRadius.circular(6)),
                child: Text('${l.quantity}',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: open ? Colors.white : const Color(0xFF475569))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.item.title,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 15)),
                      Wrap(children: [
                        if (showCourse)
                          chip('C${l.course}', const Color(0xFFB45309),
                              const Color(0xFFFEF3C7)),
                        if (l.seat != null)
                          chip('Seat ${l.seat}', const Color(0xFF4F46E5),
                              const Color(0xFFEEF2FF)),
                        if (l.variant != null)
                          chip(l.variant!.title, const Color(0xFF475569),
                              const Color(0xFFF4F5F8)),
                        for (final a in l.addons)
                          chip('+${a.title}', const Color(0xFF008489),
                              const Color(0xFFE6F6F6)),
                        if (adj != null)
                          chip(
                              adj['type'] == 'comp'
                                  ? 'COMP · ${reasonLabels[adj['reason_code']] ?? ''}'
                                  : (adj['discount_type'] == 'percent'
                                      ? '-${(adj['discount_value'] as num).toStringAsFixed(0)}% · ${reasonLabels[adj['reason_code']] ?? ''}'
                                      : '-${money.format(adj['discount_value'] as num)} · ${reasonLabels[adj['reason_code']] ?? ''}'),
                              adj['type'] == 'comp'
                                  ? const Color(0xFF7C3AED)
                                  : const Color(0xFFB45309),
                              adj['type'] == 'comp'
                                  ? const Color(0xFFF3E8FF)
                                  : const Color(0xFFFEF3C7)),
                      ]),
                      if (l.notes.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text('“${l.notes}”',
                              style: const TextStyle(
                                  fontSize: 12, color: Color(0xFFB45309))),
                        ),
                    ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(money.format(l.lineTotal),
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 15)),
                if (adj != null)
                  Text(money.format(l.basePrice * l.quantity),
                      style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF94A3B8),
                          decoration: TextDecoration.lineThrough)),
              ]),
            ]),
            if (open) ...[
              const SizedBox(height: 10),
              Row(children: [
                Container(
                  decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10)),
                  child: QtyStepper(value: l.quantity, onChanged: onQty),
                ),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                action(Icons.event_seat_outlined, 'Seat', onSeat),
                if (onCourse != null)
                  action(Icons.layers_outlined, 'Course', onCourse!),
                action(Icons.sticky_note_2_outlined, tr('Notes'), onNote),
                if (cashier)
                  action(Icons.card_giftcard, 'Comp / Disc', onAdjust),
                action(Icons.copy_outlined, 'Duplicate', onDuplicate),
                action(Icons.delete_outline, tr('Remove'), onRemove,
                    color: const Color(0xFFDC2626)),
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}
