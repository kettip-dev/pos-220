import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../l10n/l10n.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/cart_button.dart';
import '../widgets/common.dart';
import '../widgets/dish.dart';
import 'branches_screen.dart' show OpenLabel;

/// Where the menu should open, set by the screen that sends the customer there.
final _menuTarget = StateProvider<({int? category, bool search})?>((ref) => null);

void openMenu(BuildContext context, WidgetRef ref, {int? category, bool search = false}) {
  ref.read(_menuTarget.notifier).state = (category: category, search: search);
  context.go('/menu');
}

class _Section {
  _Section(this.category, this.items);
  final MenuCategory category;
  final List<MenuItemModel> items;
}

/// Whole menu in one scroll; the categories on the left follow along and jump.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  final _scroll = ScrollController();
  final _rail = ScrollController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _listKey = GlobalKey();
  final _sectionKeys = <int, GlobalKey>{};
  final _railKeys = <int, GlobalKey>{};
  bool _searching = false;
  int? _active;
  bool _jumping = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_follow);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _rail.dispose();
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<_Section> _sections(StoreInitResponse data) {
    final known = data.categories.map((c) => c.id).toSet();
    final other = data.menuItems.where((i) => !known.contains(i.categoryId)).toList();
    return [
      for (final c in data.categories) _Section(c, data.menuItems.where((i) => i.categoryId == c.id).toList()),
      _Section(MenuCategory(id: -1, title: tr('More')), other),
    ].where((s) => s.items.isNotEmpty).toList();
  }

  double? _topOf(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject() as RenderBox?;
    return box != null && box.attached ? box.localToGlobal(Offset.zero).dy : null;
  }

  /// Mark the last section whose title has reached the top of the list.
  void _follow() {
    final top = _topOf(_listKey);
    if (_jumping || top == null) return;
    int? current;
    for (final e in _sectionKeys.entries) {
      final y = _topOf(e.value);
      if (y != null && (current == null || y <= top + 24)) current = e.key;
    }
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 2) current = _sectionKeys.keys.last;
    if (current != _active) _activate(current);
  }

  void _activate(int? id) {
    setState(() => _active = id);
    final photo = _railKeys[id]?.currentContext;
    if (photo != null) {
      Scrollable.ensureVisible(photo, alignment: 0.5, duration: const Duration(milliseconds: 200));
    }
  }

  Future<void> _jumpTo(int id) async {
    final target = _sectionKeys[id]?.currentContext;
    if (target == null) return;
    _jumping = true;
    _activate(id);
    await Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic);
    _jumping = false;
  }

  void _openTarget() {
    final target = ref.read(_menuTarget);
    if (target == null || !mounted) return;
    ref.read(_menuTarget.notifier).state = null;
    if (target.search) {
      _openSearch();
    } else if (target.category != null) {
      if (_searching) _closeSearch();
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpTo(target.category!));
    }
  }

  void _openSearch() {
    setState(() => _searching = true);
    _searchFocus.requestFocus();
  }

  void _closeSearch() => setState(() {
        _searching = false;
        _search.clear();
      });

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(storeInitProvider);
    final grid = ref.watch(menuGridProvider);
    final bottom = ref.watch(cartProvider.select((c) => c.isEmpty)) ? 24.0 : CartButton.space;
    if (ref.watch(_menuTarget) != null && store.hasValue) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openTarget());
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: store.when(
          skipLoadingOnRefresh: true,
          loading: () => const Loading(),
          error: (e, _) => MessageView.error(e, () => ref.invalidate(storeInitProvider)),
          data: (data) {
            final query = _search.text.trim().toLowerCase();
            final sections = _sections(data);
            _sectionKeys.removeWhere((id, _) => !sections.any((s) => s.category.id == id));
            for (final s in sections) {
              _sectionKeys.putIfAbsent(s.category.id, GlobalKey.new);
              _railKeys.putIfAbsent(s.category.id, GlobalKey.new);
            }
            final active = _sectionKeys.containsKey(_active) ? _active : sections.firstOrNull?.category.id;

            return ContentWidth(
              child: Column(
                children: [
                  if (_searching)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                      child: TextField(
                        controller: _search,
                        focusNode: _searchFocus,
                        textInputAction: TextInputAction.search,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: tr('Search the menu'),
                          prefixIcon: const Padding(
                              padding: EdgeInsets.all(12), child: AppIcon(Solar.search, color: AppTheme.muted)),
                          suffixIcon: IconButton(
                            tooltip: tr('Close search'),
                            onPressed: _closeSearch,
                            icon: const AppIcon(Solar.close, color: AppTheme.muted),
                          ),
                        ),
                      ),
                    )
                  else
                    _MenuHeader(data: data, onSearch: _openSearch),
                  if (query.isNotEmpty)
                    Expanded(child: _Results(data: data, query: query, bottom: bottom))
                  else if (sections.isEmpty)
                    Expanded(
                      child: MessageView(
                        icon: Solar.menu,
                        title: tr('The menu is empty'),
                        body: tr('This branch has not added any dishes yet.'),
                      ),
                    )
                  else
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SingleChildScrollView(
                            controller: _rail,
                            padding: EdgeInsets.only(top: 6, bottom: bottom),
                            child: Column(
                              children: [
                                for (final s in sections)
                                  _RailItem(
                                    key: _railKeys[s.category.id],
                                    data: data,
                                    category: s.category,
                                    selected: s.category.id == active,
                                    onTap: () => _jumpTo(s.category.id),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: RefreshIndicator(
                              onRefresh: () => ref.refresh(storeInitProvider.future),
                              child: SingleChildScrollView(
                                key: _listKey,
                                controller: _scroll,
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: EdgeInsets.only(bottom: bottom),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    for (final s in sections) ...[
                                      Padding(
                                        key: _sectionKeys[s.category.id],
                                        padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
                                        child: _SectionHead(section: s),
                                      ),
                                      if (grid)
                                        _Tiles(data: data, items: s.items)
                                      else
                                        for (final i in s.items)
                                          DishRow(item: i, imageUrl: data.resolveImageUrl(i.image), narrow: true),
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
            );
          },
        ),
      ),
    );
  }
}

/// Branch, search, and photos or list.
class _MenuHeader extends ConsumerWidget {
  const _MenuHeader({required this.data, required this.onSearch});
  final StoreInitResponse data;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = data.store;
    final o = data.ordering;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 14, 8),
      child: Row(
        children: [
          if (store.logo != null) ...[
            BrandMark(name: store.name, logoUrl: data.resolveImageUrl(store.logo), size: 46),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(store.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: store.name.length > 18 ? 15.5 : 18, height: 1.25, fontWeight: FontWeight.w700)),
                // Shrinks a little on narrow phones, so the closing time is never cut off.
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: OpenLabel(open: o.isOpenNow, paused: o.isPaused, hours: o.hoursToday, size: 13.5),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: tr('Search the menu'),
            onPressed: onSearch,
            icon: const AppIcon(Solar.search, size: 26, color: AppTheme.muted),
          ),
          const _ViewSwitch(),
        ],
      ),
    );
  }
}

