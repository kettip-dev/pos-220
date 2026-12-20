import 'package:uuid/uuid.dart';

import '../models/cart.dart';
import '../models/live_table.dart';
import '../models/orders.dart';
import '../state/cart.dart';
import 'api.dart';
import 'money.dart';

/// One tender line, as POSPaymentDrawer sends it in `payments`.
class PaymentLine {
  PaymentLine({required this.paymentTypeId, required this.title, required this.amount, this.reference, this.tenderedUsd, this.tenderedKhr, this.changeUsd, this.changeKhr});
  final int paymentTypeId;
  final String title;
  final double amount;
  final String? reference;
  final double? tenderedUsd;
  final double? tenderedKhr;
  final double? changeUsd;
  final double? changeKhr;

  Map<String, dynamic> toJson() => {
        'paymentTypeId': paymentTypeId,
        'amount': round2(amount),
        if (reference != null && reference!.isNotEmpty) 'reference': reference,
        if (tenderedUsd != null || tenderedKhr != null)
          'tender': {
            'tenderedUSD': tenderedUsd ?? 0,
            'tenderedKHR': tenderedKhr ?? 0,
            'changeUSD': changeUsd ?? 0,
            'changeKHR': changeKhr ?? 0,
          },
      };
}

class OrderResult {
  OrderResult({required this.tokenNo, this.orderId, this.invoiceId, this.message});
  final String tokenNo;
  final int? orderId;
  final dynamic invoiceId;
  final String? message;
}

class PaymentSummary {
  PaymentSummary({required this.subtotal, required this.tax, required this.serviceCharge, required this.total, required this.orders});
  final double subtotal;
  final double tax;
  final double serviceCharge;
  final double total;
  final List<KitchenOrder> orders;
}

/// Every backend call the staff app makes, in one place.
class StaffApi {
  StaffApi(this.api);
  final Api api;
  static const _uuid = Uuid();

  Map<String, dynamic> _orderBody(Cart cart) => {
        'clientOrderId': _uuid.v4(),
        'cart': cart.lines.map((l) => l.toJson()).toList(),
        'deliveryType': cart.dining.name,
        'customerType': 'WALKIN',
        'customerId': null,
        'tableId': cart.table?.id,
        'selectedQrOrderItem': null,
        if (cart.guests > 0) 'guestCount': cart.guests,
      };

  /// Waiter / cashier "Send to kitchen": order now, pay later.
  Future<OrderResult> sendToKitchen(Cart cart) async {
    final r = await api.post('/pos/create-order', _orderBody(cart));
    return OrderResult(tokenNo: '${r['tokenNo']}', orderId: toInt(r['orderId']), message: r['message']?.toString());
  }

  /// Cashier "Pay now": order and invoice in one go.
  Future<OrderResult> payNewOrder(Cart cart, Totals t, List<PaymentLine> payments) async {
    final r = await api.post('/pos/create-order-and-invoice', {
      ..._orderBody(cart),
      'netTotal': t.subtotal,
      'taxTotal': t.tax,
      'serviceChargeTotal': t.serviceCharge,
      'total': t.total,
      'selectedPaymentType': payments.last.paymentTypeId,
      'discountType': 'fixed',
      'discountValue': t.discount,
      'discountTotal': t.discount,
      'payments': payments.map((p) => p.toJson()).toList(),
    });
    return OrderResult(tokenNo: '${r['tokenNo']}', orderId: toInt(r['orderId']), invoiceId: r['invoiceId'], message: r['message']?.toString());
  }

