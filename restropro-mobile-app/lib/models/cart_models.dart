import 'store_models.dart';

class CartItem {
  final MenuItemModel item;
  final MenuVariant? variant;
  final List<MenuAddon> addons;
  final List<ComboOption> combo;
  final int quantity;
  final String? notes;

  CartItem({
    required this.item,
    this.variant,
    this.addons = const [],
    this.combo = const [],
    this.quantity = 1,
    this.notes,
  });

  /// Same dish with the same choices and note is one line.
  String get lineKey {
    final addonIds = addons.map((a) => a.id).toList()..sort();
    final comboIds = combo.map((o) => o.id).toList()..sort();
    return '${item.id}_${variant?.id ?? 0}_${addonIds.join(",")}_${comboIds.join(",")}_${notes ?? ""}';
  }

  double get unitPrice =>
      (variant?.price ?? item.price) +
      addons.fold<double>(0, (sum, a) => sum + a.price) +
      combo.fold<double>(0, (sum, o) => sum + o.extraPrice);

  double get lineTotal => unitPrice * quantity;

  /// Chosen size, set menu dishes and add-ons, e.g. "Large, Fried egg".
  String get choices => [
        if (variant != null) variant!.title,
        ...combo.map((o) => o.title),
        ...addons.map((a) => a.title),
      ].join(', ');

  CartItem withQuantity(int q) =>
      CartItem(item: item, variant: variant, addons: addons, combo: combo, quantity: q, notes: notes);

  Map<String, dynamic> toApiJson() => {
        'item_id': item.id,
        'variant_id': variant?.id,
        'addon_ids': addons.map((a) => a.id).toList(),
        'combo_option_ids': combo.map((o) => o.id).toList(),
        'quantity': quantity,
        'notes': notes,
      };

  /// Rebuild a saved or past line against today's menu. Null when the dish is
  /// gone, sold out, or a chosen size or set menu dish no longer exists.
  static CartItem? fromMenu(
    List<MenuItemModel> menu, {
    required int itemId,
    int? variantId,
    List<int> addonIds = const [],
    List<int> comboOptionIds = const [],
    int quantity = 1,
    String? notes,
  }) {
    final item = menu.where((m) => m.id == itemId && !m.isSoldOut).firstOrNull;
    if (item == null) return null;
    final variant = item.variants.where((v) => v.id == variantId).firstOrNull;
    if (variant == null && item.variants.isNotEmpty) return null;
    final combo = [
      for (final g in item.comboGroups) ...g.options.where((o) => comboOptionIds.contains(o.id) && !o.isSoldOut),
    ];
    if (!item.comboGroups.every((g) => g.isComplete(combo.map((o) => o.id)))) return null;
    return CartItem(
      item: item,
      variant: variant,
      addons: item.addons.where((a) => addonIds.contains(a.id)).toList(),
      combo: combo,
      quantity: quantity,
      notes: notes,
    );
  }
}

/// Why a promo code gives nothing.
class PromoProblem {
  final String reason; // invalid | not_now | min_order | no_saving
  final double minOrderAmount;

  PromoProblem.fromJson(Map<String, dynamic> json)
      : reason = (json['reason'] ?? 'invalid').toString(),
        minOrderAmount = (json['min_order_amount'] as num?)?.toDouble() ?? 0;
}

/// Points on this order; [balance] is 0 until the customer signs in.
class QuotePoints {
  final int balance;
  final int minPoints;
  final int canUse;
  final double canUseDiscount;
  final int used;
  final double discount;
  final int toEarn;

  QuotePoints.fromJson(Map<String, dynamic> json)
      : balance = (json['balance'] as num?)?.toInt() ?? 0,
        minPoints = (json['min_points'] as num?)?.toInt() ?? 0,
        canUse = (json['can_use_points'] as num?)?.toInt() ?? 0,
        canUseDiscount = (json['can_use_discount'] as num?)?.toDouble() ?? 0,
        used = (json['points_used'] as num?)?.toInt() ?? 0,
        discount = (json['discount'] as num?)?.toDouble() ?? 0,
        toEarn = (json['points_to_earn'] as num?)?.toInt() ?? 0;
}

/// A discount on the bill, named after the restaurant's promotion.
class AppliedDiscount {
  final String title;
  final double amount;

  AppliedDiscount.fromJson(Map<String, dynamic> json)
      : title = (json['title'] ?? '').toString(),
        amount = (json['discount_amount'] as num?)?.toDouble() ?? 0;

  static List<AppliedDiscount> list(Object? raw) => ((raw as List?) ?? const [])
      .map((e) => AppliedDiscount.fromJson(e as Map<String, dynamic>))
      .where((d) => d.amount > 0)
      .toList();
}

class OrderQuote {
  final double subtotal;
  final double taxTotal;
  final double? distanceKm;
  final double deliveryFee;
  final bool deliverable;
  final List<AppliedDiscount> discounts;
  final double groupDiscount;
  final String? groupName;
  final String? promoCode;
  final PromoProblem? promoProblem;
  final QuotePoints? points;
  final double grandTotal;

  OrderQuote.fromJson(Map<String, dynamic> json)
      : subtotal = (json['subtotal'] as num?)?.toDouble() ?? 0,
        taxTotal = (json['tax_total'] as num?)?.toDouble() ?? 0,
        distanceKm = (json['distance_km'] as num?)?.toDouble(),
        deliveryFee = (json['delivery_fee'] as num?)?.toDouble() ?? 0,
        deliverable = json['deliverable'] != false,
        discounts = AppliedDiscount.list(json['applied_promotions']),
        groupDiscount = (json['group_discount'] as num?)?.toDouble() ?? 0,
        groupName = json['customer_group_name']?.toString(),
        promoCode = json['promo_code']?.toString(),
        promoProblem = json['promo_code_problem'] is Map<String, dynamic>
            ? PromoProblem.fromJson(json['promo_code_problem'] as Map<String, dynamic>)
            : null,
        points = json['points'] is Map<String, dynamic>
            ? QuotePoints.fromJson(json['points'] as Map<String, dynamic>)
            : null,
        grandTotal = (json['grand_total'] as num?)?.toDouble() ?? 0;
}