class _ViewSwitch extends ConsumerWidget {
  const _ViewSwitch();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final grid = ref.watch(menuGridProvider);
    Widget side(Solar icon, String label, bool value) => Semantics(
          button: true,
          selected: grid == value,
          label: label,
          child: Material(
            color: grid == value ? Colors.white : Colors.transparent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => ref.read(menuGridProvider.notifier).set(value),
              child: SizedBox.square(
                dimension: 42,
                child: Center(child: AppIcon(icon, size: 24, color: grid == value ? AppTheme.ink : AppTheme.muted)),
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: AppTheme.fill, borderRadius: BorderRadius.circular(24)),
      child: Row(children: [side(Solar.list, tr('List'), false), side(Solar.grid, tr('Photos'), true)]),
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({super.key, required this.data, required this.category, required this.selected, required this.onTap});
  final StoreInitResponse data;
  final MenuCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        onTap: onTap,
        child: Container(
          width: 76,
          padding: const EdgeInsets.fromLTRB(4, 4, 0, 6),
          child: Column(
            children: [
              // The ring marks the category in view.
              Container(
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  border: Border.all(color: selected ? brand : Colors.transparent, width: 2.5),
                  borderRadius: BorderRadius.circular(19),
                ),
                child: CategoryPhoto(data: data, category: category, size: 46, radius: 14),
              ),
              const SizedBox(height: 4),
              Text(category.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 11,
                      height: 1.25,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? brand : AppTheme.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHead extends StatelessWidget {
  const _SectionHead({required this.section});
  final _Section section;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(
          text: section.category.title,
          children: [
            TextSpan(
              text: '  ${section.items.length}',
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w400, color: AppTheme.muted),
            ),
          ],
        ),
        style: const TextStyle(fontSize: 18, height: 1.3, fontWeight: FontWeight.w700),
      );
}

/// Photo tiles in rows: two on a phone, more where there is room.
class _Tiles extends StatelessWidget {
  const _Tiles({required this.data, required this.items});
  final StoreInitResponse data;
  final List<MenuItemModel> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, box) {
          final columns = (box.maxWidth / 190).floor().clamp(2, 4);
          return Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 16, 8),
            child: Column(
              children: [
                for (var row = 0; row < items.length; row += columns)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = row; i < row + columns; i++) ...[
                          if (i > row) const SizedBox(width: 12),
                          Expanded(
                            child: i < items.length
                                ? MenuTile(item: items[i], imageUrl: data.resolveImageUrl(items[i].image))
                                : const SizedBox(),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      );
}

class _Results extends StatelessWidget {
  const _Results({required this.data, required this.query, required this.bottom});
  final double bottom;
  final StoreInitResponse data;
  final String query;

  @override
  Widget build(BuildContext context) {
    final found = data.menuItems.where((i) => i.matches(query)).toList();
    if (found.isEmpty) {
      return MessageView(
        icon: Solar.search,
        title: tr('Nothing found'),
        body: tr('Try a shorter word or another spelling.'),
      );
    }
    return ListView(
      padding: EdgeInsets.only(bottom: bottom),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [for (final i in found) DishRow(item: i, imageUrl: data.resolveImageUrl(i.image))],
    );
  }
}

class FavouritesScreen extends ConsumerWidget {
  const FavouritesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(storeInitProvider).valueOrNull;
    final liked = ref.watch(favouritesProvider);
    final items = data?.menuItems.where((i) => liked.contains(i.id)).toList() ?? const <MenuItemModel>[];
    return Scaffold(
      appBar: AppBar(title: Text(tr('Favourites'))),
      body: data == null
          ? const Loading()
          : items.isEmpty
              ? MessageView(
                  icon: Solar.heart,
                  title: tr('No favourites yet'),
                  body: tr('Tap the heart on a dish to keep it here.'),
                  action: tr('See the menu'),
                  onAction: () => context.go('/menu'),
                )
              : ContentWidth(
                  child: ListView(
                    children: [for (final i in items) DishRow(item: i, imageUrl: data.resolveImageUrl(i.image))],
                  ),
                ),
    );
  }
}
