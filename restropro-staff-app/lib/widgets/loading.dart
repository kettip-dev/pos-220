import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import 'brand_logo.dart';

const _base = Color(0xFFF1F5F9);
const _bone = Color(0xFFE2E8F0);
const _card = Color(0xFFF8FAFC);

/// Placeholder shapes that gently pulse while content is on its way.
/// One controller drives every [Bone] below it.
class Shimmer extends StatefulWidget {
  const Shimmer({super.key, required this.child});
  final Widget child;

  static Animation<double>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ShimmerScope>()?.notifier;

  @override
  State<Shimmer> createState() => _ShimmerState();
}

class _ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ShimmerScope(
      notifier: CurvedAnimation(parent: _c, curve: Curves.easeInOut),
      child: widget.child);
}

class _ShimmerScope extends InheritedNotifier<Animation<double>> {
  const _ShimmerScope({required super.notifier, required super.child});
}

/// One grey placeholder block.
class Bone extends StatelessWidget {
  const Bone({super.key, this.width, this.height = 14, this.radius = 8});
  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = Shimmer.of(context)?.value ?? 0;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
          color: Color.lerp(_bone, _base, t),
          borderRadius: BorderRadius.circular(radius)),
    );
  }
}

/// Placeholder list rows (orders, customers, invoices, requests...).
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 8, this.padding});
  final int rows;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: padding ?? const EdgeInsets.all(12),
        itemCount: rows,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (_, i) => Row(children: [
          const Bone(width: 44, height: 44, radius: 12),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Bone(width: 120.0 + (i % 3) * 40, height: 14),
              const SizedBox(height: 8),
              Bone(width: 80.0 + (i % 2) * 50, height: 11),
            ]),
          ),
          const SizedBox(width: 12),
          const Bone(width: 56, height: 16),
        ]),
      ),
    );
  }
}

/// Placeholder cards in a grid (tables, menu tiles, kitchen tickets).
class SkeletonGrid extends StatelessWidget {
  const SkeletonGrid(
      {super.key, this.count = 12, this.maxExtent = 260, this.height = 150});
  final int count;
  final double maxExtent;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(10),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: maxExtent,
            mainAxisExtent: height,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8),
        itemCount: count,
        itemBuilder: (_, i) => Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: _card, borderRadius: BorderRadius.circular(14)),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Bone(width: 90.0 + (i % 3) * 20, height: 16, radius: 6),
            const SizedBox(height: 10),
            const Bone(width: 70, height: 11, radius: 6),
            const Spacer(),
            const Bone(height: 40, radius: 10),
          ]),
        ),
      ),
    );
  }
}

/// Placeholder for a detail page: a header block and a few sections.
class SkeletonDetail extends StatelessWidget {
  const SkeletonDetail({super.key});

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(12),
        children: [
          const Bone(height: 96, radius: 14),
          const SizedBox(height: 12),
          Row(children: const [
            Expanded(child: Bone(height: 70, radius: 14)),
            SizedBox(width: 10),
            Expanded(child: Bone(height: 70, radius: 14)),
          ]),
          const SizedBox(height: 12),
          for (var i = 0; i < 5; i++) ...[
            Bone(height: 18, width: 160.0 + (i % 3) * 60, radius: 6),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 8),
          const Bone(height: 180, radius: 14),
        ],
      ),
    );
  }
}

/// App start and first sign-in load: the logo breathing gently with a slim
/// progress line under it and an optional message.
class BrandLoader extends StatefulWidget {
  const BrandLoader({super.key, this.message});
  final String? message;

  @override
  State<BrandLoader> createState() => _BrandLoaderState();
}

class _BrandLoaderState extends State<BrandLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1400))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curve = CurvedAnimation(parent: _c, curve: Curves.easeInOut);
    return ColoredBox(
      color: Colors.white,
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AnimatedBuilder(
            animation: curve,
            builder: (_, child) => Transform.scale(
                scale: 0.92 + 0.08 * curve.value,
                child:
                    Opacity(opacity: 0.75 + 0.25 * curve.value, child: child)),
            child: const BrandLogo(size: 84),
          ),
          const SizedBox(height: 26),
          SizedBox(
            width: 120,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: const LinearProgressIndicator(
                minHeight: 4,
                color: Color(0xFF44A13D),
                backgroundColor: Color(0xFFE2E8F0),
              ),
            ),
          ),
          if (widget.message != null) ...[
            const SizedBox(height: 14),
            Text(tr(widget.message!),
                style: const TextStyle(
                    color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
          ],
        ]),
      ),
    );
  }
}
