import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../l10n/l10n.dart';
import '../models/cart_models.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import '../widgets/dish.dart';

Future<void> openItem(BuildContext context, MenuItemModel item, String? imageUrl) =>
    Navigator.of(context, rootNavigator: true)
        .push(MaterialPageRoute<void>(builder: (_) => ItemScreen(item: item, imageUrl: imageUrl)));

class ItemScreen extends ConsumerStatefulWidget {
  const ItemScreen({super.key, required this.item, this.imageUrl});
  final MenuItemModel item;
  final String? imageUrl;

  @override
  ConsumerState<ItemScreen> createState() => _ItemScreenState();
}

class _ItemScreenState extends ConsumerState<ItemScreen> {
  late MenuVariant? _variant = widget.item.variants.firstOrNull;
  final _addons = <int>{};
  final _combo = <int>{};
  final _notes = TextEditingController();
  int _quantity = 1;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  CartItem get _line {
    final note = _notes.text.trim();
    return CartItem(
      item: widget.item,
      variant: _variant,
      addons: widget.item.addons.where((a) => _addons.contains(a.id)).toList(),
      combo: [
        for (final g in widget.item.comboGroups) ...g.options.where((o) => _combo.contains(o.id)),
      ],
      quantity: _quantity,
      notes: note.isEmpty ? null : note,
    );
  }

  void _pick(ComboGroup group, ComboOption option) => setState(() {
        if (_combo.remove(option.id)) return;
        final others = group.options.map((o) => o.id).where(_combo.contains).toList();
        // One choice only: the new one takes its place.
        if (group.max == 1) _combo.removeAll(others);
        if (group.max == 1 || others.length < group.max) _combo.add(option.id);
      });

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final unfinished = item.comboGroups.where((g) => !g.isComplete(_combo)).firstOrNull;
    final liked = ref.watch(favouritesProvider).contains(item.id);

