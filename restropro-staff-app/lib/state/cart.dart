import 'package:flutter/foundation.dart';

import '../models/cart.dart';
import '../models/menu.dart';

enum DiningType { dinein, takeaway, delivery }

extension DiningTypeLabel on DiningType {
  String get label => switch (this) {
        DiningType.dinein => 'Dine-in',
        DiningType.takeaway => 'Takeaway',
        DiningType.delivery => 'Delivery',
      };
}

/// The ticket being built on the order screen.
class Cart extends ChangeNotifier {
  final List<CartLine> lines = [];
  DiningType dining = DiningType.dinein;
  StoreTable? table;
  int guests = 0;
  double discount = 0;

  bool get isEmpty => lines.isEmpty;
  int get count => lines.fold(0, (s, l) => s + l.quantity);

  void add(CartLine line) {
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

  void setNotes(CartLine line, String notes) {
    line.notes = notes.trim();
    notifyListeners();
  }

  void setDining(DiningType d) {
    dining = d;
    if (d != DiningType.dinein) table = null;
    notifyListeners();
  }

  void setTable(StoreTable? t) {
    table = t;
    if (t != null) dining = DiningType.dinein;
    notifyListeners();
  }

  void setDiscount(double d) {
    discount = d < 0 ? 0 : d;
    notifyListeners();
  }

  void clear() {
    lines.clear();
    discount = 0;
    guests = 0;
    notifyListeners();
  }

  Totals totals(double serviceChargePct) =>
      Totals.compute(lines, serviceChargePct: serviceChargePct, discount: discount);
}
