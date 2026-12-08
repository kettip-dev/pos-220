import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../services/prefs.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'home_screen.dart' show StoreLoadError;
import 'item_detail_sheet.dart';

class _Section {
  final MenuCategory category;
  final List<MenuItemModel> items;
  final GlobalKey key = GlobalKey();
  _Section(this.category, this.items);
}

/// Menu with a sticky category rail (scroll-spy) and grid / list layouts.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  final _scroll = ScrollController();
  final _railScroll = ScrollController();
  final _listKey = GlobalKey();
  bool _grid = true;
  bool _searching = false;
  String _query = '';
  int _active = 0;
  bool _jumping = false;
  List<_Section> _sections = const [];

  @override
  void initState() {
    super.initState();
    AppPrefs.menuGrid().then((g) {
      if (mounted) setState(() => _grid = g);
    });
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _railScroll.dispose();
    super.dispose();
  }

  List<_Section> _buildSections(StoreInitResponse data) {
    final q = _query.trim().toLowerCase();
    final byCat = <int, List<MenuItemModel>>{};
    for (final item in data.menuItems) {
      if (q.isNotEmpty &&
          !item.title.toLowerCase().contains(q) &&
          !item.description.toLowerCase().contains(q)) {
        continue;
      }
      byCat.putIfAbsent(item.categoryId ?? -1, () => []).add(item);
    }
    final sections = <_Section>[
      for (final c in data.categories)
        if (byCat[c.id]?.isNotEmpty ?? false) _Section(c, byCat[c.id]!),
    ];
    final known = data.categories.map((c) => c.id).toSet();
    final others = byCat.entries.where((e) => !known.contains(e.key)).expand((e) => e.value).toList();
    if (others.isNotEmpty) sections.add(_Section(MenuCategory(id: -1, title: 'Other'), others));
    return sections;
  }

  /// Highlight the section whose header has scrolled past the top edge.
  void _onScroll() {
    if (_jumping || _sections.isEmpty) return;
    final listBox = _listKey.currentContext?.findRenderObject() as RenderBox?;
    if (listBox == null) return;
    final top = listBox.localToGlobal(Offset.zero).dy + 8;
    var current = 0;
    for (var i = 0; i < _sections.length; i++) {
      final box = _sections[i].key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) continue;
      if (box.localToGlobal(Offset.zero).dy <= top) current = i;
    }
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 4) current = _sections.length - 1;
    if (current != _active) {
      setState(() => _active = current);
      _revealRailTile(current);
    }
  }

  void _revealRailTile(int i) {
    if (!_railScroll.hasClients) return;
    const tile = _CategoryRail.tileExtent;
    final target = (i * tile - _railScroll.position.viewportDimension / 2 + tile / 2)
        .clamp(0.0, _railScroll.position.maxScrollExtent);
    _railScroll.animateTo(target, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
  }

  Future<void> _jumpTo(int i) async {
    final ctx = _sections[i].key.currentContext;
    if (ctx == null) return;
    setState(() => _active = i);
    _jumping = true;
    await Scrollable.ensureVisible(ctx, duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic);
    _jumping = false;
  }

  void _toggleLayout() {
    setState(() => _grid = !_grid);
    AppPrefs.setMenuGrid(_grid);
  }

  @override
  Widget build(BuildContext context) {
    final storeAsync = ref.watch(storeInitProvider);
    return storeAsync.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (err, _) => Scaffold(
        body: StoreLoadError(message: err.toString(), onRetry: () => ref.invalidate(storeInitProvider)),
      ),
      data: (data) {
        _sections = _buildSections(data);
        if (_active >= _sections.length) _active = 0;
        // Re-sync the rail highlight after layout changes (grid/list, search).
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _onScroll();
        });
        final cart = ref.watch(cartProvider);
        final ordering = data.ordering;

        return Scaffold(
          appBar: AppBar(
            leading: Navigator.of(context).canPop()
                ? Padding(
                    padding: const EdgeInsets.all(6),
                    child: IconButton.filledTonal(
                      style: IconButton.styleFrom(backgroundColor: AppTheme.surface),
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: () => context.pop(),
                    ),
                  )
                : null,
            title: _searching
                ? TextField(
                    autofocus: true,
                    onChanged: (v) => setState(() {
                      _query = v;
                      _active = 0;
                    }),
                    decoration: const InputDecoration(
                      hintText: 'Search menu',
                      border: InputBorder.none,
                    ),
                  )
                : _FulfillmentTitle(fulfillment: cart.fulfillmentType),
            actions: [
              IconButton(
                tooltip: _searching ? 'Close search' : 'Search',
                icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  if (!_searching) _query = '';
                }),
              ),
              _LayoutToggle(grid: _grid, onToggle: _toggleLayout),
              const SizedBox(width: 8),
            ],
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1, color: AppTheme.line),
            ),
          ),
          body: Column(
            children: [
              if (ordering.closedMessage != null)
                Container(
                  width: double.infinity,
                  color: ordering.isPaused ? Colors.amber.shade50 : Colors.red.shade50,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  child: Text(
                    ordering.closedMessage!,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: ordering.isPaused ? Colors.amber.shade900 : Colors.red.shade700,
                    ),
                  ),
                ),
              Expanded(
                child: _sections.isEmpty
                    ? const Center(child: Text('No menu items found', style: TextStyle(color: AppTheme.muted)))
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _CategoryRail(
                            controller: _railScroll,
                            sections: _sections,
                            data: data,
                            active: _active,
                            onTap: _jumpTo,
                          ),
                          const VerticalDivider(width: 1, color: AppTheme.line),
                          Expanded(
                            child: RefreshIndicator(
                              onRefresh: () async => ref.invalidate(storeInitProvider),
                              child: SingleChildScrollView(
                                key: _listKey,
                                controller: _scroll,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.fromLTRB(14, 4, 14, 110),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    for (final s in _sections) ...[
                                      Padding(
                                        key: s.key,
                                        padding: const EdgeInsets.only(top: 14, bottom: 6),
                                        child: Text(
                                          s.category.title,
                                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFF55555C)),
                                        ),
                                      ),
                                      for (final item in s.items)
                                        _grid
                                            ? _GridItem(item: item, imageUrl: data.resolveImageUrl(item.image))
                                            : _ListItem(item: item, imageUrl: data.resolveImageUrl(item.image)),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
          floatingActionButton: cart.isEmpty ? null : _ViewCartPill(count: cart.totalCount, total: cart.subtotal),
        );
      },
    );
  }
}

