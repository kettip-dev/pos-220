import 'package:flutter/material.dart';
import 'loading.dart';
import '../l10n/l10n.dart';
import 'app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../models/live_table.dart';
import 'table_views.dart';

/// Full-height sheet with the live table grid, like the web TablePickerModal.
/// [allow] decides which tables can be picked (others are dimmed).
Future<LiveTable?> pickLiveTable(
  BuildContext context, {
  required String title,
  bool Function(LiveTable)? allow,
  int? selectedId,
}) {
  return showModalBottomSheet<LiveTable>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.9,
      child: _PickerBody(title: title, allow: allow, selectedId: selectedId),
    ),
  );
}

class _PickerBody extends StatefulWidget {
  const _PickerBody({required this.title, this.allow, this.selectedId});
  final String title;
  final bool Function(LiveTable)? allow;
  final int? selectedId;
  @override
  State<_PickerBody> createState() => _PickerBodyState();
}

class _PickerBodyState extends State<_PickerBody> {
  List<LiveTable>? _tables;
  String? _error;
  String? _zone;
  bool _availableOnly = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final t = await context.read<StaffApi>().liveTables();
      if (mounted) setState(() => _tables = t);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tables = _tables;
    final zones = tables == null
        ? <String>[]
        : {for (final t in tables) t.floor}.toList();
    var shown = tables ?? [];
    if (_zone != null) shown = shown.where((t) => t.floor == _zone).toList();
    if (_availableOnly) shown = shown.where((t) => !t.isOccupied).toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
        child: Row(children: [
          Expanded(
              child: Text(widget.title,
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800))),
          FilterChip(
              label: Text(tr('Available only')),
              selected: _availableOnly,
              onSelected: (v) => setState(() => _availableOnly = v)),
          IconButton(
              onPressed: () => Navigator.pop(context),
              icon: const AppIcon(Icons.close)),
        ]),
      ),
      if (zones.length > 1)
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                    label: Text(tr('All zones')),
                    selected: _zone == null,
                    onSelected: (_) => setState(() => _zone = null)),
              ),
              for (final z in zones)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                      label: Text(z),
                      selected: _zone == z,
                      onSelected: (_) => setState(() => _zone = z)),
                ),
            ],
          ),
        ),
      Expanded(
        child: _error != null
            ? Center(child: Text(_error!))
            : tables == null
                ? const SkeletonGrid(count: 8, height: 90)
                : shown.isEmpty
                    ? Center(child: Text(tr('No tables')))
                    : TableGrid(
                        tables: shown,
                        selectedId: widget.selectedId,
                        isDimmed: widget.allow == null
                            ? null
                            : (t) => !widget.allow!(t),
                        onTap: (t) => Navigator.pop(context, t),
                      ),
      ),
    ]);
  }
}
