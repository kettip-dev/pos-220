import 'package:flutter/material.dart';

import '../core/offline_queue.dart';
import '../l10n/l10n.dart';
import 'app_icon.dart';
import 'unsent_orders.dart';

/// Thin bar at the top of the app while orders wait to be sent, or when
/// some could not be sent once the connection returned.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final q = OfflineQueue.instance;
    return AnimatedBuilder(
      animation: Listenable.merge([q.pending, q.failed, q.syncing]),
      builder: (context, _) {
        if (q.failed.value.isNotEmpty) {
          return _bar(
            context,
            color: const Color(0xFFFEE2E2),
            fg: const Color(0xFFB91C1C),
            icon: Icons.warning_amber_rounded,
            text:
                '${q.failed.value.length} ${tr('offline orders could not be sent')}',
            action: tr('View'),
            onAction: () => showUnsentOrders(context),
          );
        }
        final n = q.pending.value;
        if (n == 0) return const SizedBox.shrink();
        return _bar(
          context,
          color: const Color(0xFFFFF7ED),
          fg: const Color(0xFFB45309),
          icon: Icons.cloud_off,
          text: q.syncing.value
              ? '${tr('Sending offline orders')}…'
              : '${tr('Offline')} · $n ${tr('orders waiting to send')}',
          action: q.syncing.value ? null : tr('Retry'),
          onAction: () async {
            final sent = await q.flush();
            if (sent > 0 && context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                  content: Text('$sent ${tr('offline orders sent')}')));
            }
          },
        );
      },
    );
  }

  Widget _bar(BuildContext context,
      {required Color color,
      required Color fg,
      required IconData icon,
      required String text,
      String? action,
      VoidCallback? onAction}) {
    return Container(
      color: color,
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(children: [
        AppIcon(icon, size: 20, color: fg),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
        ),
        if (action != null)
          TextButton(
              onPressed: onAction,
              child: Text(action,
                  style: TextStyle(color: fg, fontWeight: FontWeight.w800))),
      ]),
    );
  }
}
