import 'package:flutter/material.dart';
import 'loading.dart';
import '../l10n/l10n.dart';
import 'app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../models/pos_extras.dart';

/// Web POS RoomPickerModal: pick the checked-in guest room for a Room
/// Service order, with guest count and delivery note.
Future<RoomInfo?> pickRoom(BuildContext context, {RoomInfo? current}) {
  return showModalBottomSheet<RoomInfo>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => FractionallySizedBox(
        heightFactor: 0.85, child: _RoomPicker(current: current)),
  );
}

class _RoomPicker extends StatefulWidget {
  const _RoomPicker({this.current});
  final RoomInfo? current;

  @override
  State<_RoomPicker> createState() => _RoomPickerState();
}

class _RoomPickerState extends State<_RoomPicker> {
  static const _violet = Color(0xFF7C3AED);
  List<RoomInfo> _rooms = [];
  bool _loading = true;
  String? _error;
  String _query = '';
  RoomInfo? _picked;
  int _guests = 1;
  final _note = TextEditingController();
  String? _checkMsg;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _picked = widget.current;
    _guests = widget.current?.guestCount ?? 1;
    _note.text = widget.current?.note ?? '';
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await context.read<StaffApi>().checkedInRooms();
      setState(() => _rooms = r);
    } on ApiException catch (e) {
      setState(() => _error =
          e.message.isEmpty ? 'Could not reach the hotel PMS.' : e.message);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _checkTyped() async {
    final n = _query.trim();
    if (n.isEmpty) return;
    setState(() {
      _checking = true;
      _checkMsg = null;
    });
    try {
      final (room, msg) = await context.read<StaffApi>().verifyRoom(n);
      setState(() {
        if (room != null) {
          _rooms = [
            room,
            ..._rooms.where((r) => r.reservationId != room.reservationId)
          ];
          _picked = room;
        } else {
          _checkMsg = msg;
        }
      });
    } on ApiException catch (e) {
      setState(() => _checkMsg = e.message);
    }
    if (mounted) setState(() => _checking = false);
  }

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final shown = q.isEmpty
        ? _rooms
        : _rooms
            .where((r) =>
                r.roomNumber.toLowerCase().contains(q) ||
                (r.guestName ?? '').toLowerCase().contains(q))
            .toList();
    final exact = _rooms.any((r) => r.roomNumber.toLowerCase() == q);

    return Padding(
      padding: EdgeInsets.fromLTRB(
          20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const AppIcon(Icons.bed, color: _violet),
          const SizedBox(width: 8),
          Expanded(
            child: Text(tr('Room Service · pick the room'),
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
          ),
          IconButton(
              tooltip: tr('Refresh'),
              onPressed: _loading ? null : _load,
              icon: const AppIcon(Icons.refresh)),
        ]),
        const SizedBox(height: 8),
        TextField(
          onChanged: (v) => setState(() {
            _query = v;
            _checkMsg = null;
          }),
          onSubmitted: (_) => exact ? null : _checkTyped(),
          decoration: InputDecoration(
            prefixIcon: const AppIcon(Icons.search),
            hintText: tr('Room number or guest name'),
            border: const OutlineInputBorder(),
            suffixIcon: q.isNotEmpty && !exact
                ? TextButton(
                    onPressed: _checking ? null : _checkTyped,
                    child: Text(tr('Check room')))
                : null,
          ),
        ),
        if (_checkMsg != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(_checkMsg!,
                style: const TextStyle(color: Color(0xFFE11D48))),
          ),
        const SizedBox(height: 10),
        Expanded(
          child: _loading
              ? const SkeletonList(rows: 5)
              : _error != null
                  ? Center(
                      child: Text(_error!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Color(0xFFE11D48))))
                  : shown.isEmpty
                      ? Center(
                          child: Text(tr('No checked-in rooms found'),
                              style: TextStyle(color: Colors.grey.shade600)))
                      : GridView.builder(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                  maxCrossAxisExtent: 200,
                                  mainAxisExtent: 92,
                                  crossAxisSpacing: 8,
                                  mainAxisSpacing: 8),
                          itemCount: shown.length,
                          itemBuilder: (_, i) {
                            final r = shown[i];
                            final sel =
                                _picked?.reservationId == r.reservationId;
                            return InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => setState(() => _picked = r),
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? const Color(0xFFF5F3FF)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                      color: sel
                                          ? _violet
                                          : const Color(0xFFE2E8F0),
                                      width: sel ? 2 : 1),
                                ),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(children: [
                                        Text(r.roomNumber,
                                            style: const TextStyle(
                                                fontSize: 20,
                                                fontWeight: FontWeight.w900)),
                                        const Spacer(),
                                        if (!r.canPostCharges)
                                          Tooltip(
                                            message:
                                                tr('Cannot charge to room'),
                                            child: AppIcon(
                                                Icons.warning_amber_rounded,
                                                size: 18,
                                                color: Color(0xFFD97706)),
                                          ),
                                        if (sel)
                                          const AppIcon(Icons.check_circle,
                                              color: _violet, size: 20),
                                      ]),
                                      Text(r.guestName ?? 'Guest',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontWeight: FontWeight.w600)),
                                      if (r.roomType != null)
                                        Text(r.roomType!,
                                            maxLines: 1,
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: Colors.grey.shade600)),
                                    ]),
                              ),
                            );
                          },
                        ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          const AppIcon(Icons.people_alt_outlined, color: Color(0xFF64748B)),
          IconButton(
              onPressed: _guests <= 1 ? null : () => setState(() => _guests--),
              icon: const AppIcon(Icons.remove_circle_outline)),
          Text('$_guests',
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          IconButton(
              onPressed: () => setState(() => _guests++),
              icon: const AppIcon(Icons.add_circle_outline)),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _note,
              decoration: InputDecoration(
                  isDense: true,
                  hintText: tr('Delivery note (e.g. knock softly)'),
                  border: OutlineInputBorder()),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        FilledButton.icon(
          style: FilledButton.styleFrom(
              backgroundColor: _violet, minimumSize: const Size.fromHeight(52)),
          onPressed: _picked == null
              ? null
              : () => Navigator.pop(
                  context,
                  _picked!
                    ..guestCount = _guests
                    ..note = _note.text.trim()),
          icon: const AppIcon(Icons.bed),
          label: Text(_picked == null
              ? 'Pick a room'
              : 'Deliver to room ${_picked!.roomNumber}'),
        ),
      ]),
    );
  }
}
