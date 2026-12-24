import 'package:flutter/material.dart';
import '../widgets/print_helpers.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../models/receipt.dart';
import '../widgets/common.dart';
import '../state/pos_data.dart';

class ReceiptScreen extends StatefulWidget {
  const ReceiptScreen({super.key, required this.receipt});
  final ReceiptData receipt;
  @override
  State<ReceiptScreen> createState() => _ReceiptScreenState();
}

class _ReceiptScreenState extends State<ReceiptScreen> {
  bool _printing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _print(auto: true));
  }

  Future<void> _print({bool auto = false}) async {
    setState(() => _printing = true);
    final cash = widget.receipt.payments
        .any((p) => p.title.toLowerCase().contains('cash'));
    await printReceiptAndReport(context, widget.receipt,
        cashSale: cash, quietIfNoPrinter: auto);
    if (mounted) setState(() => _printing = false);
  }

  bool _sharing = false;

  int? get _invoiceId => int.tryParse(
      RegExp(r'\d+').stringMatch(widget.receipt.invoiceNo ?? '') ?? '');

  /// Sends the customer a link to their receipt (Telegram, SMS, ...),
  /// using the server's public receipt page (/r/<token>).
  Future<void> _send() async {
    final id = _invoiceId;
    if (id == null) return;
    setState(() => _sharing = true);
    try {
      final api = context.read<StaffApi>().api;
      final r = await api.get('/invoices/$id/public-link');
      final path = r is Map ? '${r['path'] ?? ''}' : '';
      if (path.isEmpty)
        throw ApiException(tr('Could not make a receipt link.'));
      final m = context.read<PosData>().money;
      final rc = widget.receipt;
      await SharePlus.instance.share(ShareParams(
        subject: '${rc.storeName} ${tr('receipt')}',
        text: '${rc.storeName}\n'
            '${tr('Receipt')} #${rc.tokenNo ?? id} · ${m.format(rc.total)}\n'
            '${api.baseUrl}$path',
      ));
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.receipt;
    final m = context.read<PosData>().money;
    const mono = TextStyle(fontFamily: 'monospace', fontSize: 13);
    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar:
            AppBar(title: Text(tr('Paid')), automaticallyImplyLeading: false),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Center(
            child: Column(children: [
              const CircleAvatar(
                  radius: 32,
                  backgroundColor: Color(0xFFDCFCE7),
                  child: AppIcon(Icons.check, color: Colors.green, size: 36)),
              const SizedBox(height: 8),
              Text(tr('Payment complete'),
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
              if (r.changeDue > 0 || (r.changeDueKhr ?? 0) > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      '${tr('Give change')}: ${m.change(r.changeDue, r.changeDueKhr ?? 0)}',
                      style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: Colors.green)),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: DefaultTextStyle.merge(
                    style: mono,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(r.storeName,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontSize: 18, fontWeight: FontWeight.w800)),
                          if (r.storeAddress?.isNotEmpty == true)
                            Text(r.storeAddress!, textAlign: TextAlign.center),
                          if (r.storePhone?.isNotEmpty == true)
                            Text(r.storePhone!, textAlign: TextAlign.center),
                          if (r.tokenNo != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text('Token #${r.tokenNo}',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w800)),
                            ),
                          const Divider(),
                          if (r.invoiceNo != null)
                            Text('Invoice: ${r.invoiceNo}'),
                          Text(
                              'Date: ${DateFormat('dd/MM/yyyy HH:mm').format(r.date)}'),
                          Text(
                              'Type: ${r.diningLabel}${r.tableTitle != null ? ' · ${r.tableTitle}' : ''}'),
                          Text('Cashier: ${r.cashier}'),
                          const Divider(),
                          for (final l in r.lines) ...[
                            _lr('${l.qty} × ${l.title}', m.format(l.amount)),
                            if (l.detail?.isNotEmpty == true)
                              Text('   ${l.detail}',
                                  style:
                                      TextStyle(color: Colors.grey.shade600)),
                          ],
                          const Divider(),
                          _lr('Subtotal', m.format(r.subtotal)),
                          if (r.tax > 0) _lr('Tax', m.format(r.tax)),
                          if (r.serviceCharge > 0)
                            _lr('Service charge', m.format(r.serviceCharge)),
                          if (r.discount > 0)
                            _lr(tr('Discount'), '-${m.format(r.discount)}'),
                          _lr('TOTAL', m.format(r.total), bold: true),
                          for (final p in r.payments)
                            _lr(p.title, m.format(p.amount)),
                          if (r.changeDue > 0)
                            _lr('Change', m.format(r.changeDue)),
                          if ((r.changeDueKhr ?? 0) > 0)
                            _lr('Change (KHR)', m.khr(r.changeDueKhr!)),
                          const Divider(),
                          Text(tr('Thank you!'), textAlign: TextAlign.center),
                        ]),
                  ),
                ),
              ),
            ),
          ),
        ]),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  style:
                      OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
                  onPressed: _printing ? null : () => _print(),
                  icon: _printing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const AppIcon(Icons.print_outlined),
                  label: Text(tr('Print')),
                ),
              ),
              if (_invoiceId != null) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 52)),
                    onPressed: _sharing ? null : _send,
                    icon: _sharing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const AppIcon(Icons.send),
                    label: Text(tr('Send')),
                  ),
                ),
              ],
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr('Done'))),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _lr(String l, String r, {bool bold = false}) => Row(children: [
        Expanded(
            child: Text(l,
                style: bold
                    ? const TextStyle(fontWeight: FontWeight.w800)
                    : null)),
        Text(r,
            style: bold ? const TextStyle(fontWeight: FontWeight.w800) : null),
      ]);
}
