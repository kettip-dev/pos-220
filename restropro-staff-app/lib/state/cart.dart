import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../l10n/l10n.dart';

import '../models/cart.dart';
import '../models/menu.dart';
import '../models/pos_extras.dart';

enum DiningType { dinein, takeaway, delivery, roomservice }

extension DiningTypeLabel on DiningType {
  String get label => switch (this) {
        DiningType.dinein => tr('Dine-in'),
        DiningType.takeaway => tr('Takeaway'),
        DiningType.delivery => tr('Delivery'),
        DiningType.roomservice => tr('Room Service'),
      };
}

/// The ticket being built on the order screen.
class Cart extends ChangeNotifier {
  final List<CartLine> lines = [];

  /// One id for this exact ticket. Sending it again after an error uses the
  /// same id, so the server cannot make a second order; any change to the
  /// ticket starts a new one.
  String get saleId => _saleId ??= const Uuid().v4();
  String? _saleId;

  @override
  void notifyListeners() {
    _saleId = null;
    super.notifyListeners();
  }

  DiningType dining = DiningType.dinein;
  StoreTable? table;
  int guests = 0;
  double discount = 0;

  /// true: [discount] is a percentage of the net amount; false: a fixed amount.
  bool discountPercent = false;
  Customer? customer;

  /// Promotions, as the server's /promotions/evaluate worked them out.
  String couponCode = '';
  List<Map<String, dynamic>> appliedPromotions = [];
  List<Map<String, dynamic>> eligiblePromotions = [];
  double promoDiscount = 0;

  /// Changes whenever something that affects promotions changes.
  String get promoKey =>
      '${dining.name}|$couponCode|${lines.map((l) => '${l.item.id}:${l.unitPrice}:${l.quantity}').join(',')}';

  void setCoupon(String code) {
    couponCode = code.trim().toUpperCase();
    notifyListeners();
  }

  void setPromotions(List<Map<String, dynamic>> applied, double total,
      List<Map<String, dynamic>> eligible) {
    appliedPromotions = applied;
    promoDiscount = total;
    eligiblePromotions = eligible;
    notifyListeners();
  }

  bool get isEmpty => lines.isEmpty;
  int get count => lines.fold(0, (s, l) => s + l.quantity);

  /// Room Service: the guest room the order goes to.
  RoomInfo? room;

  /// Courses (dine-in, when turned on in POS Layout): new lines go to
  /// [activeCourse]; later courses are held until fired.
  bool coursesOn = false;
  int activeCourse = 1;
  bool holdLater = true;
  bool get usesCourses => coursesOn && dining == DiningType.dinein;

  void setActiveCourse(int c) {
    activeCourse = c;
    notifyListeners();
  }

  void setHoldLater(bool v) {
    holdLater = v;
    notifyListeners();
  }

  void setCourse(CartLine line, int c) {
    line.course = c;
    notifyListeners();
  }

  void setSeat(CartLine line, int? seat) {
    line.seat = seat;
    notifyListeners();
  }

  void setRoom(RoomInfo? r) {
    room = r;
    if (r != null) {
      dining = DiningType.roomservice;
      table = null;
    }
    notifyListeners();
  }

  void add(CartLine line) {
    if (usesCourses) line.course = activeCourse;
    final existing = lines.where((l) => l.sameAs(line)).firstOrNull;
    if (existing != null) {
      existing.quantity += line.quantity;
    } else {
      lines.add(line);
    }
    notifyListeners();
  }

  void setQty(CartLine line, int qty) {
    if (qty <= 0) {
      lines.remove(line);
    } else {
      line.quantity = qty;
    }
    notifyListeners();
  }

  void remove(CartLine line) {
    lines.remove(line);
    notifyListeners();
  }

  void duplicate(CartLine line) {
    lines.insert(lines.indexOf(line) + 1, line.copy());
    notifyListeners();
  }

  void setAdjust(CartLine line, Map<String, dynamic>? adjust, double? price) {
    line.adjust = adjust;
    line.adjustedUnitPrice = price;
    notifyListeners();
  }

  void setGuests(int g) {
    guests = g < 0 ? 0 : g;
    notifyListeners();
  }

  void setNotes(CartLine line, String notes) {
    line.notes = notes.trim();
    notifyListeners();
  }

  void setDining(DiningType d) {
    dining = d;
    if (d != DiningType.dinein) table = null;
    if (d != DiningType.roomservice) room = null;
    notifyListeners();
  }

  void setTable(StoreTable? t) {
    table = t;
    if (t != null) dining = DiningType.dinein;
    notifyListeners();
  }

  void setDiscount(double d, {bool percent = false}) {
    discountPercent = percent;
    discount = d < 0 ? 0 : (percent && d > 100 ? 100 : d);
    notifyListeners();
  }

  void setCustomer(Customer? c) {
    customer = c;
    notifyListeners();
  }

  /// Replace everything (recalling a held order).
  void load(
      {required List<CartLine> newLines,
      required DiningType newDining,
      StoreTable? newTable,
      Customer? newCustomer,
      double newDiscount = 0,
      bool percent = false}) {
    lines
      ..clear()
      ..addAll(newLines);
    dining = newDining;
    table = newTable;
    customer = newCustomer;
    discount = newDiscount;
    discountPercent = percent;
    notifyListeners();
  }

  void clear() {
    lines.clear();
    discount = 0;
    discountPercent = false;
    customer = null;
    guests = 0;
    couponCode = '';
    appliedPromotions = [];
    promoDiscount = 0;
    room = null;
    activeCourse = 1;
    notifyListeners();
  }

  Totals totals(double serviceChargePct) => Totals.compute(lines,
      serviceChargePct: serviceChargePct,
      discount: discountPercent ? 0 : discount,
      discountPercent: discountPercent ? discount : 0,
      promo: promoDiscount);
}
