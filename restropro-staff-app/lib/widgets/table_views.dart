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

  /// "+ New order" on a free table, "Pay Bill" (cashier) or
  /// "Add items" (waiter) on a busy one. Hidden when null (picker mode).
  final VoidCallback? onPrimary;
  final VoidCallback? onMore;
  final bool cashier;
  final bool selected;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
        builder: (context, box) => _card(context, box.maxWidth < 200));
  }

  Widget _card(BuildContext context, bool narrow) {
    final money = context.read<PosData>().money;
    final st = table.status;
    final c = st.color;
    final busy = table.isOccupied;
    final paid = st == TableStatus.paid;

    final timer = table.elapsed == null
        ? null
        : Container(
            padding:
                EdgeInsets.symmetric(horizontal: narrow ? 6 : 7, vertical: 3),
            decoration: BoxDecoration(
                color: _slate100, borderRadius: BorderRadius.circular(8)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (!narrow) ...[
                const AppIcon(Icons.schedule, size: 13, color: _slate500),
                const SizedBox(width: 3),
              ],
              Text(table.elapsed!,
                  style: TextStyle(
                      fontSize: narrow ? 11 : 12,
                      fontWeight: FontWeight.w700,
                      color: _slate500)),
            ]),
          );

    final statusLine = Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
          width: 8,
          height: 8,
          decoration:
              BoxDecoration(color: busy ? c : _free, shape: BoxShape.circle)),
      const SizedBox(width: 5),
      Text(busy ? tr(st.label) : tr('Available'),
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: busy ? c : _free)),
    ]);

    Widget primaryButton() {
      if (!busy) {
        return _ActionButton(
          label: tr('New order'),
          icon: Icons.add,
          fg: const Color(0xFF2E7D32),
          bg: const Color(0xFFDCF2D8),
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
        label: paid ? tr('Paid') : tr('Pay Bill'),
        icon: Icons.payments_outlined,
        fg: Colors.white,
        bg: paid ? _free : c,
        onTap: onPrimary,
      );
    }

    final tokens = table.tokens?.replaceAll(RegExp(r'[\[\]"]'), '');
    final chips = <Widget>[
      if (table.itemsReady > 0)
        _chip('${table.itemsReady} ${tr('ready')}', Colors.green),
      if (table.isLinked)
        _chip('🔗 ${table.linkedTableTitle ?? ''}', Colors.blueGrey),
    ];

    final body = Padding(
      padding: EdgeInsets.fromLTRB(narrow ? 12 : 14, 12, narrow ? 10 : 12, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(table.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: narrow ? 15 : 16,
                    color: _slate900)),
          ),
          if (timer != null) ...[const SizedBox(width: 4), timer],
        ]),
        const SizedBox(height: 6),
        Row(children: [
          statusLine,
          if (table.openRequests > 0) ...[
            const SizedBox(width: 6),
            _badge('🔔 ${table.openRequests}', Colors.red),
          ],
          if (table.pendingQr > 0) ...[
            const SizedBox(width: 6),
            _badge('QR ${table.pendingQr}', Colors.amber.shade700),
          ],
          const Spacer(),
          const AppIcon(Icons.chair_outlined, size: 15, color: _slate400),
          const SizedBox(width: 3),
          Text('${table.seats ?? 2}',
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: _slate400)),
        ]),
        const Spacer(),
        if (busy) ...[
          if (chips.isNotEmpty) ...[
            SizedBox(
              height: 20,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: chips.length,
                separatorBuilder: (_, __) => const SizedBox(width: 4),
                itemBuilder: (_, i) => Center(child: chips[i]),
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
              [
                if (tokens != null && tokens.isNotEmpty) '#$tokens',
                '${table.itemsCount} ${tr('items')}',
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600, color: _slate500)),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(money.format(tableAmount(table)),
                maxLines: 1,
                style: TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 20,
                    color: paid ? _free : _slate900)),
          ),
          const SizedBox(height: 8),
        ],
        if (onPrimary != null)
          SizedBox(
            height: 42,
            child: Row(children: [
              Expanded(child: primaryButton()),
              if (busy && onMore != null) ...[
                const SizedBox(width: 6),
                SizedBox(
                  width: narrow ? 40 : 46,
                  child: Material(
                    color: _slate100,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: onMore,
                      child: const AppIcon(Icons.more_horiz, color: _slate500),
                    ),
                  ),
                ),
              ],
            ]),
          ),
      ]),
    );

    return Opacity(
      opacity: dimmed ? 0.4 : 1,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: selected
              ? const BorderSide(color: Color(0xFF44A13D), width: 2.5)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: dimmed ? null : onTap,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Status strip on the left edge of busy tables.
            Container(width: 4, color: busy ? c : Colors.transparent),
            Expanded(child: body),
          ]),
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
      this.onTap});
  final String label;
  final IconData icon;
  final Color fg;
  final Color bg;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Center(
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            AppIcon(icon, size: 18, color: fg),
            const SizedBox(width: 6),
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: fg, fontWeight: FontWeight.w800, fontSize: 14)),
            ),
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
    // Each card is only as tall as it needs: free tables are short, busy
    // ones show the amount (and chips when linked or food is ready).
    // Cards flow into the shortest column, like a masonry board.
    double heightOf(LiveTable t) =>
        (withActions ? 54.0 : 0) +
        (t.isOccupied ? 128 : 76) +
        (t.isOccupied && (t.isLinked || t.itemsReady > 0) ? 24 : 0);
    return ColoredBox(
      color: const Color(0xFFF1F5F9),
      child: LayoutBuilder(builder: (context, box) {
        const gap = 8.0;
        final cols =
            ((box.maxWidth - 20 + gap) / (260 + gap)).ceil().clamp(1, 8);
        final columns = List.generate(cols, (_) => <Widget>[]);
        final heights = List.filled(cols, 0.0);
        for (final t in tables) {
          var c = 0;
          for (var i = 1; i < cols; i++) {
            if (heights[i] < heights[c] - 0.5) c = i;
          }
          final h = heightOf(t);
          if (columns[c].isNotEmpty) {
            columns[c].add(const SizedBox(height: gap));
          }
          columns[c].add(SizedBox(
            height: h,
            child: TableCard(
              table: t,
              cashier: cashier,
              selected: t.id == selectedId,
              dimmed: isDimmed?.call(t) ?? false,
              onTap: () => onTap(t),
              onPrimary: onPrimary == null ? null : () => onPrimary!(t),
              onMore: onMore == null ? null : () => onMore!(t),
            ),
          ));
          heights[c] += h + gap;
        }
        final scroll = SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(10, 10, 10, bottomPadding),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < cols; i++) ...[
              if (i > 0) const SizedBox(width: gap),
              Expanded(child: Column(children: columns[i])),
            ],
          ]),
        );
        // Fill the page with the grey background, not just the cards.
        return box.hasBoundedHeight
            ? SizedBox(
                width: box.maxWidth, height: box.maxHeight, child: scroll)
            : scroll;
      }),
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
          // Short timer pill above, centred.
          if (busy && table.elapsedShort != null)
            Positioned(
              top: -9,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: st.color,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: Text(table.elapsedShort!,
                      style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Colors.white)),
                ),
              ),
            ),
          // Guest requests: red count on the right edge, clear of the timer.
          if (table.openRequests > 0)
            Positioned(
              right: -9,
              top: size.height / 2 - 9,
              child: _dot('${table.openRequests}', const Color(0xFFDC2626)),
            ),
          // Pending QR orders: amber count on the left edge.
          if (table.pendingQr > 0)
            Positioned(
              left: -9,
              top: size.height / 2 - 9,
              child: _dot('${table.pendingQr}', const Color(0xFFD97706)),
            ),
          // Amount on one line below, never wider than the table area.
          if (busy && amount > 0)
            Positioned(
              bottom: -28,
              left: -12,
              right: -12,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: const [
                      BoxShadow(color: Color(0x14000000), blurRadius: 3)
                    ],
                  ),
                  child: Text(money.format(amount),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A))),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  static Widget _dot(String t, Color c) => Container(
        constraints: const BoxConstraints(minWidth: 18),
        height: 18,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: Colors.white, width: 1.5)),
        child: Text(t,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 10,
                fontWeight: FontWeight.w900,
                height: 1)),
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
