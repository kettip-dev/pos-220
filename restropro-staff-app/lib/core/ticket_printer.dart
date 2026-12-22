import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// A receipt or kitchen ticket laid out as rows, drawn as an image and sent
/// as an ESC/POS raster (GS v 0), the same way the web POS prints
/// (CanvasReceiptHelper). Drawing it as an image means Khmer and any other
/// script print correctly, whatever code page the printer has.
class Ticket {
  /// Font family override (tests); null uses the system font with fallbacks.
  static String? fontFamily;

  final List<_Row> _rows = [];

  void center(String text, {double size = 22, bool bold = false}) =>
      _rows.add(_Row.text(text, size, bold, TextAlign.center));
  void left(String text, {double size = 22, bool bold = false}) =>
      _rows.add(_Row.text(text, size, bold, TextAlign.left));
  void lr(String l, String r, {double size = 22, bool bold = false}) =>
      _rows.add(_Row.lr(l, r, size, bold));
  void rule() => _rows.add(_Row.line(false));
  void thick() => _rows.add(_Row.line(true));
  void gap([double h = 10]) => _rows.add(_Row.gap(h));

  /// White text on a black bar (e.g. "COURSE 2").
  void banner(String text, {double size = 30}) =>
      _rows.add(_Row.banner(text, size));

  bool get isEmpty => _rows.isEmpty;

  /// Draws the ticket for 58 mm (384 dots) or 80 mm (576 dots) paper.
  Future<ui.Image> render({int paperMm = 80}) async {
    final width = paperMm == 58 ? 384.0 : 576.0;
    final pad = paperMm == 58 ? 10.0 : 16.0;
    final scale = paperMm == 58 ? 0.8 : 1.0;
    final inner = width - pad * 2;

    TextPainter tp(String s, double size, bool bold, double maxW,
        {TextAlign align = TextAlign.left,
        Color color = const Color(0xFF000000)}) {
      final p = TextPainter(
        text: TextSpan(
            text: s,
            style: TextStyle(
                color: color,
                fontFamily: fontFamily,
                fontSize: size * scale,
                height: 1.25,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w500)),
        textAlign: align,
        textDirection: TextDirection.ltr,
      )..layout(minWidth: align == TextAlign.left ? 0 : maxW, maxWidth: maxW);
      return p;
    }

    // Lay out first to know the height.
    final ops = <void Function(Canvas c, double y)>[];
    final heights = <double>[];
    for (final r in _rows) {
      switch (r.kind) {
        case _Kind.text:
          final p = tp(r.text, r.size, r.bold, inner, align: r.align);
          ops.add((c, y) => p.paint(c, Offset(pad, y)));
          heights.add(p.height);
        case _Kind.lr:
          final rp = tp(r.right, r.size, r.bold, inner * 0.45);
          final lp = tp(r.text, r.size, r.bold, inner - rp.width - 12);
          ops.add((c, y) {
            lp.paint(c, Offset(pad, y));
            rp.paint(c, Offset(width - pad - rp.width, y));
          });
          heights.add(lp.height > rp.height ? lp.height : rp.height);
        case _Kind.line:
          final h = r.thickLine ? 3.0 : 2.0;
          ops.add((c, y) {
            final paint = Paint()
              ..color = const Color(0xFF000000)
              ..strokeWidth = h;
            if (r.thickLine) {
              c.drawLine(
                  Offset(pad, y + 11), Offset(width - pad, y + 11), paint);
            } else {
              for (var x = pad; x < width - pad; x += 10) {
                c.drawLine(Offset(x, y + 11), Offset(x + 5, y + 11), paint);
              }
            }
          });
          heights.add(24);
        case _Kind.gap:
          ops.add((c, y) {});
          heights.add(r.size);
        case _Kind.banner:
          final p = tp(r.text, r.size, true, inner,
              align: TextAlign.center, color: const Color(0xFFFFFFFF));
          final h = p.height + 12;
          ops.add((c, y) {
            c.drawRect(Rect.fromLTWH(pad, y, inner, h),
                Paint()..color = const Color(0xFF000000));
            p.paint(c, Offset(pad, y + 6));
          });
          heights.add(h + 4);
      }
    }
    final total = heights.fold(16.0, (s, h) => s + h) + 16;

    final rec = ui.PictureRecorder();
    final c = Canvas(rec);
    c.drawRect(Rect.fromLTWH(0, 0, width, total),
        Paint()..color = const Color(0xFFFFFFFF));
    var y = 16.0;
    for (var i = 0; i < ops.length; i++) {
      ops[i](c, y);
      y += heights[i];
    }
    return rec.endRecording().toImage(width.toInt(), total.ceil());
  }

