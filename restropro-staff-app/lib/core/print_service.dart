import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../models/cart.dart';
import '../models/orders.dart';
import '../models/receipt.dart';
import '../state/pos_data.dart';
import 'api.dart';
import 'money.dart';
import 'staff_api.dart';
import 'ticket_printer.dart';

/// One item on a kitchen ticket.
class KotLine {
  KotLine(
      {required this.qty,
      required this.title,
      this.variant,
      this.addons = const [],
      this.notes,
      this.course,
      this.seat,
      this.stationId});
  final int qty;
  final String title;
  final String? variant;
  final List<String> addons;
  final String? notes;
  final int? course;
  final int? seat;
  final int? stationId;
}

KotLine kotFromCart(CartLine l) => KotLine(
    qty: l.quantity,
    title: l.item.title,
    variant: l.variant?.title,
    addons: l.addons.map((a) => a.title).toList(),
    notes: l.notes,
    course: l.course,
    seat: l.seat,
    stationId: toInt(l.item.raw['kitchen_station_id']) > 0
        ? toInt(l.item.raw['kitchen_station_id'])
        : (toInt(l.item.raw['category_kitchen_station_id']) > 0
            ? toInt(l.item.raw['category_kitchen_station_id'])
            : null));

KotLine kotFromOrder(OrderLine l, [int? qty]) => KotLine(
    qty: qty ?? l.quantity,
    title: l.title,
    variant: l.variant,
    addons: l.addons,
    notes: l.notes,
    course: l.course,
    seat: l.seat,
    stationId: l.stationId);

/// Outcome of a print, for one short message to staff.
class PrintOutcome {
  final printed = <String>[];
  final queued = <String>[];
  final failed = <String>[];
  bool get ok => failed.isEmpty;

  String message(String what) {
    if (failed.isNotEmpty) return '$what did not print: ${failed.join('; ')}';
    if (queued.isNotEmpty) {
      return '$what queued for ${queued.join(', ')}. It prints when the print agent is back online.';
    }
    return '$what sent to ${printed.join(', ')}';
  }
}

/// Prints receipts and kitchen tickets like the web POS: each ticket is drawn
/// as an image (Khmer prints correctly), sent through
/// POST /pos/printers/:id/print, and followed by a separate cut job when the
/// printer has auto cut on.
class PrintService {
  PrintService(this.api, this.data);
  final StaffApi api;
  final PosData data;
  static const _uuid = Uuid();

  int _paper(Map<String, dynamic> p) =>
      (p['paper_size']?.toString() ?? '80').contains('58') ? 58 : 80;

  /// Sends one ticket and, when the printer cuts, a cut job after it.
  Future<void> _send(Map<String, dynamic> printer, Ticket t,
      {required String jobType,
      required String reference,
      required String batch,
      required PrintOutcome out,
      bool drawer = false}) async {
    final name = (printer['name'] ?? 'printer').toString();
    final autoCut = toInt(printer['auto_cut'] ?? 1) != 0;
    try {
      final bytes = await t.escPos(
          paperMm: _paper(printer), cut: false, feed: !autoCut, drawer: drawer);
      final id = toInt(printer['id']);
      final r = await api.printJob(id, base64Encode(bytes),
          jobType: jobType,
          reference: reference,
          idempotencyKey: '$jobType:$batch:$id');
      final status = r['status']?.toString() ?? 'printed';
      debugPrint(
          '[print] $jobType "$reference" -> $name: $status ${r['message'] ?? ''}');
      if (autoCut && r['duplicate'] != true) {
        try {
          await api.printJob(id, base64Encode(Ticket.cutJob),
              jobType: 'raw',
              reference: 'Cut: $reference',
              idempotencyKey: 'cut:$jobType:$batch:$id');
        } catch (_) {}
      }
      (status == 'queued' || status == 'sending' ? out.queued : out.printed)
          .add(name);
    } on ApiException catch (e) {
      debugPrint('[print] $jobType "$reference" -> $name FAILED: ${e.message}');
      out.failed.add('$name: ${e.message}');
    } catch (e, st) {
      debugPrint('[print] $jobType "$reference" -> $name ERROR: $e\n$st');
      out.failed.add('$name: $e');
    }
  }

  // ── Receipt ─────────────────────────────────────────────────

