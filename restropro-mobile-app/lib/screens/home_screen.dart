import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'item_detail_sheet.dart';
import 'otp_login_sheet.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storeAsync = ref.watch(storeInitProvider);
    return storeAsync.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (err, _) => Scaffold(
        body: StoreLoadError(message: err.toString(), onRetry: () => ref.invalidate(storeInitProvider)),
      ),
      data: (data) => _HomeBody(data: data),
    );
  }
}

class _HomeBody extends ConsumerWidget {
  final StoreInitResponse data;
  const _HomeBody({required this.data});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    final loyalty = ref.watch(customerLoyaltyProvider).valueOrNull;
    final ordering = data.ordering;
    final firstName = auth.isLoggedIn ? auth.customer!.name.trim().split(RegExp(r'\s+')).first : '';
    final showSignIn = !auth.isLoggedIn;
    final showPoints = loyalty != null && loyalty.enabled;
    final hasCard = showSignIn || showPoints;

    final recommended = data.menuItems.where((i) => !i.isSoldOut && i.image != null).take(8).toList();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        body: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(storeInitProvider);
            ref.invalidate(customerLoyaltyProvider);
          },
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              Stack(
                children: [
                  _Hero(data: data, extraBottom: hasCard ? 70 : 0),
                  if (hasCard)
                    Padding(
                      padding: EdgeInsets.only(top: _Hero.height(context) - 20, left: 20, right: 20),
                      child: showPoints
                          ? _PointsCard(loyalty: loyalty)
                          : _SignInCard(onTap: () => showOtpLoginSheet(context)),
                    ),
                ],
              ),
              if (ordering.closedMessage != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: _ClosedBanner(message: ordering.closedMessage!, paused: ordering.isPaused),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                child: Text(
                  firstName.isEmpty ? 'Hi there, what\'s your order today?' : 'Hi $firstName, what\'s your order today?',
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _FulfillmentCards(ordering: ordering),
              ),
              if (recommended.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 28, 12, 8),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text('Recommended for you', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                      ),
                      TextButton(
                        onPressed: () => context.go('/menu'),
                        style: TextButton.styleFrom(foregroundColor: AppTheme.muted),
                        child: const Text('See all'),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 250,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: recommended.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 14),
                    itemBuilder: (context, i) {
                      final item = recommended[i];
                      final url = data.resolveImageUrl(item.image);
                      return _RecommendedCard(
                        item: item,
                        imageUrl: url,
                        badge: i == 0 ? 'Top pick' : (i == 1 ? 'Popular' : null),
                        onTap: () => showItemDetailSheet(context, item, url),
                      );
                    },
                  ),
                ),
              ],
              const SizedBox(height: 28),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Hero banner
// ---------------------------------------------------------------------------

class _Hero extends ConsumerStatefulWidget {
  final StoreInitResponse data;
  final double extraBottom;
  const _Hero({required this.data, required this.extraBottom});

  static double height(BuildContext context) => MediaQuery.paddingOf(context).top + 290;

  @override
  ConsumerState<_Hero> createState() => _HeroState();
}

class _HeroState extends ConsumerState<_Hero> {
  final _controller = PageController();
  Timer? _timer;
  int _page = 0;

  List<String> get _photos {
    final d = widget.data;
    final urls = <String>[];
    if (d.store.bannerUrl != null) urls.add(d.store.bannerUrl!);
    for (final item in d.menuItems) {
      final u = d.resolveImageUrl(item.image);
      if (u != null && !urls.contains(u)) urls.add(u);
      if (urls.length >= 4) break;
    }
    return urls;
  }

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      final n = _photos.length;
      if (n < 2 || !_controller.hasClients) return;
      _controller.animateToPage((_page + 1) % n,
          duration: const Duration(milliseconds: 500), curve: Curves.easeOutCubic);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    final dark = Color.alphaBlend(Colors.black.withValues(alpha: 0.45), brand);
    final d = widget.data;
    final photos = _photos;
    final prices = d.menuItems.where((i) => i.price > 0).map((i) => i.price);
    final fromPrice = prices.isEmpty ? null : prices.reduce((a, b) => a < b ? a : b);
    final ordering = d.ordering;
    final chip = ordering.isEnabled && ordering.isOpenNow && !ordering.isPaused
        ? 'OPEN NOW · READY IN ${ordering.prepTimeMinutes} MIN'
        : 'TODAY\'S MENU';

