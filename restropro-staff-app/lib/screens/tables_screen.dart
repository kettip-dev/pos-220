import 'package:flutter/material.dart';
import '../widgets/loading.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/api.dart';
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
        TableFilter.available => tr('Available'),
        TableFilter.occupied => tr('Ordered'),
        TableFilter.ready => tr('Food ready'),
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
  // Remembered on this device: the last view (floor plan or grid) and zone.
  // Kept in statics too so reopening the tab doesn't flash the default.
  static bool _savedFloorPlan = true;
  static String? _savedZone;
  static bool _prefsLoaded = false;
  bool _floorPlan = _savedFloorPlan; // like the web, the map opens first
  bool _mineOnly = false;
  bool _editing = false; // Edit Layout (managers)
  final Map<int, Offset> _moved = {};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _zone = _savedZone;
    if (!_prefsLoaded) _loadView();
  }

  Future<void> _loadView() async {
    final p = await SharedPreferences.getInstance();
    _prefsLoaded = true;
    _savedFloorPlan = p.getBool('tables_floor_plan') ?? true;
    _savedZone = p.getString('tables_zone');
    if (!mounted) return;
    setState(() {
      _floorPlan = _savedFloorPlan;
      _zone = _savedZone;
    });
  }

  Future<void> _saveView() async {
    _savedFloorPlan = _floorPlan;
    _savedZone = _zone;
    final p = await SharedPreferences.getInstance();
    await p.setBool('tables_floor_plan', _floorPlan);
    if (_zone == null) {
      await p.remove('tables_zone');
    } else {
      await p.setString('tables_zone', _zone!);
    }
  }

  Future<void> _saveLayout(String floor) async {
    if (_moved.isEmpty) return setState(() => _editing = false);
    setState(() => _saving = true);
    try {
      // Snap to the web editor's 10 px grid.
      final snapped = {
        for (final e in _moved.entries)
          e.key: Offset((e.value.dx / 10).round() * 10.0,
              (e.value.dy / 10).round() * 10.0)
      };
      await context.read<StaffApi>().saveTableLayout(floor, snapped);
      await refresh(silent: true);
      if (!mounted) return;
      setState(() {
        _moved.clear();
        _editing = false;
      });
      showMessage(context, tr('Layout saved'));
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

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
    if (loadingFirst) return const SkeletonGrid();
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
            text: tr('No tables yet.\nAdd them in POS AllKh → Tables.')),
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

    final wide = MediaQuery.sizeOf(context).width >= 900;
    final primary = Theme.of(context).colorScheme.primary;

    final zoneBar = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(12)),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          if (!_floorPlan)
            _TabPill(
                label: tr('All zones'),
                count: all.length,
                selected: _zone == null,
                selectedColor: Colors.white,
                selectedText: const Color(0xFF0F172A),
                onTap: _floorPlan
                    ? null
                    : () {
                        setState(() => _zone = null);
                        _saveView();
                      }),
          for (final z in zones)
            _TabPill(
                label: z,
                count: all.where((t) => t.floor == z).length,
                selected: _zone == z,
                selectedColor: primary,
                selectedText: Colors.white,
                onTap: () {
                  setState(() => _zone = z);
                  _saveView();
                }),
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
              onTap: () {
                setState(() {
                  _floorPlan = fp;
                  if (_floorPlan && _zone == null) _zone = zones.first;
                });
                _saveView();
              },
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
            label: f.label,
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

    final guests = inZone
        .where((t) => t.isOccupied)
        .fold<int>(0, (n, t) => n + (t.seats ?? 2));
    Widget chip(IconData icon, String text, Color fg, Color bg) => Container(
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration:
              BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            AppIcon(icon, size: 18, color: fg),
            const SizedBox(width: 6),
            Text(text,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w800, color: fg)),
          ]),
        );
    final live = Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(
              color: Color(0xFF10B981), shape: BoxShape.circle)),
      const SizedBox(width: 6),
      Text(tr('Live'),
          style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Color(0xFF059669))),
    ]);
    final canEdit = context.read<Session>().canEditLayout && _floorPlan;
    final editControls = _editing
        ? Row(mainAxisSize: MainAxisSize.min, children: [
            TextButton(
                onPressed: _saving
                    ? null
                    : () => setState(() {
                          _moved.clear();
                          _editing = false;
                        }),
                child: Text(tr('Cancel'))),
            const SizedBox(width: 6),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2E9B1E),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))),
              onPressed:
                  _saving ? null : () => _saveLayout(_zone ?? zones.first),
              icon: const AppIcon(Icons.check, size: 18, color: Colors.white),
              label: Text(_moved.isEmpty
                  ? tr('Done')
                  : '${tr('Save')} (${_moved.length})'),
            ),
          ])
        : Tooltip(
            message: tr('Edit layout'),
            child: Material(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _editing = true),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: SizedBox(
                    height: 40,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const AppIcon(Icons.edit,
                          size: 18, color: Color(0xFF475569)),
                      const SizedBox(width: 6),
                      Text(tr('Edit layout'),
                          style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF475569))),
                    ]),
                  ),
                ),
              ),
            ),
          );
    final dineChip = chip(Icons.chair, '$busy ${tr('Dine-in')}',
        const Color(0xFF0369A1), const Color(0xFFE0F2FE));

    // Web layout: views, zones and live counts on top; status filters,
    // guests and refresh on a bar at the bottom.
    final top = Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: wide
          ? Row(children: [
              viewToggle,
              const SizedBox(width: 10),
              if (zones.length > 1) Flexible(child: zoneBar),
              const Spacer(),
              if (!_editing) ...[
                dineChip,
                const SizedBox(width: 12),
                live,
                const SizedBox(width: 12),
                SizedBox(width: 240, child: search),
              ],
              if (canEdit) ...[
                const SizedBox(width: 8),
                editControls,
              ],
            ])
          : Column(children: [
              Row(children: [
                Expanded(child: search),
                const SizedBox(width: 8),
                viewToggle,
                ...ShellMenu.of(context),
              ]),
              if (zones.length > 1 || canEdit) ...[
                const SizedBox(height: 8),
                Row(children: [
                  // Zones get the whole row and scroll; nothing is clipped.
                  Expanded(
                    child: zones.length > 1
                        ? Align(alignment: Alignment.centerLeft, child: zoneBar)
                        : const SizedBox.shrink(),
                  ),
                  if (canEdit) ...[const SizedBox(width: 8), editControls],
                ]),
              ],
            ]),
    );
    final bottom = Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      child: Row(children: [
        Expanded(child: statusBar),
        const SizedBox(width: 6),
        Tooltip(
          message: tr('Guests'),
          child: chip(Icons.people_alt_outlined, '$guests',
              const Color(0xFF334155), const Color(0xFFF1F5F9)),
        ),
        IconButton(
            tooltip: tr('Live · tap to refresh'),
            onPressed: refresh,
            icon: Badge(
              isLabelVisible: !wide,
              smallSize: 8,
              backgroundColor: const Color(0xFF10B981),
              child: const AppIcon(Icons.refresh,
                  size: 22, color: Color(0xFF64748B)),
            )),
      ]),
    );

    return Column(children: [
      top,
      Expanded(
        child: shown.isEmpty
            ? EmptyView(
                icon: Icons.filter_alt_off_outlined,
                text: tr('No tables match these filters'))
            : _floorPlan
                // A floor plan is drawn per zone (each zone has its own
                // layout). No pull-to-refresh here so drags move the map.
                ? FloorPlanView(
                    key: ValueKey(_zone ?? zones.first),
                    tables: shown
                        .where((t) => t.floor == (_zone ?? zones.first))
                        .toList(),
                    layout: context
                        .read<StaffApi>()
                        .floorLayouts[_zone ?? zones.first],
                    onTap: _open,
                    editing: _editing,
                    moved: _moved,
                    onMove: (t, pos) => setState(() => _moved[t.id] = pos),
                  )
                : RefreshIndicator(
                    onRefresh: refresh,
                    child: TableGrid(
                        tables: shown,
                        onTap: _open,
                        onPrimary: _primary,
                        onMore: _open,
                        cashier: widget.cashier,
                        bottomPadding: 24),
                  ),
      ),
      if (_editing)
        Container(
          width: double.infinity,
          color: const Color(0xFFEAF5E8),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Text(
              tr(
                  'Drag tables to move them, then tap Save. Drag empty space to move the map.'),
              style: const TextStyle(
                  fontWeight: FontWeight.w700, color: Color(0xFF2E7D25))),
        )
      else
        bottom,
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
