import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../l10n/l10n.dart';
import '../models/cart_models.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../screens/item_screen.dart';
import '../theme/app_theme.dart';
import 'app_icon.dart';
import 'common.dart';

/// Adds a dish straight away, or opens it when there is a size or add-on to pick.
void addOrChoose(BuildContext context, WidgetRef ref, MenuItemModel item, String? imageUrl) {
  if (item.hasOptions) {
    openItem(context, item, imageUrl);
  } else {
    ref.read(cartProvider.notifier).add(CartItem(item: item));
    showMessage(context, tr('{name} added to your order', {'name': item.title}));
  }
}

class DishPrice extends StatelessWidget {
  const DishPrice(this.item, {super.key, required this.style});
  final MenuItemModel item;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => PriceText(
        item.fromPrice,
        prefix: item.variants.length > 1 ? '${tr('from')} ' : '',
        style: style,
      );
}

class _AddButton extends ConsumerWidget {
  const _AddButton({required this.item, required this.imageUrl});
  final MenuItemModel item;
  final String? imageUrl;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = Theme.of(context).colorScheme.primary;
    final count = ref.watch(cartProvider.select((c) => c.countOf(item.id)));
    return Semantics(
      button: true,
      label: tr('Add {name}', {'name': item.title}),
      child: Material(
        color: count > 0 ? brand : Colors.white,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => addOrChoose(context, ref, item, imageUrl),
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: count > 0
                  ? Text('$count',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16))
                  : AppIcon(Solar.plus, color: brand, size: 30),
            ),
          ),
        ),
      ),
    );
  }
}

/// Photo-first tile for the home screen.
class DishTile extends StatelessWidget {
  const DishTile({super.key, required this.item, required this.imageUrl});
  final MenuItemModel item;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(AppTheme.radius),
        onTap: () => openItem(context, item, imageUrl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  NetImage(imageUrl, radius: AppTheme.radius),
                  Positioned(right: 8, bottom: 8, child: _AddButton(item: item, imageUrl: imageUrl)),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
            DishPrice(item, style: const TextStyle(fontSize: 14.5)),
          ],
        ),
      );
}

/// Row used in the menu, search and favourites.
class DishRow extends StatelessWidget {
  const DishRow({super.key, required this.item, required this.imageUrl});
  final MenuItemModel item;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final off = item.isSoldOut;
    return InkWell(
      onTap: () => openItem(context, item, imageUrl),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title,
                      style: TextStyle(
                          fontSize: 16.5, fontWeight: FontWeight.w600, color: off ? AppTheme.muted : AppTheme.ink)),
                  if (item.description.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(item.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 14, height: 1.35, color: AppTheme.muted)),
                  ],
                  const SizedBox(height: 6),
                  off
                      ? Text(tr('Sold out today'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.muted))
                      : DishPrice(item, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(
              width: 112,
              height: 104,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Opacity(opacity: off ? 0.4 : 1, child: NetImage(imageUrl, radius: AppTheme.radius)),
                  if (!off) Positioned(right: 6, bottom: 6, child: _AddButton(item: item, imageUrl: imageUrl)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
