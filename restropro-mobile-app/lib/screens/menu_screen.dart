import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import 'item_detail_sheet.dart';
import 'otp_login_sheet.dart';

class MenuScreen extends ConsumerStatefulWidget {
  const MenuScreen({super.key});

  @override
  ConsumerState<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends ConsumerState<MenuScreen> {
  int? _selectedCategoryId;
  String _searchQuery = '';

  @override
  Widget build(BuildContext context) {
    final storeAsync = ref.watch(storeInitProvider);
    final cart = ref.watch(cartProvider);
    final auth = ref.watch(authProvider);
    final primary = Theme.of(context).colorScheme.primary;

    return storeAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (err, _) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.wifi_off_rounded, size: 52, color: Colors.grey),
                const SizedBox(height: 12),
                Text(
                  'Could not load restaurant menu',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                Text(err.toString(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => ref.invalidate(storeInitProvider),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
      ),
      data: (data) {
        final store = data.store;
        final ordering = data.ordering;

        final filteredItems = data.menuItems.where((item) {
          final matchesCat = _selectedCategoryId == null || item.categoryId == _selectedCategoryId;
          final matchesSearch = _searchQuery.trim().isEmpty ||
              item.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
              item.description.toLowerCase().contains(_searchQuery.toLowerCase());
          return matchesCat && matchesSearch;
        }).toList();

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(store.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                if (store.address.isNotEmpty)
                  Text(
                    store.address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: 'My Orders',
                icon: const Icon(Icons.receipt_long_rounded),
                onPressed: () async {
                  if (!auth.isLoggedIn) {
                    final ok = await showOtpLoginSheet(context);
                    if (ok != true || !context.mounted) return;
                  }
                  if (context.mounted) context.push('/orders');
                },
              ),
              IconButton(
                tooltip: auth.isLoggedIn ? auth.customer!.name : 'Sign In',
                icon: Icon(auth.isLoggedIn ? Icons.verified_user_rounded : Icons.person_outline_rounded),
                onPressed: () async {
                  if (!auth.isLoggedIn) {
                    await showOtpLoginSheet(context);
                  } else {
                    _showAccountSheet(context);
                  }
                },
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () async => ref.invalidate(storeInitProvider),
            child: Column(
              children: [
                // Store closed or paused banner
                if (ordering.closedMessage != null)
                  Container(
                    width: double.infinity,
                    color: ordering.isPaused ? Colors.amber.shade100 : Colors.red.shade50,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Row(
                      children: [
                        Icon(
                          ordering.isPaused ? Icons.pause_circle_filled : Icons.schedule,
                          size: 18,
                          color: ordering.isPaused ? Colors.amber.shade900 : Colors.red.shade700,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            ordering.closedMessage!,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: ordering.isPaused ? Colors.amber.shade900 : Colors.red.shade800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                // Pickup / Delivery segmented selector
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Row(
                    children: [
                      if (ordering.pickupEnabled)
                        Expanded(
                          child: _FulfillmentChip(
                            label: 'Pickup (${ordering.prepTimeMinutes}m)',
                            icon: Icons.shopping_bag_outlined,
                            selected: cart.fulfillmentType == 'pickup',
                            primary: primary,
                            onTap: () => ref.read(cartProvider.notifier).setFulfillmentType('pickup'),
                          ),
                        ),
                      if (ordering.pickupEnabled && ordering.deliveryEnabled) const SizedBox(width: 10),
                      if (ordering.deliveryEnabled)
                        Expanded(
                          child: _FulfillmentChip(
                            label: 'Delivery',
                            icon: Icons.delivery_dining_rounded,
                            selected: cart.fulfillmentType == 'delivery',
                            primary: primary,
                            onTap: () async {
                              ref.read(cartProvider.notifier).setFulfillmentType('delivery');
                              if (cart.deliveryAddress == null) {
                                context.push('/address-picker');
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ),

                // Delivery address bar when delivery mode is active
                if (cart.fulfillmentType == 'delivery')
                  InkWell(
                    onTap: () => context.push('/address-picker'),
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.location_on_rounded, color: primary, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              cart.deliveryAddress != null
                                  ? '${cart.deliveryAddress!.label}: ${cart.deliveryAddress!.addressText}'
                                  : 'Tap to pin your delivery address on map',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 20, color: Colors.grey),
                        ],
                      ),
                    ),
                  ),

                // Search bar
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: TextField(
                    onChanged: (v) => setState(() => _searchQuery = v),
                    decoration: InputDecoration(
                      hintText: 'Search menu...',
                      prefixIcon: const Icon(Icons.search_rounded),
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      contentPadding: const EdgeInsets.symmetric(vertical: 0, horizontal: 14),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),

                // Category horizontal pills
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: const Text('All'),
                          selected: _selectedCategoryId == null,
                          onSelected: (_) => setState(() => _selectedCategoryId = null),
                        ),
                      ),
                      ...data.categories.map(
                        (cat) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(cat.title),
                            selected: _selectedCategoryId == cat.id,
                            onSelected: (_) => setState(() => _selectedCategoryId = cat.id),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 6),

                // Menu items list
                Expanded(
                  child: filteredItems.isEmpty
                      ? const Center(child: Text('No menu items found'))
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 100),
                          itemCount: filteredItems.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, idx) {
                            final item = filteredItems[idx];
                            final imgUrl = data.resolveImageUrl(item.image);
                            return _MenuItemCard(
                              item: item,
                              imageUrl: imgUrl,
                              primary: primary,
                              onTap: item.isSoldOut
                                  ? null
                                  : () => showItemDetailSheet(context, item, imgUrl),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),

          // Sticky floating cart CTA
          bottomSheet: cart.isEmpty
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                    child: SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton(
                        onPressed: () => context.push('/checkout'),
                        style: FilledButton.styleFrom(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white24,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${cart.totalCount}',
                                style: const TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                            const Text(
                              'View Cart & Checkout',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                            ),
                            Text(
                              '\$${cart.subtotal.toStringAsFixed(2)}',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
    );
  }

  void _showAccountSheet(BuildContext context) {
    final auth = ref.read(authProvider);
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(auth.customer?.name ?? 'Customer',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            Text(auth.customer?.phone ?? '', style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 20),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.receipt_long_rounded),
              title: const Text('My Orders'),
              onTap: () {
                Navigator.pop(context);
                context.push('/orders');
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.logout_rounded, color: Colors.red),
              title: const Text('Sign Out', style: TextStyle(color: Colors.red)),
              onTap: () async {
                Navigator.pop(context);
                await ref.read(authProvider.notifier).logout();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _FulfillmentChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final Color primary;
  final VoidCallback onTap;

  const _FulfillmentChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.primary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        height: 46,
        decoration: BoxDecoration(
          color: selected ? primary.withOpacity(0.12) : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? primary : Colors.transparent, width: 1.5),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: selected ? primary : Colors.grey.shade700),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13.5,
                color: selected ? primary : Colors.grey.shade800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuItemCard extends StatelessWidget {
  final MenuItemModel item;
  final String? imageUrl;
  final Color primary;
  final VoidCallback? onTap;

  const _MenuItemCard({
    required this.item,
    required this.imageUrl,
    required this.primary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 82,
                height: 82,
                child: imageUrl != null
                    ? CachedNetworkImage(
                        imageUrl: imageUrl!,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => _placeholder(),
                      )
                    : _placeholder(),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  if (item.description.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      item.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '\$${item.price.toStringAsFixed(2)}',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: primary),
                      ),
                      if (item.isSoldOut)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.red.shade50,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Sold Out',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.red.shade700),
                          ),
                        )
                      else
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: primary,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.add_rounded, color: Colors.white, size: 20),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeholder() => Container(
        color: Colors.grey.shade100,
        child: const Icon(Icons.fastfood_rounded, color: Colors.grey, size: 30),
      );
}