    Widget round(Solar icon, String label, VoidCallback onTap, {Color color = AppTheme.ink}) => IconButton(
          tooltip: label,
          style: IconButton.styleFrom(backgroundColor: Colors.white, fixedSize: const Size.square(44)),
          onPressed: onTap,
          icon: AppIcon(icon, color: color),
        );

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            automaticallyImplyLeading: false,
            expandedHeight: widget.imageUrl == null ? null : 320,
            leadingWidth: 68,
            leading: Center(child: round(Solar.back, tr('Back'), () => Navigator.pop(context))),
            actions: [
              round(
                liked ? Solar.heart : Solar.heartOutline,
                liked ? tr('Remove from favourites') : tr('Add to favourites'),
                () => ref.read(favouritesProvider.notifier).toggle(item.id),
                color: liked ? AppTheme.danger : AppTheme.ink,
              ),
              const SizedBox(width: 12),
            ],
            flexibleSpace: widget.imageUrl == null
                ? null
                : FlexibleSpaceBar(background: NetImage(widget.imageUrl)),
          ),
          SliverToBoxAdapter(
            child: ContentWidth(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, style: const TextStyle(fontSize: 25, height: 1.25, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    DishPrice(item, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    if (item.description.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(item.description,
                          style: const TextStyle(fontSize: 15.5, height: 1.5, color: AppTheme.muted)),
                    ],
                    FoodLabels(tags: item.dietaryTags),
                    for (final g in item.comboGroups) ...[
                      const SizedBox(height: 26),
                      SectionTitle(g.title),
                      Text(
                        g.min == g.max
                            ? tr('Choose {n}', {'n': g.min})
                            : g.min == 0
                                ? tr('Choose up to {n}', {'n': g.max})
                                : tr('Choose {min} to {max}', {'min': g.min, 'max': g.max}),
                        style: const TextStyle(fontSize: 14.5, color: AppTheme.muted),
                      ),
                      const SizedBox(height: 4),
                      for (final o in g.options)
                        _OptionRow(
                          label: o.title,
                          price: o.isSoldOut
                              ? tr('Sold out today')
                              : o.extraPrice == 0
                                  ? ''
                                  : '+${riel(o.extraPrice)}',
                          selected: _combo.contains(o.id),
                          single: g.max == 1,
                          onTap: o.isSoldOut ? null : () => _pick(g, o),
                        ),
                    ],
                    if (item.variants.isNotEmpty) ...[
                      const SizedBox(height: 26),
                      SectionTitle(tr('Choose a size')),
                      const SizedBox(height: 4),
                      for (final v in item.variants)
                        _OptionRow(
                          label: v.title,
                          price: riel(v.price),
                          selected: v == _variant,
                          single: true,
                          onTap: () => setState(() => _variant = v),
                        ),
                    ],
                    if (item.addons.isNotEmpty) ...[
                      const SizedBox(height: 26),
                      SectionTitle(tr('Add extras')),
                      const SizedBox(height: 4),
                      for (final a in item.addons)
                        _OptionRow(
                          label: a.title,
                          price: a.price == 0 ? tr('Free') : '+${riel(a.price)}',
                          selected: _addons.contains(a.id),
                          single: false,
                          onTap: () => setState(() => _addons.contains(a.id) ? _addons.remove(a.id) : _addons.add(a.id)),
                        ),
                    ],
                    const SizedBox(height: 26),
                    SectionTitle(tr('Note for the kitchen')),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _notes,
                      maxLength: 200,
                      minLines: 1,
                      maxLines: 3,
                      decoration: InputDecoration(hintText: tr('Less spicy, no onion'), counterText: ''),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: BottomAction(
        child: item.isSoldOut
            ? PrimaryButton(label: tr('Sold out today'), onPressed: null)
            : Row(
                children: [
                  QuantityStepper(value: _quantity, min: 1, onChange: (d) => setState(() => _quantity += d)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PrimaryButton(
                      label: unfinished == null ? tr('Add') : tr('Choose: {name}', {'name': unfinished.title}),
                      trailing: unfinished == null ? riel(_line.lineTotal) : null,
                      onPressed: unfinished != null
                          ? null
                          : () {
                              ref.read(cartProvider.notifier).add(_line);
                              Navigator.pop(context);
                            },
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// What is in the dish and who it suits, as set by the restaurant.
class FoodLabels extends StatelessWidget {
  const FoodLabels({super.key, required this.tags});
  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    final contains = {
      'peanuts': tr('peanuts'),
      'tree_nuts': tr('nuts'),
      'gluten': tr('gluten'),
      'dairy': tr('milk'),
      'egg': tr('egg'),
      'soy': tr('soy'),
      'fish': tr('fish'),
      'shellfish': tr('shellfish'),
      'sesame': tr('sesame'),
    };
    final suits = {
      'spicy': tr('Spicy'),
      'halal': tr('Halal'),
      'vegetarian': tr('Vegetarian'),
      'vegan': tr('Vegan'),
      'gluten_free': tr('Gluten free'),
    };
    final allergens = [for (final MapEntry(:key, :value) in contains.entries) if (tags.contains(key)) value];
    final good = [for (final MapEntry(:key, :value) in suits.entries) if (tags.contains(key)) value];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (good.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final label in good)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                    decoration: BoxDecoration(color: AppTheme.fill, borderRadius: BorderRadius.circular(14)),
                    child: Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                  ),
              ],
            ),
          ),
        if (allergens.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(tr('Contains {list}', {'list': allergens.join(', ')}),
                style: const TextStyle(fontSize: 15, height: 1.4, color: AppTheme.muted)),
          ),
      ],
    );
  }
}

class _OptionRow extends StatelessWidget {
  const _OptionRow({
    required this.label,
    required this.price,
    required this.selected,
    required this.single,
    required this.onTap,
  });
  final String label;
  final String price;
  final bool selected;
  final bool single;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Semantics(
        inMutuallyExclusiveGroup: single,
        checked: selected,
        child: Panel(
          onTap: onTap,
          color: selected ? AppTheme.tint(brand) : AppTheme.fill,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              selected
                  ? AppIcon(Solar.check, color: brand)
                  : Container(
                      width: 20,
                      height: 20,
                      margin: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(single ? 10 : 6),
                      ),
                    ),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w500, color: onTap == null ? AppTheme.muted : AppTheme.ink))),
              Text(price, style: const TextStyle(fontSize: 15, color: AppTheme.muted)),
            ],
          ),
        ),
      ),
    );
  }
}
