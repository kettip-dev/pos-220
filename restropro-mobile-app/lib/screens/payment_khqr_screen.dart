import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/order_models.dart';
import '../providers/app_providers.dart';

/// Displays ABA PayWay KHQR + ABA Mobile app deeplink and listens for real-time payment confirmation.
class PaymentKhqrScreen extends ConsumerStatefulWidget {
  final int orderId;
  final PaymentSession? initialSession;

  const PaymentKhqrScreen({super.key, required this.orderId, this.initialSession});

  @override
  ConsumerState<PaymentKhqrScreen> createState() => _PaymentKhqrScreenState();
}

class _PaymentKhqrScreenState extends ConsumerState<PaymentKhqrScreen> {
  PaymentSession? _session;
  Timer? _pollTimer;
  StreamSubscription? _socketSub;
  bool _simulating = false;

  @override
  void initState() {
    super.initState();
    _session = widget.initialSession;
    _subscribeUpdates();
  }

  void _subscribeUpdates() {
    final token = ref.read(authProvider).token;
    if (token != null) {
      ref.read(socketServiceProvider).connectAndJoin(token: token, onlineOrderId: widget.orderId);
    }

    _socketSub = ref.read(socketServiceProvider).statusUpdates.listen((evt) {
      if ((evt['onlineOrderId'] as num?)?.toInt() == widget.orderId && evt['paymentStatus'] == 'paid') {
        _goToTracker();
      }
    });

    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      try {
        final order = await ref.read(apiClientProvider).fetchOrderDetail(widget.orderId);
        if (_session == null && order.paymentPayload != null && mounted) {
          setState(() => _session = order.paymentPayload);
        }
        if (order.paymentStatus == 'paid') {
          _goToTracker();
        }
      } catch (_) {}
    });
  }

  void _goToTracker() {
    _pollTimer?.cancel();
    _socketSub?.cancel();
    if (mounted) {
      context.go('/orders/${widget.orderId}');
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _socketSub?.cancel();
    super.dispose();
  }

  Future<void> _openAbaMobile() async {
    final link = _session?.abapayDeeplink;
    if (link == null || link.isEmpty) return;
    final uri = Uri.tryParse(link);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _simulatePaid() async {
    setState(() => _simulating = true);
    try {
      await ref.read(apiClientProvider).simulateSandboxPayment(widget.orderId);
      _goToTracker();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    } finally {
      if (mounted) setState(() => _simulating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = _session;
    return Scaffold(
      appBar: AppBar(title: const Text('Pay with ABA KHQR', style: TextStyle(fontWeight: FontWeight.w800))),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Text(
                'Scan KHQR with ABA Mobile or any KHQR bank app',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              if (session != null)
                Text(
                  '\$${session.amount.toStringAsFixed(2)} ${session.currency}',
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 18)],
                ),
                child: session?.qrString != null
                    ? QrImageView(data: session!.qrString!, size: 230)
                    : const SizedBox(
                        width: 230,
                        height: 230,
                        child: Center(child: CircularProgressIndicator()),
                      ),
              ),
              const SizedBox(height: 16),
              if (session != null)
                Text('Ref: ${session.providerRef}', style: const TextStyle(color: Colors.grey, fontSize: 12)),
              const SizedBox(height: 24),
              if (session?.abapayDeeplink != null)
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: _openAbaMobile,
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('Open ABA Mobile App', style: TextStyle(fontWeight: FontWeight.w800)),
                    style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  ),
                ),
              if (session?.canSimulateConfirm == true) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: OutlinedButton(
                    onPressed: _simulating ? null : _simulatePaid,
                    style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                    child: _simulating
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Sandbox: Simulate KHQR Paid'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
