import 'package:flutter/material.dart';
import '../widgets/loading.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../models/live_table.dart';
import '../models/menu.dart';
import '../models/orders.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/common.dart';
import '../widgets/table_picker.dart';
import '../widgets/bill_print.dart';
import '../widgets/print_helpers.dart';
import '../widgets/void_sheet.dart';
import '../core/print_service.dart';
import 'order_screen.dart';
import 'payment_screen.dart';

class TableDetailScreen extends StatefulWidget {
  const TableDetailScreen(
      {super.key, required this.table, required this.cashier});
  final LiveTable table;
  final bool cashier;
  @override
  State<TableDetailScreen> createState() => _TableDetailScreenState();
}

class _TableDetailScreenState extends State<TableDetailScreen>
    with AutoRefresh<TableDetailScreen, OrderGroup?> {
  LiveTable get t => widget.table;

  @override
  Future<OrderGroup?> fetch() async {
    final groups = await context.read<StaffApi>().activeOrders();
    return groups.where((g) => g.tableId == t.id).firstOrNull;
  }

  StoreTable get _storeTable =>
      StoreTable(id: t.id, title: t.title, floor: t.floor, seats: t.seats);

  Future<void> _addItems() async {
    await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => OrderScreen(table: _storeTable)));
    refresh(silent: true);
  }

  Future<void> _pay(OrderGroup g) async {
    final ids = g.unpaidOrderIds;
    if (ids.isEmpty) {
      return showMessage(
          context, tr('Everything on this table is already paid.'));
    }
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
          builder: (_) =>
              PaymentScreen.openOrders(orderIds: ids, label: t.title)),
    );
    if (done == true && mounted) Navigator.of(context).pop();
  }

  Future<bool> _run(Future<void> Function() action, String ok,
      {bool close = false}) async {
    try {
      await action();
      if (!mounted) return true;
      showMessage(context, ok);
      if (close) {
        Navigator.of(context).pop();
      } else {
        refresh(silent: true);
      }
      return true;
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
      return false;
    }
  }

  Future<bool> _confirm(String title, String body, String action,
      {bool danger = false}) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Back'))),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(backgroundColor: Colors.red)
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    );
    return yes == true;
  }

  // ── Table actions (same as the web Tables page) ──────────────

  Future<void> _moveTable() async {
    final dest = await pickLiveTable(context,
        title: 'Move ${t.title} to…',
        allow: (x) => x.id != t.id && !x.isOccupied);
    if (dest == null || !mounted) return;
    if (!await _confirm('Move table?',
        'Move all orders from ${t.title} to ${dest.title}.', 'Move')) {
      return;
    }
    if (!mounted) return;
    await _run(() => context.read<StaffApi>().moveTable(t.id, dest.id),
        'Moved to ${dest.title}',
        close: true);
  }

  Future<void> _mergeTable() async {
    final dest = await pickLiveTable(context,
        title: 'Merge ${t.title} with…',
        allow: (x) => x.id != t.id && !x.isLinked);
    if (dest == null || !mounted) return;
    if (!await _confirm(
        'Merge tables?',
        '${t.title} and ${dest.title} will share one bill. ${dest.title} becomes the main table.',
        'Merge')) {
      return;
    }
    if (!mounted) return;
    await _run(
        () => context.read<StaffApi>().mergeTables(t.id, dest.id, t.floor),
        'Merged with ${dest.title}',
        close: true);
  }

  Future<void> _unlink() async {
    if (t.linkedTableId == null) return;
    if (!await _confirm('Unlink tables?',
        'Separate ${t.title} from ${t.linkedTableTitle}.', 'Unlink')) {
      return;
    }
    if (!mounted) return;
    await _run(
        () => context
            .read<StaffApi>()
            .unlinkTables(t.id, t.linkedTableId!, t.floor),
        'Tables unlinked',
        close: true);
  }

  Future<KitchenOrder?> _chooseOrder(OrderGroup g) async {
    final open = g.orders.where((o) => !o.isPaid).toList();
    if (open.isEmpty) {
      showMessage(context, tr('No unpaid orders on this table'));
      return null;
    }
    if (open.length == 1) return open.first;
    return showModalBottomSheet<KitchenOrder>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: Text(tr('Which order?'),
                  style: TextStyle(fontWeight: FontWeight.w800))),
          for (final o in open)
            ListTile(
              leading: const AppIcon(Icons.receipt_outlined),
              title: Text('Token #${o.tokenNo}'),
              subtitle: Text(
                  '${o.items.where((l) => l.status != 'cancelled').length} items'),
              onTap: () => Navigator.pop(ctx, o),
            ),
        ]),
      ),
    );
  }

  Future<void> _moveItems(OrderGroup g) async {
    final o = await _chooseOrder(g);
    if (o == null || !mounted) return;
    final items = await _selectItems(o, 'Choose items to move');
    if (items == null || items.isEmpty || !mounted) return;
    final dest = await pickLiveTable(context,
        title: tr('Move items to…'), allow: (x) => x.id != t.id);
    if (dest == null || !mounted) return;
    await _run(() => context.read<StaffApi>().moveItems(o.id, dest.id, items),
        'Items moved to ${dest.title}');
  }

  Future<void> _splitCheck(OrderGroup g) async {
    final o = await _chooseOrder(g);
    if (o == null || !mounted) return;
    final items = await _selectItems(o, 'Items for the new check');
    if (items == null || items.isEmpty || !mounted) return;
    final api = context.read<StaffApi>();
    try {
      final token = await api.splitCheck(o.id, items);
      if (!mounted) return;
      showMessage(
          context, token == null ? 'Check split' : 'New check #$token created');
      refresh(silent: true);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  // ── Split bill: by items, by seat, or equal shares (like the web) ──

  Future<void> _splitBill(OrderGroup g) async {
    final unpaid = g.orders.where((o) => !o.isPaid).toList();
    if (unpaid.isEmpty) {
      showMessage(context, tr('No unpaid orders on this table'));
      return;
    }
    final money = context.read<PosData>().money;
    final seatGroups = <int, List<OrderLine>>{};
    var unseated = 0;
    for (final o in unpaid) {
      for (final l in o.items.where((l) => l.status != 'cancelled')) {
        if (l.seat == null) {
          unseated++;
        } else {
          seatGroups.putIfAbsent(l.seat!, () => []).add(l);
        }
      }
    }
    final seats = seatGroups.keys.toList()..sort();
    final billTotal = _sum(unpaid.expand((o) => o.items));
    var tab = 0;
    var guests = (t.seats ?? 2).clamp(2, 20);
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        Widget seg(int i, IconData icon, String label) => Expanded(
              child: GestureDetector(
                onTap: () => setSheet(() => tab = i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  height: 44,
                  decoration: BoxDecoration(
                      color: tab == i ? Colors.white : Colors.transparent,
                      borderRadius: BorderRadius.circular(10)),
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppIcon(icon,
                            size: 18, color: tab == i ? _green : _slate),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(tr(label),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: tab == i ? _ink : _slate)),
                        ),
                      ]),
                ),
              ),
            );
        Widget primary(String label, VoidCallback? onTap) => SizedBox(
              height: 52,
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12))),
                onPressed: onTap,
                child: Text(label,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 15)),
              ),
            );
        final body = switch (tab) {
          0 =>
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(
                  tr('Pick the items that go on a new check. The new check gets its own token and is paid on its own.'),
                  style: const TextStyle(color: _slate)),
              const SizedBox(height: 16),
              primary(tr('Choose items'), () => Navigator.pop(ctx, 'items')),
            ]),
          1 =>
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (seats.isEmpty)
                Text(
                    tr('No seats on these items yet. Set a seat on each item when ordering (tap the item in the ticket → Seat).'),
                    style: const TextStyle(color: _slate))
              else ...[
                for (final s in seats)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                        color: _soft, borderRadius: BorderRadius.circular(12)),
                    child: Row(children: [
                      Text('${tr('Seat')} $s',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, color: _ink)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                            seatGroups[s]!
                                .map((l) => '${l.quantity}× ${l.title}')
                                .join(', '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontSize: 13, color: _slate)),
                      ),
                      Text(money.format(_sum(seatGroups[s]!)),
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, color: _ink)),
                    ]),
                  ),
                if (unseated > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 6),
                    child: Text(
                        '$unseated ${tr('items without a seat stay on this check.')}',
                        style: const TextStyle(fontSize: 12, color: _slate)),
                  ),
                const SizedBox(height: 10),
                primary(
                    '${tr('Make a check for each seat')} (${unseated > 0 ? seats.length + 1 : seats.length})',
                    (seats.length + (unseated > 0 ? 1 : 0)) < 2
                        ? null
                        : () => Navigator.pop(ctx, 'seats')),
              ],
            ]),
          _ => Column(children: [
              Text(tr('Split the total between guests'),
                  style: const TextStyle(color: _slate)),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                IconButton.filled(
                  style: IconButton.styleFrom(
                      backgroundColor: _soft,
                      foregroundColor: _ink,
                      minimumSize: const Size(52, 52)),
                  onPressed: guests > 2 ? () => setSheet(() => guests--) : null,
                  icon: const AppIcon(Icons.remove, color: _ink),
                ),
                SizedBox(
                  width: 110,
                  child: Column(children: [
                    Text('$guests',
                        style: const TextStyle(
                            fontSize: 36,
                            fontWeight: FontWeight.w900,
                            color: _ink)),
                    Text(tr('guests'),
                        style: const TextStyle(fontSize: 12, color: _slate)),
                  ]),
                ),
                IconButton.filled(
                  style: IconButton.styleFrom(
                      backgroundColor: _soft,
                      foregroundColor: _ink,
                      minimumSize: const Size(52, 52)),
                  onPressed:
                      guests < 20 ? () => setSheet(() => guests++) : null,
                  icon: const AppIcon(Icons.add, color: _ink),
                ),
              ]),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 14),
                decoration: BoxDecoration(
                    color: const Color(0xFFEAF6E8),
                    borderRadius: BorderRadius.circular(14)),
                child: Column(children: [
                  Text(tr('Each guest pays about'),
                      style: const TextStyle(fontSize: 12, color: _slate)),
                  Text(money.format(billTotal / guests),
                      style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF2E7D32))),
                  Text(tr('Tax and service are shared too'),
                      style: const TextStyle(fontSize: 11, color: _slate)),
                ]),
              ),
              const SizedBox(height: 14),
              primary(tr('Pay 1 share'), () => Navigator.pop(ctx, 'equal')),
            ]),
        };
        return Padding(
          padding: EdgeInsets.fromLTRB(
              16, 10, 16, 16 + MediaQuery.paddingOf(ctx).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(2))),
            const SizedBox(height: 12),
            Row(children: [
              Text(tr('Split bill'),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w900, color: _ink)),
              const Spacer(),
              Text(money.format(billTotal),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w900, color: _ink)),
            ]),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                  color: _soft, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                seg(0, Icons.receipt_long, 'By items'),
                seg(1, Icons.event_seat_outlined, 'By seat'),
                seg(2, Icons.people_alt_outlined, 'Equal'),
              ]),
            ),
            const SizedBox(height: 16),
            body,
          ]),
        );
      }),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'items':
        await _splitCheck(g);
      case 'seats':
        await _splitBySeat(unpaid);
      case 'equal':
        final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
            builder: (_) => PaymentScreen.openOrders(
                orderIds: g.unpaidOrderIds, label: t.title, shares: guests)));
        if (mounted) {
          if (done == true) {
            refresh(silent: true);
          }
        }
    }
  }

  /// One check per seat: every seat's items move to a new check, except the
  /// first seat when all items have a seat (it keeps the original check).
  Future<void> _splitBySeat(List<KitchenOrder> unpaid) async {
    final api = context.read<StaffApi>();
    var made = 0;
    try {
      for (final o in unpaid) {
        final lines = o.items.where((l) => l.status != 'cancelled').toList();
        final bySeat = <int, Map<int, int>>{};
        for (final l in lines.where((l) => l.seat != null)) {
          bySeat.putIfAbsent(l.seat!, () => {})[l.id] = l.quantity;
        }
        final seats = bySeat.keys.toList()..sort();
        final allSeated = lines.every((l) => l.seat != null);
        for (final s in allSeated ? seats.skip(1) : seats) {
          await api.splitCheck(o.id, bySeat[s]!);
          made++;
        }
      }
      if (mounted) {
        showMessage(
            context,
            made == 0
                ? tr('Nothing to split')
                : '$made ${tr('new checks created')}');
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
    refresh(silent: true);
  }

  Future<void> _cancelOrder(KitchenOrder o) async {
    final api = context.read<StaffApi>();
    final done = await showVoidSheet(context,
        title: '${tr('Cancel order')} #${o.tokenNo}',
        subtitle: tr('The kitchen will stop preparing this order.'),
        action: tr('Cancel order'),
        onSubmit: (
                {required quantity, required reasonCode, note, managerPin}) =>
            api.cancelOrders([o.id],
                reasonCode: reasonCode, note: note, managerPin: managerPin));
    if (done == null || !mounted) return;
    _printVoid(o, [
      for (final l in o.items)
        if (l.status != 'cancelled') (l, l.quantity)
    ]);
    showMessage(context, tr('Order cancelled'));
    refresh(silent: true);
  }

  Future<void> _cancelItem(KitchenOrder o, OrderLine l) async {
    final api = context.read<StaffApi>();
    final isLast = o.items
        .where(
            (x) => x.status != 'cancelled' && x.id != l.id && x.comboId != l.id)
        .isEmpty;
    final qty = await showVoidSheet(context,
        title: '${tr('Cancel item')}: ${l.title}',
        subtitle: '${t.title} · #${o.tokenNo}',
        action: tr('Cancel item'),
        // The server only cancels a combo line as a whole.
        maxQuantity: l.isCombo ? 1 : l.quantity,
        onSubmit: (
                {required quantity, required reasonCode, note, managerPin}) =>
            // Nothing would be left on the order, so cancel all of it.
            // Otherwise an empty order keeps the table busy.
            isLast && (l.isCombo || quantity >= l.quantity)
                ? api.cancelOrders([o.id],
                    reasonCode: reasonCode, note: note, managerPin: managerPin)
                : api.voidSentItem(l.id,
                    quantity: quantity,
                    reasonCode: reasonCode,
                    note: note,
                    managerPin: managerPin));
    if (qty == null || !mounted) return;
    _printVoid(
        o,
        l.isCombo
            ? [
                for (final x in o.items)
                  if (x.comboId == l.id && x.status != 'cancelled')
                    (x, x.quantity)
              ]
            : [(l, qty)]);
    showMessage(context, tr('Item cancelled'));
    refresh(silent: true);
  }

  /// Tells the kitchen on paper to stop. Held courses were never printed and
  /// served food is already gone, so neither needs a ticket.
  void _printVoid(KitchenOrder o, List<(OrderLine, int)> lines) =>
      printKitchenAndReport(context,
          tokenNo: o.tokenNo,
          typeLabel: tr('Dine-in'),
          tableTitle: t.title,
          kot: (
            lines: [
              for (final (l, qty) in lines)
                if (!l.held && l.status != 'delivered') kotFromOrder(l, qty)
            ],
            banner: 'VOID'
          ));

  Future<void> _fire(KitchenOrder o) async {
    final held = o.items.where((l) => l.held).map((l) => l.course ?? 2);
    if (held.isEmpty) return;
    final next = held.reduce((a, b) => a < b ? a : b);
    try {
      final firing = o.items
          .where((l) => l.held && (l.course ?? 2) == next)
          .map(kotFromOrder)
          .toList();
      final n = await context.read<StaffApi>().fireCourse(o.id, course: next);
      if (mounted && n > 0) {
        printKitchenAndReport(context,
            tokenNo: o.tokenNo,
            typeLabel: tr('Dine-in'),
            tableTitle: t.title,
            kot: (lines: firing, banner: 'FIRE COURSE $next'));
      }
      if (mounted) {
        showMessage(
            context,
            n > 0
                ? '${tr('Course')} $next ${tr('sent to the kitchen')}'
                : tr('Nothing on hold'));
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
    refresh(silent: true);
  }

  Widget _tag(String text, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
            color: c.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(6)),
        child: Text(text,
            style:
                TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c)),
      );

  Widget _quickActions(OrderGroup g) {
    Widget chip(IconData icon, String label, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onTap,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  AppIcon(icon, size: 18, color: _ink),
                  const SizedBox(width: 6),
                  Text(tr(label),
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, color: _ink)),
                ]),
              ),
            ),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        chip(Icons.call_split, 'Split bill', () => _splitBill(g)),
        chip(Icons.open_with, 'Move table', _moveTable),
        if (!t.isLinked) chip(Icons.merge_type, 'Merge table', _mergeTable),
        if (t.isLinked) chip(Icons.link_off, 'Unlink tables', _unlink),
        chip(Icons.swap_horiz, 'Move items', () => _moveItems(g)),
      ]),
    );
  }

  Future<void> _printBill(OrderGroup g) =>
      printBill(context, g.unpaidOrderIds, t.title);

  Future<Map<int, int>?> _selectItems(KitchenOrder o, String title) {
    final lines = o.items.where((l) => l.status != 'cancelled').toList();
    final picked = <int, int>{};
    return showModalBottomSheet<Map<int, int>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => FractionallySizedBox(
          heightFactor: 0.75,
          child: Column(children: [
            ListTile(
              title: Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 18)),
              subtitle: Text('Token #${o.tokenNo}'),
              trailing: TextButton(
                onPressed: () => setSheet(() {
                  if (picked.length == lines.length) {
                    picked.clear();
                  } else {
                    for (final l in lines) {
                      picked[l.id] = l.quantity;
                    }
                  }
                }),
                child: Text(
                    picked.length == lines.length ? tr('Clear') : 'Select all'),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(children: [
                for (final l in lines)
                  ListTile(
                    leading: Checkbox(
                      value: picked.containsKey(l.id),
                      onChanged: (v) => setSheet(() => v == true
                          ? picked[l.id] = l.quantity
                          : picked.remove(l.id)),
                    ),
                    title: Text(
                        '${l.title}${l.variant != null ? ' (${l.variant})' : ''}'),
                    subtitle: Text('${l.quantity} on order'),
                    trailing: picked.containsKey(l.id) && l.quantity > 1
                        ? QtyStepper(
                            value: picked[l.id]!,
                            canRemove: false,
                            onChanged: (v) => setSheet(
                                () => picked[l.id] = v.clamp(1, l.quantity)),
                          )
                        : null,
                  ),
              ]),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52)),
                  onPressed: picked.isEmpty
                      ? null
                      : () => Navigator.pop(ctx, Map<int, int>.from(picked)),
                  child: Text(
                      'Continue with ${picked.values.fold(0, (a, b) => a + b)} item(s)'),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  static const _soft = Color(0xFFF1F5F9);
  static const _ink = Color(0xFF0F172A);
  static const _slate = Color(0xFF64748B);
  static const _green = Color(0xFF44A13D);

  double _sum(Iterable<OrderLine> lines) => lines
      .where((l) => l.status != 'cancelled')
      .fold(0.0, (s, l) => s + l.price * l.quantity);

  int _count(Iterable<OrderLine> lines) => lines
      .where((l) => l.status != 'cancelled')
      .fold(0, (s, l) => s + l.quantity);

  Widget _header(OrderGroup g, Money money) {
    final lines = g.orders.expand((o) => o.items);
    final c = t.status.color;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: c.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12)),
          child: AppIcon(Icons.table_restaurant, color: c),
        ),
        const SizedBox(width: 12),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Flexible(
                child: Text(tr(t.status.label),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 15, color: c)),
              ),
            ]),
            const SizedBox(height: 2),
            Text(
                [
                  '${g.orders.length} ${tr('orders')}',
                  '${_count(lines)} ${tr('items')}',
                ].join(' · '),
                style: const TextStyle(fontSize: 13, color: _slate)),
          ]),
        ),
        Text(money.format(_sum(lines)),
            style: const TextStyle(
                fontWeight: FontWeight.w900, fontSize: 24, color: _ink)),
      ]),
    );
  }

  Widget _orderBlock(KitchenOrder o, Money money, StaffApi api) {
    final paid = o.isPaid;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      decoration: BoxDecoration(
          color: Colors.white, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('#${o.tokenNo}',
              style: const TextStyle(
                  fontWeight: FontWeight.w900, fontSize: 17, color: _ink)),
          const SizedBox(width: 8),
          Text('${_count(o.items)} ${tr('items')}',
              style: const TextStyle(fontSize: 13, color: _slate)),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
                color: paid ? const Color(0xFFDCFCE7) : const Color(0xFFFFF7ED),
                borderRadius: BorderRadius.circular(20)),
            child: Text(paid ? tr('Paid') : tr('Unpaid'),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: paid
                        ? const Color(0xFF15803D)
                        : const Color(0xFFB45309))),
          ),
          const Spacer(),
          if (o.items.any((l) => l.held))
            TextButton.icon(
              onPressed: () => _fire(o),
              icon: const AppIcon(Icons.local_fire_department,
                  size: 18, color: Color(0xFFEA580C)),
              label: Text(tr('Fire next course'),
                  style: const TextStyle(
                      color: Color(0xFFEA580C), fontWeight: FontWeight.w800)),
            ),
          if (o.items.any((l) => l.status == 'completed'))
            TextButton(
              onPressed: () =>
                  _run(() => api.serveAllReady(o.id), 'Marked as served'),
              child: Text(tr('Serve all ready')),
            ),
          if (widget.cashier && !paid)
            IconButton(
              tooltip: tr('Cancel order'),
              onPressed: () => _cancelOrder(o),
              icon: const AppIcon(Icons.close, size: 20, color: _slate),
            ),
        ]),
        const SizedBox(height: 4),
        for (final l in o.items)
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 6, 8, 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 30,
                child: Text('${l.quantity}×',
                    style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: _ink)),
              ),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l.title,
                          style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: l.status == 'cancelled' ? _slate : _ink,
                              decoration: l.status == 'cancelled'
                                  ? TextDecoration.lineThrough
                                  : null)),
                      if (l.variant != null)
                        Text(l.variant!,
                            style:
                                const TextStyle(fontSize: 12, color: _slate)),
                      if (_subtitle(l) != null)
                        DefaultTextStyle.merge(
                            style: const TextStyle(fontSize: 12, color: _slate),
                            child: _subtitle(l)!),
                      const SizedBox(height: 3),
                      Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              Container(
                                  width: 7,
                                  height: 7,
                                  decoration: BoxDecoration(
                                      color: l.held
                                          ? _slate
                                          : itemStatusColor(l.status),
                                      shape: BoxShape.circle)),
                              const SizedBox(width: 5),
                              Text(l.held ? tr('On hold') : tr(l.statusLabel),
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: l.held
                                          ? _slate
                                          : itemStatusColor(l.status))),
                            ]),
                            if (l.course != null && l.course! > 1 || l.held)
                              _tag(
                                  'C${l.course ?? 2}', const Color(0xFFEA580C)),
                            if (l.seat != null)
                              _tag('${tr('Seat')} ${l.seat}',
                                  const Color(0xFF4F46E5)),
                          ]),
                    ]),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(money.format(l.price * l.quantity),
                    style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: _ink)),
                if (l.status == 'completed')
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: SizedBox(
                      height: 32,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFDCF2D8),
                            foregroundColor: const Color(0xFF2E7D32),
                            padding:
                                const EdgeInsets.symmetric(horizontal: 12)),
                        onPressed: () => _run(
                            () => api.serveItem(l.id), '${l.title} served'),
                        child: Text(tr('Serve'),
                            style:
                                const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
              ]),
              if (widget.cashier && !paid)
                l.status == 'cancelled' || l.comboId != null
                    ? const SizedBox(width: 44)
                    : IconButton(
                        tooltip: tr('Cancel item'),
                        constraints:
                            const BoxConstraints(minWidth: 44, minHeight: 44),
                        onPressed: () => _cancelItem(o, l),
                        icon: const AppIcon(Icons.remove_circle_outline,
                            size: 20, color: _slate),
                      ),
            ]),
          ),
      ]),
    );
  }

  Widget? _subtitle(OrderLine l) {
    final parts = [
      if (l.addons.isNotEmpty) l.addons.map((a) => '+ $a').join(', '),
      if (l.notes?.isNotEmpty == true) '“${l.notes}”',
    ];
    return parts.isEmpty ? null : Text(parts.join('  '));
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final money = context.read<PosData>().money;
    final g = value;
    final api = context.read<StaffApi>();
    final canManage = session.canTakeOrders; // table actions need POS / ORDERS
    final hasOrders = g != null && g.orders.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.title, style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(
            [
              t.floor,
              if (t.seats != null) '${t.seats} seats',
              if (t.elapsed != null) t.elapsed!,
              if (t.isLinked) 'linked with ${t.linkedTableTitle}',
            ].join(' · '),
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
        ]),
        actions: [
          if (canManage)
            PopupMenuButton<String>(
              tooltip: tr('Table actions'),
              onSelected: (v) {
                switch (v) {
                  case 'move':
                    _moveTable();
                  case 'merge':
                    _mergeTable();
                  case 'unlink':
                    _unlink();
                  case 'items':
                    if (g != null) _moveItems(g);
                  case 'split':
                    if (g != null) _splitBill(g);
                  case 'bill':
                    if (g != null) _printBill(g);
                }
              },
              itemBuilder: (_) => [
                if (hasOrders)
                  PopupMenuItem(
                      value: 'move',
                      child: ListTile(
                          leading: AppIcon(Icons.open_with),
                          title: Text(tr('Move table')))),
                if (!t.isLinked)
                  PopupMenuItem(
                      value: 'merge',
                      child: ListTile(
                          leading: AppIcon(Icons.merge_type),
                          title: Text(tr('Merge table')))),
                if (t.isLinked)
                  PopupMenuItem(
                      value: 'unlink',
                      child: ListTile(
                          leading: AppIcon(Icons.link_off),
                          title: Text(tr('Unlink tables')))),
                if (hasOrders)
                  PopupMenuItem(
                      value: 'items',
                      child: ListTile(
                          leading: AppIcon(Icons.swap_horiz),
                          title: Text(tr('Move items')))),
                if (hasOrders)
                  PopupMenuItem(
                      value: 'split',
                      child: ListTile(
                          leading: AppIcon(Icons.call_split),
                          title: Text(tr('Split bill')))),
                if (hasOrders)
                  PopupMenuItem(
                      value: 'bill',
                      child: ListTile(
                          leading: AppIcon(Icons.print_outlined),
                          title: Text(tr('Print bill')))),
              ],
            ),
        ],
      ),
      body: loadingFirst
          ? const SkeletonDetail()
          : loadError != null && g == null
              ? ErrorView(message: loadError!, onRetry: refresh)
              : RefreshIndicator(
                  onRefresh: refresh,
                  child: !hasOrders
                      ? EmptyView(
                          icon: Icons.event_seat_outlined,
                          text: tr(
                              'Ready for guests.\nTap “New order” to start.'))
                      : ColoredBox(
                          color: _soft,
                          child: ListView(
                              padding:
                                  const EdgeInsets.fromLTRB(12, 12, 12, 20),
                              children: [
                                _header(g, money),
                                const SizedBox(height: 10),
                                if (canManage &&
                                    g.orders.any((o) => !o.isPaid)) ...[
                                  _quickActions(g),
                                  const SizedBox(height: 10),
                                ],
                                for (final o in g.orders) ...[
                                  _orderBlock(o, money, api),
                                  const SizedBox(height: 8),
                                ],
                              ]),
                        ),
                ),
      bottomNavigationBar: Container(
        color: Colors.white,
        padding: EdgeInsets.fromLTRB(
            12, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
        child: Row(children: [
          Expanded(
            child: SizedBox(
              height: 52,
              child: (hasOrders && widget.cashier)
                  ? FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: _soft,
                          foregroundColor: _ink,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12))),
                      onPressed: session.canTakeOrders ? _addItems : null,
                      icon: const AppIcon(Icons.add, color: _ink),
                      label: Text(tr('Add items'),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                    )
                  : FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: _green,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12))),
                      onPressed: session.canTakeOrders ? _addItems : null,
                      icon: const AppIcon(Icons.add, color: Colors.white),
                      label: Text(hasOrders ? tr('Add items') : tr('New order'),
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
            ),
          ),
          if (hasOrders) ...[
            const SizedBox(width: 8),
            SizedBox(
              width: 52,
              height: 52,
              child: Tooltip(
                message: tr('Print bill'),
                child: Material(
                  color: _soft,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _printBill(g),
                    child: const AppIcon(Icons.print_outlined, color: _ink),
                  ),
                ),
              ),
            ),
          ],
          if (hasOrders && widget.cashier) ...[
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: _green,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12))),
                  onPressed: () => _pay(g),
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const AppIcon(Icons.payments_outlined,
                            color: Colors.white),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                              '${tr('Pay')} ${money.format(g.orders.expand((o) => o.items).where((l) => l.status != 'cancelled').fold(0.0, (s, l) => s + l.price * l.quantity))}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800)),
                        ),
                      ]),
                ),
              ),
            ),
          ],
        ]),
      ),
    );
  }
}
