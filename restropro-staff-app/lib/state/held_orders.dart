import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/cart.dart';
import '../models/menu.dart';
import '../models/pos_extras.dart';
import 'cart.dart';
import 'pos_data.dart';

/// Orders parked on this device ("Hold" / "Recall"), like the web POS drafts.
class HeldOrder {
  HeldOrder(
      {required this.id,
      required this.label,
      required this.savedAt,
      required this.json});
  final String id;
  final String label;
  final DateTime savedAt;
  final Map<String, dynamic> json;

  int get itemCount => ((json['lines'] as List?) ?? [])
      .fold(0, (s, l) => s + ((l['qty'] ?? 1) as int));
}

class HeldOrders {
  static const _key = 'held_orders_v1';

  static Future<List<HeldOrder>> list() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    final data = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    return data
        .map((j) => HeldOrder(
              id: j['id'].toString(),
              label: (j['label'] ?? '').toString(),
              savedAt: DateTime.tryParse(j['savedAt'] ?? '') ?? DateTime.now(),
              json: j,
            ))
        .toList()
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
  }

  static Future<void> _save(List<HeldOrder> orders) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(orders.map((o) => o.json).toList()));
  }

  static Future<void> hold(Cart cart, String label) async {
    final now = DateTime.now();
    final j = <String, dynamic>{
      'id': now.microsecondsSinceEpoch.toString(),
      'label': label,
      'savedAt': now.toIso8601String(),
      'dining': cart.dining.name,
      if (cart.table != null)
        'table': {
          'id': cart.table!.id,
          'title': cart.table!.title,
          'floor': cart.table!.floor
        },
      if (cart.customer != null) 'customer': cart.customer!.toJson(),
      'discount': cart.discount,
      'discountPercent': cart.discountPercent,
      'lines': [
        for (final l in cart.lines)
          {
            'itemId': l.item.id,
            'variantId': l.variant?.id,
            'addonIds': l.addons.map((a) => a.id).toList(),
            'qty': l.quantity,
            'notes': l.notes,
          }
      ],
    };
    final all = await list();
    all.insert(0, HeldOrder(id: j['id'], label: label, savedAt: now, json: j));
    await _save(all);
  }

  static Future<void> remove(String id) async {
    final all = await list();
    all.removeWhere((o) => o.id == id);
    await _save(all);
  }

  /// Rebuild a held order into [cart]. Items no longer on the menu are skipped;
  /// returns how many were skipped.
  static int restore(HeldOrder o, Cart cart, PosData data) {
    final j = o.json;
    var skipped = 0;
    final lines = <CartLine>[];
    for (final l in (j['lines'] as List? ?? []).cast<Map>()) {
      final item = data.items.where((i) => i.id == l['itemId']).firstOrNull;
      if (item == null) {
        skipped++;
        continue;
      }
      final variant =
          item.variants.where((v) => v.id == l['variantId']).firstOrNull;
      final addonIds = ((l['addonIds'] as List?) ?? []).cast<int>();
      lines.add(CartLine(
        item: item,
        variant: variant,
        addons: item.addons.where((a) => addonIds.contains(a.id)).toList(),
        quantity: (l['qty'] ?? 1) as int,
        notes: (l['notes'] ?? '').toString(),
      ));
    }
    final t = j['table'] as Map?;
    cart.load(
      newLines: lines,
      newDining: DiningType.values.firstWhere((d) => d.name == j['dining'],
          orElse: () => DiningType.takeaway),
      newTable: t == null
          ? null
          : StoreTable(
              id: t['id'] as int,
              title: t['title'].toString(),
              floor: t['floor']?.toString()),
      newCustomer: j['customer'] == null
          ? null
          : Customer.fromJson(Map<String, dynamic>.from(j['customer'])),
      newDiscount: ((j['discount'] ?? 0) as num).toDouble(),
      percent: j['discountPercent'] == true,
    );
    return skipped;
  }
}
