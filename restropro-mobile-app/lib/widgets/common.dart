import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Network image with a neutral placeholder; never throws on bad URLs.
class NetImage extends StatelessWidget {
  final String? url;
  final BoxFit fit;
  final IconData fallbackIcon;
  final Color? fallbackColor;

  const NetImage(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.fallbackIcon = Icons.restaurant_rounded,
    this.fallbackColor,
  });

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: fallbackColor ?? AppTheme.surface,
      alignment: Alignment.center,
      child: Icon(fallbackIcon, color: AppTheme.muted, size: 28),
    );
    if (url == null || url!.isEmpty) return placeholder;
    return CachedNetworkImage(
      imageUrl: url!,
      fit: fit,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_, __) => Container(color: fallbackColor ?? AppTheme.surface),
      errorWidget: (_, __, ___) => placeholder,
    );
  }
}

/// Tap target with a subtle press-scale, used for cards and tiles.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;

  const Pressable({super.key, required this.child, this.onTap});

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null ? null : (_) => setState(() => _down = true),
      onTapCancel: () => setState(() => _down = false),
      onTapUp: (_) => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? 0.96 : 1,
        duration: const Duration(milliseconds: 110),
        child: widget.child,
      ),
    );
  }
}

/// Store logo mark: the store's logo image when set, else its initials.
class BrandMark extends StatelessWidget {
  final String name;
  final String? logoUrl;
  final double size;
  final Color color;

  const BrandMark({
    super.key,
    required this.name,
    this.logoUrl,
    this.size = 96,
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    final initials = name
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && RegExp(r'[A-Za-z0-9]').hasMatch(w[0]))
        .take(2)
        .map((w) => w[0].toUpperCase())
        .join();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color, width: size / 40),
      ),
      padding: EdgeInsets.all(size / 16),
      child: ClipOval(
        child: logoUrl != null && logoUrl!.isNotEmpty
            ? NetImage(logoUrl, fallbackColor: Colors.transparent)
            : Center(
                child: Text(
                  initials.isEmpty ? '•' : initials,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w800,
                    fontSize: size * 0.34,
                    letterSpacing: 1,
                  ),
                ),
              ),
      ),
    );
  }
}

String money(double v) => '\$${v.toStringAsFixed(2)}';
