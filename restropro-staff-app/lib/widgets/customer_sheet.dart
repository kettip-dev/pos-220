import 'dart:async';

import 'package:flutter/material.dart';
import 'app_icon.dart';
import 'package:provider/provider.dart';

import '../core/api.dart';
import '../core/staff_api.dart';
import '../models/pos_extras.dart';
import 'common.dart';

/// Search customers by phone or name, or add a new one (POSCustomerDrawer).
Future<Customer?> pickCustomer(BuildContext context) =>
    showModalBottomSheet<Customer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const FractionallySizedBox(
          heightFactor: 0.85, child: _CustomerSheet()),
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

  void _search(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      if (v.trim().length < 2) {
        setState(() => _results = []);
        return;
      }
      setState(() => _loading = true);
      try {
        final r = await context.read<StaffApi>().searchCustomers(v.trim());
        if (mounted) setState(() => _results = r);
      } on ApiException catch (e) {
        if (mounted) showMessage(context, e.message, error: true);
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    });
  }

  Future<void> _add() async {
    if (_phone.text.trim().isEmpty || _name.text.trim().isEmpty) {
      return showMessage(context, 'Enter a name and phone number', error: true);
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
          title: Text(_adding ? 'New customer' : 'Customer',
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
                  decoration: const InputDecoration(
                      labelText: 'Phone', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                      labelText: 'Name', border: OutlineInputBorder())),
              const SizedBox(height: 16),
              FilledButton(
                  style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(52)),
                  onPressed: _loading ? null : _add,
                  child: const Text('Save and attach')),
            ]),
          )
        else ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _q,
              autofocus: true,
              onChanged: _search,
              decoration: const InputDecoration(
                  hintText: 'Phone or name',
                  prefixIcon: AppIcon(Icons.search),
                  border: OutlineInputBorder()),
            ),
          ),
          Expanded(
            child: _results.isEmpty
                ? Center(
                    child: Text(
                        _q.text.length < 2
                            ? 'Type at least 2 characters'
                            : 'No customers found',
                        style: TextStyle(color: Colors.grey.shade600)))
                : ListView(children: [
                    for (final c in _results)
                      ListTile(
                        leading: CircleAvatar(
                            child: Text(c.name.isNotEmpty
                                ? c.name[0].toUpperCase()
                                : '?')),
                        title: Text(c.name.isEmpty ? c.phone : c.name),
                        subtitle: Text([
                          c.phone,
                          if (c.groupName != null) c.groupName!,
                          if (c.tier != null) c.tier!
                        ].join(' · ')),
                        trailing: Pill('${c.points} pts',
                            color: Colors.amber.shade800),
                        onTap: () => Navigator.pop(context, c),
                      ),
                  ]),
          ),
        ],
      ]),
    );
  }
}
