import '../core/money.dart';
import '../l10n/l10n.dart';
import 'orders.dart';

class Customer {
  Customer(
      {required this.phone,
      required this.name,
      this.email,
      this.points = 0,
      this.tier,
      this.groupName,
      this.groupDiscountType,
      this.groupDiscountValue = 0,
      this.notes,
      this.allergies});
  final String phone;
  final String name;
  final String? email;
  final int points;
  final String? tier;
  final String? groupName;

  /// Customer-group discount: 'percentage' or 'fixed' (web Customers page).
  final String? groupDiscountType;
  final double groupDiscountValue;
  final String? notes;

  String get displayName => name.isEmpty ? phone : name;

  /// e.g. "Staff 10% off", or just the group name.
  String? get groupLabel {
    if (groupName == null || groupName!.isEmpty) return null;
    if (groupDiscountValue <= 0) return groupName;
    final v = groupDiscountValue == groupDiscountValue.roundToDouble()
        ? groupDiscountValue.toStringAsFixed(0)
        : groupDiscountValue.toStringAsFixed(2);
    return groupDiscountType == 'fixed'
        ? '$groupName $v off'
        : '$groupName $v% off';
  }

  final String? allergies;

  factory Customer.fromJson(Map<String, dynamic> j) => Customer(
        phone: (j['phone'] ?? '').toString(),
        name: (j['name'] ?? '').toString(),
        email: j['email']?.toString(),
        points: toInt(j['points_balance']),
        tier: j['membership_tier']?.toString(),
        groupName: j['customer_group_name']?.toString(),
        groupDiscountType: j['group_discount_type']?.toString(),
        groupDiscountValue: toDouble(j['group_discount_value'] ?? 0),
        notes: j['notes']?.toString(),
        allergies: j['allergies']?.toString(),
      );

  Map<String, dynamic> toJson() => {
        'phone': phone,
        'name': name,
        'email': email,
        'points_balance': points,
        'membership_tier': tier,
        'customer_group_name': groupName,
        'group_discount_type': groupDiscountType,
        'group_discount_value': groupDiscountValue,
      };
}

class LoyaltySettings {
  LoyaltySettings(
      {required this.enabled,
      required this.pointsPerDollar,
      required this.valuePerPoint,
      required this.minRedeem});
  final bool enabled;
  final double pointsPerDollar;
  final double valuePerPoint;
  final int minRedeem;
  factory LoyaltySettings.fromJson(Map<String, dynamic>? j) => LoyaltySettings(
        enabled: j == null ? false : j['is_enabled'] != false,
        pointsPerDollar: toDouble(j?['points_per_dollar_spent'] ?? 1),
        valuePerPoint: toDouble(j?['dollar_value_per_point'] ?? 0.01),
        minRedeem: toInt(j?['min_points_to_redeem'] ?? 10),
      );
}

class QrOrder {
  QrOrder(
      {required this.id,
      this.tableTitle,
      this.customerName,
      this.date,
      required this.deliveryType,
      required this.items});
  final int id;
  final String? tableTitle;
  final String? customerName;
  final DateTime? date;
  final String deliveryType;
  final List<OrderLine> items;
  factory QrOrder.fromJson(Map<String, dynamic> j) => QrOrder(
        id: toInt(j['id']),
        tableTitle: j['table_title']?.toString(),
        customerName: j['customer_name']?.toString(),
        date: DateTime.tryParse((j['date'] ?? '').toString())?.toLocal(),
        deliveryType: (j['delivery_type'] ?? 'dinein').toString(),
        items: ((j['items'] as List?) ?? []).map((e) {
          final m = Map<String, dynamic>.from(e);
          m['price'] ??= m['variant_price'];
          return OrderLine.fromJson(m);
        }).toList(),
      );
}

class InvoiceRow {
  InvoiceRow({
    required this.id,
    required this.total,
    required this.status,
    this.createdAt,
    this.createdBy,
    this.customerName,
    this.tokens = const [],
    this.orderIds = const [],
    this.raw = const {},
  });
  final int id;
  final double total;
  final String status;
  final DateTime? createdAt;
  final String? createdBy;
  final String? customerName;
  final List<String> tokens;
  final List<int> orderIds;
  final Map<String, dynamic> raw;

  bool get isVoid => status.toUpperCase() == 'VOID';

  factory InvoiceRow.fromJson(Map<String, dynamic> j) {
    final orders = ((j['orders'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    return InvoiceRow(
      id: toInt(j['id'] ?? j['invoice_id']),
      total: toDouble(j['total']),
      status: (j['status'] ?? '').toString(),
      createdAt:
          DateTime.tryParse((j['created_at'] ?? '').toString())?.toLocal(),
      createdBy: (j['created_by_name'] ?? j['created_by'])?.toString(),
      customerName: j['customer_name']?.toString(),
      tokens: orders
          .map((o) => (o['token_no'] ?? '').toString())
          .where((s) => s.isNotEmpty)
          .toList(),
      orderIds:
          orders.map((o) => toInt(o['order_id'])).where((i) => i > 0).toList(),
      raw: j,
    );
  }
}

class RegisterInfo {
  RegisterInfo(
      {required this.id,
      required this.name,
      this.openSessionId,
      this.openedBy});
  final int id;
  final String name;
  final int? openSessionId;
  final String? openedBy;
  factory RegisterInfo.fromJson(Map<String, dynamic> j) => RegisterInfo(
        id: toInt(j['id']),
        name: (j['name'] ?? tr('Register')).toString(),
        openSessionId:
            j['open_session_id'] == null ? null : toInt(j['open_session_id']),
        openedBy: j['opened_by']?.toString(),
      );
}

class RegisterStatus {
  RegisterStatus(
      {required this.enforce,
      required this.registers,
      required this.openSessions,
      this.canManage = false});
  final bool enforce;
  final List<RegisterInfo> registers;
  final List<Map<String, dynamic>> openSessions;
  final bool canManage;
}

/// A checked-in hotel room for a Room Service order (GET /pms/checked-in-rooms).
class RoomInfo {
  RoomInfo(
      {required this.reservationId,
      required this.roomNumber,
      this.guestName,
      this.roomType,
      this.canPostCharges = true,
      this.note = '',
      this.guestCount = 1});
  final dynamic reservationId;
  final String roomNumber;
  final String? guestName;
  final String? roomType;
  final bool canPostCharges;
  String note;
  int guestCount;

  factory RoomInfo.fromJson(Map<String, dynamic> j) => RoomInfo(
        reservationId: j['reservation_id'],
        roomNumber: (j['room_number'] ?? '').toString(),
        guestName: j['guest_display_name']?.toString(),
        roomType: j['room_type_name']?.toString(),
        canPostCharges: j['can_post_charges'] != false,
      );
}
