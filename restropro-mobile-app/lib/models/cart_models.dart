import 'store_models.dart';

class CartItem {
  final MenuItemModel item;
  final MenuVariant? variant;
  final List<MenuAddon> addons;
  final int quantity;
  final String? notes;

  CartItem({required this.item, this.variant, this.addons = const [], this.quantity = 1, this.notes});

  /// Same dish with the same choices and note is one line.
  String get lineKey {
    final addonIds = addons.map((a) => a.id).toList()..sort();
    return '${item.id}_${variant?.id ?? 0}_${addonIds.join(",")}_${notes ?? ""}';
  }

  double get unitPrice => (variant?.price ?? item.price) + addons.fold<double>(0, (sum, a) => sum + a.price);

  double get lineTotal => unitPrice * quantity;

  /// Chosen size and add-ons, e.g. "Large, Fried egg".
  String get choices => [if (variant != null) variant!.title, ...addons.map((a) => a.title)].join(', ');

  CartItem withQuantity(int q) =>
      CartItem(item: item, variant: variant, addons: addons, quantity: q, notes: notes);

  Map<String, dynamic> toApiJson() => {
        'item_id': item.id,
        'variant_id': variant?.id,
        'addon_ids': addons.map((a) => a.id).toList(),
        'quantity': quantity,
        'notes': notes,
      };

  /// Rebuild a saved or past line against today's menu. Null when the dish is
  /// gone, sold out, or the chosen size no longer exists.
  static CartItem? fromMenu(
    List<MenuItemModel> menu, {
    required int itemId,
    int? variantId,
    List<int> addonIds = const [],
    int quantity = 1,
    String? notes,
  }) {
    final item = menu.where((m) => m.id == itemId && !m.isSoldOut).firstOrNull;
    if (item == null) return null;
    final variant = item.variants.where((v) => v.id == variantId).firstOrNull;
    if (variant == null && item.variants.isNotEmpty) return null;
    return CartItem(
      item: item,
      variant: variant,
      addons: item.addons.where((a) => addonIds.contains(a.id)).toList(),
      quantity: quantity,
      notes: notes,
    );
  }
}

class OrderQuote {
  final double subtotal;
  final double taxTotal;
  final double? distanceKm;
  final double deliveryFee;
  final bool deliverable;
  final double grandTotal;

  OrderQuote.fromJson(Map<String, dynamic> json)
      : subtotal = (json['subtotal'] as num?)?.toDouble() ?? 0,
        taxTotal = (json['tax_total'] as num?)?.toDouble() ?? 0,
        distanceKm = (json['distance_km'] as num?)?.toDouble(),
        deliveryFee = (json['delivery_fee'] as num?)?.toDouble() ?? 0,
        deliverable = json['deliverable'] != false,
        grandTotal = (json['grand_total'] as num?)?.toDouble() ?? 0;
}
