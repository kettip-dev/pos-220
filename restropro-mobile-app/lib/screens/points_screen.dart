import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../l10n/l10n.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'home_screen.dart' show PointsPanel;
import 'orders_screen.dart' show orderDate;

/// Points at the chosen branch: how many, how they work, where they came from.
class PointsScreen extends ConsumerWidget {
  const PointsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final branch = ref.watch(storeInitProvider).valueOrNull?.store.name ?? '';
    final several = (ref.watch(branchesProvider).valueOrNull?.length ?? 1) > 1;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Points'))),
      body: ref.watch(customerLoyaltyProvider).when(
            skipLoadingOnRefresh: true,
            loading: () => const Loading(),
            error: (e, _) => MessageView.error(e, () => ref.invalidate(customerLoyaltyProvider)),
            data: (loyalty) => loyalty == null
                ? const SizedBox()
                : RefreshIndicator(
                    onRefresh: () => ref.refresh(customerLoyaltyProvider.future),
                    child: ContentWidth(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                        children: [
                          PointsPanel(loyalty: loyalty, link: false),
                          const SizedBox(height: 14),
                          Text(_rules(loyalty, several ? branch : null),
                              style: const TextStyle(fontSize: 15, height: 1.5, color: AppTheme.muted)),
                          if (loyalty.history.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            SectionTitle(tr('History')),
                            const SizedBox(height: 4),
                            for (final change in loyalty.history) _ChangeRow(change: change),
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
    );
  }

  String _rules(LoyaltyInfo l, String? branch) {
    final perDollar = l.pointsPerDollar;
    return [
      if (perDollar > 0)
        tr('Points for every {amount} you spend: {n}.', {
          'n': perDollar == perDollar.roundToDouble() ? perDollar.round() : perDollar,
          'amount': money(1),
        }),
      tr('Turn on "Use points" when you order to pay less.'),
      if (branch != null) tr('These points are for {branch}. Each branch keeps its own.', {'branch': branch}),
    ].join('\n');
  }
}

class _ChangeRow extends StatelessWidget {
  const _ChangeRow({required this.change});
  final PointsChange change;

  @override
  Widget build(BuildContext context) {
    final up = change.points > 0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  switch (change.type) {
                    'EARNED' => tr('Earned from an order'),
                    'REDEEMED' => tr('Used on an order'),
                    'VOID_REVERSAL' => up ? tr('Given back from a cancelled order') : tr('Order cancelled'),
                    _ => tr('Changed by the restaurant'),
                  },
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                ),
                Text(orderDate(change.createdAt), style: const TextStyle(fontSize: 14, color: AppTheme.muted)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text('${up ? '+' : ''}${change.points}',
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: up ? Theme.of(context).colorScheme.primary : AppTheme.ink)),
        ],
      ),
    );
  }
}
