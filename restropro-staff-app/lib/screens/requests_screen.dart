import 'package:flutter/material.dart';
import '../widgets/loading.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../models/orders.dart';
import '../widgets/auto_refresh.dart';
import '../widgets/common.dart';

/// Guest requests (call waiter, water, bill…) from QR menu and staff.
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key});
  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen>
    with AutoRefresh<RequestsScreen, List<ServiceRequest>> {
  @override
  Duration get interval => const Duration(seconds: 10);

  @override
  Future<List<ServiceRequest>> fetch() => context.read<StaffApi>().requests();

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
      refresh(silent: true);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loadingFirst) return const SkeletonList();
    if (loadError != null && value == null) {
      return ErrorView(message: loadError!, onRetry: refresh);
    }
    final api = context.read<StaffApi>();
    final list = (value ?? [])
        .where((r) => r.status == 'open' || r.status == 'acknowledged')
        .toList();
    return ColoredBox(
      color: const Color(0xFFF1F5F9),
      child: RefreshIndicator(
        onRefresh: refresh,
        child: list.isEmpty
            ? EmptyView(
                icon: Icons.notifications_none,
                text: tr('No guest requests right now'))
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final r = list[i];
                  final open = r.status == 'open';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12)),
                    child: Row(children: [
                      // New requests get a red edge; "on the way" an amber one.
                      Container(
                          width: 4,
                          height: 72,
                          color: open
                              ? const Color(0xFFDC2626)
                              : const Color(0xFFF59E0B)),
                      Expanded(
                          child: ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
                        leading: Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                              color: open
                                  ? const Color(0xFFFEE2E2)
                                  : const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(10)),
                          child: AppIcon(
                              r.reason == 'bill'
                                  ? Icons.receipt
                                  : Icons.pan_tool_alt_outlined,
                              size: 22,
                              color: open
                                  ? const Color(0xFFDC2626)
                                  : const Color(0xFFD97706)),
                        ),
                        title: Text(
                            '${r.tableTitle ?? tr('Table')} · ${r.reasonLabel}',
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text([
                          if (r.notes?.isNotEmpty == true) r.notes!,
                          if (r.createdAt != null)
                            DateFormat('HH:mm').format(r.createdAt!),
                          open ? tr('New') : tr('On the way'),
                        ].join(' · ')),
                        trailing: open
                            ? FilledButton.tonal(
                                onPressed: () =>
                                    _run(() => api.ackRequest(r.id)),
                                child: Text(tr('On it')))
                            : FilledButton(
                                onPressed: () =>
                                    _run(() => api.resolveRequest(r.id)),
                                child: Text(tr('Done'))),
                      )),
                    ]),
                  );
                },
              ),
      ),
    );
  }
}
