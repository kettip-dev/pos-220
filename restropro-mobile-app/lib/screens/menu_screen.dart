import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../l10n/l10n.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import '../widgets/dish.dart';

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

/// Whole menu in one scroll; the category pills follow along and jump.
class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  final _scroll = ScrollController();
  final _pills = ScrollController();
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _listKey = GlobalKey();
  final _sectionKeys = <int, GlobalKey>{};
  final _pillKeys = <int, GlobalKey>{};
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
    _pills.dispose();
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
    final pill = _pillKeys[id]?.currentContext;
    if (pill != null) {
      Scrollable.ensureVisible(pill, alignment: 0.5, duration: const Duration(milliseconds: 200));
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
      _searchFocus.requestFocus();
    } else if (target.category != null) {
      if (_search.text.isNotEmpty) setState(_search.clear);
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpTo(target.category!));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(storeInitProvider);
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
              _pillKeys.putIfAbsent(s.category.id, GlobalKey.new);
            }
            final active = _sectionKeys.containsKey(_active) ? _active : sections.firstOrNull?.category.id;

            return ContentWidth(
              child: Column(
                children: [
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
                        suffixIcon: query.isEmpty
                            ? null
                            : IconButton(
                                tooltip: tr('Clear search'),
                                onPressed: () => setState(_search.clear),
                                icon: const AppIcon(Solar.close, color: AppTheme.muted),
                              ),
                      ),
                    ),
                  ),
                  if (query.isNotEmpty)
                    Expanded(child: _Results(data: data, query: query))
                  else if (sections.isEmpty)
                    Expanded(
                      child: MessageView(
                        icon: Solar.menu,
                        title: tr('The menu is empty'),
                        body: tr('This branch has not added any dishes yet.'),
                      ),
                    )
                  else ...[
                    SizedBox(
                      height: 44,
                      child: SingleChildScrollView(
                        controller: _pills,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: Row(
                          children: [
                            for (final s in sections)
                              Padding(
                                key: _pillKeys[s.category.id],
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoicePill(
                                  label: s.category.title,
                                  selected: s.category.id == active,
                                  onTap: () => _jumpTo(s.category.id),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: () => ref.refresh(storeInitProvider.future),
                        child: SingleChildScrollView(
                          key: _listKey,
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.only(bottom: 24),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final s in sections) ...[
                                Padding(
                                  key: _sectionKeys[s.category.id],
                                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                                  child: SectionTitle(s.category.title),
                                ),
                                for (final i in s.items) DishRow(item: i, imageUrl: data.resolveImageUrl(i.image)),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Results extends StatelessWidget {
  const _Results({required this.data, required this.query});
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
