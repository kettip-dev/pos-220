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
import '../widgets/customer_sheet.dart';
import '../widgets/table_picker.dart';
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
  bool _photos = false;

  @override
  void initState() {
    super.initState();
    _cart = Cart()..addListener(_onCart);
    if (widget.table != null) {
      _cart.setTable(widget.table);
    } else {
      _cart.dining = DiningType.takeaway;
    }
  }

  void _onCart() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _cart.removeListener(_onCart);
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

    final tones = <int, Color>{
      for (var i = 0; i < data.categories.length; i++)
        data.categories[i].id: categoryTone(i)
    };
    final menu = Column(children: [
      _OrderSetup(cart: _cart, lockTable: pushed),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Row(children: [
          Expanded(
            child: SizedBox(
              height: 48,
              child: TextField(
                onChanged: (v) => setState(() => _query = v.trim()),
                decoration: InputDecoration(
                  hintText: 'Search menu items…',
                  prefixIcon: const Icon(Icons.search),
                  contentPadding: EdgeInsets.zero,
                  filled: true,
                  fillColor: Colors.white,
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(
                          color: Theme.of(context).colorScheme.primary,
                          width: 2)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _SquareButton(
            icon: _photos ? Icons.text_fields : Icons.image_outlined,
            tooltip: _photos ? 'Text tiles' : 'Photo tiles',
            onTap: () => setState(() => _photos = !_photos),
          ),
          if (!pushed) ...[
            const SizedBox(width: 8),
            _SquareButton(
                icon: Icons.history, tooltip: 'Held orders', onTap: _recall),
          ],
        ]),
      ),
      SizedBox(
        height: 54,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          children: [
            _CategoryChip(
                label: 'All',
                count: data.items.length,
                color: const Color(0xFF0D233A),
                selected: _category == null,
                onTap: () => setState(() => _category = null)),
            for (final c in data.categories)
              _CategoryChip(
                  label: c.title,
                  count: data.items.where((i) => i.categoryId == c.id).length,
                  color: tones[c.id]!,
                  selected: _category == c.id,
                  onTap: () => setState(() => _category = c.id)),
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
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 200,
                  mainAxisExtent: _photos ? 196 : 140,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: items.length,
                itemBuilder: (_, i) => _ItemTile(
                    item: items[i],
                    photo: _photos,
                    tone: tones[items[i].categoryId] ?? const Color(0xFF0D233A),
                    inCart: _cart.lines
                        .where((l) => l.item.id == items[i].id)
                        .fold(0, (s, l) => s + l.quantity),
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
                  child: CartPanel(
                      cart: _cart, closeOnDone: pushed, showSetup: false)),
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
}

/// Category colours, same order as the web POS (CategoryTones.js).
Color categoryTone(int i) => const [
      Color(0xFFD97706),
      Color(0xFF0284C7),
      Color(0xFF7C3AED),
      Color(0xFF059669),
      Color(0xFFEA580C),
      Color(0xFFE11D48),
      Color(0xFF0D9488),
      Color(0xFF4F46E5),
      Color(0xFF4D7C0F),
      Color(0xFFC026D3),
    ][i % 10];

class _ItemTile extends StatelessWidget {
  const _ItemTile(
      {required this.item,
      required this.onTap,
      required this.tone,
      this.photo = false,
      this.inCart = 0,
      this.onLongPress});
  final MenuItem item;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Color tone;
  final bool photo;
  final int inCart;

  @override
  Widget build(BuildContext context) {
    final data = context.read<PosData>();
    final url = photo ? data.imageUrl(item.image) : null;
    final dark = HSLColor.fromColor(tone)
        .withLightness(
            (HSLColor.fromColor(tone).lightness - 0.12).clamp(0.0, 1.0))
        .toColor();
    return Material(
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      color: tone,
      elevation: 1,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(fit: StackFit.expand, children: [
          if (url != null)
            CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => const SizedBox.shrink(),
            )
          else
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [tone, dark]),
              ),
            ),
          if (url != null)
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.3, 1],
                    colors: [Colors.transparent, Color(0xE6000000)]),
              ),
            ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(item.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          height: 1.2,
                          shadows: [
                            Shadow(color: Color(0x40000000), blurRadius: 2)
                          ])),
                  const SizedBox(height: 4),
                  Text(data.money.format(item.price),
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 17)),
                ]),
          ),
          if (item.hasOptions)
            Positioned(
              left: 10,
              top: 10,
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    shape: BoxShape.circle,
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.4))),
                child: const Icon(Icons.tune, size: 15, color: Colors.white),
              ),
            ),
          if (inCart > 0)
            Positioned(
              right: 8,
              top: 8,
              child: Container(
                constraints: const BoxConstraints(minWidth: 26),
                height: 26,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                    color: const Color(0xFFF97316),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: Colors.white, width: 2)),
                child: Text('$inCart',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 12)),
              ),
            ),
          if (item.isSoldOut)
            Container(
              color: const Color(0x8C0F172A),
              alignment: Alignment.center,
              child: Transform.rotate(
                angle: -0.2,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                      color: const Color(0xE6DC2626),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.white, width: 2)),
                  child: const Text('SOLD OUT',
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.5)),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _SquareButton extends StatelessWidget {
  const _SquareButton(
      {required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFFE2E8F0))),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: SizedBox(
              width: 48,
              height: 48,
              child: Icon(icon, color: const Color(0xFF475569))),
        ),
      ),
    );
  }
}

