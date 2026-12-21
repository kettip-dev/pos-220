import 'dart:math' as math;
import '../l10n/l10n.dart';

import 'package:flutter/material.dart';
import 'app_icon.dart';
import 'package:provider/provider.dart';

import '../models/live_table.dart';
import '../state/pos_data.dart';

const _slate900 = Color(0xFF0F172A);
const _slate500 = Color(0xFF64748B);
const _slate400 = Color(0xFF94A3B8);
const _slate300 = Color(0xFFCBD5E1);
const _slate200 = Color(0xFFE2E8F0);
const _slate100 = Color(0xFFF1F5F9);
const _free = Color(0xFF059669);

/// Amount to show: the split balance while a split runs, else the order total.
double tableAmount(LiveTable t) =>
    (t.splitStatus == 'split_in_progress' && (t.splitRemaining ?? 0) > 0)
        ? t.splitRemaining!
        : t.total;

String _statusLabel(LiveTable t) =>
    t.status == TableStatus.available ? 'FREE' : t.status.label.toUpperCase();

/// Grid card for one table, styled like the web Tables grid view.
class TableCard extends StatelessWidget {
  const TableCard({
    super.key,
    required this.table,
    required this.onTap,
    this.onPrimary,
    this.onMore,
    this.cashier = true,
    this.selected = false,
    this.dimmed = false,
  });
  final LiveTable table;
  final VoidCallback onTap;

  /// "+ New order" on a free table, "Pay / Settle" (cashier) or
  /// "Add items" (waiter) on a busy one. Hidden when null (picker mode).
  final VoidCallback? onPrimary;
  final VoidCallback? onMore;
  final bool cashier;
  final bool selected;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    final money = context.read<PosData>().money;
    final st = table.status;
    final c = st.color;
    final busy = table.isOccupied;
    final paid = st == TableStatus.paid;

