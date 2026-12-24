import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../l10n/l10n.dart';
import '../state/session.dart';
import 'common.dart';
import 'pin_pad.dart';

/// Enter a new 4-digit PIN twice. Saves it on the tablet and the server.
Future<bool> setPinFlow(BuildContext context, {bool firstTime = false}) async {
  final session = context.read<Session>();
  String? first;
  String? error;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 18, 20, 20 + MediaQuery.paddingOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(
              first == null
                  ? (firstTime
                      ? tr('Set your staff PIN')
                      : tr('Enter a new PIN'))
                  : tr('Enter the same PIN again'),
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF0F172A))),
          const SizedBox(height: 4),
          Text(
              tr('4 digits. Use it to switch staff on this tablet. Managers also use it to approve voids, refunds and discounts.'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF64748B))),
          const SizedBox(height: 16),
          PinPad(
            key: ValueKey(first),
            error: error,
            onDone: (pin) async {
              if (first == null) {
                setS(() {
                  first = pin;
                  error = null;
                });
                return true;
              }
              if (pin != first) {
                setS(() {
                  first = null;
                  error = tr('PINs did not match. Try again.');
                });
                return false;
              }
              try {
                await session.setPin(pin);
                if (ctx.mounted) Navigator.pop(ctx, true);
                return true;
              } on ApiException catch (e) {
                setS(() {
                  first = null;
                  error = e.message;
                });
                return false;
              }
            },
          ),
          if (firstTime)
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('Later'))),
        ]),
      ),
    ),
  );
  if (ok == true && context.mounted) showMessage(context, tr('PIN saved'));
  return ok == true;
}

/// ⋮ → Staff PIN: change PIN and auto-lock.
Future<void> staffPinSettings(BuildContext context) async {
  final session = context.read<Session>();
  await showDialog(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: Text(tr('Staff PIN')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title:
                Text(session.hasPin ? tr('Change my PIN') : tr('Set my PIN')),
            subtitle:
                Text(session.hasPin ? tr('PIN is set') : tr('No PIN yet')),
            trailing: FilledButton.tonal(
                onPressed: () async {
                  await setPinFlow(ctx);
                  setD(() {});
                },
                child: Text(session.hasPin ? tr('Change') : tr('Set'))),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(tr('Lock the tablet when idle'),
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final m in const [0, 1, 3, 5, 10])
              ChoiceChip(
                label: Text(m == 0 ? tr('Never') : '$m ${tr('min')}'),
                selected: session.autoLockMinutes == m,
                onSelected: (_) async {
                  await session.setAutoLock(m);
                  setD(() {});
                },
              ),
          ]),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('Done'))),
        ],
      ),
    ),
  );
}

/// Discounts at or above this share of the bill need a manager.
const bigDiscountPct = 20;

/// Asks for a manager's Quick PIN and checks it with the server.
/// Managers themselves pass straight through.
Future<bool> managerApproves(BuildContext context, String why) async {
  final session = context.read<Session>();
  if (session.isManager) return true;
  String? error;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 18, 20, 20 + MediaQuery.paddingOf(ctx).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr('Manager approval'),
              style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF0F172A))),
          const SizedBox(height: 4),
          Text(why,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF64748B))),
          const SizedBox(height: 16),
          PinPad(
            variable: true,
            error: error,
            onDone: (pin) async {
              try {
                await context
                    .read<StaffApi>()
                    .api
                    .post('/shift-roster/verify-manager-pin', {'pin': pin});
                if (ctx.mounted) Navigator.pop(ctx, true);
                return true;
              } on ApiException catch (e) {
                setS(() => error = e.message);
                return false;
              }
            },
          ),
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
        ]),
      ),
    ),
  );
  return ok == true;
}

/// Asks for a manager's Quick PIN and returns it unchecked, for calls where
/// the server checks the PIN itself (like a clock-in override).
Future<String?> askManagerPin(BuildContext context, String why) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(
          20, 18, 20, 20 + MediaQuery.paddingOf(ctx).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(tr('Manager approval'),
            style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: Color(0xFF0F172A))),
        const SizedBox(height: 4),
        Text(why,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF64748B))),
        const SizedBox(height: 16),
        PinPad(
          variable: true,
          onDone: (pin) async {
            Navigator.pop(ctx, pin);
            return true;
          },
        ),
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
      ]),
    ),
  );
}

/// Runs [action]; when the server asks for a manager, asks for the PIN and
/// tries again. False when nobody approved. Other errors are thrown.
Future<bool> withManagerPin(BuildContext context,
    Future<void> Function(String? pin) action, String why) async {
  String? pin;
  while (true) {
    try {
      await action(pin);
      return true;
    } on ApiException catch (e) {
      if (!e.needsManagerPin || !context.mounted) rethrow;
      pin = await askManagerPin(
          context,
          e.code == 'INVALID_MANAGER_PIN'
              ? tr("That PIN didn't work. Try again.")
              : why);
      if (pin == null || !context.mounted) return false;
    }
  }
}
