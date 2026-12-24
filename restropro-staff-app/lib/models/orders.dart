import '../core/money.dart';
import '../l10n/l10n.dart';

class OrderLine {
  OrderLine({
    required this.id,
    required this.title,
    this.variant,
    required this.quantity,
    required this.price,
    required this.status,
    this.notes,
    this.addons = const [],
    this.course,
    this.seat,
    this.held = false,
    this.stationId,
    this.isCombo = false,
    this.comboId,
  });
  final int? stationId;

  /// A combo's price line, and for each dish in a combo the id of that line.
  /// The server cancels a combo as a whole, through its price line.
  final bool isCombo;
  final int? comboId;
  final int? course;
  final int? seat;

  /// Waiting for "Fire" (later course held back from the kitchen).
  final bool held;
  final int id;
  final String title;
  final String? variant;
  final int quantity;
  final double price;
  final String status;
  final String? notes;
  final List<String> addons;

  factory OrderLine.fromJson(Map<String, dynamic> j) => OrderLine(
        id: toInt(j['id']),
        title: (j['item_title'] ?? 'Item').toString(),
        variant: j['variant_title']?.toString(),
        quantity: toInt(j['quantity']),
        price: toDouble(j['price']),
        status: (j['status'] ?? '').toString(),
        notes: j['notes']?.toString(),
        addons: ((j['addons'] as List?) ?? [])
            .map((a) => a is Map ? (a['title'] ?? '').toString() : a.toString())
            .where((s) => s.isNotEmpty)
            .toList(),
        course: toInt(j['course']) > 0 ? toInt(j['course']) : null,
        seat: toInt(j['seat_no']) > 0 ? toInt(j['seat_no']) : null,
        held: j['fire_status'] == 'held',
        isCombo: toInt(j['is_combo_parent']) == 1,
        comboId: toInt(j['combo_parent_id']) > 0
            ? toInt(j['combo_parent_id'])
            : null,
        stationId: toInt(j['kitchen_station_id']) > 0
            ? toInt(j['kitchen_station_id'])
            : null,
      );

  String get statusLabel => switch (status) {
        'created' => 'In kitchen',
        'preparing' => 'Preparing',
        'completed' => 'Ready',
        'delivered' => 'Served',
        'cancelled' => 'Cancelled',
        _ => status,
      };
}

class KitchenOrder {
  KitchenOrder({
    required this.id,
    required this.tokenNo,
    required this.deliveryType,
    required this.status,
    required this.paymentStatus,
    this.tableId,
    this.tableTitle,
    this.customerName,
    this.date,
    required this.items,
    this.customerPhone,
    this.roomNumber,
    this.guestName,
  });
  final int id;
  final String tokenNo;
  final String deliveryType;
  final String status;
  final String paymentStatus;
  final int? tableId;
  final String? tableTitle;
  final String? customerName;
  final DateTime? date;
  final List<OrderLine> items;

  /// Customer phone (orders.customer_id), hotel room for room-service orders.
  final String? customerPhone;
  final String? roomNumber;
  final String? guestName;

  factory KitchenOrder.fromJson(Map<String, dynamic> j) => KitchenOrder(
        id: toInt(j['id']),
        tokenNo: (j['token_no'] ?? '').toString(),
        deliveryType: (j['delivery_type'] ?? '').toString(),
        status: (j['status'] ?? '').toString(),
        paymentStatus: (j['payment_status'] ?? '').toString(),
        tableId: j['table_id'] == null ? null : toInt(j['table_id']),
        tableTitle: j['table_title']?.toString(),
        customerName: j['customer_name']?.toString(),
        customerPhone: (j['customer_id']?.toString().trim().isEmpty ?? true)
            ? null
            : j['customer_id'].toString(),
        roomNumber: (j['pms_room_number']?.toString().isEmpty ?? true)
            ? null
            : j['pms_room_number'].toString(),
        guestName: j['pms_guest_name']?.toString(),
        date: DateTime.tryParse((j['date'] ?? '').toString())?.toLocal(),
        items: ((j['items'] as List?) ?? [])
            .map((e) => OrderLine.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );

  bool get isPaid => paymentStatus == 'paid';
}

/// One tile from /orders: all active orders of one table (or one walk-in order).
class OrderGroup {
  OrderGroup({this.tableId, this.tableTitle, this.floor, required this.orders});
  final int? tableId;
  final String? tableTitle;
  final String? floor;
  final List<KitchenOrder> orders;

