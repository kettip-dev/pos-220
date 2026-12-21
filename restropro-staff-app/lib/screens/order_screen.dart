import 'dart:async';
import '../l10n/l10n.dart';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../models/cart.dart';
import '../models/menu.dart';
import '../state/cart.dart';
import '../core/api.dart';
import '../core/staff_api.dart';
import '../state/held_orders.dart';
import '../state/pos_data.dart';
import '../state/pos_layout.dart';
import '../state/session.dart';
import '../widgets/common.dart';
import '../widgets/customer_sheet.dart';
import '../widgets/gift_card_sheet.dart';
import '../widgets/open_item_sheet.dart';
import '../widgets/room_picker_sheet.dart';
import '../widgets/table_picker.dart';
import 'cart_panel.dart';
import 'item_options_sheet.dart';

/// Menu + ticket. Used as the cashier's "New sale" tab, and pushed for a
/// table when a waiter or cashier takes / adds to a table's order.
class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, this.table, this.cart});
  final StoreTable? table;

  /// The New sale tab passes the shell's cart so the rail's customer
  /// button can attach a customer to it. Owned by the caller.
  final Cart? cart;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  late final Cart _cart;

  /// Favorites filter, or null for the grouped menu (every category in
  /// one scroll, the rail follows the section at the top).
  int? _category;
  int? _active; // category whose section is at the top of the menu
  final Map<int, GlobalKey> _secKeys = {};
  final _menuView = GlobalKey();
  bool _jumping = false;

  /// Rail tap: Favorites filters; a category scrolls to its section.
  Future<void> _selectCat(int? id) async {
    if (id == _favorites) return setState(() => _category = _favorites);
    final wasFiltered = _category != null;
    setState(() {
      _category = null;
      _active = id;
    });
    if (id == null) return;
    if (wasFiltered) await WidgetsBinding.instance.endOfFrame;
    final ctx = _secKeys[id]?.currentContext;
    if (ctx == null || !ctx.mounted) return;
    _jumping = true;
    await Scrollable.ensureVisible(ctx,
        duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
    _jumping = false;
  }

  /// Scroll-spy: the last section header at or above the top of the menu.
  bool _spy(ScrollNotification n) {
    if (_jumping || n.depth != 0) return false;
    final view = _menuView.currentContext?.findRenderObject() as RenderBox?;
    if (view == null || !view.attached) return false;
    final top = view.localToGlobal(Offset.zero).dy;
    int? best;
    for (final e in _secKeys.entries) {
      final box = e.value.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached || !box.hasSize) continue;
      final y = box.localToGlobal(Offset.zero).dy - top;
      if (y <= 12) {
        if (best == null ||
            y >
                (_secKeys[best]!.currentContext!.findRenderObject()
                            as RenderBox)
                        .localToGlobal(Offset.zero)
                        .dy -
                    top) {
          best = e.key;
        }
      }
    }
    best ??= _secKeys.keys.firstOrNull;
    if (best != _active) setState(() => _active = best);
    return false;
  }

  static const _favorites = -1;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _cart = (widget.cart ?? Cart())..addListener(_onCart);
    if (widget.table != null) {
      _cart.setTable(widget.table);
    } else {
      _cart.dining = DiningType.takeaway;
    }
  }

  Timer? _promoTimer;
  String _promoKey = '';

  void _onCart() {
    if (mounted) setState(() {});
    // Re-check promotions shortly after the ticket stops changing.
    final key = _cart.promoKey;
    if (key == _promoKey) return;
    _promoKey = key;
    _promoTimer?.cancel();
    _promoTimer = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      context
          .read<StaffApi>()
          .evaluatePromotions(_cart)
          .catchError((_) {}); // promotions are a bonus; never block a sale
    });
  }

  @override
  void dispose() {
    _promoTimer?.cancel();
    _cart.removeListener(_onCart);
    if (widget.cart == null) _cart.dispose();
    super.dispose();
  }

  static const _barDivider = SizedBox(
      height: 24, child: VerticalDivider(width: 1, color: Color(0xFFDDE3EA)));

  /// Tablet: one light-grey bar holding order types, search and tools.
  /// Phone: the separate pieces with small gaps.
  Widget _bar(bool wide, List<Widget> children) => wide
      ? Container(
          height: 48,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8)),
          child: Row(children: children),
        )
      : Row(children: children);

  Future<void> _tapItem(MenuItem item) async {
    if (item.isSoldOut) return;
    if (item.hasOptions) {
      final line = await showItemOptions(context, item);
      if (line != null) _cart.add(line);
    } else {
      _cart.add(CartLine(item: item));
    }
  }

  Future<void> _itemMenu(MenuItem item) async {
    final data = context.read<PosData>();
    final cashier = context.read<Session>().canCashier;
    final fav = data.favoriteIds.contains(item.id);
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: Text(item.title,
                  style: const TextStyle(fontWeight: FontWeight.w800))),
          ListTile(
            leading: AppIcon(fav ? Icons.star : Icons.star_border,
                color: Colors.amber.shade700),
            title: Text(fav ? 'Remove from Favorites' : 'Add to Favorites'),
            onTap: () => Navigator.pop(ctx, 'fav'),
          ),
          if (cashier)
            ListTile(
              leading: const AppIcon(Icons.block),
              title: Text(
                  item.isSoldOut ? 'Mark available' : 'Mark sold out (86)'),
              onTap: () => Navigator.pop(ctx, 'sold'),
            ),
        ]),
      ),
    );
    if (!mounted) return;
    if (pick == 'fav') {
      try {
        await data.toggleFavorite(item.id);
      } on ApiException catch (e) {
        if (mounted) showMessage(context, e.message, error: true);
      }
    } else if (pick == 'sold') {
      await _toggleSoldOut(item);
    }
  }

  /// Web "Often with" bar: items often ordered with what is on the ticket.
  final Set<int> _dismissed = {};
  Widget _oftenWith(PosData data) {
    if (_cart.isEmpty) return const SizedBox.shrink();
    final inCart = _cart.lines.map((l) => l.item.id).toSet();
    final score = <int, int>{};
    String anchor = '';
    for (final l in _cart.lines.reversed) {
      final pairs = data.upsellPairs[l.item.id] ?? const [];
      if (pairs.isNotEmpty && anchor.isEmpty) anchor = l.item.title;
      for (var k = 0; k < pairs.length; k++) {
        final id = pairs[k];
        if (inCart.contains(id) || _dismissed.contains(id)) continue;
        score[id] = (score[id] ?? 0) + (pairs.length - k);
      }
    }
    final picks = (score.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value)))
        .map((e) => data.items.where((i) => i.id == e.key).firstOrNull)
        .whereType<MenuItem>()
        .where((i) => !i.isSoldOut)
        .take(4)
        .toList();
    final m = data.money;
    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
          color: Color(0xFFFFFBEB),
          border: Border(top: BorderSide(color: Color(0xFFFDE68A)))),
      child: Row(children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(8)),
          child: const AppIcon(Icons.lightbulb_outline,
              size: 18, color: Color(0xFFD97706)),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 150,
          child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('OFTEN WITH'),
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: Color(0xFFB45309))),
                Text(anchor.isEmpty ? 'this order' : anchor,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700)),
              ]),
        ),
        Expanded(
          child: picks.isEmpty
              ? Text(tr('No suggestions yet'),
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade500))
              : ListView(scrollDirection: Axis.horizontal, children: [
                  for (final it in picks)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 8),
                      child: Material(
                        color: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: const BorderSide(color: Color(0xFFFCD34D))),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _tapItem(it),
                          onLongPress: () =>
                              setState(() => _dismissed.add(it.id)),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(10, 0, 6, 0),
                            child: Row(children: [
                              Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 140),
                                      child: Text(it.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700)),
                                    ),
                                    Text(m.format(it.price),
                                        style: TextStyle(
                                            fontSize: 11,
                                            color: Colors.grey.shade600)),
                                  ]),
                              const SizedBox(width: 8),
                              const CircleAvatar(
                                  radius: 13,
                                  backgroundColor: Color(0xFF2CA01C),
                                  child: AppIcon(Icons.add,
                                      size: 16, color: Colors.white)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                ]),
        ),
      ]),
    );
  }

  /// Web "86 board": everything sold out right now, one tap to bring back.
  Future<void> _soldOutBoard() async {
    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (ctx) => Consumer<PosData>(builder: (ctx, data, _) {
        final out = data.items.where((i) => i.isSoldOut).toList();
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('86 board'),
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
                  Text(tr('Sold-out items. Long-press any menu item to 86 it.'),
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  const SizedBox(height: 10),
                  if (out.isEmpty)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: Text(tr('Nothing is sold out'))),
                    ),
                  Flexible(
                    child: ListView(shrinkWrap: true, children: [
                      for (final it in out)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const AppIcon(Icons.block,
                              color: Color(0xFFE11D48)),
                          title: Text(it.title),
                          trailing: OutlinedButton(
                              onPressed: () => _toggleSoldOut(it),
                              child: Text(tr('Back in stock'))),
                        ),
                    ]),
                  ),
                ]),
          ),
        );
      }),
    );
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
              child: Text(tr('Back'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(makeSoldOut ? 'Sold out' : tr('Available'))),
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
    if (held.isEmpty) return showMessage(context, tr('No held orders'));
    final money = context.read<PosData>().money;
    final pick = await showModalBottomSheet<HeldOrder>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => FractionallySizedBox(
          heightFactor: 0.7,
          child: Column(children: [
            ListTile(
                title: Text(tr('Held orders'),
                    style:
                        TextStyle(fontWeight: FontWeight.w800, fontSize: 18))),
            Expanded(
              child: ListView(children: [
                for (final h in held)
                  ListTile(
                    leading: const CircleAvatar(child: AppIcon(Icons.pause)),
                    title: Text(h.label),
                    subtitle: Text(
                        '${h.itemCount} items · ${TimeOfDay.fromDateTime(h.savedAt).format(ctx)}'),
                    onTap: () => Navigator.pop(ctx, h),
                    trailing: IconButton(
                      icon: const AppIcon(Icons.delete_outline),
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
          title: Text(tr('Replace current order?')),
          content: Text(tr('The items on the current ticket will be cleared.')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('Back'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('Replace'))),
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
    final layout = context.watch<PosLayout>();
    final pushed = widget.table != null;
    final cashier = context.watch<Session>().canCashier;
    _cart.coursesOn = layout.useCourses && data.kitchenEnabled;
    final wide = MediaQuery.sizeOf(context).width >= 900;
    // Keep clear of the system navigation bar (Android 15 draws edge-to-edge).
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    var items = data.items;
    if (_category == _favorites) {
      items = items.where((i) => data.favoriteIds.contains(i.id)).toList();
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
    final cats = <(int?, String, int, Color)>[
      if (data.favoriteIds.isNotEmpty)
        (
          _favorites,
          tr('Favorites'),
          data.items.where((i) => data.favoriteIds.contains(i.id)).length,
          const Color(0xFFF59E0B)
        ),
      for (final c in data.categories)
        (
          c.id,
          c.title,
          data.items.where((i) => i.categoryId == c.id).length,
          tones[c.id]!
        ),
    ];
    final rail = Container(
      width: 172,
      decoration: const BoxDecoration(
          color: Color(0xFFFFFFFF),
          border: Border(right: BorderSide(color: Color(0xFFE3E5E8)))),
      child: ListView(padding: EdgeInsets.zero, children: [
        for (final c in cats)
          _RailItem(
              label: c.$2,
              count: c.$3,
              color: c.$4,
              star: c.$1 == _favorites,
              selected: (_category ?? _active) == c.$1,
              onTap: () => _selectCat(c.$1)),
      ]),
    );
    Widget tile(MenuItem it, {bool showCat = false}) => _ItemTile(
        item: it,
        photo: layout.showImages,
        showPrice: layout.showPrice,
        nameSize: layout.nameSize,
        category: layout.showCategory && showCat
            ? data.categories
                .where((c) => c.id == it.categoryId)
                .firstOrNull
                ?.title
            : null,
        tone: tones[it.categoryId] ?? const Color(0xFF0D233A),
        inCart: _cart.lines
            .where((l) => l.item.id == it.id)
            .fold(0, (s, l) => s + l.quantity),
        onTap: () => _tapItem(it),
        onLongPress: () => _itemMenu(it));
    final gridDelegate = SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: layout.tileMaxWidth,
      mainAxisExtent: layout.tileHeight,
      crossAxisSpacing: 0,
      mainAxisSpacing: 0,
    );
    final bottomPad = (wide ? 0.0 : 96.0) + safeBottom;
    final grouped = _category == null && _query.isEmpty;
    final sections = [
      for (final c in data.categories)
        (c, data.items.where((i) => i.categoryId == c.id).toList())
    ].where((e) => e.$2.isNotEmpty).toList();
    _secKeys.removeWhere((k, _) => !sections.any((e) => e.$1.id == k));
    if (grouped && _active == null && sections.isNotEmpty) {
      _active = sections.first.$1.id;
    }
    final Widget grid;
    if (!grouped) {
      grid = items.isEmpty
          ? Center(
              child: Text(tr('No items'),
                  style: TextStyle(color: Colors.grey.shade600)))
          : GridView.builder(
              padding: EdgeInsets.fromLTRB(0, 4, 0, bottomPad),
              gridDelegate: gridDelegate,
              itemCount: items.length,
              itemBuilder: (_, i) => tile(items[i], showCat: true));
    } else {
      grid = NotificationListener<ScrollNotification>(
        onNotification: _spy,
        child: CustomScrollView(key: _menuView, slivers: [
          for (final (c, list) in sections) ...[
            SliverToBoxAdapter(
              child: Container(
                key: _secKeys.putIfAbsent(c.id, () => GlobalKey()),
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                child: Row(children: [
                  Container(width: 4, height: 16, color: tones[c.id]),
                  const SizedBox(width: 8),
                  Text(c.title,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A))),
                  const SizedBox(width: 8),
                  Text('${list.length}',
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF94A3B8))),
                ]),
              ),
            ),
            SliverGrid(
              gridDelegate: gridDelegate,
              delegate: SliverChildBuilderDelegate((_, i) => tile(list[i]),
                  childCount: list.length),
            ),
          ],
          SliverToBoxAdapter(
              child: SizedBox(
                  // Room so the last category can scroll to the top.
                  height: bottomPad + 240)),
        ]),
      );
    }

    final menu = Column(children: [
      if (!wide) _OrderSetup(cart: _cart, lockTable: pushed),
      Padding(
        padding: EdgeInsets.fromLTRB(12, wide ? 10 : 8, 12, wide ? 10 : 4),
        child: _bar(wide, [
          if (wide) ...[
            _OrderSetup(cart: _cart, lockTable: pushed, part: 1),
            _barDivider,
          ],
          Expanded(
            child: SizedBox(
              height: 44,
              child: TextField(
                onChanged: (v) => setState(() => _query = v.trim()),
                style: const TextStyle(fontSize: 15),
                decoration: InputDecoration(
                  hintText: tr('Search menu'),
                  hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
                  prefixIcon: const AppIcon(Icons.search,
                      size: 20, color: Color(0xFF64748B)),
                  contentPadding: EdgeInsets.zero,
                  filled: !wide,
                  fillColor: const Color(0xFFF1F5F9),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                      borderSide: BorderSide.none),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                      borderSide: BorderSide.none),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                      borderSide: BorderSide.none),
                ),
              ),
            ),
          ),
          if (!wide) ...[
            const SizedBox(width: 8),
            _SquareButton(
              icon:
                  layout.showImages ? Icons.text_fields : Icons.image_outlined,
              tooltip: layout.showImages ? 'Text tiles' : 'Photo tiles',
              onTap: () => layout.update(showImages: !layout.showImages),
            ),
            if (cashier) ...[
              const SizedBox(width: 8),
              _SquareButton(
                  icon: Icons.card_giftcard,
                  tooltip: tr('Gift cards'),
                  color: const Color(0xFFDB2777),
                  onTap: () =>
                      showGiftCardSheet(context, customer: _cart.customer)),
            ],
            const SizedBox(width: 8),
            _SquareButton(
                icon: Icons.post_add,
                tooltip: tr('Open item'),
                color: const Color(0xFF0284C7),
                onTap: () async {
                  final line = await showOpenItemSheet(context);
                  if (line != null) _cart.add(line);
                }),
            if (cashier) ...[
              const SizedBox(width: 8),
              _SquareButton(
                  icon: Icons.block,
                  tooltip: tr('86 board (sold out)'),
                  color: const Color(0xFFE11D48),
                  onTap: _soldOutBoard),
            ],
          ],
          if (!pushed) ...[
            if (wide) _barDivider else const SizedBox(width: 8),
            _SquareButton(
                icon: Icons.history,
                tooltip: tr('Held orders'),
                flat: wide,
                onTap: _recall),
          ],
          if (wide) ...[
            PopupMenuButton<String>(
              tooltip: tr('More tools'),
              position: PopupMenuPosition.under,
              onSelected: (v) async {
                switch (v) {
                  case 'photo':
                    layout.update(showImages: !layout.showImages);
                  case 'gift':
                    showGiftCardSheet(context, customer: _cart.customer);
                  case 'open':
                    final line = await showOpenItemSheet(context);
                    if (line != null) _cart.add(line);
                  case '86':
                    _soldOutBoard();
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                    value: 'photo',
                    child: ListTile(
                        leading: AppIcon(layout.showImages
                            ? Icons.text_fields
                            : Icons.image_outlined),
                        title: Text(
                            layout.showImages ? 'Text tiles' : 'Photo tiles'))),
                if (cashier)
                  PopupMenuItem(
                      value: 'gift',
                      child: ListTile(
                          leading: AppIcon(Icons.card_giftcard,
                              color: Color(0xFFDB2777)),
                          title: Text(tr('Gift cards')))),
                PopupMenuItem(
                    value: 'open',
                    child: ListTile(
                        leading:
                            AppIcon(Icons.post_add, color: Color(0xFF0284C7)),
                        title: Text(tr('Open item')))),
                if (cashier)
                  PopupMenuItem(
                      value: '86',
                      child: ListTile(
                          leading:
                              AppIcon(Icons.block, color: Color(0xFFE11D48)),
                          title: Text(tr('86 board (sold out)')))),
              ],
              child: const SizedBox(
                width: 48,
                height: 48,
                child: AppIcon(Icons.more_horiz,
                    size: 22, color: Color(0xFF64748B)),
              ),
            ),
          ],
        ]),
      ),
      Expanded(child: grid),
      if (wide) _oftenWith(data),
    ]);

    final body = wide
        ? Row(children: [
            if (!layout.ticketLeft) rail,
            if (!layout.ticketLeft) Expanded(flex: 3, child: menu),
            SizedBox(
              width: 380,
              child: Material(
                  color: Colors.white,
                  child: CartPanel(
                      cart: _cart,
                      closeOnDone: pushed,
                      showSetup: false,
                      header: _OrderSetup(
                          cart: _cart, lockTable: pushed, part: 2))),
            ),
            if (layout.ticketLeft) Expanded(flex: 3, child: menu),
            if (layout.ticketLeft) rail,
          ])
        : Stack(children: [
            Row(children: [
              _ThumbRail(
                cats: cats,
                selected: _category ?? _active,
                favoritesId: _favorites,
                imageFor: (id) {
                  final pool = id == null
                      ? data.items
                      : id == _favorites
                          ? data.items
                              .where((i) => data.favoriteIds.contains(i.id))
                          : data.items.where((i) => i.categoryId == id);
                  final it =
                      pool.where((i) => (i.image ?? '').isNotEmpty).firstOrNull;
                  return it == null ? null : data.imageUrl(it.image);
                },
                onTap: _selectCat,
              ),
              Expanded(child: menu),
            ]),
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
      this.showPrice = true,
      this.nameSize = 16,
      this.category,
      this.onLongPress});
  final bool showPrice;
  final double nameSize;
  final String? category;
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
    // Flat, square, edge-to-edge tiles (a hairline keeps same-colour
    // neighbours apart).
    return Material(
      shape: const Border(
          right: BorderSide(color: Color(0x33FFFFFF)),
          bottom: BorderSide(color: Color(0x33FFFFFF))),
      clipBehavior: Clip.antiAlias,
      color: tone,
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
                      // Leave the top row free for the options icon/badges.
                      maxLines: nameSize <= 14 ||
                              item.hasOptions ||
                              item.lowStockLeft != null ||
                              inCart > 0
                          ? 2
                          : 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: nameSize,
                          height: 1.2,
                          shadows: [
                            const Shadow(
                                color: Color(0x40000000), blurRadius: 2)
                          ])),
                  if (category != null)
                    Text(category!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11,
                            fontWeight: FontWeight.w500)),
                  if (showPrice) const SizedBox(height: 4),
                  if (showPrice)
                    Text(data.money.format(item.price),
                        style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 17)),
                ]),
          ),
          if (item.hasOptions)
            Positioned(
              left: nameSize <= 14 ? 6 : 10,
              top: nameSize <= 14 ? 6 : 10,
              child: Container(
                width: nameSize <= 14 ? 20 : 28,
                height: nameSize <= 14 ? 20 : 28,
                decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    shape: BoxShape.circle,
                    border:
                        Border.all(color: Colors.white.withValues(alpha: 0.4))),
                child: AppIcon(Icons.tune,
                    size: nameSize <= 14 ? 12 : 15, color: Colors.white),
              ),
            ),
          if (item.lowStockLeft != null && !item.isSoldOut)
            Positioned(
              right: inCart > 0 ? 40 : 8,
              top: 8,
              child: Tooltip(
                message: 'Low stock: ${item.lowStockLeft} left',
                child: Container(
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(12)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const AppIcon(Icons.warning_amber_rounded,
                        size: 14, color: Color(0xFFB45309)),
                    const SizedBox(width: 2),
                    Text('${item.lowStockLeft}',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF92400E))),
                  ]),
                ),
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
                  child: Text(tr('SOLD OUT'),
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
      {required this.icon,
      required this.tooltip,
      required this.onTap,
      this.flat = false,
      this.color = const Color(0xFF64748B)});

  /// Inside the tablet toolbar bar: no fill of its own.
  final bool flat;
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: flat ? Colors.transparent : const Color(0xFFF1F5F9),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: SizedBox(
              width: flat ? 48 : 44,
              height: flat ? 48 : 44,
              child: AppIcon(icon, size: 22, color: color)),
        ),
      ),
    );
  }
}

