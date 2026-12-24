import 'package:flutter/material.dart';

import '../core/api.dart';
import '../l10n/l10n.dart';
import 'app_icon.dart';
import 'line_adjust_sheet.dart' show reasonLabels;
import 'staff_pin.dart';

/// Same reasons as the web POS; the server refuses any other code.
const voidReasons = [
  'WRONG_ITEM',
  'CUSTOMER_CHANGED_MIND',
  'KITCHEN_ERROR',
  'LONG_WAIT',
  'QUALITY',
  'DUPLICATE',
  'OTHER',
];

typedef VoidRequest = Future<void> Function(
    {required int quantity,
    required String reasonCode,
    String? note,
    String? managerPin});

/// Asks why something already sent to the kitchen is being cancelled, then
/// runs [onSubmit], with a manager's PIN when the server wants one. Returns
/// the cancelled quantity, or null when nothing was cancelled.
Future<int?> showVoidSheet(BuildContext context,
        {required String title,
        required String subtitle,
        required String action,
        int maxQuantity = 1,
        required VoidRequest onSubmit}) =>
    showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => _VoidSheet(
          title: title,
          subtitle: subtitle,
          action: action,
          maxQuantity: maxQuantity,
          onSubmit: onSubmit),
    );

class _VoidSheet extends StatefulWidget {
  const _VoidSheet(
      {required this.title,
      required this.subtitle,
      required this.action,
      required this.maxQuantity,
      required this.onSubmit});
  final String title;
  final String subtitle;
  final String action;
  final int maxQuantity;
  final VoidRequest onSubmit;
  @override
  State<_VoidSheet> createState() => _VoidSheetState();
}

class _VoidSheetState extends State<_VoidSheet> {
  static const _ink = Color(0xFF0F172A);
  static const _slate = Color(0xFF64748B);
  static const _soft = Color(0xFFF1F5F9);
  static const _red = Color(0xFFDC2626);

  final _note = TextEditingController();
  late int _qty = widget.maxQuantity;
  String? _reason;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final reason = _reason;
    final note = _note.text.trim();
    if (reason == null) return setState(() => _error = tr('Choose a reason'));
    if (reason == 'OTHER' && note.isEmpty) {
      return setState(() => _error = tr("Add a note for 'Other'"));
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final done = await withManagerPin(
          context,
          (pin) => widget.onSubmit(
              quantity: _qty,
              reasonCode: reason,
              note: note.isEmpty ? null : note,
              managerPin: pin),
          tr('A manager needs to approve this.'));
      if (done && mounted) return Navigator.pop(context, _qty);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
  }

  Widget _step(IconData icon, VoidCallback? onTap) => Material(
        color: _soft,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                  child: AppIcon(icon,
                      size: 22,
                      color: onTap == null ? const Color(0xFFCBD5E1) : _ink))),
        ),
      );

  Widget _chip(String code) {
    final on = _reason == code;
    return Material(
      color: on ? const Color(0xFFFEE2E2) : _soft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() {
          _reason = code;
          _error = null;
        }),
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Text(tr(reasonLabels[code]!),
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: on ? _red : _ink)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 +
              MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title,
              style: const TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 4),
          Text(widget.subtitle, style: const TextStyle(color: _slate)),
          if (widget.maxQuantity > 1) ...[
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: Text(tr('How many to cancel'),
                    style: const TextStyle(
                        fontWeight: FontWeight.w700, color: _ink)),
              ),
              _step(
                  Icons.remove, _qty > 1 ? () => setState(() => _qty--) : null),
              SizedBox(
                width: 72,
                child: Text('$_qty / ${widget.maxQuantity}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: _ink)),
              ),
              _step(
                  Icons.add,
                  _qty < widget.maxQuantity
                      ? () => setState(() => _qty++)
                      : null),
            ]),
          ],
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in voidReasons) _chip(r),
          ]),
          const SizedBox(height: 14),
          TextField(
            controller: _note,
            maxLength: 200,
            decoration: InputDecoration(
              hintText: _reason == 'OTHER'
                  ? tr('Note (required)')
                  : tr('Note (optional)'),
              counterText: '',
              filled: true,
              fillColor: _soft,
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!,
                style:
                    const TextStyle(color: _red, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: SizedBox(
                height: 52,
                child: TextButton(
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    child: Text(tr('Back'))),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: SizedBox(
                height: 52,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: _red),
                  onPressed: _busy ? null : _submit,
                  child: Text(_busy ? '…' : widget.action),
                ),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}