class _CategoryChip extends StatelessWidget {
  const _CategoryChip(
      {required this.label,
      required this.count,
      required this.color,
      required this.selected,
      required this.onTap});
  final String label;
  final int count;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: selected ? color : color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [
              if (!selected) ...[
                Container(
                    width: 8,
                    height: 8,
                    decoration:
                        BoxDecoration(color: color, shape: BoxShape.circle)),
                const SizedBox(width: 6),
              ],
              Text(label,
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color:
                          selected ? Colors.white : const Color(0xFF1E293B))),
              const SizedBox(width: 6),
              Text('$count',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color:
                          selected ? Colors.white70 : const Color(0xFF94A3B8))),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Order type tabs + table and customer pickers, like the top of the web POS.
class _OrderSetup extends StatelessWidget {
  const _OrderSetup({required this.cart, required this.lockTable});
  final Cart cart;
  final bool lockTable;

  Future<void> _pickTable(BuildContext context) async {
    final picked = await pickLiveTable(context,
        title: 'Pick a table', selectedId: cart.table?.id);
    if (picked == null) return;
    cart.setTable(StoreTable(
        id: picked.id,
        title: picked.title,
        floor: picked.floor,
        seats: picked.seats));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: cart,
      builder: (context, _) {
        final c = cart.customer;
        final tabs = Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0))),
          child: Row(children: [
            for (final d in DiningType.values)
              Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: lockTable ? null : () => cart.setDining(d),
                  child: Container(
                    height: 44,
                    decoration: BoxDecoration(
                      color: cart.dining == d
                          ? const Color(0xFF0F172A)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                              switch (d) {
                                DiningType.dinein => Icons.restaurant,
                                DiningType.takeaway => Icons.shopping_bag,
                                DiningType.delivery => Icons.delivery_dining,
                              },
                              size: 18,
                              color: cart.dining == d
                                  ? Colors.white
                                  : switch (d) {
                                      DiningType.dinein =>
                                        const Color(0xFF64748B),
                                      DiningType.takeaway =>
                                        const Color(0xFF38BDF8),
                                      DiningType.delivery =>
                                        const Color(0xFFF97316),
                                    }),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                                switch (d) {
                                  DiningType.dinein => 'Dine-In',
                                  DiningType.takeaway => 'Take Away',
                                  DiningType.delivery => 'Delivery',
                                },
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: cart.dining == d
                                        ? Colors.white
                                        : const Color(0xFF334155))),
                          ),
                        ]),
                  ),
                ),
              ),
          ]),
        );

        Widget picker(
                {required IconData icon,
                required String label,
                required String value,
                VoidCallback? onTap,
                Widget? trailing}) =>
            Expanded(
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(children: [
                    CircleAvatar(
                        radius: 18,
                        backgroundColor: const Color(0xFFF1F5F9),
                        child: Icon(icon,
                            size: 20, color: const Color(0xFF64748B))),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(label,
                                style: const TextStyle(
                                    fontSize: 12, color: Color(0xFF64748B))),
                            Text(value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0F172A))),
                          ]),
                    ),
                    trailing ??
                        (onTap == null
                            ? const SizedBox.shrink()
                            : const Icon(Icons.expand_more,
                                color: Color(0xFF94A3B8))),
                  ]),
                ),
              ),
            );

        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Column(children: [
            tabs,
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFFE2E8F0))),
              child: IntrinsicHeight(
                child: Row(children: [
                  if (cart.dining == DiningType.dinein) ...[
                    picker(
                      icon: Icons.chair_outlined,
                      label: 'Table',
                      value: cart.table?.title ?? 'Select Table',
                      onTap: lockTable ? null : () => _pickTable(context),
                    ),
                    const VerticalDivider(
                        width: 1,
                        indent: 10,
                        endIndent: 10,
                        color: Color(0xFFE2E8F0)),
                  ],
                  picker(
                    icon: Icons.person_outline,
                    label: 'Customer',
                    value: c == null
                        ? 'WALK-IN CUSTOMER'
                        : (c.name.isEmpty ? c.phone : c.name),
                    onTap: () async {
                      final picked = await pickCustomer(context);
                      if (picked != null) cart.setCustomer(picked);
                    },
                    trailing: c == null
                        ? null
                        : IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => cart.setCustomer(null),
                            icon: const Icon(Icons.close,
                                size: 18, color: Color(0xFF94A3B8))),
                  ),
                ]),
              ),
            ),
          ]),
        );
      },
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
                  cart: cart,
                  closeOnDone: closeOnDone,
                  popOnDone: true,
                  showSetup: false),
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
