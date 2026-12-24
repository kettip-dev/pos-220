import 'dart:ui' show Offset;
import 'package:uuid/uuid.dart';

import '../models/cart.dart';
import '../models/live_table.dart';
import '../models/pos_extras.dart';
import '../models/orders.dart';
import '../state/cart.dart';
import 'api.dart';
import 'offline_queue.dart';
import 'money.dart';

/// One tender line, as POSPaymentDrawer sends it in `payments`.
class PaymentLine {
  PaymentLine(
      {required this.paymentTypeId,
      required this.title,
      required this.amount,
      this.reference,
      this.tenderedUsd,
      this.tenderedKhr,
      this.changeUsd,
      this.changeKhr,
      this.giftCardCode});
  final String? giftCardCode;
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
        if (giftCardCode != null && giftCardCode!.isNotEmpty)
          'giftCardCode': giftCardCode,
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
  OrderResult(
      {required this.tokenNo,
      this.orderId,
      this.invoiceId,
      this.message,
      this.offline = false});

  /// Saved on the device because the server could not be reached; it is
  /// sent automatically when the connection returns.
  final bool offline;
  final String tokenNo;
  final int? orderId;
  final dynamic invoiceId;
  final String? message;
}

class PaymentSummary {
  PaymentSummary(
      {required this.subtotal,
      required this.tax,
      required this.serviceCharge,
      required this.total,
      required this.orders});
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

  /// Cart lines as the server reads them. With courses on, dine-in lines of
  /// later courses go to the kitchen held, to be fired later (web buildSendCart).
  List<Map<String, dynamic>> _sendCart(Cart cart) {
    final hold = cart.usesCourses && cart.holdLater && cart.lines.isNotEmpty;
    final first = hold
        ? cart.lines.map((l) => l.course).reduce((a, b) => a < b ? a : b)
        : 1;
    return [
      for (final l in cart.lines)
        {...l.toJson(), 'hold': hold && l.course > first}
    ];
  }

  Map<String, dynamic> _orderBody(Cart cart) => {
        'clientOrderId': cart.saleId,
        'cart': _sendCart(cart),
        'deliveryType': cart.dining.name,
        'customerType': cart.customer == null ? 'WALKIN' : 'CUSTOMER',
        'customerId': cart.customer == null
            ? null
            : {'phone': cart.customer!.phone, 'name': cart.customer!.name},
        'tableId': cart.table?.id,
        'selectedQrOrderItem': null,
        if (cart.guests > 0) 'guestCount': cart.guests,
        if (cart.room != null) ...{
          'pmsReservationId': cart.room!.reservationId,
          'pmsRoomNumber': cart.room!.roomNumber,
          'pmsGuestName': cart.room!.guestName,
          'roomServiceNote':
              cart.room!.note.trim().isEmpty ? null : cart.room!.note.trim(),
          'guestCount': cart.room!.guestCount,
        },
        if (cart.appliedPromotions.isNotEmpty) ...{
          'appliedPromotions': cart.appliedPromotions,
          'promotionDiscountTotal': cart.promoDiscount,
        },
      };

  String _offlineLabel(Cart cart) {
    final n = cart.lines.fold<int>(0, (a, l) => a + l.quantity);
    return [
      cart.table?.title ?? cart.dining.label,
      '$n items',
    ].join(' · ');
  }

