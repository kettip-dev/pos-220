import 'package:flutter/material.dart';
import '../l10n/l10n.dart';

import '../core/money.dart';

/// Table status the same way the web Tables page shows it (getTableBindoStatus).
enum TableStatus {
  available,
  reserved,
  seated,
  ordered,
  multiple,
  split,
  paid,
  blocked
}

extension TableStatusStyle on TableStatus {
  String get label => switch (this) {
        TableStatus.available => tr('Available'),
        TableStatus.reserved => tr('Reserved'),
        TableStatus.seated => tr('Seated'),
        TableStatus.ordered => tr('Ordered'),
        TableStatus.multiple => tr('Multiple'),
        TableStatus.split => tr('Split'),
        TableStatus.paid => tr('Paid'),
        TableStatus.blocked => tr('Blocked'),
      };

  /// Colours from BINDO_STATUS_CONFIG in the web app.
  Color get color => switch (this) {
        TableStatus.available => const Color(0xFF94A3B8),
        TableStatus.reserved => const Color(0xFF9333EA),
        TableStatus.seated => const Color(0xFF0EA5E9),
        TableStatus.ordered => const Color(0xFF2563EB),
        TableStatus.multiple => const Color(0xFFDB2777),
        TableStatus.split => const Color(0xFF8B5CF6),
        TableStatus.paid => const Color(0xFF16A34A),
        TableStatus.blocked => const Color(0xFF94A3B8),
      };
}

/// One row of GET /settings/store-tables/live-status, plus waiter counts
/// from /waiter/floor when available.
class LiveTable {
  LiveTable({
    required this.id,
    required this.title,
    required this.floor,
    this.seats,
    this.posX,
    this.posY,
    this.shape = 'square',
    this.rotation = 0,
    this.activeOrderId,
    this.activeOrderIds = const [],
    this.tokens,
    this.orderDate,
    this.orderStatus,
    this.paymentStatus,
    this.splitStatus,
    this.total = 0,
    this.itemsCount = 0,
    this.ordersCount = 0,
    this.customerName,
    this.pendingQr = 0,
    this.linkedTableId,
    this.linkedTableTitle,
    this.isLinkedMaster = false,
    this.isLinkedSecondary = false,
    this.splitRemaining,
  });

  final int id;
  final String title;
  final String floor;
  final int? seats;
  final double? posX;
  final double? posY;
  final String shape;
  final double rotation;
  final int? activeOrderId;
  final List<int> activeOrderIds;
  final String? tokens;
  final DateTime? orderDate;
  final String? orderStatus;
  final String? paymentStatus;
  final String? splitStatus;
  final double total;
  final int itemsCount;
  final int ordersCount;
  final String? customerName;
  final int pendingQr;
  final int? linkedTableId;
  final String? linkedTableTitle;
  final bool isLinkedMaster;
  final bool isLinkedSecondary;
  final double? splitRemaining;

  // Waiter counts (from /waiter/floor)
  int itemsReady = 0;
  int itemsCooking = 0;
  int openRequests = 0;
  String? assignedWaiter;

  bool get isOccupied => activeOrderId != null;
  bool get isLinked => linkedTableId != null;

  TableStatus get status {
    if (activeOrderId == null) return TableStatus.available;
    if (paymentStatus == 'paid') return TableStatus.paid;
    if (splitStatus == 'split_in_progress') return TableStatus.split;
    // Like the web map: several orders on one table still show as ordered.
    if (itemsCount > 0 ||
        orderStatus == 'created' ||
        orderStatus == 'preparing') {
      return TableStatus.ordered;
    }
    return TableStatus.seated;
  }

  String? get elapsed {
    if (orderDate == null || !isOccupied) return null;
    final m = DateTime.now().difference(orderDate!).inMinutes;
    if (m < 1) return 'Just now';
    if (m < 60) return '${m}m';
    return '${m ~/ 60}h ${m % 60}m';
  }

  /// Compact age for the floor map: "40m", "6h", "2d".
  String? get elapsedShort {
    if (orderDate == null || !isOccupied) return null;
    final m = DateTime.now().difference(orderDate!).inMinutes;
    if (m < 1) return 'now';
    if (m < 60) return '${m}m';
    if (m < 24 * 60) return '${m ~/ 60}h';
    return '${m ~/ (24 * 60)}d';
  }

