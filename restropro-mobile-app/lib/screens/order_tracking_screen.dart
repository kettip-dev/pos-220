import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/order_models.dart';
import '../providers/app_providers.dart';

class OrderListScreen extends ConsumerWidget {
  const OrderListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ordersAsync = ref.watch(customerOrdersProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My Orders', style: TextStyle(fontWeight: FontWeight.w800))),
      body: ordersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(e.toString())),
        data: (orders) {
          if (orders.isEmpty) {
            return const Center(child: Text('No orders placed yet.'));
          }
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(customerOrdersProvider),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: orders.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, idx) {
                final o = orders[idx];
                return Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(color: Colors.grey.shade200),
                  ),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    title: Text(o.orderNumber, style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(
                      '${o.fulfillmentType.toUpperCase()} • ${o.items.length} item(s) • ${_formatStatus(o.status)}',
                    ),
                    trailing: Text(
                      '\$${o.grandTotal.toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                    ),
                    onTap: () => context.push('/orders/${o.id}'),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class OrderTrackingScreen extends ConsumerStatefulWidget {
  final int orderId;

  const OrderTrackingScreen({super.key, required this.orderId});

  @override
  ConsumerState<OrderTrackingScreen> createState() => _OrderTrackingScreenState();
}

class _OrderTrackingScreenState extends ConsumerState<OrderTrackingScreen> {
  OnlineOrder? _order;
  bool _loading = true;
  String? _error;
  StreamSubscription? _socketSub;

  @override
  void initState() {
    super.initState();
    _load();
    _listenSocket();
  }

  Future<void> _load() async {
    try {
      final o = await ref.read(apiClientProvider).fetchOrderDetail(widget.orderId);
      if (mounted) setState(() => _order = o);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _listenSocket() {
    final token = ref.read(authProvider).token;
    if (token != null) {
      ref.read(socketServiceProvider).connectAndJoin(token: token, onlineOrderId: widget.orderId);
    }
    _socketSub = ref.read(socketServiceProvider).statusUpdates.listen((evt) {
      if ((evt['onlineOrderId'] as num?)?.toInt() == widget.orderId) {
        _load();
      }
    });
  }

  @override
  void dispose() {
    _socketSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;

    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_error != null || _order == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Order Status')),
        body: Center(child: Text(_error ?? 'Order not found')),
      );
    }

    final order = _order!;
    final isDelivery = order.fulfillmentType == 'delivery';
    final steps = isDelivery
        ? const [
            ('pending_approval', 'Order Received'),
            ('confirmed', 'Confirmed by Restaurant'),
            ('preparing', 'Preparing in Kitchen'),
            ('ready', 'Ready for Dispatch'),
            ('out_for_delivery', 'Out for Delivery'),
            ('delivered', 'Delivered'),
          ]
        : const [
            ('pending_approval', 'Order Received'),
            ('confirmed', 'Confirmed by Restaurant'),
            ('preparing', 'Preparing in Kitchen'),
            ('ready', 'Ready for Pickup'),
            ('completed', 'Picked Up'),
          ];

    final currentIndex = steps.indexWhere((s) => s.$1 == order.status);
    final isRejected = order.status == 'rejected' || order.status == 'cancelled';

    return Scaffold(
      appBar: AppBar(
        title: Text(order.orderNumber, style: const TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Hero status card
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isRejected ? Colors.red.shade50 : primary.withOpacity(0.1),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _formatStatus(order.status),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: isRejected ? Colors.red.shade800 : primary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (isRejected && order.rejectionReason != null)
                    Text('Reason: ${order.rejectionReason}', style: TextStyle(color: Colors.red.shade700))
                  else if (order.etaMinutes != null && !['delivered', 'completed'].contains(order.status))
                    Text(
                      'Estimated time: ~${order.etaMinutes} minutes',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  if (order.driverName != null && order.driverName!.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(Icons.delivery_dining_rounded, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Rider: ${order.driverName}${order.driverPhone != null ? " (${order.driverPhone})" : ""}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (order.driverPhone != null && order.driverPhone!.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.phone_rounded),
                            onPressed: () => launchUrl(Uri.parse('tel:${order.driverPhone}')),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Live Stepper Timeline
            if (!isRejected)
              ...List.generate(steps.length, (idx) {
                final done = currentIndex >= idx;
                final active = currentIndex == idx;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: done ? primary : Colors.grey.shade200,
                          ),
                          child: Icon(
                            done ? Icons.check_rounded : Icons.circle,
                            size: done ? 16 : 8,
                            color: done ? Colors.white : Colors.grey.shade400,
                          ),
                        ),
                        if (idx < steps.length - 1)
                          Container(
                            width: 2,
                            height: 28,
                            color: currentIndex > idx ? primary : Colors.grey.shade200,
                          ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        steps[idx].$2,
                        style: TextStyle(
                          fontWeight: active ? FontWeight.w900 : FontWeight.w600,
                          color: done ? Colors.black87 : Colors.grey,
                          fontSize: active ? 15 : 14,
                        ),
                      ),
                    ),
                  ],
                );
              }),

            const SizedBox(height: 20),

            // Order Items Summary
            Card(
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: Colors.grey.shade200),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Items', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    const SizedBox(height: 8),
                    ...order.items.map(
                      (it) => Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                '${it.quantity}× ${it.itemTitle}${it.variantTitle != null ? " (${it.variantTitle})" : ""}',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                            ),
                            Text('\$${it.lineTotal.toStringAsFixed(2)}',
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                    const Divider(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Total (${order.paymentStatus.toUpperCase()})',
                            style: const TextStyle(fontWeight: FontWeight.w900)),
                        Text('\$${order.grandTotal.toStringAsFixed(2)}',
                            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () => context.go('/'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: const Text('Back to Menu'),
            ),
          ],
        ),
      ),
    );
  }
}

String _formatStatus(String status) {
  switch (status) {
    case 'pending_payment':
      return 'Awaiting Payment';
    case 'pending_approval':
      return 'Waiting for Restaurant Confirmation';
    case 'confirmed':
      return 'Confirmed';
    case 'preparing':
      return 'Preparing Your Food';
    case 'ready':
      return 'Ready!';
    case 'out_for_delivery':
      return 'Out for Delivery';
    case 'delivered':
      return 'Delivered';
    case 'completed':
      return 'Completed';
    case 'rejected':
      return 'Declined by Restaurant';
    case 'cancelled':
      return 'Cancelled';
    default:
      return status;
  }
}