class _FulfillmentTitle extends StatelessWidget {
  final String fulfillment;
  const _FulfillmentTitle({required this.fulfillment});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          fulfillment == 'delivery' ? 'DELIVERY' : 'PICK UP',
          style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.5),
        ),
      ],
    );
  }
}

class _LayoutToggle extends StatelessWidget {
  final bool grid;
  final VoidCallback onToggle;
  const _LayoutToggle({required this.grid, required this.onToggle});

  @override
  Widget build(BuildContext context) {
    Widget icon(IconData d, bool on) => Icon(d, size: 22, color: on ? AppTheme.ink : const Color(0xFFC9C9CF));
    return Tooltip(
      message: grid ? 'Switch to list' : 'Switch to grid',
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          height: 44,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Row(
              children: [
                icon(Icons.grid_view_rounded, grid),
                const SizedBox(width: 6),
                icon(Icons.view_agenda_outlined, !grid),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Category rail
// ---------------------------------------------------------------------------

class _CategoryRail extends StatelessWidget {
  final ScrollController controller;
  final List<_Section> sections;
  final StoreInitResponse data;
  final int active;
  final ValueChanged<int> onTap;

  const _CategoryRail({
    required this.controller,
    required this.sections,
    required this.data,
    required this.active,
    required this.onTap,
  });

  static const tileExtent = 92.0;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 86,
      child: ListView.builder(
        controller: controller,
        padding: const EdgeInsets.only(top: 8, bottom: 110),
        itemCount: sections.length,
        itemExtent: tileExtent,
        itemBuilder: (_, i) {
          final s = sections[i];
          return _RailTile(
            category: s.category,
            fallbackPhoto: data.resolveImageUrl(s.items.firstWhere((m) => m.image != null, orElse: () => s.items.first).image),
            photo: data.resolveImageUrl(s.category.image),
            selected: i == active,
            onTap: () => onTap(i),
          );
        },
      ),
    );
  }
}

class _RailTile extends StatelessWidget {
  final MenuCategory category;
  final String? photo;
  final String? fallbackPhoto;
  final bool selected;
  final VoidCallback onTap;

  const _RailTile({
    required this.category,
    required this.photo,
    required this.fallbackPhoto,
    required this.selected,
    required this.onTap,
  });

  /// Category photo > emoji icon > first dish photo > initials.
  Widget _art() {
    if (photo != null) return NetImage(photo);
    if (category.icon != null) {
      return Center(child: Text(category.icon!, style: const TextStyle(fontSize: 26)));
    }
    if (fallbackPhoto != null) return NetImage(fallbackPhoto);
    final initials = category.title.trim().isEmpty ? '?' : category.title.trim()[0].toUpperCase();
    return Center(
      child: Text(initials, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: AppTheme.muted)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Pressable(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: selected ? AppTheme.tint(brand, 0.12) : AppTheme.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: selected ? brand : Colors.transparent, width: 1.4),
              ),
              clipBehavior: Clip.antiAlias,
              child: ClipRRect(borderRadius: BorderRadius.circular(12.5), child: _art()),
            ),
            const SizedBox(height: 4),
            Text(
              category.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                height: 1.15,
                fontSize: 10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? brand : AppTheme.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Items
// ---------------------------------------------------------------------------

class _SoldOutTag extends StatelessWidget {
  const _SoldOutTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(8)),
      child: Text('Sold out', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.red.shade700)),
    );
  }
}

/// Large photo with the name and price centered below (grid mode).
class _GridItem extends StatelessWidget {
  final MenuItemModel item;
  final String? imageUrl;
  const _GridItem({required this.item, required this.imageUrl});