class _OrderSetup extends StatelessWidget {
  const _OrderSetup(
      {required this.cart, required this.lockTable, this.part = 0});

  /// 0: order type + pickers in one row, 1: order-type buttons only,
  /// 2: table / room / customer pickers only (above the ticket).
  final int part;
  final Cart cart;
  final bool lockTable;

  Future<void> _pickTable(BuildContext context) async {
    final picked = await pickLiveTable(context,
        title: tr('Pick a table'), selectedId: cart.table?.id);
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
        // Order type: icon-only buttons; the name is the tooltip and the
        // screen-reader label.
        final tabs = Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
              // In the tablet toolbar the bar itself carries the fill.
              color: part == 1 ? null : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            for (final d in DiningType.values.where((d) =>
                d != DiningType.roomservice ||
                context.watch<PosData>().roomServiceEnabled))
              Tooltip(
                message: d.label,
                child: Semantics(
                  button: true,
                  selected: cart.dining == d,
                  label: d.label,
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: lockTable
                        ? null
                        : () async {
                            if (d != DiningType.roomservice) {
                              return cart.setDining(d);
                            }
                            final r =
                                await pickRoom(context, current: cart.room);
                            if (r != null) cart.setRoom(r);
                          },
                    child: Container(
                      constraints:
                          BoxConstraints(minWidth: part == 1 ? 48 : 52),
                      height: part == 1 ? 48 : 50,
                      padding: EdgeInsets.symmetric(
                          horizontal: part == 1 && cart.dining == d ? 12 : 0),
                      alignment: Alignment.center,
                      color: cart.dining == d
                          ? const Color(0xFFDCF2D8)
                          : Colors.transparent,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        AppIcon(
                            switch (d) {
                              DiningType.dinein => Icons.restaurant,
                              DiningType.takeaway => Icons.shopping_bag,
                              DiningType.delivery => Icons.delivery_dining,
                              DiningType.roomservice => Icons.bed,
                            },
                            size: 24,
                            color: cart.dining == d
                                ? const Color(0xFF2E7D25)
                                : const Color(0xFF64748B)),
                        if (part == 1 && cart.dining == d) ...[
                          const SizedBox(width: 6),
                          Text(d.label,
                              style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF2E7D25))),
                        ],
                      ]),
                    ),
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
                        child: AppIcon(icon,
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
                            : const AppIcon(Icons.expand_more,
                                color: Color(0xFF94A3B8))),
                  ]),
                ),
              ),
            );

        Widget boxOf({bool order = true, bool customer = true}) => Container(
              decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(14)),
              child: IntrinsicHeight(
                child: Row(children: [
                  if (order && cart.dining == DiningType.dinein) ...[
                    picker(
                      icon: Icons.chair_outlined,
                      label: tr('Table'),
                      value: cart.table?.title ?? 'Select Table',
                      onTap: lockTable ? null : () => _pickTable(context),
                    ),
                    const VerticalDivider(
                        width: 1,
                        indent: 10,
                        endIndent: 10,
                        color: Color(0xFFE2E8F0)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(children: [
                        const AppIcon(Icons.people_alt_outlined,
                            size: 20, color: Color(0xFF64748B)),
                        IconButton(
                          tooltip: tr('Fewer guests'),
                          visualDensity: VisualDensity.compact,
                          onPressed: cart.guests <= 0
                              ? null
                              : () => cart.setGuests(cart.guests - 1),
                          icon: const AppIcon(Icons.remove_circle_outline),
                        ),
                        Text('${cart.guests}',
                            style: const TextStyle(
                                fontSize: 16, fontWeight: FontWeight.w800)),
                        IconButton(
                          tooltip: tr('More guests'),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => cart.setGuests(cart.guests + 1),
                          icon: const AppIcon(Icons.add_circle_outline),
                        ),
                      ]),
                    ),
                    if (customer)
                      const VerticalDivider(
                          width: 1,
                          indent: 10,
                          endIndent: 10,
                          color: Color(0xFFE2E8F0)),
                  ],
                  if (order && cart.dining == DiningType.roomservice) ...[
                    picker(
                      icon: Icons.bed,
                      label: tr('Room'),
                      value: cart.room == null
                          ? 'Pick a room'
                          : '${cart.room!.roomNumber} · ${cart.room!.guestName ?? 'Guest'}',
                      onTap: () async {
                        final r = await pickRoom(context, current: cart.room);
                        if (r != null) cart.setRoom(r);
                      },
                    ),
                    if (customer)
                      const VerticalDivider(
                          width: 1,
                          indent: 10,
                          endIndent: 10,
                          color: Color(0xFFE2E8F0)),
                  ],
                  if (customer)
                    picker(
                      icon: Icons.person_outline,
                      label: tr('Customer'),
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
                              icon: const AppIcon(Icons.close,
                                  size: 18, color: Color(0xFF94A3B8))),
                    ),
                ]),
              ),
            );
        final box = boxOf(customer: false);
        final hasOrderBox = cart.dining == DiningType.dinein ||
            cart.dining == DiningType.roomservice;
        if (part == 1) return tabs;
        if (part == 2) {
          // Narrow ticket column: order details on one line, customer below.
          final hasOrder = cart.dining == DiningType.dinein ||
              cart.dining == DiningType.roomservice;
          if (!hasOrder) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 2),
            child: boxOf(customer: false),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Row(children: [
            tabs,
            const SizedBox(width: 8),
            if (hasOrderBox) Expanded(child: box) else const Spacer(),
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
              appBar: AppBar(title: Text(tr('Current order'))),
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
            Text(tr('View order')),
            const Spacer(),
            Text(data.money.format(t.total)),
          ]),
        );
      },
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem(
      {required this.label,
      required this.count,
      required this.color,
      required this.selected,
      required this.onTap,
      this.star = false});
  final String label;
  final int count;
  final Color color;
  final bool selected;
  final bool star;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? color : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: color, width: 4),
              bottom: const BorderSide(color: Color(0xFFECEEF1)),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          child: Row(children: [
            if (star) ...[
              AppIcon(Icons.star,
                  size: 18, color: selected ? Colors.white : Colors.amber),
              const SizedBox(width: 6),
            ],
            Expanded(
              child: Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      height: 1.2,
                      color:
                          selected ? Colors.white : const Color(0xFF1E293B))),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.25)
                      : const Color(0xFFF4F5F8),
                  borderRadius: BorderRadius.circular(10)),
              child: Text('$count',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color:
                          selected ? Colors.white : const Color(0xFF475569))),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Narrow screens: categories down the left with a photo and the name
