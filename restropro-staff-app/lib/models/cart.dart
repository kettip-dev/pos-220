import '../core/money.dart';
import 'menu.dart';

class CartLine {
  CartLine({
    required this.item,
    this.variant,
    List<Addon>? addons,
    this.quantity = 1,
    this.notes = '',
    this.adjust,
    this.adjustedUnitPrice,
    this.course = 1,
    this.seat,
  }) : addons = addons ?? [];

  /// Dine-in course (1-4) and seat number, as on the web ticket.
  int course;
  int? seat;

  /// Comp / discount approved by the server (POST /pos/line-adjustments/authorize):
  /// {type, approval, original_price, reason_code, discount_type, discount_value}.
  Map<String, dynamic>? adjust;
  double? adjustedUnitPrice;

  final MenuItem item;
  final Variant? variant;
  final List<Addon> addons;
  int quantity;
  String notes;

  /// Unit price: variant (or base) price plus add-ons, as the web POS does.
  double get basePrice =>
      (variant?.price ?? item.price) + addons.fold(0.0, (s, a) => s + a.price);

  double get unitPrice => adjustedUnitPrice ?? basePrice;

  CartLine copy() => CartLine(
      item: item,
      variant: variant,
      addons: [...addons],
      quantity: quantity,
      notes: notes,
      course: course,
      seat: seat);

  double get lineTotal => unitPrice * quantity;

  String get optionsLabel => [
        if (variant != null) variant!.title,
        ...addons.map((a) => '+ ${a.title}'),
      ].join(', ');

  bool sameAs(CartLine o) =>
      adjust == null &&
      o.adjust == null &&
      o.item.id == item.id &&
      o.variant?.id == variant?.id &&
      o.notes == notes &&
      o.course == course &&
      o.seat == seat &&
      (o.addons.map((a) => a.id).toList()..sort()).join(',') ==
          (addons.map((a) => a.id).toList()..sort()).join(',');

  /// Shape expected by /pos/create-order and /pos/create-order-and-invoice.
  Map<String, dynamic> toJson() => {
        ...item.raw,
        'recipeItems': item.raw['recipeItems'] ?? [],
        'price': unitPrice,
        'quantity': quantity,
        'notes': notes.isEmpty ? null : notes,
        'variant_id': variant?.id,
        'variant': variant == null
            ? null
            : {
                'id': variant!.id,
                'title': variant!.title,
                'price': variant!.price
              },
        'addons_ids': addons.map((a) => a.id).toList(),
        'addons': addons.map((a) => a.toJson()).toList(),
        if (adjust != null) 'adjust': adjust,
        'course': course,
        if (seat != null) 'seat': seat,
      };
}

class Totals {
  Totals({
    required this.subtotal,
    required this.tax,
    required this.serviceCharge,
    required this.discount,
    required this.total,
    this.promo = 0,
  });
  final double promo;
  final double subtotal;
  final double tax;
  final double serviceCharge;
  final double discount;
  final double total;

  /// Same maths as POSPage.calculateOrderSummary: tax per line by the item's
  /// tax type, an optional discount on the net amount, then service charge %.
  static Totals compute(List<CartLine> lines,
      {double serviceChargePct = 0,
      double discount = 0,
      double discountPercent = 0,
      double promo = 0}) {
    double net = 0, tax = 0, payable = 0;
    for (final l in lines) {
      final price = l.lineTotal;
      final rate = l.item.taxRate;
      if (l.item.taxType == 'exclusive') {
        final t = price * rate / 100;
        tax += t;
        net += price;
        payable += price + t;
      } else if (l.item.taxType == 'inclusive') {
        final t = price - (price * (100 / (100 + rate)));
        tax += t;
        net += price - t;
        payable += price;
      } else {
        net += price;
        payable += price;
      }
    }
    final d = (discountPercent > 0
            ? net * discountPercent.clamp(0, 100) / 100
            : discount)
        .clamp(0, net)
        .toDouble();
    final pd = promo.clamp(0, (net - d).clamp(0, net)).toDouble();
    payable = (payable - d - pd).clamp(0, double.infinity).toDouble();
    final sc = serviceChargePct > 0 ? net * serviceChargePct / 100 : 0.0;
    payable += sc;
    return Totals(
      subtotal: round2(net),
      tax: round2(tax),
      serviceCharge: round2(sc),
      discount: round2(d),
      promo: round2(pd),
      total: round2(payable),
    );
  }
}