    final timer = table.elapsed == null
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
                color: _slate100, borderRadius: BorderRadius.circular(8)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const AppIcon(Icons.schedule, size: 13, color: _slate500),
              const SizedBox(width: 3),
              Text(table.elapsed!,
                  style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _slate500)),
            ]),
          );

    final statusPill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: busy ? c : const Color(0xFFECFDF5),
        borderRadius: BorderRadius.circular(20),
        border: busy ? null : Border.all(color: const Color(0xFFA7F3D0)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
                color: busy ? Colors.white : _free, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(_statusLabel(table),
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w900,
                color: busy ? Colors.white : _free)),
      ]),
    );

    Widget primaryButton() {
      if (!busy) {
        return _ActionButton(
          label: tr('+ New Order'),
          icon: Icons.add_circle_outline,
          fg: _free,
          bg: const Color(0xFFECFDF5),
          border: const Color(0xFFA7F3D0),
          onTap: onPrimary,
        );
      }
      if (!cashier) {
        return _ActionButton(
            label: tr('Add items'),
            icon: Icons.add,
            fg: Colors.white,
            bg: c,
            onTap: onPrimary);
      }
      return _ActionButton(
        label: paid ? tr('Paid') : tr('Pay / Settle'),
        icon: Icons.payments_outlined,
        fg: Colors.white,
        bg: paid ? _free : c,
        onTap: onPrimary,
      );
    }

    return Opacity(
      opacity: dimmed ? 0.4 : 1,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: dimmed ? null : onTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                  color: selected
                      ? _slate900
                      : busy
                          ? c.withValues(alpha: 0.55)
                          : _slate200,
                  width: selected ? 3 : 2),
            ),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(table.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 18,
                              color: _slate900)),
                    ),
                    if (timer != null) ...[const SizedBox(width: 6), timer],
                  ]),
                  const SizedBox(height: 6),
                  Row(children: [
                    statusPill,
                    if (table.openRequests > 0) ...[
                      const SizedBox(width: 4),
                      _badge('🔔 ${table.openRequests}', Colors.red),
                    ],
                    if (table.pendingQr > 0) ...[
                      const SizedBox(width: 4),
                      _badge('QR ${table.pendingQr}', Colors.amber.shade700),
                    ],
                    const Spacer(),
                    const AppIcon(Icons.chair_outlined,
                        size: 15, color: _slate400),
                    const SizedBox(width: 3),
                    Text('${table.seats ?? 2} Seats',
                        style: const TextStyle(fontSize: 12, color: _slate400)),
                  ]),
                  const Divider(height: 18, color: _slate100),
                  Expanded(
                    child: busy
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                                Row(children: [
                                  Expanded(
                                    child: Text(
                                        table.tokens != null
                                            ? '#${table.tokens}'
                                            : '',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w800,
                                            color: _slate900)),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(
                                        color: const Color(0xFFEEF2FF),
                                        borderRadius: BorderRadius.circular(6)),
                                    child: Text('${table.itemsCount} items',
                                        style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                            color: Color(0xFF4F46E5))),
                                  ),
                                ]),
                                const SizedBox(height: 4),
                                Row(children: [
                                  Text(money.format(tableAmount(table)),
                                      style: TextStyle(
                                          fontWeight: FontWeight.w900,
                                          fontSize: 15,
                                          color: paid ? _free : c)),
                                  const Spacer(),
                                  if (table.itemsReady > 0)
                                    _chip('${table.itemsReady} ready',
                                        Colors.green),
                                  if (table.isLinked) ...[
                                    const SizedBox(width: 4),
                                    _chip('🔗 ${table.linkedTableTitle ?? ''}',
                                        Colors.blueGrey),
                                  ],
                                ]),
                              ])
                        : Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                                Padding(
                                  padding: EdgeInsets.only(top: 7, right: 8),
                                  child: CircleAvatar(
                                      radius: 3,
                                      backgroundColor: Color(0xFF6EE7B7)),
                                ),
                                Expanded(
                                  child: Text(
                                      tr(
                                          'Ready for new guests. Tap below to start order.'),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                          fontSize: 13, color: _slate400)),
                                ),
                              ]),
                  ),
                  if (onPrimary != null)
                    SizedBox(
                      height: 46,
                      child: Row(children: [
                        Expanded(child: primaryButton()),
                        if (busy && onMore != null) ...[
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 52,
                            child: Material(
                              color: _slate100,
                              borderRadius: BorderRadius.circular(12),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: onMore,
                                child: const AppIcon(Icons.more_horiz,
                                    color: _slate500),
                              ),
                            ),
                          ),
                        ],
                      ]),
                    ),
                ]),
          ),
        ),
      ),
    );
  }

  static Widget _badge(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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

class _ActionButton extends StatelessWidget {
  const _ActionButton(
      {required this.label,
      required this.icon,
      required this.fg,
      required this.bg,
      this.border,
      this.onTap});
  final String label;
  final IconData icon;
  final Color fg;
  final Color bg;
  final Color? border;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: border == null ? BorderSide.none : BorderSide(color: border!),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Center(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            AppIcon(icon, size: 18, color: fg),
            const SizedBox(width: 6),
            Text(label,
                style: TextStyle(
                    color: fg, fontWeight: FontWeight.w800, fontSize: 14)),
          ]),
        ),
      ),
    );
  }
}

class TableGrid extends StatelessWidget {
  const TableGrid({
    super.key,
    required this.tables,
    required this.onTap,
    this.onPrimary,
    this.onMore,
    this.cashier = true,
    this.selectedId,
    this.isDimmed,
    this.bottomPadding = 24,
  });
  final List<LiveTable> tables;
  final ValueChanged<LiveTable> onTap;
  final ValueChanged<LiveTable>? onPrimary;
  final ValueChanged<LiveTable>? onMore;
  final bool cashier;
  final int? selectedId;
  final bool Function(LiveTable)? isDimmed;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final withActions = onPrimary != null;
    return GridView.builder(
      padding: EdgeInsets.fromLTRB(14, 14, 14, bottomPadding),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 300,
        mainAxisExtent: withActions ? 214 : 160,
        crossAxisSpacing: 14,
        mainAxisSpacing: 14,
      ),
      itemCount: tables.length,
      itemBuilder: (_, i) {
        final t = tables[i];
        return TableCard(
          table: t,
          cashier: cashier,
          selected: t.id == selectedId,
          dimmed: isDimmed?.call(t) ?? false,
          onTap: () => onTap(t),
          onPrimary: onPrimary == null ? null : () => onPrimary!(t),
          onMore: onMore == null ? null : () => onMore!(t),
        );
      },
    );
  }
}

/// The saved floor plan (pos_x / pos_y / shape from the web layout editor),
/// drawn like the web: table tops with chairs, a timer pill above and the
/// amount below. Scaled to fit, pinch to zoom.
class FloorPlanView extends StatefulWidget {
  const FloorPlanView(
      {super.key,
      required this.tables,
      required this.onTap,
      this.layout,
      this.editing = false,
      this.moved = const {},
      this.onMove});
  final List<LiveTable> tables;
  final ValueChanged<LiveTable> onTap;

