import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/print_service.dart';
import '../core/staff_api.dart';
import '../models/receipt.dart';
import '../state/cart.dart';
import '../state/pos_data.dart';
import 'common.dart';

/// Kitchen lines to print for a cart, like the web: with courses on, only
/// the first course prints now (later ones print when fired), with a
/// "COURSE n" banner.
({List<KotLine> lines, String? banner}) kitchenLinesFor(Cart cart) {
  final all = cart.lines.toList();
  if (all.isEmpty) return (lines: const [], banner: null);
  if (!cart.usesCourses) {
    return (lines: all.map(kotFromCart).toList(), banner: null);
  }
  final first = all.map((l) => l.course).reduce((a, b) => a < b ? a : b);
  final fired = all.where((l) => l.course == first).map(kotFromCart).toList();
  return (
    lines: fired,
    banner: fired.length < all.length ? 'COURSE $first' : null
  );
}

PrintService printService(BuildContext context) =>
    PrintService(context.read<StaffApi>(), context.read<PosData>());

/// Prints kitchen tickets in the background and says only if something
/// went wrong or is waiting for the print agent.
void printKitchenAndReport(BuildContext context,
    {required String? tokenNo,
    required String typeLabel,
    String? tableTitle,
    String? notes,
    required ({List<KotLine> lines, String? banner}) kot}) {
  if (kot.lines.isEmpty) return;
  final svc = printService(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  svc
      .printKitchen(
          tokenNo: tokenNo,
          typeLabel: typeLabel,
          tableTitle: tableTitle,
          banner: kot.banner,
          notes: notes,
          lines: kot.lines)
      .then((out) {
    if (out.printed.isEmpty && out.queued.isEmpty && out.failed.isEmpty) {
      return;
    }
    if (out.ok && out.queued.isEmpty) return;
    messenger?.showSnackBar(SnackBar(
      backgroundColor: out.ok ? const Color(0xFFB45309) : Colors.red.shade700,
      duration: const Duration(seconds: 6),
      content: Text(out.message('Kitchen ticket')),
    ));
  });
}

/// Prints a receipt or bill and shows the real result.
Future<bool> printReceiptAndReport(BuildContext context, ReceiptData r,
    {bool bill = false,
    bool cashSale = false,
    bool quietIfNoPrinter = false}) async {
  final data = context.read<PosData>();
  if (data.printers.isEmpty && quietIfNoPrinter) return false;
  final out = await printService(context)
      .printReceipt(r, bill: bill, cashSale: cashSale);
  if (context.mounted) {
    showMessage(context, out.message(bill ? 'Bill' : 'Receipt'),
        error: !out.ok);
  }
  return out.ok;
}
