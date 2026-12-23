import 'package:flutter_test/flutter_test.dart';
import 'package:restropro_staff_app/models/cart.dart';
import 'package:restropro_staff_app/models/menu.dart';

MenuItem item(double price, {String? taxType, double rate = 0, List<Addon> addons = const []}) => MenuItem.fromJson({
      'id': 1,
      'title': 'Item',
      'price': price,
      'tax_type': taxType,
      'tax_rate': rate,
      'addons': addons.map((a) => a.toJson()).toList(),
    });

void main() {
  test('exclusive tax is added on top, service charge on net', () {
    final t = Totals.compute([CartLine(item: item(10, taxType: 'exclusive', rate: 10), quantity: 2)], serviceChargePct: 5);
    expect(t.subtotal, 20);
    expect(t.tax, 2);
    expect(t.serviceCharge, 1);
    expect(t.total, 23);
  });

  test('inclusive tax is taken out of the price', () {
    final t = Totals.compute([CartLine(item: item(11, taxType: 'inclusive', rate: 10))]);
    expect(t.subtotal, 10);
    expect(t.tax, 1);
    expect(t.total, 11);
  });

  test('add-ons raise the unit price and discount is capped at net', () {
    final addon = Addon(id: 7, title: 'Cheese', price: 1.5);
    final line = CartLine(item: item(5, addons: [addon]), addons: [addon], quantity: 2);
    expect(line.unitPrice, 6.5);
    final t = Totals.compute([line], discount: 100);
    expect(t.discount, 13);
    expect(t.total, 0);
  });

  test('cart line payload carries what the server reads', () {
    final j = CartLine(item: item(5), quantity: 3, notes: 'no ice').toJson();
    expect(j['id'], 1);
    expect(j['quantity'], 3);
    expect(j['notes'], 'no ice');
    expect(j['recipeItems'], isA<List>());
    expect(j['addons_ids'], isEmpty);
  });

  test('promotion comes off after the manual discount, never below zero', () {
    final t = Totals.compute([CartLine(item: item(10), quantity: 2)],
        discount: 5, promo: 30);
    expect(t.discount, 5);
    expect(t.promo, 15);
    expect(t.total, 0);
  });

  test('open item and low stock read from the item map', () {
    final o = MenuItem.openItem(99, 'Cake service', 7.5);
    final j = CartLine(item: o).toJson();
    expect(j['id'], 99);
    expect(j['custom_title'], 'Cake service');
    expect(j['price'], 7.5);
    final low = MenuItem.fromJson({
      'id': 2,
      'title': 'Latte',
      'price': 4,
      'recipeItems': [
        {'variant_id': 0, 'addon_id': 0, 'current_quantity': '9', 'min_quantity_threshold': '10', 'recipe_quantity': '1'},
        {'variant_id': 0, 'addon_id': 0, 'current_quantity': '100', 'min_quantity_threshold': '5', 'recipe_quantity': '20'},
      ],
    });
    expect(low.lowStockLeft, 5);
    expect(item(3).lowStockLeft, isNull);
  });

  test('course and seat travel on the line and keep lines apart', () {
    final a = CartLine(item: item(5), course: 2, seat: 3);
    final b = CartLine(item: item(5), course: 1);
    expect(a.sameAs(b), isFalse);
    expect(a.toJson()['course'], 2);
    expect(a.toJson()['seat'], 3);
    expect(b.toJson().containsKey('seat'), isFalse);
    expect(a.copy().seat, 3);
  });
}
