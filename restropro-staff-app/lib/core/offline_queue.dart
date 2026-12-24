import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'money.dart';

/// Orders taken while the server could not be reached. Each keeps the exact
/// request body, including its clientOrderId, so a retry after a lost reply
/// can never create a second order: the server answers with the first one.
class OfflineQueue {
  OfflineQueue._();
  static final instance = OfflineQueue._();

  @visibleForTesting
  OfflineQueue.forTest();

  /// An order the server answers with a plain error (500) is tried this many
  /// times before staff are asked to look at it.
  static const maxTries = 5;

  static const _key = 'offline_orders_v1';
  static const _failedKey = 'offline_orders_failed_v1';

  /// Waiting orders, for the "offline" banner.
  final ValueNotifier<int> pending = ValueNotifier(0);

  /// Orders the server refused when they were finally sent (e.g. an item
  /// was deleted). They stay here, with everything needed to send them again,
  /// until they go through or somebody removes them one by one.
  final ValueNotifier<List<Map<String, dynamic>>> failed = ValueNotifier([]);

  final ValueNotifier<bool> syncing = ValueNotifier(false);

  List<Map<String, dynamic>> _items = [];
  bool _loaded = false;
  Timer? _timer;
  Api? _api;

  Future<void> _load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    List<Map<String, dynamic>> read(String k) =>
        ((jsonDecode(p.getString(k) ?? '[]') as List)
            .map((e) => Map<String, dynamic>.from(e as Map))).toList();
    _items = read(_key);
    failed.value = read(_failedKey);
    pending.value = _items.length;
    _loaded = true;
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_key, jsonEncode(_items));
    await p.setString(_failedKey, jsonEncode(failed.value));
    pending.value = _items.length;
  }

  /// Keep an order to send later. [label] is what staff see ("T4 · 3 items").
  Future<void> add(String path, Map<String, dynamic> body, String label) async {
    await _load();
    _items.add({
      'path': path,
      'body': body,
      'label': label,
      'at': DateTime.now().toIso8601String(),
    });
    await _save();
  }

  /// Start retrying every [every] while signed in.
  Future<void> start(Api api,
      {Duration every = const Duration(seconds: 15)}) async {
    _api = api;
    await _load();
    _timer?.cancel();
    _timer = Timer.periodic(every, (_) => flush());
    unawaited(flush());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  static String _idOf(Map<String, dynamic> item) =>
      '${(item['body'] as Map?)?['clientOrderId'] ?? item['at']}';

  /// Put one refused order back in the queue and send it now. It keeps its
  /// clientOrderId, so it can never become a second order.
  Future<void> retryFailed(Map<String, dynamic> item) async {
    await _load();
    if (!failed.value.any((f) => _idOf(f) == _idOf(item))) return;
    _dropFailed(item);
    _items.add({...item}
      ..remove('error')
      ..remove('tries'));
    await _save();
    await flush();
  }

  /// Remove one refused order for good. The caller asks for a manager first
  /// when money was taken.
  Future<void> removeFailed(Map<String, dynamic> item) async {
    await _load();
    _dropFailed(item);
    await _save();
  }

  void _dropFailed(Map<String, dynamic> item) => failed.value =
      failed.value.where((f) => _idOf(f) != _idOf(item)).toList();

  /// Send waiting orders oldest first. Stops while the server cannot be
  /// reached, is restarting, or wants staff to sign in again.
  Future<int> flush() async {
    final api = _api;
    if (api == null || syncing.value) return 0;
    await _load();
    if (_items.isEmpty) return 0;
    syncing.value = true;
    var sent = 0;
    try {
      while (_items.isNotEmpty) {
        final item = _items.first;
        try {
          await api.post(item['path'] as String, item['body']);
          _items.remove(item);
          sent++;
        } on ApiException catch (e) {
          if (e.isTemporary || e.statusCode == 401) break;
          final tries = toInt(item['tries']) + 1;
          if (e.isUncertain && tries < maxTries) {
            item['tries'] = tries;
            await _save();
            break;
          }
          // Refused: keep it for staff to retry instead of trying forever.
          _items.remove(item);
          failed.value = [
            ...failed.value,
            {...item, 'error': e.message},
          ];
        }
        await _save();
      }
    } finally {
      syncing.value = false;
    }
    return sent;
  }

  @visibleForTesting
  void attach(Api api) => _api = api;
}

/// What staff need to recognise a saved order.
class SavedOrder {
  SavedOrder(this.item);
  final Map<String, dynamic> item;

  Map<String, dynamic> get _body =>
      Map<String, dynamic>.from(item['body'] as Map? ?? {});

  String get label => '${item['label'] ?? ''}';
  String get error => '${item['error'] ?? ''}';
  DateTime? get at => DateTime.tryParse('${item['at']}');

  /// Money was already taken for this order.
  bool get isPaid => '${item['path']}'.endsWith('create-order-and-invoice');

  double get total {
    if (isPaid) return toDouble(_body['total']);
    return round2(_lines.fold(
        0.0, (s, l) => s + toDouble(l['price']) * toInt(l['quantity'])));
  }

  List<Map> get _lines =>
      ((_body['cart'] as List?) ?? []).whereType<Map>().toList();

  List<String> get items =>
      [for (final l in _lines) '${toInt(l['quantity'])}× ${l['title'] ?? ''}'];
}