/// under it (like the guest ordering app).
class _ThumbRail extends StatelessWidget {
  const _ThumbRail({
    required this.cats,
    required this.selected,
    required this.favoritesId,
    required this.imageFor,
    required this.onTap,
  });
  final List<(int?, String, int, Color)> cats;
  final int? selected;
  final int favoritesId;
  final String? Function(int? id) imageFor;
  final ValueChanged<int?> onTap;

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF2E9B4E);
    return Container(
      width: 92,
      decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(right: BorderSide(color: Color(0xFFE5E7EB)))),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
            0, 8, 0, 96 + MediaQuery.paddingOf(context).bottom),
        children: [
          for (final c in cats)
            InkWell(
              onTap: () => onTap(c.$1),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                child: Column(children: [
                  Container(
                    width: 64,
                    height: 64,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                          color: selected == c.$1 ? green : Colors.transparent,
                          width: 2.5),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Builder(builder: (_) {
                        final url = imageFor(c.$1);
                        final fallback = Container(
                          color: c.$4.withValues(alpha: 0.15),
                          alignment: Alignment.center,
                          child: c.$1 == null
                              ? AppIcon(Icons.grid_view_rounded,
                                  size: 28, color: c.$4)
                              : c.$1 == favoritesId
                                  ? AppIcon(Icons.star, size: 28, color: c.$4)
                                  : Text(
                                      c.$2.isEmpty
                                          ? '?'
                                          : c.$2.characters.first.toUpperCase(),
                                      style: TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.w900,
                                          color: c.$4)),
                        );
                        if (url == null || c.$1 == null) return fallback;
                        return CachedNetworkImage(
                          imageUrl: url,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => fallback,
                        );
                      }),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(c.$2,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: 12,
                          height: 1.2,
                          fontWeight: selected == c.$1
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: selected == c.$1
                              ? green
                              : const Color(0xFF64748B))),
                ]),
              ),
            ),
        ],
      ),
    );
  }
}