  /// Edit Layout: tables can be dragged; [moved] holds new positions in the
  /// web editor's coordinates, [onMove] reports a drag.
  final bool editing;
  final Map<int, Offset> moved;
  final void Function(LiveTable table, Offset pos)? onMove;

  /// Zone settings from the web editor (the CASHIER counter).
  final FloorLayout? layout;

  static Size sizeOf(LiveTable t) {
    final big = (t.seats ?? 2) >= 8;
    return switch (t.shape) {
      'round' => big ? const Size(96, 96) : const Size(82, 82),
      'rectangle' => const Size(128, 76),
      _ => const Size(76, 76),
    };
  }

  @override
  State<FloorPlanView> createState() => _FloorPlanViewState();
}

class _FloorPlanViewState extends State<FloorPlanView> {
  final _zoom = TransformationController();
  Size _viewport = Size.zero;
  double _fit = 1;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  double get _scale => _zoom.value.getMaxScaleOnAxis();

  /// Zoom around the middle of the view, like the web − / + buttons.
  void _zoomBy(double f) {
    final next = (_scale * f).clamp(0.6, 3.0);
    final k = next / _scale;
    final c = Offset(_viewport.width / 2, _viewport.height / 2);
    _zoom.value = Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..scaleByDouble(k, k, 1, 1)
      ..translateByDouble(-c.dx, -c.dy, 0, 1)
      ..multiply(_zoom.value);
  }

  @override
  Widget build(BuildContext context) {
    const pad = 40.0; // room for chairs, timer and amount pills
    final tables = widget.tables;
    final lay = widget.layout;
    final cashier = lay != null && lay.showCashier
        ? Rect.fromLTWH(lay.cashierX, lay.cashierY, lay.cashierW, lay.cashierH)
        : null;
    final placed =
        tables.where((t) => t.posX != null && t.posY != null).toList();
    final unplaced =
        tables.where((t) => t.posX == null || t.posY == null).toList();
    double minX = double.infinity, minY = double.infinity, maxX = 0, maxY = 0;
    for (final t in placed) {
      final s = FloorPlanView.sizeOf(t);
      minX = math.min(minX, t.posX!);
      minY = math.min(minY, t.posY!);
      maxX = math.max(maxX, t.posX! + s.width);
      maxY = math.max(maxY, t.posY! + s.height);
    }
    if (cashier != null && placed.isNotEmpty) {
      minX = math.min(minX, cashier.left);
      minY = math.min(minY, cashier.top);
      maxX = math.max(maxX, cashier.right);
      maxY = math.max(maxY, cashier.bottom);
    }
    if (placed.isEmpty) minX = minY = 0;
    final positions = <int, Offset>{
      for (final t in placed) t.id: Offset(t.posX! - minX, t.posY! - minY)
    };
    final origin = Offset(minX, minY);
    maxX -= minX;
    maxY -= minY;
    // Lay unplaced tables out in rows under the plan so nothing is hidden.
    double x = 0, y = placed.isEmpty ? 0 : maxY + 80;
    for (final t in unplaced) {
      final s = FloorPlanView.sizeOf(t);
      if (x > 0 && x + s.width > math.max(maxX, 600)) {
        x = 0;
        y += 150;
      }
      positions[t.id] = Offset(x, y);
      maxX = math.max(maxX, x + s.width);
      maxY = math.max(maxY, y + s.height);
      x += s.width + 60;
    }
    final canvas = Size(maxX + pad * 2, maxY + pad * 2);
    // Dragged tables, drawn where they were dropped (bounds stay put so the
    // plan doesn't jump while editing).
    for (final e in widget.moved.entries) {
      if (positions.containsKey(e.key)) positions[e.key] = e.value - origin;
    }

    return LayoutBuilder(builder: (context, box) {
      _viewport = box.biggest;
      final scale = math.min(1.8,
          math.min(box.maxWidth / canvas.width, box.maxHeight / canvas.height));
      _fit = scale;
      final w = canvas.width * scale, h = canvas.height * scale;
      return Stack(children: [
        const Positioned.fill(child: ColoredBox(color: Color(0xFFFAFBFC))),
        Positioned.fill(
          // Drag to move, pinch to zoom.
          child: InteractiveViewer(
            transformationController: _zoom,
            minScale: 0.5,
            maxScale: 4,
            // Free panning in every direction, even at 100%.
            boundaryMargin: const EdgeInsets.all(600),
            panEnabled: true,
            scaleEnabled: true,
            child: Container(
              alignment: Alignment.center,
              child: SizedBox(
                width: w,
                height: h,
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: SizedBox(
                    width: canvas.width,
                    height: canvas.height,
                    child: Stack(clipBehavior: Clip.none, children: [
                      if (cashier != null && placed.isNotEmpty)
                        Positioned(
                          left: cashier.left - minX + pad,
                          top: cashier.top - minY + pad,
                          child: _CashierCounter(
                              size: cashier.size,
                              rotation: lay!.cashierRotation),
                        ),
                      for (final t in tables)
                        Positioned(
                          left: positions[t.id]!.dx + pad,
                          top: positions[t.id]!.dy + pad,
                          child: widget.editing
                              ? GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onPanUpdate: (d) => widget.onMove?.call(
                                      t,
                                      positions[t.id]! +
                                          origin +
                                          d.delta / (_fit * _scale)),
                                  child: DecoratedBox(
                                    position: DecorationPosition.foreground,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                          color: widget.moved.containsKey(t.id)
                                              ? const Color(0xFF44A13D)
                                              : const Color(0x6694A3B8),
                                          width: 2),
                                    ),
                                    child: IgnorePointer(
                                        child: FloorTableNode(
                                            table: t, onTap: () {})),
                                  ),
                                )
                              : FloorTableNode(
                                  table: t, onTap: () => widget.onTap(t)),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Zoom controls, bottom-left like the web.
        Positioned(
          left: 12,
          bottom: 12,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x1A0F172A),
                    blurRadius: 12,
                    offset: Offset(0, 3))
              ],
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  tooltip: 'Fit',
                  onPressed: () => _zoom.value = Matrix4.identity(),
                  icon: const AppIcon(Icons.fit_screen,
                      size: 20, color: Color(0xFF64748B))),
              IconButton(
                  tooltip: 'Zoom out',
                  onPressed: () => _zoomBy(1 / 1.25),
                  icon: const AppIcon(Icons.remove_circle_outline,
                      size: 22, color: Color(0xFF64748B))),
              IconButton(
                  tooltip: 'Zoom in',
                  onPressed: () => _zoomBy(1.25),
                  icon: const AppIcon(Icons.add_circle_outline,
                      size: 22, color: Color(0xFF64748B))),
              SizedBox(
                width: 52,
                child: Text('${(_scale * 100).round()}%',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontWeight: FontWeight.w800, color: Color(0xFF0F172A))),
              ),
            ]),
          ),
        ),
      ]);
    });
  }
}

