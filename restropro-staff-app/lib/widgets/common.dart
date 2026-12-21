import 'package:flutter/material.dart';
import '../l10n/l10n.dart';
import 'app_icon.dart';

void showMessage(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(
    content: Text(message),
    backgroundColor: error ? Colors.red.shade700 : null,
    behavior: SnackBarBehavior.floating,
  ));
}

class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          AppIcon(Icons.cloud_off, size: 48, color: Colors.grey.shade500),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.tonal(onPressed: onRetry, child: Text(tr('Try again'))),
        ]),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView(
      {super.key,
      required this.icon,
      required this.text,
      this.title,
      this.action});
  final IconData icon;

  /// Body text. When [title] is null, the first line is used as the title.
  final String text;
  final String? title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    final head = title ?? (lines.length > 1 ? lines.first : null);
    final body = title != null
        ? text
        : (lines.length > 1 ? lines.skip(1).join('\n') : text);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 104,
          height: 104,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
              color: Color(0xFFF1F5F9), shape: BoxShape.circle),
          child: Container(
            width: 72,
            height: 72,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
                color: Color(0xFFDCF2D8), shape: BoxShape.circle),
            child: AppIcon(icon, size: 38, color: const Color(0xFF44A13D)),
          ),
        ),
        const SizedBox(height: 18),
        if (head != null) ...[
          Text(head,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A))),
          const SizedBox(height: 6),
        ],
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Text(body,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 14, height: 1.45, color: Color(0xFF64748B))),
        ),
        if (action != null) ...[const SizedBox(height: 18), action!],
      ]),
    );
    return LayoutBuilder(builder: (context, c) {
      // Inside another scroll view: no height to centre in.
      if (!c.hasBoundedHeight) return content;
      // Stay scrollable so pull-to-refresh keeps working.
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: c.maxHeight),
            child: Center(child: content),
          ),
        ],
      );
    });
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(text,
          style: TextStyle(
              color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

Color itemStatusColor(String status) => switch (status) {
      'created' => Colors.orange,
      'preparing' => Colors.blue,
      'completed' => Colors.green,
      'delivered' => Colors.grey,
      'cancelled' => Colors.red,
      _ => Colors.grey,
    };

/// Large tappable quantity stepper (≥42px targets, per the POS touch rules).
class QtyStepper extends StatelessWidget {
  const QtyStepper(
      {super.key,
      required this.value,
      required this.onChanged,
      this.canRemove = true});
  final int value;
  final ValueChanged<int> onChanged;
  final bool canRemove;

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton.filledTonal(
        constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
        onPressed: !canRemove && value <= 1 ? null : () => onChanged(value - 1),
        icon: AppIcon(
            value <= 1 && canRemove ? Icons.delete_outline : Icons.remove),
      ),
      SizedBox(
        width: 36,
        child: Text('$value',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      ),
      IconButton.filledTonal(
        constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
        onPressed: () => onChanged(value + 1),
        icon: const AppIcon(Icons.add),
      ),
    ]);
  }
}


/// The shell's ⋮ menu, handed down to each page on phones/portrait so the
/// page can put it at the end of its own header instead of a title bar.
class ShellMenu extends InheritedWidget {
  const ShellMenu({super.key, required this.menu, required super.child});
  final Widget menu;

  /// Widgets to append to a page header: the menu, or nothing on tablets.
  static List<Widget> of(BuildContext context) {
    final m = context.dependOnInheritedWidgetOfExactType<ShellMenu>();
    return m == null ? const [] : [const SizedBox(width: 4), m.menu];
  }

  @override
  bool updateShouldNotify(ShellMenu old) => old.menu != menu;
}
