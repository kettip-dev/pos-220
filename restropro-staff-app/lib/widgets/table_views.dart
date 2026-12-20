import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/live_table.dart';
import '../state/pos_data.dart';

/// Grid card for one table, styled like the web Tables grid view.
class TableCard extends StatelessWidget {
  const TableCard(
      {super.key,
      required this.table,
      required this.onTap,
      this.selected = false,
      this.dimmed = false});
  final LiveTable table;
  final VoidCallback onTap;
  final bool selected;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final money = context.read<PosData>().money;
    final st = table.status;
    final c = st.color;
    return Opacity(
      opacity: dimmed ? 0.4 : 1,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: dimmed ? null : onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                  color: selected
                      ? Colors.black87
                      : c.withValues(alpha: table.isOccupied ? 0.9 : 0.35),
                  width: selected ? 3 : 1.5),
            ),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 6,
                    decoration: BoxDecoration(
                        color: c,
                        borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(14))),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                child: Text(table.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 18)),
                              ),
                              if (table.openRequests > 0)
                                _dot('${table.openRequests}', Colors.red),
                              if (table.pendingQr > 0) ...[
                                const SizedBox(width: 4),
                                _dot('QR', Colors.purple)
                              ],
                            ]),
                            const SizedBox(height: 2),
                            Row(children: [
                              Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                      color: c, shape: BoxShape.circle)),
                              const SizedBox(width: 5),
                              Expanded(
                                child: Text(st.label.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: c,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.3)),
                              ),
                              if (table.elapsed != null) ...[
                                Icon(Icons.schedule,
                                    size: 12, color: Colors.grey.shade500),
                                const SizedBox(width: 2),
                                Text(table.elapsed!,
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: Colors.grey.shade600)),
                              ],
                            ]),
                            const Spacer(),
                            if (table.isOccupied) ...[
                              Text(
                                  money.format(
                                      table.splitRemaining ?? table.total),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 16)),
                              Text(
                                [
                                  '${table.itemsCount} items',
                                  if (table.tokens != null) '#${table.tokens}'
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11, color: Colors.grey.shade600),
                              ),
                            ] else
                              Text(
                                  table.seats != null
                                      ? '${table.seats} seats'
                                      : 'Ready for guests',
                                  style: TextStyle(
                                      color: Colors.grey.shade600,
                                      fontSize: 12)),
                            if (table.itemsReady > 0 || table.isLinked)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child:
                                    Wrap(spacing: 4, runSpacing: 4, children: [
                                  if (table.itemsReady > 0)
                                    _chip('${table.itemsReady} ready',
                                        Colors.green),
                                  if (table.isLinked)
                                    _chip('🔗 ${table.linkedTableTitle ?? ''}',
                                        Colors.blueGrey),
                                ]),
                              ),
                          ]),
                    ),
                  ),
                ]),
          ),
        ),
      ),
    );
  }

  static Widget _dot(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration:
            BoxDecoration(color: c, borderRadius: BorderRadius.circular(10)),
        child: Text(t,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w800)),
      );

  static Widget _chip(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
            color: c.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8)),
        child: Text(t,
            style:
                TextStyle(color: c, fontSize: 10, fontWeight: FontWeight.w800)),
      );
}

class TableGrid extends StatelessWidget {
  const TableGrid(
      {super.key,
      required this.tables,
      required this.onTap,
      this.selectedId,
      this.isDimmed,
      this.bottomPadding = 24});
  final List<LiveTable> tables;
  final ValueChanged<LiveTable> onTap;
  final int? selectedId;
  final bool Function(LiveTable)? isDimmed;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: EdgeInsets.fromLTRB(12, 8, 12, bottomPadding),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 180,
        mainAxisExtent: 142,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: tables.length,
      itemBuilder: (_, i) => TableCard(
        table: tables[i],
        selected: tables[i].id == selectedId,
        dimmed: isDimmed?.call(tables[i]) ?? false,
        onTap: () => onTap(tables[i]),
      ),
    );
  }
}

