import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../core/staff_api.dart';
import '../models/live_table.dart';
import '../models/menu.dart';
import '../state/session.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/common.dart';
import '../widgets/table_views.dart';
import 'order_screen.dart';
import 'payment_screen.dart';
import 'table_detail_screen.dart';

enum TableFilter { all, available, occupied, ready, requests, paid }

extension on TableFilter {
  String get label => switch (this) {
        TableFilter.all => tr('All'),
        TableFilter.available => 'Free',
        TableFilter.occupied => tr('Ordered'),
        TableFilter.ready => 'Food ready',
        TableFilter.requests => tr('Requests'),
        TableFilter.paid => tr('Paid'),
      };

  bool test(LiveTable t) => switch (this) {
        TableFilter.all => true,
        TableFilter.available => !t.isOccupied,
        TableFilter.occupied => t.isOccupied,
        TableFilter.ready => t.itemsReady > 0,
        TableFilter.requests => t.openRequests > 0,
        TableFilter.paid => t.status == TableStatus.paid,
      };
}

/// Live tables like the web Tables page: zones, search, status filters,
/// grid or floor-plan view.
class TablesScreen extends StatefulWidget {
  const TablesScreen({super.key, required this.cashier});
  final bool cashier;
  @override
  State<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends State<TablesScreen>
    with AutoRefresh<TablesScreen, List<LiveTable>> {
  String? _zone; // null = all zones
  String _query = '';
  TableFilter _filter = TableFilter.all;
  bool _floorPlan = true; // like the web, the map opens first
  bool _mineOnly = false;

  @override
  Future<List<LiveTable>> fetch() => context.read<StaffApi>().liveTables();

  Future<void> _open(LiveTable t) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TableDetailScreen(table: t, cashier: widget.cashier),
    ));
    refresh(silent: true);
  }

  Future<void> _primary(LiveTable t) async {
    final nav = Navigator.of(context);
    if (!t.isOccupied || !widget.cashier) {
      await nav.push(MaterialPageRoute(
          builder: (_) => OrderScreen(
              table: StoreTable(
                  id: t.id, title: t.title, floor: t.floor, seats: t.seats))));
    } else if (t.status == TableStatus.paid) {
      return _open(t);
    } else {
      final ids = t.activeOrderIds.isNotEmpty
          ? t.activeOrderIds
          : [if (t.activeOrderId != null) t.activeOrderId!];
      await nav.push<bool>(MaterialPageRoute(
          builder: (_) =>
              PaymentScreen.openOrders(orderIds: ids, label: t.title)));
    }
    refresh(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    if (loadingFirst) return const Center(child: CircularProgressIndicator());
    if (loadError != null && value == null) {
      return ErrorView(message: loadError!, onRetry: refresh);
    }
    final me = context.read<Session>().username;
    final all = value ?? [];
    if (all.isEmpty) {
      return RefreshIndicator(
        onRefresh: refresh,
        child: EmptyView(
            icon: Icons.table_restaurant_outlined,
            text: tr('No tables yet.\nAdd them in Bong POS → Tables.')),
      );
    }
    final zones = <String>{for (final t in all) t.floor}.toList();
    if (_zone != null && !zones.contains(_zone)) _zone = null;
    if (_floorPlan && _zone == null) _zone = zones.first;

    final inZone = all.where((t) => _zone == null || t.floor == _zone).toList();
    var shown = inZone.where(_filter.test).toList();
    if (_mineOnly) shown = shown.where((t) => t.assignedWaiter == me).toList();
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      shown = shown
          .where((t) =>
              t.title.toLowerCase().contains(q) || (t.tokens ?? '').contains(q))
          .toList();
    }
    final hasAssignments = all.any((t) => t.assignedWaiter != null);
    final busy = inZone.where((t) => t.isOccupied).length;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    final wide = MediaQuery.sizeOf(context).width >= 700;
    final primary = Theme.of(context).colorScheme.primary;

    final zoneBar = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(12)),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          _TabPill(
              label: tr('All zones'),
              count: all.length,
              selected: _zone == null,
              selectedColor: Colors.white,
              selectedText: const Color(0xFF0F172A),
              onTap: _floorPlan ? null : () => setState(() => _zone = null)),
          for (final z in zones)
            _TabPill(
                label: z,
                count: all.where((t) => t.floor == z).length,
                selected: _zone == z,
                selectedColor: primary,
                selectedText: Colors.white,
                onTap: () => setState(() => _zone = z)),
        ]),
      ),
    );

    final search = SizedBox(
      height: 40,
      child: TextField(
        onChanged: (v) => setState(() => _query = v.trim()),
        style: const TextStyle(fontSize: 14),
        decoration: InputDecoration(
          hintText: tr('Search table or order #'),
          prefixIcon: const AppIcon(Icons.search, size: 20),
          contentPadding: EdgeInsets.zero,
          filled: true,
          fillColor: const Color(0xFFF8FAFC),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: primary, width: 2)),
        ),
      ),
    );

    final viewToggle = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(12)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final fp in [false, true])
          Tooltip(
            message: fp ? 'Floor plan' : 'Grid view',
            child: InkWell(
              borderRadius: BorderRadius.circular(9),
              onTap: () => setState(() {
                _floorPlan = fp;
                if (_floorPlan && _zone == null) _zone = zones.first;
              }),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: _floorPlan == fp ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: _floorPlan == fp
                      ? const [
                          BoxShadow(color: Color(0x1A000000), blurRadius: 3)
                        ]
                      : null,
                ),
                child: AppIcon(
                    fp ? Icons.map_outlined : Icons.grid_view_rounded,
                    size: 20,
                    color: _floorPlan == fp
                        ? const Color(0xFF0F172A)
                        : Colors.grey.shade500),
              ),
            ),
          ),
      ]),
    );

    Color? dotFor(TableFilter f) => switch (f) {
          TableFilter.available => TableStatus.available.color,
          TableFilter.occupied => TableStatus.seated.color,
          TableFilter.ready => Colors.green,
          TableFilter.requests => Colors.red,
          TableFilter.paid => TableStatus.paid.color,
          TableFilter.all => null,
        };

    final statusBar = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        for (final f in TableFilter.values)
          _StatusPill(
            label: f == TableFilter.all ? 'All status' : f.label,
            count: inZone.where(f.test).length,
            dot: dotFor(f),
            selected: _filter == f,
            onTap: () => setState(() => _filter = f),
          ),
        if (!widget.cashier && hasAssignments)
          _StatusPill(
            label: tr('My tables'),
            dot: primary,
            selected: _mineOnly,
            onTap: () => setState(() => _mineOnly = !_mineOnly),
          ),
      ]),
    );

    return Column(children: [
      Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(children: [
          if (wide)
            Row(children: [
              if (zones.length > 1) Flexible(child: zoneBar),
              const SizedBox(width: 10),
              SizedBox(width: 260, child: search),
              const SizedBox(width: 8),
              viewToggle,
            ])
          else ...[
            Row(children: [
              Expanded(child: search),
              const SizedBox(width: 8),
              viewToggle,
            ]),
            if (zones.length > 1) ...[
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerLeft, child: zoneBar),
            ],
          ],
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: statusBar),
            if (wide)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                    '$busy/${inZone.length} occupied'
                    '${inZone.isEmpty ? '' : ' (${(busy * 100 / inZone.length).round()}%)'}',
                    style: TextStyle(
                        color: Colors.grey.shade600,
                        fontSize: 12,
                        fontWeight: FontWeight.w600)),
              ),
          ]),
        ]),
      ),
      const Divider(height: 1, color: Color(0xFFE2E8F0)),
      Expanded(
        child: RefreshIndicator(
          onRefresh: refresh,
          child: shown.isEmpty
              ? EmptyView(
                  icon: Icons.filter_alt_off_outlined,
                  text: tr('No tables match these filters'))
              : _floorPlan
                  ? Padding(
                      padding: EdgeInsets.only(top: 8, bottom: safeBottom),
                      // A floor plan is drawn per zone (each zone has its own layout).
                      child: FloorPlanView(
                        key: ValueKey(_zone ?? zones.first),
                        tables: shown
                            .where((t) => t.floor == (_zone ?? zones.first))
                            .toList(),
                        onTap: _open,
                      ),
                    )
                  : TableGrid(
                      tables: shown,
                      onTap: _open,
                      onPrimary: _primary,
                      onMore: _open,
                      cashier: widget.cashier,
                      bottomPadding: 24 + safeBottom),
        ),
      ),
    ]);
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill(
      {required this.label,
      required this.count,
      required this.selected,
      required this.selectedColor,
      required this.selectedText,
      required this.onTap});
  final String label;
  final int count;
  final bool selected;
  final Color selectedColor;
  final Color selectedText;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? selectedColor : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          boxShadow: selected
              ? const [BoxShadow(color: Color(0x1A000000), blurRadius: 3)]
              : null,
        ),
        child: Text('$label  $count',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: selected
                    ? selectedText
                    : (onTap == null
                        ? Colors.grey.shade400
                        : const Color(0xFF475569)))),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(
      {required this.label,
      this.count,
      this.dot,
      required this.selected,
      required this.onTap});
  final String label;
  final int? count;
  final Color? dot;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (dot != null) ...[
              Container(
                  width: 8,
                  height: 8,
                  decoration:
                      BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 6),
            ],
            Text(label,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: selected ? Colors.white : const Color(0xFF475569))),
            if (count != null) ...[
              const SizedBox(width: 5),
              Text('$count',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white70 : Colors.grey.shade500)),
            ],
          ]),
        ),
      ),
    );
  }
}