  factory LiveTable.fromJson(Map<String, dynamic> j) {
    List<int> ids(dynamic v) => v == null
        ? []
        : v
            .toString()
            .split(',')
            .map((s) => int.tryParse(s.trim()))
            .whereType<int>()
            .toList();
    final active =
        j['active_order_id'] == null ? null : toInt(j['active_order_id']);
    final allIds = ids(j['active_order_ids']);
    return LiveTable(
      id: toInt(j['id']),
      title: (j['table_title'] ?? tr('Table')).toString(),
      floor: (j['floor']?.toString().trim().isNotEmpty == true)
          ? j['floor'].toString()
          : 'Main',
      seats:
          j['seating_capacity'] == null ? null : toInt(j['seating_capacity']),
      posX: j['pos_x'] == null ? null : toDouble(j['pos_x']),
      posY: j['pos_y'] == null ? null : toDouble(j['pos_y']),
      shape: (j['shape'] ?? 'square').toString(),
      rotation: toDouble(j['rotation']),
      activeOrderId: active,
      activeOrderIds: allIds.isEmpty && active != null ? [active] : allIds,
      // The server may send a JSON-ish list like "[1]" or "[1,2]".
      tokens: (j['active_order_tokens'] ?? j['active_order_token'])
          ?.toString()
          .replaceAll(RegExp(r'[\[\]"\s]'), '')
          .replaceAll(',', ', '),
      orderDate: DateTime.tryParse((j['active_order_date'] ?? '').toString())
          ?.toLocal(),
      orderStatus: j['active_order_status']?.toString(),
      paymentStatus: j['active_payment_status']?.toString(),
      splitStatus: j['active_split_status']?.toString(),
      total: toDouble(j['order_total']),
      itemsCount: toInt(j['order_items_count']),
      ordersCount: toInt(j['active_orders_count']),
      customerName: j['customer_name']?.toString(),
      pendingQr: toInt(j['pending_qr_orders_count']),
      linkedTableId:
          j['linked_table_id'] == null ? null : toInt(j['linked_table_id']),
      linkedTableTitle: j['linked_table_title']?.toString(),
      isLinkedMaster: j['is_linked_master'] == true,
      isLinkedSecondary: j['is_linked_secondary'] == true,
      splitRemaining: j['split_remaining_payable'] == null
          ? null
          : toDouble(j['split_remaining_payable']),
    );
  }

  /// Fallback when the account only has the WAITER scope (no live-status access).
  factory LiveTable.fromFloor(Map<String, dynamic> j) {
    final active =
        j['active_order_id'] == null ? null : toInt(j['active_order_id']);
    final t = LiveTable(
      id: toInt(j['id']),
      title: (j['table_title'] ?? tr('Table')).toString(),
      floor: (j['floor']?.toString().trim().isNotEmpty == true)
          ? j['floor'].toString()
          : 'Main',
      seats:
          j['seating_capacity'] == null ? null : toInt(j['seating_capacity']),
      activeOrderId: active,
      activeOrderIds: active == null ? [] : [active],
      tokens: j['token_no']?.toString(),
      orderDate:
          DateTime.tryParse((j['order_date'] ?? '').toString())?.toLocal(),
      orderStatus: j['order_status']?.toString(),
      paymentStatus: j['payment_status']?.toString(),
      itemsCount: toInt(j['items_in_kitchen']) +
          toInt(j['items_ready']) +
          toInt(j['items_served']),
      ordersCount: toInt(j['active_order_count']),
    );
    t.applyFloor(j);
    return t;
  }

  void applyFloor(Map<String, dynamic> j) {
    itemsReady = toInt(j['items_ready']);
    itemsCooking = toInt(j['items_in_kitchen']);
    openRequests = toInt(j['open_requests']);
    assignedWaiter = j['assigned_waiter']?.toString();
  }
}

class FloorLayout {
  FloorLayout(
      {required this.floor,
      this.mergedPairs = const [],
      this.showCashier = false,
      this.cashierX = 60,
      this.cashierY = 260,
      this.cashierW = 80,
      this.cashierH = 180,
      this.cashierRotation = 0});
  final String floor;
  final List<List<int>> mergedPairs;

  /// The CASHIER counter drawn on the web floor plan.
  final bool showCashier;
  final double cashierX, cashierY, cashierW, cashierH, cashierRotation;

  factory FloorLayout.fromJson(Map<String, dynamic> j) => FloorLayout(
        floor: (j['floor'] ?? '').toString(),
        showCashier: j['show_cashier'] != 0 && j['show_cashier'] != false,
        cashierX: toDouble(j['cashier_x'] ?? 60),
        cashierY: toDouble(j['cashier_y'] ?? 260),
        cashierW: toDouble(j['cashier_w'] ?? 80),
        cashierH: toDouble(j['cashier_h'] ?? 180),
        cashierRotation: toDouble(j['cashier_rotation'] ?? 0),
      );
}
