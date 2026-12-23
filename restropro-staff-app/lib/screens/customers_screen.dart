import 'dart:async';
import '../l10n/l10n.dart';

import 'package:flutter/material.dart';
import '../widgets/loading.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/money.dart';
import '../core/staff_api.dart';
import '../models/pos_extras.dart';
import '../state/pos_data.dart';
import '../widgets/app_icon.dart';
import '../widgets/common.dart';
import '../widgets/customer_sheet.dart';

const _slate900 = Color(0xFF0F172A);
const _slate500 = Color(0xFF64748B);
const _slate400 = Color(0xFF94A3B8);
const _slate100 = Color(0xFFF1F5F9);
const _green = Color(0xFF2E9B1E);

/// Cashier "Customers" page, like the web Customers & CRM page: list on the
/// left, the picked customer's profile on the right, "Start order" puts them
/// on the New sale ticket.
class CustomersScreen extends StatefulWidget {
  const CustomersScreen({super.key, required this.onStartOrder});
  final ValueChanged<Customer> onStartOrder;

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Customer> _list = [];
  bool _loading = true;
  String? _error;
  String? _sel;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final api = context.read<StaffApi>();
      final q = _q.text.trim();
      var r = await api.listCustomers(filter: q);
      if (r.isEmpty && q.length >= 2) r = await api.searchCustomers(q);
      if (mounted) setState(() => (_list = r, _error = null));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _search(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _load);
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final phone = TextEditingController(
        text: RegExp(r'^[\d+ ]+$').hasMatch(_q.text) ? _q.text : '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('New customer')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: phone,
              autofocus: true,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: tr('Phone'))),
          const SizedBox(height: 8),
          TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: tr('Name'))),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Save'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (name.text.trim().isEmpty || phone.text.trim().isEmpty) {
      return showMessage(context, tr('Enter a name and phone number'),
          error: true);
    }
    try {
      final c = await context
          .read<StaffApi>()
          .addCustomer(phone.text.trim(), name.text.trim());
      _q.clear();
      await _load();
      if (mounted) setState(() => _sel = c.phone);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    Customer? selected = _list.where((c) => c.phone == _sel).firstOrNull;
    if (wide && selected == null && _list.isNotEmpty) selected = _list.first;

    final top = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(children: [
        Expanded(
          child: SizedBox(
            height: 48,
            child: TextField(
              controller: _q,
              onChanged: _search,
              decoration: InputDecoration(
                hintText: tr('Search name or phone'),
                hintStyle: TextStyle(color: _slate400),
                prefixIcon: AppIcon(Icons.search, size: 20, color: _slate500),
                filled: true,
                fillColor: Colors.white,
                contentPadding: EdgeInsets.zero,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: tr('New customer'),
          child: Material(
            color: _green,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: _add,
              child: const SizedBox(
                  width: 48,
                  height: 48,
                  child: AppIcon(Icons.person_add_alt,
                      size: 22, color: Colors.white)),
            ),
          ),
        ),
        ...ShellMenu.of(context),
      ]),
    );

    Widget listBody() {
      if (_error != null && _list.isEmpty) {
        return ErrorView(message: _error!, onRetry: _load);
      }
      if (_list.isEmpty) {
        return _loading
            ? const SkeletonList()
            : EmptyView(
                icon: Icons.person_outline, text: tr('No customers found'));
      }
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView.separated(
          itemCount: _list.length,
          separatorBuilder: (_, __) => const SizedBox(height: 2),
          itemBuilder: (_, i) {
            final c = _list[i];
            return CustomerRow(
              customer: c,
              selected: wide && c.phone == selected?.phone,
              chevron: !wide,
              onTap: () {
                setState(() => _sel = c.phone);
                if (!wide) {
                  Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => Scaffold(
                            appBar: AppBar(title: Text(c.displayName)),
                            body: _Profile(
                                customer: c,
                                onStartOrder: () {
                                  Navigator.pop(context);
                                  widget.onStartOrder(c);
                                }),
                          )));
                }
              },
            );
          },
        ),
      );
    }

    final list = ColoredBox(
      color: _slate100,
      child: Column(children: [
        top,
        if (_loading && _list.isNotEmpty)
          const LinearProgressIndicator(minHeight: 2),
        Expanded(child: listBody()),
      ]),
    );

    if (!wide) return list;
    final width = MediaQuery.sizeOf(context).width;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(width: width >= 1200 ? 440 : 380, child: list),
      Expanded(
        child: selected == null
            ? EmptyView(icon: Icons.person_outline, text: tr('Pick a customer'))
            : _Profile(
                key: ValueKey(selected.phone),
                customer: selected,
                onStartOrder: () => widget.onStartOrder(selected!)),
      ),
    ]);
  }
}

