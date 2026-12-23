import 'package:flutter/material.dart';
import '../widgets/loading.dart';
import '../l10n/l10n.dart';
import '../widgets/app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../models/pos_extras.dart';
import '../state/pos_data.dart';
import '../state/session.dart';
import '../widgets/common.dart';

/// Cash drawer shift: open with a float, pay in / pay out, see expected cash,
/// close with a blind count (same endpoints as the web register).
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  RegisterStatus? _status;
  Map<String, dynamic>? _summary;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  int? get _sessionId {
    final rid = context.read<Session>().registerId;
    final s = _status?.openSessions
        .where((x) => toInt(x['register_id']) == rid)
        .firstOrNull;
    return s == null ? null : toInt(s['id']);
  }

  Future<void> _load() async {
    final api = context.read<StaffApi>();
    try {
      final st = await api.registerStatus();
      if (!mounted) return;
      setState(() {
        _status = st;
        _error = null;
      });
      final sid = _sessionId;
      if (sid != null) {
        final sum = await api.sessionSummary(sid);
        if (mounted) setState(() => _summary = sum);
      } else {
        setState(() => _summary = null);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<double?> _askAmount(String title,
      {String? hint,
      bool withReason = false,
      TextEditingController? reason}) async {
    final c = TextEditingController();
    return showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: 'Amount (${context.read<PosData>().currency})',
                helperText: hint,
                border: const OutlineInputBorder()),
          ),
          if (withReason) ...[
            const SizedBox(height: 12),
            TextField(
                controller: reason,
                decoration: InputDecoration(
                    labelText: tr('Reason'), border: OutlineInputBorder())),
          ],
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () =>
                  Navigator.pop(ctx, double.tryParse(c.text) ?? -1),
              child: Text(tr('OK'))),
        ],
      ),
    );
  }

  Future<void> _open(RegisterInfo r) async {
    final session = context.read<Session>();
    final api = context.read<StaffApi>();
    if (r.openSessionId != null) {
      await session.setRegister(r.id);
      await _load();
      if (mounted) {
        showMessage(context, 'This device now takes payments on ${r.name}');
      }
      return;
    }
    final float = await _askAmount('Open ${r.name}',
        hint: 'Cash in the drawer to start (float)');
    if (float == null || float < 0) return;
    setState(() => _busy = true);
    try {
      await api.openRegister(r.id, float);
      await session.setRegister(r.id);
      await _load();
      if (mounted) showMessage(context, '${r.name} is open');
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _movement(String type) async {
    final sid = _sessionId;
    if (sid == null) return;
    final reason = TextEditingController();
    final amount = await _askAmount(
        type == 'PAY_IN'
            ? tr('Cash in')
            : (type == 'PAY_OUT' ? tr('Cash out') : tr('Cash drop')),
        withReason: true,
        reason: reason);
    if (amount == null || amount <= 0 || !mounted) return;
    if (reason.text.trim().isEmpty && type != 'DROP') {
      return showMessage(context, tr('A reason is required'), error: true);
    }
    try {
      await context.read<StaffApi>().cashMovement(sid, type, amount,
          reason.text.trim().isEmpty ? 'Cash drop' : reason.text.trim());
      await _load();
      if (mounted) showMessage(context, tr('Recorded'));
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  Future<void> _close() async {
    final sid = _sessionId;
    if (sid == null) return;
    final counted = await _askAmount(tr('Close register'),
        hint: 'Count the cash in the drawer');
    if (counted == null || counted < 0 || !mounted) return;
    final api = context.read<StaffApi>();
    final session = context.read<Session>();
    String? pin;
    while (true) {
      try {
        final sum = await api.closeRegister(sid, counted, managerPin: pin);
        await session.setRegister(null);
        if (!mounted) return;
        final cash = Map<String, dynamic>.from(sum['cash'] ?? {});
        final m = context.read<PosData>().money;
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Closed · Z #${sum['z_number'] ?? ''}'),
            content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      'Expected: ${m.format(toDouble(cash['expected_primary']))}'),
                  Text('Counted: ${m.format(counted)}'),
                  Text(
                      'Difference: ${m.format(toDouble((sum['variance'] ?? {})['primary'] ?? cash['variance_primary']))}',
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
            actions: [
              FilledButton(
                  onPressed: () => Navigator.pop(ctx), child: Text(tr('Done')))
            ],
          ),
        );
        await _load();
        return;
      } on ApiException catch (e) {
        if (!mounted) return;
        if (e.code == 'VARIANCE_APPROVAL_REQUIRED') {
          pin = await askManagerPin(context, e.message);
          if (pin == null) return;
          continue;
        }
        showMessage(context, e.message, error: true);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = context.read<PosData>().money;
    final session = context.watch<Session>();
    final st = _status;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Register')), actions: [
        IconButton(onPressed: _load, icon: const AppIcon(Icons.refresh))
      ]),
      body: _error != null && st == null
          ? ErrorView(message: _error!, onRetry: _load)
          : st == null
              ? const SkeletonDetail()
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    if (st.enforce)
                      Card(
                        color: Colors.amber.shade50,
                        child: ListTile(
                          leading: AppIcon(Icons.info_outline),
                          title: Text(tr(
                              'This store needs an open register before taking payments.')),
                        ),
                      ),
                    if (_sessionId != null && _summary != null)
                      ..._openView(m)
                    else ...[
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(tr('Choose the register for this device'),
                            style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                      for (final r in st.registers)
                        Card(
                          child: ListTile(
                            leading: AppIcon(Icons.point_of_sale,
                                color: r.openSessionId != null
                                    ? Colors.green
                                    : Colors.grey),
                            title: Text(r.name),
                            subtitle: Text(r.openSessionId != null
                                ? 'Open · by ${r.openedBy ?? ''}'
                                : 'Closed'),
                            trailing: FilledButton.tonal(
                              onPressed: _busy ? null : () => _open(r),
                              child: Text(
                                  r.openSessionId != null ? 'Use' : 'Open'),
                            ),
                          ),
                        ),
                      if (st.registers.isEmpty)
                        Text(tr(
                            'No registers set up. Add one in POS AllKh → Settings → Register.')),
                      if (session.registerId != null)
                        TextButton(
                            onPressed: () => session.setRegister(null),
                            child: Text(
                                tr('Unlink this device from its register'))),
                    ],
                  ]),
                ),
    );
  }

  List<Widget> _openView(Money m) {
    final s = _summary!;
    final sales = Map<String, dynamic>.from(s['sales'] ?? {});
    final cash = Map<String, dynamic>.from(s['cash'] ?? {});
    final payments = ((s['payments'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    Widget row(String l, String r, {bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(
                child: Text(l,
                    style:
                        TextStyle(fontWeight: bold ? FontWeight.w800 : null))),
            Text(r,
                style: TextStyle(
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600)),
          ]),
        );
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const AppIcon(Icons.lock_open, color: Colors.green),
              const SizedBox(width: 8),
              Text('${s['register_name'] ?? tr('Register')} is open',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, fontSize: 18)),
            ]),
            Text('Opened by ${s['opened_by'] ?? ''}',
                style: TextStyle(color: Colors.grey.shade600)),
            const Divider(),
            row('Sales', m.format(toDouble(sales['gross_sales']))),
            row('Bills', '${toInt(sales['bill_count'])}'),
            if (toDouble(sales['refund_total']) != 0)
              row('Refunds', m.format(toDouble(sales['refund_total']))),
            if (toDouble(sales['void_total']) != 0)
              row('Voids', m.format(toDouble(sales['void_total']))),
            row('Net sales', m.format(toDouble(sales['net_sales'])),
                bold: true),
          ]),
        ),
      ),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr('Cash drawer'),
                style: TextStyle(fontWeight: FontWeight.w800)),
            row('Opening float',
                m.format(toDouble(cash['opening_float_primary']))),
            row('Cash sales', m.format(toDouble(cash['cash_sales_primary']))),
            row(tr('Cash in'), m.format(toDouble(cash['pay_in_primary']))),
            row(tr('Cash out'), m.format(toDouble(cash['pay_out_primary']))),
            if (cash['expected_primary'] != null)
              row('Expected in drawer',
                  m.format(toDouble(cash['expected_primary'])),
                  bold: true),
          ]),
        ),
      ),
      if (payments.isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('By payment method'),
                  style: TextStyle(fontWeight: FontWeight.w800)),
              for (final p in payments)
                row('${p['title']} (${toInt(p['count'])})',
                    m.format(toDouble(p['net']))),
            ]),
          ),
        ),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        FilledButton.tonalIcon(
            onPressed: () => _movement('PAY_IN'),
            icon: const AppIcon(Icons.add),
            label: Text(tr('Cash in'))),
        FilledButton.tonalIcon(
            onPressed: () => _movement('PAY_OUT'),
            icon: const AppIcon(Icons.remove),
            label: Text(tr('Cash out'))),
        FilledButton.tonalIcon(
            onPressed: () => _movement('DROP'),
            icon: const AppIcon(Icons.savings_outlined),
            label: Text(tr('Cash drop'))),
      ]),
      const SizedBox(height: 16),
      FilledButton.icon(
        style: FilledButton.styleFrom(
            backgroundColor: Colors.red.shade700,
            minimumSize: const Size.fromHeight(54)),
        onPressed: _close,
        icon: const AppIcon(Icons.lock_outline),
        label: Text(tr('Close register')),
      ),
      SizedBox(height: MediaQuery.paddingOf(context).bottom),
    ];
  }
}

/// Manager Quick PIN prompt, used where the server asks for approval.
Future<String?> askManagerPin(BuildContext context, String message) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Manager approval')),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(message),
        const SizedBox(height: 12),
        TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
              labelText: tr('Manager PIN'), border: OutlineInputBorder()),
        ),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: Text(tr('Approve'))),
      ],
    ),
  );
}