/// The CASHIER counter block from the web floor plan.
class _CashierCounter extends StatelessWidget {
  const _CashierCounter({required this.size, required this.rotation});
  final Size size;
  final double rotation;

  @override
  Widget build(BuildContext context) {
    final sideways = (rotation % 180) == 90;
    final box = sideways ? Size(size.height, size.width) : size;
    return SizedBox(
      width: box.width,
      height: box.height,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(14),
        ),
        alignment: Alignment.center,
        child: RotatedBox(
          quarterTurns: sideways ? 0 : 3,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const AppIcon(Icons.point_of_sale,
                size: 18, color: Color(0xFF64748B)),
            const SizedBox(width: 6),
            Text(tr('Cashier').toUpperCase(),
                style: const TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.5,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF475569))),
          ]),
        ),
      ),
    );
  }
}

class FloorTableNode extends StatelessWidget {
  const FloorTableNode({super.key, required this.table, required this.onTap});
  final LiveTable table;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final money = context.read<PosData>().money;
    final size = FloorPlanView.sizeOf(table);
    final st = table.status;
    final busy = table.isOccupied;
    final c = busy ? st.color : _slate300;
    final round = table.shape == 'round';
    final seats = math.max(1, table.seats ?? 2);
    final amount = tableAmount(table);
    final angle = table.rotation * math.pi / 180;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: Stack(clipBehavior: Clip.none, children: [
          // Table top + chairs (rotated with the layout).
          Positioned.fill(
            child: Transform.rotate(
              angle: angle,
              child: Stack(clipBehavior: Clip.none, children: [
                ..._chairs(size, table.shape, seats),
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: round ? BoxShape.circle : BoxShape.rectangle,
                      borderRadius: round ? null : BorderRadius.circular(16),
                      border: Border.all(color: c, width: busy ? 2.5 : 2),
                      boxShadow: const [
                        BoxShadow(
                            color: Color(0x0F000000),
                            blurRadius: 4,
                            offset: Offset(0, 1))
                      ],
                    ),
                  ),
                ),
              ]),
            ),
          ),
          // Title + seats (always upright).
          Positioned.fill(
            child: Center(
              child: SizedBox(
                width: size.width - 12,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(table.title,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: table.title.length <= 6 ? 15 : 12,
                          height: 1.15,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF1E293B))),
                  const SizedBox(height: 2),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    if (table.isLinked)
                      const Padding(
                        padding: EdgeInsets.only(right: 3),
                        child: AppIcon(Icons.link,
                            size: 11, color: Color(0xFF0EA5E9)),
                      ),
                    if (busy)
                      Container(
                          width: 6,
                          height: 6,
                          margin: const EdgeInsets.only(right: 3),
                          decoration: BoxDecoration(
                              color: st.color, shape: BoxShape.circle)),
                    Text('${seats}p',
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: _slate400)),
                  ]),
                ]),
              ),
            ),
          ),
          // Timer pill above.
          if (busy && table.elapsed != null)
            Positioned(
              top: -13,
              left: -20,
              right: -20,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Color.alphaBlend(
                        st.color.withValues(alpha: 0.10), Colors.white),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: st.color.withValues(alpha: 0.35)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    AppIcon(Icons.schedule, size: 11, color: st.color),
                    const SizedBox(width: 3),
                    Text(table.elapsed!,
                        style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            color: st.color)),
                  ]),
                ),
              ),
            ),
          // QR badge.
          if (table.pendingQr > 0)
            Positioned(
              bottom: -8,
              right: -10,
              child: _corner('QR ${table.pendingQr}', Colors.amber.shade700),
            ),
          if (table.openRequests > 0)
            Positioned(
              top: -10,
              right: -12,
              child: _corner('🔔${table.openRequests}', Colors.red),
            ),
          // Amount pill below.
          if (busy && amount > 0)
            Positioned(
              bottom: -30,
              left: -30,
              right: -30,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _slate200),
                  ),
                  child: Text(
                      [
                        if ((table.customerName ?? '').isNotEmpty)
                          table.customerName!,
                        if (table.itemsReady > 0)
                          '${table.itemsReady} ${tr('ready')}',
                        money.format(amount),
                      ].join(' · '),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF0284C7))),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  static Widget _corner(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: Colors.white, width: 1.5)),
        child: Text(t,
            style: const TextStyle(
                color: Colors.white, fontSize: 9, fontWeight: FontWeight.w900)),
      );

  static Widget _chair(double w, double h) => Container(
        width: w,
        height: h,
        decoration: BoxDecoration(
          color: _slate200,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: _slate300),
        ),
      );

  static List<Widget> _chairs(Size size, String shape, int cap) {
    final out = <Widget>[];
    if (shape == 'round') {
      final count = math.min(cap, 12);
      final radius = size.width / 2 + 7;
      final cw = count > 6 ? 16.0 : 20.0, ch = count > 6 ? 7.0 : 8.0;
      for (var i = 0; i < count; i++) {
        final a = (i * 2 * math.pi / count) - math.pi / 2;
        final cx = size.width / 2 + radius * math.cos(a);
        final cy = size.height / 2 + radius * math.sin(a);
        out.add(Positioned(
          left: cx - cw / 2,
          top: cy - ch / 2,
          child:
              Transform.rotate(angle: a + math.pi / 2, child: _chair(cw, ch)),
        ));
      }
      return out;
    }
    if (shape == 'rectangle') {
      final n = math.max(2, (cap - 2) ~/ 2);
      for (var i = 0; i < n; i++) {
        final x = size.width * (i + 1) / (n + 1) - 12;
        out.add(Positioned(left: x, top: -11, child: _chair(24, 8)));
        out.add(Positioned(left: x, bottom: -11, child: _chair(24, 8)));
      }
      out.add(Positioned(
          left: -11, top: size.height / 2 - 12, child: _chair(8, 24)));
      out.add(Positioned(
          right: -11, top: size.height / 2 - 12, child: _chair(8, 24)));
      return out;
    }
    final mx = size.width / 2 - 11, my = size.height / 2 - 11;
    out.add(Positioned(left: mx, top: -11, child: _chair(22, 8)));
    out.add(Positioned(left: mx, bottom: -11, child: _chair(22, 8)));
    if (cap >= 3) out.add(Positioned(left: -11, top: my, child: _chair(8, 22)));
    if (cap >= 4) {
      out.add(Positioned(right: -11, top: my, child: _chair(8, 22)));
    }
    return out;
  }
}
