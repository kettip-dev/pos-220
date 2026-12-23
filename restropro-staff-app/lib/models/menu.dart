import '../core/money.dart';
import '../l10n/l10n.dart';

class MenuCategory {
  MenuCategory({required this.id, required this.title});
  final int id;
  final String title;
  factory MenuCategory.fromJson(Map<String, dynamic> j) =>
      MenuCategory(id: toInt(j['id']), title: (j['title'] ?? '').toString());
}

class Variant {
  Variant({required this.id, required this.title, required this.price});
  final int id;
  final String title;
  final double price;
  factory Variant.fromJson(Map<String, dynamic> j) => Variant(
      id: toInt(j['id']),
      title: (j['title'] ?? '').toString(),
      price: toDouble(j['price']));
}

class Addon {
  Addon({required this.id, required this.title, required this.price});
  final int id;
  final String title;
  final double price;
  factory Addon.fromJson(Map<String, dynamic> j) => Addon(
      id: toInt(j['id']),
      title: (j['title'] ?? '').toString(),
      price: toDouble(j['price']));
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'price': price};
}

class MenuItem {
  MenuItem({
    required this.raw,
    required this.id,
    required this.title,
    required this.price,
    required this.categoryId,
    required this.image,
    required this.taxRate,
    required this.taxType,
    required this.isSoldOut,
    required this.isEnabled,
    required this.variants,
    required this.addons,
  });

  /// The item exactly as /pos/init returned it. The server re-reads fields
  /// such as `recipeItems` and station ids from each cart line, so lines are
  /// built from this map.
  final Map<String, dynamic> raw;
  final int id;
  final String title;
  final double price;
  final int? categoryId;
  final String? image;
  final double taxRate;
  final String? taxType;
  final bool isSoldOut;
  final bool isEnabled;
  final List<Variant> variants;
  final List<Addon> addons;

  bool get hasOptions => variants.isNotEmpty || addons.isNotEmpty;

  /// Like the web tile's "Low stock" badge: how many portions the base
  /// recipe can still make, when an ingredient is at or under its minimum.
  /// Null when stock is fine or the item has no recipe.
  int? get lowStockLeft {
    final r = ((raw['recipeItems'] as List?) ?? [])
        .whereType<Map>()
        .where((e) => toInt(e['variant_id']) == 0 && toInt(e['addon_id']) == 0)
        .toList();
    if (r.isEmpty) return null;
    final low = r.any((e) =>
        toDouble(e['current_quantity']) <=
        toDouble(e['min_quantity_threshold']));
    if (!low) return null;
    int? least;
    for (final e in r) {
      final need = toDouble(e['recipe_quantity']);
      final n = (toDouble(e['current_quantity']) / (need > 0 ? need : 1))
          .floor()
          .clamp(0, 99999);
      if (least == null || n < least) least = n;
    }
    return least;
  }

  /// A line for something not on the menu, sold on the store's hidden
  /// "Open item" row (id from /pos/init openItemId), like the web POS.
  factory MenuItem.openItem(int openItemId, String title, double price) =>
      MenuItem.fromJson({
        'id': openItemId,
        'title': title,
        'custom_title': title,
        'price': price,
        'is_open_item': true,
        'recipeItems': <dynamic>[],
        'addons': <dynamic>[],
        'variants': <dynamic>[],
      });

  factory MenuItem.fromJson(Map<String, dynamic> j) => MenuItem(
        raw: j,
        id: toInt(j['id']),
        title: (j['title'] ?? '').toString(),
        price: toDouble(j['price']),
        categoryId: j['category_id'] == null ? null : toInt(j['category_id']),
        image: j['image']?.toString(),
        taxRate: toDouble(j['tax_rate']),
        taxType: j['tax_type']?.toString(),
        isSoldOut: toInt(j['is_sold_out']) == 1,
        isEnabled: j['is_enabled'] == null || toInt(j['is_enabled']) == 1,
        variants: ((j['variants'] as List?) ?? [])
            .map((e) => Variant.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        addons: ((j['addons'] as List?) ?? [])
            .map((e) => Addon.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class PaymentType {
  PaymentType(
      {required this.id,
      required this.title,
      required this.isCash,
      required this.isSpecial,
      this.isGiftCard = false,
      this.isRoomCharge = false});
  final bool isRoomCharge;
  final int id;
  final bool isGiftCard;
  final String title;
  final bool isCash;

  /// Gift card / charge-to-room need extra steps the web POS handles.
  final bool isSpecial;

  factory PaymentType.fromJson(Map<String, dynamic> j) => PaymentType(
        id: toInt(j['id']),
        title: (j['title'] ?? '').toString(),
        isCash: toInt(j['is_cash']) == 1,
        isSpecial:
            toInt(j['is_gift_card']) == 1 || toInt(j['is_room_charge']) == 1,
        isGiftCard: toInt(j['is_gift_card']) == 1,
        isRoomCharge: toInt(j['is_room_charge']) == 1,
      );
}

class StoreTable {
  StoreTable({required this.id, required this.title, this.floor, this.seats});
  final int id;
  final String title;
  final String? floor;
  final int? seats;
  factory StoreTable.fromJson(Map<String, dynamic> j) => StoreTable(
        id: toInt(j['id']),
        title: (j['table_title'] ?? j['title'] ?? tr('Table')).toString(),
        floor: j['floor']?.toString(),
        seats:
            j['seating_capacity'] == null ? null : toInt(j['seating_capacity']),
      );
}
