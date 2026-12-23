import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import '../l10n/l10n.dart';
import '../models/order_models.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'orders_screen.dart';

/// KHQR code and ABA Mobile link; moves on by itself once the money arrives.
class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({super.key, required this.orderId, required this.store, this.session});
  final int orderId;
  final String store;
  final PaymentSession? session;

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  Timer? _poll;
  bool _simulating = false;

  late final _order = orderProvider((store: widget.store, id: widget.orderId));

  @override
  void initState() {
    super.initState();
    // Backup for when the live connection drops while the bank app is open.
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => ref.invalidate(_order));
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _done() {
    _poll?.cancel();
    ref.invalidate(customerOrdersProvider);
    context.pushReplacement('/orders/${widget.orderId}?store=${widget.store}');
  }

  Future<void> _simulate() async {
    setState(() => _simulating = true);
    try {
      await ref.read(apiClientProvider).simulateSandboxPayment(widget.store, widget.orderId);
      ref.invalidate(_order);
    } catch (e) {
      if (mounted) showMessage(context, '$e');
    } finally {
      if (mounted) setState(() => _simulating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(_order, (_, next) {
      final o = next.valueOrNull;
      if (o != null && !next.isLoading && (o.paymentStatus == 'paid' || o.isStopped)) _done();
    });
    final order = ref.watch(_order);
    final session = widget.session ?? order.valueOrNull?.paymentPayload;
    final link = Uri.tryParse(session?.abapayDeeplink ?? '');
    final expires = DateTime.tryParse(session?.expiresAt ?? '');
    final expired = expires != null && expires.isBefore(DateTime.now());

    return Scaffold(
      appBar: AppBar(title: Text(tr('Pay with KHQR'))),
      body: session == null
          ? order.hasError
              ? MessageView.error(order.error!, () => ref.invalidate(_order))
              : const Loading()
          : ContentWidth(
              max: 420,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                children: [
                  Text(money(session.amount),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    expired
                        ? tr('This code has expired. Please place the order again.')
                        : tr('Scan with ABA Mobile or any Cambodian bank app.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 16, height: 1.45, color: expired ? AppTheme.danger : AppTheme.muted),
                  ),
                  const SizedBox(height: 20),
                  if (session.qrString != null && !expired)
                    Center(
                      child: Panel(
                        padding: const EdgeInsets.all(20),
                        child: QrImageView(
                          data: session.qrString!,
                          size: 240,
                          padding: const EdgeInsets.all(12),
                          backgroundColor: Colors.white,
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),
                  if (link != null && link.hasScheme && !expired)
                    PrimaryButton(
                      label: tr('Open ABA Mobile'),
                      onPressed: () async {
                        var opened = false;
                        try {
                          opened = await launchUrl(link, mode: LaunchMode.externalApplication);
                        } catch (_) {
                          // ABA Mobile is not installed.
                        }
                        if (!opened && context.mounted) {
                          showMessage(context, tr('ABA Mobile is not on this phone. Scan the code instead.'));
                        }
                      },
                    ),
                  if (!expired) ...[
                    const SizedBox(height: 14),
                    Text(tr('This page moves on by itself when the payment arrives.'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 14.5, height: 1.4, color: AppTheme.muted)),
                  ],
                  if (session.canSimulateConfirm)
                    TextButton(
                      onPressed: _simulating ? null : _simulate,
                      child: const Text('Test mode: mark as paid'),
                    ),
                ],
              ),
            ),
    );
  }
}