  String get label {
    if (tableTitle != null && tableTitle!.isNotEmpty) return tableTitle!;
    final o = orders.first;
    return 'Token #${o.tokenNo}';
  }

  List<int> get unpaidOrderIds =>
      orders.where((o) => !o.isPaid).map((o) => o.id).toList();

  factory OrderGroup.fromJson(Map<String, dynamic> j) => OrderGroup(
        tableId: j['table_id'] == null ? null : toInt(j['table_id']),
        tableTitle: j['table_title']?.toString(),
        floor: j['floor']?.toString(),
        orders: ((j['orders'] as List?) ?? [])
            .map((e) => KitchenOrder.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class FloorTable {
  FloorTable({
    required this.id,
    required this.title,
    this.floor,
    this.seats,
    this.activeOrderId,
    this.tokenNo,
    this.paymentStatus,
    this.itemsInKitchen = 0,
    this.itemsReady = 0,
    this.itemsServed = 0,
    this.openRequests = 0,
    this.assignedWaiter,
  });
  final int id;
  final String title;
  final String? floor;
  final int? seats;
  final int? activeOrderId;
  final String? tokenNo;
  final String? paymentStatus;
  final int itemsInKitchen;
  final int itemsReady;
  final int itemsServed;
  final int openRequests;
  final String? assignedWaiter;

  bool get isOccupied => activeOrderId != null;

  factory FloorTable.fromJson(Map<String, dynamic> j) => FloorTable(
        id: toInt(j['id']),
        title: (j['table_title'] ?? tr('Table')).toString(),
        floor: j['floor']?.toString(),
        seats:
            j['seating_capacity'] == null ? null : toInt(j['seating_capacity']),
        activeOrderId:
            j['active_order_id'] == null ? null : toInt(j['active_order_id']),
        tokenNo: j['token_no']?.toString(),
        paymentStatus: j['payment_status']?.toString(),
        itemsInKitchen: toInt(j['items_in_kitchen']),
        itemsReady: toInt(j['items_ready']),
        itemsServed: toInt(j['items_served']),
        openRequests: toInt(j['open_requests']),
        assignedWaiter: j['assigned_waiter']?.toString(),
      );
}

class ServiceRequest {
  ServiceRequest({
    required this.id,
    required this.reason,
    required this.status,
    this.tableTitle,
    this.notes,
    this.createdAt,
  });
  final int id;
  final String reason;
  final String status;
  final String? tableTitle;
  final String? notes;
  final DateTime? createdAt;

  factory ServiceRequest.fromJson(Map<String, dynamic> j) => ServiceRequest(
        id: toInt(j['id']),
        reason: (j['reason'] ?? 'other').toString(),
        status: (j['status'] ?? 'open').toString(),
        tableTitle: j['table_title']?.toString(),
        notes: j['notes']?.toString(),
        createdAt:
            DateTime.tryParse((j['created_at'] ?? '').toString())?.toLocal(),
      );

  String get reasonLabel => switch (reason) {
        'water' => tr('Water'),
        'bill' => tr('Asking for the bill'),
        'order_more' => tr('Wants to order more'),
        'cutlery' => tr('Cutlery'),
        'condiments' => tr('Condiments'),
        'napkins' => tr('Napkins'),
        'clean_table' => tr('Clean table'),
        'complaint' => tr('Complaint'),
        'captain' => tr('Call captain'),
        _ => tr('Other'),
      };
}
