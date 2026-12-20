import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/receipt_printer.dart';
import '../core/staff_api.dart';
import '../models/live_table.dart';
import '../models/menu.dart';
import '../models/orders.dart';
import '../models/receipt.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/common.dart';
import '../widgets/table_picker.dart';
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
      return showMessage(context, 'Everything on this table is already paid.');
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
              child: const Text('Back')),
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
      showMessage(context, 'No unpaid orders on this table');
      return null;
    }
    if (open.length == 1) return open.first;
    return showModalBottomSheet<KitchenOrder>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(
              title: Text('Which order?',
                  style: TextStyle(fontWeight: FontWeight.w800))),
          for (final o in open)
            ListTile(
              leading: const Icon(Icons.receipt_outlined),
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
        title: 'Move items to…', allow: (x) => x.id != t.id);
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

  Future<void> _printBill(OrderGroup g) async {
    final data = context.read<PosData>();
    final api = context.read<StaffApi>();
    final session = context.read<Session>();
    final printer = data.defaultPrinter;
    if (printer == null) {
      return showMessage(context,
          'No receipt printer is set up. Add one in Bong POS → Settings → Printers.',
          error: true);
    }
    final ids = g.unpaidOrderIds;
    if (ids.isEmpty) return showMessage(context, 'Nothing unpaid to print');
    try {
      final s = await api.paymentSummary(ids);
      final bill = ReceiptData(
        storeName: data.storeName,
        storeAddress: data.storeAddress,
        storePhone: data.storePhone,
        tokenNo: s.orders.map((o) => o.tokenNo).join(', '),
        tableTitle: t.title,
        diningLabel: 'BILL - Dine-in',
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
                  detail: l.variant,
                  amount: l.price * l.quantity),
        ],
        subtotal: s.subtotal,
        tax: s.tax,
        serviceCharge: s.serviceCharge,
        discount: 0,
        total: s.total,
        payments: const [],
        changeDue: 0,
      );
      final wide = (printer['paper_size']?.toString() ?? '').contains('80');
      await api.printRaw(
          toInt(printer['id']),
          ReceiptPrinter.escPosBase64(bill, data.money, width: wide ? 48 : 32),
          'bill-${t.id}');
      if (mounted) {
        showMessage(context, 'Bill sent to ${printer['name'] ?? 'printer'}');
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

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
                    picked.length == lines.length ? 'Clear' : 'Select all'),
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
              tooltip: 'Table actions',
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
                  const PopupMenuItem(
                      value: 'move',
                      child: ListTile(
                          leading: Icon(Icons.open_with),
                          title: Text('Move table'))),
                if (!t.isLinked)
                  const PopupMenuItem(
                      value: 'merge',
                      child: ListTile(
                          leading: Icon(Icons.merge_type),
                          title: Text('Merge table'))),
                if (t.isLinked)
                  const PopupMenuItem(
                      value: 'unlink',
                      child: ListTile(
                          leading: Icon(Icons.link_off),
                          title: Text('Unlink tables'))),
                if (hasOrders)
                  const PopupMenuItem(
                      value: 'items',
                      child: ListTile(
                          leading: Icon(Icons.swap_horiz),
                          title: Text('Move items'))),
                if (hasOrders)
                  const PopupMenuItem(
                      value: 'split',
                      child: ListTile(
                          leading: Icon(Icons.call_split),
                          title: Text('Split check'))),
                if (hasOrders)
                  const PopupMenuItem(
                      value: 'bill',
                      child: ListTile(
                          leading: Icon(Icons.print_outlined),
                          title: Text('Print bill'))),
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
                      ? const EmptyView(
                          icon: Icons.event_seat_outlined,
                          text: 'Ready for guests.\nTap “New order” to start.')
                      : ListView(padding: const EdgeInsets.all(12), children: [
                          Card(
                            color: t.status.color.withValues(alpha: 0.08),
                            child: ListTile(
                              leading: CircleAvatar(
                                  backgroundColor: t.status.color,
                                  child: const Icon(Icons.table_restaurant,
                                      color: Colors.white)),
                              title: Text(t.status.label,
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: t.status.color)),
                              subtitle: Text(
                                  '${g.orders.length} order(s) · ${g.orders.expand((o) => o.items).where((l) => l.status != 'cancelled').fold(0, (s, l) => s + l.quantity)} items'),
                              trailing: Text(
                                money.format(g.orders
                                    .expand((o) => o.items)
                                    .where((l) => l.status != 'cancelled')
                                    .fold(0.0,
                                        (s, l) => s + l.price * l.quantity)),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800, fontSize: 18),
                              ),
                            ),
                          ),
                          for (final o in g.orders)
                            Card(
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 12, 8, 8),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(children: [
                                        Text('Token #${o.tokenNo}',
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 16)),
                                        const SizedBox(width: 8),
                                        Pill(o.isPaid ? 'Paid' : 'Unpaid',
                                            color: o.isPaid
                                                ? Colors.green
                                                : Colors.orange),
                                        const Spacer(),
                                        if (o.items.any(
                                            (l) => l.status == 'completed'))
                                          TextButton(
                                            onPressed: () => _run(
                                                () => api.serveAllReady(o.id),
                                                'Marked as served'),
                                            child:
                                                const Text('Serve all ready'),
                                          ),
                                        if (widget.cashier && !o.isPaid)
                                          IconButton(
                                            tooltip: 'Cancel order',
                                            onPressed: () async {
                                              if (await _confirm(
                                                      'Cancel token #${o.tokenNo}?',
                                                      'The kitchen will stop preparing this order.',
                                                      'Cancel order',
                                                      danger: true) &&
                                                  mounted) {
                                                await _run(
                                                    () => api
                                                        .cancelOrders([o.id]),
                                                    'Order cancelled');
                                              }
                                            },
                                            icon: const Icon(Icons.close),
                                          ),
                                      ]),
                                      for (final l in o.items)
                                        ListTile(
                                          dense: true,
                                          contentPadding: EdgeInsets.zero,
                                          title: Text(
                                              '${l.quantity} × ${l.title}${l.variant != null ? ' (${l.variant})' : ''}',
                                              style: TextStyle(
                                                  decoration:
                                                      l.status == 'cancelled'
                                                          ? TextDecoration
                                                              .lineThrough
                                                          : null)),
                                          subtitle: _subtitle(l),
                                          trailing: l.status == 'completed'
                                              ? FilledButton.tonal(
                                                  onPressed: () => _run(
                                                      () => api.serveItem(l.id),
                                                      '${l.title} served'),
                                                  child: const Text('Serve'),
                                                )
                                              : Pill(l.statusLabel,
                                                  color: itemStatusColor(
                                                      l.status)),
                                        ),
                                    ]),
                              ),
                            ),
                        ]),
                ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Expanded(
              child: (hasOrders && widget.cashier)
                  ? OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 52)),
                      onPressed: session.canTakeOrders ? _addItems : null,
                      icon: const Icon(Icons.add),
                      label: const Text('Add items'),
                    )
                  : FilledButton.icon(
                      onPressed: session.canTakeOrders ? _addItems : null,
                      icon: const Icon(Icons.add),
                      label: Text(hasOrders ? 'Add items' : 'New order'),
                    ),
            ),
            if (hasOrders && widget.cashier) ...[
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _pay(g),
                  icon: const Icon(Icons.payments_outlined),
                  label: const Text('Pay / Settle'),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
