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
import '../widgets/staff_pin.dart';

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

  /// The drawer's second currency: riel in a dollar store, dollars in a riel
  /// store, none anywhere else. An open session knows its own.
  String? get _secondary {
    final s = _summary;
    if (s != null) return s['secondary_currency']?.toString();
    return switch (context.read<PosData>().currency) {
      '\$' => 'KHR',
      '៛' => 'USD',
      _ => null,
    };
  }

  String _money2(num v) => _secondary == 'USD'
      ? Money('\$').format(v)
      : context.read<PosData>().money.khr(v);

  /// "$50.00 + ៛20,000"
  String _both(dynamic primary, dynamic secondary) {
    final m = context.read<PosData>().money;
    final s2 = toDouble(secondary);
    return _secondary == null || s2 == 0
        ? m.format(toDouble(primary))
        : '${m.format(toDouble(primary))} + ${_money2(s2)}';
  }

  Future<({double primary, double secondary, String reason})?> _askAmount(
      String title,
      {String? hint,
      bool withReason = false}) {
    final data = context.read<PosData>();
    return showDialog(
      context: context,
      builder: (_) => CashCountDialog(
          title: title,
          hint: hint,
          withReason: withReason,
          primary: data.currency,
          secondary: _secondary),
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
    if (float == null) return;
    setState(() => _busy = true);
    try {
      await api.openRegister(r.id, float.primary,
          floatSecondary: float.secondary);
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
    final input = await _askAmount(
        type == 'PAY_IN'
            ? tr('Cash in')
            : (type == 'PAY_OUT' ? tr('Cash out') : tr('Cash drop')),
        withReason: true);
    if (input == null || !mounted) return;
    if (input.primary <= 0 && input.secondary <= 0) {
      return showMessage(context, tr('Enter an amount'), error: true);
    }
    if (input.reason.isEmpty && type != 'DROP') {
      return showMessage(context, tr('A reason is required'), error: true);
    }
    final api = context.read<StaffApi>();
    try {
      final done = await withManagerPin(
          context,
          (pin) => api.cashMovement(sid, type, input.primary,
              input.reason.isEmpty ? 'Cash drop' : input.reason,
              amountSecondary: input.secondary, managerPin: pin),
          tr('Taking cash out of the drawer needs a manager.'));
      if (!done) return;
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
    if (counted == null || !mounted) return;
    final api = context.read<StaffApi>();
    final session = context.read<Session>();
    String? pin;
    while (true) {
      try {
        final sum = await api.closeRegister(sid, counted.primary,
            countedSecondary: counted.secondary, managerPin: pin);
        await session.setRegister(null);
        if (!mounted) return;
        final cash = Map<String, dynamic>.from(sum['cash'] ?? {});
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('Closed · Z #${sum['z_number'] ?? ''}'),
            content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                      '${tr('Expected')}: ${_both(cash['expected_primary'], cash['expected_secondary'])}'),
                  Text(
                      '${tr('Counted')}: ${_both(counted.primary, counted.secondary)}'),
                  Text(
                      '${tr('Difference')}: ${_both(cash['variance_primary'], cash['variance_secondary'])}',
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
            row(
                'Opening float',
                _both(cash['opening_float_primary'],
                    cash['opening_float_secondary'])),
            row(
                'Cash sales',
                _both(
                    cash['cash_sales_primary'], cash['cash_sales_secondary'])),
            row(tr('Cash in'),
                _both(cash['pay_in_primary'], cash['pay_in_secondary'])),
            row(tr('Cash out'),
                _both(cash['pay_out_primary'], cash['pay_out_secondary'])),
            if (cash['expected_primary'] != null)
              row('Expected in drawer',
                  _both(cash['expected_primary'], cash['expected_secondary']),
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

/// Amount in the store currency and, when the drawer holds two, the other one.
class CashCountDialog extends StatefulWidget {
  const CashCountDialog(
      {super.key,
      required this.title,
      required this.primary,
      this.secondary,
      this.hint,
      this.withReason = false});
  final String title;
  final String primary;
  final String? secondary;
  final String? hint;
  final bool withReason;
  @override
  State<CashCountDialog> createState() => _CashCountDialogState();
}

class _CashCountDialogState extends State<CashCountDialog> {
  final _p = TextEditingController();
  final _s = TextEditingController();
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _p.dispose();
    _s.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _done() {
    double? read(TextEditingController c) {
      final t = c.text.replaceAll(',', '').trim();
      return t.isEmpty ? 0 : double.tryParse(t);
    }

    final p = read(_p), s = read(_s);
    if (p == null ||
        s == null ||
        p < 0 ||
        s < 0 ||
        (_p.text.trim().isEmpty && _s.text.trim().isEmpty)) {
      return setState(() => _error = tr('Enter an amount'));
    }
    Navigator.pop(
        context, (primary: p, secondary: s, reason: _reason.text.trim()));
  }

  Widget _field(TextEditingController c, String label,
          {bool focus = false, String? helper}) =>
      TextField(
        controller: c,
        autofocus: focus,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
            labelText: label,
            helperText: helper,
            border: const OutlineInputBorder()),
      );

  @override
  Widget build(BuildContext context) {
    final second = switch (widget.secondary) {
      'KHR' => '៛',
      'USD' => '\$',
      final other => other,
    };
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          _field(_p, '${tr('Amount')} (${widget.primary})',
              focus: true, helper: widget.hint),
          if (second != null) ...[
            const SizedBox(height: 12),
            _field(_s, '${tr('Amount')} ($second)'),
          ],
          if (widget.withReason) ...[
            const SizedBox(height: 12),
            TextField(
                controller: _reason,
                decoration: InputDecoration(
                    labelText: tr('Reason'),
                    border: const OutlineInputBorder())),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(_error!,
                  style: const TextStyle(
                      color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
            ),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text(tr('Cancel'))),
        FilledButton(onPressed: _done, child: Text(tr('OK'))),
      ],
    );
  }
}