  /// Same engine the web POS runs: which promotions apply to this ticket.
  Future<void> evaluatePromotions(Cart cart) async {
    final key = cart.promoKey;
    if (cart.lines.isEmpty) {
      cart.setPromotions([], 0, cart.eligiblePromotions);
      return;
    }
    final r = await api.post('/promotions/evaluate', {
      'cartItems': [
        for (final l in cart.lines)
          {
            'id': l.item.id,
            'title': l.item.title,
            'price': l.unitPrice,
            'quantity': l.quantity,
            'category_id': l.item.categoryId,
          }
      ],
      'diningOption': cart.dining.name,
      'enteredCode': cart.couponCode.isEmpty ? null : cart.couponCode,
    });
    if (cart.promoKey != key) return; // ticket changed meanwhile
    List<Map<String, dynamic>> maps(dynamic v) => ((v as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    cart.setPromotions(maps(r['appliedPromotions']),
        toDouble(r['totalPromotionDiscount']), maps(r['eligiblePromotions']));
  }

  /// Hotel rooms with a checked-in guest, for Room Service.
  Future<List<RoomInfo>> checkedInRooms() async {
    final r = await api.get('/pms/checked-in-rooms');
    return (((r is Map ? r['rooms'] : r) as List?) ?? [])
        .map((e) => RoomInfo.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  /// Ask the PMS about a room typed by hand. Null with a reason if empty.
  Future<(RoomInfo?, String?)> verifyRoom(String roomNumber) async {
    final r = Map<String, dynamic>.from(await api
        .get('/pms/verify-room', query: {'room_number': roomNumber.trim()}));
    if (r['valid'] == true) return (RoomInfo.fromJson(r), null);
    return (
      null,
      r['message']?.toString() ?? 'No checked-in guest in that room.'
    );
  }

  /// Send held lines of an order to the kitchen (one course, or all).
  Future<int> fireCourse(int orderId, {int? course}) async {
    final r = await api.post(
        '/pos/orders/$orderId/fire', {if (course != null) 'course': course});
    return ((r is Map ? r['fired'] : null) as List?)?.length ?? 0;
  }

  /// GET /pos/gift-cards/:code -> card with balance, status, transactions.
  Future<Map<String, dynamic>> lookupGiftCard(String code) async {
    final r =
        await api.get('/pos/gift-cards/${Uri.encodeComponent(code.trim())}');
    return Map<String, dynamic>.from(r as Map);
  }

  /// Sell a new gift card or top one up (needs an open register session).
  Future<Map<String, dynamic>> issueGiftCard(
      {String? code,
      required double amount,
      required int paymentTypeId,
      String? customerPhone}) async {
    final r = await api.post('/pos/gift-cards', {
      if (code != null && code.trim().isNotEmpty) 'code': code.trim(),
      'amount': amount,
      'paymentTypeId': paymentTypeId,
      if (customerPhone != null) 'customerPhone': customerPhone,
    });
    return Map<String, dynamic>.from((r as Map)['card'] as Map);
  }

  /// Waiter / cashier "Send to kitchen": order now, pay later.
  Future<OrderResult> sendToKitchen(Cart cart) async {
    final body = _orderBody(cart);
    final dynamic r;
    try {
      r = await api.post('/pos/create-order', body);
    } on ApiException catch (e) {
      if (!e.isTemporary) rethrow;
      await OfflineQueue.instance
          .add('/pos/create-order', body, _offlineLabel(cart));
      return OrderResult(tokenNo: '—', offline: true);
    }
    return OrderResult(
        tokenNo: '${r['tokenNo']}',
        orderId: toInt(r['orderId']),
        message: r['message']?.toString());
  }

  /// Cashier "Pay now": order and invoice in one go.
  Future<OrderResult> payNewOrder(
      Cart cart, Totals t, List<PaymentLine> payments,
      {int loyaltyPoints = 0, Map<String, dynamic>? payLater}) async {
    final body = {
      ..._orderBody(cart),
      'netTotal': t.subtotal,
      'taxTotal': t.tax,
      'serviceChargeTotal': t.serviceCharge,
      'total': t.total,
      'selectedPaymentType':
          payments.isEmpty ? null : payments.last.paymentTypeId,
      'discountType': cart.discountPercent ? 'percentage' : 'fixed',
      'discountValue': cart.discountPercent ? cart.discount : t.discount,
      'discountTotal': t.discount,
      'promotionDiscountTotal': t.promo,
      'loyaltyPointsRedeemed': loyaltyPoints,
      'payments': payments.map((p) => p.toJson()).toList(),
      if (payLater != null) 'payLater': payLater,
    };
    final dynamic r;
    try {
      r = await api.post('/pos/create-order-and-invoice', body);
    } on ApiException catch (e) {
      // Only plain sales are kept offline; gift cards, room charges, points
      // and pay-later need the server to check them first.
      final simple = payLater == null &&
          cart.room == null &&
          loyaltyPoints == 0 &&
          payments.every((p) => p.giftCardCode == null);
      if (!e.isTemporary || !simple) rethrow;
      await OfflineQueue.instance
          .add('/pos/create-order-and-invoice', body, _offlineLabel(cart));
      return OrderResult(tokenNo: '—', offline: true);
    }
    return OrderResult(
        tokenNo: '${r['tokenNo']}',
        orderId: toInt(r['orderId']),
        invoiceId: r['invoiceId'],
        message: r['message']?.toString());
  }

  Future<List<OrderGroup>> activeOrders() async {
    final r = await api.get('/orders');
    return ((r as List?) ?? [])
        .map((e) => OrderGroup.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<PaymentSummary> paymentSummary(List<int> orderIds) async {
    final r = await api
        .post('/orders/complete-order-payment-summary', {'orderIds': orderIds});
    return PaymentSummary(
      subtotal: round2(toDouble(r['subtotal'])),
      tax: round2(toDouble(r['taxTotal'])),
      serviceCharge: round2(toDouble(r['serviceChargeTotal'])),
      total: round2(toDouble(r['total'])),
      orders: ((r['orders'] as List?) ?? [])
          .map((e) => KitchenOrder.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  /// Settle open orders (e.g. a table's bill). [paymentId] stays the same when
  /// this payment is sent again: the server then answers with the invoice it
  /// already made instead of making a second one.
  Future<dynamic> payOrders(List<int> orderIds, PaymentSummary s,
      double discount, List<PaymentLine> payments,
      {required String paymentId,
      int loyaltyPoints = 0,
      Customer? customer,
      Map<String, dynamic>? payLater}) async {
    final total =
        round2((s.total - discount).clamp(0, double.infinity).toDouble());
    final r = await api.post('/orders/complete-and-pay-order', {
      'clientPaymentId': paymentId,
      'orderIds': orderIds,
      'subTotal': s.subtotal,
      'taxTotal': s.tax,
      'serviceChargeTotal': s.serviceCharge,
      'total': total,
      'selectedPaymentType':
          payments.isEmpty ? null : payments.last.paymentTypeId,
      'discountType': 'fixed',
      'discountValue': discount,
      'discountTotal': discount,
      'loyaltyPointsRedeemed': loyaltyPoints,
      if (customer != null)
        'customerId': {'phone': customer.phone, 'name': customer.name},
      'payments': payments.map((p) => p.toJson()).toList(),
      if (payLater != null) 'payLater': payLater,
    });
    return r['invoiceNo'] ?? r['invoiceId'];
  }

  /// Customer account: what they owe and their credit limit (null = none).
  Future<({double outstanding, double? limit})> customerCredit(
      String phone) async {
    final r = await api.get('/customers/${Uri.encodeComponent(phone)}/credit');
    final m = r is Map ? r : const {};
    return (
      outstanding: toDouble(m['outstanding']),
      limit: m['credit_limit'] == null ? null : toDouble(m['credit_limit']),
    );
  }

  /// Cancel whole orders. The reason, who did it and who approved are saved.
  Future<void> cancelOrders(List<int> orderIds,
          {required String reasonCode, String? note, String? managerPin}) =>
      api.post('/orders/cancel', {
        'orderIds': orderIds,
        'reasonCode': reasonCode,
        if (note != null && note.isNotEmpty) 'note': note,
        if (managerPin != null) 'managerPin': managerPin,
      });

  /// Void some or all of one line that was already sent to the kitchen.
  Future<void> voidSentItem(int orderItemId,
          {required int quantity,
          required String reasonCode,
          String? note,
          String? managerPin}) =>
      api.post('/pos/order-items/$orderItemId/adjust', {
        'action': 'void',
        'quantity': quantity,
        'reasonCode': reasonCode,
        if (note != null && note.isNotEmpty) 'note': note,
        if (managerPin != null) 'managerPin': managerPin,
      });

  /// Approve a comp / discount on an unsent ticket line. Returns the
  /// single-use approval token the server checks when the order is created.
  Future<Map<String, dynamic>> authorizeLineAdjustment({
    required String action,
    required String reasonCode,
    String? note,
    required int itemId,
    required String itemTitle,
    required int quantity,
    required double amount,
    String? discountType,
    double? discountValue,
    String? managerPin,
  }) async {
    final r = await api.post('/pos/line-adjustments/authorize', {
      'action': action,
      'reasonCode': reasonCode,
      if (note != null && note.isNotEmpty) 'note': note,
      'itemId': itemId,
      'itemTitle': itemTitle,
      'quantity': quantity,
      'amount': amount,
      'discountType': discountType,
      'discountValue': discountValue,
      if (managerPin != null) 'managerPin': managerPin,
    });
    return Map<String, dynamic>.from(r is Map ? r : {});
  }

  /// Close paid orders (web "Complete").
  Future<void> completeOrders(List<int> orderIds) =>
      api.post('/orders/complete', {'orderIds': orderIds});

  /// Item status: created → preparing → completed (ready) → delivered.
  Future<void> setItemStatus(int orderItemId, String status) =>
      api.post('/orders/update-status/$orderItemId', {'status': status});

  // ── Tables (same data as the web Tables page) ──
  /// Live tables. Uses /settings/store-tables/live-status (POS scope) and adds
  /// waiter counts from /waiter/floor; falls back to /waiter/floor alone.
  /// Edit Layout: save new table positions for one zone. Floor settings
  /// (walls, cashier, image) are left untouched.
  Future<void> saveTableLayout(String floor, Map<int, Offset> moved) =>
      api.post('/settings/store-tables/layout', {
        'floor': floor,
        'tables': [
          for (final e in moved.entries)
            {
              'id': e.key,
              'pos_x': e.value.dx.round(),
              'pos_y': e.value.dy.round(),
            }
        ],
        'floorSettings': null,
      });

  /// Per-zone floor settings (cashier counter) from the last live-status.
  Map<String, FloorLayout> floorLayouts = {};

  Future<List<LiveTable>> liveTables() async {
    List<dynamic>? floorRows;
    try {
      floorRows = (await api.get('/waiter/floor')) as List?;
    } on ApiException catch (_) {}
    try {
      final r = await api.get('/settings/store-tables/live-status');
      final rows = r is Map ? (r['tables'] as List? ?? []) : (r as List? ?? []);
      if (r is Map && r['layouts'] is List) {
        floorLayouts = {
          for (final l in r['layouts'] as List)
            if (l is Map)
              (l['floor'] ?? '').toString():
                  FloorLayout.fromJson(Map<String, dynamic>.from(l))
        };
      }
      final tables = rows
          .map((e) => LiveTable.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final byId = {for (final t in tables) t.id: t};
      for (final f in floorRows ?? const []) {
        final m = Map<String, dynamic>.from(f);
        byId[toInt(m['id'])]?.applyFloor(m);
      }
      return tables;
    } on ApiException catch (e) {
      if (floorRows == null || (e.statusCode != 403 && e.statusCode != 404)) {
        rethrow;
      }
      return floorRows
          .map((e) => LiveTable.fromFloor(Map<String, dynamic>.from(e)))
          .toList();
    }
  }

  Future<void> moveTable(int fromTableId, int toTableId) => api.post(
      '/orders/transfer-table',
      {'sourceTableId': fromTableId, 'destinationTableId': toTableId});

  Future<void> mergeTables(int fromTableId, int intoTableId, String floor) =>
      api.post('/orders/merge-tables', {
        'sourceTableId': fromTableId,
        'destinationTableId': intoTableId,
        'floor': floor
      });

  Future<void> unlinkTables(int a, int b, String floor) => api.post(
      '/orders/unlink-tables', {'tableAId': a, 'tableBId': b, 'floor': floor});

  /// items: order_item id → quantity to move.
  Future<void> moveItems(int fromOrderId, int toTableId, Map<int, int> items) =>
      api.post('/orders/move-items', {
        'sourceOrderId': fromOrderId,
        'destinationTableId': toTableId,
        'items': [
          for (final e in items.entries) {'id': e.key, 'quantity': e.value}
        ],
      });

  /// Moves the chosen items to a new check on the same table. Returns its token.
  Future<String?> splitCheck(int orderId, Map<int, int> items) async {
    final r = await api.post('/orders/split-check', {
      'sourceOrderId': orderId,
      'items': [
        for (final e in items.entries) {'id': e.key, 'quantity': e.value}
      ],
    });
    final d = r is Map ? r['data'] : null;
    return d is Map ? d['splitTokenNo']?.toString() : null;
  }

  // ── Waiter ──────────────────────────────────────────────
  Future<List<FloorTable>> floor() async {
    final r = await api.get('/waiter/floor');
    return ((r as List?) ?? [])
        .map((e) => FloorTable.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<KitchenOrder>> pickupQueue() async {
    final r = await api.get('/waiter/queue');
    return ((r as List?) ?? [])
        .map((e) => KitchenOrder.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> serveItem(int orderItemId) =>
      api.post('/waiter/items/$orderItemId/serve');
  Future<void> serveAllReady(int orderId) =>
      api.post('/waiter/order/$orderId/serve-all');

  Future<List<ServiceRequest>> requests() async {
    final r = await api.get('/waiter/requests');
    return ((r as List?) ?? [])
        .map((e) => ServiceRequest.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> ackRequest(int id) => api.post('/waiter/requests/$id/ack');
  Future<void> resolveRequest(int id) =>
      api.post('/waiter/requests/$id/resolve');

  // ── Customers & loyalty ──
  Future<List<Customer>> searchCustomers(String q) async {
    try {
      final r = await api
          .get('/customers/search-by-phone-name/search', query: {'q': q});
      return ((r as List?) ?? [])
          .map((e) => Customer.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } on ApiException catch (e) {
      if (e.statusCode == 404) return [];
      rethrow;
    }
  }

  /// First page of the store's customers (newest first), like the web
  /// Customers page. [filter] matches name prefix or phone.
  Future<List<Customer>> listCustomers({String? filter}) async {
    final r = await api.get('/customers', query: {
      'page': '1',
      'perPage': '100',
      if (filter != null && filter.isNotEmpty) 'filter': filter,
    });
    final list = r is Map ? r['customers'] : r;
    return ((list as List?) ?? [])
        .map((e) => Customer.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  /// A customer's recent invoices (newest first). Needs the Customers
  /// scope; callers treat a refusal as "no history".
  Future<List<Map<String, dynamic>>> customerInvoices(String phone) async {
    final r = await api.get('/customers/${Uri.encodeComponent(phone)}/invoices',
        query: {'page': '1', 'limit': '10'});
    final list = r is Map ? r['invoices'] : null;
    return ((list as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<Customer> addCustomer(String phone, String name) async {
    final r = await api.post('/customers/add', {'phone': phone, 'name': name});
    final saved =
        r is Map && r['phone'] != null ? r['phone'].toString() : phone;
    return Customer(phone: saved, name: name);
  }

  Future<LoyaltySettings> loyaltySettings() async {
    try {
      final r = await api.get('/loyalty/settings');
      return LoyaltySettings.fromJson(
          r is Map ? Map<String, dynamic>.from(r['settings'] ?? {}) : null);
    } on ApiException {
      return LoyaltySettings.fromJson(null);
    }
  }

  Future<int?> customerPoints(String phone) async {
    try {
      final r =
          await api.get('/loyalty/customer/${Uri.encodeComponent(phone)}');
      return toInt((r['loyalty'] ?? {})['points_balance']);
    } on ApiException {
      return null;
    }
  }

  // ── QR orders (guests ordering from the table QR menu) ──
  Future<List<QrOrder>> qrOrders() async {
    final r = await api.get('/pos/qrorders');
    return ((r as List?) ?? [])
        .map((e) => QrOrder.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<String?> approveQrOrder(int id) async {
    final r = await api.post('/pos/qrorders/approve/$id');
    return r is Map ? r['message']?.toString() : null;
  }

  Future<void> rejectQrOrder(int id) =>
      api.post('/pos/qrorders/update-status/$id', {'status': 'cancelled'});

  // ── Sold out (86 board) ──
  Future<void> setSoldOut(int itemId, bool soldOut) =>
      api.patch('/pos/menu-availability/$itemId', {'isSoldOut': soldOut});

  // ── Register / cash drawer ──
  Future<RegisterStatus> registerStatus() async {
    final r = Map<String, dynamic>.from(await api.get('/register/status'));
    final settings = Map<String, dynamic>.from(r['settings'] ?? {});
    return RegisterStatus(
      enforce: toInt(settings['enforce_session']) == 1,
      registers: ((r['registers'] as List?) ?? [])
          .map((e) => RegisterInfo.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      openSessions: ((r['openSessions'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e))
          .toList(),
      canManage: r['canManage'] == true,
    );
  }

  Future<Map<String, dynamic>> openRegister(int registerId, double float,
      {double floatSecondary = 0}) async {
    final r = await api.post('/register/sessions/open', {
      'registerId': registerId,
      'floatPrimary': float,
      'floatSecondary': floatSecondary
    });
    return Map<String, dynamic>.from(r['session'] ?? {});
  }

  Future<Map<String, dynamic>> sessionSummary(int sessionId) async =>
      Map<String, dynamic>.from(
          await api.get('/register/sessions/$sessionId/summary'));

  /// type: PAY_IN, PAY_OUT, DROP or NO_SALE.
  Future<void> cashMovement(
          int sessionId, String type, double amount, String reason,
          {double amountSecondary = 0, String? managerPin}) =>
      api.post('/register/sessions/$sessionId/movements', {
        'type': type,
        'amountPrimary': amount,
        'amountSecondary': amountSecondary,
        'reason': reason,
        if (managerPin != null) 'managerPin': managerPin,
      });

  Future<Map<String, dynamic>> closeRegister(int sessionId, double counted,
      {double countedSecondary = 0, String? note, String? managerPin}) async {
    final r = await api.post('/register/sessions/$sessionId/close', {
      'countedPrimary': counted,
      'countedSecondary': countedSecondary,
      'note': note,
      if (managerPin != null) 'managerPin': managerPin,
    });
    return Map<String, dynamic>.from(r['summary'] ?? {});
  }

  // ── Invoices ──
  Future<List<InvoiceRow>> invoices(
      {String type = 'today', String? search}) async {
    final r = search != null && search.isNotEmpty
        ? await api.get('/invoices/search', query: {'q': search})
        : await api.get('/invoices', query: {'type': type});
    return ((r as List?) ?? [])
        .map((e) => InvoiceRow.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<Map<String, dynamic>> invoiceDetail(InvoiceRow inv) async =>
      Map<String, dynamic>.from(await api.post(
          '/invoices/orders', {'orderIds': inv.orderIds, 'invoiceId': inv.id}));

  Future<void> recordReprint(int invoiceId) =>
      api.post('/invoices/$invoiceId/reprint');

  Future<void> voidInvoice(int invoiceId, String reason,
          {String? managerPin}) =>
      api.post('/invoices/$invoiceId/void',
          {'reason': reason, if (managerPin != null) 'managerPin': managerPin});

  Future<Map<String, dynamic>> refundable(int invoiceId) async =>
      Map<String, dynamic>.from(
          await api.get('/invoices/$invoiceId/refundable'));

  /// refundType: FULL, PARTIAL (amount) or ITEMS (items: [{orderItemId, quantity}]).
  Future<String?> refund(int invoiceId,
      {required String refundType,
      double? amount,
      List<Map<String, dynamic>>? items,
      required String reasonCode,
      String? reason,
      int? paymentTypeId,
      String? managerPin}) async {
    final r = await api.post('/invoices/$invoiceId/refund', {
      'refundType': refundType,
      if (amount != null) 'amount': amount,
      if (items != null) 'items': items,
      'reasonCode': reasonCode,
      if (reason != null) 'reason': reason,
      if (paymentTypeId != null) 'paymentTypeId': paymentTypeId,
      if (managerPin != null) 'managerPin': managerPin,
    });
    return r is Map ? r['message']?.toString() : null;
  }

  // ── Printing through the restaurant's print agent / network printer ──
  /// Returns the server's result: {status: printed|queued|sending, duplicate}.
  Future<Map<String, dynamic>> printJob(int printerId, String base64Data,
      {required String jobType,
      required String reference,
      String? idempotencyKey}) async {
    final r = await api.post('/pos/printers/$printerId/print', {
      'base64Data': base64Data,
      'jobType': jobType,
      'reference':
          reference.length > 100 ? reference.substring(0, 100) : reference,
      'idempotencyKey': idempotencyKey ?? _uuid.v4(),
    });
    return r is Map ? Map<String, dynamic>.from(r) : {};
  }
}
