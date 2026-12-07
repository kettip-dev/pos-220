import 'store_models.dart';

class CartItem {
  final String lineKey;
  final MenuItemModel item;
  final MenuVariant? variant;
  final List<MenuAddon> addons;
  final int quantity;
  final String? notes;

  CartItem({
    required this.lineKey,
    required this.item,
    this.variant,
    this.addons = const [],
    this.quantity = 1,
    this.notes,
  });

  double get unitPrice {
    final base = variant?.price ?? item.price;
    final addonsTotal = addons.fold<double>(0, (sum, a) => sum + a.price);
    return base + addonsTotal;
  }

  double get lineTotal => unitPrice * quantity;

  CartItem copyWith({int? quantity, String? notes}) => CartItem(
        lineKey: lineKey,
        item: item,
        variant: variant,
        addons: addons,
        quantity: quantity ?? this.quantity,
        notes: notes ?? this.notes,
      );

  Map<String, dynamic> toApiJson() => {
        'item_id': item.id,
        'variant_id': variant?.id,
        'addon_ids': addons.map((a) => a.id).toList(),
        'quantity': quantity,
        'notes': notes,
      };
}

class OrderQuote {
  final String fulfillmentType;
  final double subtotal;
  final double taxTotal;
  final double? distanceKm;
  final double deliveryFee;
  final bool deliverable;
  final String? deliveryError;
  final double grandTotal;

  OrderQuote({
    required this.fulfillmentType,
    required this.subtotal,
    required this.taxTotal,
    required this.distanceKm,
    required this.deliveryFee,
    required this.deliverable,
    required this.deliveryError,
    required this.grandTotal,
  });

  factory OrderQuote.fromJson(Map<String, dynamic> json) => OrderQuote(
        fulfillmentType: (json['fulfillment_type'] ?? 'pickup').toString(),
        subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
        taxTotal: (json['tax_total'] as num?)?.toDouble() ?? 0,
        distanceKm: (json['distance_km'] as num?)?.toDouble(),
        deliveryFee: (json['delivery_fee'] as num?)?.toDouble() ?? 0,
        deliverable: json['deliverable'] != false,
        deliveryError: json['delivery_error']?.toString(),
        grandTotal: (json['grand_total'] as num?)?.toDouble() ?? 0,
      );
}