    return SizedBox(
      height: _Hero.height(context) + widget.extraBottom,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: dark),
          if (photos.isNotEmpty)
            PageView.builder(
              controller: _controller,
              itemCount: photos.length,
              onPageChanged: (i) => setState(() => _page = i),
              itemBuilder: (_, i) => NetImage(photos[i], fallbackColor: dark),
            ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [dark.withValues(alpha: 0.95), dark.withValues(alpha: 0.55), dark.withValues(alpha: 0.1)],
                ),
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 24 + widget.extraBottom),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            chip,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600, letterSpacing: 0.3),
                          ),
                        ),
                      ),
                      const Spacer(),
                      Material(
                        color: Colors.white,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: 'My orders',
                          icon: const Icon(Icons.notifications_none_rounded, color: AppTheme.ink),
                          onPressed: () => context.go('/orders'),
                        ),
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    d.store.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 30, height: 1.12, fontWeight: FontWeight.w700),
                  ),
                  if (fromPrice != null) ...[
                    const SizedBox(height: 6),
                    Text.rich(
                      TextSpan(
                        text: 'Your favorites starting ',
                        children: [
                          TextSpan(text: 'from ${money(fromPrice)}', style: const TextStyle(fontWeight: FontWeight.w800)),
                        ],
                      ),
                      style: const TextStyle(color: Colors.white, fontSize: 14.5),
                    ),
                  ],
                  if (photos.length > 1) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: List.generate(photos.length, (i) {
                        final active = i == _page;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          margin: const EdgeInsets.only(right: 5),
                          width: active ? 16 : 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: active ? Colors.white : Colors.white54,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        );
                      }),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Loyalty
// ---------------------------------------------------------------------------

BoxDecoration _cardDecoration() => BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 24, offset: Offset(0, 8))],
    );

class _PointsCard extends StatelessWidget {
  final LoyaltyInfo loyalty;
  const _PointsCard({required this.loyalty});

  static const _stamps = 6;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    final goal = loyalty.minPointsToRedeem <= 0 ? 1 : loyalty.minPointsToRedeem;
    final ready = loyalty.pointsBalance >= goal;
    final filled = ready ? _stamps : (loyalty.pointsBalance * _stamps / goal).floor().clamp(0, _stamps - 1);
    final remaining = (goal - loyalty.pointsBalance).clamp(0, goal);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: _cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(10)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.card_giftcard_rounded, color: Colors.white, size: 19),
                    const SizedBox(width: 8),
                    Text(
                      '${loyalty.pointsBalance} Points',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 17),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  loyalty.membershipTier,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ],
          ),
          const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1, color: AppTheme.line)),
          Row(
            children: [
              Expanded(
                child: Text(
                  ready
                      ? 'You can redeem ${money(loyalty.redeemableValue)} off at the counter'
                      : '$remaining more points to unlock a reward',
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
              Text('$filled/$_stamps', style: const TextStyle(color: AppTheme.muted, fontSize: 13)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: List.generate(_stamps, (i) {
              final isReward = i == _stamps - 1;
              final on = i < filled;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: i == _stamps - 1 ? 0 : 6),
                  child: AspectRatio(
                    aspectRatio: 0.9,
                    child: Container(
                      decoration: BoxDecoration(
                        color: on ? AppTheme.tint(brand) : Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: on ? null : Border.all(color: AppTheme.line, width: 1.2),
                      ),
                      alignment: Alignment.center,
                      child: isReward
                          ? Icon(Icons.redeem_rounded, color: on ? brand : AppTheme.muted, size: 22)
                          : Icon(Icons.local_cafe_rounded, color: on ? brand : const Color(0xFFC9C9CF), size: 22),
                    ),
                  ),
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _SignInCard extends StatelessWidget {
  final VoidCallback onTap;
  const _SignInCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Pressable(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: _cardDecoration(),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: AppTheme.tint(brand, 0.12), borderRadius: BorderRadius.circular(14)),
              child: Icon(Icons.card_giftcard_rounded, color: brand),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sign in to earn points', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
                  SizedBox(height: 2),
                  Text('Track orders and collect rewards', style: TextStyle(color: AppTheme.muted, fontSize: 13)),
                ],
              ),
            ),
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppTheme.line)),
              child: const Icon(Icons.chevron_right_rounded, size: 20),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pickup / Delivery
// ---------------------------------------------------------------------------

class _FulfillmentCards extends ConsumerWidget {
  final OrderingConfig ordering;
  const _FulfillmentCards({required this.ordering});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    final cards = <Widget>[
      if (ordering.pickupEnabled)
        _FulfillmentCard(
          title: 'Pick Up',
          subtitle: 'Ready in ${ordering.prepTimeMinutes} min',
          icon: Icons.storefront_rounded,
          selected: cart.fulfillmentType == 'pickup',
          onTap: () {
            ref.read(cartProvider.notifier).setFulfillmentType('pickup');
            context.go('/menu');
          },
        ),
      if (ordering.deliveryEnabled)
        _FulfillmentCard(
          title: 'Delivery',
          subtitle: 'To your door',
          icon: Icons.delivery_dining_rounded,
          selected: cart.fulfillmentType == 'delivery',
          onTap: () async {
            ref.read(cartProvider.notifier).setFulfillmentType('delivery');
            if (ref.read(cartProvider).deliveryAddress == null) {
              await context.push('/address-picker');
            }
            if (context.mounted) context.go('/menu');
          },
        ),
    ];
    if (cards.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(color: AppTheme.surface, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            if (i > 0) const SizedBox(width: 6),
            Expanded(child: cards[i]),
          ],
        ],
      ),
    );
  }
}

