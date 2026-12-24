import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../l10n/l10n.dart';
import '../models/order_models.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import '../widgets/dish.dart';
import 'branches_screen.dart';
import 'menu_screen.dart';
import 'orders_screen.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        body: SafeArea(
          bottom: false,
          child: ref.watch(storeInitProvider).when(
                skipLoadingOnRefresh: true,
                loading: () => const Loading(),
                error: (e, _) => MessageView.error(e, () => ref.invalidate(storeInitProvider)),
                data: (data) => _HomeBody(data: data),
              ),
        ),
      );
}

class _HomeBody extends ConsumerWidget {
  const _HomeBody({required this.data});
  final StoreInitResponse data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final orders = ref.watch(customerOrdersProvider).valueOrNull ?? const <OnlineOrder>[];
    final loyalty = ref.watch(customerLoyaltyProvider).valueOrNull;
    final active = orders.where((o) => o.isActive).toList();
    final last = orders
        .where((o) => !o.isActive && !o.isStopped && o.storeCode == ref.watch(branchProvider))
        .firstOrNull;

    final onSale = data.menuItems.where((i) => !i.isSoldOut).toList();
    final popular = [
      for (final id in data.popularItemIds) onSale.where((i) => i.id == id).firstOrNull,
    ].nonNulls.toList();
    // A new store has no sales yet: show dishes with photos, without calling them popular.
    final hasSales = popular.length >= 4;
    final featured = hasSales ? popular : onSale.where((i) => i.image != null).take(8).toList();

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(customerOrdersProvider);
        ref.invalidate(customerLoyaltyProvider);
        return ref.refresh(storeInitProvider.future);
      },
      child: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            _BranchHeader(data: data),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FulfillmentPicker(ordering: data.ordering),
                  const SizedBox(height: 12),
                  Panel(
                    onTap: () => openMenu(context, ref, search: true),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        const AppIcon(Solar.search, color: AppTheme.muted),
                        const SizedBox(width: 12),
                        Text(tr('Search the menu'), style: const TextStyle(fontSize: 16, color: AppTheme.muted)),
                      ],
                    ),
                  ),
                  if (data.ordering.isPaused || !data.ordering.isOpenNow || !data.ordering.isEnabled) ...[
                    const SizedBox(height: 12),
                    ClosedNotice(ordering: data.ordering),
                  ],
                  for (final o in active) ...[const SizedBox(height: 12), ActiveOrderCard(order: o)],
                ],
              ),
            ),
            if (data.store.bannerUrl != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: AspectRatio(
                  aspectRatio: 2.1,
                  child: NetImage(data.resolveImageUrl(data.store.bannerUrl), radius: AppTheme.radius),
                ),
              ),
            for (final offer in data.offers.take(3))
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: _OfferPanel(offer: offer),
              ),
            if (data.menuItems.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 48),
                child: MessageView(
                  icon: Solar.menu,
                  title: tr('The menu is empty'),
                  body: tr('This branch has not added any dishes yet.'),
                ),
              )
            else ...[const SizedBox(height: 22), _Categories(data: data)],
            if (last != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
                child: _OrderAgain(order: last),
              ),
            if (featured.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 8, 4),
                child: SectionTitle(
                  hasSales ? tr('Most ordered here') : tr('From the menu'),
                  action: tr('See all'),
                  onAction: () => context.go('/menu'),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 230,
                    mainAxisExtent: 216,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 18,
                  ),
                  itemCount: featured.length,
                  itemBuilder: (_, i) =>
                      DishTile(item: featured[i], imageUrl: data.resolveImageUrl(featured[i].image)),
                ),
              ),
            ],
            if (loyalty != null && loyalty.enabled)
              Padding(padding: const EdgeInsets.fromLTRB(20, 24, 20, 0), child: PointsPanel(loyalty: loyalty)),
          ],
        ),
      ),
    );
  }
}

class _BranchHeader extends ConsumerWidget {
  const _BranchHeader({required this.data});
  final StoreInitResponse data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final several = (ref.watch(branchesProvider).valueOrNull?.length ?? 1) > 1;
    final o = data.ordering;
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: several ? () => context.push('/branches') : null,
            borderRadius: BorderRadius.circular(AppTheme.radius),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(data.store.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700)),
                      ),
                      if (several) ...[const SizedBox(width: 4), const AppIcon(Solar.down, size: 20)],
                    ],
                  ),
                  OpenLabel(open: o.isOpenNow, paused: o.isPaused, hours: o.hoursToday),
                ],
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: tr('Favourites'),
          onPressed: () => context.push('/favourites'),
          icon: const AppIcon(Solar.heart, size: 26, color: AppTheme.muted),
        ),
        const SizedBox(width: 10),
      ],
    );
  }
}

/// Pickup or delivery, with where the food goes underneath.
class FulfillmentPicker extends ConsumerWidget {
  const FulfillmentPicker({super.key, required this.ordering});
  final OrderingConfig ordering;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final brand = Theme.of(context).colorScheme.primary;

