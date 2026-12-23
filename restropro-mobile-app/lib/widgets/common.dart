import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';
import 'app_icon.dart';

/// Exchange rate of the chosen branch; set when its menu loads.
double rielPerDollar = 4100;

String money(double v) => '${v < 0 ? '-' : ''}\$${v.abs().toStringAsFixed(2)}';

/// Riel, rounded to the 100៛ notes people pay with: "26,600៛".
String riel(double usd) {
  final v = ((usd * rielPerDollar) / 100).round() * 100;
  return '${v.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',')}៛';
}

/// Riel first, with the dollar amount beside it.
class PriceText extends StatelessWidget {
  const PriceText(this.usd, {super.key, this.prefix = '', this.style = const TextStyle(fontSize: 15)});
  final double usd;
  final String prefix;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(
          text: '$prefix${riel(usd)}',
          children: [
            TextSpan(
              text: '  ${money(usd)}',
              style: TextStyle(
                fontSize: (style.fontSize ?? 15) * 0.88,
                fontWeight: FontWeight.w400,
                color: AppTheme.muted,
              ),
            ),
          ],
        ),
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
}

void showMessage(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<bool> confirm(BuildContext context,
    {required String title, required String body, required String action, bool danger = false}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
      content: Text(body, style: const TextStyle(height: 1.45)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr('Go back'))),
        TextButton(
          style: danger ? TextButton.styleFrom(foregroundColor: AppTheme.danger) : null,
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// Keeps lines readable on tablets and the web.
class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child, this.max = 680});
  final Widget child;
  final double max;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: max), child: child),
      );
}

/// Network image with a neutral placeholder; never throws on bad URLs.
class NetImage extends StatelessWidget {
  const NetImage(this.url, {super.key, this.width, this.height, this.radius = 0, this.icon = Solar.menu});
  final String? url;
  final double? width;
  final double? height;
  final double radius;
  final Solar icon;

  @override
  Widget build(BuildContext context) {
    final placeholder = ColoredBox(
      color: AppTheme.fill,
      child: Center(child: AppIcon(icon, color: const Color(0xFFB4BDB6), size: 28)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: width,
        height: height,
        child: url == null || url!.isEmpty
            ? placeholder
            : CachedNetworkImage(
                imageUrl: url!,
                fit: BoxFit.cover,
                fadeInDuration: const Duration(milliseconds: 180),
                placeholder: (_, __) => const ColoredBox(color: AppTheme.fill),
                errorWidget: (_, __, ___) => placeholder,
              ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction});
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      );
}

/// Light grey area grouping related rows.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.color = AppTheme.fill, this.onTap, this.padding});
  final Widget child;
  final Color color;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Material(
        color: color,
        borderRadius: BorderRadius.circular(AppTheme.radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: padding ?? const EdgeInsets.all(16), child: child),
        ),
      );
}

/// Pill used for filters, sizes, labels and time slots.
class ChoicePill extends StatelessWidget {
  const ChoicePill({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? brand : AppTheme.fill,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(
              widthFactor: 1,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: selected
                      ? Colors.white
                      : onTap == null
                          ? AppTheme.muted
                          : AppTheme.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class QuantityStepper extends StatelessWidget {
  const QuantityStepper({super.key, required this.value, required this.onChange, this.min = 0});
  final int value;
  final int min;
  final void Function(int delta) onChange;

  @override
  Widget build(BuildContext context) {
    final brand = Theme.of(context).colorScheme.primary;
    Widget button(Solar icon, String label, int delta, bool on) => IconButton(
          tooltip: label,
          onPressed: on ? () => onChange(delta) : null,
          icon: AppIcon(icon, size: 28, color: on ? brand : const Color(0xFFB4BDB6)),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(value == 1 && min == 0 ? Solar.trash : Solar.minus, value == 1 && min == 0 ? tr('Remove') : tr('Less'),
            -1, value > min),
        SizedBox(
          width: 24,
          child: Text('$value',
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ),
        button(Solar.plus, tr('More'), 1, value < 99),
      ],
    );
  }
}

/// Full-area message for empty lists, sign-in prompts and load failures.
class MessageView extends StatelessWidget {
  const MessageView({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
  });
  final Solar icon;
  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;

  factory MessageView.error(Object error, VoidCallback onRetry) => MessageView(
        icon: Solar.warning,
        title: tr('That didn\'t load'),
        body: '$error',
        action: tr('Try again'),
        onAction: onRetry,
      );

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(icon, size: 56, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 16),
                Text(title,
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(body,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 15, height: 1.45, color: AppTheme.muted)),
                if (action != null) ...[
                  const SizedBox(height: 20),
                  FilledButton(onPressed: onAction, child: Text(action!)),
                ],
              ],
            ),
          ),
        ),
      );
}

class Loading extends StatelessWidget {
  const Loading({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: SizedBox.square(dimension: 28, child: CircularProgressIndicator(strokeWidth: 3)));
}

/// Main button of a screen. Shows a spinner and ignores taps while [busy].
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, required this.onPressed, this.busy = false, this.trailing});
  final String label;
  final String? trailing;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: busy ? () {} : onPressed,
          child: busy
              ? const SizedBox.square(
                  dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
              : Row(
                  mainAxisAlignment: trailing == null ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
                    if (trailing != null) Text(trailing!),
                  ],
                ),
        ),
      );
}

/// Bottom area holding a screen's main button.
class BottomAction extends StatelessWidget {
  const BottomAction({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Colors.white,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: child),
            ),
          ),
        ),
      );
}

/// Store logo, or its initials when it has none.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, required this.name, this.logoUrl, this.size = 96});
  final String name;
  final String? logoUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (logoUrl != null) return NetImage(logoUrl, width: size, height: size, radius: size / 4, icon: Solar.shop);
    final initials =
        name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w.characters.first).join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(size / 4)),
      child: Text(
        initials.toUpperCase(),
        style: TextStyle(
          color: Theme.of(context).colorScheme.primary,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.36,
        ),
      ),
    );
  }
}
