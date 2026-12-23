import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/l10n.dart';
import '../models/order_models.dart';
import '../models/store_models.dart' show cambodiaTime;
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import 'branches_screen.dart' show switchBranch;
import 'checkout_screen.dart' show AmountRow;
import 'login_screen.dart';

String statusTitle(OnlineOrder o) => switch (o.status) {
      'pending_payment' => tr('Waiting for your payment'),
      'pending_approval' => tr('Sent to the restaurant'),
      'confirmed' => tr('Order accepted'),
      'preparing' => tr('Being cooked'),
      'ready' => o.isDelivery ? tr('Packed, waiting for the driver') : tr('Ready to pick up'),
      'out_for_delivery' => tr('On the way'),
      'delivered' => tr('Delivered'),
      'completed' => tr('Completed'),
      'rejected' => tr('Declined by the restaurant'),
      'cancelled' => tr('Cancelled'),
      _ => o.status,
    };

String orderSummary(OnlineOrder o) => o.items.map((i) => '${i.quantity}× ${i.itemTitle}').join(', ');

String orderDate(DateTime? t) {
  if (t == null) return '';
  final k = cambodiaTime(t);
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(k.day)}/${two(k.month)}/${k.year} ${two(k.hour)}:${two(k.minute)}';
}

/// How many stages the order goes through, and the index of the current one.
({int count, int at}) orderProgress(OnlineOrder o) {
  final stages = [
    'pending_approval',
    'confirmed',
    'preparing',
    'ready',
    if (o.isDelivery) 'out_for_delivery',
    o.isDelivery ? 'delivered' : 'completed',
  ];
  // Staff may close a delivery as "completed".
  final at = o.status == 'completed' ? stages.length - 1 : stages.indexOf(o.status);
  return (count: stages.length, at: at);
}

/// Fill the cart with a past order and open it.
Future<void> reorder(BuildContext context, WidgetRef ref, OnlineOrder order) async {
  final store = order.storeCode;
  if (store != null && !await switchBranch(context, ref, store)) return;
  if (!context.mounted) return;
  if (!ref.read(cartProvider).isEmpty) {
    final ok = await confirm(
      context,
      title: tr('Replace your current order?'),
      body: tr('The dishes in it now will be removed.'),
      action: tr('Replace'),
    );
    if (!ok) return;
  }
  try {
    final data = await ref.read(storeInitProvider.future);
    final missing = ref.read(cartProvider.notifier).reorder(order, data);
    if (!context.mounted) return;
    if (missing == order.items.length) {
      showMessage(context, tr('These dishes are not on the menu today.'));
      return;
    }
    if (missing > 0) showMessage(context, tr('{n} dishes are not available today and were left out.', {'n': missing}));
    context.push('/checkout');
  } catch (e) {
    if (context.mounted) showMessage(context, '$e');
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.order});
  final OnlineOrder order;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    final p = orderProgress(order);
    return Row(
      children: [
        for (var i = 0; i < p.count; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              height: 6,
              decoration: BoxDecoration(
                color: i <= p.at ? brand : AppTheme.tint(brand, 0.2),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// An order in progress: status, how far along, when to expect it.
class ActiveOrderCard extends StatelessWidget {
  const ActiveOrderCard({super.key, required this.order});
  final OnlineOrder order;

  @override
  Widget build(BuildContext context) {
    final o = order;
    return Panel(
      color: AppTheme.tint(Theme.of(context).colorScheme.primary),
      onTap: () => context.push('/orders/${o.id}?store=${o.storeCode}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(statusTitle(o), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              const AppIcon(Solar.next, size: 20),
            ],
          ),
          Text(
            [orderSummary(o), if (o.storeName != null) o.storeName!].join('\n'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14.5, height: 1.4, color: AppTheme.muted),
          ),
          const SizedBox(height: 12),
          _ProgressBar(order: o),
        ],
      ),
    );
  }
}

class OrdersScreen extends ConsumerWidget {
  const OrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(authProvider).isLoggedIn) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Orders'))),
        body: MessageView(
          icon: Solar.orders,
          title: tr('See your orders here'),
          body: tr('Sign in to follow an order and repeat past ones.'),
          action: tr('Sign in'),
          onAction: () => signIn(context),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(tr('Orders'))),
      body: ref.watch(customerOrdersProvider).when(
            skipLoadingOnRefresh: true,
            loading: () => const Loading(),
            error: (e, _) => MessageView.error(e, () => ref.invalidate(customerOrdersProvider)),
            data: (orders) {
              if (orders.isEmpty) {
                return MessageView(
                  icon: Solar.bag,
                  title: tr('No orders yet'),
                  body: tr('Your orders will show here once you place one.'),
                  action: tr('See the menu'),
                  onAction: () => context.go('/menu'),
                );
              }
              final active = orders.where((o) => o.isActive);
              final past = orders.where((o) => !o.isActive);
              return RefreshIndicator(
                onRefresh: () => ref.refresh(customerOrdersProvider.future),
                child: ContentWidth(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                    children: [
                      for (final o in active)
                        Padding(padding: const EdgeInsets.only(bottom: 12), child: ActiveOrderCard(order: o)),
                      if (active.isNotEmpty && past.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 12, bottom: 4),
                          child: SectionTitle(tr('Past orders')),
                        ),
                      for (final o in past) _PastOrder(order: o),
                    ],
                  ),
                ),
              );
            },
          ),
    );
  }
}

