import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/cart.dart';
import '../models/menu.dart';
import '../state/cart.dart';
import '../core/api.dart';
import '../core/staff_api.dart';
import '../state/held_orders.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import 'cart_panel.dart';
import 'item_options_sheet.dart';

/// Menu + ticket. Used as the cashier's "New sale" tab, and pushed for a
/// table when a waiter or cashier takes / adds to a table's order.
class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, this.table});
  final StoreTable? table;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  late final Cart _cart;
  int? _category;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _cart = Cart();
    if (widget.table != null) {
      _cart.setTable(widget.table);
    } else {
      _cart.dining = DiningType.takeaway;
    }
  }

  @override
  void dispose() {
    _cart.dispose();
    super.dispose();
  }

  Future<void> _tapItem(MenuItem item) async {
    if (item.isSoldOut) return;
    if (item.hasOptions) {
      final line = await showModalBottomSheet<CartLine>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => ItemOptionsSheet(item: item),
      );
      if (line != null) _cart.add(line);
    } else {
      _cart.add(CartLine(item: item));
    }
  }

  Future<void> _toggleSoldOut(MenuItem item) async {
    final session = context.read<Session>();
    if (!session.canCashier) return;
    final makeSoldOut = !item.isSoldOut;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.title),
        content: Text(makeSoldOut
            ? 'Mark as sold out (86)? Guests and staff won\'t be able to order it.'
            : 'Mark as available again?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Back')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(makeSoldOut ? 'Sold out' : 'Available')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final api = context.read<StaffApi>();
    final data = context.read<PosData>();
    try {
      await api.setSoldOut(item.id, makeSoldOut);
      await data.load(force: true);
      if (mounted) {
        showMessage(
            context,
            makeSoldOut
                ? '${item.title} is sold out'
                : '${item.title} is available');
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  Future<void> _recall() async {
    final held = await HeldOrders.list();
    if (!mounted) return;
    if (held.isEmpty) return showMessage(context, 'No held orders');
    final money = context.read<PosData>().money;
    final pick = await showModalBottomSheet<HeldOrder>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => FractionallySizedBox(
          heightFactor: 0.7,
          child: Column(children: [
            const ListTile(
                title: Text('Held orders',
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
            Expanded(
              child: ListView(children: [
                for (final h in held)
                  ListTile(
                    leading: const CircleAvatar(child: Icon(Icons.pause)),
                    title: Text(h.label),
                    subtitle: Text(
                        '${h.itemCount} items · ${TimeOfDay.fromDateTime(h.savedAt).format(ctx)}'),
                    onTap: () => Navigator.pop(ctx, h),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await HeldOrders.remove(h.id);
                        setS(() => held.remove(h));
                      },
                    ),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
    if (pick == null || !mounted) return;
    if (!_cart.isEmpty) {
      final replace = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Replace current order?'),
          content:
              const Text('The items on the current ticket will be cleared.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Back')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Replace')),
          ],
        ),
      );
      if (replace != true || !mounted) return;
    }
    final skipped = HeldOrders.restore(pick, _cart, context.read<PosData>());
    await HeldOrders.remove(pick.id);
    if (mounted) {
      showMessage(
          context,
          skipped > 0
              ? '$skipped item(s) are no longer on the menu'
              : 'Recalled “${pick.label}” · ${money.format(_cart.totals(context.read<PosData>().serviceChargePct).total)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = context.watch<PosData>();
    final pushed = widget.table != null;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    // Keep clear of the system navigation bar (Android 15 draws edge-to-edge).
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    var items = data.items;
    if (_category != null) {
      items = items.where((i) => i.categoryId == _category).toList();
    }
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      items =
          data.items.where((i) => i.title.toLowerCase().contains(q)).toList();
    }

    final menu = Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Row(children: [
          Expanded(
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                hintText: 'Search menu',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          if (!pushed) ...[
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: _recall,
              icon: const Icon(Icons.history),
              label: const Text('Held'),
            ),
          ],
        ]),
      ),
      SizedBox(
        height: 52,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          children: [
            _chip('All', _category == null,
                () => setState(() => _category = null)),
            for (final c in data.categories)
              _chip(c.title, _category == c.id,
                  () => setState(() => _category = c.id)),
          ],
        ),
      ),
      Expanded(
        child: items.isEmpty
            ? Center(
                child: Text('No items',
                    style: TextStyle(color: Colors.grey.shade600)))
            : GridView.builder(
                padding: EdgeInsets.fromLTRB(
                    12, 4, 12, (wide ? 12 : 96) + safeBottom),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 190,
                  mainAxisExtent: 196,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: items.length,
                itemBuilder: (_, i) => _ItemTile(
                    item: items[i],
                    onTap: () => _tapItem(items[i]),
                    onLongPress: () => _toggleSoldOut(items[i])),
              ),
      ),
    ]);

    final body = wide
        ? Row(children: [
            Expanded(flex: 3, child: menu),
            SizedBox(
              width: 380,
              child: Material(
                  color: Colors.white,
                  child: CartPanel(cart: _cart, closeOnDone: pushed)),
            ),
          ])
        : Stack(children: [
            menu,
            Positioned(
                left: 12,
                right: 12,
                bottom: 12 + safeBottom,
                child: _CartBar(cart: _cart, closeOnDone: pushed)),
          ]);

    if (!pushed) return body;
    return Scaffold(
      appBar: AppBar(title: Text('${widget.table!.title} · New order')),
      body: body,
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
            label: Text(label), selected: selected, onSelected: (_) => onTap()),
      );
}

class _ItemTile extends StatelessWidget {
  const _ItemTile({required this.item, required this.onTap, this.onLongPress});
  final MenuItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final data = context.read<PosData>();
    final url = data.imageUrl(item.image);
    return Opacity(
      opacity: item.isSoldOut ? 0.45 : 1,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Stack(fit: StackFit.expand, children: [
                url == null
                    ? Container(
                        color: Colors.grey.shade100,
                        child: Icon(Icons.restaurant,
                            color: Colors.grey.shade400, size: 40))
                    : CachedNetworkImage(
                        imageUrl: url,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => Container(
                            color: Colors.grey.shade100,
                            child: Icon(Icons.restaurant,
                                color: Colors.grey.shade400)),
                      ),
                if (item.isSoldOut)
                  Container(
                    color: Colors.black45,
                    alignment: Alignment.center,
                    child: const Text('SOLD OUT',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w800)),
                  ),
                if (item.hasOptions)
                  const Positioned(
                      right: 6,
                      top: 6,
                      child: CircleAvatar(
                          radius: 12,
                          backgroundColor: Colors.white,
                          child: Icon(Icons.tune, size: 14))),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, height: 1.2)),
                    const SizedBox(height: 4),
                    Text(data.money.format(item.price),
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700)),
                  ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _CartBar extends StatelessWidget {
  const _CartBar({required this.cart, required this.closeOnDone});
  final Cart cart;
  final bool closeOnDone;

  @override
  Widget build(BuildContext context) {
    final data = context.read<PosData>();
    return ListenableBuilder(
      listenable: cart,
      builder: (context, _) {
        if (cart.isEmpty) return const SizedBox.shrink();
        final t = cart.totals(data.serviceChargePct);
        return FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(58)),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('Current order')),
              body: CartPanel(
                  cart: cart, closeOnDone: closeOnDone, popOnDone: true),
            ),
          )),
          child: Row(children: [
            CircleAvatar(
                radius: 14,
                backgroundColor: Colors.white24,
                child: Text('${cart.count}',
                    style: const TextStyle(color: Colors.white, fontSize: 13))),
            const SizedBox(width: 12),
            const Text('View order'),
            const Spacer(),
            Text(data.money.format(t.total)),
          ]),
        );
      },
    );
  }
}