/// The saved floor plan (pos_x / pos_y / shape from the web layout editor),
/// scaled to fit, with pinch-to-zoom.
class FloorPlanView extends StatelessWidget {
  const FloorPlanView({super.key, required this.tables, required this.onTap});
  final List<LiveTable> tables;
  final ValueChanged<LiveTable> onTap;

  static Size _size(LiveTable t) {
    final big = (t.seats ?? 2) >= 8;
    return switch (t.shape) {
      'round' => big ? const Size(96, 96) : const Size(82, 82),
      'rectangle' => const Size(128, 76),
      _ => const Size(76, 76),
    };
  }

  @override
  Widget build(BuildContext context) {
    final placed =
        tables.where((t) => t.posX != null && t.posY != null).toList();
    final unplaced =
        tables.where((t) => t.posX == null || t.posY == null).toList();
    // Lay unplaced tables out in a row under the plan so nothing is hidden.
    double maxX = 0, maxY = 0;
    for (final t in placed) {
      final s = _size(t);
      maxX = math.max(maxX, t.posX! + s.width);
      maxY = math.max(maxY, t.posY! + s.height);
    }
    final positions = <int, Offset>{
      for (final t in placed) t.id: Offset(t.posX!, t.posY!)
    };
    double x = 20, y = maxY + 40;
    for (final t in unplaced) {
      final s = _size(t);
      if (x + s.width > math.max(maxX, 600)) {
        x = 20;
        y += 120;
      }
      positions[t.id] = Offset(x, y);
      x += s.width + 24;
    }
    for (final t in unplaced) {
      final p = positions[t.id]!;
      final s = _size(t);
      maxX = math.max(maxX, p.dx + s.width);
      maxY = math.max(maxY, p.dy + s.height);
    }
    final canvas = Size(maxX + 40, maxY + 40);

    return LayoutBuilder(builder: (context, box) {
      final scale = math.min(1.0,
          math.min(box.maxWidth / canvas.width, box.maxHeight / canvas.height));
      return InteractiveViewer(
        minScale: 0.5,
        maxScale: 3,
        constrained: false,
        boundaryMargin: const EdgeInsets.all(200),
        child: SizedBox(
          width: math.max(canvas.width * scale, box.maxWidth),
          height: math.max(canvas.height * scale, box.maxHeight),
          child: Container(
            color: const Color(0xFFF1F5F9),
            child: Stack(children: [
              for (final t in tables)
                Positioned(
                  left: positions[t.id]!.dx * scale,
                  top: positions[t.id]!.dy * scale,
                  child: Transform.scale(
                    scale: scale,
                    alignment: Alignment.topLeft,
                    child: _FloorNode(
                        table: t, size: _size(t), onTap: () => onTap(t)),
                  ),
                ),
            ]),
          ),
        ),
      );
    });
  }
}

class _FloorNode extends StatelessWidget {
  const _FloorNode(
      {required this.table, required this.size, required this.onTap});
  final LiveTable table;
  final Size size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = table.status.color;
    final round = table.shape == 'round';
    final busy = table.isOccupied;
    return GestureDetector(
      onTap: onTap,
      child: Transform.rotate(
        angle: table.rotation * math.pi / 180,
        child: Container(
          width: size.width,
          height: size.height,
          decoration: BoxDecoration(
            color: busy ? c : Colors.white,
            shape: round ? BoxShape.circle : BoxShape.rectangle,
            borderRadius: round ? null : BorderRadius.circular(16),
            border: Border.all(color: c, width: 2),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x14000000), blurRadius: 6, offset: Offset(0, 2))
            ],
          ),
          alignment: Alignment.center,
          child: Transform.rotate(
            angle: -table.rotation * math.pi / 180,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(table.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: busy ? Colors.white : Colors.black87)),
              if (busy && table.elapsed != null)
                Text(table.elapsed!,
                    style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                        fontWeight: FontWeight.w600)),
              if (!busy && table.seats != null)
                Text('${table.seats} seats',
                    style:
                        TextStyle(color: Colors.grey.shade500, fontSize: 10)),
              if (table.itemsReady > 0 || table.openRequests > 0)
                Text(
                  [
                    if (table.itemsReady > 0) '${table.itemsReady} ready',
                    if (table.openRequests > 0) '🔔${table.openRequests}'
                  ].join(' '),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
