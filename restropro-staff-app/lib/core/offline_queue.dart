import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Orders taken while the server could not be reached. Each keeps the exact
/// request body, including its clientOrderId, so a retry after a lost reply
/// can never create a second order: the server answers with the first one.
class OfflineQueue {
  OfflineQueue._();
  static final instance = OfflineQueue._();

  static const _key = 'offline_orders_v1';
  static const _failedKey = 'offline_orders_failed_v1';

  /// Waiting orders, for the "offline" banner.
  final ValueNotifier<int> pending = ValueNotifier(0);

  /// Orders the server refused when they were finally sent (e.g. an item
  /// was deleted). Shown so staff can redo them by hand.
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

  Future<void> dismissFailed() async {
    failed.value = [];
    await _save();
  }

  /// Send waiting orders oldest first. Stops at the first network error so
  /// the order stays the same as they were taken.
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
          _items.removeAt(0);
          sent++;
        } on ApiException catch (e) {
          if (e.statusCode == null) break; // still offline
          // Refused for good: keep it visible instead of retrying forever.
          _items.removeAt(0);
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
}
