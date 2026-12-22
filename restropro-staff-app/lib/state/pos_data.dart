import 'package:flutter/foundation.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../models/menu.dart';

/// Menu, tables, payment types and store settings from GET /pos/init.
class PosData extends ChangeNotifier {
  PosData(this.api);
  final Api api;

  bool loading = false;
  String? error;
  List<MenuCategory> categories = [];
  List<MenuItem> items = [];
  List<PaymentType> paymentTypes = [];
  List<StoreTable> tables = [];
  List<Map<String, dynamic>> printers = [];

  /// Kitchen stations (id, name, printer_id) for routing kitchen tickets.
  List<Map<String, dynamic>> stations = [];

  /// print_settings row (header, footer, cash_drawer_kick, ...).
  Map<String, dynamic> printSettings = {};
  double serviceChargePct = 0;
  String currency = '\$';
  double usdToKhr = 4100;
  String storeName = '';
  String? storeAddress;
  String? storePhone;
  bool kitchenEnabled = true;

  /// Store setting pos_payment_mode: flexible, prepaid (pay first) or
  /// postpaid (send to kitchen, pay later from Orders / Tables).
  String paymentMode = 'flexible';
  bool get prepaidOnly => paymentMode == 'prepaid';
  bool get postpaidOnly => paymentMode == 'postpaid';

  /// This cashier's favourite items (GET /pos/favorites).
  List<int> favoriteIds = [];

  /// Hidden menu row used to sell open items (null if the server has none).
  int? openItemId;

  /// Room Service shows only when the hotel PMS integration is on.
  bool roomServiceEnabled = false;

  /// "Often with": item id -> items often ordered with it, best first.
  Map<int, List<int>> upsellPairs = {};
  String? _imageBase;

  bool get isLoaded => items.isNotEmpty || categories.isNotEmpty;
  Money get money => Money(currency);

  Future<void> load({bool force = false}) async {
    if (loading || (isLoaded && !force)) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final d = Map<String, dynamic>.from(await api.get('/pos/init'));
      categories = ((d['categories'] as List?) ?? [])
          .map((e) => MenuCategory.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      items = ((d['menuItems'] as List?) ?? [])
          .map((e) => MenuItem.fromJson(Map<String, dynamic>.from(e)))
          .where((i) => i.isEnabled)
          .toList();
      paymentTypes = ((d['paymentTypes'] as List?) ?? [])
          .map((e) => PaymentType.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      tables = ((d['storeTables'] as List?) ?? [])
          .map((e) => StoreTable.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      printers = ((d['printerConfigs'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      printSettings = d['printSettings'] is Map
          ? Map<String, dynamic>.from(d['printSettings'])
          : {};
      try {
        final ks = await api.get('/kitchen-stations');
        stations = ((ks is Map ? ks['stations'] : ks) as List? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } catch (_) {
        stations = [];
      }
      serviceChargePct = toDouble(d['serviceCharge']);
      final s = Map<String, dynamic>.from(d['storeSettings'] ?? {});
      // Stores may save a code ("USD") instead of a symbol.
      final cur = (s['currency'] ?? '\$').toString().trim();
      currency = switch (cur.toUpperCase()) {
        'USD' || 'US\$' || '' => '\$',
        'KHR' || 'RIEL' => '៛',
        _ => cur,
      };
      usdToKhr = toDouble(s['exchange_rate_usd_to_khr']) > 0
          ? toDouble(s['exchange_rate_usd_to_khr'])
          : 4100;
      storeName = (s['store_name'] ?? '').toString();
      storeAddress = s['address']?.toString();
      storePhone = s['phone']?.toString();
      kitchenEnabled =
          !(s['is_kitchen_enabled'] == 0 || s['is_kitchen_enabled'] == false);
      paymentMode = (s['pos_payment_mode'] ?? s['posPaymentMode'] ?? 'flexible')
          .toString();
      openItemId = d['openItemId'] == null ? null : toInt(d['openItemId']);
      try {
        final pms = await api.get('/pms/settings');
        final ps = pms is Map ? (pms['settings'] ?? pms) : null;
        roomServiceEnabled = ps is Map && toInt(ps['is_enabled']) == 1;
      } catch (_) {
        roomServiceEnabled = false;
      }
      try {
        final u = await api.get('/pos/upsell-pairs');
        final p = (u is Map ? u['pairs'] : null);
        upsellPairs = {
          if (p is Map)
            for (final e in p.entries)
              toInt(e.key): ((e.value as List?) ?? [])
                  .map((x) => toInt(x is Map ? x['id'] : x))
                  .toList()
        };
      } catch (_) {
        upsellPairs = {};
      }
      try {
        final f = await api.get('/pos/favorites');
        favoriteIds = ((f is Map ? f['menuItemIds'] : null) as List? ?? [])
            .map((e) => toInt(e))
            .toList();
      } on ApiException {
        favoriteIds = [];
      }
      final img = d['imageStorageConfig'];
      final pub = img is Map ? img['publicUrl']?.toString() : null;
      _imageBase = (pub != null && pub.isNotEmpty)
          ? pub.replaceAll(RegExp(r'/+$'), '')
          : null;
    } on ApiException catch (e) {
      error = e.message;
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> toggleFavorite(int itemId) async {
    final next = [...favoriteIds];
    next.contains(itemId) ? next.remove(itemId) : next.add(itemId);
    final before = favoriteIds;
    favoriteIds = next;
    notifyListeners();
    try {
      await api.put('/pos/favorites', {'menuItemIds': next});
    } on ApiException {
      favoriteIds = before;
      notifyListeners();
      rethrow;
    }
  }

  String? imageUrl(String? path) {
    if (path == null || path.trim().isEmpty) return null;
    if (path.startsWith('http')) return path;
    final clean = path.startsWith('/') ? path.substring(1) : path;
    if (_imageBase != null) return '$_imageBase/$clean';
    return clean.startsWith('public/')
        ? '${api.baseUrl}/$clean'
        : '${api.publicBase}/$clean';
  }

  /// Receipt printer, picked like the web: the default one, else the first.
  Map<String, dynamic>? get defaultPrinter {
    if (printers.isEmpty) return null;
    return printers.firstWhere((p) => toInt(p['is_default']) == 1,
        orElse: () => printers.first);
  }

  /// Kitchen printer for a station, like the web's printKotDirectTcp: the
  /// station's printer, else the KOT printer, else the default printer.
  Map<String, dynamic>? kitchenPrinter(int? stationId) {
    if (printers.isEmpty) return null;
    if (stationId != null && stationId > 0) {
      final st = stations.where((s) => toInt(s['id']) == stationId).firstOrNull;
      final pid = st == null ? 0 : toInt(st['printer_id']);
      final byStation =
          printers.where((p) => pid > 0 && toInt(p['id']) == pid).firstOrNull ??
              printers
                  .where((p) => toInt(p['station_id']) == stationId)
                  .firstOrNull;
      if (byStation != null) return byStation;
    }
    return printers.where((p) => toInt(p['is_kot_printer']) == 1).firstOrNull ??
        defaultPrinter;
  }

  String stationName(int? id) {
    if (id == null || id <= 0) return 'Kitchen';
    final st = stations.where((s) => toInt(s['id']) == id).firstOrNull;
    return (st?['name'] ?? st?['title'] ?? 'Kitchen').toString();
  }
}