class _Profile extends StatefulWidget {
  const _Profile(
      {super.key, required this.customer, required this.onStartOrder});
  final Customer customer;
  final VoidCallback onStartOrder;

  @override
  State<_Profile> createState() => _ProfileState();
}

class _ProfileState extends State<_Profile> {
  List<Map<String, dynamic>>? _invoices;
  bool _noAccess = false;

  @override
  void initState() {
    super.initState();
    context.read<StaffApi>().customerInvoices(widget.customer.phone).then((r) {
      if (mounted) setState(() => _invoices = r);
    }).catchError((_) {
      if (mounted) setState(() => _noAccess = true);
    });
  }

  Widget _info(IconData icon, String label, String value, {Color? color}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          AppIcon(icon, size: 20, color: _slate400),
          const SizedBox(width: 12),
          SizedBox(
              width: 110,
              child: Text(label, style: const TextStyle(color: _slate500))),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: color ?? _slate900)),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final c = widget.customer;
    final money = context.read<PosData>().money;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          Row(children: [
            CircleAvatar(
              radius: 32,
              backgroundColor: const Color(0xFFDCF2D8),
              child: Text(
                  c.displayName.isEmpty ? '?' : c.displayName[0].toUpperCase(),
                  style: const TextStyle(
                      fontSize: 26,
                      color: Color(0xFF2E7D25),
                      fontWeight: FontWeight.w900)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.displayName,
                        style: const TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w900,
                            color: _slate900)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      if ((c.tier ?? '').isNotEmpty)
                        _badge(c.tier!.toUpperCase(), const Color(0xFFB45309),
                            const Color(0xFFFFF7ED)),
                      _badge('${c.points} pts', const Color(0xFF15803D),
                          const Color(0xFFEAF5E8)),
                      if (c.groupLabel != null)
                        _badge(c.groupLabel!, Colors.white,
                            const Color(0xFF0EA5E9)),
                    ]),
                  ]),
            ),
          ]),
          const SizedBox(height: 20),
          _info(Icons.phone, tr('Phone'), c.phone),
          if ((c.email ?? '').isNotEmpty)
            _info(Icons.mail, tr('Email'), c.email!),
          if (c.groupLabel != null)
            _info(Icons.groups, tr('Group'), c.groupLabel!),
          _info(Icons.star, tr('Points'), '${c.points}'),
          if ((c.allergies ?? '').isNotEmpty)
            _info(Icons.warning_amber, tr('Allergies'), c.allergies!,
                color: const Color(0xFFB45309)),
          if ((c.notes ?? '').isNotEmpty)
            _info(Icons.notes, tr('Notes'), c.notes!),
          const SizedBox(height: 20),
          Text(tr('Recent orders'),
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w800, color: _slate900)),
          const SizedBox(height: 8),
          if (_noAccess)
            Text(tr('Order history needs the Customers permission.'),
                style: TextStyle(color: _slate400))
          else if (_invoices == null)
            const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()))
          else if (_invoices!.isEmpty)
            Text(tr('No orders yet'), style: TextStyle(color: _slate400))
          else
            for (final inv in _invoices!)
              Container(
                margin: const EdgeInsets.only(bottom: 2),
                color: _slate100,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                child: Row(children: [
                  Expanded(
                    child: Text(
                        [
                          'Invoice #${inv['invoice_no']}',
                          if (inv['token_no'] != null)
                            'Token ${inv['token_no']}',
                          _date(inv['created_at']),
                        ].where((e) => e.isNotEmpty).join(' · '),
                        style: const TextStyle(color: _slate500)),
                  ),
                  Text(money.format(toDouble(inv['total'])),
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, color: _slate900)),
                ]),
              ),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: SizedBox(
          height: 56,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: _green, shape: const RoundedRectangleBorder()),
            onPressed: widget.onStartOrder,
            icon: const AppIcon(Icons.add_shopping_cart, size: 22),
            label: Text(tr('Start order'),
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          ),
        ),
      ),
    ]);
  }

  static String _date(dynamic v) {
    final d = DateTime.tryParse(v?.toString() ?? '')?.toLocal();
    if (d == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  static Widget _badge(String t, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        color: bg,
        child: Text(t,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w800, color: fg)),
      );
}
