import 'dart:convert';

import 'package:intl/intl.dart';

import '../models/receipt.dart';
import 'money.dart';

/// Builds a plain ESC/POS receipt (base64) for the restaurant's receipt
/// printer, sent through POST /pos/printers/:id/print (print agent or
/// network printer configured in Bong POS settings).
class ReceiptPrinter {
  static String escPosBase64(ReceiptData r, Money money, {int width = 32}) {
    final out = <int>[];
    void cmd(List<int> b) => out.addAll(b);
    void text(String s) => out.addAll(latin1.encode(_ascii(s)));
    void line([String s = '']) => text('$s\n');
    String lr(String l, String rr) {
      final space = width - l.length - rr.length;
      if (space >= 1) return l + ' ' * space + rr;
      return '${l.substring(0, (width - rr.length - 1).clamp(0, l.length))} $rr';
    }

    final rule = '-' * width;
    cmd([0x1B, 0x40]); // init
    cmd([0x1B, 0x61, 1]); // center
    cmd([0x1D, 0x21, 0x11]); // double size
    line(r.storeName);
    cmd([0x1D, 0x21, 0x00]);
    if (r.storeAddress?.isNotEmpty == true) line(r.storeAddress!);
    if (r.storePhone?.isNotEmpty == true) line(r.storePhone!);
    if (r.tokenNo != null) {
      line();
      cmd([0x1D, 0x21, 0x11]);
      line('Token #${r.tokenNo}');
      cmd([0x1D, 0x21, 0x00]);
    }
    cmd([0x1B, 0x61, 0]); // left
    line(rule);
    if (r.invoiceNo != null) line('Invoice: ${r.invoiceNo}');
    line('Date: ${DateFormat('dd/MM/yyyy HH:mm').format(r.date)}');
    line(
        'Type: ${r.diningLabel}${r.tableTitle != null ? ' - ${r.tableTitle}' : ''}');
    line('Cashier: ${r.cashier}');
    line(rule);
    for (final l in r.lines) {
      line(lr('${l.qty} x ${l.title}', money.format(l.amount)));
      if (l.detail != null && l.detail!.isNotEmpty) line('   ${l.detail}');
    }
    line(rule);
    line(lr('Subtotal', money.format(r.subtotal)));
    if (r.tax > 0) line(lr('Tax', money.format(r.tax)));
    if (r.serviceCharge > 0) {
      line(lr('Service charge', money.format(r.serviceCharge)));
    }
    if (r.discount > 0) line(lr('Discount', '-${money.format(r.discount)}'));
    cmd([0x1B, 0x45, 1]); // bold
    line(lr('TOTAL', money.format(r.total)));
    cmd([0x1B, 0x45, 0]);
    for (final p in r.payments) {
      line(lr(p.title, money.format(p.amount)));
    }
    if (r.changeDue > 0) line(lr('Change', money.format(r.changeDue)));
    if (r.changeDueKhr != null && r.changeDueKhr! > 0) {
      line(lr('Change (KHR)', NumberFormat('#,##0').format(r.changeDueKhr)));
    }
    line(rule);
    cmd([0x1B, 0x61, 1]);
    line('Thank you!');
    cmd([0x1B, 0x64, 4]); // feed
    cmd([0x1D, 0x56, 0x42, 0x00]); // cut
    return base64Encode(out);
  }

  /// Thermal printers in code page 437 can't draw ៛/€ etc.; keep it ASCII.
  static String _ascii(String s) => s
      .replaceAll('៛', 'KHR ')
      .replaceAll('€', 'EUR ')
      .replaceAll('£', 'GBP ')
      .replaceAll('฿', 'THB ')
      .replaceAll(RegExp(r'[^\x00-\x7F]'), '?');
}