  Future<List<OrderGroup>> activeOrders() async {
    final r = await api.get('/orders');
    return ((r as List?) ?? []).map((e) => OrderGroup.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  Future<PaymentSummary> paymentSummary(List<int> orderIds) async {
    final r = await api.post('/orders/complete-order-payment-summary', {'orderIds': orderIds});
    return PaymentSummary(
      subtotal: round2(toDouble(r['subtotal'])),
      tax: round2(toDouble(r['taxTotal'])),
      serviceCharge: round2(toDouble(r['serviceChargeTotal'])),
      total: round2(toDouble(r['total'])),
      orders: ((r['orders'] as List?) ?? []).map((e) => KitchenOrder.fromJson(Map<String, dynamic>.from(e))).toList(),
    );
  }

  /// Settle open orders (e.g. a table's bill).
  Future<dynamic> payOrders(List<int> orderIds, PaymentSummary s, double discount, List<PaymentLine> payments) async {
    final total = round2((s.total - discount).clamp(0, double.infinity).toDouble());
    final r = await api.post('/orders/complete-and-pay-order', {
      'orderIds': orderIds,
      'subTotal': s.subtotal,
      'taxTotal': s.tax,
      'serviceChargeTotal': s.serviceCharge,
      'total': total,
      'selectedPaymentType': payments.last.paymentTypeId,
      'discountType': 'fixed',
      'discountValue': discount,
      'discountTotal': discount,
      'payments': payments.map((p) => p.toJson()).toList(),
    });
    return r['invoiceNo'] ?? r['invoiceId'];
  }

  Future<void> cancelOrders(List<int> orderIds) => api.post('/orders/cancel', {'orderIds': orderIds});

  // ── Tables (same data as the web Tables page) ──
  /// Live tables. Uses /settings/store-tables/live-status (POS scope) and adds
  /// waiter counts from /waiter/floor; falls back to /waiter/floor alone.
  Future<List<LiveTable>> liveTables() async {
    List<dynamic>? floorRows;
    try {
      floorRows = (await api.get('/waiter/floor')) as List?;
    } on ApiException catch (_) {}
    try {
      final r = await api.get('/settings/store-tables/live-status');
      final rows = r is Map ? (r['tables'] as List? ?? []) : (r as List? ?? []);
      final tables = rows.map((e) => LiveTable.fromJson(Map<String, dynamic>.from(e))).toList();
      final byId = {for (final t in tables) t.id: t};
      for (final f in floorRows ?? const []) {
        final m = Map<String, dynamic>.from(f);
        byId[toInt(m['id'])]?.applyFloor(m);
      }
      return tables;
    } on ApiException catch (e) {
      if (floorRows == null || (e.statusCode != 403 && e.statusCode != 404)) rethrow;
      return floorRows.map((e) => LiveTable.fromFloor(Map<String, dynamic>.from(e))).toList();
    }
  }

  Future<void> moveTable(int fromTableId, int toTableId) =>
      api.post('/orders/transfer-table', {'sourceTableId': fromTableId, 'destinationTableId': toTableId});

  Future<void> mergeTables(int fromTableId, int intoTableId, String floor) =>
      api.post('/orders/merge-tables', {'sourceTableId': fromTableId, 'destinationTableId': intoTableId, 'floor': floor});

  Future<void> unlinkTables(int a, int b, String floor) =>
      api.post('/orders/unlink-tables', {'tableAId': a, 'tableBId': b, 'floor': floor});

  /// items: order_item id → quantity to move.
  Future<void> moveItems(int fromOrderId, int toTableId, Map<int, int> items) => api.post('/orders/move-items', {
        'sourceOrderId': fromOrderId,
        'destinationTableId': toTableId,
        'items': [for (final e in items.entries) {'id': e.key, 'quantity': e.value}],
      });

  /// Moves the chosen items to a new check on the same table. Returns its token.
  Future<String?> splitCheck(int orderId, Map<int, int> items) async {
    final r = await api.post('/orders/split-check', {
      'sourceOrderId': orderId,
      'items': [for (final e in items.entries) {'id': e.key, 'quantity': e.value}],
    });
    final d = r is Map ? r['data'] : null;
    return d is Map ? d['splitTokenNo']?.toString() : null;
  }

  // ── Waiter ──────────────────────────────────────────────
  Future<List<FloorTable>> floor() async {
    final r = await api.get('/waiter/floor');
    return ((r as List?) ?? []).map((e) => FloorTable.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  Future<List<KitchenOrder>> pickupQueue() async {
    final r = await api.get('/waiter/queue');
    return ((r as List?) ?? []).map((e) => KitchenOrder.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  Future<void> serveItem(int orderItemId) => api.post('/waiter/items/$orderItemId/serve');
  Future<void> serveAllReady(int orderId) => api.post('/waiter/order/$orderId/serve-all');

  Future<List<ServiceRequest>> requests() async {
    final r = await api.get('/waiter/requests');
    return ((r as List?) ?? []).map((e) => ServiceRequest.fromJson(Map<String, dynamic>.from(e))).toList();
  }

  Future<void> ackRequest(int id) => api.post('/waiter/requests/$id/ack');
  Future<void> resolveRequest(int id) => api.post('/waiter/requests/$id/resolve');

  // ── Printing through the restaurant's print agent / network printer ──
  Future<void> printRaw(int printerId, String base64Data, String reference) =>
      api.post('/pos/printers/$printerId/print', {
        'base64Data': base64Data,
        'jobType': 'receipt',
        'reference': reference,
        'idempotencyKey': _uuid.v4(),
      });
}
