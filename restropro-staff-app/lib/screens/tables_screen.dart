import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/staff_api.dart';
import '../models/live_table.dart';
import '../state/session.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/common.dart';
import '../widgets/table_views.dart';
import 'table_detail_screen.dart';

enum TableFilter { all, available, occupied, ready, requests, paid }

extension on TableFilter {
  String get label => switch (this) {
        TableFilter.all => 'All',
        TableFilter.available => 'Available',
        TableFilter.occupied => 'Occupied',
        TableFilter.ready => 'Food ready',
        TableFilter.requests => 'Requests',
        TableFilter.paid => 'Paid',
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
  bool _floorPlan = false;
  bool _mineOnly = false;

  @override
  Future<List<LiveTable>> fetch() => context.read<StaffApi>().liveTables();

  Future<void> _open(LiveTable t) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => TableDetailScreen(table: t, cashier: widget.cashier),
    ));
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
        child: const EmptyView(
            icon: Icons.table_restaurant_outlined,
            text: 'No tables yet.\nAdd them in Bong POS → Tables.'),
      );
    }
    final zones = <String>{for (final t in all) t.floor}.toList();
    if (_zone != null && !zones.contains(_zone)) _zone = null;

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

    return Column(children: [
      // Zones
      if (zones.length > 1)
        SizedBox(
          height: 50,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            children: [
              _zoneChip('All zones', null, all.length),
              for (final z in zones)
                _zoneChip(z, z, all.where((t) => t.floor == z).length),
            ],
          ),
        ),
      // Search + view toggle
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(children: [
          Expanded(
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                hintText: 'Search table # or name…',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(
                  value: false,
                  icon: Icon(Icons.grid_view_rounded),
                  tooltip: 'Grid view'),
              ButtonSegment(
                  value: true,
                  icon: Icon(Icons.map_outlined),
                  tooltip: 'Floor plan'),
            ],
            selected: {_floorPlan},
            onSelectionChanged: (s) => setState(() {
              _floorPlan = s.first;
              if (_floorPlan && _zone == null && zones.length > 1) {
                _zone = zones.first;
              }
            }),
          ),
        ]),
      ),
      // Status filters
      SizedBox(
        height: 48,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          children: [
            for (final f in TableFilter.values)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text('${f.label} ${inZone.where(f.test).length}'),
                  selected: _filter == f,
                  onSelected: (_) => setState(() => _filter = f),
                ),
              ),
            if (!widget.cashier && hasAssignments)
              FilterChip(
                  label: const Text('My tables'),
                  selected: _mineOnly,
                  onSelected: (v) => setState(() => _mineOnly = v)),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: Row(children: [
          Text('$busy occupied · ${inZone.length - busy} available',
              style: TextStyle(color: Colors.grey.shade700, fontSize: 12)),
          const Spacer(),
          for (final s in [
            TableStatus.available,
            TableStatus.ordered,
            TableStatus.split,
            TableStatus.paid
          ])
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Row(children: [
                Container(
                    width: 8,
                    height: 8,
                    decoration:
                        BoxDecoration(color: s.color, shape: BoxShape.circle)),
                const SizedBox(width: 3),
                Text(s.label,
                    style:
                        TextStyle(fontSize: 11, color: Colors.grey.shade600)),
              ]),
            ),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: refresh,
          child: shown.isEmpty
              ? const EmptyView(
                  icon: Icons.filter_alt_off_outlined,
                  text: 'No tables match these filters')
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
                      bottomPadding: 24 + safeBottom),
        ),
      ),
    ]);
  }

  Widget _zoneChip(String label, String? zone, int count) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: ChoiceChip(
          label: Text('$label ($count)'),
          selected: _zone == zone,
          onSelected: (_) => setState(() => _zone = zone),
        ),
      );
}
