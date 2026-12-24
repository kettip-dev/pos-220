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

/// How cash change is handed back in a store that takes dollars and riel.
enum ChangeMode { mixed, riel, dollars }

/// Splits [change] (in dollars) into what leaves the drawer per currency.
/// Riel is rounded to the nearest 100, the smallest note in use.
({double usd, double khr}) splitChange(
    double change, double rate, ChangeMode mode) {
  if (change <= 0.004 || rate <= 0) return (usd: 0, khr: 0);
  if (mode == ChangeMode.dollars) return (usd: round2(change), khr: 0);
  final whole =
      mode == ChangeMode.mixed ? (change + 0.001).floorToDouble() : 0.0;
  final khr = ((change - whole) * rate / 100).round() * 100.0;
  return (usd: whole, khr: khr < 0 ? 0 : khr);
}

class Money {
  Money(this.symbol);
  final String symbol;

  String format(num value) {
    final f = NumberFormat('#,##0.00');
    return '$symbol${f.format(value)}';
  }

  /// "$3.00 + ៛2,100", leaving out a currency that is not used.
  String change(double usd, double khrPart) => [
        if (usd > 0) format(usd),
        if (khrPart > 0) khr(khrPart),
      ].join(' + ');

  String khr(num value) => '៛${NumberFormat('#,##0').format(value)}';
}