class _PastOrder extends ConsumerWidget {
  const _PastOrder({required this.order});
  final OnlineOrder order;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = order;
    return InkWell(
      borderRadius: BorderRadius.circular(AppTheme.radius),
      onTap: () => context.push('/orders/${o.id}?store=${o.storeCode}'),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(orderSummary(o),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 12),
                Text(riel(o.grandTotal), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 2),
            Text([orderDate(o.createdAt), if (o.storeName != null) o.storeName!].join('  '),
                style: const TextStyle(fontSize: 14, color: AppTheme.muted)),
            Row(
              children: [
                Expanded(
                  child: Text(statusTitle(o),
                      style: TextStyle(fontSize: 14, color: o.isStopped ? AppTheme.danger : AppTheme.muted)),
                ),
                TextButton(onPressed: () => reorder(context, ref, o), child: Text(tr('Order again'))),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class OrderScreen extends ConsumerStatefulWidget {
  const OrderScreen({super.key, required this.orderId, required this.store});
  final int orderId;
  final String store;

  @override
  ConsumerState<OrderScreen> createState() => _OrderScreenState();
}

/// One order; reloads whenever the restaurant changes it.
final orderProvider = FutureProvider.autoDispose.family<OnlineOrder, ({String store, int id})>((ref, key) async {
  final api = ref.watch(apiClientProvider);
  final socket = ref.watch(socketServiceProvider);
  final updates = socket.statusUpdates.listen((e) {
    if ((e['onlineOrderId'] as num?)?.toInt() == key.id) ref.invalidateSelf();
  });
  ref.onDispose(updates.cancel);
  final token = await api.tokenFor(key.store);
  if (token != null) socket.follow(token);
  return api.fetchOrder(key.store, key.id);
});

class _OrderScreenState extends ConsumerState<OrderScreen> {
  bool _cancelling = false;

  Future<void> _cancel(OnlineOrder o) async {
    final ok = await confirm(
      context,
      title: tr('Cancel this order?'),
      body: tr('The restaurant has not accepted it yet, so you can still cancel for free.'),
      action: tr('Cancel order'),
      danger: true,
    );
    if (!ok) return;
    setState(() => _cancelling = true);
    try {
      await ref.read(apiClientProvider).cancelOrder(widget.store, o.id);
    } catch (e) {
      if (mounted) showMessage(context, '$e');
    }
    ref.invalidate(orderProvider((store: widget.store, id: widget.orderId)));
    ref.invalidate(customerOrdersProvider);
    if (mounted) setState(() => _cancelling = false);
  }

  @override
  Widget build(BuildContext context) {
    final provider = orderProvider((store: widget.store, id: widget.orderId));
    final branch = ref
        .watch(branchesProvider)
        .valueOrNull
        ?.where((b) => b.storeCode == widget.store)
        .firstOrNull;

    return Scaffold(
      appBar: AppBar(title: Text(tr('Order'))),
      body: ref.watch(provider).when(
            skipLoadingOnRefresh: true,
            loading: () => const Loading(),
            error: (e, _) => MessageView.error(e, () => ref.invalidate(provider)),
            data: (o) => RefreshIndicator(
              onRefresh: () => ref.refresh(provider.future),
              child: ContentWidth(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  children: [
                    Text(statusTitle(o),
                        style: TextStyle(
                            fontSize: 26,
                            height: 1.25,
                            fontWeight: FontWeight.w700,
                            color: o.isStopped ? AppTheme.danger : AppTheme.ink)),
                    const SizedBox(height: 4),
                    Text(_detail(o), style: const TextStyle(fontSize: 16, height: 1.45, color: AppTheme.muted)),
                    if (o.isStopped && o.paymentStatus == 'paid') ...[
                      const SizedBox(height: 14),
                      Panel(
                        color: const Color(0xFFFFF4DC),
                        child: Text(tr('You already paid for this order. Call the restaurant to get your money back.'),
                            style: const TextStyle(fontSize: 15.5, height: 1.45, color: AppTheme.warning)),
                      ),
                    ],
                    if (!o.isStopped) ...[const SizedBox(height: 20), _ProgressBar(order: o)],
                    if (o.canRate) ...[
                      const SizedBox(height: 20),
                      _RatePanel(
                        onSend: (stars, comment) async {
                          await ref.read(apiClientProvider).rateOrder(widget.store, o.id, stars, comment);
                          ref.invalidate(provider);
                        },
                      ),
                    ] else if (o.rating != null) ...[
                      const SizedBox(height: 20),
                      _Stars(value: o.rating!),
                      if (o.ratingComment?.isNotEmpty ?? false)
                        Padding(
                          padding: const EdgeInsets.only(top: 4, left: 6),
                          child: Text('“${o.ratingComment}”',
                              style: const TextStyle(fontSize: 15, color: AppTheme.muted)),
                        ),
                    ],
                    if (o.status == 'pending_payment') ...[
                      const SizedBox(height: 20),
                      PrimaryButton(
                        label: tr('Pay now'),
                        trailing: riel(o.grandTotal),
                        onPressed: () =>
                            context.push('/payment/${o.id}?store=${widget.store}', extra: o.paymentPayload),
                      ),
                    ],
                    if (o.driverName?.isNotEmpty ?? false) ...[
                      const SizedBox(height: 16),
                      Panel(
                        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                        child: Row(
                          children: [
                            const AppIcon(Solar.delivery, size: 28),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(tr('Driver: {name}', {'name': o.driverName!}),
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                            ),
                            if (o.driverPhone?.isNotEmpty ?? false)
                              TextButton(
                                onPressed: () => launchUrl(Uri(scheme: 'tel', path: o.driverPhone)),
                                child: Text(tr('Call')),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 26),
                    SectionTitle(o.isDelivery ? tr('Delivery') : tr('Pickup')),
                    const SizedBox(height: 8),
                    if (branch != null) Text(branch.name, style: const TextStyle(fontSize: 16)),
                    Text(
                      o.isDelivery ? (o.deliveryAddress?.addressText ?? '') : (branch?.address ?? ''),
                      style: const TextStyle(fontSize: 15, height: 1.4, color: AppTheme.muted),
                    ),
                    if (branch != null)
                      Transform.translate(
                        offset: const Offset(-12, 0),
                        child: Row(
                          children: [
                            if (branch.phone.isNotEmpty)
                              TextButton.icon(
                                onPressed: () => launchUrl(Uri(scheme: 'tel', path: branch.phone)),
                                icon: const AppIcon(Solar.phone, size: 20),
                                label: Text(tr('Call the restaurant')),
                              ),
                            if (!o.isDelivery && branch.lat != null && branch.lng != null)
                              TextButton.icon(
                                onPressed: () => launchUrl(
                                  Uri.https('www.google.com', '/maps/dir/',
                                      {'api': '1', 'destination': '${branch.lat},${branch.lng}'}),
                                  mode: LaunchMode.externalApplication,
                                ),
                                icon: const AppIcon(Solar.route, size: 20),
                                label: Text(tr('Directions')),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 18),
                    SectionTitle(tr('Dishes')),
                    const SizedBox(height: 4),
                    for (final i in o.items)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 34,
                              child: Text('${i.quantity}×',
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(i.itemTitle, style: const TextStyle(fontSize: 16)),
                                  if (i.choices.isNotEmpty)
                                    Text(i.choices,
                                        style: const TextStyle(fontSize: 14, color: AppTheme.muted)),
                                  if (i.notes?.isNotEmpty ?? false)
                                    Text('“${i.notes}”', style: const TextStyle(fontSize: 14, color: AppTheme.muted)),
                                ],
                              ),
                            ),
                            Text(riel(i.lineTotal), style: const TextStyle(fontSize: 16)),
                          ],
                        ),
                      ),
                    if (o.notes?.isNotEmpty ?? false)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('“${o.notes}”', style: const TextStyle(fontSize: 15, color: AppTheme.muted)),
                      ),
                    const SizedBox(height: 10),
                    if (o.taxTotal > 0) AmountRow.price(tr('Tax'), o.taxTotal),
                    if (o.isDelivery)
                      o.deliveryFee == 0
                          ? AmountRow(tr('Delivery'), tr('Free'))
                          : AmountRow.price(tr('Delivery'), o.deliveryFee),
                    for (final d in o.discounts) AmountRow.price(d.title, -d.amount),
                    if (o.groupDiscount > 0) AmountRow.price(tr('Member discount'), -o.groupDiscount),
                    if (o.pointsDiscount > 0)
                      AmountRow.price(tr('{n} points used', {'n': o.pointsUsed}), -o.pointsDiscount),
                    AmountRow.price(tr('Total'), o.grandTotal, strong: true),
                    if (o.pointsEarned > 0) AmountRow(tr('Points earned'), '+${o.pointsEarned}'),
                    AmountRow(
                      tr('Payment'),
                      o.paymentStatus == 'paid'
                          ? tr('Paid')
                          : o.paymentStatus == 'refunded'
                              ? tr('Refunded')
                              : switch (o.paymentMethod) {
                                  'cod' => tr('Cash to the driver'),
                                  'pay_on_pickup' => tr('Pay at the counter'),
                                  _ => tr('Not paid yet'),
                                },
                    ),
                    AmountRow(tr('Order number'), o.orderNumber),
                    AmountRow(tr('Placed'), orderDate(o.createdAt)),
                    const SizedBox(height: 24),
                    if (!o.isActive) PrimaryButton(label: tr('Order again'), onPressed: () => reorder(context, ref, o)),
                    if (o.canCancel)
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: AppTheme.danger),
                        onPressed: _cancelling ? null : () => _cancel(o),
                        child: Text(tr('Cancel order')),
                      ),
                  ],
                ),
              ),
            ),
          ),
    );
  }

  String _detail(OnlineOrder o) {
    switch (o.status) {
      case 'rejected':
        return o.rejectionReason ?? tr('Please call the restaurant if you have a question.');
      case 'cancelled':
        return tr('This order was cancelled.');
      case 'delivered' || 'completed':
        return tr('Enjoy your meal!');
      case 'pending_payment':
        return tr('The restaurant starts once the payment arrives.');
      case 'pending_approval':
        return tr('We\'ll tell you as soon as they accept it.');
    }
    if (o.scheduledFor != null) return tr('Planned for {time}', {'time': orderDate(o.scheduledFor)});
    if (o.status == 'ready' || o.etaMinutes == null) return '';
    return tr('Takes about {n} min', {'n': o.etaMinutes!});
  }
}

class _Stars extends StatelessWidget {
  const _Stars({required this.value, this.onTap});
  final int value;
  final void Function(int stars)? onTap;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 1; i <= 5; i++)
            Semantics(
              button: onTap != null,
              selected: i <= value,
              label: tr('{n} of 5 stars', {'n': i}),
              child: InkResponse(
                radius: 24,
                onTap: onTap == null ? null : () => onTap!(i),
                child: SizedBox.square(
                  dimension: onTap == null ? 32 : 48,
                  child: Center(
                    child: AppIcon(Solar.star,
                        size: onTap == null ? 26 : 36,
                        color: i <= value ? const Color(0xFFF2A516) : const Color(0xFFC9D0CB)),
                  ),
                ),
              ),
            ),
        ],
      );
}

/// Asks for stars first; the comment appears once some are chosen.
class _RatePanel extends StatefulWidget {
  const _RatePanel({required this.onSend});
  final Future<void> Function(int stars, String comment) onSend;

  @override
  State<_RatePanel> createState() => _RatePanelState();
}

class _RatePanelState extends State<_RatePanel> {
  final _comment = TextEditingController();
  int _stars = 0;
  bool _sending = false;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    try {
      await widget.onSend(_stars, _comment.text.trim());
      if (mounted) showMessage(context, tr('Thank you for rating your order.'));
    } catch (e) {
      if (mounted) showMessage(context, '$e');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('How was your order?'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            _Stars(value: _stars, onTap: (n) => setState(() => _stars = n)),
            if (_stars > 0) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _comment,
                maxLength: 300,
                minLines: 1,
                maxLines: 4,
                decoration: InputDecoration(
                  hintText: tr('Tell the restaurant more (optional)'),
                  counterText: '',
                  fillColor: Colors.white,
                ),
              ),
              const SizedBox(height: 12),
              PrimaryButton(label: tr('Send rating'), busy: _sending, onPressed: _send),
            ],
          ],
        ),
      );
}
