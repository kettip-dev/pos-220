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
  const EmptyView({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return ListView(children: [
      const SizedBox(height: 120),
      AppIcon(icon, size: 56, color: Colors.grey.shade400),
      const SizedBox(height: 12),
      Text(text,
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey.shade600)),
    ]);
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
