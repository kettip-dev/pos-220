import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../models/cart_models.dart';
import '../models/store_models.dart';
import '../providers/app_providers.dart';
import 'otp_login_sheet.dart';

class CheckoutScreen extends ConsumerStatefulWidget {
  const CheckoutScreen({super.key});

  @override
  ConsumerState<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {
  String _scheduleType = 'asap'; // asap | scheduled
  ScheduledSlot? _selectedSlot;
  String _paymentMethod = 'cod'; // cod | aba_payway
  final _notesCtrl = TextEditingController();

  OrderQuote? _quote;
  bool _loadingQuote = false;
  String? _quoteError;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ordering = ref.read(storeInitProvider).valueOrNull?.ordering;
      if (ordering != null) {
        setState(() {
          if (!ordering.canOrderAsap && ordering.scheduledSlots.isNotEmpty) {
            _scheduleType = 'scheduled';
            _selectedSlot = ordering.scheduledSlots.first;
          }
          if (!ordering.codEnabled && ordering.onlinePaymentEnabled) {
            _paymentMethod = ordering.paymentProvider;
          }
        });
      }
      _refreshQuote();
    });
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshQuote() async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;
    if (cart.fulfillmentType == 'delivery' && cart.deliveryAddress == null) {
      setState(() {
        _quote = null;
        _quoteError = 'Please pin your delivery address on the map.';
      });
      return;
    }

    setState(() {
      _loadingQuote = true;
      _quoteError = null;
    });

    try {
      final quote = await ref.read(apiClientProvider).fetchQuote(
            items: cart.items,
            fulfillmentType: cart.fulfillmentType,
            deliveryAddress: cart.deliveryAddress,
          );
      if (mounted) {
        setState(() {
          _quote = quote;
          _quoteError = quote.deliverable ? null : (quote.deliveryError ?? 'Address outside delivery area');
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _quoteError = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _loadingQuote = false);
    }
  }

  Future<void> _placeOrder() async {
    final cart = ref.read(cartProvider);
    if (cart.isEmpty) return;

    // Require Phone + OTP verification before creating the order
    if (!ref.read(authProvider).isLoggedIn) {
      final verified = await showOtpLoginSheet(context);
      if (verified != true || !mounted) return;
    }

    if (cart.fulfillmentType == 'delivery' && cart.deliveryAddress == null) {
      await context.push('/address-picker');
      await _refreshQuote();
      return;
    }

    if (_scheduleType == 'scheduled' && _selectedSlot == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a pickup or delivery time slot.')),
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      final res = await ref.read(apiClientProvider).createOrder(
            items: cart.items,
            fulfillmentType: cart.fulfillmentType,
            scheduleType: _scheduleType,
            scheduledForIso: _selectedSlot?.iso,
            deliveryAddress: cart.deliveryAddress,
            notes: _notesCtrl.text.trim(),
            paymentMethod: _paymentMethod,
          );

      ref.read(cartProvider.notifier).clearCart();
      ref.invalidate(customerOrdersProvider);

      if (!mounted) return;
      if (res.paymentSession != null) {
        context.go('/payment/${res.order.id}', extra: res.paymentSession);
      } else {
        context.go('/orders/${res.order.id}');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final storeData = ref.watch(storeInitProvider).valueOrNull;
    final ordering = storeData?.ordering;
    final store = storeData?.store;
    final cart = ref.watch(cartProvider);
    final primary = Theme.of(context).colorScheme.primary;

    if (cart.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Checkout')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.shopping_cart_outlined, size: 54, color: Colors.grey),
              const SizedBox(height: 12),
              const Text('Your cart is empty', style: TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => context.pop(), child: const Text('Back to Menu')),
            ],
          ),
        ),
      );
    }

    final khrRate = store?.exchangeRateUsdToKhr ?? 4100;
    final totalUsd = _quote?.grandTotal ?? cart.subtotal;
    final totalKhr = (totalUsd * khrRate).round();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          cart.fulfillmentType == 'delivery' ? 'Delivery Checkout' : 'Pickup Checkout',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
        children: [
          // Fulfillment + Address section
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
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        cart.fulfillmentType == 'delivery' ? 'Delivery Address' : 'Pickup Location',
                        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                      ),
                      if (cart.fulfillmentType == 'delivery')
                        TextButton(
                          onPressed: () async {
                            await context.push('/address-picker');
                            await _refreshQuote();
                          },
                          child: const Text('Change'),
                        ),
                    ],
                  ),
                  if (cart.fulfillmentType == 'delivery')
                    Text(
                      cart.deliveryAddress != null
                          ? '${cart.deliveryAddress!.label}: ${cart.deliveryAddress!.addressText}'
                          : 'No address pinned yet',
                      style: TextStyle(color: Colors.grey.shade700),
                    )
                  else
                    Text(
                      '${store?.name ?? "Restaurant"} • ${store?.address ?? ""}',
                      style: TextStyle(color: Colors.grey.shade700),
                    ),
                  if (_quote?.distanceKm != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Distance: ${_quote!.distanceKm!.toStringAsFixed(1)} km',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Timing: ASAP vs Scheduled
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
                  const Text('When do you want it?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Center(child: Text('ASAP (~${ordering?.prepTimeMinutes ?? 20}m)')),
                          selected: _scheduleType == 'asap',
                          onSelected: (ordering?.canOrderAsap ?? true)
                              ? (_) => setState(() => _scheduleType = 'asap')
                              : null,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(child: Text('Schedule Later')),
                          selected: _scheduleType == 'scheduled',
                          onSelected: (ordering?.scheduledSlots.isNotEmpty ?? false)
                              ? (_) => setState(() {
                                    _scheduleType = 'scheduled';
                                    _selectedSlot ??= ordering!.scheduledSlots.first;
                                  })
                              : null,
                        ),
                      ),
                    ],
                  ),
                  if (_scheduleType == 'scheduled' && (ordering?.scheduledSlots.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 10),
                    DropdownButtonFormField<ScheduledSlot>(
                      value: _selectedSlot,
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                      ),
                      items: ordering!.scheduledSlots
                          .map((s) => DropdownMenuItem(value: s, child: Text(s.label)))
                          .toList(),
                      onChanged: (v) => setState(() => _selectedSlot = v),
                    ),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Cart items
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
                  const Text('Order Summary', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 8),
                  ...cart.items.map(
                    (ci) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Row(
                        children: [
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.remove_circle_outline, size: 20),
                            onPressed: () {
                              ref.read(cartProvider.notifier).updateQuantity(ci.lineKey, -1);
                              _refreshQuote();
                            },
                          ),
                          Text('${ci.quantity}', style: const TextStyle(fontWeight: FontWeight.w800)),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.add_circle_outline, size: 20),
                            onPressed: () {
                              ref.read(cartProvider.notifier).updateQuantity(ci.lineKey, 1);
                              _refreshQuote();
                            },
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(ci.item.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                                if (ci.variant != null)
                                  Text(ci.variant!.title, style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                                if (ci.addons.isNotEmpty)
                                  Text(
                                    '+ ${ci.addons.map((a) => a.title).join(", ")}',
                                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                                  ),
                              ],
                            ),
                          ),
                          Text('\$${ci.lineTotal.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _notesCtrl,
                    decoration: InputDecoration(
                      hintText: 'Order note for kitchen or rider (optional)',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // Payment method selector
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: Colors.grey.shade200),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(14, 14, 14, 4),
                  child: Text('Payment Method', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                ),
                if (ordering?.codEnabled ?? true)
                  RadioListTile<String>(
                    value: 'cod',
                    groupValue: _paymentMethod,
                    title: Text(
                      cart.fulfillmentType == 'pickup' ? 'Pay on Pickup (Cash / QR at counter)' : 'Cash on Delivery (COD)',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    onChanged: (v) => setState(() => _paymentMethod = v!),
                  ),
                if (ordering?.onlinePaymentEnabled == true)
                  RadioListTile<String>(
                    value: ordering!.paymentProvider,
                    groupValue: _paymentMethod,
                    title: const Text('ABA PayWay / KHQR', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text('Instant KHQR scan or ABA Mobile app'),
                    onChanged: (v) => setState(() => _paymentMethod = v!),
                  ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          // Price breakdown
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: Colors.grey.shade200),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  _priceRow('Subtotal', '\$${(_quote?.subtotal ?? cart.subtotal).toStringAsFixed(2)}'),
                  if ((_quote?.taxTotal ?? 0) > 0)
                    _priceRow('Tax', '\$${_quote!.taxTotal.toStringAsFixed(2)}'),
                  if (cart.fulfillmentType == 'delivery')
                    _priceRow(
                      'Delivery Fee',
                      _quote == null
                          ? '...'
                          : (_quote!.deliveryFee == 0 ? 'FREE' : '\$${_quote!.deliveryFee.toStringAsFixed(2)}'),
                    ),
                  const Divider(height: 20),
                  _priceRow('Total (USD)', '\$${totalUsd.toStringAsFixed(2)}', bold: true, color: primary),
                  const SizedBox(height: 4),
                  _priceRow('Approx. KHR', '${totalKhr.toString()} ៛', subtle: true),
                  if (_quoteError != null) ...[
                    const SizedBox(height: 10),
                    Text(_quoteError!, style: const TextStyle(color: Colors.red, fontWeight: FontWeight.w600, fontSize: 13)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
      bottomSheet: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton(
              onPressed: (_submitting || _loadingQuote || _quoteError != null) ? null : _placeOrder,
              style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              child: _submitting
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(
                      _paymentMethod == 'cod'
                          ? 'Place Order • \$${totalUsd.toStringAsFixed(2)}'
                          : 'Proceed to ABA KHQR • \$${totalUsd.toStringAsFixed(2)}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _priceRow(String label, String value, {bool bold = false, bool subtle = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontWeight: bold ? FontWeight.w900 : FontWeight.w500,
                fontSize: bold ? 16 : (subtle ? 12.5 : 14),
                color: subtle ? Colors.grey.shade600 : null,
              ),
            ),
            Text(
              value,
              style: TextStyle(
                fontWeight: bold ? FontWeight.w900 : FontWeight.w700,
                fontSize: bold ? 16 : (subtle ? 12.5 : 14),
                color: color ?? (subtle ? Colors.grey.shade600 : null),
              ),
            ),
          ],
        ),
      );
}
