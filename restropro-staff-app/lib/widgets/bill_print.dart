import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/receipt_printer.dart';
import '../core/staff_api.dart';
import '../models/receipt.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import 'common.dart';

/// Print a bill (pre-payment check) for open orders on the default printer.
Future<void> printBill(
    BuildContext context, List<int> ids, String label) async {
  final data = context.read<PosData>();
  final api = context.read<StaffApi>();
  final session = context.read<Session>();
  final printer = data.defaultPrinter;
  if (printer == null) {
    return showMessage(context,
        tr('No receipt printer is set up. Add one in Bong POS → Settings → Printers.'),
        error: true);
  }
  if (ids.isEmpty) return showMessage(context, tr('Nothing unpaid to print'));
  try {
    final s = await api.paymentSummary(ids);
    final bill = ReceiptData(
      storeName: data.storeName,
      storeAddress: data.storeAddress,
      storePhone: data.storePhone,
      tokenNo: s.orders.map((o) => o.tokenNo).join(', '),
      tableTitle: label,
      diningLabel: 'BILL - Dine-in',
      cashier: session.name?.isNotEmpty == true
          ? session.name!
          : (session.username ?? ''),
      date: DateTime.now(),
      lines: [
        for (final o in s.orders)
          for (final l in o.items.where((l) => l.status != 'cancelled'))
            ReceiptLine(
                qty: l.quantity,
                title: l.title,
                detail: l.variant,
                amount: l.price * l.quantity),
      ],
      subtotal: s.subtotal,
      tax: s.tax,
      serviceCharge: s.serviceCharge,
      discount: 0,
      total: s.total,
      payments: const [],
      changeDue: 0,
    );
    final wide = (printer['paper_size']?.toString() ?? '').contains('80');
    await api.printRaw(
        toInt(printer['id']),
        ReceiptPrinter.escPosBase64(bill, data.money, width: wide ? 48 : 32),
        'bill-${ids.join('-')}');
    if (context.mounted) {
      showMessage(context, 'Bill sent to ${printer['name'] ?? 'printer'}');
    }
  } on ApiException catch (e) {
    if (context.mounted) showMessage(context, e.message, error: true);
  }
}
