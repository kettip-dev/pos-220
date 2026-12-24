import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../l10n/l10n.dart';
import '../providers/app_providers.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import '../widgets/promotions.dart';

/// Everything the chosen branch is promoting now.
class PromotionsScreen extends ConsumerWidget {
  const PromotionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: Text(tr('Promotions'))),
        body: ref.watch(storeInitProvider).when(
              skipLoadingOnRefresh: true,
              loading: () => const Loading(),
              error: (e, _) => MessageView.error(e, () => ref.invalidate(storeInitProvider)),
              data: (data) => data.offers.isEmpty && data.banners.isEmpty
                  ? MessageView(
                      icon: Solar.ticket,
                      title: tr('No promotions right now'),
                      body: tr('New offers from this branch will show here.'),
                    )
                  : RefreshIndicator(
                      onRefresh: () => ref.refresh(storeInitProvider.future),
                      child: ContentWidth(
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                          children: [
                            for (final offer in data.offers) ...[OfferCard(offer: offer), const SizedBox(height: 12)],
                            for (final banner in data.banners) ...[
                              const SizedBox(height: 8),
                              AspectRatio(aspectRatio: 2, child: PromoBannerCard(banner: banner, data: data)),
                              if (banner.title.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                ExcludeSemantics(
                                  child: Text(banner.title,
                                      style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
                                ),
                              ],
                              const SizedBox(height: 12),
                            ],
                          ],
                        ),
                      ),
                    ),
            ),
      );
}