  /// The ticket as ESC/POS bytes: raster bands of 128 rows, then feed,
  /// optional cash drawer kick and optional cut.
  Future<Uint8List> escPos(
      {int paperMm = 80,
      bool cut = false,
      bool feed = true,
      bool drawer = false}) async {
    final img = await render(paperMm: paperMm);
    final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    final w = img.width, h = img.height;
    img.dispose();
    return rasterize(data!.buffer.asUint8List(), w, h,
        cut: cut, feed: feed, drawer: drawer);
  }

  static Uint8List rasterize(Uint8List rgba, int w, int h,
      {bool cut = false, bool feed = true, bool drawer = false}) {
    final wb = (w + 7) ~/ 8;
    final bits = Uint8List(wb * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = (y * w + x) * 4;
        final lum = 0.299 * rgba[i] + 0.587 * rgba[i + 1] + 0.114 * rgba[i + 2];
        if (rgba[i + 3] > 64 && lum < 165) {
          bits[y * wb + (x >> 3)] |= 1 << (7 - (x & 7));
        }
      }
    }
    final out = BytesBuilder(copy: false)..add([0x1b, 0x40]);
    for (var start = 0; start < h; start += 128) {
      final rows = (h - start) < 128 ? h - start : 128;
      out.add(
          [0x1d, 0x76, 0x30, 0x00, wb & 0xff, wb >> 8, rows & 0xff, rows >> 8]);
      out.add(Uint8List.sublistView(bits, start * wb, (start + rows) * wb));
    }
    if (feed) out.add([0x1b, 0x64, 0x04]);
    if (drawer) out.add([0x1b, 0x70, 0x00, 0x19, 0xfa]);
    if (cut) out.add([0x1d, 0x56, 0x00]);
    return out.toBytes();
  }

  /// Reset, feed 4 lines and cut: sent as its own job after a ticket, like
  /// the web does, because many LAN printers drop a cut inside a big image job.
  static final Uint8List cutJob =
      Uint8List.fromList([0x1b, 0x40, 0x1b, 0x64, 0x04, 0x1d, 0x56, 0x00]);
}

enum _Kind { text, lr, line, gap, banner }

class _Row {
  _Row.text(this.text, this.size, this.bold, this.align)
      : kind = _Kind.text,
        right = '',
        thickLine = false;
  _Row.lr(this.text, this.right, this.size, this.bold)
      : kind = _Kind.lr,
        align = TextAlign.left,
        thickLine = false;
  _Row.line(this.thickLine)
      : kind = _Kind.line,
        text = '',
        right = '',
        size = 0,
        bold = false,
        align = TextAlign.left;
  _Row.gap(this.size)
      : kind = _Kind.gap,
        text = '',
        right = '',
        bold = false,
        align = TextAlign.left,
        thickLine = false;
  _Row.banner(this.text, this.size)
      : kind = _Kind.banner,
        right = '',
        bold = true,
        align = TextAlign.center,
        thickLine = false;

  final _Kind kind;
  final String text;
  final String right;
  final double size;
  final bool bold;
  final TextAlign align;
  final bool thickLine;
}