  @override
  Widget build(BuildContext context) {
    final soldOut = item.isSoldOut;
    return Pressable(
      onTap: soldOut ? null : () => showItemDetailSheet(context, item, imageUrl),
      child: Opacity(
        opacity: soldOut ? 0.5 : 1,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 22, top: 4),
          child: Column(
            children: [
              AspectRatio(
                aspectRatio: 1.55,
                child: ClipRRect(borderRadius: BorderRadius.circular(18), child: NetImage(imageUrl)),
              ),
              const SizedBox(height: 10),
              Text(
                item.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
              ),
              const SizedBox(height: 4),
              soldOut
                  ? const _SoldOutTag()
                  : Text(money(item.price), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact thumbnail row (list mode).
class _ListItem extends StatelessWidget {
  final MenuItemModel item;
  final String? imageUrl;
  const _ListItem({required this.item, required this.imageUrl});

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    final soldOut = item.isSoldOut;
    return Pressable(
      onTap: soldOut ? null : () => showItemDetailSheet(context, item, imageUrl),
      child: Opacity(
        opacity: soldOut ? 0.5 : 1,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(width: 60, height: 60, child: NetImage(imageUrl)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                    const SizedBox(height: 4),
                    soldOut
                        ? const _SoldOutTag()
                        : Text(money(item.price), style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500)),
                  ],
                ),
              ),
              if (!soldOut)
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: AppTheme.tint(brand, 0.12), borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.add_rounded, color: brand, size: 20),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ViewCartPill extends StatelessWidget {
  final int count;
  final double total;
  const _ViewCartPill({required this.count, required this.total});

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Pressable(
          onTap: () => context.push('/checkout'),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: brand,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [BoxShadow(color: brand.withValues(alpha: 0.35), blurRadius: 16, offset: const Offset(0, 6))],
            ),
            alignment: Alignment.center,
            child: Text(
              'View cart · ${money(total)}',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
        ),
        Positioned(
          right: -4,
          top: -8,
          child: Container(
            constraints: const BoxConstraints(minWidth: 22),
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: AppTheme.ink,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: Colors.white, width: 1.5),
            ),
            alignment: Alignment.center,
            child: Text('$count', style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }
}
