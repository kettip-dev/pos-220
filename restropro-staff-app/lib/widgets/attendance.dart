import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../l10n/l10n.dart';
import 'common.dart';
import 'staff_pin.dart';

/// Clock in / out for the person using the tablet, on the server's
/// timesheet (/shift-roster/attendance/*).
class Attendance {
  Attendance._();

  /// Latest /attendance/me answer for the signed-in person, or null.
  static final status = ValueNotifier<Map<String, dynamic>?>(null);

  static bool get clockedIn => status.value?['isClockedIn'] == true;

  static DateTime? get since {
    final v = status.value?['clockInAt'];
    return v == null ? null : DateTime.tryParse('$v')?.toLocal();
  }

  static String? get shiftName =>
      (status.value?['shift'] as Map?)?['name']?.toString();

  static Future<void> refresh(StaffApi api) async {
    try {
      final r = await api.api.get('/shift-roster/attendance/me');
      status.value = r is Map ? Map<String, dynamic>.from(r) : null;
    } catch (_) {
      // Offline or older server: leave the menu as it was.
    }
  }

  /// Menu line under "Clock in / Clock out".
  static String subtitle() {
    if (clockedIn && since != null) {
      return '${tr('On shift since')} ${DateFormat('HH:mm').format(since!)}';
    }
    if (shiftName != null) return '${tr('Shift')}: $shiftName';
    return tr('Not clocked in');
  }

  static Future<void> toggle(BuildContext context) async {
    final api = context.read<StaffApi>();
    final wasIn = clockedIn;
    if (wasIn) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Clock out?')),
          content: Text(subtitle()),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('Cancel'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('Clock out'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    Future<void> send([String? managerPin]) => api.api.post(
        wasIn
            ? '/shift-roster/attendance/clock-out'
            : '/shift-roster/attendance/clock-in',
        {if (managerPin != null) 'managerPin': managerPin});
    try {
      await send();
    } on ApiException catch (e) {
      if (wasIn || !context.mounted) {
        if (context.mounted) showMessage(context, e.message, error: true);
        return;
      }
      // Outside the rostered shift the server may want a manager's PIN.
      final pin = await askManagerPin(context,
          '${e.message}\n${tr('A manager can approve this clock-in.')}');
      if (pin == null || !context.mounted) return;
      try {
        await send(pin);
      } on ApiException catch (e2) {
        if (context.mounted) showMessage(context, e2.message, error: true);
        return;
      }
    }
    await refresh(api);
    if (context.mounted) {
      showMessage(context, wasIn ? tr('Clocked out') : tr('Clocked in'));
    }
  }
}
