import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum TileSize { small, medium, large }

/// Per-device POS layout, like the web Settings → POS Layout
/// (helpers/POSLayoutPrefs.js). Stored on this tablet only.
class PosLayout extends ChangeNotifier {
  TileSize tileSize = TileSize.medium;
  bool showImages = false;
  bool showPrice = true;
  bool showCategory = true;
  bool ticketLeft = false;

  /// Dine-in course bar (C1-C4) with hold & fire, off by default like the web.
  bool useCourses = false;

  static const _k = 'pos_layout_v1';

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    final s = p.getStringList(_k);
    if (s == null || s.length < 5) return;
    tileSize = TileSize.values
        .firstWhere((t) => t.name == s[0], orElse: () => TileSize.medium);
    showImages = s[1] == '1';
    showPrice = s[2] == '1';
    showCategory = s[3] == '1';
    ticketLeft = s[4] == '1';
    useCourses = s.length > 5 && s[5] == '1';
    notifyListeners();
  }

  Future<void> _save() async {
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    String b(bool v) => v ? '1' : '0';
    await p.setStringList(_k, [
      tileSize.name,
      b(showImages),
      b(showPrice),
      b(showCategory),
      b(ticketLeft),
      b(useCourses),
    ]);
  }

  void update({
    TileSize? tileSize,
    bool? showImages,
    bool? showPrice,
    bool? showCategory,
    bool? ticketLeft,
    bool? useCourses,
  }) {
    this.tileSize = tileSize ?? this.tileSize;
    this.showImages = showImages ?? this.showImages;
    this.showPrice = showPrice ?? this.showPrice;
    this.showCategory = showCategory ?? this.showCategory;
    this.ticketLeft = ticketLeft ?? this.ticketLeft;
    this.useCourses = useCourses ?? this.useCourses;
    _save();
  }

  void reset() {
    tileSize = TileSize.medium;
    showImages = false;
    showPrice = true;
    showCategory = true;
    ticketLeft = false;
    useCourses = false;
    _save();
  }

  /// Grid sizing for the menu.
  double get tileMaxWidth => switch (tileSize) {
        TileSize.small => 150,
        TileSize.medium => 200,
        TileSize.large => 260,
      };

  double get tileHeight {
    final base = switch (tileSize) {
      TileSize.small => 124.0,
      TileSize.medium => 140.0,
      TileSize.large => 176.0,
    };
    return showImages ? base * 1.35 : base;
  }

  double get nameSize => switch (tileSize) {
        TileSize.small => 14,
        TileSize.medium => 16,
        TileSize.large => 18,
      };
}
