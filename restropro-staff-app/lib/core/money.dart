import 'package:intl/intl.dart';

double toDouble(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

int toInt(dynamic v) {
  if (v == null) return 0;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}

/// Rounds to cents so totals sent to the server match what the screen shows.
double round2(double v) => (v * 100).roundToDouble() / 100;

class Money {
  Money(this.symbol);
  final String symbol;

  String format(num value) {
    final f = NumberFormat('#,##0.00');
    return '$symbol${f.format(value)}';
  }

  String khr(num value) => '៛${NumberFormat('#,##0').format(value)}';
}