    Widget side(String type, Solar icon, String title, String detail, VoidCallback onTap) {
      final on = cart.fulfillmentType == type;
      return Expanded(
        child: Semantics(
          selected: on,
          button: true,
          child: Panel(
            onTap: onTap,
            color: on ? brand : AppTheme.fill,
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                AppIcon(icon, size: 30, color: on ? Colors.white : brand),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700, color: on ? Colors.white : AppTheme.ink)),
                      Text(detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, color: on ? Colors.white : AppTheme.muted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final notifier = ref.read(cartProvider.notifier);
    return Row(
      children: [
        if (ordering.pickupEnabled)
          side('pickup', Solar.shop, tr('Pickup'), tr('{n} min', {'n': ordering.prepTimeMinutes}),
              () => notifier.setFulfillmentType('pickup')),
        if (ordering.pickupEnabled && ordering.deliveryEnabled) const SizedBox(width: 10),
        if (ordering.deliveryEnabled)
          side('delivery', Solar.delivery, tr('Delivery'),
              cart.deliveryAddress?.addressText ?? tr('Set address'), () {
            // Tapping again, or having no address yet, opens the address list.
            if (cart.isDelivery || cart.deliveryAddress == null) context.push('/addresses?pick=1');
            notifier.setFulfillmentType('delivery');
          }),
      ],
    );
  }
}

/// Why ordering is limited right now, and what the customer can still do.
class ClosedNotice extends StatelessWidget {
  const ClosedNotice({super.key, required this.ordering});
  final OrderingConfig ordering;

  @override
  Widget build(BuildContext context) {
    final o = ordering;
    final text = !o.isEnabled
        ? tr('This branch is not taking app orders at the moment.')
        : o.isPaused
            ? tr('The kitchen is busy and has paused new orders. Please try again soon.')
            : o.canSchedule
                ? tr('Closed now, but you can order for later.')
                : tr('Closed now. You can look at the menu and order when we open.');
    return Panel(
      color: const Color(0xFFFFF4DC),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const AppIcon(Solar.clock, color: AppTheme.warning),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 15, height: 1.4, color: AppTheme.warning))),
        ],
      ),
    );
  }
}

class _Categories extends ConsumerWidget {
  const _Categories({required this.data});
  final StoreInitResponse data;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = data.categories.where((c) => data.menuItems.any((i) => i.categoryId == c.id)).toList();
    return SizedBox(
      height: 116,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: cats.length,
        separatorBuilder: (_, __) => const SizedBox(width: 14),
        itemBuilder: (_, i) {
          final c = cats[i];
          final photo =
              c.image ?? data.menuItems.where((m) => m.categoryId == c.id && m.image != null).firstOrNull?.image;
          return InkWell(
            borderRadius: BorderRadius.circular(AppTheme.radius),
            onTap: () => openMenu(context, ref, category: c.id),
            child: SizedBox(
              width: 82,
              child: Column(
                children: [
                  photo == null && c.icon != null
                      ? Container(
                          width: 72,
                          height: 72,
                          alignment: Alignment.center,
                          decoration: const BoxDecoration(color: AppTheme.fill, shape: BoxShape.circle),
                          child: Text(c.icon!, style: const TextStyle(fontSize: 32)),
                        )
                      : NetImage(data.resolveImageUrl(photo), width: 72, height: 72, radius: 36),
                  const SizedBox(height: 6),
                  Text(c.title,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13.5, height: 1.2, fontWeight: FontWeight.w500)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _OfferPanel extends StatelessWidget {
  const _OfferPanel({required this.offer});
  final Offer offer;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Panel(
      color: AppTheme.tint(brand),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          AppIcon(Solar.ticket, size: 32, color: brand),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(offer.title, style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
                if (offer.description.isNotEmpty)
                  Text(offer.description,
                      style: const TextStyle(fontSize: 14.5, height: 1.35, color: AppTheme.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderAgain extends ConsumerWidget {
  const _OrderAgain({required this.order});
  final OnlineOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Panel(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Your last order'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  Text(orderSummary(order),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: AppTheme.muted)),
                ],
              ),
            ),
            TextButton(onPressed: () => reorder(context, ref, order), child: Text(tr('Order again'))),
          ],
        ),
      );
}

class PointsPanel extends StatelessWidget {
  const PointsPanel({super.key, required this.loyalty, this.link = true});
  final LoyaltyInfo loyalty;

  /// Opens the points page when tapped.
  final bool link;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    final left = loyalty.minPointsToRedeem - loyalty.pointsBalance;
    return Panel(
      color: AppTheme.tint(brand),
      onTap: link ? () => context.push('/points') : null,
      child: Row(
        children: [
          AppIcon(Solar.gift, size: 34, color: brand),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('{n} points', {'n': loyalty.pointsBalance}),
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                Text(
                  left > 0
                      ? tr('{n} more points until you can use them', {'n': left})
                      : tr('Worth {amount} on your order', {'amount': riel(loyalty.redeemableValue)}),
                  style: const TextStyle(fontSize: 14.5, color: AppTheme.muted),
                ),
              ],
            ),
          ),
          if (link) const AppIcon(Solar.next, size: 18, color: AppTheme.muted),
        ],
      ),
    );
  }
}