  Ticket receiptTicket(ReceiptData r, {String? title}) {
    final m = data.money;
    final s = data.printSettings;
    final t = Ticket();
    if (title != null) t.banner(title, size: 26);
    t.center(r.storeName, size: 30, bold: true);
    final header = (s['header'] ?? '').toString().trim();
    if (toInt(s['show_store_details'] ?? 1) != 0) {
      if (r.storeAddress?.isNotEmpty == true)
        t.center(r.storeAddress!, size: 19);
      if (r.storePhone?.isNotEmpty == true) t.center(r.storePhone!, size: 19);
    }
    if (header.isNotEmpty) t.center(header, size: 19);
    if (r.tokenNo != null && r.tokenNo!.isNotEmpty) {
      t.gap(6);
      t.center('Token #${r.tokenNo}', size: 34, bold: true);
    }
    t.rule();
    if (r.invoiceNo != null) t.lr('Invoice', '${r.invoiceNo}', size: 20);
    t.lr('Date', DateFormat('dd/MM/yyyy HH:mm').format(r.date), size: 20);
    t.lr('Type',
        '${r.diningLabel}${r.tableTitle != null ? ' · ${r.tableTitle}' : ''}',
        size: 20);
    if (r.cashier.isNotEmpty) t.lr('Cashier', r.cashier, size: 20);
    t.rule();
    for (final l in r.lines) {
      t.lr('${l.qty} × ${l.title}', m.format(l.amount), size: 22, bold: true);
      if (l.detail != null && l.detail!.isNotEmpty)
        t.left('   ${l.detail}', size: 19);
    }
    t.rule();
    t.lr('Total items', '${r.lines.fold(0, (n, l) => n + l.qty)}', bold: true);
    t.lr('Subtotal', m.format(r.subtotal));
    if (r.tax > 0) t.lr('Tax', m.format(r.tax));
    if (r.serviceCharge > 0) t.lr('Service charge', m.format(r.serviceCharge));
    if (r.discount > 0) t.lr('Discount', '-${m.format(r.discount)}');
    t.thick();
    t.lr('TOTAL', m.format(r.total), size: 30, bold: true);
    if (data.currency == '\$' && data.usdToKhr > 0) {
      t.lr('',
          '≈ ៛${NumberFormat('#,##0').format((r.total * data.usdToKhr / 100).round() * 100)}',
          size: 20);
    }
    if (r.payments.isNotEmpty) t.rule();
    for (final p in r.payments) {
      t.lr(p.title, m.format(p.amount));
    }
    if (r.changeDue > 0) t.lr('Change', m.format(r.changeDue), bold: true);
    if (r.changeDueKhr != null && r.changeDueKhr! > 0) {
      t.lr('Change (KHR)', '៛${NumberFormat('#,##0').format(r.changeDueKhr)}',
          bold: true);
    }
    t.rule();
    final footer = (s['footer'] ?? '').toString().trim();
    t.center(footer.isNotEmpty ? footer : 'Thank you!', size: 22, bold: true);
    return t;
  }

  /// Prints a receipt (or a pre-payment bill) on the receipt printer.
  Future<PrintOutcome> printReceipt(ReceiptData r,
      {bool bill = false, bool cashSale = false}) async {
    final out = PrintOutcome();
    final printer = data.defaultPrinter;
    if (printer == null) {
      out.failed.add('No printer is set up in POS AllKh → Settings → Printers');
      return out;
    }
    final drawer = cashSale &&
        !bill &&
        toInt(data.printSettings['cash_drawer_kick'] ?? 1) != 0;
    await _send(printer, receiptTicket(r, title: bill ? 'BILL' : null),
        jobType: 'receipt',
        reference:
            '${bill ? 'Bill' : 'Receipt'} #${r.tokenNo ?? r.invoiceNo ?? ''}',
        batch: _uuid.v4(),
        out: out,
        drawer: drawer);
    return out;
  }

  // ── Kitchen tickets ─────────────────────────────────────────

  Ticket kotTicket(
      {required String station,
      required String? tokenNo,
      required String typeLabel,
      String? tableTitle,
      String? banner,
      String? notes,
      required List<KotLine> lines}) {
    final t = Ticket();
    t.center('*** ${station.toUpperCase()} ***', size: 26, bold: true);
    if (banner != null) t.banner(banner);
    t.thick();
    if (tokenNo != null && tokenNo.isNotEmpty) {
      t.center('#$tokenNo', size: 56, bold: true);
    }
    t.center(
        [typeLabel, if (tableTitle != null && tableTitle.isNotEmpty) tableTitle]
            .join(' · '),
        size: 26,
        bold: true);
    t.center(DateFormat('dd/MM/yyyy HH:mm').format(DateTime.now()), size: 19);
    t.thick();
    for (final l in lines) {
      final tags = [
        if (l.seat != null) 'S${l.seat}',
        if (l.course != null && l.course! > 1) 'C${l.course}',
      ].join(' ');
      t.left('${l.qty} × ${l.title}${tags.isEmpty ? '' : '  [$tags]'}',
          size: 28, bold: true);
      if (l.variant != null && l.variant!.isNotEmpty) {
        t.left('   ${l.variant}', size: 22);
      }
      for (final a in l.addons) {
        t.left('   + $a', size: 22);
      }
      if (l.notes != null && l.notes!.isNotEmpty) {
        t.left('   ** ${l.notes}', size: 22, bold: true);
      }
      t.gap(4);
    }
    t.rule();
    t.lr('Total items', '${lines.fold(0, (n, l) => n + l.qty)}', bold: true);
    if (notes != null && notes.isNotEmpty) {
      t.rule();
      t.left('Order note: $notes', size: 22, bold: true);
    }
    t.center('*** END OF TICKET ***', size: 18, bold: true);
    return t;
  }

  /// One ticket per kitchen station, each on that station's printer.
  Future<PrintOutcome> printKitchen(
      {required String? tokenNo,
      required String typeLabel,
      String? tableTitle,
      String? banner,
      String? notes,
      required List<KotLine> lines}) async {
    final out = PrintOutcome();
    if (!data.kitchenEnabled || lines.isEmpty) return out;
    if (data.printers.isEmpty) {
      out.failed.add('No printer is set up in POS AllKh → Settings → Printers');
      return out;
    }
    final groups = <int, List<KotLine>>{};
    for (final l in lines) {
      groups.putIfAbsent(l.stationId ?? 0, () => []).add(l);
    }
    final batch = _uuid.v4();
    for (final e in groups.entries) {
      final printer = data.kitchenPrinter(e.key);
      if (printer == null) continue;
      final station = data.stationName(e.key);
      await _send(
          printer,
          kotTicket(
              station: station,
              tokenNo: tokenNo,
              typeLabel: typeLabel,
              tableTitle: tableTitle,
              banner: banner,
              notes: notes,
              lines: e.value),
          jobType: 'kot',
          reference: '$station #${tokenNo ?? ''}',
          batch: '$batch:${e.key}',
          out: out);
    }
    return out;
  }

  /// Test bytes for the unit test.
  static Future<Uint8List> sample() => (Ticket()
        ..center('TEST', size: 30, bold: true)
        ..lr('1 × Item', '\$1.00'))
      .escPos();
}
