import 'dart:async';
import '../l10n/l10n.dart';

import 'package:flutter/material.dart';
import 'app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../models/pos_extras.dart';
import 'common.dart';

/// Search customers by phone or name, or add a new one (POSCustomerDrawer).
/// Opens straight onto the customer list, like the web Customers page.
Future<Customer?> pickCustomer(BuildContext context) =>
    showModalBottomSheet<Customer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(),
      constraints: const BoxConstraints(maxWidth: 760),
      builder: (_) => const FractionallySizedBox(
          heightFactor: 0.9, child: _CustomerSheet()),
    );

class _CustomerSheet extends StatefulWidget {
  const _CustomerSheet();
  @override
  State<_CustomerSheet> createState() => _CustomerSheetState();
}

class _CustomerSheetState extends State<_CustomerSheet> {
  final _q = TextEditingController();
  Timer? _debounce;
  List<Customer> _results = [];
  bool _loading = false;
  bool _adding = false;
  final _name = TextEditingController();
  final _phone = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load('');
  }

  void _search(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _load(v));
  }

  Future<void> _load(String v) async {
    {
      setState(() => _loading = true);
      try {
        final api = context.read<StaffApi>();
        var r = await api.listCustomers(filter: v.trim());
        // The list matches a name prefix; fall back to the POS search for
        // anything inside a name or a partial phone.
        if (r.isEmpty && v.trim().length >= 2) {
          r = await api.searchCustomers(v.trim());
        }
        if (mounted) setState(() => _results = r);
      } on ApiException catch (e) {
        if (mounted) showMessage(context, e.message, error: true);
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
  }

  Future<void> _add() async {
    if (_phone.text.trim().isEmpty || _name.text.trim().isEmpty) {
      return showMessage(context, tr('Enter a name and phone number'),
          error: true);
    }
    setState(() => _loading = true);
    try {
      final c = await context
          .read<StaffApi>()
          .addCustomer(_phone.text.trim(), _name.text.trim());
      if (mounted) Navigator.pop(context, c);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(children: [
        ListTile(
          title: Text(_adding ? tr('New customer') : tr('Customers'),
              style:
                  const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
          trailing: TextButton.icon(
            onPressed: () => setState(() {
              _adding = !_adding;
              if (_adding && RegExp(r'^[\d+ ]+$').hasMatch(_q.text)) {
                _phone.text = _q.text;
              }
            }),
            icon: AppIcon(_adding ? Icons.search : Icons.person_add_alt),
            label: Text(_adding ? 'Search' : 'New'),
          ),
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2),
        if (_adding)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              TextField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                      labelText: tr('Phone'), border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                      labelText: tr('Name'), border: OutlineInputBorder())),
              const SizedBox(height: 16),
              FilledButton(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52)),
                  onPressed: _loading ? null : _add,
                  child: Text(tr('Save and attach'))),
            ]),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _q,
              onChanged: _search,
              decoration: InputDecoration(
                  hintText: tr('Search name or phone'),
                  prefixIcon: AppIcon(Icons.search, size: 20),
                  filled: true,
                  fillColor: Color(0xFFF1F5F9),
                  contentPadding: EdgeInsets.zero,
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                      borderSide: BorderSide.none)),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _results.isEmpty
                ? Center(
                    child: Text(_loading ? '' : tr('No customers found'),
                        style: TextStyle(color: Colors.grey.shade600)))
                : ListView.separated(
                    itemCount: _results.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, indent: 72),
                    itemBuilder: (_, i) => CustomerRow(
                        customer: _results[i],
                        onTap: () => Navigator.pop(context, _results[i])),
                  ),
          ),
        ],
      ]),
    );
  }
}

/// One row like the web Customers table: name, tier, points, phone, group.
class CustomerRow extends StatelessWidget {
  const CustomerRow(
      {super.key,
      required this.customer,
      required this.onTap,
      this.selected = false,
      this.chevron = true});
  final Customer customer;
  final VoidCallback onTap;
  final bool selected;
  final bool chevron;

  static Widget _badge(String t, Color fg, Color bg) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        color: bg,
        child: Text(t,
            style: TextStyle(
                fontSize: 11, fontWeight: FontWeight.w800, color: fg)),
      );

  @override
  Widget build(BuildContext context) {
    final c = customer;
    final group = c.groupLabel;
    return Material(
      color: selected ? const Color(0xFFDCF2D8) : Colors.white,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: const Color(0xFFEAF5E8),
              child: Text(
                  c.displayName.isEmpty ? '?' : c.displayName[0].toUpperCase(),
                  style: const TextStyle(
                      color: Color(0xFF2E7D25), fontWeight: FontWeight.w800)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(c.displayName,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700)),
                          if ((c.tier ?? '').isNotEmpty)
                            _badge(
                                c.tier!.toUpperCase(),
                                const Color(0xFFB45309),
                                const Color(0xFFFFF7ED)),
                          if (c.points > 0)
                            _badge('${c.points} pts', const Color(0xFF15803D),
                                const Color(0xFFEAF5E8)),
                        ]),
                    const SizedBox(height: 2),
                    Text(
                        [
                          if (c.name.isNotEmpty && c.name != c.phone) c.phone,
                          if ((c.email ?? '').isNotEmpty) c.email!,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, color: Color(0xFF64748B))),
                  ]),
            ),
            if (group != null) ...[
              const SizedBox(width: 8),
              _badge(group, Colors.white, const Color(0xFF0EA5E9)),
            ],
            if (chevron) ...[
              const SizedBox(width: 8),
              const AppIcon(Icons.chevron_right,
                  size: 20, color: Color(0xFF94A3B8)),
            ],
          ]),
        ),
      ),
    );
  }
}
