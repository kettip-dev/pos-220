import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import '../widgets/loading.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../l10n/l10n.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import '../widgets/staff_pin.dart';

/// Kitchen screen for a spare tablet: open tickets from GET /kitchen.
/// Tap an item to move it New → Cooking → Ready; "All ready" finishes the
/// ticket. Waiters see "food ready" on their Tables page as before.
class KitchenScreen extends StatefulWidget {
  const KitchenScreen({super.key});

  @override
  State<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends State<KitchenScreen> {
  static const _soft = Color(0xFFF1F5F9);
  static const _ink = Color(0xFF0F172A);
  static const _slate = Color(0xFF64748B);
  static const _green = Color(0xFF44A13D);
  static const _blue = Color(0xFF2563EB);
  static const _amber = Color(0xFFEA580C);

  List<Map<String, dynamic>> _orders = [];
  String? _error;
  bool _loading = true;
  int? _station; // null = all stations
  bool _showReady = false;
  Timer? _timer;
  final _known = <int>{};
  bool _first = true;
  final _busy = <int>{};
  final _player = AudioPlayer();

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      setState(() => _station = p.getInt('kitchen_station'));
      _load();
    });
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _player.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await context.read<StaffApi>().api.get('/kitchen',
          query: {if (_station != null) 'stationId': _station});
      final list = (r is List ? r : const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      list.sort((a, b) => '${a['date']}'.compareTo('${b['date']}'));
      final ids = list.map((o) => toInt(o['id'])).toSet();
      final fresh = ids.difference(_known);
      _known.addAll(ids);
      if (!_first && fresh.isNotEmpty) {
        _player.play(AssetSource('sounds/request.wav')).catchError((_) {});
      }
      _first = false;
      if (!mounted) return;
      setState(() {
        _orders = list;
        _error = null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.statusCode == 403
            ? tr('This account needs the Kitchen permission.')
            : e.message;
        _loading = false;
      });
    }
  }

  List<Map<String, dynamic>> _items(Map<String, dynamic> o) =>
      ((o['items'] as List?) ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((i) => i['status'] != 'cancelled')
          .where((i) =>
              _station == null || toInt(i['kitchen_station_id']) == _station)
          .toList();

  bool _done(Map<String, dynamic> i) =>
      i['status'] == 'completed' || i['status'] == 'delivered';

  Future<void> _setItem(Map<String, dynamic> i, String status) async {
    final id = toInt(i['id']);
    setState(() {
      _busy.add(id);
      i['status'] = status;
    });
    try {
      await context
          .read<StaffApi>()
          .api
          .post('/kitchen/$id', {'status': status});
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
    _busy.remove(id);
    await _load();
  }

  Future<void> _allReady(Map<String, dynamic> o) async {
    final id = toInt(o['id']);
    setState(() => _busy.add(-id));
    final api = context.read<StaffApi>().api;
    final items = _items(o);
    // Held courses stay held: finish the fired items one by one.
    if (items.any((i) => i['fire_status'] == 'held')) {
      try {
        for (final i
            in items.where((i) => !_done(i) && i['fire_status'] != 'held')) {
          await api.post('/kitchen/${toInt(i['id'])}', {'status': 'completed'});
        }
      } on ApiException catch (e) {
        if (mounted) showMessage(context, e.message, error: true);
      }
      _busy.remove(-id);
      await _load();
      return;
    }
    try {
      await api.post('/kitchen/order/$id/mark-all', {
        'status': 'completed',
        'fromStatuses': ['created', 'preparing'],
        if (_station != null) 'stationId': _station,
      });
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
    _busy.remove(-id);
    await _load();
  }

  Future<void> _pickStation() async {
    final stations = context.read<PosData>().stations;
    final v = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: Text(tr('All stations')),
              trailing: _station == null ? const AppIcon(Icons.check) : null,
              onTap: () => Navigator.pop(ctx, -1)),
          for (final s in stations)
            ListTile(
                title: Text('${s['name']}'),
                trailing: _station == toInt(s['id'])
                    ? const AppIcon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(ctx, toInt(s['id']))),
        ]),
      ),
    );
    if (v == null) return;
    final p = await SharedPreferences.getInstance();
    setState(() => _station = v < 0 ? null : v);
    if (_station == null) {
      await p.remove('kitchen_station');
    } else {
      await p.setInt('kitchen_station', _station!);
    }
    _load();
  }

  String _age(dynamic date) {
    final d = DateTime.tryParse('$date')?.toLocal();
    if (d == null) return '';
    final m = DateTime.now().difference(d).inMinutes;
    return m < 60 ? '${m}m' : '${m ~/ 60}h ${m % 60}m';
  }

  Color _ageColor(dynamic date) {
    final d = DateTime.tryParse('$date')?.toLocal();
    final m = d == null ? 0 : DateTime.now().difference(d).inMinutes;
    return m >= 20
        ? const Color(0xFFDC2626)
        : m >= 10
            ? _amber
            : _slate;
  }

  @override
  Widget build(BuildContext context) {
    final session = context.watch<Session>();
    final data = context.watch<PosData>();
    final stationName =
        _station == null ? tr('All stations') : data.stationName(_station);
    final tickets = _orders
        .map((o) => (o, _items(o)))
        .where((t) => t.$2.isNotEmpty)
        .where((t) => _showReady || t.$2.any((i) => !_done(i)))
        .toList();
    final waiting =
        _orders.expand(_items).where((i) => i['status'] == 'created').length;
    final cooking =
        _orders.expand(_items).where((i) => i['status'] == 'preparing').length;

    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
            child: Row(children: [
              const Text('🍳', style: TextStyle(fontSize: 24)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(tr('Kitchen'),
                    style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: _ink)),
              ),
              _pill('$waiting ${tr('new')}', _blue),
              const SizedBox(width: 6),
              _pill('$cooking ${tr('cooking')}', _amber),
              PopupMenuButton<String>(
                icon: const AppIcon(Icons.more_vert),
                onSelected: (v) async {
                  switch (v) {
                    case 'ready':
                      setState(() => _showReady = !_showReady);
                    case 'lock':
                      if (!session.hasPin) {
                        final ok = await setPinFlow(context, firstTime: true);
                        if (!ok) return;
                      }
                      session.lock();
                    case 'switch':
                      session.chooseMode(null);
                    case 'signout':
                      session.signOut();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                      value: 'ready',
                      child: Text(_showReady
                          ? tr('Hide finished tickets')
                          : tr('Show finished tickets'))),
                  PopupMenuItem(value: 'lock', child: Text(tr('Switch staff'))),
                  if (session.availableModes.length > 1)
                    PopupMenuItem(
                        value: 'switch', child: Text(tr('Change mode'))),
                  PopupMenuItem(value: 'signout', child: Text(tr('Sign out'))),
                ],
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(children: [
              Material(
                color: _soft,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: data.stations.isEmpty ? null : _pickStation,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(stationName,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, color: _ink)),
                      if (data.stations.isNotEmpty)
                        const AppIcon(Icons.expand_more,
                            size: 18, color: _slate),
                    ]),
                  ),
                ),
              ),
              const Spacer(),
              Text(tr('Tap an item: New → Cooking → Ready'),
                  style: const TextStyle(fontSize: 12, color: _slate)),
            ]),
          ),
          Expanded(
            child: _loading
                ? const SkeletonGrid(count: 6, maxExtent: 320, height: 220)
                : _error != null && _orders.isEmpty
                    ? ErrorView(message: _error!, onRetry: _load)
                    : tickets.isEmpty
                        ? Center(
                            child: Text(tr('No tickets right now'),
                                style: const TextStyle(
                                    fontSize: 16, color: _slate)))
                        : LayoutBuilder(builder: (context, box) {
                            final cols =
                                (box.maxWidth / 300).floor().clamp(1, 6);
                            final columns =
                                List.generate(cols, (_) => <Widget>[]);
                            final h = List.filled(cols, 0);
                            for (final t in tickets) {
                              var c = 0;
                              for (var i = 1; i < cols; i++) {
                                if (h[i] < h[c]) c = i;
                              }
                              columns[c].add(_ticket(t.$1, t.$2));
                              h[c] += 3 + t.$2.length;
                            }
                            return SingleChildScrollView(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                              child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (var i = 0; i < cols; i++) ...[
                                      if (i > 0) const SizedBox(width: 10),
                                      Expanded(
                                          child: Column(children: columns[i])),
                                    ]
                                  ]),
                            );
                          }),
          ),
        ]),
      ),
    );
  }

  Widget _pill(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
            color: c.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(999)),
        child: Text(t,
            style:
                TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 13)),
      );

  Widget _ticket(Map<String, dynamic> o, List<Map<String, dynamic>> items) {
    final type = '${o['delivery_type'] ?? ''}';
    final where = o['table_title'] != null
        ? '${o['table_title']}'
        : o['pms_room_number'] != null
            ? '${tr('Room')} ${o['pms_room_number']}'
            : o['platform_name'] != null
                ? '${o['platform_name']}'
                : type == 'takeaway'
                    ? tr('Takeaway')
                    : type == 'delivery'
                        ? tr('Delivery')
                        : tr('Dine-in');
    final allDone = items.every(_done);
    final anyNew = items.any((i) => i['status'] == 'created');
    final tint = allDone
        ? _green
        : anyNew
            ? _blue
            : _amber;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
          color: Color.alphaBlend(tint.withValues(alpha: 0.08), Colors.white),
          borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('#${o['token_no'] ?? o['id']}',
              style: const TextStyle(
                  fontSize: 22, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(where,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontWeight: FontWeight.w700, color: _slate)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
                color: Colors.white, borderRadius: BorderRadius.circular(8)),
            child: Text(_age(o['date']),
                style: TextStyle(
                    fontWeight: FontWeight.w800, color: _ageColor(o['date']))),
          ),
        ]),
        if ((o['customer_name'] ?? '').toString().isNotEmpty)
          Text('${o['customer_name']}',
              style: const TextStyle(fontSize: 12, color: _slate)),
        const SizedBox(height: 8),
        for (final i in items) _itemRow(i),
        if (items.any((i) => !_done(i) && i['fire_status'] != 'held')) ...[
          const SizedBox(height: 4),
          SizedBox(
            height: 44,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: _green,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))),
              onPressed:
                  _busy.contains(-toInt(o['id'])) ? null : () => _allReady(o),
              icon: const AppIcon(Icons.check, color: Colors.white, size: 20),
              label: Text(tr('All ready'),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _itemRow(Map<String, dynamic> i) {
    final st = '${i['status']}';
    final held = i['fire_status'] == 'held';
    final done = _done(i);
    final (label, c, next) = switch (st) {
      'created' => (tr('New'), _blue, 'preparing'),
      'preparing' => (tr('Cooking'), _amber, 'completed'),
      _ => (tr('Ready'), _green, 'preparing'),
    };
    final addons = ((i['addons'] as List?) ?? [])
        .map((a) => a is Map ? '${a['title']}' : '$a')
        .where((a) => a.isNotEmpty)
        .join(', ');
    final tags = [
      if (i['seat_no'] != null) 'S${i['seat_no']}',
      if (i['course'] != null && toInt(i['course']) > 1) 'C${i['course']}',
    ].join(' ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: held || _busy.contains(toInt(i['id']))
              ? null
              : () => _setItem(i, next),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 34,
                child: Text('${toInt(i['quantity'])}×',
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: _ink)),
              ),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          '${i['item_title'] ?? ''}${tags.isEmpty ? '' : '  [$tags]'}',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: done ? _slate : _ink,
                              decoration:
                                  done ? TextDecoration.lineThrough : null)),
                      if (i['variant_title'] != null)
                        Text('${i['variant_title']}',
                            style:
                                const TextStyle(fontSize: 13, color: _slate)),
                      if (addons.isNotEmpty)
                        Text('+ $addons',
                            style:
                                const TextStyle(fontSize: 13, color: _slate)),
                      if ((i['notes'] ?? '').toString().isNotEmpty)
                        Text('** ${i['notes']}',
                            style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFDC2626))),
                    ]),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                    color: (held ? _slate : c).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8)),
                child: Text(held ? tr('On hold') : label,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: held ? _slate : c)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
