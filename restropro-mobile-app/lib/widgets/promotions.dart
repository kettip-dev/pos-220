import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/store_models.dart';
import '../screens/item_screen.dart' show openItem;
import '../screens/menu_screen.dart' show openMenu;
import '../theme/app_theme.dart';
import 'app_icon.dart';
import 'common.dart';

/// Banners are twice as wide as they are high.
const _bannerRatio = 2.0;

/// Banners that slide on by themselves. They hold still while touched, while
/// another page is on top, and when the phone is set to reduce motion.
class BannerCarousel extends StatefulWidget {
  const BannerCarousel({super.key, required this.slides});
  final List<Widget> slides;

  @override
  State<BannerCarousel> createState() => _BannerCarouselState();
}

class _BannerCarouselState extends State<BannerCarousel> {
  static const _hold = Duration(seconds: 5);

  // Far from the start, so the banners go round in both directions.
  late int _page = widget.slides.length * 1000;
  late final _pages = PageController(initialPage: _page, viewportFraction: 0.91);
  Timer? _timer;
  bool _moves = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _moves = TickerMode.valuesOf(context).enabled && !MediaQuery.disableAnimationsOf(context);
    _restart();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  void _restart() {
    _timer?.cancel();
    if (!_moves) return;
    _timer = Timer.periodic(_hold, (_) {
      if (!_pages.hasClients || widget.slides.length < 2) return;
      _pages.nextPage(duration: const Duration(milliseconds: 450), curve: Curves.easeInOut);
    });
  }

  @override
  Widget build(BuildContext context) {
    final slides = widget.slides;
    if (slides.isEmpty) return const SizedBox();
    if (slides.length == 1) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: AspectRatio(aspectRatio: _bannerRatio, child: slides.single),
      );
    }
    final brand = Theme.of(context).colorScheme.primary;
    return LayoutBuilder(
      builder: (_, box) => Column(
        children: [
          SizedBox(
            height: (box.maxWidth * _pages.viewportFraction - 10) / _bannerRatio,
            child: Listener(
              onPointerDown: (_) => _timer?.cancel(),
              onPointerUp: (_) => _restart(),
              onPointerCancel: (_) => _restart(),
              child: PageView.builder(
                controller: _pages,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: slides[i % slides.length],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < slides.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page % slides.length ? 20 : 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: i == _page % slides.length ? brand : const Color(0xFFD5DBD6),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A picture the restaurant uploaded; a tap opens what it promotes.
class PromoBannerCard extends ConsumerWidget {
  const PromoBannerCard({super.key, required this.banner, required this.data});
  final PromoBanner banner;
  final StoreInitResponse data;

  VoidCallback? _action(BuildContext context, WidgetRef ref) {
    switch (banner.linkType) {
      case 'menu':
        return () => openMenu(context, ref);
      case 'category':
        return () => openMenu(context, ref, category: banner.linkId);
      case 'item':
        final item = data.menuItems.where((i) => i.id == banner.linkId).firstOrNull;
        return item == null ? null : () => openItem(context, item, data.resolveImageUrl(item.image));
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onTap = _action(context, ref);
    return Semantics(
      image: true,
      button: onTap != null,
      label: banner.title,
      child: Stack(
        fit: StackFit.expand,
        children: [
          NetImage(data.resolveImageUrl(banner.image), radius: AppTheme.radius, icon: Solar.ticket),
          Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(AppTheme.radius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap),
          ),
        ],
      ),
    );
  }
}

/// Banner in the brand colour with words and, if there is one, a dish photo.
class TextBanner extends StatelessWidget {
  const TextBanner({super.key, required this.icon, required this.title, this.detail = '', this.photoUrl, this.onTap});
  final Solar icon;
  final String title;
  final String detail;
  final String? photoUrl;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Panel(
        color: Theme.of(context).colorScheme.primary,
        padding: EdgeInsets.zero,
        onTap: onTap,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 6,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (photoUrl != null) ...[AppIcon(icon, size: 30, color: Colors.white), const SizedBox(height: 8)],
                    Flexible(
                      child: Text(title,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 20, height: 1.3, fontWeight: FontWeight.w700, color: Colors.white)),
                    ),
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(detail,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 14.5, height: 1.35, color: Colors.white)),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(
              flex: photoUrl == null ? 3 : 5,
              child: photoUrl == null
                  ? Center(child: AppIcon(icon, size: 76, color: Colors.white))
                  : NetImage(photoUrl),
            ),
          ],
        ),
      );
}

/// A discount the restaurant gives by itself.
class OfferCard extends StatelessWidget {
  const OfferCard({super.key, required this.offer});
  final Offer offer;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Panel(
      color: AppTheme.tint(brand),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          AppIcon(Solar.ticket, size: 36, color: brand),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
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

/// Offers side by side; a single one takes the whole width.
class OfferRow extends StatelessWidget {
  const OfferRow({super.key, required this.offers});
  final List<Offer> offers;

  @override
  Widget build(BuildContext context) {
    const side = EdgeInsets.symmetric(horizontal: 20);
    if (offers.length == 1) return Padding(padding: side, child: OfferCard(offer: offers.single));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: side,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, offer) in offers.indexed) ...[
              if (i > 0) const SizedBox(width: 12),
              SizedBox(width: 270, child: OfferCard(offer: offer)),
            ],
          ],
        ),
      ),
    );
  }
}
