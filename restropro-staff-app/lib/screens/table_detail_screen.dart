import 'package:flutter/material.dart';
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
          if (o.items.any((l) => l.status == 'completed'))
            TextButton(
              onPressed: () =>
                  _run(() => api.serveAllReady(o.id), 'Marked as served'),
              child: Text(tr('Serve all ready')),
            ),
          if (widget.cashier && !paid)
            IconButton(
              tooltip: tr('Cancel order'),
              onPressed: () async {
                if (await _confirm(
                        'Cancel token #${o.tokenNo}?',
                        'The kitchen will stop preparing this order.',
                        tr('Cancel order'),
                        danger: true) &&
                    mounted) {
                  await _run(() => api.cancelOrders([o.id]), 'Order cancelled');
                }
              },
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
                      Row(children: [
                        Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                                color: itemStatusColor(l.status),
                                shape: BoxShape.circle)),
                        const SizedBox(width: 5),
                        Text(tr(l.statusLabel),
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: itemStatusColor(l.status))),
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
                    if (g != null) _splitCheck(g);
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
                          title: Text(tr('Split check')))),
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
          ? const Center(child: CircularProgressIndicator())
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