class _FulfillmentCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _FulfillmentCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        height: 132,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Colors.white, AppTheme.tint(brand, 0.14)],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: selected ? brand : Colors.transparent, width: 1.6),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned(
              right: -18,
              bottom: -18,
              child: Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(shape: BoxShape.circle, color: AppTheme.tint(brand, 0.16)),
              ),
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: Icon(icon, size: 46, color: brand),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: const TextStyle(fontSize: 12.5, color: Color(0xFF55555C))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Recommended
// ---------------------------------------------------------------------------

class _RecommendedCard extends StatelessWidget {
  final MenuItemModel item;
  final String? imageUrl;
  final String? badge;
  final VoidCallback onTap;

  const _RecommendedCard({required this.item, required this.imageUrl, required this.badge, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Pressable(
      onTap: onTap,
      child: SizedBox(
        width: 168,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(borderRadius: BorderRadius.circular(16), child: NetImage(imageUrl)),
                  if (badge != null)
                    Positioned(
                      top: 10,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(color: brand, borderRadius: BorderRadius.circular(8)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.thumb_up_alt_rounded, size: 12, color: Colors.white),
                            const SizedBox(width: 4),
                            Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    ),
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 8)],
                      ),
                      child: Icon(Icons.add_rounded, color: brand, size: 22),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(item.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
            const SizedBox(height: 2),
            Text(money(item.price), style: TextStyle(color: brand, fontWeight: FontWeight.w800, fontSize: 14)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared states
// ---------------------------------------------------------------------------

class _ClosedBanner extends StatelessWidget {
  final String message;
  final bool paused;
  const _ClosedBanner({required this.message, required this.paused});

  @override
  Widget build(BuildContext context) {
    final fg = paused ? Colors.amber.shade900 : Colors.red.shade700;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: paused ? Colors.amber.shade50 : Colors.red.shade50,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(paused ? Icons.pause_circle_filled_rounded : Icons.schedule_rounded, size: 18, color: fg),
          const SizedBox(width: 10),
          Expanded(child: Text(message, style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13))),
        ],
      ),
    );
  }
}

class StoreLoadError extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const StoreLoadError({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded, size: 52, color: AppTheme.muted),
            const SizedBox(height: 12),
            const Text('Could not load the menu', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 17)),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppTheme.muted)),
            const SizedBox(height: 18),
            FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh_rounded), label: const Text('Retry')),
          ],
        ),
      ),
    );
  }
}
